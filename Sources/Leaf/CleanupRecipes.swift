import Foundation

/// Independently defined cleanup boundaries. These recipes are not observations of
/// Mole's native implementation. No command execution or deletion occurs here.
/// Reference boundaries:
/// https://docs.npmjs.com/cli/cache/
/// https://pnpm.io/settings#store-dir
/// https://yarnpkg.com/configuration/yarnrc#globalFolder
/// https://doc.rust-lang.org/cargo/guide/cargo-home.html
/// https://docs.gradle.org/current/userguide/directory_layout.html
/// https://github.com/swiftlang/swift-package-manager/blob/main/Sources/SourceControl/RepositoryManager.swift
struct CleanupRecipeOwner: Hashable, Sendable {
    let id: String
    let displayName: String
    let bundleIDs: Set<String>
    let processNames: Set<String>

    static let npm = Self(id: "npm", displayName: "npm", bundleIDs: [], processNames: ["npm", "node", "npx"])
    static let pnpm = Self(id: "pnpm", displayName: "pnpm", bundleIDs: [], processNames: ["pnpm", "node", "pnpx"])
    static let yarn = Self(id: "yarn", displayName: "Yarn", bundleIDs: [], processNames: ["yarn", "node", "yarnpkg"])
    static let swiftPM = Self(id: "swiftpm", displayName: "SwiftPM", bundleIDs: ["com.apple.dt.Xcode"], processNames: ["swift", "swift-package", "swift-build", "xcodebuild", "XCBBuildService"])
    static let cargo = Self(id: "cargo", displayName: "Cargo", bundleIDs: [], processNames: ["cargo", "rustc", "rust-analyzer"])
    static let gradle = Self(id: "gradle", displayName: "Gradle", bundleIDs: ["com.google.android.studio"], processNames: ["gradle", "gradle-daemon", "java"])
    static let vscode = Self(id: "vscode", displayName: "Visual Studio Code", bundleIDs: ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"], processNames: ["Code", "Code Helper", "code"])
    static let cursor = Self(id: "cursor", displayName: "Grok Build", bundleIDs: ["com.todesktop.230313mzl4w4u92"], processNames: ["Cursor", "Cursor Helper", "cursor"])
    static let chrome = Self(id: "chrome", displayName: "Google Chrome", bundleIDs: ["com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary", "com.google.Chrome.forTesting"], processNames: ["Google Chrome", "Google Chrome Beta", "Google Chrome Dev", "Google Chrome Canary", "Google Chrome for Testing", "chrome-headless-shell", "headless_shell"])
    static let chromium = Self(id: "chromium", displayName: "Chromium", bundleIDs: ["org.chromium.Chromium"], processNames: ["Chromium"])
}

enum CleanupOwnerActivity: Sendable {
    case active
    /// The caller must establish this using a complete enough process/app snapshot.
    /// Absence from NSWorkspace.runningApplications alone cannot rule out CLI tools.
    case inactiveVerified
    case unknown
}

struct CleanupRecipeCandidate: Identifiable, Sendable {
    enum Risk: String, Sendable {
        case rebuildCache = "rebuild-cache"
        case downloadAgain = "download-again"
        case sharedPackageStore = "shared-package-store"
        case obsoleteExtension = "obsolete-extension"
        case browserCache = "browser-cache"
    }
    enum Recommendation: String, Sendable { case recommended, review, blocked }

