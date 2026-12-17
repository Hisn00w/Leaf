import AppKit
import Combine
import Foundation
import SwiftUI

// File-backed launchd inventory, not a replacement for macOS Background Task Management.
// All process invocations use an absolute executable and argument arrays.
private enum StartupWords {
    @MainActor static func text(_ zh: String, _ en: String) -> String {
        LanguageStore.shared.code.hasPrefix("zh") ? zh : en
    }
}

private struct LeafStartupItem: Identifiable, Sendable {
    enum Kind: Sendable { case userAgent, systemAgent, daemon, embedded }
    let url: URL
    let label: String
    let kind: Kind
    let domain: String?
    let loaded: Bool?
    let pid: Int?
    let disabled: Bool?
    let executable: String?
    var id: String { url.path }
    var editable: Bool { kind == .userAgent && domain != nil && loaded != nil && disabled != nil }
}

private struct StartupCommandResult: Sendable {
    let status: Int32
    let output: String
}

private enum StartupLaunchctl {
    static func run(_ arguments: [String]) throws -> StartupCommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        // File output avoids pipe-buffer deadlocks when a domain has many services.
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("leaf-launchctl-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        process.standardOutput = handle
        process.standardError = handle
        try process.run()
        let deadline = Date().addingTimeInterval(8)
        while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.025) }
        if process.isRunning {
            process.terminate()
            let grace = Date().addingTimeInterval(1)
            while process.isRunning && Date() < grace { Thread.sleep(forTimeInterval: 0.025) }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
            throw URLError(.timedOut)
        }
        process.waitUntilExit()
        let data = try Data(contentsOf: file)
        return StartupCommandResult(status: process.terminationStatus, output: String(decoding: data.prefix(4_000_000), as: UTF8.self))
    }

    struct DomainSnapshot {
        var services: [String: Int]
        var disabled: [String: Bool]
    }

    static func snapshot(_ domain: String) throws -> DomainSnapshot {
        let result = try run(["print", domain])
        guard result.status == 0 else { throw StartupFailure.command(result.output) }
        var services: [String: Int] = [:]
        var inside = false
        var found = false
        for line in result.output.components(separatedBy: .newlines) {
            if line.trimmingCharacters(in: .whitespaces) == "services = {" { inside = true; found = true; continue }
            if inside && line.trimmingCharacters(in: .whitespaces) == "}" { inside = false; break }
            guard inside else { continue }
            let fields = line.split(whereSeparator: { $0.isWhitespace })
            if fields.count >= 3, let pid = fields[0] == "-" ? 0 : Int(fields[0]) {
                services[String(fields.dropFirst(2).joined(separator: " "))] = pid
            }
        }
        // Unknown output formats must never turn into a false "not loaded" report.
        guard found else { throw StartupFailure.unknownFormat }
        let overrides = try run(["print-disabled", domain])
        guard overrides.status == 0 else { throw StartupFailure.command(overrides.output) }
        guard overrides.output.contains("disabled services = {") else { throw StartupFailure.unknownFormat }
        var disabled: [String: Bool] = [:]
        let regex = try NSRegularExpression(pattern: #""([^"\n]+)"\s*=>\s*(true|false|enabled|disabled)"#)
        let text = overrides.output as NSString
        for match in regex.matches(in: overrides.output, range: NSRange(location: 0, length: text.length)) {
            let state = text.substring(with: match.range(at: 2))
            disabled[text.substring(with: match.range(at: 1))] = state == "true" || state == "disabled"
        }
        return DomainSnapshot(services: services, disabled: disabled)
    }

    static func validLabel(_ label: String) -> Bool {
        !label.isEmpty && label.utf8.count < 1024 && !label.contains("/") && !label.contains(where: { $0.isNewline || $0.asciiValue == 0 })
    }
}

private enum StartupFailure: LocalizedError {
    case command(String), unknownFormat, changedFile, unsafeOwnership
    var errorDescription: String? {
        switch self {
        case .command(let message): return String(message.prefix(1000))
        case .unknownFormat: return "launchctl output could not be interpreted."
        case .changedFile: return "The launch agent changed. Refresh the inventory before trying again."
        case .unsafeOwnership: return "The launch agent must be owned by your user and must not be writable by other users."
        }
    }
}

