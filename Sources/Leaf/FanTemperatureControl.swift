import AppKit
import Darwin
import Foundation
import HardwareSensors

struct FanTemperatureRule: Equatable, Sendable {
    static let temperatureRange = 35...90
    static let rpmRange = 1...16383
    let threshold: Int
    let rpm: Int
    var isValid: Bool { Self.temperatureRange.contains(threshold) && Self.rpmRange.contains(rpm) }
}

enum FanTemperaturePhase: String, Codable, Sendable {
    case idle, starting, waiting, running, heatProtection, sensorUnavailable, stopped, failed
}

struct FanTemperatureStatus: Codable, Equatable, Sendable {
    var phase: FanTemperaturePhase
    var temperature: Double? = nil
    var effectiveRPMs: [Int] = []
    var errorCode: Int32? = nil
}

enum FanTemperatureCommand: Equatable {
    case system, rpm(Int)
}

/// Pure thermostat policy; it never reads or writes hardware.
struct FanThermostat {
    private(set) var isTriggered = false
    private(set) var isProtecting = false

    mutating func evaluate(rule: FanTemperatureRule, telemetry: HardwareTelemetry, now: Date = Date())
        -> (command: FanTemperatureCommand, status: FanTemperatureStatus) {
        let temperatures = [telemetry.cpuTemperature, telemetry.gpuTemperature].compactMap { value -> Double? in
            guard let value, value.isFinite, (10...130).contains(value) else { return nil }
            return value
        }
        let age = now.timeIntervalSince(telemetry.sampledAt)
        guard rule.isValid, telemetry.readError == nil, (-5...12).contains(age),
              let temperature = temperatures.max(), !telemetry.fans.isEmpty,
              telemetry.fans.allSatisfy({ $0.minimumRPM >= 0 && $0.maximumRPM > 0 &&
                  $0.maximumRPM <= 16383 && $0.minimumRPM <= $0.maximumRPM }) else {
            isTriggered = false
            return (.system, FanTemperatureStatus(phase: .sensorUnavailable))
        }
        // Let macOS handle sustained high temperatures rather than holding a
        // user-chosen low target. Protection clears only after cooling to 90°C.
        if temperature >= 95 { isProtecting = true }
        if isProtecting, temperature <= 90 { isProtecting = false }
        if isProtecting {
            isTriggered = false
            return (.system, FanTemperatureStatus(phase: .heatProtection, temperature: temperature))
        }
        if isTriggered {
            if temperature <= Double(rule.threshold - 3) { isTriggered = false }
        } else if temperature >= Double(rule.threshold) {
            isTriggered = true
        }
        if isTriggered {
            let targets = telemetry.fans.map { min($0.maximumRPM, max($0.minimumRPM, rule.rpm)) }
            return (.rpm(rule.rpm), FanTemperatureStatus(phase: .running, temperature: temperature, effectiveRPMs: targets))
        }
        return (.system, FanTemperatureStatus(phase: .waiting, temperature: temperature))
    }
}

struct FanParentIdentity: Equatable {
    let pid: pid_t
    let seconds: UInt64
    let microseconds: UInt64
    let uid: uid_t

    static func read(pid: pid_t) -> Self? {
        guard pid > 1 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Self(pid: pid, seconds: info.pbi_start_tvsec, microseconds: info.pbi_start_tvusec, uid: info.pbi_uid)
    }
}

/// The short-lived worker keeps authority to restore fans after an elevated
/// write. It exits if its parent dies, the UI heartbeat stops, or the timer ends.
enum FanTemperatureWorker {
    struct Runtime {
        var read: () -> HardwareTelemetry
        var apply: (FanTemperatureCommand) -> Int32
        var uptime: () -> TimeInterval
        var pause: (UInt32) -> Void
        var stopping: () -> Bool
        var installSignals: () -> Void

        static var live: Self {
            Self(read: HardwareTelemetry.read, apply: { command in
                switch command {
                case .system: return FanController.apply(fraction: -1)
                case .rpm(let rpm): return FanController.apply(rpm: rpm)
                }
            }, uptime: { ProcessInfo.processInfo.systemUptime }, pause: { usleep($0) },
            stopping: { fw_fan_worker_should_stop() != 0 }, installSignals: { fw_begin_fan_worker_signals() })
        }
    }

