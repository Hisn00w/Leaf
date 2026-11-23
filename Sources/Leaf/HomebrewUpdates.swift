import Combine
import Darwin
import Foundation
import SwiftUI

// Local protocol evidence (read only): /opt/homebrew/Library/Homebrew/cmd/outdated.rb,
// json_info and run: a NAMED outdated query exits 1 when valid outdated items exist;
// an unnamed complete query exits 0. An arbitrary exit 1 is never an empty success.
// This adapter handles Homebrew only, not Sparkle/Electron/App Store installation.
enum LeafBrewKind: String, CaseIterable, Identifiable, Codable {
    case formula, cask
    var id: String { rawValue }
    var option: String { self == .formula ? "--formula" : "--cask" }
    var jsonKey: String { self == .formula ? "formulae" : "casks" }
}

struct LeafBrewUpdate: Identifiable, Hashable {
    let kind: LeafBrewKind
    let token: String
    let installed: [String]
    let target: String
    let pinned: Bool
    var id: String { kind.rawValue + ":" + token }
}

private actor LeafBrewGate {
    static let shared = LeafBrewGate()
    private var held = false
    func acquire() -> Bool { guard !held else { return false }; held = true; return true }
    func release() { held = false }
}

private enum LeafBrewError: LocalizedError {
    case missing, busy, token, malformed, oversized, status(Int32, String), timeout, verification(String)
    var errorDescription: String? {
        switch self {
        case .missing: return "Homebrew was not found at /opt/homebrew/bin/brew or /usr/local/bin/brew."
        case .busy: return "Another Leaf Homebrew operation is running."
        case .token: return "Invalid Homebrew token."
        case .malformed: return "Homebrew returned unexpected JSON; no empty-success result was substituted."
        case .oversized: return "Homebrew JSON exceeds 8 MiB."
        case .status(let code, let output): return "Homebrew exit status \(code).\n\(output)"
        case .timeout: return "Homebrew operation timed out; its process group was stopped."
        case .verification(let reason): return "Installed-version verification failed: " + reason
        }
    }
    @MainActor var message: String {
        switch self {
        case .missing: return brewText("未在 /opt/homebrew/bin/brew 或 /usr/local/bin/brew 找到 Homebrew。", errorDescription!)
        case .busy: return brewText("另一个 Leaf Homebrew 操作正在运行。", errorDescription!)
        case .token: return brewText("Homebrew 标识无效，已阻止执行。", errorDescription!)
        case .malformed: return brewText("Homebrew 返回了非预期 JSON，没有将错误当成空结果。", errorDescription!)
        case .oversized: return brewText("Homebrew JSON 超过 8 MiB 限制。", errorDescription!)
        case .status(let code, let output): return brewText("Homebrew 退出状态：", "Homebrew exit status: ") + String(code) + "\n" + output
        case .timeout: return brewText("Homebrew 操作超时，已停止本次进程组。", errorDescription!)
        case .verification(let reason): return brewText("无法核实已安装版本：", "Installed-version verification failed: ") + reason
        }
    }
}

private struct LeafBrewProcessResult {
    let exitCode: Int32
    let stdout: Data
    let stderr: String
    let oversized: Bool
}

private enum LeafBrewProcess {
    static func executable() throws -> String {
        guard let path = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else { throw LeafBrewError.missing }
        return path
    }
    static func validToken(_ token: String) -> Bool {
        // Require an alphanumeric first character for every tap-qualified component;
        // reject whitespace, escapes, options, empty path components, '.' and '..'.
        let parts = token.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 3, token.utf8.count <= 256 else { return false }
        return parts.allSatisfy { part in
            guard let first = part.utf8.first, asciiAlphanumeric(first) else { return false }
            return part.utf8.allSatisfy { asciiAlphanumeric($0) || [43, 45, 46, 64, 95].contains($0) }
        }
    }
    private static func asciiAlphanumeric(_ value: UInt8) -> Bool {
        (48...57).contains(value) || (65...90).contains(value) || (97...122).contains(value)
    }