private enum StartupInventory {
    static func scan() -> (items: [LeafStartupItem], warnings: [String]) {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let gui = "gui/\(getuid())"
        var warnings: [String] = []
        var snapshots: [String: StartupLaunchctl.DomainSnapshot] = [:]
        for domain in [gui, "system"] {
            do { snapshots[domain] = try StartupLaunchctl.snapshot(domain) }
            catch { warnings.append("\(domain): \(error.localizedDescription)") }
        }
        let sources: [(URL, LeafStartupItem.Kind, String)] = [
            (home.appendingPathComponent("Library/LaunchAgents"), .userAgent, gui),
            (URL(fileURLWithPath: "/Library/LaunchAgents"), .systemAgent, gui),
            (URL(fileURLWithPath: "/Library/LaunchDaemons"), .daemon, "system"),
            (URL(fileURLWithPath: "/System/Library/LaunchAgents"), .systemAgent, gui),
            (URL(fileURLWithPath: "/System/Library/LaunchDaemons"), .daemon, "system")
        ]
        var items: [LeafStartupItem] = []
        for (directory, kind, domain) in sources {
            guard fm.fileExists(atPath: directory.path) else { continue }
            do {
                let files = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey])
                for file in files where file.pathExtension == "plist" {
                    do {
                        let plist = try readPlist(file)
                        guard let label = plist["Label"] as? String, StartupLaunchctl.validLabel(label) else { continue }
                        let snapshot = snapshots[domain]
                        let pid = snapshot?.services[label]
                        items.append(LeafStartupItem(url: file, label: label, kind: kind, domain: domain,
                            loaded: snapshot.map { $0.services[label] != nil }, pid: pid.flatMap { $0 > 0 ? $0 : nil },
                            disabled: snapshot.map { $0.disabled[label] ?? (plist["Disabled"] as? Bool ?? false) },
                            executable: plist["Program"] as? String ?? (plist["ProgramArguments"] as? [String])?.first))
                    } catch { warnings.append("\(file.lastPathComponent): \(error.localizedDescription)") }
                }
            } catch { warnings.append("\(directory.path): \(error.localizedDescription)") }
        }
        // Embedded helpers are candidates only. Presence does not establish registration.
        for directory in [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")] {
            guard let apps = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { continue }
            for app in apps where app.pathExtension == "app" {
                for relative in ["Contents/Library/LoginItems", "Contents/Library/LaunchAgents", "Contents/Library/LaunchDaemons"] {
                    guard let helpers = try? fm.contentsOfDirectory(at: app.appendingPathComponent(relative), includingPropertiesForKeys: nil) else { continue }
                    for helper in helpers where helper.pathExtension == "app" || helper.pathExtension == "plist" {
                        let label: String
                        if helper.pathExtension == "plist", let plist = try? readPlist(helper) { label = plist["Label"] as? String ?? helper.deletingPathExtension().lastPathComponent }
                        else { label = Bundle(url: helper)?.bundleIdentifier ?? helper.deletingPathExtension().lastPathComponent }
                        items.append(LeafStartupItem(url: helper, label: "\(app.deletingPathExtension().lastPathComponent) · \(label)", kind: .embedded, domain: nil, loaded: nil, pid: nil, disabled: nil, executable: nil))
                    }
                }
            }
        }
        return (items.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }, warnings)
    }

    static func readPlist(_ url: URL) throws -> [String: Any] {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard ((attributes[.size] as? NSNumber)?.intValue ?? 0) < 1_000_000,
              let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any] else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return plist
    }

    struct MutationState: Sendable {
        let loaded: Bool
        let pid: Int?
    }

    static func change(_ item: LeafStartupItem, enable: Bool) throws -> MutationState {
        let homeAgents = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents").resolvingSymlinksInPath()
        let values = try item.url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        guard item.kind == .userAgent, item.domain == "gui/\(getuid())", values.isSymbolicLink != true,
              values.isRegularFile == true, item.url.deletingLastPathComponent().resolvingSymlinksInPath() == homeAgents,
              let label = try readPlist(item.url)["Label"] as? String, label == item.label,
              StartupLaunchctl.validLabel(label), let domain = item.domain else { throw StartupFailure.changedFile }
        let attributes = try FileManager.default.attributesOfItem(atPath: item.url.path)
        guard (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue,
              permissions & 0o022 == 0 else { throw StartupFailure.unsafeOwnership }
        let before = try StartupLaunchctl.snapshot(domain)
        let plistDisabled = try readPlist(item.url)["Disabled"] as? Bool ?? false
        let wasDisabled = before.disabled[label] ?? plistDisabled
        let target = "\(domain)/\(label)"
        func checked(_ args: [String]) throws {
            let result = try StartupLaunchctl.run(args)
            guard result.status == 0 else { throw StartupFailure.command(result.output) }
        }
        if enable {
            try checked(["enable", target])
            if before.services[label] == nil {
                do { try checked(["bootstrap", domain, item.url.path]) }
                catch {
                    if wasDisabled { _ = try? StartupLaunchctl.run(["disable", target]) }
                    throw error
                }
            }
        } else {
            // Disable first, so an on-demand service cannot immediately restart.
            try checked(["disable", target])
            if before.services[label] != nil {
                do { try checked(["bootout", target]) }
                catch {
                    if !wasDisabled { _ = try? StartupLaunchctl.run(["enable", target]) }
                    throw error
                }
            }
        }
        let after = try StartupLaunchctl.snapshot(domain)
        // An enabled on-demand/one-shot service may exit and unregister immediately.
        // Successful bootstrap + enabled override is the requested policy; registration
        // and current PID are reported independently instead of requiring a live task.
        guard after.disabled[label] == !enable, enable || after.services[label] == nil else {
            throw StartupFailure.command("launchctl verification did not match the requested state. Refresh to inspect current state.")
        }
        return MutationState(loaded: after.services[label] != nil, pid: after.services[label].flatMap { $0 > 0 ? $0 : nil })
    }
}

