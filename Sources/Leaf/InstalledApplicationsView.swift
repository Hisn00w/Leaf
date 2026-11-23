import AppKit
import SwiftUI

private enum ApplicationListOrder: String, CaseIterable, Identifiable {
    case name, bundleSize, dataSize, lastUsed, added
    var id: String { rawValue }
    @MainActor var title: String {
        switch self {
        case .name: softwareText("名称", "Name")
        case .bundleSize: softwareText("应用大小", "App size")
        case .dataSize: softwareText("数据大小", "Data size")
        case .lastUsed: softwareText("最近使用", "Last used")
        case .added: softwareText("添加到目录", "Added to folder")
        }
    }
}

struct InstalledApplicationsView: View {
    var onRecord: (ActivityRecord) -> Void
    var onInventory: ([InstalledApplication]) -> Void
    @StateObject private var controller = ApplicationUninstallController()
    @State private var query = ""
    @State private var order = ApplicationListOrder.name
    @State private var descending = false
    @State private var showRemoveConfirmation = false
    @State private var showQuitConfirmation = false
    @EnvironmentObject private var language: LanguageStore

    private func t(_ chinese: String, _ english: String) -> String { softwareText(chinese, english) }
    private var filtered: [InstalledApplication] {
        controller.applications.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                || ($0.bundleID?.localizedCaseInsensitiveContains(query) ?? false)
                || $0.url.path.localizedCaseInsensitiveContains(query)
        }.sorted { left, right in
            let comparison: ComparisonResult
            switch order {
            case .name: comparison = left.name.localizedStandardCompare(right.name)
            case .bundleSize: comparison = left.bundleBytes == right.bundleBytes ? .orderedSame : (left.bundleBytes < right.bundleBytes ? .orderedAscending : .orderedDescending)
            case .dataSize: comparison = left.dataBytes == right.dataBytes ? .orderedSame : (left.dataBytes < right.dataBytes ? .orderedAscending : .orderedDescending)
            case .lastUsed, .added:
                let a = order == .lastUsed ? left.lastUsedAt : left.addedAt
                let b = order == .lastUsed ? right.lastUsedAt : right.addedAt
                if a == nil || b == nil {
                    if a != nil { return true }; if b != nil { return false }
                }
                comparison = a?.compare(b ?? .distantPast) ?? .orderedSame
            }
            if comparison == .orderedSame { return left.url.path.localizedStandardCompare(right.url.path) == .orderedAscending }
            return descending ? comparison == .orderedDescending : comparison == .orderedAscending
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(t("已安装应用", "Installed applications")).font(.system(size: 15, weight: .semibold))
                    Text(controller.scannedAt == nil ? t("应用与关联数据分开审阅。", "Review apps separately from their related data.") : t("\(controller.applications.count) 个安装位置", "\(controller.applications.count) installation locations"))
                        .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
                }
                Spacer()
                if controller.isBusy {
                    ProgressView().controlSize(.small)
                    Text(controller.operation).font(.system(size: 11))
                    Button(t("取消", "Cancel")) { controller.cancel() }.buttonStyle(SecondaryButtonStyle())
                } else if controller.reviewed.isEmpty {
                    Button { controller.scan(onInventory: onInventory) } label: {
                        Label(controller.scannedAt == nil ? t("读取应用与数据", "Read applications and data") : t("刷新清单", "Refresh inventory"), systemImage: "arrow.clockwise")
                    }.buttonStyle(SecondaryButtonStyle())
                }
            }
            if let message = controller.message { Text(message).font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk).textSelection(.enabled) }
            if !controller.issues.isEmpty {
                DisclosureGroup(t("部分位置读取受限", "Some locations have limited access")) {
                    ForEach(Array(controller.issues.prefix(80).enumerated()), id: \.offset) { _, issue in
                        Text(issue).font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }.font(.system(size: 11))
            }
            if !controller.reviewed.isEmpty {
                review
            } else if controller.scannedAt != nil {
                inventory
            } else {
                SoftwareEmptyState(title: t("从应用清单开始", "Start with your applications"),
                    detail: t("只读取应用包、关联路径与大小。选好应用后，再决定哪些数据一起移走。", "Read app bundles, related paths and sizes. Choose which related data to remove after selecting apps."))
                    .leafPanel()
            }
            if controller.isBusy && controller.total > 0 {
                ProgressView(value: Double(controller.completed), total: Double(controller.total))
                Text("\(controller.completed)/\(controller.total)").font(.caption.monospacedDigit())
            }
            if !controller.results.isEmpty { resultList }
        }
        .confirmationDialog(t("将审阅后的所选项目移入废纸篓？", "Move the reviewed selection to the Trash?"), isPresented: $showRemoveConfirmation, titleVisibility: .visible) {
            Button(t("移入废纸篓", "Move to Trash"), role: .destructive) { controller.removeReviewed(onRecord: onRecord, onInventory: onInventory) }
            Button(t("取消", "Cancel"), role: .cancel) { }
        } message: {
            Text(t("应用包：\(controller.selectedBundles.count)，数据位置：\(controller.selectedData.count)。可从废纸篓恢复。取消只停止剩余操作，已移动的项目不会自动还原。", "App bundles: \(controller.selectedBundles.count); data locations: \(controller.selectedData.count). Restore from the Trash if needed. Cancelling stops remaining operations; completed moves are not automatically undone.") + "\n\n" + confirmationPaths.joined(separator: "\n"))
        }
        .confirmationDialog(t("正常退出所选应用？", "Quit the selected apps normally?"), isPresented: $showQuitConfirmation, titleVisibility: .visible) {
            Button(t("退出并重新审阅", "Quit and review again")) { controller.quitForReview(onRecord: onRecord) }
            Button(t("取消", "Cancel"), role: .cancel) { }
        } message: {
            Text(controller.runningApplications.filter(\.canRequestQuit).map(\.name).joined(separator: "\n") + "\n\n" + t("请先保存工作。等待最长 15 秒，不会强制退出。退出后需要重新审阅可能变化的数据。", "Save your work first. Waits up to 15 seconds without force quitting. Review potentially changed data again afterward."))
        }
    }

    private var inventory: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField(t("搜索名称、Bundle ID 或路径", "Search name, bundle ID or path"), text: $query)
                    .textFieldStyle(.roundedBorder).accessibilityLabel(t("搜索应用", "Search applications"))
                Picker(t("排序", "Sort"), selection: $order) {
                    ForEach(ApplicationListOrder.allCases) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width: 135).accessibilityLabel(t("排序", "Sort"))
                Button { descending.toggle() } label: { Image(systemName: descending ? "arrow.down" : "arrow.up").frame(width: 28, height: 28) }
                    .buttonStyle(.plain).help(t("切换排序方向", "Reverse sort direction")).accessibilityLabel(t("切换排序方向", "Reverse sort direction"))
            }.padding(16).disabled(controller.isBusy)
                .onChange(of: order) { _, value in descending = value != .name }
            HStack(spacing: 18) {
                Text(t("应用", "Application")).frame(maxWidth: .infinity, alignment: .leading)
                Text(t("应用大小", "App size")).frame(width: 90, alignment: .trailing)
                Text(t("关联数据", "Related data")).frame(width: 90, alignment: .trailing)
                Text(order == .added ? t("添加到目录", "Added to folder") : t("最近使用", "Last used")).frame(width: 105, alignment: .trailing)
            }.font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk).padding(.leading, 57).padding(.trailing, 20).padding(.bottom, 10)
            Divider()
            List {
                ForEach(filtered) { app in
                    applicationRow(app)
                        .listRowBackground(controller.selection.contains(app.id) ? ForestPalette.forest.opacity(0.07) : .clear)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 20))
                }
            }.listStyle(.plain).scrollContentBackground(.hidden).frame(height: 340)
                .overlay { if filtered.isEmpty { Text(t("没有匹配的应用", "No matching applications")).font(.system(size: 13)).foregroundStyle(ForestPalette.secondaryInk) } }
            Divider()
            HStack(spacing: 12) {
                Text(t("已选 \(controller.selection.count)", "\(controller.selection.count) selected")).font(.system(size: 12, weight: .medium))
                Menu(t("选择", "Select")) {
                    Button(t("选择可见应用", "Select visible apps")) { controller.selection.formUnion(filtered.filter { !$0.isProtected && $0.review != nil }.map(\.id)) }
                    Button(t("清空选择", "Clear selection")) { controller.selection = [] }
                }.menuStyle(.borderlessButton).fixedSize()
                Spacer()
                Button(t("审阅卸载", "Review uninstall")) { controller.prepareReview() }
                    .buttonStyle(PrimaryButtonStyle()).disabled(controller.selection.isEmpty)
            }.padding(14).disabled(controller.isBusy)
        }.leafPanel()
    }

    private func applicationRow(_ app: InstalledApplication) -> some View {
        HStack(spacing: 18) {
            Toggle(app.name, isOn: Binding(get: { controller.selection.contains(app.id) }, set: { selected in
                if selected { controller.selection.insert(app.id) } else { controller.selection.remove(app.id) }
            })).labelsHidden().toggleStyle(.checkbox).disabled(app.isProtected || app.review == nil || controller.isBusy).accessibilityLabel(app.name)
            HStack(spacing: 11) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 32, height: 32).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(app.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        if app.isProtected { Image(systemName: "lock.fill").help(t("受保护的应用", "Protected application")) }
                        else if app.flags.contains("privileged-background-components") || app.flags.contains("system-extensions") || app.flags.contains("bundle-id-shared-by-multiple-installations") {
                            Image(systemName: "info.circle").foregroundStyle(ForestPalette.secondaryInk)
                                .help(t("后台组件或共享安装需额外审阅", "Background components or shared installations need extra review"))
                                .accessibilityLabel(t("需要额外审阅", "Needs extra review"))
                        }
                    }
                    Text((app.version ?? "—") + " · " + sourceTitle(app.source) + " · " + app.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk).lineLimit(1).truncationMode(.middle)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text((app.partialReadCount > 0 ? "≥ " : "") + formattedBytes(app.bundleBytes)).frame(width: 90, alignment: .trailing)
            Text(formattedBytes(app.dataBytes)).foregroundStyle(ForestPalette.secondaryInk).frame(width: 90, alignment: .trailing)
            Text((order == .added ? app.addedAt : app.lastUsedAt)?.formatted(date: .abbreviated, time: .omitted) ?? t("未知", "Unknown"))
                .foregroundStyle(ForestPalette.secondaryInk).frame(width: 105, alignment: .trailing)
        }.font(.system(size: 11)).monospacedDigit().help(app.url.path)
        .contextMenu {
            Button(t("在 Finder 中显示", "Reveal in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
            Button(t("复制路径", "Copy path")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(app.url.path, forType: .string) }
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(t("审阅应用与数据", "Review apps and data")).font(.headline)
                Spacer()
                Button(t("重新审阅", "Review again")) { controller.prepareReview() }
                Button(t("返回列表", "Back to list")) { controller.discardReview() }
            }.disabled(controller.isBusy)
            Text(t("数据默认保留。支持文件和偏好可能包含个人设置或内容；共享及无法确认归属的位置不能在此移走。", "Data is kept by default. Support files and preferences may contain personal settings or content. Shared locations and uncertain ownership cannot be removed here."))
                .font(.caption).foregroundStyle(.secondary)
            if !controller.runningApplications.isEmpty {
                HStack {
                    Text(t("仍在运行：", "Still running: ") + controller.runningApplications.map(\.name).joined(separator: " · ")).font(.caption)
                    Spacer()
                    Button(t("退出应用…", "Quit apps…")) { showQuitConfirmation = true }
                        .disabled(controller.isBusy || !controller.runningApplications.contains(where: \.canRequestQuit))
                }
            }
            ForEach(controller.reviewed) { app in
                VStack(alignment: .leading, spacing: 9) {
                    Toggle(isOn: Binding(get: { controller.selectedBundles.contains(app.id) }, set: { selected in
                        if selected { controller.selectedBundles.insert(app.id) } else { controller.selectedBundles.remove(app.id) }
                    })) {
                        Text(app.name + " · " + t("应用包 ", "App bundle ") + formattedBytes(app.bundleBytes)).font(.system(size: 12, weight: .semibold))
                    }.toggleStyle(.checkbox)
                    Text(app.url.path).font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                    if app.flags.contains("privileged-background-components") || app.flags.contains("system-extensions") {
                        Text(t("包含后台组件；移走应用包不会卸载系统扩展或权限助手。", "Contains background components. Moving the app bundle does not uninstall system extensions or privileged helpers."))
                            .font(.caption).foregroundStyle(ForestPalette.clay)
                    }
                    ForEach(app.data) { data in
                        HStack(spacing: 10) {
                            Toggle(isOn: Binding(get: { controller.selectedData.contains(data.id) }, set: { _ in controller.toggleData(data) })) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(dataTitle(data.kind) + (data.isShared ? t(" · 共享，保留", " · Shared, kept") : data.canRemove ? "" : t(" · 保留", " · Kept"))).font(.caption)
                                    Text(data.url.path).font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                            }.toggleStyle(.checkbox).disabled(!data.canRemove || controller.dataReviews[data.id] == nil)
                            Spacer()
                            Text((data.partialReadCount > 0 ? "≥ " : "") + formattedBytes(data.bytes)).font(.caption.monospacedDigit())
                            Button { NSWorkspace.shared.activateFileViewerSelecting([data.url]) } label: { Image(systemName: "folder") }
                                .help(t("在 Finder 中显示", "Reveal in Finder"))
                        }
                    }
                }.padding(13).background(ForestPalette.card, in: RoundedRectangle(cornerRadius: 12)).disabled(controller.isBusy)
            }
            HStack {
                Text(t("大小为逻辑大小；废纸篓中的项目仍会占用空间。", "Sizes are logical. Items in the Trash still use disk space.")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(t("移入废纸篓…", "Move to Trash…")) { showRemoveConfirmation = true }
                    .buttonStyle(PrimaryButtonStyle()).disabled(controller.isBusy || confirmationPaths.isEmpty)
            }
        }
    }

    private var confirmationPaths: [String] {
        controller.reviewed.flatMap { app in
            (controller.selectedBundles.contains(app.id) ? [app.url.path] : []) + app.data.filter { controller.selectedData.contains($0.id) }.map { $0.url.path }
        }
    }

    private var resultList: some View {
        DisclosureGroup(t("逐项操作结果", "Results by item")) {
            LazyVStack(alignment: .leading, spacing: 9) {
                ForEach(controller.results) { result in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.url.path).font(.system(size: 9, design: .monospaced)).textSelection(.enabled)
                            Text(controller.status(result)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let url = result.recoveryURL {
                            Button(t("在废纸篓显示", "Reveal in Trash")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        }
                    }
                }
            }.padding(.top, 8)
        }
    }

    private func sourceTitle(_ source: InstalledApplicationSource) -> String {
        switch source { case .appStore: "App Store"; case .homebrew: "Homebrew"; case .sparkle: "Sparkle"; case .electron: "Electron"; case .unknown: t("来源未知", "Unknown source") }
    }
    private func dateTitle(_ date: Date?, label: String) -> String { label + (date?.formatted(date: .abbreviated, time: .omitted) ?? t("未知", "Unknown")) }
    private func dataTitle(_ kind: InstalledApplicationDataKind) -> String {
        switch kind {
        case .support: t("支持文件（可能含内容）", "Support files (may contain content)")
        case .cache: t("缓存", "Cache")
        case .preferences: t("偏好设置", "Preferences")
        case .savedState: t("窗口恢复状态", "Window restoration state")
        case .logs: t("日志", "Logs")
        case .container: t("应用沙盒数据", "App sandbox data")
        case .groupContainer: t("应用组共享数据", "Shared app group data")
        }
    }
}
