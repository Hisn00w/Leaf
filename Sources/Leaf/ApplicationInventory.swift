import CoreServices
import Darwin
import Foundation
import Security

enum InstalledApplicationSource: String, Sendable {
    case appStore, homebrew, sparkle, electron, unknown
}

enum InstalledApplicationDataKind: String, Sendable {
    case support, cache, preferences, savedState, logs, container, groupContainer
}

struct InstalledApplicationIdentity: Hashable, Sendable {
    let url: URL
    let rootURL: URL
    let device: UInt64
    let inode: UInt64
    let modifiedAt: Date
    let isDirectory: Bool
}

struct InstalledApplicationData: Identifiable, Sendable {
    var id: String { url.path }
    let url: URL
    let kind: InstalledApplicationDataKind
    let bytes: Int64
    let isShared: Bool
    let isSensitive: Bool
    let canRemove: Bool
    let review: InstalledApplicationIdentity?
    let issueCodes: [String]
    let partialReadCount: Int
}

struct InstalledApplication: Identifiable, Sendable {
    var id: String { url.path }
    let url: URL
    let rootURL: URL
    let bundleID: String?
    let name: String
    let version: String?
    let bundleBytes: Int64
    /// Known exact-bundle-ID locations, including the individual container when
    /// readable. Shared group containers are excluded from this sum.
    let dataBytes: Int64
    /// Directory-added metadata, not a manufactured installation date.
    let addedAt: Date?
    /// Spotlight kMDItemLastUsedDate only. Access/modify times are not substitutes.
    let lastUsedAt: Date?
    let createdAt: Date?
    let source: InstalledApplicationSource
    let sourceEvidence: [String]
    let isProtected: Bool
    let isSensitive: Bool
    let flags: Set<String>
    let data: [InstalledApplicationData]
    let review: InstalledApplicationIdentity?
    let partialReadCount: Int
    let skippedSymbolicLinkCount: Int

    /// Reflect successful data moves without showing the old measured size.
    /// Keep conservative protection flags until the next complete inventory.
    func excludingData(at paths: Set<String>) -> InstalledApplication {
        let remaining = data.filter { !paths.contains($0.id) }
        let removedPartial = data.filter { paths.contains($0.id) }.reduce(0) { $0 + $1.partialReadCount }
        let remainingBytes = remaining.filter { $0.kind != .groupContainer }.reduce(Int64(0)) { total, item in
            total > Int64.max - item.bytes ? Int64.max : total + item.bytes
        }
        return .init(url: url, rootURL: rootURL, bundleID: bundleID, name: name, version: version,
                     bundleBytes: bundleBytes, dataBytes: remainingBytes, addedAt: addedAt, lastUsedAt: lastUsedAt,
                     createdAt: createdAt, source: source, sourceEvidence: sourceEvidence,
                     isProtected: isProtected, isSensitive: isSensitive, flags: flags, data: remaining, review: review,
                     partialReadCount: max(0, partialReadCount - removedPartial), skippedSymbolicLinkCount: skippedSymbolicLinkCount)
    }
}

struct InstalledApplicationSnapshot: Sendable {
    let applications: [InstalledApplication]
    /// Paths and stable diagnostic codes, not user document contents.
    let issues: [String]
    let scannedAt: Date
}

enum ApplicationInventoryError: LocalizedError {
    case outsideRoots, changed, protected, dataNotRemovable, incomplete
    var errorDescription: String? {
        switch self {
        case .outsideRoots: return "Application path is outside the supported application directories."
        case .changed: return "The reviewed application or data identity changed. Refresh before removal."
        case .protected: return "This application is protected from removal."
        case .dataNotRemovable: return "This data location requires separate review and cannot be automatically removed."
        case .incomplete: return "The application inventory could not completely verify this location."
        }
    }
}

/// Independent read-only inventory. Reads Info.plist, code-signature metadata,
/// Spotlight dates and filesystem metadata; never reads document bodies.
/// Bundle IDs describe exact-location associations, not exclusive data ownership.
enum ApplicationInventory {
    private struct Draft {
        let url: URL
        let root: URL
        let info: [String: Any]
        let identity: InstalledApplicationIdentity?
        let measurement: Measurement
        let metadataFailed: Bool
    }

