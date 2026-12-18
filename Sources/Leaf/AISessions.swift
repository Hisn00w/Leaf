import Darwin
import Foundation

enum AIConversationAge: Int, CaseIterable, Identifiable {
    case keepAll = 0, days15 = 15, days30 = 30, days90 = 90, days120 = 120
    var id: Int { rawValue }
}

struct AIFileStamp: Hashable {
    let path: String
    let inode: UInt64
    let bytes: Int64
    let modified: Date
}

struct AISessionSnapshot: Hashable {
    let root: URL
    let files: [AIFileStamp]
    let companion: URL?
    let cutoff: Date
    var size: Int64 { files.reduce(0) { $0 + $1.bytes } }
    var modified: Date { files.map(\.modified).max() ?? .distantFuture }
}

enum AISessionError: Error {
    case changedSinceReview, outsideCatalog, activeTool, unreadableProcessList
}

/// Metadata only: conversation text is never opened or parsed.
enum AISessionCatalog {
    static func claudeSessions(home: URL, age: AIConversationAge, now: Date = Date()) throws -> [(URL, AISessionSnapshot)] {
        guard age != .keepAll else { return [] }
        let root = home.appendingPathComponent(".claude/projects", isDirectory: true).standardizedFileURL
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        // An externally relocated/symlinked session store needs a separate review path.
        guard root.resolvingSymlinksInPath().path == root.path else { return [] }
        let cutoff = now.addingTimeInterval(-Double(age.rawValue) * 86400)
        var result: [(URL, AISessionSnapshot)] = []
        for project in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) {
            try Task.checkCancellation()
            let values = try project.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else { continue }
            for session in try FileManager.default.contentsOfDirectory(at: project, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) {
                guard session.pathExtension == "jsonl", UUID(uuidString: session.deletingPathExtension().lastPathComponent) != nil else { continue }
                guard let snapshot = try? snapshot(session: session, root: root, cutoff: cutoff), snapshot.modified < cutoff else { continue }
                result.append((session, snapshot))
            }
        }
        return result.sorted { $0.1.modified < $1.1.modified }
    }

    static func snapshot(session: URL, root: URL, cutoff: Date) throws -> AISessionSnapshot {
        guard session.pathExtension == "jsonl",
              UUID(uuidString: session.deletingPathExtension().lastPathComponent) != nil,
              session.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path,
              session.resolvingSymlinksInPath().path == session.standardizedFileURL.path else { throw AISessionError.outsideCatalog }
        let companion = session.deletingPathExtension()
        var stamps = [try stamp(session)]
        var directory: URL?
        if FileManager.default.fileExists(atPath: companion.path) {
            let values = try companion.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else { throw AISessionError.outsideCatalog }
            directory = companion
            // Include directory stamps too: added/removed children invalidate the review.
            stamps.append(try stamp(companion))
            var readFailed = false
            guard let walker = FileManager.default.enumerator(at: companion, includingPropertiesForKeys: [.isSymbolicLinkKey], errorHandler: { _, _ in readFailed = true; return false }) else {
                throw AISessionError.outsideCatalog
            }
            for case let child as URL in walker {
                try Task.checkCancellation()
                guard child.resolvingSymlinksInPath().path == child.standardizedFileURL.path else { throw AISessionError.outsideCatalog }
                stamps.append(try stamp(child))
            }
            guard !readFailed else { throw AISessionError.outsideCatalog }
        }
        return AISessionSnapshot(root: root, files: stamps.sorted { $0.path < $1.path }, companion: directory, cutoff: cutoff)
    }

    static func validate(session: URL, reviewed: AISessionSnapshot) throws {
        guard try snapshot(session: session, root: reviewed.root, cutoff: reviewed.cutoff) == reviewed,
              reviewed.modified < reviewed.cutoff else { throw AISessionError.changedSinceReview }
    }

    private static func stamp(_ url: URL) throws -> AIFileStamp {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let type = attributes[.type] as? FileAttributeType, type == .typeRegular || type == .typeDirectory,
              let inode = attributes[.systemFileNumber] as? NSNumber,
              let date = attributes[.modificationDate] as? Date else { throw AISessionError.outsideCatalog }
        return AIFileStamp(path: url.path, inode: inode.uint64Value,
                           bytes: type == .typeDirectory ? 0 : (attributes[.size] as? NSNumber)?.int64Value ?? 0,
                           modified: date)
    }
}

enum AIToolActivity {
    /// Enumerate process names/paths, never arguments or conversation content.
    static func activeTools() throws -> Set<String> {
        let needed = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard needed > 0 else { throw AISessionError.unreadableProcessList }
        var pids = [pid_t](repeating: 0, count: Int(needed) / MemoryLayout<pid_t>.stride + 128)
        let written = pids.withUnsafeMutableBytes { proc_listpids(UInt32(PROC_ALL_PIDS), 0, $0.baseAddress, Int32($0.count)) }
        guard written > 0, Int(written) < pids.count * MemoryLayout<pid_t>.stride else { throw AISessionError.unreadableProcessList }
        var result: Set<String> = []
        for pid in pids.prefix(Int(written) / MemoryLayout<pid_t>.stride) where pid > 0 {
            var name = [CChar](repeating: 0, count: 256)
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            _ = proc_name(pid, &name, UInt32(name.count))
            _ = proc_pidpath(pid, &path, UInt32(path.count))
            let processName = String(cString: name)
            let executablePath = String(cString: path)
            result.formUnion(AIToolCatalog.activeTools(processName: processName, executablePath: executablePath))
            result.formUnion(activeTools(processName: processName, executablePath: executablePath))
        }
        return result
    }

    static func activeTools(processName: String, executablePath: String) -> Set<String> {
        let identity = (processName + " " + executablePath).lowercased()
        var result = AIToolCatalog.activeTools(processName: processName.lowercased(), executablePath: executablePath.lowercased())
        for (needle, tool) in [
            ("claude", "Claude Code"),
            ("codex", "Codex"),
            ("qoder", "Qoder"),
            ("trae", "Trae"),
            ("antigravity", "Antigravity"),
            ("ollama", "Ollama"),
            ("copilot", "Copilot")
        ] where identity.contains(needle) {
            result.insert(tool)
            if needle == "claude" { result.insert("Claude") }
        }
        if identity.contains("cursor") || identity.contains("grok build") {
            result.insert("Grok Build")
        }
        if identity.contains("com.anysphere.sand") || identity.contains("grok bot")
            || (processName.lowercased() == "grok" && !identity.contains("grok build")) {
            result.insert("Grok")
        }
        return result
    }
}
