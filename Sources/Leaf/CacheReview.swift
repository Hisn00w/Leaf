import AppKit
import CryptoKit
import Foundation

struct CacheTreeReview: Hashable, Sendable {
    let size: Int64
    let itemCount: Int
    let digest: Data

    /// Hash metadata, never file contents. XOR makes the digest independent of enumeration order.
    static func capture(_ root: URL) throws -> CacheTreeReview {
        let fm = FileManager.default
        let root = root.standardizedFileURL
        guard root.resolvingSymlinksInPath().path == root.path else { throw CacheReviewError.changed }
        var digest = [UInt8](repeating: 0, count: 32)
        var count = 0
        var size: Int64 = 0
        let started = ContinuousClock.now
        func include(_ url: URL) throws {
            try Task.checkCancellation()
            // A large cache must not monopolize the scan indefinitely. An
            // incomplete review never makes a candidate eligible for cleanup.
            guard count < 100_000, started.duration(to: .now) < .seconds(5) else {
                throw CacheReviewError.scanLimit
            }
            let attributes = try fm.attributesOfItem(atPath: url.path)
            guard let type = attributes[.type] as? FileAttributeType,
                  let inode = attributes[.systemFileNumber] as? NSNumber,
                  let modified = attributes[.modificationDate] as? Date else { throw CacheReviewError.unreadable }
            let bytes = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            let relative = String(url.path.dropFirst(root.path.count))
            let identity = "\(relative.utf8.count):\(relative)|\(type.rawValue)|\(inode)|\(bytes)|\(modified.timeIntervalSince1970.bitPattern)"
            for (index, byte) in SHA256.hash(data: Data(identity.utf8)).enumerated() { digest[index] ^= byte }
            count += 1
            if type == .typeRegular { size += bytes }
        }
        try include(root)
        let attributes = try fm.attributesOfItem(atPath: root.path)
        if attributes[.type] as? FileAttributeType == .typeDirectory {
            var failure: Error?
            guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey], errorHandler: { _, error in failure = error; return false }) else {
                throw CacheReviewError.unreadable
            }
            for case let child as URL in walker {
                let values = try child.resourceValues(forKeys: [.isSymbolicLinkKey])
                if values.isSymbolicLink == true { walker.skipDescendants() }
                try include(child)
            }
            if let failure { throw failure }
        }
        return CacheTreeReview(size: size, itemCount: count, digest: Data(digest))
    }
}

enum CacheReviewError: LocalizedError {
    case changed, unreadable, activeApplication, outsideCatalog, scanLimit

    var errorDescription: String? {
        switch self {
        case .scanLimit: "目录审阅超过时间或条目上限，已保留。"
        case .changed: "Directory changed; preserved."
        case .unreadable: "Directory could not be fully reviewed; preserved."
        case .activeApplication: "Application is active; preserved."
        case .outsideCatalog: "Path is outside the reviewed catalog; preserved."
        }
    }
}

struct RunningCacheApplication: Identifiable, Hashable {
    let id: Int32
    let bundleID: String
    let name: String
    let launchDate: Date?
    let canRequestQuit: Bool
}

enum CacheApplicationOwnership {
    private static let aliases: [(Set<String>, [String])] = [
        (["com.apple.dt.xcode"], ["/library/developer/xcode/deriveddata", "/library/developer/coresimulator/caches", "/library/caches/org.swift.swiftpm", "/.swiftpm/cache"]),
        (["com.google.chrome", "com.google.chrome.beta", "com.google.chrome.dev", "com.google.chrome.canary", "com.google.chrome.fortesting"], ["/library/caches/google/chrome", "/library/caches/google/chrome beta", "/library/caches/google/chrome dev", "/library/caches/google/chrome canary", "/library/caches/google/chrome for testing", "/library/caches/com.google.chrome"]),
        (["org.chromium.chromium"], ["/library/caches/chromium"]),
        (["org.mozilla.firefox"], ["/library/caches/firefox", "/library/caches/org.mozilla.firefox"]),
        (["com.microsoft.vscode"], ["/.vscode/extensions", "/library/caches/com.microsoft.vscode", "/library/application support/code/cache", "/library/application support/code/cacheddata", "/library/application support/code/code cache", "/library/application support/code/gpucache", "/library/application support/code/service worker/cachestorage", "/library/application support/code - insiders/cache", "/library/application support/code - insiders/cacheddata", "/library/application support/code - insiders/code cache", "/library/application support/code - insiders/gpucache", "/library/application support/code - insiders/service worker/cachestorage"]),
        (["com.todesktop.230313mzl4w4u92"], ["/.cursor/extensions", "/library/caches/cursor"])
    ]

