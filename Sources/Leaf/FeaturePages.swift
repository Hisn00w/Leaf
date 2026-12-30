import AppKit
import SwiftUI

private struct AIToolIcon: View {
    let tool: String
    @State private var icon: NSImage?
    @MainActor private static let cache = NSCache<NSString, NSImage>()

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
            } else {
                Text(String(tool.prefix(2)).uppercased())
                    .leafFont(.footnote, weight: .semibold, design: .rounded)
                    .foregroundStyle(ForestPalette.forest)
                    .frame(width: 26, height: 26)
                    .background(ForestPalette.moss.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
        .task(id: tool) { icon = Self.load(tool) }
    }

    @MainActor private static func load(_ tool: String) -> NSImage? {
        if let cached = cache.object(forKey: tool as NSString) { return cached }
        let names: [String]
        switch tool {
        case "Claude Code": names = ["Claude Code", "Claude"]
        case "Grok Build": names = ["Grok Build", "Cursor"]
        case "Grok": names = ["Grok Bot", "Grok"]
        case "Qoder": names = ["Qoder IDE", "Qoder", "QoderCN"]
        case "Antigravity": names = ["Antigravity", "Antigravity IDE"]
        case "Gemini CLI": names = ["Gemini"]
        case "Trae": names = ["Trae", "Trae CN"]
        default: names = [tool]
        }
        let workspace = NSWorkspace.shared
        let folders = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        for name in names {
            for folder in folders {
                let url = folder.appendingPathComponent(name + ".app")
                if FileManager.default.fileExists(atPath: url.path) {
                    let image = workspace.icon(forFile: url.path)
                    cache.setObject(image, forKey: tool as NSString)
                    return image
                }
            }
        }
        var identifiers = AIToolCatalog.additionalTools.first { $0.name == tool }?.cacheIdentifiers ?? []
        if tool == "Codex" { identifiers = ["com.openai.codex"] }
        if tool == "Claude Code" { identifiers = ["com.anthropic.claudefordesktop"] }
        if tool == "Grok Build" { identifiers = ["com.todesktop.230313mzl4w4u92"] }
        for id in identifiers where id.contains(".") {
            if let url = workspace.urlForApplication(withBundleIdentifier: id) {
                let image = workspace.icon(forFile: url.path)
                cache.setObject(image, forKey: tool as NSString)
                return image
            }
        }
        return nil
    }
}

struct AIPage: View {
    @EnvironmentObject private var model: LeafModel
    @State private var showTrashConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            pageHeader
            scanOptions

