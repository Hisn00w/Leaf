import AppKit
import Combine
import CryptoKit
import Darwin
import Foundation
import SwiftUI

// An independent subset of maintenance tasks. Labels do not imply complete coverage.
enum MaintenanceTaskKind: String, CaseIterable, Identifiable {
    case quickLookGenerators, quickLookThumbnails, invalidPreferences, brokenCommandLinks, oldSavedWindowStates
    var id: String { rawValue }
    var isDiagnostic: Bool { self == .invalidPreferences || self == .brokenCommandLinks || self == .oldSavedWindowStates }
    @MainActor var title: String {
        switch self {
        case .quickLookGenerators: return maintenanceText("刷新快速预览服务", "Refresh Quick Look services")
        case .quickLookThumbnails: return maintenanceText("刷新快速预览缩略图缓存", "Refresh Quick Look thumbnail cache")
        case .invalidPreferences: return maintenanceText("诊断损坏的用户偏好文件", "Diagnose invalid user preference files")
        case .brokenCommandLinks: return maintenanceText("诊断失效的用户命令链接", "Diagnose broken user command links")
        case .oldSavedWindowStates: return maintenanceText("审阅旧窗口恢复状态", "Review old saved window states")
        }
    }
    @MainActor var explanation: String {
        switch self {
        case .quickLookGenerators: return maintenanceText("重新注册 Quick Look 生成器；不删除个人文件。", "Resets Quick Look generators without deleting personal files.")
        case .quickLookThumbnails: return maintenanceText("清除 Quick Look 可重建缓存；首次预览可能较慢。", "Resets rebuildable Quick Look caches; the next preview may be slower.")
        case .invalidPreferences: return maintenanceText("只读检查 ~/Library/Preferences 与 ByHost 的用户 plist；诊断结果需要逐项审阅，绝不清空全部偏好。", "Read-only checks of user plists in ~/Library/Preferences and ByHost. Review each diagnosis; preferences are never cleared in bulk.")
        case .brokenCommandLinks: return maintenanceText("仅检查用户拥有且可写的 ~/bin、~/.local/bin、~/.cargo/bin、~/.npm-global/bin；不检查系统命令目录。", "Checks only owned, writable ~/bin, ~/.local/bin, ~/.cargo/bin and ~/.npm-global/bin; system command directories are excluded.")
        case .oldSavedWindowStates: return maintenanceText("检查超过 30 天未更新的窗口恢复目录；运行中、归属不明或读取不完整的项目会保留。逐项决定是否移入废纸篓。", "Checks saved window states unchanged for over 30 days. Running apps, unknown owners and incomplete reads are preserved. Review each item before moving it to the Trash.")
        }
    }
    @MainActor var trashExplanation: String {
        switch self {
        case .invalidPreferences: return maintenanceText("偏好文件可能影响应用设置。退出相关应用后再操作；可从废纸篓恢复。只处理此文件。", "This preference may affect app settings. Quit the associated app first. Only this file is moved and can be restored from the Trash.")
        case .oldSavedWindowStates: return maintenanceText("这会移走该应用保存的窗口恢复状态，可能影响未保存窗口的恢复，下次打开可能不再恢复原窗口。仅处理这个状态目录；可从废纸篓放回原路径。", "This moves the app's saved window state and may affect recovery of unsaved windows. Previous windows may not reopen next time. Only this state directory is moved; restore it from the Trash to its original path if needed.")
        default: return maintenanceText("仅移走失效链接，不移走链接目标。可从废纸篓恢复。", "Only the broken link is moved, never its target. It can be restored from the Trash.")
        }
    }
}

enum MaintenanceTaskState: Equatable {
    case idle, scanning, ready(Int), running
    case succeeded(Int), partial(succeeded: Int, failed: Int), failed(String), cancelled
}

enum MaintenanceRunOutcome: String { case succeeded, partial, failed, cancelled }

struct MaintenanceRunRecord {
    let task: MaintenanceTaskKind
    let completedAt: Date
    let outcome: MaintenanceRunOutcome
    let performedCount: Int
    let affectedURLs: [URL]
    let detail: String
}