    let recipeID: String
    let url: URL
    let owner: CleanupRecipeOwner
    let ownerActivity: CleanupOwnerActivity
    let risk: Risk
    let recommendation: Recommendation
    let size: Int64
    let modifiedAt: Date?
    let unreadableItemCount: Int
    let skippedSymbolicLinkCount: Int
    let requiresNetworkForRegeneration: Bool
    /// Stable machine-readable reasons; localize in the presentation layer.
    let reasonCodes: [String]
    /// Non-nil for old extension copies. Never includes the retained latest copy.
    let extensionID: String?
    let extensionVersion: String?
    var id: String { recipeID + ":" + url.path }
    var isPartial: Bool { unreadableItemCount > 0 }
    /// pnpm stores may contain internal symlinks. Moving the whole versioned
    /// store preserves each link as a link; scans and reviews never follow it.
    var permitsUnfollowedSymbolicLinks: Bool { recipeID == "pnpm.versioned-store.v1" }
    var isReviewable: Bool {
        recommendation != .blocked && !isPartial &&
            (skippedSymbolicLinkCount == 0 || permitsUnfollowedSymbolicLinks)
    }
    /// This is scan-time eligibility, not a deletion authorization. Revalidate the
    /// path, ownership, activity, exclusions and version inventory before mutation.
    var isEligibleForReview: Bool { recommendation != .blocked }
}

struct CleanupRecipeScanResult: Sendable {
    struct Issue: Sendable {
        let path: String
        let code: String
    }
    let candidates: [CleanupRecipeCandidate]
    let issues: [Issue]
}

enum CleanupRecipeScanner {
    // Chromium documents this macOS cache tree separately from Application
    // Support, which contains cookies, history, bookmarks and other profile data.
    // https://chromium.googlesource.com/chromium/src/+/HEAD/docs/user_data_dir.md
    private static let browserRoots: [(String, CleanupRecipeOwner)] = [
        ("Library/Caches/Google/Chrome", .chrome),
        ("Library/Caches/Google/Chrome Beta", .chrome),
        ("Library/Caches/Google/Chrome Dev", .chrome),
        ("Library/Caches/Google/Chrome Canary", .chrome),
        ("Library/Caches/Google/Chrome for Testing", .chrome),
        ("Library/Caches/Chromium", .chromium)
    ]

    /// A generic ancestor must not bypass a narrower browser-cache recipe,
    /// including when its child is unreadable, a symlink or currently active.
    static func isBrowserCacheContainer(_ url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let path = url.standardizedFileURL.path
        return browserRoots.contains { relative, _ in
            let root = home.appendingPathComponent(relative).standardizedFileURL.path
            return root == path || root.hasPrefix(path + "/")
        }
    }

    private struct Definition {
        let id: String
        let relativePath: String
        let owner: CleanupRecipeOwner
        let risk: CleanupRecipeCandidate.Risk
        let network: Bool
    }

    /// Fixed default locations only. Custom npmrc/yarnrc, environment overrides,
    /// other volumes, project-local .yarn/cache, node_modules and project sources
    /// are intentionally outside this scanner's discovery boundary.
    private static let definitions: [Definition] = [
        .init(id: "npm.content-cache.v1", relativePath: ".npm/_cacache", owner: .npm, risk: .downloadAgain, network: true),
        .init(id: "yarn.classic.v6-cache.v1", relativePath: "Library/Caches/Yarn/v6", owner: .yarn, risk: .sharedPackageStore, network: true),
        .init(id: "yarn.berry.global-cache.v1", relativePath: ".yarn/berry/cache", owner: .yarn, risk: .sharedPackageStore, network: true),
        .init(id: "swiftpm.repositories.v1", relativePath: "Library/Caches/org.swift.swiftpm/repositories", owner: .swiftPM, risk: .downloadAgain, network: true),
        .init(id: "swiftpm.artifacts.v1", relativePath: "Library/Caches/org.swift.swiftpm/artifacts", owner: .swiftPM, risk: .downloadAgain, network: true),
        .init(id: "cargo.registry-archives.v1", relativePath: ".cargo/registry/cache", owner: .cargo, risk: .downloadAgain, network: true),
        .init(id: "cargo.registry-extracted.v1", relativePath: ".cargo/registry/src", owner: .cargo, risk: .rebuildCache, network: true),
        .init(id: "gradle.caches.v1", relativePath: ".gradle/caches", owner: .gradle, risk: .downloadAgain, network: true),
        .init(id: "vscode.cache.v1", relativePath: "Library/Application Support/Code/Cache", owner: .vscode, risk: .rebuildCache, network: false),
        .init(id: "vscode.cached-data.v1", relativePath: "Library/Application Support/Code/CachedData", owner: .vscode, risk: .rebuildCache, network: false),
        .init(id: "vscode.code-cache.v1", relativePath: "Library/Application Support/Code/Code Cache", owner: .vscode, risk: .rebuildCache, network: false),
        .init(id: "vscode.gpu-cache.v1", relativePath: "Library/Application Support/Code/GPUCache", owner: .vscode, risk: .rebuildCache, network: false),
        .init(id: "vscode.webview-cache.v1", relativePath: "Library/Application Support/Code/Service Worker/CacheStorage", owner: .vscode, risk: .rebuildCache, network: false),
        .init(id: "vscode.insiders.cache.v1", relativePath: "Library/Application Support/Code - Insiders/Cache", owner: .vscode, risk: .rebuildCache, network: false),
        .init(id: "vscode.insiders.cached-data.v1", relativePath: "Library/Application Support/Code - Insiders/CachedData", owner: .vscode, risk: .rebuildCache, network: false),
        .init(id: "vscode.insiders.code-cache.v1", relativePath: "Library/Application Support/Code - Insiders/Code Cache", owner: .vscode, risk: .rebuildCache, network: false),
        .init(id: "vscode.insiders.gpu-cache.v1", relativePath: "Library/Application Support/Code - Insiders/GPUCache", owner: .vscode, risk: .rebuildCache, network: false),
        .init(id: "vscode.insiders.webview-cache.v1", relativePath: "Library/Application Support/Code - Insiders/Service Worker/CacheStorage", owner: .vscode, risk: .rebuildCache, network: false)
    ]