            if let message = model.aiMessage, !(model.hasScannedAI && model.aiDataRecords.isEmpty) {
                HStack(spacing: 8) {
                    Image(systemName: model.aiDataRecords.isEmpty ? "info.circle" : "checkmark.circle")
                        .foregroundStyle(model.aiDataRecords.isEmpty ? ForestPalette.straw : ForestPalette.forest)
                    Text(message)
                        .leafFont(.caption)
                        .foregroundStyle(ForestPalette.secondaryInk)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
            }

            if !model.hasScannedAI {
                scanPrompt
            } else if model.aiDataRecords.isEmpty {
                noResults
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(tr("已识别数据"))
                            .leafFont(.body, weight: .semibold)
                            .foregroundStyle(ForestPalette.ink)
                        Text(String(format: tr("%d 项"), model.aiDataRecords.count))
                            .leafFont(.caption, weight: .medium, design: .rounded)
                            .foregroundStyle(ForestPalette.secondaryInk)
                        Text(String(format: tr("已选 %d 项"), model.selectedAIItems.count))
                            .leafFont(.caption, weight: .medium, design: .rounded)
                            .foregroundStyle(ForestPalette.secondaryInk)
                        if !model.selectedAIItems.isEmpty {
                            Text(formattedBytes(model.selectedAIRecords.reduce(Int64(0)) { $0 + $1.size }))
                                .leafFont(.caption, design: .rounded)
                        }
                        Spacer()
                        let allSelected = model.selectedAIItems.count == model.aiDataRecords.count
                        Button(tr(allSelected ? "全不选" : "全选")) {
                            model.selectedAIItems = allSelected ? [] : Set(model.aiDataRecords.map { $0.url })
                        }
                        .disabled(model.isScanning || model.isCleaningAI)
                        Button { showTrashConfirmation = true } label: {
                            Label(tr("整理所选项目"), systemImage: "trash")
                        }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(model.aiTrashCandidates.isEmpty || model.isCleaningAI || model.isScanning)
                    }
                    if !model.selectedAIItems.isEmpty {
                        Text(String(format: tr("可整理 %d 项，跳过 %d 项只读数据。"),
                                    model.aiTrashCandidates.count, model.selectedAIItems.count - model.aiTrashCandidates.count))
                            .leafFont(.footnote)
                            .foregroundStyle(ForestPalette.secondaryInk)
                    }
                    ForEach(model.aiDataRecords) { record in
                        let selected = model.selectedAIItems.contains(record.url)
                        Button { model.toggleAIItem(record) } label: {
                            HStack(spacing: 11) {
                                Image(systemName: selected ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(selected ? ForestPalette.forest : ForestPalette.secondaryInk)
                                AIToolIcon(tool: record.tool)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 8) {
                                        Text(record.tool).leafFont(.callout, weight: .semibold).foregroundStyle(ForestPalette.ink)
                                        if !record.canMoveToTrash {
                                            Image(systemName: "lock.fill").leafFont(.micro)
                                                .foregroundStyle(ForestPalette.secondaryInk)
                                        }
                                        Text(record.category).leafFont(.micro, weight: .medium).foregroundStyle(ForestPalette.forest)
                                    }
                                    Text(record.url.path).leafFont(.micro, design: .monospaced).foregroundStyle(ForestPalette.secondaryInk).lineLimit(1).truncationMode(.middle)
                                    HStack(spacing: 5) {
                                        if record.isHighRisk {
                                            Text(tr("高风险"))
                                                .leafFont(.micro, weight: .semibold)
                                                .foregroundStyle(Color.red)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2)
                                                .background(Color.red.opacity(0.13), in: Capsule())
                                        }
                                        Text(aiRiskDetail(record))
                                            .leafFont(.micro)
                                            .foregroundStyle(ForestPalette.secondaryInk)
                                    }
                                    if let snapshot = record.sessionSnapshot {
                                        Text(snapshot.modified, style: .date).leafFont(.micro).foregroundStyle(ForestPalette.secondaryInk)
                                    }
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(formattedBytes(record.size)).leafFont(.footnote, weight: .semibold, design: .monospaced)
                                    Text(String(format: tr("%d 项"), record.itemCount)).leafFont(.micro).foregroundStyle(ForestPalette.secondaryInk)
                                }.foregroundStyle(ForestPalette.ink)
                            }
                            .padding(13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isCleaningAI || model.isScanning)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .leafCard(cornerRadius: 13)
                        .contextMenu {
                            Button(tr("在 Finder 中显示")) { NSWorkspace.shared.activateFileViewerSelecting([record.url]) }
                            Button(tr("复制路径")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(record.url.path, forType: .string) }
                        }
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.18), value: model.hasScannedAI)
        .confirmationDialog(tr("将所选 AI 数据移入废纸篓？"), isPresented: $showTrashConfirmation, titleVisibility: .visible) {
            Button(tr("移入废纸篓"), role: .destructive) { Task { await model.moveSelectedAIDataToTrash() } }
            Button(tr("取消"), role: .cancel) { }
        } message: {
            Text(tr("所选会话及关联目录会从原位置移走，可能从工具历史中消失。可从废纸篓放回原路径；数据库和 worktree 不会改动。") + "\n\n" + model.aiTrashCandidates.map { $0.url.path }.joined(separator: "\n"))
        }
    }

    private var pageHeader: some View {
        HStack(spacing: 11) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .leafFont(.title2, weight: .medium)
                .foregroundStyle(ForestPalette.forest)
                .frame(width: 38, height: 38)
                .background(ForestPalette.moss.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(tr("AI 工具维护"))
                    .leafFont(.heading, weight: .semibold, design: .rounded)
                    .foregroundStyle(ForestPalette.ink)
                Text(tr("检查已识别的缓存与旧会话，文件内容不会被读取。"))
                    .leafFont(.caption)
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            Button { Task { await model.scanAIData() } } label: {
                HStack(spacing: 7) {
                    if model.isScanning {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(model.isScanning ? tr("正在读取…") : tr("扫描 AI 工具数据"))
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.isScanning || model.isCleaningAI)
        }
    }

    private var scanOptions: some View {
        HStack(spacing: 12) {
            Label(tr("会话保留时间"), systemImage: "clock")
                .leafFont(.caption, weight: .medium)
                .foregroundStyle(ForestPalette.secondaryInk)

            LeafSelect(
                label: tr("会话保留时间"),
                selection: $model.aiConversationAge,
                choices: [LeafChoice(id: AIConversationAge.keepAll, title: tr("保留全部会话"))]
                    + AIConversationAge.allCases.filter { $0 != .keepAll }.map {
                        LeafChoice(id: $0, title: String(format: tr("审阅 %d 天前的会话"), $0.rawValue))
                    }
            )
            .disabled(model.isScanning || model.isCleaningAI)
            .onChange(of: model.aiConversationAge) { _, _ in
                if model.hasScannedAI { Task { await model.scanAIData() } }
            }

            Spacer(minLength: 4)

            Label(tr("只读扫描"), systemImage: "lock.shield")
                .leafFont(.caption, weight: .medium)
                .foregroundStyle(ForestPalette.secondaryInk)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .leafCard(cornerRadius: 12)
    }

    private var scanPrompt: some View {
        HStack(spacing: 15) {
            Image(systemName: "folder.badge.gearshape")
                .leafFont(.pageTitle, weight: .regular)
                .foregroundStyle(ForestPalette.forest)
                .frame(width: 48, height: 48)
                .background(ForestPalette.moss.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(tr("扫描已识别的 AI 工具"))
                    .leafFont(.body, weight: .semibold)
                    .foregroundStyle(ForestPalette.ink)
                Text(tr("只读取已知目录名、项目数量与文件大小，不会打开对话内容。"))
                    .leafFont(.caption)
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            Text(tr("只读扫描"))
                .leafFont(.micro, weight: .semibold)
                .foregroundStyle(ForestPalette.forest)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(ForestPalette.moss.opacity(0.13), in: Capsule())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .leafCard(cornerRadius: 16)
    }

    private var noResults: some View {
        HStack(spacing: 13) {
            Image(systemName: "leaf")
                .leafFont(.heading)
                .foregroundStyle(ForestPalette.moss)
                .frame(width: 42, height: 42)
                .background(ForestPalette.moss.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("没有发现已识别的数据"))
                    .leafFont(.callout, weight: .semibold)
                    .foregroundStyle(ForestPalette.ink)
                Text(model.aiMessage ?? tr("当前用户目录中没有匹配项。"))
                    .leafFont(.caption)
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .leafCard(cornerRadius: 14)
    }
}

private func aiRiskDetail(_ record: AIDataRecord) -> String {
    guard record.isHighRisk, let separator = record.risk.firstIndex(of: "·") else { return record.risk }
    return record.risk[record.risk.index(after: separator)...].trimmingCharacters(in: .whitespacesAndNewlines)
}

struct StatusPage: View {
    @EnvironmentObject private var model: LeafModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                MetricCard(
                    title: tr("CPU"),
                    value: percent(model.cpuUsage),
                    detail: tr("总体使用率"),
                    symbol: "cpu",
                    tint: ForestPalette.clay,
                    secondaryMetric: "GPU \(model.gpuUsage.map(percent) ?? "—")",
                    secondaryTint: ForestPalette.forest
                )
                MetricCard(title: tr("内存"), value: formattedMemory(model.memoryUsed), detail: String(format: tr("共 %@"), formattedMemory(model.memoryTotal)), symbol: "memorychip", tint: ForestPalette.moss)
                MetricCard(title: tr("磁盘"), value: formattedBytes(model.diskUsed), detail: String(format: tr("共 %@"), formattedBytes(model.diskTotal)), symbol: "internaldrive", tint: ForestPalette.straw)
                MetricCard(title: tr("网络下载"), value: formattedRate(model.networkDownloadRate), detail: String(format: tr("上传 %@/s"), formattedBytes(model.networkUploadRate)), symbol: "network", tint: ForestPalette.forest)
            }

            EqualHeightColumns(spacing: 10) {
                BatteryStatusCard(cpuUsage: model.cpuUsage)
                VStack(spacing: 10) {
                    if model.shouldShowFanControls {
                        hardwareCard
                        FanDriveCard()
                    } else {
                        hardwareCard.frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            AccessoryBatteryCard()
            StatusProcessTable()
        }
        .onAppear {
            model.refreshHardwareTelemetry()
            model.refreshAccessoryBatteries()
        }
    }

    private var hardwareCard: some View {
        HardwareSensorCard(
            telemetry: model.hardwareTelemetry,
            batteryTemperature: model.batteryTemperature
        )
    }
}

struct FanDriveCard: View {
    @EnvironmentObject private var model: LeafModel

    private var rpmSummary: String {
        guard let fans = model.hardwareTelemetry?.fans, !fans.isEmpty else { return tr("未公开") }
        return fans.map { "\($0.currentRPM) RPM" }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                Image(systemName: "fan.fill").leafFont(.title3).foregroundStyle(ForestPalette.forest)
                    .frame(width: 32, height: 32).background(ForestPalette.forest.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("风扇控制")).leafFont(.footnote, weight: .semibold).foregroundStyle(ForestPalette.ink)
                    Text(rpmSummary).leafFont(.caption, weight: .semibold, design: .monospaced).foregroundStyle(ForestPalette.ink)
                }
                Spacer()
                if model.isAdjustingFans { ProgressView().controlSize(.small) }
            }
            LeafSegments(
                selection: Binding(get: { model.fanDrive }, set: { model.setFanDrive($0) }),
                choices: FanDrive.allCases.map { LeafChoice(id: $0, title: $0.title, help: $0.help) },
                isEnabled: !model.isAdjustingFans
            )
            if model.fanDrive == .custom { CustomFanRuleControl() }
            FanRestoreControl()
            Text(model.fanDriveMessage ?? (model.fanDrive == .custom
                 ? tr("目标转速会分别限制在每个风扇上报的范围内。到时或退出时交还系统。")
                 : tr("按每个风扇的最高转速取比例，并限制在它报告的最低与最高转速之间。到时或退出时交还系统。")))
                .leafFont(.micro).foregroundStyle(ForestPalette.secondaryInk)
        }
        .padding(12)
        // Fill the height proposed by EqualHeightColumns before drawing the
        // card surface, so its bottom aligns with the adjacent battery card.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(GlassCardSurface(cornerRadius: 12))
    }
}

struct HistoryPage: View {
    @EnvironmentObject private var model: LeafModel

    private var cleanupCount: Int { model.activityEvents.filter { $0.kind == .cleanup }.count }
    private var optimizationCount: Int { model.activityEvents.filter { $0.kind == .optimization }.count }
    private var recoveredBytes: Int64 { model.activityEvents.filter { $0.kind == .cleanup && $0.succeeded }.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 17) {
                Image(systemName: "leaf.arrow.circlepath").leafFont(.display, weight: .light).foregroundStyle(ForestPalette.forest)
                    .frame(width: 66, height: 66).background(ForestPalette.forest.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("活动记录")).leafFont(.heading, weight: .semibold, design: .rounded).foregroundStyle(ForestPalette.ink)
                    Text(tr("像代码提交一样，回看每次整理和优化。记录保存在本机。"))
                        .leafFont(.caption).foregroundStyle(ForestPalette.secondaryInk)
                }
                Spacer()
            }.padding(14).leafCard(cornerRadius: 14)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                MetricCard(title: tr("清理"), value: String(format: tr("%d 次"), cleanupCount), detail: String(format: tr("%@ 已移入废纸篓"), formattedBytes(recoveredBytes)), symbol: "leaf", tint: ForestPalette.moss)
                MetricCard(title: tr("优化"), value: String(format: tr("%d 次"), optimizationCount), detail: tr("系统维护操作记录"), symbol: "sparkle", tint: ForestPalette.straw)
                MetricCard(title: tr("全部活动"), value: String(format: tr("%d 条"), model.activityEvents.count), detail: tr("最多保留最近 500 条"), symbol: "clock", tint: ForestPalette.forest)
            }
            ActivityHeatmapCard(events: model.activityEvents)
            if model.activityEvents.isEmpty {
                EmptyStateCard(title: tr("还没有活动记录"), detail: tr("完成清理或优化后，操作摘要会出现在这条时间线上。"), symbol: "leaf")
            } else {
                VStack(spacing: 0) {
                    ForEach(model.activityEvents) { event in
                        HStack(alignment: .top, spacing: 12) {
                            Circle().fill(event.succeeded ? ForestPalette.moss : ForestPalette.clay).frame(width: 8, height: 8).padding(.top, 5)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(event.title).leafFont(.footnote, weight: .semibold).foregroundStyle(ForestPalette.ink)
                                    Spacer()
                                    Text(event.date.formatted(date: .abbreviated, time: .shortened)).leafFont(.micro, design: .monospaced).foregroundStyle(ForestPalette.secondaryInk)
                                }
                                Text(event.detail).leafFont(.micro).foregroundStyle(ForestPalette.secondaryInk)
                                HStack(spacing: 9) {
                                    Label(event.kind.localizedName, systemImage: event.kind == .cleanup ? "leaf" : "sparkle")
                                    Text(String(format: tr("%d 项"), event.itemCount))
                                    if event.bytes > 0 { Text(formattedBytes(event.bytes)) }
                                    Text(event.succeeded ? tr("已完成") : tr("需检查")).foregroundStyle(event.succeeded ? ForestPalette.forest : ForestPalette.clay)
                                }.leafFont(.micro, weight: .medium).foregroundStyle(ForestPalette.secondaryInk).padding(.top, 2)
                            }
                        }
                        .padding(.horizontal, 13).padding(.vertical, 11)
                        Divider().overlay(ForestPalette.border)
                    }
                }
                .leafCard(cornerRadius: 13)
            }
        }
    }
}