struct MaintenanceCandidate: Identifiable {
    let url: URL
    let kind: MaintenanceTaskKind
    let reason: String
    let fingerprint: String
    var savedWindowState: SavedWindowStateReview? = nil
    var id: URL { url }
}

private struct MaintenanceScan {
    let candidates: [MaintenanceCandidate]
    let notices: [String]
}

private enum MaintenanceError: LocalizedError {
    case unsafePath, changed, noLongerInvalid, noLongerBroken
    case activeApplications([String])
    var errorDescription: String? {
        switch self {
        case .unsafePath: return "The path is outside the owned, writable user maintenance scope."
        case .changed: return "The item changed since diagnosis. Scan again before taking action."
        case .noLongerInvalid: return "The preference file is now valid; it was not moved."
        case .noLongerBroken: return "The command link now resolves; it was not moved."
        case .activeApplications(let names): return "The associated app is running; the preference file was preserved: " + names.joined(separator: ", ")
        }
    }
    @MainActor var message: String {
        let chinese: String
        switch self {
        case .unsafePath: chinese = "该路径不在用户拥有且可写的维护范围内。"
        case .changed: chinese = "项目在诊断后已发生变化，请重新扫描。"
        case .noLongerInvalid: chinese = "偏好文件现在已有效，没有移走。"
        case .noLongerBroken: chinese = "命令链接现在已能解析，没有移走。"
        case .activeApplications(let names): chinese = "关联应用正在运行，已保留偏好文件：" + names.joined(separator: "、")
        }
        return maintenanceText(chinese, errorDescription ?? "Maintenance error")
    }
}

private enum MaintenanceFilePolicy {
    static let maximumPlistSize = 8 * 1024 * 1024
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().standardizedFileURL }
    static var preferences: URL { home.appendingPathComponent("Library/Preferences", isDirectory: true) }
    static var commandRoots: [URL] { ["bin", ".local/bin", ".cargo/bin", ".npm-global/bin"].map { home.appendingPathComponent($0, isDirectory: true) } }

    static func insideHome(_ url: URL) -> Bool {
        let root = home.pathComponents, path = url.pathComponents
        return path.count > root.count && Array(path.prefix(root.count)) == root
    }
    static func attributes(_ url: URL) throws -> stat {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return info
    }
    static func owned(_ url: URL, type: mode_t) -> Bool {
        guard let info = try? attributes(url) else { return false }
        return info.st_uid == getuid() && info.st_mode & S_IFMT == type
    }
    static func permittedParent(_ parent: URL, kind: MaintenanceTaskKind) -> Bool {
        let canonical = parent.resolvingSymlinksInPath().standardizedFileURL
        guard insideHome(canonical), canonical.path == parent.standardizedFileURL.path,
              owned(canonical, type: S_IFDIR), FileManager.default.isWritableFile(atPath: canonical.path) else { return false }
        if kind == .invalidPreferences {
            return [preferences.path, preferences.appendingPathComponent("ByHost").path].contains(canonical.path)
        }
        return kind == .brokenCommandLinks && commandRoots.contains { $0.path == canonical.path }
    }
    static func fingerprint(_ url: URL, info: stat) throws -> String {
        let identity = "\(info.st_dev):\(info.st_ino):\(info.st_size):\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec)"
        if info.st_mode & S_IFMT == S_IFLNK {
            return identity + ":" + (try FileManager.default.destinationOfSymbolicLink(atPath: url.path))
        }
        guard info.st_size >= 0 && info.st_size <= maximumPlistSize else { throw MaintenanceError.changed }
        return identity + ":" + SHA256.hash(data: try boundedPlistData(url)).map { String(format: "%02x", $0) }.joined()
    }
    static func boundedPlistData(_ url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumPlistSize + 1) ?? Data()
        guard data.count <= maximumPlistSize else { throw MaintenanceError.changed }
        return data
    }
    static func validPlist(_ url: URL) throws -> Bool {
        let data = try boundedPlistData(url)
        do { _ = try PropertyListSerialization.propertyList(from: data, options: [], format: nil); return true }
        catch { return false }
    }
    static func brokenLink(_ url: URL) throws -> Bool {
        let raw = try FileManager.default.destinationOfSymbolicLink(atPath: url.path)
        let destination = raw.hasPrefix("/") ? URL(fileURLWithPath: raw) : url.deletingLastPathComponent().appendingPathComponent(raw)
        // An inaccessible target must not be classified as missing.
        var target = stat()
        if stat(destination.path, &target) == 0 { return false }
        return errno == ENOENT || errno == ENOTDIR
    }
    static func validate(_ candidate: MaintenanceCandidate) throws {
        guard permittedParent(candidate.url.deletingLastPathComponent(), kind: candidate.kind) else { throw MaintenanceError.unsafePath }
        let info = try attributes(candidate.url)
        let expected: mode_t = candidate.kind == .invalidPreferences ? S_IFREG : S_IFLNK
        guard info.st_uid == getuid(), info.st_mode & S_IFMT == expected else { throw MaintenanceError.unsafePath }
        guard try fingerprint(candidate.url, info: info) == candidate.fingerprint else { throw MaintenanceError.changed }
        if candidate.kind == .invalidPreferences {
            guard candidate.url.pathExtension.lowercased() == "plist", info.st_size <= maximumPlistSize else { throw MaintenanceError.unsafePath }
            guard try !validPlist(candidate.url) else { throw MaintenanceError.noLongerInvalid }
        } else {
            guard try brokenLink(candidate.url) else { throw MaintenanceError.noLongerBroken }
        }
    }
}

