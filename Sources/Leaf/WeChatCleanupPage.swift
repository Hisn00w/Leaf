import AppKit
import Combine
import SwiftUI

private struct WeChatScanSnapshot: Sendable {
    var result: WeChatScanResult
    var roots: [URL]
    var inaccessible: [String]
}

private final class WeChatScanProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = WeChatScanProgress()
    private var done = false

    func update(_ progress: WeChatScanProgress) {
        lock.lock(); stored = progress; lock.unlock()
    }

    func finish() {
        lock.lock(); done = true; lock.unlock()
    }

    func snapshot() -> (WeChatScanProgress, Bool) {
        lock.lock(); defer { lock.unlock() }
        return (stored, done)
    }
}

enum WeChatSourceFilter: String, CaseIterable, Identifiable {
    case all, attachments, cache
    var id: String { rawValue }
    @MainActor var title: String {
        switch self {
        case .all: tr("全部来源")
        case .attachments: tr("聊天附件")
        case .cache: tr("缓存与缩略图")
        }
    }
}

private struct WeChatFilterOptions: Sendable {
    var kind: WeChatAttachmentKind?
    var account: String?
    var month: String?
    var source: WeChatSourceFilter
    var minimumBytes: Int64
    var cutoff: Date?
    var query: String
}

private struct WeChatFilteredItems: Sendable {
    var items: [WeChatAttachment]
    var bytes: Int64
}

private func filterWeChatAttachments(_ items: [WeChatAttachment], options: WeChatFilterOptions,
                                     cancelled: @Sendable () -> Bool) -> WeChatFilteredItems {
    var filtered: [WeChatAttachment] = []
    var bytes: Int64 = 0
    for (index, item) in items.enumerated() {
        if index.isMultiple(of: 512), cancelled() { break }
        guard (options.kind == nil || item.kind == options.kind),
              (options.account == nil || item.accountID == options.account),
              (options.month == nil || item.month == options.month),
              (options.source == .all || (options.source == .cache ? item.isCache : !item.isCache)),
              (options.minimumBytes == 0 || item.size >= options.minimumBytes),
              (options.cutoff == nil || item.modified <= options.cutoff!) else { continue }
        if !options.query.isEmpty && !item.name.localizedCaseInsensitiveContains(options.query) &&
            !item.parentPath.localizedCaseInsensitiveContains(options.query) { continue }
        filtered.append(item)
        bytes = bytes > Int64.max - item.size ? Int64.max : bytes + item.size
    }
    return WeChatFilteredItems(items: filtered, bytes: bytes)
}

@MainActor
final class WeChatCleanupModel: ObservableObject {
    @Published private(set) var result: WeChatScanResult?
    @Published private(set) var roots: [URL] = []
    @Published private(set) var inaccessible: [String] = []
    @Published private(set) var isScanning = false
    @Published private(set) var isCleaning = false
    @Published private(set) var weChatIsRunning = false
    @Published private(set) var requiresFullDiskAccess = false
    @Published private(set) var lastTrashSucceeded = false
    @Published private(set) var progress = WeChatScanProgress()
    @Published private(set) var message: String?
    @Published var query = "" { didSet { scheduleFiltering() } }
    @Published var selectedKind: WeChatAttachmentKind? { didSet { scheduleFiltering() } }
    @Published var selectedAccount: String? { didSet { scheduleFiltering() } }
    @Published var selectedMonth: String? { didSet { scheduleFiltering() } }
    @Published var sourceFilter: WeChatSourceFilter = .all { didSet { scheduleFiltering() } }
    @Published var minimumMegabytes = 0 { didSet { scheduleFiltering() } }
    @Published var olderThanDays = 0 { didSet { scheduleFiltering() } }
    @Published private(set) var selectedIDs: Set<String> = []
    @Published private(set) var selectedBytes: Int64 = 0
    @Published private(set) var allBytes: Int64 = 0
    @Published private(set) var visibleAttachments: [WeChatAttachment] = []
    @Published private(set) var visibleBytes: Int64 = 0
    @Published private(set) var accounts: [String] = []
    @Published private(set) var months: [String] = []