    static func run(arguments: [String], timeout: TimeInterval,
                    progress: @escaping @Sendable (String) -> Void) async throws -> LeafBrewProcessResult {
        try Task.checkCancellation()
        let executable = try executable()
        let out = Pipe(), err = Pipe()
        defer {
            try? out.fileHandleForReading.close(); try? out.fileHandleForWriting.close()
            try? err.fileHandleForReading.close(); try? err.fileHandleForWriting.close()
        }
        let stdoutFD = out.fileHandleForReading.fileDescriptor, stderrFD = err.fileHandleForReading.fileDescriptor
        for descriptor in [stdoutFD, stderrFD] {
            let flags = fcntl(descriptor, F_GETFL)
            guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) >= 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_adddup2(&actions, out.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&actions, err.fileHandleForWriting.fileDescriptor, STDERR_FILENO)
        posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addclose(&actions, stdoutFD)
        posix_spawn_file_actions_addclose(&actions, stderrFD)
        // An independent process group includes brew's Ruby/download subprocesses.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&attributes, 0)
        let inherited = ProcessInfo.processInfo.environment
        var environment = [
            "HOME=\(FileManager.default.homeDirectoryForCurrentUser.path)",
            "PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            "HOMEBREW_NO_ANALYTICS=1", "HOMEBREW_NO_INSTALL_CLEANUP=1", "NONINTERACTIVE=1",
            "LANG=\(inherited["LANG"] ?? "en_US.UTF-8")"
        ]
        for key in ["USER", "LOGNAME", "TMPDIR"] { if let value = inherited[key] { environment.append("\(key)=\(value)") } }
        let argv = ([executable] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
        var pid: pid_t = 0
        let spawnResult = argv.withUnsafeBufferPointer { av in
            envp.withUnsafeBufferPointer { ev in
                posix_spawn(&pid, executable, &actions, &attributes,
                            UnsafeMutablePointer(mutating: av.baseAddress!), UnsafeMutablePointer(mutating: ev.baseAddress!))
            }
        }
        guard spawnResult == 0 else { throw POSIXError(POSIXErrorCode(rawValue: spawnResult) ?? .EIO) }
        try? out.fileHandleForWriting.close(); try? err.fileHandleForWriting.close()
        var stdout = Data(), stderr = Data(), tail = Data()
        var oversized = false, status: Int32 = 0, timedOut = false, cancelled = false
        let deadline = Date().addingTimeInterval(timeout)
        var lastPublish = Date.distantPast
        func drain(_ descriptor: Int32, isError: Bool) {
            var buffer = [UInt8](repeating: 0, count: 8_192)
            for _ in 0..<32 {
                let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
                guard count > 0 else { if count < 0 && errno == EINTR { continue }; break }
                let chunk = Data(buffer.prefix(count))
                if isError {
                    stderr.append(chunk)
                    if stderr.count > 65_536 { stderr.removeFirst(stderr.count - 65_536) }
                } else if stdout.count + chunk.count <= 8 * 1024 * 1024 { stdout.append(chunk) }
                else { oversized = true }
                tail.append(chunk)
                if tail.count > 65_536 { tail.removeFirst(tail.count - 65_536) }
            }
        }
        var completed = false
        while !completed {
            drain(stdoutFD, isError: false); drain(stderrFD, isError: true)
            if Date().timeIntervalSince(lastPublish) >= 0.1 {
                progress(String(decoding: tail, as: UTF8.self)); lastPublish = Date()
            }
            let waited = waitpid(pid, &status, WNOHANG)
            if waited == pid { completed = true; break }
            if waited < 0 && errno != EINTR {
                // Still stop only our spawned group; never target unrelated brew processes.
                kill(-pid, SIGTERM)
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .ECHILD)
            }
            if Task.isCancelled || Date() >= deadline {
                cancelled = Task.isCancelled; timedOut = !cancelled
                kill(-pid, SIGTERM)
                let grace = Date().addingTimeInterval(2)
                while Date() < grace {
                    drain(stdoutFD, isError: false); drain(stderrFD, isError: true)
                    if waitpid(pid, &status, WNOHANG) == pid { completed = true; break }
                    usleep(25_000)
                }
                // Ensure a downloader that outlived the brew parent is also stopped.
                kill(-pid, SIGKILL)
                if !completed { while waitpid(pid, &status, 0) < 0 && errno == EINTR {} }
                completed = true; break
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        drain(stdoutFD, isError: false); drain(stderrFD, isError: true)
        progress(String(decoding: tail, as: UTF8.self))
        if cancelled { throw CancellationError() }
        if timedOut { throw LeafBrewError.timeout }
        let signal = status & 0x7f
        let exit = signal == 0 ? ((status >> 8) & 0xff) : 128 + signal
        return LeafBrewProcessResult(exitCode: exit, stdout: stdout,
                                    stderr: String(decoding: stderr, as: UTF8.self), oversized: oversized)
    }
}

private enum LeafBrewAdapter {
    static func parseOutdated(_ result: LeafBrewProcessResult, named: LeafBrewUpdate? = nil) throws -> [LeafBrewUpdate] {
        guard !result.oversized else { throw LeafBrewError.oversized }
        guard let json = try? JSONSerialization.jsonObject(with: result.stdout) as? [String: Any],
              let formulae = json["formulae"] as? [[String: Any]], let casks = json["casks"] as? [[String: Any]] else {
            if result.exitCode != 0 { throw LeafBrewError.status(result.exitCode, result.stderr) }
            throw LeafBrewError.malformed
        }
        var entries: [LeafBrewUpdate] = []
        for (kind, rows) in [(LeafBrewKind.formula, formulae), (.cask, casks)] {
            for row in rows {
                guard let token = row["name"] as? String, LeafBrewProcess.validToken(token),
                      let installed = row["installed_versions"] as? [String], !installed.isEmpty,
                      let target = row["current_version"] as? String, !target.isEmpty else { throw LeafBrewError.malformed }
                entries.append(LeafBrewUpdate(kind: kind, token: token, installed: installed,
                    target: target, pinned: row["pinned"] as? Bool ?? false))
            }
        }
        // Only a valid nonempty named outdated response justifies exit 1.
        let namedOutdated = named.map { expected in entries.contains { $0.kind == expected.kind && sameToken($0.token, expected.token) } } ?? false
        guard result.exitCode == 0 || (result.exitCode == 1 && named != nil && namedOutdated) else {
            throw LeafBrewError.status(result.exitCode, result.stderr)
        }
        return entries
    }
    static func sameToken(_ lhs: String, _ rhs: String) -> Bool {
        if lhs == rhs { return true }
        let left = lhs.split(separator: "/"), right = rhs.split(separator: "/")
        // Homebrew sometimes returns an unqualified name. Two explicit taps,
        // however, must never be treated as the same package by basename alone.
        guard left.count == 1 || right.count == 1 else { return false }
        return left.last == right.last
    }
    static func check(_ kinds: Set<LeafBrewKind>, progress: @escaping @Sendable (String) -> Void) async throws -> [LeafBrewUpdate] {
        let options = kinds.count == 1 ? [kinds.first!.option] : []
        let result = try await LeafBrewProcess.run(arguments: ["outdated", "--json=v2", "--greedy"] + options + ["--"], timeout: 180, progress: progress)
        let entries = try parseOutdated(result)
        return entries.filter { kinds.contains($0.kind) }
    }
    static func upgrade(_ entry: LeafBrewUpdate, progress: @escaping @Sendable (String) -> Void) async throws -> String {
        guard LeafBrewProcess.validToken(entry.token) else { throw LeafBrewError.token }
        // Recheck the approved target before any mutation. If metadata changed, require a new review.
        let before = try await LeafBrewProcess.run(arguments: ["outdated", "--json=v2", "--greedy", entry.kind.option, "--", entry.token], timeout: 180, progress: progress)
        let current = try parseOutdated(before, named: entry)
        guard let match = current.first(where: { $0.kind == entry.kind && sameToken($0.token, entry.token) }), match.target == entry.target else {
            throw LeafBrewError.verification("target changed or no longer outdated; check again")
        }
        let update = try await LeafBrewProcess.run(arguments: ["upgrade", entry.kind.option, "--", entry.token], timeout: 1800, progress: progress)
        guard update.exitCode == 0 else { throw LeafBrewError.status(update.exitCode, update.stderr) }
        // Exit zero alone never means verified installation. Read the installed receipt again.
        let info = try await LeafBrewProcess.run(arguments: ["info", "--json=v2", entry.kind.option, "--", entry.token], timeout: 180, progress: progress)
        guard info.exitCode == 0 else { throw LeafBrewError.status(info.exitCode, info.stderr) }
        guard !info.oversized else { throw LeafBrewError.oversized }
        guard let json = try? JSONSerialization.jsonObject(with: info.stdout) as? [String: Any],
              let rows = json[entry.kind.jsonKey] as? [[String: Any]],
              let row = rows.first(where: { row in
                  let name = row["full_name"] as? String ?? row["full_token"] as? String ?? row["name"] as? String ?? row["token"] as? String ?? ""
                  return sameToken(name, entry.token)
              }) else { throw LeafBrewError.malformed }
        let installed: [String]
        if entry.kind == .formula {
            guard let records = row["installed"] as? [[String: Any]] else { throw LeafBrewError.malformed }
            installed = records.compactMap { $0["version"] as? String }
        } else if let version = row["installed"] as? String { installed = [version] }
        else { throw LeafBrewError.malformed }
        guard entry.target != "latest", entry.target != "HEAD", installed.contains(entry.target) else {
            throw LeafBrewError.verification("expected \(entry.target); receipt reports \(installed.joined(separator: ", "))")
        }
        let after = try await LeafBrewProcess.run(arguments: ["outdated", "--json=v2", "--greedy", entry.kind.option, "--", entry.token], timeout: 180, progress: progress)
        let remaining = try parseOutdated(after, named: entry)
        guard !remaining.contains(where: { $0.kind == entry.kind && sameToken($0.token, entry.token) }) else {
            throw LeafBrewError.verification("Homebrew still reports this item as outdated")
        }
        return installed.joined(separator: ", ")
    }
}

@MainActor
final class LeafHomebrewUpdateModel: ObservableObject {
    @Published private(set) var entries: [LeafBrewUpdate] = []
    @Published var selected: Set<String> = []
    @Published private(set) var isBusy = false
    @Published private(set) var message = ""
    @Published private(set) var output = ""
    @Published private(set) var itemMessages: [String: String] = [:]
    @Published private(set) var checkedAt: Date?
    @Published private(set) var ignored: [String: String]
    private var work: Task<Void, Never>?
    private let ignoreKey = "leaf.homebrew.ignoredVersions.v1"
    init() { ignored = UserDefaults.standard.dictionary(forKey: "leaf.homebrew.ignoredVersions.v1") as? [String: String] ?? [:] }
    func isIgnored(_ entry: LeafBrewUpdate) -> Bool { ignored[entry.id] == entry.target }
    func ignore(_ entry: LeafBrewUpdate) { ignored[entry.id] = entry.target; selected.remove(entry.id); saveIgnores() }
    func restore(_ entry: LeafBrewUpdate) { ignored.removeValue(forKey: entry.id); saveIgnores() }
    func restoreAllIgnores() { ignored = [:]; saveIgnores() }
    private func saveIgnores() { UserDefaults.standard.set(ignored, forKey: ignoreKey) }
    private func progress() -> @Sendable (String) -> Void {
        { [weak self] text in Task { @MainActor in self?.output = text } }
    }
    func check(kinds: Set<LeafBrewKind>) {
        guard !isBusy, !kinds.isEmpty else { return }
        isBusy = true; output = ""; message = brewText("正在检查 Homebrew…", "Checking Homebrew…")
        let progress = progress()
        work = Task { [weak self] in
            guard await LeafBrewGate.shared.acquire() else {
                self?.completeError(LeafBrewError.busy); return
            }
            let worker = Task.detached(priority: .utility) { try await LeafBrewAdapter.check(kinds, progress: progress) }
            do {
                let found = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                if let self {
                    self.entries.removeAll { kinds.contains($0.kind) }
                    self.entries.append(contentsOf: found)
                    self.entries.sort { $0.token.localizedStandardCompare($1.token) == .orderedAscending }
                    self.selected = self.selected.intersection(Set(self.entries.map(\.id)))
                    self.checkedAt = Date()
                    self.message = brewText("检查完成；发现更新：", "Check completed; updates found: ") + String(found.count)
                }
            } catch {
                self?.completeError(error)
            }
            await LeafBrewGate.shared.release()
            self?.isBusy = false; self?.work = nil
        }
    }
    func upgrade(_ approved: [LeafBrewUpdate], onResult: @escaping (String, String, Bool) -> Void) {
        guard !isBusy, !approved.isEmpty,
              approved.allSatisfy({ entry in entries.contains(entry) && !isIgnored(entry) }) else { return }
        isBusy = true; output = ""; message = brewText("正在逐项更新…", "Updating one item at a time…")
        let progress = progress()
        work = Task { [weak self] in
            guard await LeafBrewGate.shared.acquire() else { self?.completeError(LeafBrewError.busy); return }
            guard await ApplicationMutationGate.shared.acquire() else {
                await LeafBrewGate.shared.release()
                self?.completeError(LeafBrewError.busy); return
            }
            var successes = 0, failures = 0
            for (index, entry) in approved.enumerated() {
                if Task.isCancelled {
                    for pending in approved[index...] {
                        let detail = brewText("已取消，尚未执行此项目。", "Cancelled before this item was started.")
                        self?.itemMessages[pending.id] = detail
                        onResult(pending.token, detail, false)
                    }
                    break
                }
                let worker = Task.detached(priority: .utility) { try await LeafBrewAdapter.upgrade(entry, progress: progress) }
                do {
                    let installed = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                    let detail = brewText("已核对 Homebrew 安装记录及更新状态：", "Verified Homebrew receipt and outdated status: ") + installed
                    self?.itemMessages[entry.id] = detail; self?.entries.removeAll { $0.id == entry.id }; self?.selected.remove(entry.id)
                    successes += 1; onResult(entry.token, detail, true)
                } catch {
                    let detail = Self.errorMessage(error)
                    self?.itemMessages[entry.id] = detail
                    failures += 1; onResult(entry.token, detail, false)
                }
            }
            await ApplicationMutationGate.shared.release()
            await LeafBrewGate.shared.release()
            self?.message = brewText("本批次已核实：", "Verified in this batch: ") + String(successes)
                + brewText("；失败或未核实：", "; failed or unverified: ") + String(failures)
                + (Task.isCancelled ? brewText("。已取消；已执行的更改不会自动撤销。", ". Cancelled; changes already made are not automatically undone.") : "")
            self?.isBusy = false; self?.work = nil
        }
    }
    func cancel() { work?.cancel() }
    private func completeError(_ error: Error) { message = Self.errorMessage(error); isBusy = false; work = nil }
    private static func errorMessage(_ error: Error) -> String {
        if error is CancellationError { return brewText("已取消；请重新检查安装状态。", "Cancelled; check installed status again.") }
        return (error as? LeafBrewError)?.message ?? error.localizedDescription
    }
    deinit { work?.cancel() }
}

@MainActor private func brewText(_ chinese: String, _ english: String) -> String {
    LanguageStore.shared.code.hasPrefix("zh") ? chinese : english
}

struct HomebrewUpdatesView: View {
    var onResult: (String, String, Bool) -> Void
    @EnvironmentObject private var language: LanguageStore
    @StateObject private var model = LeafHomebrewUpdateModel()
    @State private var kinds: Set<LeafBrewKind> = Set(LeafBrewKind.allCases)
    @State private var approved: [LeafBrewUpdate] = []
    @State private var showIgnored = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Homebrew").font(.system(size: 13, weight: .medium))
            Text(brewText("支持 Cask 与 Formula。Homebrew 可能自行刷新软件源；更新依赖也可能一同改变。Cask 检查包含自动更新应用与 latest 项，latest/HEAD 无法通过固定版本核验，因此不提供一键更新。", "Supports Casks and Formulae. Homebrew may refresh metadata and change dependencies. Cask checks include auto-updating apps and latest items; latest/HEAD have no fixed verifiable target and cannot be updated here."))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                ForEach(LeafBrewKind.allCases) { kind in
                    Toggle(kind == .formula ? "Formula" : "Cask", isOn: Binding(get: { kinds.contains(kind) }, set: { if $0 { kinds.insert(kind) } else { kinds.remove(kind) } }))
                        .toggleStyle(.checkbox).disabled(model.isBusy)
                }
                Spacer()
                Button(brewText("检查所选类型", "Check selected types")) { model.check(kinds: kinds) }.disabled(model.isBusy || kinds.isEmpty)
                if model.isBusy { ProgressView().controlSize(.small); Button(brewText("取消", "Cancel")) { model.cancel() } }
            }
            if !model.message.isEmpty { Text(model.message).font(.caption).textSelection(.enabled) }
            if let date = model.checkedAt { Text(brewText("最近检查：", "Last checked: ") + date.formatted()).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Toggle(brewText("显示忽略的版本", "Show ignored versions"), isOn: $showIgnored).toggleStyle(.checkbox)
                if !model.ignored.isEmpty {
                    Button(brewText("恢复全部忽略（", "Restore all ignored versions (") + String(model.ignored.count) + ")") { model.restoreAllIgnores() }.disabled(model.isBusy)
                }
                Spacer()
                Button(brewText("审阅所选更新…", "Review selected updates…")) {
                    approved = model.entries.filter { model.selected.contains($0.id) && !model.isIgnored($0) && canUpgrade($0) }
                }.disabled(model.isBusy || !model.entries.contains { model.selected.contains($0.id) && !model.isIgnored($0) && canUpgrade($0) })
            }
            if !model.entries.isEmpty {
                List {
            ForEach(model.entries.filter { kinds.contains($0.kind) && (showIgnored || !model.isIgnored($0)) }) { entry in
                HStack(alignment: .top) {
                    Toggle("", isOn: Binding(get: { model.selected.contains(entry.id) }, set: { if $0 { model.selected.insert(entry.id) } else { model.selected.remove(entry.id) } }))
                        .labelsHidden().accessibilityLabel(entry.token).disabled(model.isBusy || model.isIgnored(entry) || !canUpgrade(entry))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.token + " · " + entry.kind.rawValue).font(.system(size: 13, weight: .medium))
                        Text(entry.installed.joined(separator: ", ") + " → " + entry.target).font(.caption.monospacedDigit())
                        if entry.pinned { Text(brewText("已固定版本，请先在 Homebrew 中决定是否解除固定。", "Pinned; decide in Homebrew whether to unpin first.")).font(.caption).foregroundStyle(.secondary) }
                        if !canUpgrade(entry) && !entry.pinned { Text(brewText("无固定可核验版本，请使用原应用或终端处理。", "No fixed verifiable target; use the original app or terminal.")).font(.caption).foregroundStyle(.secondary) }
                        if let message = model.itemMessages[entry.id] { Text(message).font(.caption).textSelection(.enabled) }
                    }
                    Spacer()
                    if model.isIgnored(entry) { Button(brewText("恢复此版本", "Restore version")) { model.restore(entry) }.disabled(model.isBusy) }
                    else {
                        Button(brewText("忽略此版本", "Ignore version")) { model.ignore(entry) }.disabled(model.isBusy)
                        Button(brewText("更新…", "Update…")) { approved = [entry] }.disabled(model.isBusy || !canUpgrade(entry))
                    }
                }.padding(.vertical, 9).listRowBackground(Color.clear)
            }
                }.listStyle(.plain).buttonStyle(.borderless).scrollContentBackground(.hidden).frame(height: 300)
            }
            if !model.output.isEmpty {
                DisclosureGroup(brewText("实时命令输出（仅保留末尾 64 KiB）", "Live command output (last 64 KiB)")) {
                    ScrollView { Text(model.output).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 180)
                }
            }
        }
        .id(language.code)
        .sheet(isPresented: Binding(get: { !approved.isEmpty }, set: { if !$0 { approved = [] } })) {
            VStack(alignment: .leading, spacing: 16) {
                Text(brewText("确认更新以下项目", "Confirm these updates")).font(.title2)
                Text(brewText("请先保存工作并自行退出相关应用。不会代你退出应用。Homebrew 可能更新依赖；中途取消不会撤销已完成的更改。", "Save your work and quit affected apps yourself. Apps will not be closed automatically. Homebrew may update dependencies; cancelling does not undo completed changes."))
                ScrollView { VStack(alignment: .leading, spacing: 8) { ForEach(approved) { entry in Text(entry.token + ": " + entry.installed.joined(separator: ", ") + " → " + entry.target) } } }.frame(maxHeight: 240)
                HStack { Spacer(); Button(brewText("取消", "Cancel")) { approved = [] }; Button(brewText("确认更新", "Confirm updates")) { let batch = approved; approved = []; model.upgrade(batch, onResult: onResult) }.keyboardShortcut(.defaultAction) }
            }.padding(24).frame(width: 620)
        }
        .onDisappear { model.cancel() }
    }
    private func canUpgrade(_ entry: LeafBrewUpdate) -> Bool { !entry.pinned && !["latest", "HEAD"].contains(entry.target) }
}