    static func scan(
        roots: [URL]? = nil,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        maximumEntriesPerTree: Int = 250_000
    ) throws -> InstalledApplicationSnapshot {
        let home = home.resolvingSymlinksInPath().standardizedFileURL
        let roots = roots ?? defaultRoots(home: home)
        let limit = max(1, maximumEntriesPerTree)
        var issues: [String] = []
        var drafts: [Draft] = []
        var seenPaths = Set<String>()
        let brewLinks = try homebrewApplicationLinks(issues: &issues)
        for requestedRoot in roots {
            try Task.checkCancellation()
            let root = requestedRoot.standardizedFileURL
            guard FileManager.default.fileExists(atPath: root.path) else { continue }
            guard safePath(root, under: root), isPlainDirectory(root) else {
                issues.append("\(root.path): application-root-symbolic-link-or-unreadable"); continue
            }
            let first: [URL]
            do { first = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nodeKeys, options: [.skipsHiddenFiles]) }
            catch { issues.append("\(root.path): application-root-unreadable"); continue }
            var appURLs: [URL] = []
            for child in first {
                try Task.checkCancellation()
                guard safePath(child, under: root), let values = try? child.resourceValues(forKeys: Set(nodeKeys)), values.isSymbolicLink != true, values.isAliasFile != true else {
                    issues.append("\(child.path): symbolic-link-alias-or-unreadable-skipped"); continue
                }
                if child.pathExtension.lowercased() == "app" { if values.isDirectory == true { appURLs.append(child) }; continue }
                // One level of non-package categories (e.g. Utilities). Never
                // traverse app bundles or recursively discover embedded helpers.
                guard values.isDirectory == true, values.isPackage != true else { continue }
                do {
                    let classified = try FileManager.default.contentsOfDirectory(at: child, includingPropertiesForKeys: nodeKeys, options: [.skipsHiddenFiles])
                    for app in classified where app.pathExtension.lowercased() == "app" {
                        if safePath(app, under: root), isPlainDirectory(app) { appURLs.append(app) }
                        else { issues.append("\(app.path): symbolic-link-alias-or-unreadable-skipped") }
                    }
                } catch { issues.append("\(child.path): application-category-unreadable") }
            }
            for app in appURLs where seenPaths.insert(app.standardizedFileURL.path).inserted {
                try Task.checkCancellation()
                let info: [String: Any]
                let metadataFailed: Bool
                do { info = try readInfo(app); metadataFailed = false }
                catch { info = [:]; metadataFailed = true; issues.append("\(app.path): info-plist-unreadable-or-invalid") }
                let identity = try? identity(app, root: root)
                let measured = try measure(app, limit: limit)
                drafts.append(.init(url: app, root: root, info: info, identity: identity, measurement: measured, metadataFailed: metadataFailed))
            }
        }
        let counts = Dictionary(grouping: drafts.compactMap { ($0.info["CFBundleIdentifier"] as? String).flatMap { validIdentifier($0) ? $0 : nil } }, by: { $0 }).mapValues(\.count)
        var applications: [InstalledApplication] = []
        for draft in drafts {
            try Task.checkCancellation()
            let bundleID = (draft.info["CFBundleIdentifier"] as? String).flatMap { validIdentifier($0) ? $0 : nil }
            let duplicateID = bundleID.map { (counts[$0] ?? 0) > 1 } ?? false
            let entitlements = declaredGroups(draft.url)
            var flags = Set<String>()
            if duplicateID { flags.insert("bundle-id-shared-by-multiple-installations") }
            if draft.metadataFailed { flags.insert("bundle-metadata-incomplete") }
            if draft.identity == nil { flags.insert("bundle-identity-unavailable") }
            if draft.measurement.partial > 0 { flags.insert("bundle-size-partial") }
            if draft.measurement.symbolicLinks > 0 { flags.insert("bundle-internal-symbolic-links-not-followed") }
            if bundleID?.hasPrefix("com.apple.") == true { flags.insert("apple-application") }
            if bundleID == Bundle.main.bundleIdentifier || draft.url.path == Bundle.main.bundleURL.path { flags.insert("current-application") }
            for (relative, flag) in [("Contents/Library/LaunchDaemons", "privileged-background-components"), ("Contents/Library/LaunchServices", "privileged-background-components"), ("Contents/Library/SystemExtensions", "system-extensions"), ("Contents/Library/LoginItems", "embedded-login-items")] {
                if FileManager.default.fileExists(atPath: draft.url.appendingPathComponent(relative).path) { flags.insert(flag) }
            }
            if !entitlements.groups.isEmpty { flags.insert("declared-shared-app-groups") }
            if entitlements.unavailable { flags.insert("signing-entitlements-unavailable") }
            let data = try dataLocations(bundleID: bundleID, groups: entitlements.groups, duplicateID: duplicateID, home: home, limit: limit, issues: &issues)
            if data.contains(where: { $0.kind == .container }) { flags.insert("sandbox-container-data") }
            let dates = try? draft.url.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
            let spotlight = MDItemCreate(kCFAllocatorDefault, draft.url.path as CFString)
            let lastUsed = spotlight.flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
            let added = dates?.addedToDirectoryDate ?? spotlight.flatMap { MDItemCopyAttribute($0, kMDItemDateAdded) as? Date }
            let source = source(draft.url, info: draft.info, brewLinks: brewLinks)
            let protected = flags.contains("current-application") || hasPrefix(draft.url.path, "/System")
            let sensitive = protected || duplicateID || flags.contains("apple-application") || flags.contains("privileged-background-components") || flags.contains("system-extensions") || data.contains(where: \.isSensitive)
            let dataBytes = data.filter { $0.kind != .groupContainer }.reduce(Int64(0)) { safeAdd($0, $1.bytes) }
            applications.append(.init(url: draft.url, rootURL: draft.root, bundleID: bundleID,
                                      name: (draft.info["CFBundleDisplayName"] as? String).flatMap(nonempty)
                                        ?? (draft.info["CFBundleName"] as? String).flatMap(nonempty)
                                        ?? draft.url.deletingPathExtension().lastPathComponent,
                                      version: (draft.info["CFBundleShortVersionString"] as? String).flatMap(nonempty)
                                        ?? (draft.info["CFBundleVersion"] as? String).flatMap(nonempty),
                                      bundleBytes: draft.measurement.bytes, dataBytes: dataBytes,
                                      addedAt: added, lastUsedAt: lastUsed, createdAt: dates?.creationDate,
                                      source: source.0, sourceEvidence: source.1, isProtected: protected, isSensitive: sensitive,
                                      flags: flags, data: data, review: draft.identity,
                                      partialReadCount: draft.measurement.partial + data.reduce(0) { $0 + $1.partialReadCount },
                                      skippedSymbolicLinkCount: draft.measurement.symbolicLinks))
        }
        return .init(applications: applications.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, issues: issues, scannedAt: Date())
    }

    /// Identity guard only. Caller still needs running-app/duplicate-installation
    /// checks, explicit review and permissions, and must handle an actual Trash error.
    static func validateBeforeUninstall(_ original: InstalledApplication) throws {
        try Task.checkCancellation()
        guard !original.isProtected else { throw ApplicationInventoryError.protected }
        let roots = defaultRoots(home: FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath())
        guard roots.contains(original.rootURL.standardizedFileURL), validAppDepth(original.url, root: original.rootURL), safePath(original.url, under: original.rootURL) else {
            throw ApplicationInventoryError.outsideRoots
        }
        guard let reviewed = original.review, try identity(original.url, root: original.rootURL) == reviewed else { throw ApplicationInventoryError.changed }
        let info = try readInfo(original.url)
        guard (info["CFBundleIdentifier"] as? String) == original.bundleID,
              original.url.path != Bundle.main.bundleURL.path,
              original.bundleID == nil || original.bundleID != Bundle.main.bundleIdentifier else { throw ApplicationInventoryError.changed }
    }

    /// Containers and app-group directories are never authorized by this adapter.
    /// Exact bundle-ID naming is an association, not proof of exclusive ownership.
    static func validateDataBeforeTrash(_ original: InstalledApplicationData, for application: InstalledApplication) throws {
        try Task.checkCancellation()
        guard original.canRemove, !original.isShared, original.kind != .container, original.kind != .groupContainer,
              let bundleID = application.bundleID, validIdentifier(bundleID), let reviewed = original.review else { throw ApplicationInventoryError.dataNotRemovable }
        let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().standardizedFileURL
        let expected = explicitDataPaths(bundleID: bundleID, home: home).filter { $0.1 == original.kind }.map(\.0)
        guard expected.contains(original.url), safePath(original.url, under: home), try identity(original.url, root: home) == reviewed else { throw ApplicationInventoryError.changed }
        // Detect an additional installation before treating a once-exclusive ID
        // as removable. This inventory is metadata-only and never reads documents.
        guard try installationCount(for: bundleID, home: home) <= 1 else { throw ApplicationInventoryError.dataNotRemovable }
        let attrs = try FileManager.default.attributesOfItem(atPath: original.url.path)
        guard (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else { throw ApplicationInventoryError.dataNotRemovable }
    }

    private static let nodeKeys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isAliasFileKey, .isPackageKey]
    /// Match the inventory's two supported application depths, reading only
    /// directory entries and Info.plist. Never remeasure app or data trees here.
    /// Incomplete metadata cannot establish that a data location is exclusive.
    private static func installationCount(for bundleID: String, home: URL) throws -> Int {
        var count = 0
        var seen = Set<String>()
        for root in defaultRoots(home: home) {
            try Task.checkCancellation()
            guard FileManager.default.fileExists(atPath: root.path) else { continue }
            guard safePath(root, under: root), isPlainDirectory(root) else { throw ApplicationInventoryError.incomplete }
            let first = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nodeKeys, options: [.skipsHiddenFiles])
            var candidates: [URL] = []
            for child in first {
                try Task.checkCancellation()
                let values = try child.resourceValues(forKeys: Set(nodeKeys))
                guard values.isSymbolicLink != true, values.isAliasFile != true else { continue }
                guard safePath(child, under: root) else { throw ApplicationInventoryError.incomplete }
                if child.pathExtension.lowercased() == "app" {
                    if values.isDirectory == true { candidates.append(child) }
                } else if values.isDirectory == true, values.isPackage != true {
                    let nested = try FileManager.default.contentsOfDirectory(at: child, includingPropertiesForKeys: nodeKeys, options: [.skipsHiddenFiles])
                    for app in nested where app.pathExtension.lowercased() == "app" {
                        try Task.checkCancellation()
                        let nestedValues = try app.resourceValues(forKeys: Set(nodeKeys))
                        guard nestedValues.isSymbolicLink != true, nestedValues.isAliasFile != true else { continue }
                        guard safePath(app, under: root) else { throw ApplicationInventoryError.incomplete }
                        if nestedValues.isDirectory == true { candidates.append(app) }
                    }
                }
            }
            for app in candidates where seen.insert(app.standardizedFileURL.path).inserted {
                try Task.checkCancellation()
                let info = try readInfo(app)
                if info["CFBundleIdentifier"] as? String == bundleID {
                    count += 1
                    if count > 1 { return count }
                }
            }
        }
        return count
    }
    private static func defaultRoots(home: URL) -> [URL] {
        [URL(fileURLWithPath: "/Applications", isDirectory: true), home.appendingPathComponent("Applications", isDirectory: true)].map(\.standardizedFileURL)
    }
    private static func validAppDepth(_ app: URL, root: URL) -> Bool {
        let count = app.standardizedFileURL.pathComponents.count - root.standardizedFileURL.pathComponents.count
        return hasPrefix(app.path, root.path) && (count == 1 || count == 2) && app.pathExtension.lowercased() == "app"
    }
    private static func hasPrefix(_ path: String, _ root: String) -> Bool { path == root || path.hasPrefix(root + "/") }
    private static func nonempty(_ value: String) -> String? { value.isEmpty ? nil : value }
    private static func validIdentifier(_ value: String) -> Bool {
        value.utf8.count <= 255 && value.contains(".") && value.range(of: #"^[A-Za-z0-9][A-Za-z0-9.-]*$"#, options: .regularExpression) != nil && !value.contains("..")
    }
    private static func safeAdd(_ a: Int64, _ b: Int64) -> Int64 { a > Int64.max - b ? Int64.max : a + b }
    private static func isPlainDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isAliasFileKey]) else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true && values.isAliasFile != true
    }
    private static func safePath(_ url: URL, under root: URL) -> Bool {
        let path = url.standardizedFileURL
        let root = root.standardizedFileURL
        return hasPrefix(path.path, root.path) && path.resolvingSymlinksInPath().standardizedFileURL.path == path.path
    }

    private static func identity(_ url: URL, root: URL) throws -> InstalledApplicationIdentity {
        guard safePath(url, under: root) else { throw ApplicationInventoryError.outsideRoots }
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let type = attrs[.type] as? FileAttributeType, type == .typeDirectory || type == .typeRegular,
              let inode = attrs[.systemFileNumber] as? NSNumber, let device = attrs[.systemNumber] as? NSNumber,
              let modified = attrs[.modificationDate] as? Date else { throw ApplicationInventoryError.incomplete }
        return .init(url: url.standardizedFileURL, rootURL: root.standardizedFileURL, device: device.uint64Value, inode: inode.uint64Value, modifiedAt: modified, isDirectory: type == .typeDirectory)
    }

    private static func readInfo(_ app: URL) throws -> [String: Any] {
        let url = app.appendingPathComponent("Contents/Info.plist")
        guard safePath(url, under: app) else { throw ApplicationInventoryError.incomplete }
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular, ((attrs[.size] as? NSNumber)?.intValue ?? Int.max) < 2_000_000,
              let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any] else { throw ApplicationInventoryError.incomplete }
        return info
    }

    private struct Measurement {
        var bytes: Int64 = 0
        var partial = 0
        var symbolicLinks = 0
    }
    private static func measure(_ root: URL, limit: Int) throws -> Measurement {
        var result = Measurement()
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: root.path) else { result.partial += 1; return result }
        if attrs[.type] as? FileAttributeType == .typeRegular { result.bytes = max(0, (attrs[.size] as? NSNumber)?.int64Value ?? 0); return result }
        guard attrs[.type] as? FileAttributeType == .typeDirectory else { result.partial += 1; return result }
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey, .fileSizeKey]
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in result.partial += 1; return true }) else { result.partial += 1; return result }
        var count = 0
        for case let item as URL in walker {
            try Task.checkCancellation()
            count += 1
            guard count <= limit else { result.partial += 1; break }
            do {
                let values = try item.resourceValues(forKeys: keys)
                if values.isSymbolicLink == true { result.symbolicLinks += 1; walker.skipDescendants(); continue }
                if values.isRegularFile == true { result.bytes = safeAdd(result.bytes, max(0, Int64(values.fileSize ?? 0))) }
                else if values.isDirectory != true { result.partial += 1 }
            } catch { result.partial += 1; walker.skipDescendants() }
        }
        return result
    }

    private static func explicitDataPaths(bundleID: String, home: URL) -> [(URL, InstalledApplicationDataKind)] {
        let paths: [(String, InstalledApplicationDataKind)] = [
            ("Library/Application Support/\(bundleID)", .support),
            ("Library/Caches/\(bundleID)", .cache),
            ("Library/Preferences/\(bundleID).plist", .preferences),
            ("Library/Saved Application State/\(bundleID).savedState", .savedState),
            ("Library/Logs/\(bundleID)", .logs),
            ("Library/Containers/\(bundleID)", .container)
        ]
        return paths.map { (home.appendingPathComponent($0.0), $0.1) }
    }
    private static func dataLocations(bundleID: String?, groups: [String], duplicateID: Bool, home: URL, limit: Int, issues: inout [String]) throws -> [InstalledApplicationData] {
        var paths = bundleID.map { explicitDataPaths(bundleID: $0, home: home) } ?? []
        paths += groups.filter(validIdentifier).map { (home.appendingPathComponent("Library/Group Containers/\($0)"), .groupContainer) }
        var seen = Set<String>()
        var data: [InstalledApplicationData] = []
        for (url, kind) in paths where seen.insert(url.path).inserted {
            try Task.checkCancellation()
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            guard safePath(url, under: home) else { issues.append("\(url.path): data-symbolic-link-skipped"); continue }
            let review = try? identity(url, root: home)
            let measured = try measure(url, limit: limit)
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let owned = (attrs?[.ownerAccountID] as? NSNumber)?.uint32Value == getuid()
            let shared = duplicateID || kind == .groupContainer
            let container = kind == .container || kind == .groupContainer
            var codes: [String] = []
            if shared { codes.append("shared-or-exclusive-ownership-not-established") }
            if container { codes.append("container-review-only-not-auto-removable") }
            if !owned { codes.append("not-owned-by-current-user") }
            if measured.partial > 0 { codes.append("data-size-partial") }
            if measured.symbolicLinks > 0 { codes.append("data-symbolic-links-not-followed") }
            if review == nil { codes.append("data-identity-unavailable") }
            data.append(.init(url: url, kind: kind, bytes: measured.bytes, isShared: shared,
                              isSensitive: container || kind == .support || kind == .preferences || shared,
                              canRemove: !container && !shared && owned && review != nil && measured.partial == 0 && measured.symbolicLinks == 0,
                              review: review, issueCodes: codes, partialReadCount: measured.partial))
        }
        return data
    }

    private static func declaredGroups(_ app: URL) -> (groups: [String], unavailable: Bool) {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return ([], true) }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let dictionary = information as? [String: Any] else { return ([], true) }
        let entitlements = dictionary[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        return ((entitlements?["com.apple.security.application-groups"] as? [String] ?? []).filter(validIdentifier), false)
    }

    private static func source(_ app: URL, info: [String: Any], brewLinks: Set<String>) -> (InstalledApplicationSource, [String]) {
        let fm = FileManager.default
        if fm.fileExists(atPath: app.appendingPathComponent("Contents/_MASReceipt/receipt").path) { return (.appStore, ["mas-receipt-present-not-validated"]) }
        if brewLinks.contains(app.path) { return (.homebrew, ["caskroom-app-link-points-to-installed-path"]) }
        if let feed = info["SUFeedURL"] as? String, URL(string: feed) != nil { return (.sparkle, ["sparkle-feed-declared-not-contacted"]) }
        if fm.fileExists(atPath: app.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path) { return (.electron, ["electron-framework-present-not-update-installation-proof"]) }
        return (.unknown, [])
    }

    private static func homebrewApplicationLinks(issues: inout [String]) throws -> Set<String> {
        let fm = FileManager.default
        var destinations = Set<String>()
        for rootPath in ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"] {
            try Task.checkCancellation()
            let root = URL(fileURLWithPath: rootPath)
            guard isPlainDirectory(root), let tokens = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nodeKeys, options: [.skipsHiddenFiles]) else { continue }
            for token in tokens where safePath(token, under: root) && isPlainDirectory(token) {
                try Task.checkCancellation()
                guard let versions = try? fm.contentsOfDirectory(at: token, includingPropertiesForKeys: nodeKeys, options: [.skipsHiddenFiles]) else { continue }
                for version in versions where safePath(version, under: root) && isPlainDirectory(version) {
                    guard let files = try? fm.contentsOfDirectory(at: version, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles]) else { continue }
                    for link in files where link.pathExtension.lowercased() == "app" {
                        guard (try? link.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true,
                              let destination = try? fm.destinationOfSymbolicLink(atPath: link.path) else { continue }
                        let path = destination.hasPrefix("/") ? URL(fileURLWithPath: destination) : link.deletingLastPathComponent().appendingPathComponent(destination)
                        destinations.insert(path.standardizedFileURL.path)
                    }
                }
            }
        }
        return destinations
    }
}