@MainActor
private final class StartupItemsModel: ObservableObject {
    @Published var items: [LeafStartupItem] = []
    @Published var busy = false
    @Published var scanned = false
    @Published var warnings: [String] = []
    @Published var message: String?

    func scan() async {
        guard !busy else { return }
        busy = true
        let result = await Task.detached(priority: .utility) { StartupInventory.scan() }.value
        items = result.items; warnings = result.warnings; scanned = true; busy = false
    }

    func change(_ item: LeafStartupItem, enable: Bool) async -> (title: String, detail: String, succeeded: Bool)? {
        guard !busy else { return nil }
        busy = true; message = nil
        let result = await Task.detached(priority: .userInitiated) { () -> Result<StartupInventory.MutationState, Error> in
            do { return .success(try StartupInventory.change(item, enable: enable)) }
            catch { return .failure(error) }
        }.value
        let succeeded: Bool
        switch result {
        case .success(let state):
            succeeded = true
            let policy = enable ? StartupWords.text("已允许自动加载", "Automatic loading enabled") : StartupWords.text("自动加载已停用", "Automatic loading disabled")
            let registration = state.loaded ? StartupWords.text("当前已加载", "Currently loaded") : StartupWords.text("当前未加载", "Not currently loaded")
            let running = state.pid.map { "PID \($0)" } ?? StartupWords.text("当前未运行", "Not currently running")
            message = [policy, registration, running].joined(separator: " · ")
        case .failure(let error):
            succeeded = false
            message = StartupWords.text("操作未完成：", "Operation incomplete: ") + error.localizedDescription
        }
        let title = enable ? StartupWords.text("启用启动项", "Enable startup item") : StartupWords.text("停用启动项", "Disable startup item")
        let detail = [item.label, item.url.path, message ?? ""].joined(separator: "\n")
        busy = false
        await scan()
        return (title, detail, succeeded)
    }
}