private enum MaintenanceScanner {
    static func scan(_ kind: MaintenanceTaskKind) throws -> MaintenanceScan {
        let roots = kind == .invalidPreferences
            ? [MaintenanceFilePolicy.preferences, MaintenanceFilePolicy.preferences.appendingPathComponent("ByHost")]
            : MaintenanceFilePolicy.commandRoots
        var candidates: [MaintenanceCandidate] = []
        var notices: [String] = []
        for root in roots {
            try Task.checkCancellation()
            guard FileManager.default.fileExists(atPath: root.path) else { continue }
            guard MaintenanceFilePolicy.permittedParent(root, kind: kind) else {
                notices.append(root.path + ": excluded (ownership, permissions or resolved scope)")
                continue
            }
            let children: [URL]
            do { children = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) }
            catch { notices.append(root.path + ": " + error.localizedDescription); continue }
            for url in children {
                try Task.checkCancellation()
                do {
                    let info = try MaintenanceFilePolicy.attributes(url)
                    guard info.st_uid == getuid() else { continue }
                    if kind == .invalidPreferences {
                        guard info.st_mode & S_IFMT == S_IFREG, url.pathExtension.lowercased() == "plist" else { continue }
                        guard info.st_size <= MaintenanceFilePolicy.maximumPlistSize else {
                            notices.append(url.path + ": exceeds 8 MiB diagnostic limit"); continue
                        }
                        guard try !MaintenanceFilePolicy.validPlist(url) else { continue }
                        // cfprefsd or an app may be writing: preserve a fingerprint and revalidate before Trash.
                        candidates.append(MaintenanceCandidate(url: url, kind: kind, reason: "plist", fingerprint: try MaintenanceFilePolicy.fingerprint(url, info: info)))
                    } else {
                        guard info.st_mode & S_IFMT == S_IFLNK, try MaintenanceFilePolicy.brokenLink(url) else { continue }
                        candidates.append(MaintenanceCandidate(url: url, kind: kind,
                            reason: try FileManager.default.destinationOfSymbolicLink(atPath: url.path),
                            fingerprint: try MaintenanceFilePolicy.fingerprint(url, info: info)))
                    }
                } catch { notices.append(url.path + ": " + error.localizedDescription) }
            }
        }
        return MaintenanceScan(candidates: candidates.sorted { $0.url.path < $1.url.path }, notices: notices)
    }
}