    static func matches(_ url: URL, bundleID: String, name: String) -> Bool {
        let path = url.standardizedFileURL.path.lowercased()
        let leaf = url.lastPathComponent.lowercased()
        let bundle = bundleID.lowercased()
        // The app and its updater have separate lifetimes. Opening Cursor/Code
        // alone does not mean its downloaded installer cache is in use.
        if let updater = CleanRecommendation.updaterOwner(for: url) {
            return bundle == leaf || updater.processNames.contains { $0.lowercased() == name.lowercased() }
        }
        if !bundle.isEmpty && (leaf == bundle || leaf.hasPrefix(bundle + ".")) { return true }
        let components = url.standardizedFileURL.pathComponents.map { $0.lowercased() }
        if let containersIndex = components.firstIndex(of: "containers"),
           components.count > containersIndex + 4,
           components[containersIndex + 1] == bundle,
           Array(components[(containersIndex + 2)...(containersIndex + 4)]) == ["data", "library", "caches"] {
            return true
        }
        let normalizedName = name.lowercased().filter { $0.isLetter || $0.isNumber }
        let normalizedLeaf = leaf.filter { $0.isLetter || $0.isNumber }
        if normalizedName.count >= 3 && normalizedName == normalizedLeaf { return true }
        return aliases.contains { ids, suffixes in
            ids.contains(bundle) && suffixes.contains { suffix in path.hasSuffix(suffix) || path.contains(suffix + "/") }
        }
    }

    @MainActor static func runningOwners(of urls: [URL]) -> [RunningCacheApplication] {
        let protected: Set<String> = ["com.apple.finder", "com.apple.dock", "com.apple.systemuiserver", "com.apple.loginwindow", "com.apple.controlcenter", "com.apple.notificationcenterui", Bundle.main.bundleIdentifier ?? "com.leaf.mac"]
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated, let bundleID = app.bundleIdentifier,
                  urls.contains(where: { matches($0, bundleID: bundleID, name: app.localizedName ?? "") }) else { return nil }
            return RunningCacheApplication(id: app.processIdentifier, bundleID: bundleID,
                name: app.localizedName ?? bundleID, launchDate: app.launchDate,
                canRequestQuit: app.activationPolicy == .regular && app.processIdentifier != ProcessInfo.processInfo.processIdentifier && !protected.contains(bundleID.lowercased()))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    @MainActor static func requestNormalQuit(_ reviewed: RunningCacheApplication) -> Bool {
        guard reviewed.canRequestQuit,
              let current = NSRunningApplication(processIdentifier: reviewed.id),
              current.bundleIdentifier == reviewed.bundleID, current.launchDate == reviewed.launchDate,
              current.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return false }
        return current.terminate()
    }
}

struct CacheCleanupItemResult: Identifiable {
    enum Outcome { case moved, changed, active, failed, cancelled, excluded }
    let id = UUID()
    let url: URL
    let bytes: Int64
    let outcome: Outcome
    var error: String? = nil
}

struct CacheCleanupSummary {
    let movedCount: Int
    let untouchedCount: Int
    let movedBytes: Int64
    let wasCancelled: Bool

    init(results: [CacheCleanupItemResult]) {
        let moved = results.filter { $0.outcome == .moved }
        movedCount = moved.count
        untouchedCount = results.count - moved.count
        movedBytes = moved.reduce(Int64(0)) { total, result in
            let bytes = max(0, result.bytes)
            return total > Int64.max - bytes ? Int64.max : total + bytes
        }
        wasCancelled = results.contains { $0.outcome == .cancelled }
    }
}

struct CacheScanSnapshot {
    let candidates: [CleanCandidate]
    let recipes: [URL: CleanupRecipeCandidate]
    let issues: [String]
}