/// Menu content uses one modest radius; the outer window uses a separate,
/// slightly larger radius. Avoid stacking a material blur on every small card.
struct MenuCardSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .background(ForestPalette.menuCard.opacity(0.35), in: shape)
            .background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(ForestPalette.border, lineWidth: 0.5))
    }
}

enum LeafMenuPanelLayout {
    /// Popover content width. The panel itself spans the full width so the
    /// cards sit only `horizontalPadding` away from the window edge.
    static let width: CGFloat = 388
    static let horizontalPadding: CGFloat = 12
    static let verticalPadding: CGFloat = 12
}

struct MenuBarPanel: View {
    @EnvironmentObject private var model: LeafModel
    @ObservedObject private var language = LanguageStore.shared
    @Environment(\.openWindow) private var openWindow
    @AppStorage("showMenuBarMetrics") private var showMenuBarMetrics = true
    @AppStorage("menu.showProcessor") private var showMenuProcessor = true
    @AppStorage("menu.showMemory") private var showMenuMemory = true
    @AppStorage("menu.showDisk") private var showMenuDisk = true
    @AppStorage("menu.showNetwork") private var showMenuNetwork = true
    @AppStorage("menu.showBattery") private var showMenuBattery = true
    @AppStorage("menu.showAccessoryBattery") private var showMenuAccessoryBattery = true
    @AppStorage("menu.showDisplay") private var showMenuDisplay = true
    @AppStorage("menu.showFan") private var showMenuFan = true
    @AppStorage("menu.showProcesses") private var showMenuProcesses = true
    @State private var showsBatteryHarbor = false