private final class MaintenanceOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private var truncated = false
    func append(_ part: Data) {
        lock.lock(); defer { lock.unlock() }
        let remaining = max(0, 65_536 - data.count)
        if part.count > remaining { truncated = true }
        data.append(part.prefix(remaining))
    }
    var wasTruncated: Bool { lock.lock(); defer { lock.unlock() }; return truncated }
    var text: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data, as: UTF8.self) }
}

private struct MaintenanceCommandResult {
    let outcome: MaintenanceRunOutcome
    let status: Int32?
    let output: String
    let timedOut: Bool
    let outputTruncated: Bool
}

private enum MaintenanceCommand {
    static func run(_ kind: MaintenanceTaskKind) async throws -> MaintenanceCommandResult {
        guard kind == .quickLookGenerators || kind == .quickLookThumbnails else { throw MaintenanceError.unsafePath }
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
        process.arguments = kind == .quickLookGenerators ? ["-r"] : ["-r", "cache"]
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe(), output = MaintenanceOutput()
        process.standardOutput = pipe
        process.standardError = pipe
        let descriptor = pipe.fileHandleForReading.fileDescriptor
        let flags = fcntl(descriptor, F_GETFL)
        guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) >= 0 else {
            let savedError = errno
            try? pipe.fileHandleForReading.close()
            try? pipe.fileHandleForWriting.close()
            throw POSIXError(POSIXErrorCode(rawValue: savedError) ?? .EIO)
        }
        // One reader owns the pipe. Polling avoids racing a readability callback at
        // subprocess exit; a final synchronous drain collects the remaining bytes.
        func drainOutput() {
            var buffer = [UInt8](repeating: 0, count: 8_192)
            // Bound each drain so a noisy subprocess cannot starve timeout/cancellation.
            for _ in 0..<32 {
                let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
                if count > 0 { output.append(Data(buffer.prefix(count))); continue }
                if count < 0 && errno == EINTR { continue }
                break // EOF or EAGAIN: no bytes are currently available.
            }
        }
        defer {
            try? pipe.fileHandleForReading.close()
            try? pipe.fileHandleForWriting.close()
        }
        try process.run()
        // Close the parent's writer so EOF is delivered after the subprocess exits.
        try? pipe.fileHandleForWriting.close()
        let deadline = Date().addingTimeInterval(20)
        var timedOut = false, cancelled = false
        while process.isRunning {
            drainOutput()
            if Task.isCancelled || Date() >= deadline {
                cancelled = Task.isCancelled
                timedOut = !cancelled
                process.terminate()
                let grace = Date().addingTimeInterval(1)
                while process.isRunning && Date() < grace { usleep(20_000) }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                break
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        process.waitUntilExit()
        drainOutput()
        let status = process.terminationStatus
        return MaintenanceCommandResult(outcome: cancelled ? .cancelled : (timedOut || status != 0 ? .failed : .succeeded),
                                        status: status, output: output.text, timedOut: timedOut, outputTruncated: output.wasTruncated)
    }
}

@MainActor
final class MaintenanceTaskController: ObservableObject {
    @Published private(set) var states: [MaintenanceTaskKind: MaintenanceTaskState] = [:]
    @Published private(set) var candidates: [MaintenanceTaskKind: [MaintenanceCandidate]] = [:]
    @Published private(set) var notices: [MaintenanceTaskKind: [String]] = [:]
    @Published private(set) var itemMessages: [URL: String] = [:]
    @Published private(set) var isBusy = false
    @Published private(set) var isBatchRunning = false
    @Published private(set) var batchCompleted = 0
    @Published private(set) var batchTotal = 0
    private var batchWork: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private var activeKind: MaintenanceTaskKind?
    private var successes: [MaintenanceTaskKind: Int] = [:]
    private var failures: [MaintenanceTaskKind: Int] = [:]

