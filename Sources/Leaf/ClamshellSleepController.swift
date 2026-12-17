import Combine
import Foundation
import IOKit.pwr_mgt

/// True lid-closed (clamshell) keep-awake controller for MacBooks.
/// Uses `pmset -a disablesleep 1` with a single administrator authorization and a
/// detached root watchdog that automatically restores `pmset -a disablesleep 0`
/// as soon as the user stops it (no second password) or Leaf quits/crashes.
@MainActor
final class ClamshellSleepController: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var isBusy = false
    @Published private(set) var systemSleepDisabled = false
    @Published private(set) var message: String?

    private var assertionID: IOPMAssertionID = 0
    private var flagFileURL: URL?

    init() {
        refreshSystemState()
    }

    nonisolated static func parseSleepDisabled(from pmsetOutput: String) -> Bool {
        for rawLine in pmsetOutput.split(whereSeparator: \.isNewline) {
            let parts = rawLine.split(whereSeparator: \.isWhitespace)
            if parts.count >= 2, parts[0] == "SleepDisabled" {
                return parts[1] == "1"
            }
        }
        return false
    }

    nonisolated static func readSystemSleepDisabled() -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        proc.arguments = ["-g"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0,
                  let text = String(data: data, encoding: .utf8) else { return false }
            return parseSleepDisabled(from: text)
        } catch {
            return false
        }
    }

    func refreshSystemState() {
        Task.detached(priority: .utility) {
            let disabled = Self.readSystemSleepDisabled()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.systemSleepDisabled = disabled
                if self.isActive && !disabled {
                    self.releaseLocalResources()
                    self.isActive = false
                }
            }
        }
    }

    func start() {
        guard !isBusy, !isActive else { return }
        isBusy = true
        message = nil

        let pid = ProcessInfo.processInfo.processIdentifier
        let tokenName = "leaf-clamshell-\(pid)-\(UUID().uuidString).active"
        let flagURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(tokenName)
        do {
            try "active\n".write(to: flagURL, atomically: true, encoding: .utf8)
        } catch {
            isBusy = false
            message = tr("无法创建合盖常亮状态文件。")
            return
        }

        let flagPath = flagURL.path
        Task.detached(priority: .userInitiated) {
            let outcome = Self.runPrivilegedEnable(flagPath: flagPath, leafPID: pid)
            let verified = outcome == .succeeded ? Self.readSystemSleepDisabled() : false
            await MainActor.run { [weak self] in
                guard let self else {
                    try? FileManager.default.removeItem(at: flagURL)
                    return
                }
                self.isBusy = false
                switch outcome {
                case .succeeded where verified:
                    self.flagFileURL = flagURL
                    self.acquireIdleAssertion()
                    self.isActive = true
                    self.systemSleepDisabled = true
                    self.message = nil
                case .cancelled:
                    try? FileManager.default.removeItem(at: flagURL)
                    self.message = tr("已取消管理员授权。")
                case .succeeded, .failed:
                    try? FileManager.default.removeItem(at: flagURL)
                    self.message = tr("未能开启合盖常亮，请确认管理员授权是否通过。")
                }
            }
        }
    }

    func stop() {
        guard !isBusy else { return }
        message = nil
        let hadFlag = flagFileURL != nil
        releaseLocalResources()
        isActive = false

        if hadFlag {
            isBusy = true
            Task.detached(priority: .userInitiated) {
                for _ in 0..<25 {
                    if !Self.readSystemSleepDisabled() { break }
                    try? await Task.sleep(nanoseconds: 120_000_000)
                }
                let stillDisabled = Self.readSystemSleepDisabled()
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.isBusy = false
                    self.systemSleepDisabled = stillDisabled
                    if stillDisabled {
                        self.message = tr("系统休眠仍处于禁用状态，可点击「恢复系统休眠」。")
                    }
                }
            }
        } else if systemSleepDisabled {
            restoreSystemSleepWithAuth()
        }
    }

    func restoreSystemSleepWithAuth() {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        releaseLocalResources()
        isActive = false

        Task.detached(priority: .userInitiated) {
            let outcome = Self.runPrivilegedDisable()
            let stillDisabled = Self.readSystemSleepDisabled()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isBusy = false
                self.systemSleepDisabled = stillDisabled
                if outcome == .cancelled {
                    self.message = tr("已取消管理员授权。")
                } else if stillDisabled {
                    self.message = tr("未能恢复系统休眠设置。")
                }
            }
        }
    }

    /// Removes the flag file and releases local assertions synchronously when Leaf quits.
    /// The detached root watchdog observes the missing file / exited PID within 1 second
    /// and restores `pmset -a disablesleep 0` automatically.
    func stopForTermination() {
        releaseLocalResources()
        isActive = false
    }

    private func acquireIdleAssertion() {
        releaseIdleAssertion()
        var id: IOPMAssertionID = 0
        let status = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Leaf clamshell keep awake" as CFString,
            &id
        )
        if status == kIOReturnSuccess {
            assertionID = id
        }
    }

    private func releaseIdleAssertion() {
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
    }

    private func releaseLocalResources() {
        if let url = flagFileURL {
            try? FileManager.default.removeItem(at: url)
            flagFileURL = nil
        }
        releaseIdleAssertion()
    }

    // MARK: - Privileged pmset helpers

    private enum PrivilegeOutcome {
        case succeeded
        case cancelled
        case failed
    }

    private nonisolated static func shellSingleQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private nonisolated static func runPrivilegedEnable(flagPath: String, leafPID: Int32) -> PrivilegeOutcome {
        let quotedFlag = shellSingleQuoted(flagPath)
        let shellCommand = "/usr/bin/pmset -a disablesleep 1 && (trap '/usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1' EXIT INT TERM; while [ -f \(quotedFlag) ] && /bin/kill -0 \(leafPID) 2>/dev/null; do /bin/sleep 1; done; /usr/bin/pmset -a disablesleep 0 >/dev/null 2>&1) >/dev/null 2>&1 </dev/null &"
        return runAppleScriptPrivileged(shellCommand)
    }

    private nonisolated static func runPrivilegedDisable() -> PrivilegeOutcome {
        runAppleScriptPrivileged("/usr/bin/pmset -a disablesleep 0")
    }

    private nonisolated static func runAppleScriptPrivileged(_ shellCommand: String) -> PrivilegeOutcome {
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        try
            do shell script "\(escaped)" with administrator privileges
            return "0"
        on error _ number errorNumber
            return errorNumber as text
        end try
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let code = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if code == "0" { return .succeeded }
            if code == "-128" { return .cancelled }
            return .failed
        } catch {
            return .failed
        }
    }
}
