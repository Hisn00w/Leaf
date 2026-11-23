import AppKit
import CryptoKit
import Darwin
import Foundation

/// Leaf's independent policy. Mole's resource names establish the feature,
/// not this 30-day threshold or its directory/ownership rules.
struct SavedWindowStateReview {
    let owner: CleanupRecipeOwner
    let applicationURL: URL
    let latestModification: Date
    let size: Int64
}

enum SavedWindowStateError: String, LocalizedError {
    case unsafe = "Saved state path, ownership or file type is not supported; preserved."
    case changed = "Saved state changed since review; scan again."
    case recent = "Saved state was updated within 30 days; preserved."
    case unknownOwner = "Saved state application ownership could not be confirmed; preserved."
    case active = "Saved state application is running; preserved."
    case unknownActivity = "Application process status is incomplete; saved state preserved."
    case limit = "Saved state review exceeded 10,000 entries or 5 seconds; preserved."
    case catalogLimit = "Saved state discovery exceeded 1,000 entries or 30 seconds; remaining items preserved."
    var errorDescription: String? { rawValue }

    @MainActor var message: String {
        SavedWindowStatePolicy.localize(rawValue)
    }
}

enum SavedWindowStatePolicy {
    private static let age: TimeInterval = 30 * 86_400
    private static var root: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Saved Application State", isDirectory: true).standardizedFileURL
    }

    private struct Tree {
        let fingerprint: String
        let latest: Date
        let size: Int64
    }

    private static func attributes(_ url: URL) throws -> stat {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return info
    }

    private static func requireRoot() throws {
        let info = try attributes(root)
        guard info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFDIR,
              root.resolvingSymlinksInPath().path == root.path,
              FileManager.default.isReadableFile(atPath: root.path),
              FileManager.default.isWritableFile(atPath: root.path) else { throw SavedWindowStateError.unsafe }
    }

    private static func bundleID(_ url: URL) throws -> String {
        guard url.deletingLastPathComponent().path == root.path,
              url.lastPathComponent.hasSuffix(".savedState") else { throw SavedWindowStateError.unsafe }
        let identifier = String(url.lastPathComponent.dropLast(".savedState".count))
        guard identifier.contains("."), identifier.count <= 255,
              identifier.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-" }) else {
            throw SavedWindowStateError.unknownOwner
        }
        return identifier
    }

    private static func tree(_ url: URL) throws -> Tree {
        try requireRoot()
        _ = try bundleID(url)
        guard url.resolvingSymlinksInPath().path == url.path else { throw SavedWindowStateError.unsafe }
        let start = ContinuousClock.now
        var identities: [String] = []
        var latest = Date.distantPast
        var size: Int64 = 0
        func include(_ child: URL, isRoot: Bool = false) throws {
            try Task.checkCancellation()
            guard identities.count < 10_000, start.duration(to: .now) < .seconds(5) else { throw SavedWindowStateError.limit }
            let info = try attributes(child)
            let type = info.st_mode & S_IFMT
            guard info.st_uid == getuid(), type == S_IFDIR || type == S_IFREG,
                  !isRoot || type == S_IFDIR,
                  type != S_IFREG || info.st_nlink == 1,
                  FileManager.default.isReadableFile(atPath: child.path) else { throw SavedWindowStateError.unsafe }
            let modified = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9)
            latest = max(latest, modified)
            if type == S_IFREG {
                guard info.st_size >= 0, size <= Int64.max - Int64(info.st_size) else { throw SavedWindowStateError.unsafe }
                size += Int64(info.st_size)
            }
            let relative = String(child.path.dropFirst(url.path.count))
            identities.append("\(relative.utf8.count):\(relative)|\(info.st_dev):\(info.st_ino):\(info.st_mode):\(info.st_uid):\(info.st_size):\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec):\(info.st_ctimespec.tv_sec):\(info.st_ctimespec.tv_nsec)")
        }
        try include(url, isRoot: true)
        var failure: Error?
        guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, errorHandler: { _, error in failure = error; return false }) else { throw SavedWindowStateError.unsafe }
        for case let child as URL in walker { try include(child) }
        if let failure { throw failure }
        // A root replaced during enumeration must not produce an eligible review.
        guard url.resolvingSymlinksInPath().path == url.path else { throw SavedWindowStateError.changed }
        let finalRoot = try attributes(url)
        guard let initialRoot = identities.first,
              initialRoot == "0:|\(finalRoot.st_dev):\(finalRoot.st_ino):\(finalRoot.st_mode):\(finalRoot.st_uid):\(finalRoot.st_size):\(finalRoot.st_mtimespec.tv_sec):\(finalRoot.st_mtimespec.tv_nsec):\(finalRoot.st_ctimespec.tv_sec):\(finalRoot.st_ctimespec.tv_nsec)" else {
            throw SavedWindowStateError.changed
        }
        var digest = SHA256()
        for identity in identities.sorted() {
            digest.update(data: Data((identity + "\n").utf8))
        }
        return Tree(fingerprint: digest.finalize().map { String(format: "%02x", $0) }.joined(), latest: latest, size: size)
    }

    @MainActor private static func resolve(_ identifier: String) throws -> (CleanupRecipeOwner, URL, Set<String>) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier),
              let bundle = Bundle(url: url), bundle.bundleIdentifier == identifier,
              let executable = bundle.executableURL, !executable.lastPathComponent.isEmpty else { throw SavedWindowStateError.unknownOwner }
        let owner = CleanupRecipeOwner(id: "saved-state-" + identifier, displayName: bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? url.deletingPathExtension().lastPathComponent,
            bundleIDs: [identifier], processNames: [executable.lastPathComponent])
        let running = Set(NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }.compactMap(\.bundleIdentifier))
        return (owner, url.standardizedFileURL, running)
    }

    private static func requireInactive(_ owner: CleanupRecipeOwner, running: Set<String>) throws {
        switch CleanupRecipeIntegration.activity(for: owner, runningBundleIDs: running) {
        case .active: throw SavedWindowStateError.active
        case .unknown: throw SavedWindowStateError.unknownActivity
        case .inactiveVerified: break
        }
    }

    static func scan() async throws -> (candidates: [MaintenanceCandidate], notices: [String]) {
        var candidates: [MaintenanceCandidate] = []
        var notices: [String] = []
        do { try requireRoot() }
        catch let error as POSIXError where error.code == .ENOENT { return ([], []) }
        catch { return ([], [root.path + ": " + error.localizedDescription]) }
        let children = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
        guard children.count <= 1_000 else { throw SavedWindowStateError.catalogLimit }
        let started = ContinuousClock.now
        for url in children where url.lastPathComponent.hasSuffix(".savedState") {
            try Task.checkCancellation()
            guard started.duration(to: .now) < .seconds(30) else {
                notices.append(root.path + ": " + SavedWindowStateError.catalogLimit.rawValue)
                break
            }
            do {
                let identifier = try bundleID(url)
                let captured = try tree(url)
                guard captured.latest < Date().addingTimeInterval(-age) else { continue }
                let (owner, application, running) = try await MainActor.run { try resolve(identifier) }
                try requireInactive(owner, running: running)
                candidates.append(MaintenanceCandidate(url: url, kind: .oldSavedWindowStates, reason: owner.displayName,
                    fingerprint: captured.fingerprint, savedWindowState: .init(owner: owner, applicationURL: application, latestModification: captured.latest, size: captured.size)))
            } catch is CancellationError { throw CancellationError() }
            catch { notices.append(url.path + ": " + error.localizedDescription) }
        }
        return (candidates, notices)
    }

    static func validate(_ candidate: MaintenanceCandidate) async throws {
        guard candidate.kind == .oldSavedWindowStates, let reviewed = candidate.savedWindowState else { throw SavedWindowStateError.unsafe }
        let identifier = try bundleID(candidate.url)
        let (owner, application, running) = try await MainActor.run { try resolve(identifier) }
        guard owner == reviewed.owner, application == reviewed.applicationURL else { throw SavedWindowStateError.unknownOwner }
        try requireInactive(owner, running: running)
        let captured = try tree(candidate.url)
        guard captured.fingerprint == candidate.fingerprint, captured.size == reviewed.size,
              captured.latest == reviewed.latestModification else { throw SavedWindowStateError.changed }
        guard captured.latest < Date().addingTimeInterval(-age) else { throw SavedWindowStateError.recent }
        let (currentOwner, currentApplication, currentRunning) = try await MainActor.run { try resolve(identifier) }
        guard currentOwner == owner, currentApplication == application else { throw SavedWindowStateError.unknownOwner }
        try requireInactive(currentOwner, running: currentRunning)
        try Task.checkCancellation()
    }

    @MainActor static func localize(_ message: String) -> String {
        guard LanguageStore.shared.code.hasPrefix("zh") else { return message }
        let translations: [SavedWindowStateError: String] = [
            .unsafe: "窗口状态的路径、所有权或文件类型不受支持，已保留。",
            .changed: "窗口状态在审阅后发生变化，请重新扫描。",
            .recent: "窗口状态在 30 天内更新过，已保留。",
            .unknownOwner: "无法确认窗口状态所属的应用，已保留。",
            .active: "窗口状态所属应用正在运行，已保留。",
            .unknownActivity: "应用进程状态读取不完整，已保留窗口状态。",
            .limit: "窗口状态审阅超过 10,000 项或 5 秒限制，已保留。",
            .catalogLimit: "窗口状态目录发现超过 1,000 项或 30 秒限制，其余项目已保留。"
        ]
        return translations.reduce(message) { $0.replacingOccurrences(of: $1.key.rawValue, with: $1.value) }
    }
}