    struct Options {
        let rule: FanTemperatureRule
        let parent: FanParentIdentity
        let lease: String
        let status: String
        let duration: TimeInterval

        init?(arguments: [String]) {
            guard arguments.count == 8,
                  let threshold = Int(arguments[0]), let rpm = Int(arguments[1]),
                  let pid = Int32(arguments[2]), let seconds = UInt64(arguments[3]),
                  let microseconds = UInt64(arguments[4]), let parent = FanParentIdentity.read(pid: pid),
                  parent.seconds == seconds, parent.microseconds == microseconds,
                  let duration = Double(arguments[7]), duration.isFinite, (0...86400).contains(duration) else { return nil }
            let rule = FanTemperatureRule(threshold: threshold, rpm: rpm)
            guard rule.isValid else { return nil }
            self.rule = rule
            self.parent = parent
            lease = arguments[5]
            status = arguments[6]
            self.duration = duration
        }
    }

    static func leaseIsValid(_ path: String, owner: uid_t, now: Date = Date()) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == owner, info.st_nlink == 1 else { return false }
        let modified = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
        return (-5...15).contains(now.timeIntervalSince1970 - modified)
    }

    static func run(_ options: Options, runtime: Runtime = .live) -> Int32 {
        guard leaseIsValid(options.lease, owner: options.parent.uid),
              FanParentIdentity.read(pid: options.parent.pid) == options.parent else { return Int32(FW_FAN_INVALID) }
        // Open an existing user-owned regular file without following symlinks.
        // An elevated worker never creates files or follows a redirected output.
        let descriptor = open(options.status, O_WRONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return Int32(FW_FAN_INVALID) }
        defer { close(descriptor) }
        var fileInfo = stat()
        guard fstat(descriptor, &fileInfo) == 0, fileInfo.st_mode & S_IFMT == S_IFREG,
              fileInfo.st_uid == options.parent.uid, fileInfo.st_nlink == 1 else { return Int32(FW_FAN_INVALID) }

        func report(_ status: FanTemperatureStatus) {
            guard let data = try? JSONEncoder().encode(status) else { return }
            let written = data.withUnsafeBytes { pwrite(descriptor, $0.baseAddress, $0.count, 0) }
            if written == data.count { _ = ftruncate(descriptor, off_t(data.count)) }
        }
        runtime.installSignals()
        let preflight = runtime.apply(.system)
        guard FanController.succeeded(preflight) else {
            report(FanTemperatureStatus(phase: .failed, errorCode: preflight))
            return preflight
        }
        var thermostat = FanThermostat()
        var lastCommand = FanTemperatureCommand.system
        var failure: Int32 = 0
        let started = runtime.uptime()
        var nextSample: TimeInterval = 0
        while !runtime.stopping(), leaseIsValid(options.lease, owner: options.parent.uid),
              FanParentIdentity.read(pid: options.parent.pid) == options.parent {
            let elapsed = runtime.uptime() - started
            if options.duration > 0, elapsed >= options.duration { break }
            if elapsed >= nextSample {
                let decision = thermostat.evaluate(rule: options.rule, telemetry: runtime.read())
                if decision.command != lastCommand {
                    let code = runtime.apply(decision.command)
                    guard FanController.succeeded(code) else { failure = code; break }
                    lastCommand = decision.command
                }
                report(decision.status)
                nextSample = elapsed + 2
            }
            runtime.pause(250_000)
        }
        var restored = runtime.apply(.system)
        for _ in 0..<2 where !FanController.succeeded(restored) {
            runtime.pause(250_000)
            restored = runtime.apply(.system)
        }
        let result = failure != 0 ? failure : restored
        report(FanTemperatureStatus(phase: result == 0 ? .stopped : .failed, errorCode: result == 0 ? nil : result))
        return result
    }
}