    private let customRootsKey = "leaf.wechat.customAttachmentRoots"
    @Published private(set) var customRoots: [URL]
    private var scanTask: Task<WeChatScanSnapshot, Never>?
    private var scanGeneration = UUID()
    private var filterTask: Task<Void, Never>?
    private var filterWorker: Task<WeChatFilteredItems, Never>?
    private var filterGeneration = UUID()

    init() {
        customRoots = (UserDefaults.standard.stringArray(forKey: "leaf.wechat.customAttachmentRoots") ?? [])
            .map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL }
        refreshWeChatStatus()
    }

    var attachments: [WeChatAttachment] { result?.files ?? [] }
    var hasScanned: Bool { result != nil }
    var isBusy: Bool { isScanning || isCleaning }
    var selectedAttachments: [WeChatAttachment] { attachments.filter { selectedIDs.contains($0.id) } }
    var selectedCount: Int { selectedIDs.count }

    func refreshWeChatStatus() {
        weChatIsRunning = NSWorkspace.shared.runningApplications.contains { application in
            let identifier = (application.bundleIdentifier ?? "").lowercased()
            let name = (application.localizedName ?? "").lowercased()
            return identifier.contains("com.tencent.xinwechat") || identifier.contains("com.tencent.wechat") ||
                name == "微信" || name == "wechat"
        } || Self.isWeChatProcessRunning()
    }

    private static func isWeChatProcessRunning() -> Bool {
        ["WeChat", "WeChatAppEx", "WeChatHelper"].contains { processName in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            process.arguments = ["-x", processName]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                return process.terminationStatus == 0
            } catch {
                return false
            }
        }
    }

    func scan() {
        guard !isBusy else { return }
        refreshWeChatStatus()
        isScanning = true
        message = nil
        progress = WeChatScanProgress()
        clearSelection()
        let generation = UUID()
        scanGeneration = generation
        let home = FileManager.default.homeDirectoryForCurrentUser
        let explicitRoots = customRoots
        let progressBox = WeChatScanProgressBox()
        let task = Task.detached(priority: .userInitiated) { [progressBox] in
            defer { progressBox.finish() }
            let discovered = WeChatCleanupService.discoverRoots(home: home)
            var scan = WeChatCleanupService.scan(roots: discovered.roots, explicitRoots: explicitRoots,
                                                 cancelled: { Task.isCancelled }) { update in
                progressBox.update(update)
            }
            scan.requiresFullDiskAccess = scan.requiresFullDiskAccess || discovered.requiresFullDiskAccess
            let inaccessible = Array(Set(discovered.inaccessible + scan.inaccessible)).sorted()
            scan.inaccessible = inaccessible
            return WeChatScanSnapshot(result: scan, roots: scan.roots, inaccessible: inaccessible)
        }
        scanTask = task
        Task { [weak self] in
            var finalProgress = WeChatScanProgress()
            while true {
                let (currentProgress, finished) = progressBox.snapshot()
                guard let self, self.scanGeneration == generation else { return }
                self.progress = currentProgress
                finalProgress = currentProgress
                if finished { break }
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
            let snapshot = await task.value
            guard let self, self.scanGeneration == generation else { return }
            self.scanTask = nil
            self.isScanning = false
            if task.isCancelled {
                self.message = tr("扫描已取消，原有结果仍保留。")
                return
            }
            self.result = snapshot.result
            self.roots = snapshot.roots
            self.inaccessible = snapshot.inaccessible
            self.requiresFullDiskAccess = snapshot.result.requiresFullDiskAccess
            self.allBytes = snapshot.result.files.reduce(Int64(0)) { self.saturatedAdd($0, $1.size) }
            self.accounts = Array(Set(snapshot.result.files.map(\.accountID))).sorted()
            self.months = Array(Set(snapshot.result.files.map(\.month))).sorted(by: >)
            if let account = self.selectedAccount, !self.accounts.contains(account) { self.selectedAccount = nil }
            if let month = self.selectedMonth, !self.months.contains(month) { self.selectedMonth = nil }
            self.scheduleFiltering()
            let fileCount = snapshot.result.files.count
            self.message = String(format: tr("已检查 %d 项，发现 %d 个附件（%@）"), finalProgress.visited, fileCount, formattedBytes(self.allBytes))
            if snapshot.result.reachedLimit { self.message = (self.message ?? "") + " · " + tr("扫描达到安全上限，可添加更具体的附件目录后继续。") }
            if fileCount == 0 && snapshot.result.inaccessible.isEmpty { self.message = tr("没有发现微信附件。可添加实际附件目录，或检查微信是否已下载文件。") }
        }
    }

    func cancelScan() {
        guard isScanning else { return }
        scanGeneration = UUID()
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        message = tr("正在停止扫描…")
    }

    func addAttachmentFolder() {
        let panel = NSOpenPanel()
        panel.title = tr("选择微信附件文件夹")
        panel.message = tr("请只选择微信附件目录。扫描只读取文件名和文件元数据。")
        panel.prompt = tr("添加文件夹")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let standardized = url.standardizedFileURL
        guard !customRoots.contains(standardized) else { message = tr("这个扫描位置已添加。") ; return }
        customRoots.append(standardized)
        UserDefaults.standard.set(customRoots.map(\.path), forKey: customRootsKey)
        message = tr("扫描位置已添加。")
    }

    func removeAttachmentFolder(_ url: URL) {
        customRoots.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        UserDefaults.standard.set(customRoots.map(\.path), forKey: customRootsKey)
    }

    func toggle(_ item: WeChatAttachment) {
        if selectedIDs.remove(item.id) != nil {
            selectedBytes = max(0, selectedBytes - item.size)
        } else {
            selectedIDs.insert(item.id)
            selectedBytes = saturatedAdd(selectedBytes, item.size)
        }
    }

    func selectVisible() {
        for item in visibleAttachments where !selectedIDs.contains(item.id) {
            selectedIDs.insert(item.id)
            selectedBytes = saturatedAdd(selectedBytes, item.size)
        }
    }

    func clearSelection() { selectedIDs = []; selectedBytes = 0 }

    func moveSelectedToTrash() async {
        guard !isBusy, !selectedIDs.isEmpty else { return }
        let selected = selectedAttachments
        isCleaning = true
        lastTrashSucceeded = false
        message = nil
        let operation = Task.detached(priority: .userInitiated) {
            WeChatCleanupService.trash(selected)
        }
        let outcome = await operation.value
        let removedBytes = selected.filter { outcome.removed.contains($0.id) }.reduce(Int64(0)) { saturatedAdd($0, $1.size) }
        selectedIDs.subtract(outcome.removed)
        selectedBytes = max(0, selectedBytes - removedBytes)
        result?.files.removeAll { outcome.removed.contains($0.id) }
        allBytes = max(0, allBytes - removedBytes)
        isCleaning = false
        scheduleFiltering()
        let moved = outcome.removed.count
        let failed = outcome.failures.count
        lastTrashSucceeded = failed == 0
        if moved > 0 {
            message = String(format: tr("已移入废纸篓 %d 项（%@）；%d 项未处理，可从废纸篓恢复。"), moved, formattedBytes(removedBytes), failed)
        } else {
            message = tr("所选附件正在使用、已变化或无法确认状态，已保留。请稍后重新扫描。")
        }
    }

    private func saturatedAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        lhs > Int64.max - rhs ? Int64.max : lhs + rhs
    }

    private func scheduleFiltering() {
        guard result != nil else { return }
        filterTask?.cancel()
        filterWorker?.cancel()
        let generation = UUID()
        filterGeneration = generation
        let items = attachments
        let cutoff = olderThanDays > 0 ? Calendar.current.date(byAdding: .day, value: -olderThanDays, to: Date()) : nil
        let options = WeChatFilterOptions(kind: selectedKind, account: selectedAccount, month: selectedMonth,
            source: sourceFilter, minimumBytes: Int64(minimumMegabytes) * 1_048_576, cutoff: cutoff, query: query)
        filterTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .userInitiated) {
                filterWeChatAttachments(items, options: options, cancelled: { Task.isCancelled })
            }
            guard let self else { worker.cancel(); return }
            self.filterWorker = worker
            let filtered = await worker.value
            guard !Task.isCancelled, self.filterGeneration == generation else { return }
            self.visibleAttachments = filtered.items
            self.visibleBytes = filtered.bytes
        }
    }
}

