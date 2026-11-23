import Darwin
import Foundation

/// PID alone is not a process identity: the kernel may reuse it after exit.
struct ProcessIdentity: Hashable, Sendable {
    let pid: Int32
    let startSeconds: UInt64
    let startMicroseconds: UInt64
    let uid: UInt32
    let realUID: UInt32
    let savedUID: UInt32

    static func capture(_ pid: Int32) -> Self? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let length = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.stride))
        guard length == MemoryLayout<proc_bsdinfo>.stride, info.pbi_pid == UInt32(pid) else { return nil }
        return Self(pid: pid, startSeconds: info.pbi_start_tvsec, startMicroseconds: info.pbi_start_tvusec,
                    uid: info.pbi_uid, realUID: info.pbi_ruid, savedUID: info.pbi_svuid)
    }
}

struct ProcessCPUSample: Sendable {
    let ticks: UInt64
    let uptime: TimeInterval
}

struct ProcessSamplingResult: Sendable {
    let records: [ProcessRecord]
    let times: [ProcessIdentity: ProcessCPUSample]
    let discovered: Int
    let isPartial: Bool
    let sampledAt: Date
}

enum ProcessSampler {
    /// Runs on a utility task, never the UI actor. Reads kernel metadata only;
    /// no command-line arguments, environment variables or process memory.
    static func sample(previous: [ProcessIdentity: ProcessCPUSample]) throws -> ProcessSamplingResult {
        try Task.checkCancellation()
        let needed = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard needed > 0 else { throw POSIXError(.EIO) }
        let width = MemoryLayout<pid_t>.stride
        let capacity = Int(needed) / width + 256
        guard capacity < 1_000_000 else { throw POSIXError(.EOVERFLOW) }
        var pids = [pid_t](repeating: 0, count: capacity)
        let written = pids.withUnsafeMutableBytes { proc_listpids(UInt32(PROC_ALL_PIDS), 0, $0.baseAddress, Int32($0.count)) }
        guard written > 0, Int(written) % width == 0 else { throw POSIXError(.EIO) }
        let populated = Set(pids.prefix(min(Int(written) / width, capacity)).filter { $0 > 0 })
        var partial = Int(written) >= capacity * width
        var records: [ProcessRecord] = []
        var times: [ProcessIdentity: ProcessCPUSample] = [:]
        for pid in populated {
            try Task.checkCancellation()
            guard let identity = ProcessIdentity.capture(pid) else { partial = true; continue }
            var info = proc_taskinfo()
            let length = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, Int32(MemoryLayout<proc_taskinfo>.stride))
            guard length == MemoryLayout<proc_taskinfo>.stride else { partial = true; continue }
            var bytes = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            let pathLength = bytes.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
            var name = ""
            if pathLength > 0, Int(pathLength) < bytes.count - 1 {
                name = URL(fileURLWithPath: String(cString: bytes)).lastPathComponent
            }
            if name.isEmpty {
                var short = [CChar](repeating: 0, count: 256)
                let count = short.withUnsafeMutableBytes { proc_name(pid, $0.baseAddress, UInt32($0.count)) }
                if count > 0 { name = String(cString: short) }
            }
            guard ProcessIdentity.capture(pid) == identity else { partial = true; continue }
            let total = UInt64(info.pti_total_user).addingReportingOverflow(UInt64(info.pti_total_system))
            guard !total.overflow else { partial = true; continue }
            let uptime = ProcessInfo.processInfo.systemUptime
            var cpu = Double.nan
            if let before = previous[identity], uptime > before.uptime, total.partialValue >= before.ticks {
                // Activity Monitor convention: 100% is one fully occupied core.
                cpu = Double(total.partialValue - before.ticks) / ((uptime - before.uptime) * 1e9) * 100
            }
            times[identity] = .init(ticks: total.partialValue, uptime: uptime)
            records.append(.init(id: pid, name: name.isEmpty ? "PID \(pid)" : name, cpuPercent: cpu,
                                 memoryBytes: Int64(clamping: info.pti_resident_size), identity: identity))
        }
        let neededAfter = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        if neededAfter <= 0 || Int(neededAfter) >= capacity * width { partial = true }
        records.sort {
            let lhs = $0.cpuPercent.isFinite ? $0.cpuPercent : -1
            let rhs = $1.cpuPercent.isFinite ? $1.cpuPercent : -1
            return lhs == rhs ? $0.id < $1.id : lhs > rhs
        }
        return .init(records: records, times: times, discovered: populated.count, isPartial: partial, sampledAt: Date())
    }
}