    private var hasSelectedMenuContent: Bool {
        showMenuProcessor || showMenuMemory || showMenuDisk || showMenuNetwork
            || (showMenuBattery && model.battery.isPresent)
            || showMenuAccessoryBattery
            || showMenuDisplay
            || (showMenuFan && model.shouldShowFanControls)
            || (showMenuProcesses && !model.processRecords.isEmpty)
    }

    private var memoryRatio: Double {
        guard model.memoryTotal > 0 else { return 0 }
        return min(1, Double(model.memoryUsed) / Double(model.memoryTotal))
    }

    private var diskFree: Int64 { max(0, model.diskTotal - model.diskUsed) }

    private var diskRatio: Double {
        guard model.diskTotal > 0 else { return 0 }
        return min(1, Double(model.diskUsed) / Double(model.diskTotal))
    }

    var body: some View {
        Group {
            if showsBatteryHarbor {
                BatteryHarborMenuPage(
                    battery: model.battery,
                    cpuUsage: model.cpuUsage,
                    session: model.batterySession,
                    onBack: { showsBatteryHarbor = false }
                )
            } else {
                menuSummary
            }
        }
        .padding(.horizontal, LeafMenuPanelLayout.horizontalPadding)
        .padding(.vertical, LeafMenuPanelLayout.verticalPadding)
        .frame(width: LeafMenuPanelLayout.width)
        .fixedSize(horizontal: false, vertical: true)
        .onDisappear { showsBatteryHarbor = false }
    }

    private var menuSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "leaf.fill").foregroundStyle(ForestPalette.moss)
                Text(language.text(.appName)).leafFont(.body, weight: .semibold, design: .rounded)
                let loadState = menuLoadState(cpu: model.cpuUsage, memory: memoryRatio)
                Text(loadState.title)
                    .leafFont(.caption, weight: .medium).foregroundStyle(loadState.tint)
                Spacer()
            }
            Text("\(menuIdentityLine()) · \(menuUptime())")
                .leafFont(.caption).foregroundStyle(ForestPalette.secondaryInk)
                .lineLimit(1).minimumScaleFactor(0.9)
            if showMenuBarMetrics {
                let gaugeCount = [showMenuProcessor, showMenuMemory, showMenuDisk, showMenuNetwork].filter { $0 }.count
                if gaugeCount > 0 {
                    let gaugeColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: gaugeCount == 1 ? 1 : 2)
                    LazyVGrid(columns: gaugeColumns, spacing: 8) {
                        if showMenuProcessor {
                            MenuCPUGauge(
                                cpuUsage: model.cpuUsage,
                                gpuUsage: model.gpuUsage,
                                cpuTemperature: model.hardwareTelemetry?.cpuTemperature,
                                gpuTemperature: model.hardwareTelemetry?.gpuTemperature,
                                cpuSamples: model.cpuSamples,
                                gpuSamples: model.gpuSamples
                            )
                        }
                        if showMenuMemory {
                            MenuGauge(title: tr("内存"), value: percent(memoryRatio), detail: "\(formattedMemory(model.memoryUsed)) / \(formattedMemory(model.memoryTotal))", tint: ForestPalette.straw) {
                                MenuLevel(fraction: memoryRatio, tint: ForestPalette.straw)
                            }
                        }
                        if showMenuDisk {
                            MenuGauge(title: tr("可用空间"), value: formattedBytes(diskFree), detail: String(format: tr("已用 %@"), percent(diskRatio)), tint: ForestPalette.moss) {
                                MenuLevel(fraction: diskRatio, tint: ForestPalette.moss)
                            }
                        }
                        if showMenuNetwork {
                            MenuNetworkGauge(downloadRate: model.networkDownloadRate, uploadRate: model.networkUploadRate)
                        }
                    }
                }
                if showMenuBattery, model.battery.isPresent {
                    Button { showsBatteryHarbor = true } label: {
                        MenuBarBatteryRow(battery: model.battery)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
                if showMenuAccessoryBattery {
                    MenuAccessoryBatteryCard(
                        accessories: model.accessoryBatteries,
                        isReading: model.isReadingAccessoryBatteries,
                        onRefresh: { model.refreshAccessoryBatteries() }
                    )
                }
                if showMenuDisplay { MenuDisplayScalingCard() }
                if showMenuFan, model.shouldShowFanControls { MenuFanRow() }
                if showMenuProcesses, !model.processRecords.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("高占用进程")).leafFont(.footnote, weight: .semibold).foregroundStyle(ForestPalette.secondaryInk)
                        VStack(spacing: 2) {
                            ForEach(Array(model.processRecords.prefix(5)), id: \.stableID) { process in
                                HStack(spacing: 8) {
                                    ProcessIcon(pid: process.id, identity: process.identity)
                                    Text(process.name)
                                        .lineLimit(1)
                                        .leafFont(.footnote, weight: .medium)
                                    Spacer(minLength: 8)
                                    Text(formattedMemory(process.memoryBytes))
                                        .leafFont(.caption, design: .monospaced)
                                        .foregroundStyle(ForestPalette.secondaryInk)
                                        .frame(width: 54, alignment: .trailing)
                                    Text(CPUReadout.percentText(process.cpuPercent) + "%")
                                        .leafFont(.footnote, weight: .semibold, design: .monospaced)
                                        .frame(width: 40, alignment: .trailing)
                                    ProcessStopButton(record: process, size: 24)
                                }
                                .frame(height: 24)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .modifier(MenuCardSurface())
                }
                if !hasSelectedMenuContent {
                    Text(tr("状态卡片已隐藏，可在设置中重新选择显示内容。"))
                        .leafFont(.footnote).foregroundStyle(ForestPalette.secondaryInk)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 10)
                }
            }
            MenuActionGrid()
            HStack {
                Button {
                    StatusBarItemController.shared.dismissPanel()
                    MenuBarOnlyController.shared.openMainWindow()
                } label: {
                    Label(tr("打开主窗口"), systemImage: "macwindow")
                }
                .buttonStyle(MenuFooterButtonStyle(prominent: true))
                Spacer(minLength: 0)
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label(tr("退出 Leaf"), systemImage: "power")
                }
                .buttonStyle(MenuFooterButtonStyle())
                .accessibilityLabel(tr("退出 Leaf"))
            }
        }
    }

}