    func scan(_ kind: MaintenanceTaskKind) {
        guard !isBusy, kind.isDiagnostic else { return }
        isBusy = true; activeKind = kind; states[kind] = .scanning
        candidates[kind] = []; notices[kind] = []
        successes[kind] = 0; failures[kind] = 0
        work = Task { [weak self] in
            let worker = Task.detached(priority: .utility) {
                if kind == .oldSavedWindowStates {
                    let result = try await SavedWindowStatePolicy.scan()
                    return MaintenanceScan(candidates: result.candidates, notices: result.notices)
                }
                return try MaintenanceScanner.scan(kind)
            }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                guard let self else { return }
                if Task.isCancelled { self.states[kind] = .cancelled }
                else {
                    self.candidates[kind] = result.candidates
                    self.notices[kind] = result.notices.map { SavedWindowStatePolicy.localize(maintenanceDiagnosticMessage($0)) }
                    self.states[kind] = .ready(result.candidates.count)
                }
            } catch {
                guard let self else { return }
                self.states[kind] = error is CancellationError ? .cancelled : .failed((error as? SavedWindowStateError)?.message ?? (error as? MaintenanceError)?.message ?? error.localizedDescription)
            }
            self?.finish()
        }
    }

    func runCommand(_ kind: MaintenanceTaskKind, onResult: @escaping (MaintenanceRunRecord) -> Void) {
        guard !isBusy, !kind.isDiagnostic else { return }
        isBusy = true; activeKind = kind; states[kind] = .running
        work = Task { [weak self] in
            let worker = Task.detached(priority: .utility) { try await MaintenanceCommand.run(kind) }
            let record: MaintenanceRunRecord
            do {
                let result = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                let message = (result.timedOut ? maintenanceText("任务超过 20 秒，已终止。", "Task exceeded 20 seconds and was terminated.") : maintenanceText("命令退出状态：", "Command exit status: ") + String(result.status ?? -1))
                    + (result.output.isEmpty ? "" : "\n" + maintenanceText("命令输出（原文）：", "Command output (verbatim): ") + result.output)
                    + (result.outputTruncated ? "\n" + maintenanceText("输出已截断至 64 KiB。", "Output truncated to 64 KiB.") : "")
                record = MaintenanceRunRecord(task: kind, completedAt: Date(), outcome: result.outcome,
                    performedCount: result.outcome == .succeeded ? 1 : 0, affectedURLs: [], detail: message)
            } catch {
                record = MaintenanceRunRecord(task: kind, completedAt: Date(), outcome: error is CancellationError ? .cancelled : .failed,
                    performedCount: 0, affectedURLs: [], detail: (error as? SavedWindowStateError)?.message ?? (error as? MaintenanceError)?.message ?? error.localizedDescription)
            }
            onResult(record)
            guard let self else { return }
            self.notices[kind] = [record.detail]
            self.states[kind] = record.outcome == .cancelled ? .cancelled : record.outcome == .succeeded ? .succeeded(1) : .failed(record.detail)
            self.finish()
        }
    }