struct WeChatCleanupView: View {
    @EnvironmentObject private var leafModel: LeafModel
    @ObservedObject var model: WeChatCleanupModel
    @State private var confirmsTrash = false
    @State private var showMoreFilters = false
    private var hasActiveFilters: Bool {
        !model.query.isEmpty || model.selectedKind != nil || model.selectedAccount != nil || model.selectedMonth != nil ||
            model.sourceFilter != .all || model.minimumMegabytes > 0 || model.olderThanDays > 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            header
            privacyNote
            if model.weChatIsRunning { weChatRunningNotice }
            if model.hasScanned { summary }
            if model.hasScanned && !model.roots.isEmpty { locationsPanel }
            if model.isScanning { progressPanel }
            if model.hasScanned { filters; attachmentList }
            else if !model.isScanning { emptyState }
            if !model.inaccessible.isEmpty { inaccessibleDisclosure }
            if let message = model.message {
                Label(message, systemImage: "info.circle")
                    .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk).textSelection(.enabled)
            }
        }
        .onAppear { model.refreshWeChatStatus() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            model.refreshWeChatStatus()
        }
        .foregroundStyle(ForestPalette.ink)
        .confirmationDialog(tr("将所选微信附件移入废纸篓？"), isPresented: $confirmsTrash, titleVisibility: .visible) {
            Button(tr("移入废纸篓"), role: .destructive) {
                Task {
                    let before = model.selectedAttachments
                    await model.moveSelectedToTrash()
                    let moved = before.filter { !model.selectedIDs.contains($0.id) }
                    if !moved.isEmpty {
                        let bytes = moved.reduce(Int64(0)) { $0 > Int64.max - $1.size ? Int64.max : $0 + $1.size }
                        leafModel.recordActivity(ActivityRecord(kind: .cleanup, title: tr("微信附件整理"),
                            detail: String(format: tr("移入废纸篓 %d 个已下载附件"), moved.count), itemCount: moved.count, bytes: bytes, succeeded: model.lastTrashSucceeded))
                    }
                }
            }
            Button(tr("取消"), role: .cancel) { }
        } message: {
            Text(String(format: tr("已选 %d 项 · %@"), model.selectedIDs.count, formattedBytes(model.selectedBytes)) + "\n\n" + tr("所选附件移入废纸篓后，可能无法在微信中再次打开。聊天数据库不会被修改。"))
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            WeChatAppIcon(size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("微信专清")).font(.system(size: 18, weight: .semibold))
                Text(tr("只整理微信已下载到本机的附件。"))
                    .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            }
            Spacer(minLength: 10)
            if model.isScanning {
                Button(tr("取消扫描")) { model.cancelScan() }.buttonStyle(SecondaryButtonStyle())
            } else if model.hasScanned {
                Button { model.scan() } label: {
                    Label(tr("重新扫描"), systemImage: "arrow.clockwise")
                }.buttonStyle(PrimaryButtonStyle()).disabled(model.isBusy)
            }
            Button { model.addAttachmentFolder() } label: { Label(tr("添加附件文件夹…"), systemImage: "folder.badge.plus") }
                .buttonStyle(SecondaryButtonStyle()).disabled(model.isBusy)
        }
        .padding(.horizontal, 15).padding(.vertical, 12).leafPanel()
    }

    private var privacyNote: some View {
        Label(tr("扫描只读取文件信息，附件默认未勾选；不读取聊天内容或数据库。"), systemImage: "lock.shield")
            .font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk)
            .padding(.horizontal, 4)
    }

    private var weChatRunningNotice: some View {
        Label(tr("微信运行中也可扫描；清理时会跳过正在使用或已经变化的附件。"), systemImage: "info.circle")
            .font(.system(size: 11, weight: .medium)).foregroundStyle(ForestPalette.secondaryInk)
            .padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
            .background(ForestPalette.forest.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(ForestPalette.border, lineWidth: 1))
    }

    private var summary: some View {
        HStack(spacing: 0) {
            metric(title: tr("全部附件"), value: String(format: tr("%d 项"), model.attachments.count), detail: formattedBytes(model.allBytes), tint: ForestPalette.moss)
            Divider().frame(height: 48)
            metric(title: tr("当前筛选"), value: String(format: tr("%d 项"), model.visibleAttachments.count), detail: formattedBytes(model.visibleBytes), tint: ForestPalette.straw)
        }
        .padding(.vertical, 10).leafPanel()
    }

    private var locationsPanel: some View {
        DisclosureGroup(String(format: tr("扫描了 %d 个位置"), model.roots.count)) {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(model.roots, id: \.path) { root in
                    HStack(spacing: 7) {
                        Image(systemName: "folder").foregroundStyle(ForestPalette.moss)
                        Text(root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .font(.system(size: 9)).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        Spacer(minLength: 4)
                        if model.customRoots.contains(root.standardizedFileURL) {
                            Text(tr("手动添加")).font(.system(size: 9)).foregroundStyle(ForestPalette.secondaryInk)
                            Button { model.removeAttachmentFolder(root) } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).foregroundStyle(ForestPalette.secondaryInk).help(tr("移除扫描位置"))
                        }
                    }
                }
            }.padding(.top, 5)
        }
        .font(.system(size: 10, weight: .medium))
        .padding(12).leafPanel()
    }

    private func metric(title: String, value: String, detail: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(ForestPalette.secondaryInk)
            Text(value).font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            Text(detail).font(.system(size: 10, weight: .medium)).foregroundStyle(tint).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 15)
    }

    private var progressPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ProgressView().controlSize(.small)
                Text(String(format: tr("已检查 %d 项，发现 %d 个附件"), model.progress.visited, model.progress.files))
                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                Spacer()
                Text(formattedBytes(model.progress.bytes)).font(.system(size: 10, design: .monospaced))
            }
            if !model.progress.currentPath.isEmpty {
                Text(model.progress.currentPath.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(size: 9)).foregroundStyle(ForestPalette.secondaryInk).lineLimit(1).truncationMode(.middle)
            }
        }.padding(14).leafPanel()
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                TextField(tr("按文件名或路径筛选"), text: $model.query)
                    .textFieldStyle(.roundedBorder).accessibilityLabel(tr("按文件名或路径筛选"))
                filterMenu(label: model.selectedKind?.title ?? tr("全部类型")) {
                    Button(tr("全部类型")) { model.selectedKind = nil }
                    ForEach(WeChatAttachmentKind.allCases) { kind in Button(kind.title) { model.selectedKind = kind } }
                }
                filterMenu(label: model.selectedAccount ?? tr("全部账号")) {
                    Button(tr("全部账号")) { model.selectedAccount = nil }
                    ForEach(model.accounts, id: \.self) { account in Button(account) { model.selectedAccount = account } }
                }
            }
            DisclosureGroup(isExpanded: $showMoreFilters) {
                HStack(spacing: 8) {
                    filterMenu(label: model.selectedMonth ?? tr("全部月份")) {
                        Button(tr("全部月份")) { model.selectedMonth = nil }
                        ForEach(model.months, id: \.self) { month in Button(month) { model.selectedMonth = month } }
                    }
                    filterMenu(label: model.sourceFilter.title) {
                        ForEach(WeChatSourceFilter.allCases) { source in Button(source.title) { model.sourceFilter = source } }
                    }
                    filterMenu(label: model.minimumMegabytes == 0 ? tr("不限大小") : String(format: tr("至少 %@"), formattedBytes(Int64(model.minimumMegabytes) * 1_048_576))) {
                        ForEach([0, 1, 10, 100, 500], id: \.self) { size in
                            Button(size == 0 ? tr("不限大小") : String(format: tr("至少 %@"), formattedBytes(Int64(size) * 1_048_576))) { model.minimumMegabytes = size }
                        }
                    }
                    filterMenu(label: model.olderThanDays == 0 ? tr("不限时间") : String(format: tr("%d 天以前"), model.olderThanDays)) {
                        ForEach([0, 30, 90, 180, 365], id: \.self) { days in
                            Button(days == 0 ? tr("不限时间") : String(format: tr("%d 天以前"), days)) { model.olderThanDays = days }
                        }
                    }
                    Button(action: resetFilters) { Label(tr("重置筛选"), systemImage: "arrow.counterclockwise") }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(!hasActiveFilters)
                    Spacer(minLength: 0)
                }
                .padding(.top, 8)
            } label: {
                Label(tr("更多筛选"), systemImage: "slider.horizontal.3")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(ForestPalette.secondaryInk)
            }
        }.padding(13).leafPanel()
    }

    private func filterMenu<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        Menu(content: content) {
            HStack(spacing: 6) {
                Text(label).lineLimit(1).font(.system(size: 10, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .foregroundStyle(ForestPalette.ink).padding(.horizontal, 10).frame(height: 29)
            .background(ForestPalette.fog.opacity(0.6), in: Capsule())
            .overlay(Capsule().stroke(ForestPalette.border, lineWidth: 1))
        }.menuStyle(.borderlessButton).fixedSize()
    }

    private func resetFilters() {
        model.query = ""
        model.selectedKind = nil
        model.selectedAccount = nil
        model.selectedMonth = nil
        model.sourceFilter = .all
        model.minimumMegabytes = 0
        model.olderThanDays = 0
    }

    private var attachmentList: some View {
        VStack(spacing: 0) {
            if model.attachments.isEmpty {
                EmptyStateCard(title: tr("没有发现微信附件"), detail: tr("可添加实际附件目录，或检查微信是否已下载文件。"), symbol: "paperclip")
            } else {
                if model.visibleAttachments.isEmpty {
                    EmptyStateCard(title: tr("没有匹配的附件"), detail: tr("更改筛选条件后再查看。"), symbol: "line.3.horizontal.decrease.circle")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(model.visibleAttachments) { item in attachmentRow(item) }
                        }.padding(.horizontal, 10)
                    }.frame(height: 340).scrollIndicators(.automatic)
                }
                Divider()
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: tr("已选 %d 项"), model.selectedAttachments.count)).font(.system(size: 11, weight: .medium))
                        Text(formattedBytes(model.selectedBytes)).font(.system(size: 10, design: .monospaced)).foregroundStyle(ForestPalette.secondaryInk)
                    }
                    Spacer()
                    Button(tr("选择筛选结果")) { model.selectVisible() }
                        .buttonStyle(SecondaryButtonStyle()).disabled(model.visibleAttachments.isEmpty || model.isBusy)
                    Button(tr("清空选择")) { model.clearSelection() }
                        .buttonStyle(.plain).font(.system(size: 10, weight: .medium)).foregroundStyle(ForestPalette.secondaryInk)
                        .disabled(model.selectedIDs.isEmpty || model.isBusy)
                    Button(tr("移入废纸篓")) { confirmsTrash = true }
                        .buttonStyle(PrimaryButtonStyle()).disabled(model.selectedIDs.isEmpty || model.isBusy)
                }.padding(13)
            }
        }.leafPanel()
    }

    private func attachmentRow(_ item: WeChatAttachment) -> some View {
        HStack(alignment: .center, spacing: 11) {
            Toggle(item.name, isOn: Binding(get: { model.selectedIDs.contains(item.id) }, set: { _ in model.toggle(item) }))
                .labelsHidden().toggleStyle(.checkbox).accessibilityLabel(String(format: tr("选择 %@"), item.name))
                .disabled(model.isBusy)
            Image(systemName: symbol(for: item.kind)).font(.system(size: 15)).foregroundStyle(tint(for: item.kind))
                .frame(width: 30, height: 30).background(tint(for: item.kind).opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(item.parentPath.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(size: 9)).foregroundStyle(ForestPalette.secondaryInk).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 8) {
                    Text(item.kind.title)
                    Text(item.accountID)
                    Text(item.month)
                    Text(item.modified.formatted(date: .abbreviated, time: .omitted))
                    if item.isCache { Text(tr("缓存" )).foregroundStyle(ForestPalette.straw) }
                }.font(.system(size: 9)).foregroundStyle(ForestPalette.secondaryInk).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(formattedBytes(item.size)).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(ForestPalette.secondaryInk)
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) { Rectangle().fill(ForestPalette.border).frame(height: 1).padding(.leading, 44) }
        .background(model.selectedIDs.contains(item.id) ? ForestPalette.forest.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .help(item.url.path)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            WeChatAppIcon(size: 64)
            Text(tr("仅整理已下载附件")).font(.system(size: 14, weight: .semibold))
            Text(tr("扫描本机微信文件目录，列出已下载的附件和缓存。不会读取聊天文字、数据库或云端文件。"))
                .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk).multilineTextAlignment(.center).frame(maxWidth: 520)
            if !model.customRoots.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(model.customRoots, id: \.path) { root in
                        HStack(spacing: 6) {
                            Image(systemName: "folder").foregroundStyle(ForestPalette.moss)
                            Text(root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 2)
                            Button { model.removeAttachmentFolder(root) } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).foregroundStyle(ForestPalette.secondaryInk).help(tr("移除扫描位置"))
                        }.font(.system(size: 10))
                    }
                }.frame(maxWidth: 450)
            }
            Button { model.scan() } label: { Label(tr("扫描微信附件"), systemImage: "magnifyingglass") }
                .buttonStyle(PrimaryButtonStyle()).disabled(model.isBusy)
        }.frame(maxWidth: .infinity).padding(.vertical, 38).padding(.horizontal, 18).leafPanel()
    }

    private var inaccessibleDisclosure: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.requiresFullDiskAccess {
                VStack(alignment: .leading, spacing: 8) {
                    Label(tr("需要完全磁盘访问"), systemImage: "lock.shield.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(ForestPalette.clay)
                    Text(tr("macOS 仍拒绝 Leaf 读取微信附件目录。若“完全磁盘访问”中 Leaf 已开启，请选中旧 Leaf 条目点“−”移除，再点“+”添加当前的 /Applications/Leaf.app 并开启。然后完全退出并重新打开 Leaf，再重新扫描。"))
                        .font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk).fixedSize(horizontal: false, vertical: true)
                    Button(tr("打开完全磁盘访问设置")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }.buttonStyle(SecondaryButtonStyle())
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ForestPalette.straw.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(ForestPalette.straw.opacity(0.16), lineWidth: 1))
            }
            DisclosureGroup {
                ForEach(Array(model.inaccessible.prefix(30).enumerated()), id: \.offset) { _, path in
                    Text(path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.system(size: 9)).foregroundStyle(ForestPalette.secondaryInk).textSelection(.enabled)
                }
                if model.inaccessible.count > 30 { Text(String(format: tr("另有 %d 个位置未能读取"), model.inaccessible.count - 30)).font(.system(size: 9)) }
            } label: {
                Label(String(format: tr("有 %d 个位置未能读取"), model.inaccessible.count), systemImage: "exclamationmark.circle")
                    .font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk)
            }
        }.padding(11).leafPanel()
    }

    private func symbol(for kind: WeChatAttachmentKind) -> String {
        switch kind {
        case .image: "photo"
        case .video: "video"
        case .audio: "waveform"
        case .document: "doc.text"
        case .archive: "archivebox"
        case .other: "paperclip"
        }
    }

    private func tint(for kind: WeChatAttachmentKind) -> Color {
        switch kind {
        case .image: ForestPalette.moss
        case .video: ForestPalette.sky
        case .audio: ForestPalette.clay
        case .document: ForestPalette.forest
        case .archive: ForestPalette.straw
        case .other: ForestPalette.secondaryInk
        }
    }
}

private struct WeChatAppIcon: View {
    let size: CGFloat

    private static let icon: NSImage? = {
        let workspace = NSWorkspace.shared
        for id in ["com.tencent.xinWeChat", "com.tencent.WeChat"] {
            if let url = workspace.urlForApplication(withBundleIdentifier: id) {
                return workspace.icon(forFile: url.path)
            }
        }
        return nil
    }()

    var body: some View {
        Group {
            if let icon = Self.icon {
                Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "paperclip")
                    .font(.system(size: size * 0.44, weight: .medium))
                    .foregroundStyle(ForestPalette.moss)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