/// Embed in SoftwarePage. Inventory is read only after the user presses Refresh.
struct StartupItemsView: View {
    let onResult: (String, String, Bool) -> Void
    @StateObject private var model = StartupItemsModel()
    @EnvironmentObject private var language: LanguageStore
    @State private var search = ""
    @State private var group = 0
    @State private var pending: LeafStartupItem?
    @State private var enablePending = false
    @State private var confirm = false
    init(onResult: @escaping (String, String, Bool) -> Void = { _, _, _ in }) {
        self.onResult = onResult
    }
    private func t(_ zh: String, _ en: String) -> String { StartupWords.text(zh, en) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(t("启动项", "Startup items"), systemImage: "power").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button { Task { await model.scan() } } label: {
                    Label(model.busy ? t("正在读取…", "Reading…") : t("读取启动项", "Read startup items"), systemImage: "arrow.clockwise")
                }.buttonStyle(SecondaryButtonStyle()).disabled(model.busy)
                Button(t("登录项设置", "Login Items settings")) { openSettings() }.buttonStyle(SecondaryButtonStyle())
            }
            Text(t("枚举用户与系统 launchd 文件、常见应用目录中的嵌入辅助项。不会覆盖所有后台项目；注册、运行和停用状态分别显示。系统项与嵌入项需在系统设置或所属应用中管理。", "Lists user/system launchd files and embedded helpers in common application folders. This does not cover every background item. Registration, running and disabled states are distinct. Manage system and embedded items in System Settings or their owning app."))
                .font(.caption).foregroundStyle(ForestPalette.secondaryInk)
            if let message = model.message { Text(message).font(.caption).textSelection(.enabled) }
            if !model.warnings.isEmpty {
                DisclosureGroup(t("部分项目读取失败（\(model.warnings.count)）", "Some reads failed (\(model.warnings.count))")) {
                    ForEach(Array(model.warnings.enumerated()), id: \.offset) { _, warning in Text(warning).font(.caption2).textSelection(.enabled) }
                }
            }
            if model.scanned {
                Picker(t("类别", "Category"), selection: $group) {
                    Text(t("用户", "User")).tag(0)
                    Text(t("系统", "System")).tag(1)
                    Text(t("应用内嵌", "Embedded")).tag(2)
                }.pickerStyle(.segmented)
                TextField(t("搜索名称或路径", "Search name or path"), text: $search).textFieldStyle(.roundedBorder)
                Text(t("\(filtered.count) 项", "\(filtered.count) items")).font(.caption).foregroundStyle(ForestPalette.secondaryInk)
                List {
                    ForEach(filtered) { item in row(item).listRowBackground(Color.clear) }
                }.listStyle(.plain).buttonStyle(.borderless).scrollContentBackground(.hidden).frame(height: 340)
                .overlay { if filtered.isEmpty { Text(t("没有匹配的启动项", "No matching startup items")).font(.system(size: 13)).foregroundStyle(ForestPalette.secondaryInk) } }
            } else {
                Text(t("点击读取后显示清单，不会自动改动启动项。", "Read the inventory to begin. Reading does not change startup items.")).font(.caption).padding(.vertical, 16)
            }
        }
        .confirmationDialog(enablePending ? t("启用并加载这个启动项？", "Enable and load this startup item?") : t("停用这个启动项？", "Disable this startup item?"), isPresented: $confirm, titleVisibility: .visible) {
            Button(enablePending ? t("启用并加载", "Enable and load") : t("停用", "Disable"), role: enablePending ? nil : .destructive) {
                if let pending {
                    let shouldEnable = enablePending
                    Task {
                        if let result = await model.change(pending, enable: shouldEnable) {
                            onResult(result.title, result.detail, result.succeeded)
                        }
                    }
                }
            }
            Button(t("取消", "Cancel"), role: .cancel) { pending = nil }
        } message: {
            let warning = t("停用会停止当前服务并阻止再次自动加载；启用可能立即启动后台进程。文件不会被删除。", "Disabling stops the service and prevents automatic loading. Enabling may start a background process immediately. Its file is retained.")
            let lines: [String] = [pending?.label ?? "", pending?.url.path ?? "", warning]
            Text(lines.joined(separator: "\n"))
        }
    }

    private var filtered: [LeafStartupItem] {
        model.items.filter {
            let category = $0.kind == .userAgent ? 0 : ($0.kind == .embedded ? 2 : 1)
            return category == group && (search.isEmpty || $0.label.localizedCaseInsensitiveContains(search) || $0.url.path.localizedCaseInsensitiveContains(search))
        }
    }

    private func row(_ item: LeafStartupItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: item.kind == .embedded ? "app.badge" : "leaf").foregroundStyle(ForestPalette.moss).padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.label).font(.system(size: 13, weight: .medium)).textSelection(.enabled)
                Text(item.url.path).font(.system(size: 10, design: .monospaced)).lineLimit(1).truncationMode(.middle).foregroundStyle(ForestPalette.secondaryInk).textSelection(.enabled)
                Text(status(item)).font(.caption2).foregroundStyle(ForestPalette.secondaryInk)
                if let executable = item.executable { Text(executable).font(.caption2).foregroundStyle(ForestPalette.secondaryInk).lineLimit(1).truncationMode(.middle) }
            }
            Spacer(minLength: 4)
            if item.editable {
                Menu(t("管理", "Manage")) {
                    Button(t("启用并加载", "Enable and load")) { pending = item; enablePending = true; confirm = true }
                    Button(t("停用", "Disable")) { pending = item; enablePending = false; confirm = true }
                }.menuStyle(.borderlessButton).fixedSize().disabled(model.busy)
            } else {
                Button { openSettings() } label: { Image(systemName: "gearshape") }.buttonStyle(.plain).help(t("需要系统设置或所属应用管理", "Manage in System Settings or the owning app"))
            }
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "folder") }.buttonStyle(.plain).help(t("在 Finder 中显示", "Show in Finder"))
        }
        .padding(.vertical, 10).help(item.url.path)
        .contextMenu {
            Button(t("在 Finder 中显示", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button(t("复制路径", "Copy path")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.url.path, forType: .string) }
        }
    }

    private func status(_ item: LeafStartupItem) -> String {
        guard item.kind != .embedded else { return t("内嵌辅助项 · 注册状态未确认", "Embedded helper · registration not established") }
        let registration = item.loaded.map { $0 ? t("已加载", "Loaded") : t("未加载", "Not loaded") } ?? t("加载状态未知", "Loading state unknown")
        let policy = item.disabled.map { $0 ? t("自动加载已停用", "Automatic loading disabled") : t("未设停用", "Not disabled") } ?? t("停用状态未知", "Disabled state unknown")
        let running = item.pid.map { "PID \($0)" } ?? (item.loaded == nil ? t("运行状态未知", "Running state unknown") : t("当前未运行", "Not currently running"))
        return [registration, policy, running].joined(separator: " · ")
    }

    private func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") { NSWorkspace.shared.open(url) }
    }
}
