import Darwin
import Foundation

struct IntegratedCleanupRecipes {
    let candidates: [CleanCandidate]
    let details: [URL: CleanupRecipeCandidate]
    let issues: [String]
}

enum CleanupRecipeIntegrationError: LocalizedError {
    case ownerActive, activityUnknown, outsideCatalog, changed, incomplete

    var errorDescription: String? {
        switch self {
        case .ownerActive: return "所属工具正在运行，请退出后重新扫描。"
        case .activityUnknown: return "无法完整确认所属工具的进程状态，已保留此项。"
        case .outsideCatalog: return "此目录已不符合受支持的清理配方，已保留。"
        case .changed: return "扫描期间目录已变化，请重新扫描。"
        case .incomplete: return "缓存扫描不完整或目录结构不受支持，已保留此项。"
        }
    }
}

/// Use off the main actor. This layer reads process names for extension review
/// and file metadata for cache review; it never removes files.
enum CleanupRecipeIntegration {
    private static let owners: [CleanupRecipeOwner] = [.npm, .pnpm, .yarn, .swiftPM, .cargo, .gradle, .vscode, .cursor, .chrome, .chromium]

    /// Reuse the conservative process census for individually resolved app data.
    static func activity(for owner: CleanupRecipeOwner, runningBundleIDs: Set<String>) -> CleanupOwnerActivity {
        ProcessNames.capture().activity(for: owner, runningBundleIDs: runningBundleIDs)
    }

    private struct ProcessNames {
        let names: Set<String>
        let complete: Bool