private struct MenuAccessoryBatteryCard: View {
    let accessories: [AccessoryBattery]
    let isReading: Bool
    let onRefresh: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Image(systemName: "battery.75percent")
                    .leafFont(.callout, weight: .medium)
                    .foregroundStyle(ForestPalette.moss)
                Text(tr("外设电量"))
                    .leafFont(.footnote, weight: .semibold)
                    .foregroundStyle(ForestPalette.ink)
                Spacer(minLength: 4)
                Text(tr("每 10 分钟刷新"))
                    .leafFont(.micro)
                    .foregroundStyle(ForestPalette.secondaryInk)
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .leafFont(.micro, weight: .medium)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tr("刷新外设电量"))
                .accessibilityLabel(tr("刷新外设电量"))
                .disabled(isReading)
            }

            if accessories.isEmpty {
                HStack(spacing: 7) {
                    if isReading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .foregroundStyle(ForestPalette.secondaryInk)
                    }
                    Text(isReading ? tr("正在读取外设电量…") : tr("未发现可读取电量的外设"))
                        .leafFont(.micro)
                        .foregroundStyle(ForestPalette.secondaryInk)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 3)
            } else {
                VStack(spacing: 5) {
                    ForEach(Array(accessories.enumerated()), id: \.element.id) { index, accessory in
                        if index > 0 { Divider().overlay(ForestPalette.border.opacity(0.7)) }
                        MenuAccessoryBatteryRow(accessory: accessory)
                    }
                }
            }
        }
        .padding(9)
        .modifier(MenuCardSurface())
    }
}

private struct MenuAccessoryBatteryRow: View {
    @EnvironmentObject private var model: LeafModel
    let accessory: AccessoryBattery

    private var tint: Color {
        guard let percentage = accessory.percentage else { return ForestPalette.secondaryInk }
        if percentage <= 20 { return ForestPalette.lowBattery }
        if percentage < 45 { return ForestPalette.straw }
        return ForestPalette.moss
    }

    var body: some View {
        HStack(spacing: 9) {
            AccessoryArtworkView(
                accessory: accessory,
                fallbackSymbol: accessory.kind?.symbol ?? "battery.100percent",
                fallbackColor: tint
            )
                .frame(width: 44, height: 44)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(model.accessoryName(for: accessory))
                        .leafFont(.caption, weight: .medium)
                        .foregroundStyle(ForestPalette.ink)
                        .lineLimit(1)
                        .help(model.accessoryName(for: accessory))
                    AccessoryRenameButton(accessory: accessory)
                    AccessoryImageMenu(accessory: accessory)
                }
                if let status = accessory.status {
                    Text(tr(status))
                        .leafFont(.micro)
                        .foregroundStyle(ForestPalette.secondaryInk)
                }
            }
            Spacer(minLength: 4)
            AccessoryBatteryRing(percentage: accessory.percentage, tint: tint, isCharging: accessory.status == "充电中", lineWidth: 3.5)
                .padding(.trailing, 8)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
    }
}

private struct MenuCPUGauge: View {
    let cpuUsage: Double
    let gpuUsage: Double?
    let cpuTemperature: Double?
    let gpuTemperature: Double?
    let cpuSamples: [Double]
    let gpuSamples: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            processorRow(
                title: "CPU",
                usage: cpuUsage,
                temperature: cpuTemperature,
                fallback: String(format: tr("%d 核"), ProcessInfo.processInfo.activeProcessorCount),
                samples: cpuSamples,
                tint: ForestPalette.clay,
                emphasized: true
            )
            processorRow(
                title: "GPU",
                usage: gpuUsage,
                temperature: gpuTemperature,
                fallback: "—",
                samples: gpuSamples,
                tint: ForestPalette.forest,
                emphasized: false
            )
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .modifier(MenuCardSurface())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("CPU 与 GPU"))
        .accessibilityValue(accessibilityValue)
    }

    private func processorRow(title: String, usage: Double?, temperature: Double?, fallback: String, samples: [Double], tint: Color, emphasized: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .leafFont(.footnote, weight: .semibold)
                    .foregroundStyle(ForestPalette.secondaryInk)
                Text(usage.map(percent) ?? "—")
                    .font(emphasized ? .system(size: 17, weight: .semibold, design: .rounded) : .system(size: 11, weight: .medium))
                    .foregroundStyle(emphasized ? ForestPalette.ink : ForestPalette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 4)
                Text(menuTemperature(temperature) ?? fallback)
                    .leafFont(.micro)
                    .foregroundStyle(menuTemperatureTint(temperature))
            }
            MenuSparkline(samples: samples, tint: tint)
                .frame(maxWidth: .infinity)
                .frame(height: 18)
        }
    }

    private var accessibilityValue: String {
        var parts = [String(format: tr("CPU 负载 %@"), percent(cpuUsage))]
        if let cpuTemperature { parts.append(String(format: tr("CPU 温度 %.0f°C"), cpuTemperature)) }
        parts.append(String(format: tr("GPU 负载 %@"), gpuUsage.map(percent) ?? "—"))
        if let gpuTemperature { parts.append(String(format: tr("GPU 温度 %.0f°C"), gpuTemperature)) }
        return parts.joined(separator: " · ")
    }
}

private struct MenuGauge<Accessory: View>: View {
    let title: String
    let value: String
    let detail: String
    let tint: Color
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .leafFont(.footnote, weight: .semibold)
                .foregroundStyle(ForestPalette.secondaryInk)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .leafFont(.title2, weight: .semibold, design: .rounded)
                .foregroundStyle(ForestPalette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            accessory()
                .frame(maxWidth: .infinity)
                .frame(height: 16)
            Text(detail)
                .leafFont(.micro)
                .foregroundStyle(ForestPalette.secondaryInk)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 108, maxHeight: 108, alignment: .topLeading)
        .modifier(MenuCardSurface())
    }
}

private struct MenuNetworkGauge: View {
    let downloadRate: Int64
    let uploadRate: Int64

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down")
                        .leafFont(.micro, weight: .semibold)
                        .foregroundStyle(ForestPalette.forest)
                    Text(tr("网络下载"))
                        .leafFont(.footnote, weight: .semibold)
                        .foregroundStyle(ForestPalette.secondaryInk)
                        .lineLimit(1)
                }
                Text(formattedRate(downloadRate))
                    .leafFont(.title2, weight: .semibold, design: .rounded)
                    .foregroundStyle(ForestPalette.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            }
            Spacer(minLength: 4)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up")
                        .leafFont(.micro, weight: .semibold)
                        .foregroundStyle(ForestPalette.sky)
                    Text(tr("上传"))
                        .leafFont(.caption, weight: .medium)
                        .foregroundStyle(ForestPalette.secondaryInk)
                        .lineLimit(1)
                }
                Text(formattedRate(uploadRate))
                    .leafFont(.title3, weight: .semibold, design: .rounded)
                    .foregroundStyle(ForestPalette.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 108, maxHeight: 108, alignment: .topLeading)
        .modifier(MenuCardSurface())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("网络下载"))
        .accessibilityValue("\(formattedRate(downloadRate)) · \(tr("上传")) \(formattedRate(uploadRate))")
    }
}

