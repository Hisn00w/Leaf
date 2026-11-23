import Foundation
import Darwin

// WeChat attachment-cleanup flow adapted from fakerUZI/macos_winfile.
// Copyright (c) 2026 曹聪 (fakerUZI); MIT License, bundled in ThirdPartyLicenses.
// This service reads filesystem metadata only. It never opens WeChat databases
// or attachment contents, follows symbolic links, or permanently deletes files.

enum WeChatAttachmentKind: String, CaseIterable, Identifiable, Sendable {
    case image, video, audio, document, archive, other
    var id: String { rawValue }
    @MainActor var title: String { tr(Self.titles[rawValue] ?? "其他附件") }

    private static let titles: [String: String] = [
        "image": "图片", "video": "视频", "audio": "音频", "document": "文档", "archive": "压缩包", "other": "其他附件"
    ]
}

struct WeChatAttachment: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var parentPath: String { url.deletingLastPathComponent().path }

    let url: URL
    let root: URL
    let kind: WeChatAttachmentKind
    let size: Int64
    let modified: Date
    let accountID: String
    let month: String
    let isCache: Bool
    let wasExplicitlySelected: Bool
    let fileID: UInt64?
    let deviceID: Int32?

    init(url: URL, root: URL, kind: WeChatAttachmentKind, size: Int64, modified: Date, explicitlySelected: Bool) {
        self.url = url
        self.root = root
        self.kind = kind
        self.size = size
        self.modified = modified
        self.wasExplicitlySelected = explicitlySelected
        var identity = stat()
        if url.path.withCString({ lstat($0, &identity) }) == 0 {
            fileID = identity.st_ino
            deviceID = identity.st_dev
        } else {
            fileID = nil
            deviceID = nil
        }

        let components = url.standardizedFileURL.pathComponents
        let accountMarkers = ["xwechat_files", "wechat files", "we chat files"]
        if let wxid = components.last(where: { $0.lowercased().hasPrefix("wxid_") }) {
            accountID = wxid
        } else if let marker = components.lastIndex(where: { accountMarkers.contains($0.lowercased()) }), components.indices.contains(marker + 1) {
            accountID = components[marker + 1]
        } else {
            accountID = root.lastPathComponent
        }

        let storedMonth = components.last(where: { $0.range(of: #"^\d{4}-\d{2}$"#, options: .regularExpression) != nil })
        if let storedMonth {
            month = storedMonth
        } else {
            let date = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: modified)
            month = String(format: "%04d-%02d", date.year ?? 0, date.month ?? 0)
        }
        let cacheFolders: Set<String> = ["cache", "caches", "thumb", "thumbs", "thumbnail", "thumbnails"]
        isCache = components.dropLast().contains { cacheFolders.contains($0.lowercased()) }
    }
}

struct WeChatScanProgress: Sendable {
    var files = 0
    var bytes: Int64 = 0
    var visited = 0
    var currentPath = ""
}

struct WeChatScanResult: Sendable {
    var files: [WeChatAttachment] = []
    var roots: [URL] = []
    var inaccessible: [String] = []
    var requiresFullDiskAccess = false
    var reachedLimit = false
}

struct WeChatTrashResult: Sendable {
    var removed: Set<String> = []
    var failures: [String] = []
}

enum WeChatCleanupService {
    private static let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isReadableKey,
        .fileSizeKey, .contentModificationDateKey
    ]
    private static let excludedDirectories: Set<String> = [
        "db", "database", "databases", "db_storage", "config", "configs", "logs", "log",
        "preferences", "preference", "setting", "settings", "resource", "business", "apm_record",
        "temp", "tmp"
    ]
    private static let excludedExtensions: Set<String> = [
        "db", "sqlite", "sqlite3", "db-wal", "db-shm", "sqlite-wal", "sqlite-shm",
        "key", "pem", "plist", "log"
    ]
    private static let attachmentDirectories: Set<String> = [
        "file", "files", "attach", "attachment", "attachments", "msgattach", "msg_attach",
        "msg-attach", "download", "downloads", "image", "images", "img", "image2",
        "video", "videos", "audio", "voice", "voices", "voip", "filetemp", "imagetemp",
        "videotemp", "voicetemp"
    ]
    private static let maximumVisitedEntries = 200_000
    private static let maximumScanSeconds: TimeInterval = 30

    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "bmp", "tif", "tiff", "raw", "svg"]
    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "avi", "mkv", "wmv", "3gp", "mts", "m2ts", "webm"]
    private static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "amr", "opus", "flac", "ogg", "caf"]
    private static let archiveExtensions: Set<String> = ["zip", "rar", "7z", "tar", "gz", "bz2", "xz", "tgz"]
    private static let documentExtensions: Set<String> = ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "rtf", "csv", "md", "pages", "numbers", "keynote", "epub"]

    static func discoverRoots(home: URL) -> (roots: [URL], inaccessible: [String], requiresFullDiskAccess: Bool) {
        let fm = FileManager.default
        let knownContainerPaths = [
            "Library/Containers/com.tencent.xinWeChat/Data",
            "Library/Containers/com.tencent.WeChat/Data"
        ]
        var candidates = [
            "Documents/xwechat_files", "Documents/WeChat Files", "Documents/WeChat",
            "Library/Application Support/com.tencent.xinWeChat/WeChat Files",
            "Library/Application Support/WeChat/WeChat Files",
            "Library/Application Support/WeChatApp/WeChat Files"
        ].map { home.appendingPathComponent($0, isDirectory: true) }

        // WeChat 4.x stores attachments under the app container's Documents folder.
        // Scan that focused subtree instead of the entire container Data directory,
        // which can contain large unrelated web caches and hit the traversal limit
        // before the attachment files are reached.
        for relative in knownContainerPaths {
            let dataRoot = home.appendingPathComponent(relative, isDirectory: true)
            candidates.append(contentsOf: storageRoots(under: dataRoot))
        }
        var inaccessible: [String] = []
        var requiresFullDiskAccess = false

        for relative in ["Library/Containers", "Library/Group Containers"] {
            let parent = home.appendingPathComponent(relative, isDirectory: true)
            do {
                let entries = try fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                for entry in entries {
                    let name = entry.lastPathComponent.lowercased()
                    if name.contains("wechat") || name.contains("xinwechat") {
                        let dataRoot = relative == "Library/Containers" ? entry.appendingPathComponent("Data", isDirectory: true) : entry
                        candidates.append(contentsOf: storageRoots(under: dataRoot))
                    } else if relative == "Library/Containers", UUID(uuidString: entry.lastPathComponent) != nil {
                        let metadataURL = entry.appendingPathComponent(".com.apple.containermanagerd.metadata.plist")
                        if let data = try? Data(contentsOf: metadataURL),
                           let dictionary = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
                           let identifier = dictionary["MCMMetadataIdentifier"] as? String,
                           ["com.tencent.xinWeChat", "com.tencent.WeChat"].contains(identifier) {
                            let dataRoot = entry.appendingPathComponent("Data", isDirectory: true)
                            candidates.append(contentsOf: storageRoots(under: dataRoot))
                        }
                    }
                }
            } catch {
                if !isMissing(error) {
                    inaccessible.append(parent.path)
                    if isPermissionDenied(error), isWeChatStoragePath(parent.path) { requiresFullDiskAccess = true }
                }
            }
        }

        let existing = candidates.filter { url in
            do {
                let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                return values.isDirectory == true && values.isSymbolicLink != true
            } catch {
                if !isMissing(error) {
                    inaccessible.append(url.path)
                    if isPermissionDenied(error), isWeChatStoragePath(url.path) { requiresFullDiskAccess = true }
                }
                return false
            }
        }
        return (uniqueRoots(existing), Array(Set(inaccessible)).sorted(), requiresFullDiskAccess)
    }

    private static func storageRoots(under dataRoot: URL) -> [URL] {
        [
            "Documents/xwechat_files", "Documents/WeChat Files", "Documents/WeChat",
            "Library/Application Support/WeChat Files", "Library/Application Support/WeChat/WeChat Files"
        ].map { dataRoot.appendingPathComponent($0, isDirectory: true) }
    }

    static func uniqueRoots(_ urls: [URL]) -> [URL] {
        let sorted = Set(urls.map { $0.standardizedFileURL }).sorted { $0.path.count < $1.path.count }
        var roots: [URL] = []
        for url in sorted where !roots.contains(where: { contains(url, in: $0) }) { roots.append(url) }
        return roots
    }

    static func contains(_ url: URL, in root: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let rootPath = root.standardizedFileURL.path
        return path == rootPath || path.hasPrefix(rootPath.hasSuffix("/") ? rootPath : rootPath + "/")
    }

    static func attachmentKind(url: URL, root: URL, explicitFolder: Bool = false) -> WeChatAttachmentKind? {
        let fileName = url.lastPathComponent.lowercased()
        let ext = url.pathExtension.lowercased()
        guard !excludedExtensions.contains(ext), !fileName.hasSuffix("-wal"), !fileName.hasSuffix("-shm"),
              contains(url, in: root) else { return nil }

        let rootComponents = root.standardizedFileURL.pathComponents
        let parentComponents = url.deletingLastPathComponent().standardizedFileURL.pathComponents
        let relativeParents = parentComponents.starts(with: rootComponents) ? Array(parentComponents.dropFirst(rootComponents.count)) : []
        let folders = Set(([root.lastPathComponent] + relativeParents).map { $0.lowercased() })
        guard !folders.contains(where: { excludedDirectories.contains($0) }) else { return nil }
        let isAttachmentPath = !folders.isDisjoint(with: attachmentDirectories)
        guard explicitFolder || isAttachmentPath else { return nil }

        if imageExtensions.contains(ext) { return .image }
        if videoExtensions.contains(ext) { return .video }
        if audioExtensions.contains(ext) { return .audio }
        if archiveExtensions.contains(ext) { return .archive }
        if documentExtensions.contains(ext) { return .document }
        if folders.contains(where: { ["image", "images", "img", "image2", "imagetemp"].contains($0) }) { return .image }
        if folders.contains(where: { ["video", "videos", "videotemp"].contains($0) }) { return .video }
        if folders.contains(where: { ["audio", "voice", "voices", "voip", "voicetemp"].contains($0) }) { return .audio }
        return isAttachmentPath ? .other : nil
    }

    static func scan(roots: [URL], explicitRoots: [URL] = [], cancelled: () -> Bool = { false },
                     onProgress: @Sendable (WeChatScanProgress) -> Void = { _ in }) -> WeChatScanResult {
        var result = WeChatScanResult()
        var progress = WeChatScanProgress()
        let fm = FileManager.default
        let explicit = explicitRoots.map { $0.standardizedFileURL }
        let startedAt = Date()

        for root in uniqueRoots(roots + explicitRoots) {
            if cancelled() { break }
            progress.currentPath = root.path
            onProgress(progress)
            guard root.resolvingSymlinksInPath().path == root.path else {
                result.inaccessible.append(root.path)
                continue
            }
            do {
                let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isDirectory == true, values.isSymbolicLink != true else { continue }
                _ = try fm.contentsOfDirectory(atPath: root.path)
            } catch {
                if !isMissing(error) {
                    result.inaccessible.append(root.path)
                    if isPermissionDenied(error) { result.requiresFullDiskAccess = true }
                }
                continue
            }
            result.roots.append(root)
            let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: Array(resourceKeys),
                                           options: [.skipsHiddenFiles, .skipsPackageDescendants]) { url, error in
                if result.inaccessible.count < 500 { result.inaccessible.append(url.path) }
                if isPermissionDenied(error) { result.requiresFullDiskAccess = true }
                return true
            }
            guard let enumerator else {
                if result.inaccessible.count < 500 { result.inaccessible.append(root.path) }
                continue
            }

            for case let entry as URL in enumerator {
                if cancelled() { break }
                if progress.visited >= maximumVisitedEntries || Date().timeIntervalSince(startedAt) >= maximumScanSeconds {
                    result.reachedLimit = true
                    break
                }
                let url = entry.standardizedFileURL
                progress.visited += 1
                progress.currentPath = url.deletingLastPathComponent().path
                if progress.visited % 256 == 0 { onProgress(progress) }
                do {
                    let values = try url.resourceValues(forKeys: resourceKeys)
                    if values.isSymbolicLink == true { continue }
                    if values.isDirectory == true {
                        if excludedDirectories.contains(url.lastPathComponent.lowercased()) { enumerator.skipDescendants() }
                        continue
                    }
                    let explicitlySelected = explicit.contains { contains(url, in: $0) }
                    guard values.isRegularFile == true, values.isReadable != false,
                          let kind = attachmentKind(url: url, root: root, explicitFolder: explicitlySelected),
                          let size = values.fileSize, let modified = values.contentModificationDate else { continue }
                    let attachment = WeChatAttachment(url: url, root: root, kind: kind, size: Int64(size), modified: modified,
                                                      explicitlySelected: explicitlySelected)
                    result.files.append(attachment)
                    progress.files += 1
                    progress.bytes = saturatedAdd(progress.bytes, Int64(size))
                } catch {
                    if result.inaccessible.count < 500 { result.inaccessible.append(url.path) }
                    if isPermissionDenied(error) { result.requiresFullDiskAccess = true }
                }
            }
            if result.reachedLimit || cancelled() { break }
        }
        onProgress(progress)
        result.files.sort { $0.size == $1.size ? $0.id < $1.id : $0.size > $1.size }
        result.inaccessible = Array(Set(result.inaccessible)).sorted()
        return result
    }

    static func isUnchanged(_ attachment: WeChatAttachment) -> Bool {
        let url = attachment.url.standardizedFileURL
        var identity = stat()
        guard contains(url, in: attachment.root), url.path != attachment.root.standardizedFileURL.path,
              url.path.withCString({ lstat($0, &identity) }) == 0,
              attachment.fileID == identity.st_ino, attachment.deviceID == identity.st_dev,
              attachment.root.resolvingSymlinksInPath().path == attachment.root.path,
              url.resolvingSymlinksInPath().path == url.path,
              let values = try? url.resourceValues(forKeys: resourceKeys),
              values.isRegularFile == true, values.isSymbolicLink != true,
              values.fileSize.map(Int64.init) == attachment.size,
              values.contentModificationDate == attachment.modified,
              attachmentKind(url: url, root: attachment.root, explicitFolder: attachment.wasExplicitlySelected) == attachment.kind else { return false }
        return true
    }

    static func trash(_ attachments: [WeChatAttachment], moveToTrash: (URL) throws -> Void = {
        try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
    }, usageCheck: (URL) -> FileUsageProbe.Status = { FileUsageProbe.status(of: $0) }) -> WeChatTrashResult {
        var result = WeChatTrashResult()
        for attachment in attachments {
            guard !Task.isCancelled, isUnchanged(attachment), usageCheck(attachment.url) == .idle,
                  isUnchanged(attachment) else {
                result.failures.append(attachment.url.path)
                continue
            }
            do {
                try moveToTrash(attachment.url)
                result.removed.insert(attachment.id)
            } catch {
                result.failures.append("\(attachment.url.path): \(error.localizedDescription)")
            }
        }
        return result
    }

    private static func saturatedAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        lhs > Int64.max - rhs ? Int64.max : lhs + rhs
    }

    private static func isMissing(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code)
    }

    private static func isPermissionDenied(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSPOSIXErrorDomain, [Int(EACCES), Int(EPERM)].contains(error.code) { return true }
        return error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError
    }

    private static func isWeChatStoragePath(_ path: String) -> Bool {
        let path = path.lowercased()
        return path.contains("/containers/com.tencent.xinwechat/data/documents/xwechat_files") ||
            path.contains("/containers/com.tencent.wechat/data/documents/xwechat_files") ||
            path.contains("/documents/xwechat_files") ||
            path.contains("/documents/wechat files")
    }
}