@MainActor
final class FanTemperatureSession {
    private let rule: FanTemperatureRule
    private let duration: TimeInterval
    private let onStatus: (FanTemperatureStatus) -> Void
    private let onFinish: (Int32) -> Void
    private var directory: URL?
    private var lease: URL?
    private var statusFile: URL?
    private var arguments: [String] = []
    private var process: Process?
    private var timer: Timer?
    private var elevated = false
    private var stopping = false
    private var ready = false
    private var completionCode: Int32?
    private var waiters: [CheckedContinuation<Int32, Never>] = []

    init(rule: FanTemperatureRule, duration: TimeInterval,
         onStatus: @escaping (FanTemperatureStatus) -> Void, onFinish: @escaping (Int32) -> Void) {
        self.rule = rule
        self.duration = duration
        self.onStatus = onStatus
        self.onFinish = onFinish
    }

    func start() {
        guard rule.isValid, let parent = FanParentIdentity.read(pid: getpid()) else {
            finish(Int32(FW_FAN_INVALID)); return
        }
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("leaf-fan-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            directory = folder
            let lease = folder.appendingPathComponent("lease")
            let status = folder.appendingPathComponent("status")
            guard FileManager.default.createFile(atPath: lease.path, contents: Data(), attributes: [.posixPermissions: 0o600]),
                  FileManager.default.createFile(atPath: status.path, contents: Data(), attributes: [.posixPermissions: 0o600]) else {
                finish(Int32(FW_FAN_INVALID)); return
            }
            self.lease = lease
            statusFile = status
            arguments = ["--fan-temperature-worker", "\(rule.threshold)", "\(rule.rpm)", "\(parent.pid)",
                         "\(parent.seconds)", "\(parent.microseconds)", lease.path, status.path, "\(duration)"]
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
            launch(elevated: false)
        } catch { finish(Int32(FW_FAN_INVALID)) }
    }

    func stopAndWait() async -> Int32 {
        if let completionCode { return completionCode }
        requestStop()
        return await withCheckedContinuation { waiters.append($0) }
    }

    func requestStop() {
        stopping = true
        timer?.invalidate()
        if let lease { try? FileManager.default.removeItem(at: lease) }
    }

    private func tick() {
        guard !stopping, let lease, let statusFile else { return }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: lease.path)
        guard let size = try? statusFile.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size < 4096, let data = try? Data(contentsOf: statusFile),
              let state = try? JSONDecoder().decode(FanTemperatureStatus.self, from: data),
              state.phase != .failed, state.phase != .stopped else { return }
        ready = true
        onStatus(state)
    }

    private func launch(elevated: Bool) {
        guard let executable = Bundle.main.executableURL else { finish(Int32(FW_FAN_WRITE)); return }
        self.elevated = elevated
        ready = false
        onStatus(FanTemperatureStatus(phase: .starting))
        if let statusFile { try? Data().write(to: statusFile) }
        let task = Process()
        let output = Pipe()
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        if elevated {
            let command = ([executable.path] + arguments).map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
            let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            let script = """
            try
                do shell script "\(escaped)" with administrator privileges
                return "0"
            on error messageText number errorNumber
                return errorNumber as text
            end try
            """
            task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            task.arguments = ["-e", script]
        } else {
            task.executableURL = executable
            task.arguments = arguments
        }
        task.terminationHandler = { [weak self] terminated in
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let code = elevated ? (text.flatMap(Int32.init) ?? Int32(FW_FAN_WRITE)) : terminated.terminationStatus
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !self.stopping, !elevated, FanController.needsAdministrator(code) {
                    self.launch(elevated: true)
                } else {
                    let cancelledBeforeStarting = self.stopping && !self.ready &&
                        (code == Int32(FW_FAN_INVALID) || code == FanController.cancelled)
                    self.finish(cancelledBeforeStarting ? 0 : code)
                }
            }
        }
        process = task
        do { try task.run() }
        catch { finish(Int32(FW_FAN_WRITE)) }
    }

    private func finish(_ code: Int32) {
        guard completionCode == nil else { return }
        completionCode = code
        timer?.invalidate()
        timer = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
        onFinish(code)
        waiters.forEach { $0.resume(returning: code) }
        waiters.removeAll()
    }
}
