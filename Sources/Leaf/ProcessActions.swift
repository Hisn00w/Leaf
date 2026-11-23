import AppKit
import Darwin
import Foundation

struct ProcessInspection: Identifiable {
    let id = UUID()
    let record: ProcessRecord
    let executableURL: URL?
    let bundleID: String?
    let launchDate: Date?
    let usesApplicationQuit: Bool
    let stopAllowed: Bool
}

enum ProcessActionError: String, LocalizedError {
    case changed = "进程已退出或身份发生变化，请刷新后重试。"
    case protected = "此进程属于系统、其他用户或 Leaf 自身，不能在这里结束。"
    case unreadable = "无法确认进程的可执行文件，已保留。"
    case refused = "应用没有接受退出请求，请检查是否有保存提示。"
    case signalFailed = "系统拒绝了进程结束请求。"
    var errorDescription: String? { rawValue }
    @MainActor var message: String { tr(rawValue) }
}

@MainActor enum ProcessActions {
    private static let protectedNames: Set<String> = [
        "kernel_task", "launchd", "windowserver", "loginwindow", "dock", "finder", "systemuiserver",
        "controlcenter", "notificationcenter", "notificationcenterui", "runningboardd", "tccd", "trustd",
        "securityd", "cfprefsd", "distnoted", "usernoted", "lsd", "launchservicesd", "windowmanager",
        "sharingd", "pboard", "universalaccessd", "coreaudiod", "powerd", "airportd", "sandboxd", "syspolicyd"
    ]
    private static let protectedBundles: Set<String> = [
        "com.apple.finder", "com.apple.dock", "com.apple.systemuiserver", "com.apple.loginwindow",
        "com.apple.controlcenter", "com.apple.notificationcenterui", "com.leaf.mac"
    ]

    static func mayOfferStop(_ record: ProcessRecord) -> Bool {
        guard let identity = record.identity else { return false }
        return identity.uid == getuid() && identity.realUID == getuid() && identity.savedUID == getuid()
            && identity.pid > 1 && identity.pid != getpid()
            && !protectedNames.contains(record.name.lowercased())
    }

    static func inspect(_ record: ProcessRecord) throws -> ProcessInspection {
        guard let identity = record.identity, ProcessIdentity.capture(record.id) == identity else { throw ProcessActionError.changed }
        var bytes = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = bytes.withUnsafeMutableBytes { proc_pidpath(record.id, $0.baseAddress, UInt32($0.count)) }
        let executable: URL? = length > 0 && Int(length) < bytes.count - 1
            ? URL(fileURLWithPath: String(cString: bytes)) : nil
        let app = NSRunningApplication(processIdentifier: record.id)
        let bundleID = app?.bundleIdentifier
        let protected = bundleID.map { bundle in
            let bundle = bundle.lowercased()
            return protectedBundles.contains { bundle == $0 || bundle.hasPrefix($0 + ".") }
        } ?? false
        guard ProcessIdentity.capture(record.id) == identity else { throw ProcessActionError.changed }
        return .init(record: record, executableURL: executable, bundleID: bundleID, launchDate: app?.launchDate,
            usesApplicationQuit: app.map { $0.activationPolicy == .regular || $0.activationPolicy == .accessory } ?? false,
            stopAllowed: mayOfferStop(record) && !protected && executable != nil
                && !protectedNames.contains(executable?.lastPathComponent.lowercased() ?? ""))
    }

    /// Request, then observe this exact process for up to 15 seconds. Never
    /// escalate to SIGKILL or report acceptance of a request as observed exit.
    static func requestStop(_ reviewed: ProcessInspection) async throws -> String {
        guard reviewed.stopAllowed else { throw ProcessActionError.protected }
        let current = try inspect(reviewed.record)
        guard current.stopAllowed, current.executableURL == reviewed.executableURL,
              current.bundleID == reviewed.bundleID, current.launchDate == reviewed.launchDate,
              current.usesApplicationQuit == reviewed.usesApplicationQuit else { throw ProcessActionError.changed }
        let pid = reviewed.record.id
        if reviewed.usesApplicationQuit {
            guard let app = NSRunningApplication(processIdentifier: pid), app.terminate() else { throw ProcessActionError.refused }
        } else {
            guard ProcessIdentity.capture(pid) == reviewed.record.identity else { throw ProcessActionError.changed }
            guard kill(pid, SIGTERM) == 0 else { throw ProcessActionError.signalFailed }
        }
        for _ in 0..<60 {
            try await Task.sleep(nanoseconds: 250_000_000)
            if let identity = ProcessIdentity.capture(pid) {
                if identity != reviewed.record.identity { return tr("已确认原进程退出。") }
            } else if kill(pid, 0) == -1 && errno == ESRCH {
                return tr("已确认原进程退出。")
            }
        }
        return tr("已发送请求，15 秒内未确认退出；没有强制结束。")
    }

    static func explanation(_ record: ProcessRecord) -> String {
        switch record.name.lowercased() {
        case "windowserver": return tr("macOS 的窗口合成与显示服务。显示器数量、窗口和屏幕共享都可能影响其负载。")
        case "kernel_task": return tr("macOS 内核任务。其负载可能涉及驱动、设备与温度管理，不能直接当作应用耗电。")
        case "mds", "mds_stores", "mdworker", "mdworker_shared": return tr("Spotlight 的索引相关进程。文件变化后可能暂时忙碌。")
        case "swift-frontend", "swiftc", "swift-driver": return tr("Swift 编译工具。构建或索引期间可能使用较多 CPU 与内存。")
        case "leaf": return tr("Leaf 自身的维护与状态监测进程。")
        default:
            if record.name.lowercased().contains("helper") { return tr("应用辅助进程。可执行文件路径有助于确认其来源；此处不读取进程参数或内存内容。") }
            return tr("此处没有该进程的专用说明。可通过可执行文件路径和应用标识确认来源。")
        }
    }
}