private struct MenuLevel: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(ForestPalette.border)
            Capsule().fill(tint).frame(width: max(fraction > 0 ? 4 : 0, proxy.size.width * fraction))
        }
        .frame(height: 8)
    }
}

private struct MenuSparkline: View {
    let samples: [Double]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            guard samples.count > 1 else { return }
            var path = Path()
            for (index, sample) in samples.enumerated() {
                let x = size.width * CGFloat(index) / CGFloat(samples.count - 1)
                let y = size.height * (1 - CGFloat(min(max(sample, 0), 1)))
                if index == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(tint), lineWidth: 1.4)
        }
    }
}

struct FanRestoreControl: View {
    @EnvironmentObject private var model: LeafModel
    @State private var minutesText = ""
    @FocusState private var isEditingMinutes: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(tr("定时关闭")).leafFont(.footnote, weight: .medium).foregroundStyle(ForestPalette.ink)
                TextField(tr("分钟"), text: $minutesText)
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .leafFont(.callout, weight: .semibold, design: .rounded)
                    .multilineTextAlignment(.center)
                    .frame(width: 52, height: 28)
                    .leafCard(cornerRadius: 8)
                    .focused($isEditingMinutes)
                    .accessibilityLabel(tr("定时关闭分钟数"))
                    .onSubmit { commitMinutes() }
                    .onChange(of: isEditingMinutes) { _, focused in if !focused { commitMinutes() } }
                    .disabled(model.isAdjustingFans)
                    .help(tr("手动调速开始后，经过这些分钟就交还给系统。填 0 表示不自动关闭。"))
                Text(tr("分钟")).leafFont(.footnote).foregroundStyle(ForestPalette.secondaryInk)
                Spacer(minLength: 4)
                if let deadline = model.fanRestoreDeadline, model.fanDrive != .system {
                    Label {
                        Text(deadline, style: .timer).monospacedDigit()
                    } icon: {
                        Image(systemName: "timer")
                    }
                    .leafFont(.footnote, weight: .medium)
                    .foregroundStyle(ForestPalette.straw)
                }
            }
            Text(model.fanDrive == .custom
                 ? tr("填 0 表示持续监控温度，直到交给系统或退出 Leaf。")
                 : tr("填 0 表示一直保持当前档位，直到你改回交给系统或退出 Leaf。"))
                .leafFont(.micro).foregroundStyle(ForestPalette.secondaryInk)
        }
        .onAppear { minutesText = "\(model.fanRestoreMinutes)" }
        .onChange(of: model.fanRestoreMinutes) { _, minutes in minutesText = "\(minutes)" }
    }

    private func commitMinutes() {
        guard let minutes = Int(minutesText), (0...1440).contains(minutes) else {
            minutesText = "\(model.fanRestoreMinutes)"
            return
        }
        model.setFanRestoreMinutes(minutes)
    }
}

private struct CustomFanRuleControl: View {
    @EnvironmentObject private var model: LeafModel
    @State private var temperature = ""
    @State private var rpm = ""

    private var valid: Bool {
        guard let threshold = Int(temperature), let speed = Int(rpm) else { return false }
        return FanTemperatureRule(threshold: threshold, rpm: speed).isValid
    }

    private var status: String {
        let value = model.customFanStatus.temperature.map { String(format: "%.0f°C", $0) } ?? "—"
        switch model.customFanStatus.phase {
        case .idle, .stopped: return tr("设置温度与转速后，点击启用规则。")
        case .starting: return tr("正在启用温度规则…")
        case .waiting: return String(format: tr("当前 %@ · 等待达到触发温度"), value)
        case .running:
            return String(format: tr("当前 %@ · 已触发 %@ RPM"), value, model.customFanStatus.effectiveRPMs.map(String.init).joined(separator: " / "))
        case .heatProtection: return tr("高温保护 · 已交还系统散热")
        case .sensorUnavailable: return tr("温度读取不可用 · 已交还系统")
        case .failed: return model.fanDriveMessage ?? tr("温度规则未能启用，请重试。")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                valueField(title: tr("触发温度"), text: $temperature, unit: "°C", hint: "35–90°C")
                valueField(title: tr("目标转速"), text: $rpm, unit: "RPM", hint: "1–16383 RPM")
            }
            HStack(alignment: .center, spacing: 8) {
                Label(status, systemImage: model.isCustomFanEnabled ? "thermometer.medium" : "slider.horizontal.3")
                    .leafFont(.micro, weight: .medium)
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(model.isCustomFanEnabled ? tr("应用修改") : tr("启用规则")) { apply() }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(!valid || model.isAdjustingFans)
            }
            if !valid, !temperature.isEmpty || !rpm.isEmpty {
                Text(tr("请输入 35–90°C 的温度和 1–16383 RPM 的转速。"))
                    .leafFont(.micro).foregroundStyle(ForestPalette.clay)
            }
            Text(tr("使用 CPU / GPU 较高温度；降温 3°C 后交还系统，95°C 起由系统接管散热。"))
                .leafFont(.micro).foregroundStyle(ForestPalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            if let fans = model.hardwareTelemetry?.fans, !fans.isEmpty {
                Text(fans.map { fan in
                    String(format: tr("风扇 %d：%d–%d RPM"), fan.index + 1, fan.minimumRPM, fan.maximumRPM)
                }.joined(separator: " · "))
                .leafFont(.micro, design: .monospaced).foregroundStyle(ForestPalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .leafCard(cornerRadius: 10, showsBorder: false)
        .onAppear { loadRule() }
        .onChange(of: model.customFanRule) { _, _ in loadRule() }
    }

    private func valueField(title: String, text: Binding<String>, unit: String, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).leafFont(.caption, weight: .medium).foregroundStyle(ForestPalette.ink)
            HStack(spacing: 5) {
                TextField(hint, text: text)
                    .textFieldStyle(.plain)
                    .leafFont(.callout, weight: .semibold, design: .rounded)
                    .monospacedDigit()
                    .accessibilityLabel(title + " (" + unit + ")")
                    .onSubmit { apply() }
                Text(unit).leafFont(.caption).foregroundStyle(ForestPalette.secondaryInk)
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .leafCard(cornerRadius: 8)
            .disabled(model.isAdjustingFans)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func loadRule() {
        temperature = "\(model.customFanRule.threshold)"
        rpm = "\(model.customFanRule.rpm)"
    }

    private func apply() {
        guard valid, let temperature = Int(temperature), let rpm = Int(rpm), !model.isAdjustingFans else { return }
        model.enableCustomFanRule(threshold: temperature, rpm: rpm)
    }
}

private struct MenuFanRow: View {
    @EnvironmentObject private var model: LeafModel

    private var rpm: String {
        guard let fans = model.hardwareTelemetry?.fans, !fans.isEmpty else { return tr("未公开") }
        return fans.map { "\($0.currentRPM)" }.joined(separator: " · ") + " RPM"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(tr("风扇控制"), systemImage: "fan.fill")
                Spacer()
                Text(rpm)
                    .leafFont(.footnote, weight: .medium, design: .monospaced)
                    .foregroundStyle(ForestPalette.secondaryInk)
            }
            .leafFont(.footnote, weight: .semibold)
            LeafSegments(
                selection: Binding(get: { model.fanDrive }, set: { model.setFanDrive($0) }),
                choices: FanDrive.allCases.map { LeafChoice(id: $0, title: $0.title, help: $0.help) },
                isEnabled: !model.isAdjustingFans
            )
            if model.fanDrive == .custom { CustomFanRuleControl() }
            if let message = model.fanDriveMessage {
                Text(message).leafFont(.micro).foregroundStyle(ForestPalette.clay)
            }
        }
        .padding(10)
        .modifier(MenuCardSurface())
    }
}

private struct MenuActionGrid: View {
    @EnvironmentObject private var awake: KeepAwakeController
    @EnvironmentObject private var screenCleaning: ScreenCleaningController
    @EnvironmentObject private var screenUtility: ScreenUtilityController
    @EnvironmentObject private var eject: VolumeEjectController
    @EnvironmentObject private var clamshell: ClamshellSleepController
    @ObservedObject private var coreBrightness = LeafCoreBrightnessService.shared
    @AppStorage("leaf.cleanScreenSeconds") private var cleaningSeconds = 120
    @AppStorage(MenuTool.storageKey) private var menuToolsRaw = MenuTool.defaultRaw

    private var tools: [MenuTool] { MenuTool.slots(from: menuToolsRaw) }

    var body: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: MenuTool.columnCount), spacing: 8) {
                ForEach(tools) { tool in
                    toolTile(tool)
                }
            }
            if awake.isActive {
                HStack(spacing: 5) {
                    Text(tr("已开启常亮"))
                    if let deadline = awake.deadline { Text(deadline, style: .timer).monospacedDigit() }
                }
                .leafFont(.micro).foregroundStyle(ForestPalette.secondaryInk)
            }
            if let message = screenCleaning.message ?? clamshell.message {
                Text(message)
                    .leafFont(.micro)
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .modifier(MenuCardSurface())
        .onAppear {
            eject.refresh()
            coreBrightness.refresh()
        }
    }

