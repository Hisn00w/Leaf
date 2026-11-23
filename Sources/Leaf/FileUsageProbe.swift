import Darwin
import Foundation

enum FileUsageProbe {
    enum Status { case idle, inUse, unknown }

    /// Query open and memory-mapped files beneath a directory. Run only at
    /// cleanup time on a worker, rather than probing every file during scans.
    static func treeStatus(of url: URL) -> Status {
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) else { return .unknown }
        if !directory.boolValue { return status(of: url) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let output = folder.appendingPathComponent("pids")
        let errors = folder.appendingPathComponent("errors")
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: output.path, contents: nil)
            FileManager.default.createFile(atPath: errors.path, contents: nil)
            let out = try FileHandle(forWritingTo: output)
            let err = try FileHandle(forWritingTo: errors)
            defer { try? out.close(); try? err.close() }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            process.arguments = ["-nP", "-t", "-a", "-u", String(getuid()), "+D", url.path]
            process.standardOutput = out
            process.standardError = err
            try process.run()
            let deadline = Date().addingTimeInterval(10)
            while process.isRunning {
                if Task.isCancelled || Date() >= deadline {
                    process.terminate()
                    process.waitUntilExit()
                    return .unknown
                }
                Thread.sleep(forTimeInterval: 0.02)
            }
            process.waitUntilExit()
            if (try output.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0 { return .inUse }
            guard (try errors.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) == 0,
                  process.terminationReason == .exit, [0, 1].contains(process.terminationStatus) else { return .unknown }
            return .idle
        } catch { return .unknown }
    }

    /// Inspect open file references, excluding metadata-only event watches.
    /// No file contents or process command arguments are read.
    static func status(of url: URL) -> Status {
        var pids = [pid_t](repeating: 0, count: 64)
        let capacity = pids.count * MemoryLayout<pid_t>.stride
        let bytes = url.path.withCString { path in
            pids.withUnsafeMutableBytes { buffer in
                proc_listpidspath(UInt32(PROC_UID_ONLY), getuid(), path,
                                 UInt32(PROC_LISTPIDSPATH_EXCLUDE_EVTONLY),
                                 buffer.baseAddress, Int32(buffer.count))
            }
        }
        guard bytes >= 0, Int(bytes) < capacity,
              Int(bytes) % MemoryLayout<pid_t>.stride == 0 else { return .unknown }
        return bytes == 0 ? .idle : .inUse
    }
}