        static func capture() -> ProcessNames {
            // Only this user's processes are relevant to user-owned cache paths.
            // Reserve headroom, then confirm that the kernel did not fill/truncate
            // the buffer. Any unrecognized name read prevents an inactive verdict.
            let required = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), nil, 0)
            guard required > 0 else { return .init(names: [], complete: false) }
            let width = MemoryLayout<pid_t>.stride
            let count = Int(required) / width + 256
            guard count < 1_000_000 else { return .init(names: [], complete: false) }
            var pids = [pid_t](repeating: 0, count: count)
            let capacity = count * width
            let written = pids.withUnsafeMutableBytes {
                proc_listpids(UInt32(PROC_UID_ONLY), getuid(), $0.baseAddress, Int32($0.count))
            }
            guard written > 0, Int(written) < capacity, Int(written) % width == 0 else {
                return .init(names: [], complete: false)
            }
            let populated = pids.prefix(Int(written) / width).filter { $0 > 0 }
            var names = Set<String>()
            var complete = Set(populated).count == populated.count && populated.contains(getpid())
            for pid in populated {
                if Task.isCancelled { return .init(names: names, complete: false) }
                var bytes = [CChar](repeating: 0, count: 4096)
                let length = bytes.withUnsafeMutableBytes { proc_name(pid, $0.baseAddress, UInt32($0.count)) }
                let shortName: String?
                if length > 0, Int(length) < bytes.count - 1,
                   let end = bytes.firstIndex(of: 0), end > 0, end < 31 {
                    shortName = String(bytes: bytes.prefix(end).map { UInt8(bitPattern: $0) }, encoding: .utf8)
                } else {
                    shortName = nil
                }
                if let shortName, !shortName.isEmpty { names.insert(shortName.lowercased()); continue }
                // pbi_name can truncate at 31 bytes. Read only the executable
                // path's basename to disambiguate; command arguments stay unread.
                switch executableName(pid) {
                case .name(let name): names.insert(name.lowercased())
                case .exited: continue
                case .unknown: complete = false
                }
            }
            let neededAfter = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), nil, 0)
            if neededAfter <= 0 || Int(neededAfter) >= capacity { complete = false }
            return .init(names: names, complete: complete)
        }

        private enum ExecutableName { case name(String), exited, unknown }

        private static func executableName(_ pid: pid_t) -> ExecutableName {
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            let length = path.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
            let pathError = errno
            if length > 0, Int(length) < path.count - 1,
               let end = path.firstIndex(of: 0), end > 0, end < path.count - 1,
               let fullPath = String(bytes: path.prefix(end).map { UInt8(bitPattern: $0) }, encoding: .utf8),
               fullPath.hasPrefix("/") {
                let name = URL(fileURLWithPath: fullPath).lastPathComponent
                if !name.isEmpty { return .name(name) }
            }
            if length <= 0 && pathError == ESRCH { return .exited }
            // Processes may exit between enumeration and either metadata call.
            // Signal 0 checks existence only; it sends no signal to the process.
            if kill(pid, 0) == -1 && errno == ESRCH { return .exited }
            return .unknown
        }

        func activity(for owner: CleanupRecipeOwner, runningBundleIDs: Set<String>) -> CleanupOwnerActivity {
            let bundles = Set(runningBundleIDs.map { $0.lowercased() })
            if owner.bundleIDs.contains(where: { id in
                let id = id.lowercased()
                return bundles.contains(where: { $0 == id || $0.hasPrefix(id + ".") })
            }) { return .active }
            var identifiers = Set(owner.processNames.map { $0.lowercased() })
            switch owner.id {
            case "npm", "pnpm", "yarn": identifiers.formUnion(["node", "nodejs", "corepack"])
            case "swiftpm": identifiers.formUnion(["swiftc", "swift-frontend", "swift-driver", "swift-package", "swift-build", "sourcekit-lsp"])
            case "cargo": identifiers.formUnion(["cargo", "rustc", "rust-analyzer"])
            case "gradle": identifiers.formUnion(["java", "gradle", "gradle-daemon"])
            default: break
            }
            if names.contains(where: { name in
                identifiers.contains(where: { name == $0 || name.hasPrefix($0 + " (") || name.hasPrefix($0 + " helper") })
                    || owner.id == "cargo" && name.hasPrefix("rust-analyzer-")
                    || owner.id == "swiftpm" && name.hasPrefix("swift-frontend")
            }) { return .active }
            return complete ? .inactiveVerified : .unknown
        }
    }

    static func integrate(existing: [CleanCandidate], runningBundleIDs: Set<String>) throws -> IntegratedCleanupRecipes {
        try Task.checkCancellation()
        let snapshot = ProcessNames.capture()
        try Task.checkCancellation()
        let activity = Dictionary(uniqueKeysWithValues: owners.map { ($0.id, snapshot.activity(for: $0, runningBundleIDs: runningBundleIDs)) })
        // Do not exclude generic ancestors here: specific recipes own the overlap.
        let cacheActivity = Dictionary(uniqueKeysWithValues: owners.map { ($0.id, CleanupOwnerActivity.inactiveVerified) })
        let scan = try CleanupRecipeScanner.scan(activityByOwnerID: cacheActivity)
        let issues = scan.issues.map { "\($0.path): \($0.code)" }

        var details: [URL: CleanupRecipeCandidate] = [:]
        var additions: [CleanCandidate] = []

        for recipe in scan.candidates {
            try Task.checkCancellation()
            details[recipe.url] = recipe
            let state: CleanupOwnerActivity = recipe.risk == .obsoleteExtension ? (activity[recipe.owner.id] ?? .unknown) : .inactiveVerified
            var review: CacheTreeReview?
            var issue: String?
            switch state {
            case .active: issue = CleanupRecipeIntegrationError.ownerActive.localizedDescription
            case .unknown: issue = CleanupRecipeIntegrationError.activityUnknown.localizedDescription
            case .inactiveVerified:
                if !recipe.isReviewable {
                    issue = CleanupRecipeIntegrationError.incomplete.localizedDescription
                } else {
                    do {
                        let captured = try CacheTreeReview.capture(recipe.url)
                        let currentModified = (try FileManager.default.attributesOfItem(atPath: recipe.url.path))[.modificationDate] as? Date
                        guard captured.size == recipe.size, currentModified == recipe.modifiedAt else {
                            throw CleanupRecipeIntegrationError.changed
                        }
                        review = captured
                    } catch is CancellationError { throw CancellationError() }
                    catch {
                        issue = (error as? CleanupRecipeIntegrationError)?.localizedDescription ?? "无法完整审阅目录，已保留此项。"
                    }
                }
            }
            additions.append(.init(url: recipe.url, category: recipe.risk == .browserCache ? "App 缓存与日志" : "开发工具", size: recipe.size, modifiedAt: recipe.modifiedAt,
                                   isInUse: state != .inactiveVerified, review: review, scanIssue: issue))
        }
        // Removing both ancestor and descendant generic entries avoids double
        // accounting and prevents generic review from bypassing a blocked recipe.
        let recipePaths = additions.map { $0.url.standardizedFileURL.path }
        let generic = existing.filter { item in
            let path = item.url.standardizedFileURL.path
            return !CleanupRecipeScanner.isBrowserCacheContainer(item.url) && !recipePaths.contains { overlaps(path, $0) }
        }
        return .init(candidates: (generic + additions).sorted { $0.size > $1.size }, details: details, issues: issues)
    }

    /// Only extension removal requires an inactive editor. Rebuildable caches
    /// are checked for actual file use immediately before moving to Trash.
    static func activeURLs(details: [URL: CleanupRecipeCandidate], runningBundleIDs: Set<String>, recommendedCandidates: [CleanCandidate] = []) -> Set<URL> {
        let snapshot = ProcessNames.capture()
        return Set(details.compactMap { url, candidate in
            guard candidate.risk == .obsoleteExtension else { return nil }
            return snapshot.activity(for: candidate.owner, runningBundleIDs: runningBundleIDs) == .inactiveVerified ? nil : url
        })
    }

    /// Re-runs the complete read-only catalog, including the full extensions.json
    /// registration and newer-version grouping checks for obsolete extensions.
    /// Caller must separately compare its CacheTreeReview immediately before Trash.
    static func validateBeforeTrash(_ original: CleanupRecipeCandidate, runningBundleIDs: Set<String>) throws {
        try Task.checkCancellation()
        guard original.isReviewable, original.ownerActivity == .inactiveVerified else {
            throw CleanupRecipeIntegrationError.incomplete
        }
        if original.risk == .obsoleteExtension {
            try requireInactive(original.owner, snapshot: ProcessNames.capture(), runningBundleIDs: runningBundleIDs)
        }
        let ownersActivity = Dictionary(uniqueKeysWithValues: owners.map { ($0.id, CleanupOwnerActivity.inactiveVerified) })
        let scan = try CleanupRecipeScanner.scan(activityByOwnerID: ownersActivity, onlyRecipeID: original.recipeID, reviewingURL: original.url)
        guard let current = scan.candidates.first(where: { $0.url == original.url && $0.recipeID == original.recipeID }),
              current.owner.id == original.owner.id, current.risk == original.risk,
              current.extensionID == original.extensionID, current.extensionVersion == original.extensionVersion else {
            throw CleanupRecipeIntegrationError.outsideCatalog
        }
        guard current.isReviewable else {
            throw CleanupRecipeIntegrationError.incomplete
        }
        guard current.size == original.size, current.modifiedAt == original.modifiedAt else {
            throw CleanupRecipeIntegrationError.changed
        }
        try Task.checkCancellation()
        if current.risk == .obsoleteExtension {
            try requireInactive(current.owner, snapshot: ProcessNames.capture(), runningBundleIDs: runningBundleIDs)
        }
    }

    private static func requireInactive(_ owner: CleanupRecipeOwner, snapshot: ProcessNames, runningBundleIDs: Set<String>) throws {
        switch snapshot.activity(for: owner, runningBundleIDs: runningBundleIDs) {
        case .active: throw CleanupRecipeIntegrationError.ownerActive
        case .unknown: throw CleanupRecipeIntegrationError.activityUnknown
        case .inactiveVerified: break
        }
    }

    private static func overlaps(_ a: String, _ b: String) -> Bool {
        a == b || a.hasPrefix(b + "/") || b.hasPrefix(a + "/")
    }
}