    @ViewBuilder
    private func toolTile(_ tool: MenuTool) -> some View {
        switch tool {
        case .awake:
            MenuPopoverTile(title: tool.title,
                            symbol: awake.isActive ? "sun.max.fill" : "sun.max",
                            tint: ForestPalette.straw,
                            active: awake.isActive,
                            showsChevron: true) {
                MenuAwakePopover(awake: awake)
            }
        case .screenCleaning:
            Button {
                if screenCleaning.isActive { screenCleaning.stop() }
                else { screenCleaning.start(duration: cleaningSeconds == 0 ? nil : Double(cleaningSeconds)) }
            } label: {
                MenuIconTile(title: tool.title,
                             symbol: "display",
                             tint: ForestPalette.sky,
                             active: screenCleaning.isActive)
            }
            .buttonStyle(.plain)
            .disabled(!screenCleaning.isActive && screenUtility.mode != nil)
        case .pixelRefresh:
            Button {
                if screenUtility.isPixelRefreshActive { screenUtility.stop() }
                else { screenUtility.startPixelRefresh() }
            } label: {
                MenuIconTile(title: tool.title,
                             symbol: "sparkles",
                             tint: ForestPalette.moss,
                             active: screenUtility.isPixelRefreshActive)
            }
            .buttonStyle(.plain)
            .disabled(!screenUtility.isPixelRefreshActive && (awake.isActive || screenCleaning.isActive || screenUtility.isInspectionActive))
        case .colorInspection:
            Button {
                if screenUtility.isInspectionActive { screenUtility.stop() }
                else { screenUtility.startInspection() }
            } label: {
                MenuIconTile(title: tool.title,
                             symbol: screenUtility.isInspectionActive ? "eye.fill" : "eye",
                             tint: ForestPalette.leafGold,
                             active: screenUtility.isInspectionActive)
            }
            .buttonStyle(.plain)
            .disabled(!screenUtility.isInspectionActive && (awake.isActive || screenCleaning.isActive || screenUtility.isPixelRefreshActive))
        case .eject:
            MenuPopoverTile(title: tool.title,
                            symbol: "externaldrive.fill",
                            tint: ForestPalette.clay,
                            active: eject.isEjecting,
                            showsChevron: true,
                            onOpen: { eject.refresh() }) {
                VStack(alignment: .leading, spacing: 2) {
                    if eject.volumes.isEmpty {
                        Text(tr("没有可推出的磁盘")).leafFont(.callout).foregroundStyle(ForestPalette.secondaryInk)
                    }
                    ForEach(eject.volumes) { volume in
                        Button(volume.name) { Task { await eject.eject([volume]) } }
                            .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                    }
                    if eject.volumes.count > 1 {
                        Button(tr("全部推出")) { Task { await eject.eject(eject.volumes) } }
                            .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                    }
                }
                .leafFont(.callout).foregroundStyle(ForestPalette.ink).padding(8).frame(minWidth: 140)
            }
        case .clamshell:
            Button {
                if clamshell.isActive {
                    clamshell.stop()
                } else if clamshell.systemSleepDisabled {
                    clamshell.restoreSystemSleepWithAuth()
                } else {
                    clamshell.start()
                }
            } label: {
                MenuIconTile(title: tool.title,
                             symbol: "laptopcomputer",
                             tint: ForestPalette.ember,
                             active: clamshell.isActive || clamshell.systemSleepDisabled)
            }
            .buttonStyle(.plain)
            .disabled(clamshell.isBusy)
        case .appearance:
            MenuPopoverTile(title: tool.title,
                            symbol: coreBrightness.darkModeEnabled ? "moon.fill" : "moon",
                            tint: ForestPalette.sky,
                            active: coreBrightness.darkModeEnabled,
                            showsChevron: true) {
                MenuAppearancePopover()
            }
        }
    }
}