    // Called only after the UI's separate, single-item confirmation. Rechecks ownership,
    // identity, content and diagnosis; moves a broken link itself, never its destination.
    func trash(_ candidate: MaintenanceCandidate, onResult: @escaping (MaintenanceRunRecord) -> Void) {
        guard !isBusy, candidates[candidate.kind]?.contains(where: { $0.id == candidate.id && $0.fingerprint == candidate.fingerprint }) == true else { return }
        isBusy = true; activeKind = candidate.kind; states[candidate.kind] = .running
        work = Task { [weak self] in
            let worker = Task.detached(priority: .utility) {
                try Task.checkCancellation()
                if candidate.kind == .oldSavedWindowStates {
                    try await SavedWindowStatePolicy.validate(candidate)
                } else {
                    try MaintenanceFilePolicy.validate(candidate)
                }
                if candidate.kind == .invalidPreferences {
                    let owners = await MainActor.run {
                        CacheApplicationOwnership.runningOwners(of: [candidate.url.deletingPathExtension()])
                    }
                    guard owners.isEmpty else { throw MaintenanceError.activeApplications(owners.map(\.name)) }
                }
                try Task.checkCancellation()
                var trashed: NSURL?
                try FileManager.default.trashItem(at: candidate.url, resultingItemURL: &trashed)
            }
            let record: MaintenanceRunRecord
            do {
                try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                record = MaintenanceRunRecord(task: candidate.kind, completedAt: Date(), outcome: .succeeded, performedCount: 1,
                    affectedURLs: [candidate.url], detail: maintenanceText("已移入废纸篓，可从废纸篓恢复。", "Moved to the Trash; recoverable from the Trash."))
            } catch {
                record = MaintenanceRunRecord(task: candidate.kind, completedAt: Date(), outcome: error is CancellationError ? .cancelled : .failed,
                    performedCount: 0, affectedURLs: [candidate.url], detail: (error as? SavedWindowStateError)?.message ?? (error as? MaintenanceError)?.message ?? error.localizedDescription)
            }
            onResult(record)
            guard let self else { return }
            self.itemMessages[candidate.url] = record.detail
            if record.outcome == .succeeded {
                self.successes[candidate.kind, default: 0] += 1
                self.candidates[candidate.kind]?.removeAll { $0.id == candidate.id }
            } else if record.outcome == .failed { self.failures[candidate.kind, default: 0] += 1 }
            let successes = self.successes[candidate.kind, default: 0], failures = self.failures[candidate.kind, default: 0]
            if record.outcome == .cancelled { self.states[candidate.kind] = .cancelled }
            else if failures > 0 && successes > 0 { self.states[candidate.kind] = .partial(succeeded: successes, failed: failures) }
            else if failures > 0 { self.states[candidate.kind] = .failed(record.detail) }
            else { self.states[candidate.kind] = .succeeded(successes) }
            self.finish()
        }
    }

    func runBatch(_ kinds: Set<MaintenanceTaskKind>, onResult: @escaping (MaintenanceRunRecord) -> Void) {
        guard !isBusy, !isBatchRunning, !kinds.isEmpty else { return }
        let ordered = MaintenanceTaskKind.allCases.filter { kinds.contains($0) }
        isBatchRunning = true; batchCompleted = 0; batchTotal = ordered.count
        batchWork = Task { [weak self] in
            guard let self else { return }
            defer { self.isBatchRunning = false; self.batchWork = nil }
            for kind in ordered {
                guard !Task.isCancelled else { return }
                if kind.isDiagnostic { self.scan(kind) }
                else { self.runCommand(kind, onResult: onResult) }
                let operation = self.work
                await operation?.value
                self.batchCompleted += 1
            }
        }
    }

    func cancel() { batchWork?.cancel(); work?.cancel() }
    private func finish() { isBusy = false; activeKind = nil; work = nil }
    deinit { batchWork?.cancel(); work?.cancel() }
}

@MainActor private func maintenanceText(_ chinese: String, _ english: String) -> String {
    LanguageStore.shared.code.hasPrefix("zh") ? chinese : english
}

@MainActor private func maintenanceDiagnosticMessage(_ message: String) -> String {
    message
        .replacingOccurrences(of: "excluded (ownership, permissions or resolved scope)",
            with: maintenanceText("已排除（所有权、权限或实际路径不符合范围）", "excluded (ownership, permissions or resolved scope)"))
        .replacingOccurrences(of: "exceeds 8 MiB diagnostic limit",
            with: maintenanceText("超过 8 MiB 诊断限制", "exceeds 8 MiB diagnostic limit"))
}