    /// Run off the main actor. Throws CancellationError rather than returning an
    /// incomplete result as a completed scan. Activities default to unknown.
    static func scan(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        activityByOwnerID: [String: CleanupOwnerActivity] = [:],
        excludingExistingURLs: [URL] = [],
        maximumEntriesPerCandidate: Int = 250_000,
        onlyRecipeID: String? = nil,
        reviewingURL: URL? = nil,
        isCancelled: () -> Bool = { Task.isCancelled }
    ) throws -> CleanupRecipeScanResult {
        let home = home.resolvingSymlinksInPath().standardizedFileURL
        var issues: [CleanupRecipeScanResult.Issue] = []
        var candidates: [CleanupRecipeCandidate] = []
        let limit = max(1, maximumEntriesPerCandidate)

        func checkCancellation() throws { if isCancelled() { throw CancellationError() } }
        func append(_ definition: Definition) throws {
            try checkCancellation()
            if let onlyRecipeID, definition.id != onlyRecipeID { return }
            if let reviewingURL, home.appendingPathComponent(definition.relativePath).standardizedFileURL.path != reviewingURL.standardizedFileURL.path { return }
            guard let url = safeDirectory(definition.relativePath, home: home, issues: &issues) else { return }
            let measurement = try measure(url, limit: limit, isCancelled: isCancelled)
            guard measurement.size > 0 else {
                if measurement.unreadable > 0 { issues.append(.init(path: url.path, code: "unreadable-or-entry-limit")) }
                return
            }
            candidates.append(candidate(definition: definition, url: url, measurement: measurement,
                                        activity: activityByOwnerID[definition.owner.id] ?? .unknown))
        }

        for definition in definitions { try append(definition) }

        for (relativeRoot, owner) in browserRoots {
            let recipeID = owner.id + ".profile-web-cache.v1"
            if let onlyRecipeID, onlyRecipeID != recipeID { continue }
            try checkCancellation()
            guard let root = safeDirectory(relativeRoot, home: home, issues: &issues),
                  let profiles = children(root, issues: &issues) else { continue }
            for profile in profiles {
                try checkCancellation()
                let name = profile.lastPathComponent
                guard name == "Default" || name == "Guest Profile" || name == "System Profile"
                        || name.range(of: "^Profile [0-9]+$", options: .regularExpression) != nil else {
                    issues.append(.init(path: profile.path, code: "browser-profile-not-supported"))
                    continue
                }
                for cache in ["Cache", "Code Cache"] {
                    try append(.init(id: recipeID, relativePath: relativeRoot + "/" + name + "/" + cache,
                                     owner: owner, risk: .browserCache, network: true))
                }
            }
        }

        // pnpm content-addressed stores are versioned. Never offer PNPM_HOME,
        // global executables, or the whole Library/pnpm directory as a cache.
        for relativeStore in ["Library/pnpm/store", ".pnpm-store"] {
            if let onlyRecipeID, onlyRecipeID != "pnpm.versioned-store.v1" { continue }
            try checkCancellation()
            guard let store = safeDirectory(relativeStore, home: home, issues: &issues) else { continue }
            guard let versions = children(store, issues: &issues) else { continue }
            for version in versions {
                try checkCancellation()
                guard version.lastPathComponent.range(of: #"^v[0-9]+$"#, options: .regularExpression) != nil,
                      safeDirectory(relativeStore + "/" + version.lastPathComponent + "/files", home: home, issues: &issues) != nil else { continue }
                // Keep metadata and content together; partially deleting a store's
                // internals is not a supported cleanup operation.
                try append(.init(id: "pnpm.versioned-store.v1", relativePath: relativeStore + "/" + version.lastPathComponent,
                                 owner: .pnpm, risk: .sharedPackageStore, network: true))
            }
        }

        for (relative, owner) in [(".vscode/extensions", CleanupRecipeOwner.vscode), (".vscode-insiders/extensions", .vscode), (".cursor/extensions", .cursor)] {
            if let onlyRecipeID, onlyRecipeID != owner.id + ".superseded-extension.v1" { continue }
            try checkCancellation()
            guard let root = safeDirectory(relative, home: home, issues: &issues) else { continue }
            candidates += try oldExtensions(root: root, owner: owner, activity: activityByOwnerID[owner.id] ?? .unknown,
                                             home: home, limit: limit, reviewingURL: reviewingURL, issues: &issues, isCancelled: isCancelled)
        }

        return .init(candidates: nonOverlapping(candidates, excludingExistingURLs: excludingExistingURLs), issues: issues)
    }

    /// If an existing generic candidate owns an ancestor, the recipe is excluded
    /// rather than counted twice. To prefer specific recipes, remove overlapping
    /// generic candidates at the integration layer before calling this method.
    static func nonOverlapping(_ candidates: [CleanupRecipeCandidate], excludingExistingURLs: [URL] = []) -> [CleanupRecipeCandidate] {
        let existing = excludingExistingURLs.map { $0.standardizedFileURL.path }
        var kept: [CleanupRecipeCandidate] = []
        for item in candidates.sorted(by: {
            if $0.url.pathComponents.count != $1.url.pathComponents.count { return $0.url.pathComponents.count < $1.url.pathComponents.count }
            return $0.id < $1.id
        }) {
            let path = item.url.standardizedFileURL.path
            guard !existing.contains(where: { contains($0, path) || contains(path, $0) }),
                  !kept.contains(where: { contains($0.url.path, path) }) else { continue }
            kept.append(item)
        }
        return kept.sorted { $0.size > $1.size }
    }

    private static func contains(_ parent: String, _ child: String) -> Bool {
        child == parent || child.hasPrefix(parent.hasSuffix("/") ? parent : parent + "/")
    }

    private static func safeDirectory(_ relative: String, home: URL, issues: inout [CleanupRecipeScanResult.Issue]) -> URL? {
        var current = home
        for component in relative.split(separator: "/") {
            guard component != ".", component != ".." else { return nil }
            current.appendPathComponent(String(component), isDirectory: true)
            do {
                let values = try current.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isSymbolicLink != true, values.isDirectory == true else {
                    issues.append(.init(path: current.path, code: "not-directory-or-symbolic-link")); return nil
                }
            } catch {
                if (error as NSError).code != NSFileNoSuchFileError && (error as NSError).code != NSFileReadNoSuchFileError {
                    issues.append(.init(path: current.path, code: "directory-unreadable"))
                }
                return nil
            }
        }
        guard contains(home.path, current.path), current.resolvingSymlinksInPath().standardizedFileURL.path == current.standardizedFileURL.path else { return nil }
        return current
    }

    private static func children(_ root: URL, issues: inout [CleanupRecipeScanResult.Issue]) -> [URL]? {
        do { return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) }
        catch { issues.append(.init(path: root.path, code: "directory-unreadable")); return nil }
    }