private struct MenuPopoverTile<MenuContent: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    let active: Bool
    var showsChevron = false
    var onOpen: (() -> Void)? = nil
    @ViewBuilder var menu: () -> MenuContent
    @State private var open = false

    var body: some View {
        Button {
            if !open { onOpen?() }
            open.toggle()
        } label: {
            MenuIconTile(title: title, symbol: symbol, tint: tint, active: active, showsChevron: showsChevron)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $open, arrowEdge: .top) {
            menu()
        }
    }
}

private struct MenuIconTile: View {
    let title: String
    let symbol: String
    let tint: Color
    let active: Bool
    var showsChevron = false

    var body: some View {
        VStack(spacing: 7) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: symbol)
                    .leafFont(.title2, weight: .semibold)
                    .foregroundStyle(active ? Color.white : tint)
                    .frame(width: 40, height: 40)
                    .background(active ? tint : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                if showsChevron {
                    Image(systemName: "chevron.down")
                        .leafFont(.micro, weight: .bold)
                        .foregroundStyle(tint)
                        .padding(2)
                        .background(Color.primary.opacity(0.08), in: Circle())
                        .offset(x: 4, y: 4)
                }
            }
            .frame(height: 44)
            Text(title)
                .leafFont(.caption, weight: .medium)
                .foregroundStyle(ForestPalette.ink)
                .lineLimit(1)
                .frame(height: 14)
        }
        .frame(maxWidth: .infinity, minHeight: 68, maxHeight: 68)
        .contentShape(Rectangle())
    }
}

/// Quiet footer buttons for the menu panel: the primary action gets a soft
/// moss tint, everything else is plain text so no dark capsule competes with
/// the cards above.
private struct MenuFooterButtonStyle: ButtonStyle {
    var prominent = false

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .leafFont(.caption, weight: .medium)
            .foregroundStyle(prominent ? ForestPalette.moss : ForestPalette.secondaryInk)
            .padding(.horizontal, 10).frame(height: 24)
            .contentShape(Capsule())
        if #available(macOS 26.0, *) {
            if prominent {
                label
                    .background(ForestPalette.moss.opacity(0.28), in: Capsule())
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .opacity(configuration.isPressed ? 0.82 : 1)
            } else {
                label
                    .background(configuration.isPressed ? Color.primary.opacity(0.08) : Color.clear, in: Capsule())
            }
        } else {
            label
                .background {
                    if prominent {
                        Capsule().fill(ForestPalette.moss.opacity(configuration.isPressed ? 0.22 : 0.12))
                    } else if configuration.isPressed {
                        Capsule().fill(Color.primary.opacity(0.08))
                    }
                }
        }
    }
}

@MainActor
private func menuLoadState(cpu: Double, memory: Double) -> (title: String, tint: Color) {
    if cpu > 0.75 || memory > 0.9 { return (tr("负荷偏高"), ForestPalette.clay) }
    if cpu > 0.45 || memory > 0.75 { return (tr("有些忙碌"), ForestPalette.straw) }
    return (tr("运行从容"), ForestPalette.moss)
}

@MainActor
private func menuUptime() -> String {
    let hours = Int(ProcessInfo.processInfo.systemUptime) / 3600
    if hours >= 24 { return String(format: tr("开机 %d 天"), hours / 24) }
    return String(format: tr("开机 %d 小时"), max(hours, 0))
}

@MainActor
private func menuIdentityLine() -> String {
    let version = ProcessInfo.processInfo.operatingSystemVersion
    let system = "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    let cores = String(format: tr("%d 核"), ProcessInfo.processInfo.activeProcessorCount)
    let chip = menuChipName()
    return [chip, cores, formattedMemory(Int64(ProcessInfo.processInfo.physicalMemory)), system].filter { !$0.isEmpty }.joined(separator: " · ")
}

private func menuChipName() -> String {
    var size = 0
    sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
    guard size > 1 else { return "" }
    var bytes = [CChar](repeating: 0, count: size)
    guard sysctlbyname("machdep.cpu.brand_string", &bytes, &size, nil, 0) == 0 else { return "" }
    return String(cString: bytes).replacingOccurrences(of: "Apple ", with: "")
}

@MainActor
private func menuTemperature(_ value: Double?) -> String? {
    value.map { String(format: "%.0f°C", $0) }
}

private func menuTemperatureTint(_ value: Double?) -> Color {
    guard let value else { return ForestPalette.secondaryInk }
    if value >= 90 { return ForestPalette.clay }
    if value >= 80 { return ForestPalette.ember }
    return ForestPalette.secondaryInk
}

struct ProcessIcon: View {
    let pid: Int32
    var identity: ProcessIdentity? = nil

    var body: some View {
        Image(nsImage: ProcessIconLookup.image(for: pid, identity: identity))
            .resizable()
            .interpolation(.high)
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
    }
}

private enum ProcessIconLookup {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 96
        cache.totalCostLimit = 1024 * 1024
        return cache
    }()

    static func image(for pid: Int32, identity: ProcessIdentity?) -> NSImage {
        let key = identity.map { "\($0.pid)-\($0.startSeconds)-\($0.startMicroseconds)-\($0.uid)-\($0.realUID)-\($0.savedUID)" as NSString }
        if let key, let cached = cache.object(forKey: key) { return cached }
        if let identity, ProcessIdentity.capture(pid) != identity { return fallback }
        return autoreleasepool {
            let source = load(pid)
            // Process rows render at 16 pt; retain a single 48 px bitmap,
            // not the source icon's full set of large representations.
            let pixels = 48
            guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return fallback }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            source.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero,
                        operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            let image = NSImage(size: NSSize(width: 16, height: 16))
            image.addRepresentation(bitmap)
            if let key { cache.setObject(image, forKey: key, cost: bitmap.bytesPerRow * bitmap.pixelsHigh) }
            return image
        }
    }

    private static func load(_ pid: Int32) -> NSImage {
        if let running = NSRunningApplication(processIdentifier: pid),
           let icon = running.icon, icon.isValid {
            return icon
        }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return fallback }
        var url = URL(fileURLWithPath: String(cString: buffer))
        let executable = url
        while url.path != "/" {
            if url.pathExtension == "app" {
                return NSWorkspace.shared.icon(forFile: url.path)
            }
            url.deleteLastPathComponent()
        }
        return NSWorkspace.shared.icon(forFile: executable.path)
    }

    private static var fallback: NSImage {
        NSImage(systemSymbolName: "gearshape.fill", accessibilityDescription: nil)
            ?? NSImage()
    }
}


private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
private func formattedRate(_ bytesPerSecond: Int64) -> String { "\(formattedBytes(bytesPerSecond))/s" }
private func temperature(_ value: Double?) -> String { value.map { String(format: "%.1f°C", $0) } ?? "—" }
