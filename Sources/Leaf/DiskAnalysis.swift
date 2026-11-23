import Foundation

enum DiskAnalysisError: Error {
    case outsideSelection
    case protectedLocation
}

enum DiskPathPolicy {
    static func contains(_ candidate: URL, in root: URL) -> Bool {
        let base = root.standardizedFileURL.path
        let path = candidate.standardizedFileURL.path
        return path == base || path.hasPrefix(base == "/" ? "/" : base + "/")
    }

    static func canNavigate(to candidate: URL, within root: URL) -> Bool {
        contains(candidate, in: root) && contains(candidate.resolvingSymlinksInPath(), in: root.resolvingSymlinksInPath())
    }

    static func validateTrash(_ candidate: URL, currentFolder: URL, selectedRoot: URL) throws -> URL {
        let item = candidate.standardizedFileURL
        guard item.deletingLastPathComponent().standardizedFileURL.path == currentFolder.standardizedFileURL.path,
              item != selectedRoot.standardizedFileURL,
              contains(item, in: selectedRoot),
              contains(item.deletingLastPathComponent().resolvingSymlinksInPath(), in: selectedRoot.resolvingSymlinksInPath()) else {
            throw DiskAnalysisError.outsideSelection
        }
        let resolved = item.resolvingSymlinksInPath().path
        let protected = ["/", "/System", "/Library", "/Applications", "/Users", "/Volumes", "/private", "/bin", "/sbin", "/usr", NSHomeDirectory()]
        let restrictedTrees = ["/System", "/private", "/bin", "/sbin", "/usr/bin", "/usr/sbin", "/usr/lib", "/usr/libexec", "/usr/share"]
        let userTemporaryFile = contains(item.resolvingSymlinksInPath(), in: FileManager.default.temporaryDirectory.resolvingSymlinksInPath())
        guard !protected.contains(item.path), !protected.contains(resolved),
              userTemporaryFile || !restrictedTrees.contains(where: { resolved == $0 || resolved.hasPrefix($0 + "/") }) else {
            throw DiskAnalysisError.protectedLocation
        }
        return item
    }
}

struct DiskAnalysisSnapshot {
    let entries: [DiskEntry]
    let largestFiles: [DiskEntry]
    let measuredAt: Date
}

enum DiskTreemapLayout {
    static func rectangles(sizes: [Int64], in bounds: CGRect) -> [CGRect] {
        var result = Array(repeating: CGRect.zero, count: sizes.count)
        let indices = sizes.indices.filter { sizes[$0] > 0 }
        func place(_ items: ArraySlice<Int>, _ rect: CGRect) {
            guard let first = items.first else { return }
            guard items.count > 1 else { result[first] = rect; return }
            let total = items.reduce(0.0) { $0 + Double(sizes[$1]) }
            var count = 0
            var firstWeight = 0.0
            for index in items.dropLast() {
                firstWeight += Double(sizes[index]); count += 1
                if firstWeight >= total / 2 { break }
            }
            let fraction = CGFloat(firstWeight / total)
            if rect.width >= rect.height {
                let firstWidth = rect.width * fraction
                place(items.prefix(count), CGRect(x: rect.minX, y: rect.minY, width: firstWidth, height: rect.height))
                place(items.dropFirst(count), CGRect(x: rect.minX + firstWidth, y: rect.minY, width: rect.width - firstWidth, height: rect.height))
            } else {
                let firstHeight = rect.height * fraction
                place(items.prefix(count), CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: firstHeight))
                place(items.dropFirst(count), CGRect(x: rect.minX, y: rect.minY + firstHeight, width: rect.width, height: rect.height - firstHeight))
            }
        }
        if bounds.width > 0 && bounds.height > 0 { place(indices[...], bounds) }
        return result
    }
}

enum DiskAnalyzer {
    static var wholeDiskRoots: [URL] {
        let brew = FileManager.default.fileExists(atPath: "/opt/homebrew") ? "/opt/homebrew" : "/usr/local"
        return ["/Applications", NSHomeDirectory(), "/Library", brew].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func measureChildren(of root: URL) throws -> [DiskEntry] {
        try scan(root: root).entries
    }

    static func scan(root: URL, largestFileLimit: Int = 100,
                     progress: (@Sendable (DiskAnalysisSnapshot) -> Void)? = nil) throws -> DiskAnalysisSnapshot {
        try Task.checkCancellation()
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        let children = root.standardizedFileURL.path == "/"
            ? wholeDiskRoots.filter { FileManager.default.fileExists(atPath: $0.path) }
            : try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))
        let limit = max(1, min(largestFileLimit, 1000))
        var largest: [DiskEntry] = []
        func consider(_ url: URL, size: Int64) {
            guard size > 0, largest.count < limit || size > (largest.last?.size ?? 0) else { return }
            let entry = DiskEntry(id: url, url: url, size: size, isDirectory: false)
            let index = largest.firstIndex { $0.size < size } ?? largest.count
            largest.insert(entry, at: index)
            if largest.count > limit { largest.removeLast() }
        }
        var entries: [DiskEntry] = []
        var lastEmission = Date.distantPast
        func emit(_ current: DiskEntry? = nil, force: Bool = false) {
            guard let progress, force || Date().timeIntervalSince(lastEmission) >= 0.35 else { return }
            lastEmission = Date()
            var partial = entries
            if let current { partial.append(current) }
            let known = Set(partial.map(\.url))
            for child in children where !known.contains(child) {
                partial.append(DiskEntry(id: child, url: child, size: 0, isDirectory: false, isCalculating: true))
            }
            progress(.init(entries: partial.sorted { $0.size > $1.size }, largestFiles: largest, measuredAt: Date()))
        }
        emit(force: true)
        for child in children {
            try Task.checkCancellation()
            guard let values = try? child.resourceValues(forKeys: keys) else {
                entries.append(DiskEntry(id: child, url: child, size: 0, isDirectory: false, unreadableItemCount: 1))
                emit(force: true)
                continue
            }
            let link = values.isSymbolicLink == true
            let directory = values.isDirectory == true && !link
            var bytes = directory ? Int64(0) : Int64(values.fileSize ?? 0)
            var unreadable = 0
            if directory {
                if let walker = FileManager.default.enumerator(at: child, includingPropertiesForKeys: Array(keys), errorHandler: { _, _ in
                    unreadable += 1
                    return true
                }) {
                    for case let file as URL in walker {
                        try Task.checkCancellation()
                        guard let metadata = try? file.resourceValues(forKeys: keys) else { unreadable += 1; continue }
                        if metadata.isSymbolicLink == true { walker.skipDescendants(); continue }
                        if metadata.isRegularFile == true {
                            let size = Int64(metadata.fileSize ?? 0)
                            bytes = bytes > Int64.max - size ? Int64.max : bytes + size
                            consider(file, size: size)
                        }
                        emit(DiskEntry(id: child, url: child, size: bytes, isDirectory: true,
                                       unreadableItemCount: unreadable, isCalculating: true))
                    }
                } else { unreadable += 1 }
            }
            if values.isRegularFile == true && !link { consider(child, size: bytes) }
            entries.append(DiskEntry(id: child, url: child, size: bytes, isDirectory: directory, isSymbolicLink: link, unreadableItemCount: unreadable))
            emit(force: true)
        }
        entries.sort { $0.size > $1.size }
        try Task.checkCancellation()
        return DiskAnalysisSnapshot(entries: entries, largestFiles: largest, measuredAt: Date())
    }
}