    private struct Measurement {
        var size: Int64 = 0
        var unreadable = 0
        var symbolicLinks = 0
        var modified: Date?
        var userOwned = false
    }

    private static func measure(_ root: URL, limit: Int, isCancelled: () -> Bool) throws -> Measurement {
        var result = Measurement()
        let attributes = try? FileManager.default.attributesOfItem(atPath: root.path)
        result.modified = attributes?[.modificationDate] as? Date
        result.userOwned = (attributes?[.ownerAccountID] as? NSNumber)?.uint32Value == getuid()
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in result.unreadable += 1; return true }) else {
            result.unreadable += 1; return result
        }
        var count = 0
        while let item = enumerator.nextObject() as? URL {
            if isCancelled() { throw CancellationError() }
            count += 1
            guard count <= limit else { result.unreadable += 1; break }
            do {
                let values = try item.resourceValues(forKeys: keys)
                if values.isSymbolicLink == true { result.symbolicLinks += 1; enumerator.skipDescendants(); continue }
                if values.isRegularFile == true {
                    let bytes = max(0, Int64(values.fileSize ?? 0))
                    result.size = result.size > Int64.max - bytes ? Int64.max : result.size + bytes
                } else if values.isDirectory != true { result.unreadable += 1 }
            } catch { result.unreadable += 1; enumerator.skipDescendants() }
        }
        return result
    }

    private static func candidate(definition: Definition, url: URL, measurement: Measurement,
                                  activity: CleanupOwnerActivity, extensionID: String? = nil,
                                  extensionVersion: String? = nil, extraReasons: [String] = []) -> CleanupRecipeCandidate {
        var reasons = extraReasons
        if definition.network { reasons.append("network-and-original-package-availability-required") }
        if definition.risk == .sharedPackageStore { reasons.append("shared-store-offline-or-live-package-use") }
        if measurement.unreadable > 0 { reasons.append("partial-read-or-entry-limit") }
        if measurement.symbolicLinks > 0 { reasons.append("symbolic-links-not-followed") }
        if !measurement.userOwned { reasons.append("not-owned-by-current-user") }
        switch activity {
        case .active: reasons.append("owner-active")
        case .unknown: reasons.append("owner-activity-unknown")
        case .inactiveVerified: break
        }
        let permitsUnfollowedLinks = definition.id == "pnpm.versioned-store.v1"
        let blocked = !measurement.userOwned || measurement.unreadable > 0 ||
            (measurement.symbolicLinks > 0 && !permitsUnfollowedLinks) || activity == .active
        // Shared stores, downloads and extension removals stay opt-in even when
        // the caller has verified that the owning tools are stopped.
        let recommendation: CleanupRecipeCandidate.Recommendation = blocked ? .blocked
            : definition.risk == .browserCache && activity == .inactiveVerified ? .recommended : .review
        return .init(recipeID: definition.id, url: url, owner: definition.owner, ownerActivity: activity,
                     risk: definition.risk, recommendation: recommendation, size: measurement.size,
                     modifiedAt: measurement.modified, unreadableItemCount: measurement.unreadable,
                     skippedSymbolicLinkCount: measurement.symbolicLinks, requiresNetworkForRegeneration: definition.network,
                     reasonCodes: reasons, extensionID: extensionID, extensionVersion: extensionVersion)
    }

    private struct InstalledExtension {
        let url: URL
        let id: String
        let version: ExtensionVersion
        let platform: String
        var group: String { id.lowercased() + ":" + platform + (version.prerelease.isEmpty ? ":release" : ":prerelease") }
    }

    private static func oldExtensions(root: URL, owner: CleanupRecipeOwner, activity: CleanupOwnerActivity,
                                      home: URL, limit: Int, reviewingURL: URL?, issues: inout [CleanupRecipeScanResult.Issue],
                                      isCancelled: () -> Bool) throws -> [CleanupRecipeCandidate] {
        guard let all = children(root, issues: &issues) else { return [] }
        var installed: [InstalledExtension] = []
        var registeredNames = Set<String>()
        var inventoryReliable = true
        let registry = root.appendingPathComponent("extensions.json")
        if FileManager.default.fileExists(atPath: registry.path) {
            do {
                let json = try smallJSON(registry)
                guard let rows = json as? [[String: Any]] else { throw CocoaError(.propertyListReadCorrupt) }
                for row in rows {
                    guard let name = row["relativeLocation"] as? String, !name.isEmpty, !name.contains("/"), name != ".", name != ".." else {
                        throw CocoaError(.propertyListReadCorrupt)
                    }
                    registeredNames.insert(name)
                }
            } catch { issues.append(.init(path: registry.path, code: "extension-registration-unreadable-preserve-root")); return [] }
        } else {
            // A missing registry does not prove which copy a profile loads.
            issues.append(.init(path: registry.path, code: "extension-registration-missing-preserve-root")); return []
        }
        for directory in all {
            if isCancelled() { throw CancellationError() }
            guard !["extensions.json", ".obsolete"].contains(directory.lastPathComponent), !directory.lastPathComponent.hasPrefix(".") else { continue }
            do {
                let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isDirectory == true, values.isSymbolicLink != true else { inventoryReliable = false; continue }
                let manifest = try smallJSON(directory.appendingPathComponent("package.json"))
                guard let object = manifest as? [String: Any],
                      let publisher = object["publisher"] as? String, let name = object["name"] as? String,
                      validIdentifierPart(publisher), validIdentifierPart(name),
                      let versionText = object["version"] as? String, let version = ExtensionVersion(versionText) else {
                    inventoryReliable = false; continue
                }
                let id = publisher + "." + name
                let prefix = id + "-" + versionText
                let folder = directory.lastPathComponent
                guard folder.lowercased().hasPrefix(prefix.lowercased()) else { inventoryReliable = false; continue }
                let platform = String(folder.dropFirst(prefix.count))
                let knownPlatforms = ["", "-universal", "-darwin-arm64", "-darwin-x64", "-linux-arm64", "-linux-x64", "-linux-armhf", "-alpine-arm64", "-alpine-x64", "-win32-arm64", "-win32-x64", "-win32-ia32", "-web"]
                guard knownPlatforms.contains(platform) else { inventoryReliable = false; continue }
                let relative = String(directory.path.dropFirst(home.path.count + 1))
                guard safeDirectory(relative, home: home, issues: &issues) != nil else { inventoryReliable = false; continue }
                installed.append(.init(url: directory, id: id, version: version, platform: platform))
            } catch { inventoryReliable = false }
        }
        guard inventoryReliable else {
            issues.append(.init(path: root.path, code: "extension-manifest-or-layout-unknown-preserve-root")); return []
        }
        var results: [CleanupRecipeCandidate] = []
        for group in Dictionary(grouping: installed, by: \.group).values {
            guard let latest = group.map(\.version).max() else { continue }
            for item in group where item.version < latest && !registeredNames.contains(item.url.lastPathComponent) {
                if isCancelled() { throw CancellationError() }
                if let reviewingURL, item.url.standardizedFileURL.path != reviewingURL.standardizedFileURL.path { continue }
                let measurement = try measure(item.url, limit: limit, isCancelled: isCancelled)
                guard measurement.size > 0 else { continue }
                let definition = Definition(id: owner.id + ".superseded-extension.v1", relativePath: "", owner: owner, risk: .obsoleteExtension, network: true)
                results.append(candidate(definition: definition, url: item.url, measurement: measurement, activity: activity,
                                         extensionID: item.id, extensionVersion: item.version.original,
                                         extraReasons: ["newer-same-platform-and-channel-preserved", "not-currently-registered", "extension-reinstall-may-be-unavailable"]))
            }
        }
        return results
    }

    private static func validIdentifierPart(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9][A-Za-z0-9_-]*$"#, options: .regularExpression) != nil
    }

    private static func smallJSON(_ url: URL) throws -> Any {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              ((attrs[.size] as? NSNumber)?.intValue ?? Int.max) <= 2_000_000 else { throw CocoaError(.fileReadTooLarge) }
        return try JSONSerialization.jsonObject(with: Data(contentsOf: url))
    }

    /// Strict SemVer comparison, including prerelease precedence. Unknown versions
    /// never become candidates. Equal versions/build metadata are all preserved.
    private struct ExtensionVersion: Comparable {
        let original: String
        let components: [UInt64]
        let prerelease: [String]
        init?(_ value: String) {
            let pattern = #"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$"#
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) else { return nil }
            let text = value as NSString
            let numbers = (1...3).compactMap { UInt64(text.substring(with: match.range(at: $0))) }
            guard numbers.count == 3 else { return nil }
            let pre = match.range(at: 4).location == NSNotFound ? [] : text.substring(with: match.range(at: 4)).components(separatedBy: ".")
            guard !pre.contains(where: { $0.allSatisfy(\.isNumber) && ($0.count > 1 && $0.hasPrefix("0") || UInt64($0) == nil) }) else { return nil }
            original = value; components = numbers; prerelease = pre
        }
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.components == rhs.components && lhs.prerelease == rhs.prerelease }
        static func < (lhs: Self, rhs: Self) -> Bool {
            if lhs.components != rhs.components { return lhs.components.lexicographicallyPrecedes(rhs.components) }
            if lhs.prerelease.isEmpty || rhs.prerelease.isEmpty { return !lhs.prerelease.isEmpty && rhs.prerelease.isEmpty }
            for (a, b) in zip(lhs.prerelease, rhs.prerelease) where a != b {
                if let ai = UInt64(a), let bi = UInt64(b) { return ai < bi }
                if UInt64(a) != nil { return true }
                if UInt64(b) != nil { return false }
                return a < b
            }
            return lhs.prerelease.count < rhs.prerelease.count
        }
    }
}
