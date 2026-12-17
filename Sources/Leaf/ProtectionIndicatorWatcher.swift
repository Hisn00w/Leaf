import Foundation
import os

/// Streams the public unified log so Leaf reacts immediately when macOS starts a
/// Protection Override Live Activity or re-shows its fallback menu bar icon.
/// Adapted from Disbar (MIT License, github.com/stuible/disbar).
@MainActor
final class ProtectionIndicatorLogWatcher {
    private let processLock = OSAllocatedUnfairLock<Process?>(initialState: nil)
    private let onConnection: @MainActor (pid_t) -> Void
    private let onEvent: @MainActor () -> Void
    private var shouldRun = false

    init(
        onConnection: @escaping @MainActor (pid_t) -> Void,
        onEvent: @escaping @MainActor () -> Void
    ) {
        self.onConnection = onConnection
        self.onEvent = onEvent
    }

    nonisolated static func connectedAgent(in line: String) -> pid_t? {
        guard line.contains("SceneWorkspace clientDidConnectWith:"),
              line.contains(#""com.apple.accessibility.AXVisualSupportAgent""#),
              let prefix = line.range(of: " MenuBarAgent["),
              let end = line[prefix.upperBound...].firstIndex(of: ":"),
              let pid = pid_t(line[prefix.upperBound..<end]), pid > 0 else { return nil }
        return pid
    }

    func start() {
        shouldRun = true
        guard processLock.withLock({ $0 }) == nil else { return }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        p.arguments = [
            "stream", "--style", "compact", "--level", "default", "--predicate",
            #"(process == "MenuBarAgent" AND category == "liveActivities" AND eventMessage CONTAINS "active") OR (process == "MenuBarAgent" AND category == "scenes" AND eventMessage CONTAINS "clientDidConnectWith" AND eventMessage CONTAINS "AXVisualSupportAgent") OR (process == "AXVisualSupportAgent" AND eventMessage CONTAINS "Showing the menu extra")"#
        ]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice

        let onConnection = onConnection
        let onEvent = onEvent
        let buffer = OSAllocatedUnfairLock(initialState: Data())
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let lines = buffer.withLock { buf -> [String] in
                buf.append(data)
                var result: [String] = []
                while let nl = buf.firstIndex(of: 0x0A) {
                    result.append(String(decoding: buf[..<nl], as: UTF8.self))
                    buf.removeSubrange(...nl)
                }
                return result
            }
            for line in lines {
                if line.hasPrefix("Filtering the log data") { continue }
                if let pid = Self.connectedAgent(in: line) {
                    Task { @MainActor in onConnection(pid) }
                } else if line.contains(": active") || line.contains("Showing the menu extra") {
                    Task { @MainActor in onEvent() }
                }
            }
        }

        p.terminationHandler = { [weak self] ended in
            Task { @MainActor [weak self] in
                pipe.fileHandleForReading.readabilityHandler = nil
                let shouldRestart: Bool = {
                    guard let self else { return false }
                    let matched = self.processLock.withLock { current -> Bool in
                        guard current === ended else { return false }
                        current = nil
                        return true
                    }
                    return matched && self.shouldRun
                }()
                guard shouldRestart else { return }
                try? await Task.sleep(for: .seconds(2))
                if let self, self.shouldRun { self.start() }
            }
        }

        do {
            try p.run()
            processLock.withLock { $0 = p }
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            processLock.withLock { $0 = nil }
        }
    }

    func stop() {
        shouldRun = false
        let current = processLock.withLock { p -> Process? in
            let old = p
            p = nil
            return old
        }
        if let current, current.isRunning { current.terminate() }
        (current?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
    }

    deinit {
        let current = processLock.withLock { p -> Process? in
            let old = p
            p = nil
            return old
        }
        if let current, current.isRunning { current.terminate() }
        (current?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
    }
}