struct MaintenanceTasksView: View {
    var onResult: (MaintenanceRunRecord) -> Void
    var onRunningChange: (Bool) -> Void = { _ in }
    @EnvironmentObject private var language: LanguageStore
    @StateObject private var controller = MaintenanceTaskController()
    @State private var pendingTrash: MaintenanceCandidate?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(maintenanceText("可审阅的维护任务", "Reviewable maintenance tasks")).font(.headline)
            Text(maintenanceText("目前接入以下 5 项，不代表全部 17 项已完成。扫描由你触发，不会自动修改。", "These five adapters cover part of the 17 task leads. Scans start on request and make no changes."))
                .font(.caption).foregroundStyle(.secondary)
            ForEach(MaintenanceTaskKind.allCases) { kind in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(kind.title).font(.headline)
                        Spacer()
                        Button(kind.isDiagnostic ? maintenanceText("扫描 / 重新扫描", "Scan / rescan") : maintenanceText("运行", "Run")) {
                            if kind.isDiagnostic { controller.scan(kind) }
                            else { controller.runCommand(kind, onResult: onResult) }
                        }.disabled(controller.isBusy)
                    }
                    Text(kind.explanation).font(.caption).foregroundStyle(.secondary)
                    Text(stateText(controller.states[kind] ?? .idle)).font(.caption)
                    ForEach(controller.notices[kind] ?? [], id: \.self) { notice in
                        Text(maintenanceDiagnosticMessage(notice))
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    ForEach(controller.candidates[kind] ?? []) { candidate in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(candidate.url.path).font(.caption.monospaced()).textSelection(.enabled)
                                if kind == .brokenCommandLinks { Text("→ " + candidate.reason).font(.caption).foregroundStyle(.secondary) }
                                if let message = controller.itemMessages[candidate.url] { Text(message).font(.caption).foregroundStyle(.orange) }
                            }
                            Spacer()
                            Button(maintenanceText("显示", "Reveal")) { NSWorkspace.shared.activateFileViewerSelecting([candidate.url]) }
                            Button(maintenanceText("移入废纸篓…", "Move to Trash…"), role: .destructive) { pendingTrash = candidate }
                                .disabled(controller.isBusy)
                        }.padding(.vertical, 5)
                    }
                }.padding(.vertical, 8)
                Divider()
            }
            if controller.isBusy {
                HStack { ProgressView().controlSize(.small); Button(maintenanceText("取消", "Cancel")) { controller.cancel() } }
            }
            Text(maintenanceText("其余任务（数据库、登录项、网络、权限等）仍需独立接入与验证。", "Database, login-item, network, permission and other tasks still need independent implementation and verification."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .id(language.code)
        .confirmationDialog(maintenanceText("仅移走这一项？", "Move only this item?"), isPresented: Binding(
            get: { pendingTrash != nil }, set: { if !$0 { pendingTrash = nil } }
        ), titleVisibility: .visible) {
            if let candidate = pendingTrash {
                Button(maintenanceText("移入废纸篓", "Move to Trash"), role: .destructive) {
                    controller.trash(candidate, onResult: onResult); pendingTrash = nil
                }
            }
            Button(maintenanceText("取消", "Cancel"), role: .cancel) { pendingTrash = nil }
        } message: {
            if let candidate = pendingTrash {
                Text(candidate.url.path + "\n" + candidate.kind.trashExplanation)
            }
        }
        .onChange(of: controller.isBusy) { _, value in onRunningChange(value) }
        .onDisappear { controller.cancel(); onRunningChange(false) }
    }

    private func stateText(_ state: MaintenanceTaskState) -> String {
        switch state {
        case .idle: return maintenanceText("尚未运行", "Not run")
        case .scanning: return maintenanceText("正在只读诊断…", "Diagnosing (read-only)…")
        case .ready(let count): return maintenanceText("待逐项审阅：", "Items to review: ") + String(count)
        case .running: return maintenanceText("正在执行…", "Running…")
        case .succeeded(let count): return maintenanceText("已完成操作：", "Completed operations: ") + String(count)
        case .partial(let succeeded, let failed): return maintenanceText("部分完成：", "Partially completed: ") + "\(succeeded) / " + maintenanceText("失败：", "failed: ") + String(failed)
        case .failed(let message): return maintenanceText("失败：", "Failed: ") + message
        case .cancelled: return maintenanceText("已取消；已完成的操作不会撤销。", "Cancelled; completed operations are not undone.")
        }
    }
}
