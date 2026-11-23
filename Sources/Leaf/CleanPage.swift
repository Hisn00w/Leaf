import AppKit
import SwiftUI

struct CleanPage: View {
    @EnvironmentObject private var model: LeafModel
    @AppStorage("showAISection") private var showAISection = true
    @State private var confirm = false
    @State private var query = ""
    @State private var category: String?
    @AppStorage("clean.mode") private var cleanMode = 0
    @StateObject private var weChatCleanup = WeChatCleanupModel()
    private var busy: Bool { model.isScanning || model.isCleaningAI || model.isCleaningCaches || model.isQuittingCacheApplications }
    private var totalBytes: Int64 { sum(model.cleanCandidates) }
    private var selectedBytes: Int64 { sum(model.cleanCandidates.filter { model.selectedCleanItems.contains($0.url) }) }
    private var recommendedCount: Int {
        model.cleanCandidates.filter { CleanRecommendation.reason(for: $0, recipe: model.cacheRecipeDetails[$0.url]) != nil }.count
    }
    private var categories: [String] {
        let known = Set(model.cleanCandidates.map(\.category))
        let order = ["App 缓存与日志", "通讯工具", "开发工具", "AI 工具", "系统缓存", "用户日志"]
        return order.filter { known.contains($0) } + known.filter { !order.contains($0) }.sorted()
    }
    private var visible: [CleanCandidate] {
        model.cleanCandidates.filter {
            (category == nil || category == $0.category) && (query.isEmpty || candidateTitle($0).localizedCaseInsensitiveContains(query) || $0.url.path.localizedCaseInsensitiveContains(query))
        }.sorted { $0.size == $1.size ? $0.url.path < $1.url.path : $0.size > $1.size }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            LeafSegments(selection: cleanModeSelection, choices: cleanModeChoices,
                         isEnabled: !busy && !weChatCleanup.isBusy)
                .frame(width: showAISection ? 360 : 236)
            if cleanMode == 0 {
                cacheCleanupContent
            } else if cleanMode == 1 {
                WeChatCleanupView(model: weChatCleanup)
            } else if showAISection {
                AIPage()
            } else {
                cacheCleanupContent
            }
        }
        .foregroundStyle(ForestPalette.ink)
        .onChange(of: showAISection) { _, isVisible in
            if !isVisible && cleanMode == 2 { cleanMode = 0 }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            if cleanMode == 0 && model.hasScannedCaches {
                Button { model.resetCacheScan() } label: {
                    Label(tr("返回扫描入口"), systemImage: "chevron.left")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(busy)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("清理")).font(.system(size: 24, weight: .semibold))
                Text(tr("先看清，再轻轻整理。")).font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cleanModeChoices: [LeafChoice<Int>] {
        var choices = [LeafChoice(id: 0, title: tr("缓存清理"))]
        if showAISection { choices.append(LeafChoice(id: 2, title: tr("AI 维护"))) }
        choices.append(LeafChoice(id: 1, title: tr("微信专清")))
        return choices
    }

    private var cleanModeSelection: Binding<Int> {
        Binding(
            get: { cleanMode },
            set: { cleanMode = $0 }
        )
    }

    private var cacheCleanupContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let summary = model.cacheCleanupSummary, !model.isScanningCaches, !model.isCleaningCaches {
                CacheCleanupSummaryCard(summary: summary) { Task { await model.scanCaches() } }
                    .id(CacheCleanupSummaryCard.scrollAnchor)
                CacheCleanupResultList()
            } else if model.hasScannedCaches { overview } else { introduction }
            if !model.cacheScanIssues.isEmpty {
                DisclosureGroup(tr("部分范围未纳入本次清理")) {
                    ForEach(Array(model.cacheScanIssues.enumerated()), id: \.offset) { _, issue in
                        Text(localizedCacheScanIssue(issue)).font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk).textSelection(.enabled)
                    }
                }.font(.system(size: 11))
            }

            if model.hasScannedCaches && !model.cleanCandidates.isEmpty { inventory }
            else if !model.isScanningCaches && model.hasScannedCaches {
                SoftwareEmptyState(title: tr("没有发现缓存项目"), detail: tr("所选扫描范围当前没有可显示的内容。"), symbol: "leaf").leafPanel()
            }
        }
        .confirmationDialog(tr("将所选缓存移入废纸篓？"), isPresented: $confirm, titleVisibility: .visible) {
            Button(tr("移入废纸篓"), role: .destructive) { Task { await model.moveSelectedCachesToTrash() } }
            Button(tr("取消"), role: .cancel) { }
        } message: {
            Text(String(format: tr("已选 %d 项"), model.selectedCleanItems.count) + " · " + formattedBytes(selectedBytes) + "\n\n" + tr("所选项目可从废纸篓恢复。") + " " + tr("无需退出所有应用；使用中的缓存会跳过，其他项目可以正常清理。"))
        }
        .onChange(of: model.cleanCandidates) { _, _ in if let category, !categories.contains(category) { self.category = nil } }
    }

    private var introduction: some View {
        VStack(spacing: 22) {
            CleaningLeafIllustration(isWorking: model.isScanningCaches, cleaning: model.isCleaningCaches)
                .frame(width: 240, height: 160).accessibilityHidden(true)
            Text(model.isScanningCaches ? tr("正在查看每片叶子…") : tr("从一簇叶子开始"))
                .font(.system(size: 20, weight: .medium))
            Text(model.cleanMessage ?? tr("扫描缓存与日志，先审阅，再决定如何整理。"))
                .font(.system(size: 13)).foregroundStyle(ForestPalette.secondaryInk)
                .multilineTextAlignment(.center).frame(maxWidth: 440)
            if model.isScanningCaches {
                HStack(spacing: 13) {
                    ProgressView().controlSize(.small)
                    Button(tr("取消扫描")) { model.cancelCacheScan() }.buttonStyle(SecondaryButtonStyle())
                }
            } else {
                Button(tr("扫描常用缓存")) { Task { await model.scanCaches() } }
                    .buttonStyle(PrimaryButtonStyle()).disabled(busy)
            }
        }.frame(maxWidth: .infinity).frame(height: 420)
    }

    private var overview: some View {
        Group {
            if model.hasScannedCaches {
                HStack(spacing: 16) {
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(ForestPalette.moss)
                        .frame(width: 46, height: 46)
                        .background(ForestPalette.moss.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.isScanningCaches ? tr("正在查看每片叶子…") : model.isCleaningCaches ? tr("正在整理叶片") : tr("扫描结果"))
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(ForestPalette.secondaryInk)
                        Text(model.isScanningCaches || model.isCleaningCaches ? (model.cleanMessage ?? formattedBytes(totalBytes)) : formattedBytes(totalBytes))
                            .font(.system(size: 23, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text(model.isScanningCaches ? (model.cleanMessage ?? tr("扫描 → 审阅 → 整理")) : String(format: tr("%d 项"), model.cleanCandidates.count))
                            .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk).textSelection(.enabled)
                    }
                    Spacer(minLength: 14)
                    VStack(alignment: .trailing, spacing: 8) {
                        if model.isScanningCaches {
                            Button(tr("取消扫描")) { model.cancelCacheScan() }.buttonStyle(SecondaryButtonStyle())
                        } else if model.isCleaningCaches {
                            Button(tr("停止清理")) { model.cancelCacheCleanup() }.buttonStyle(SecondaryButtonStyle())
                        } else {
                            Button { Task { await model.scanCaches() } } label: { Label(tr("重新扫描"), systemImage: "arrow.clockwise") }
                                .buttonStyle(SecondaryButtonStyle()).disabled(busy)
                        }
                        if model.isCleaningCaches {
                            HStack(spacing: 7) {
                                ProgressView(value: Double(model.cacheCleanupCompleted), total: Double(max(1, model.cacheCleanupTotal))).frame(width: 100)
                                Text("\(model.cacheCleanupCompleted) / \(model.cacheCleanupTotal)").font(.system(size: 10)).monospacedDigit()
                            }
                        } else if !model.isScanningCaches {
                            Text(recommendedCount > 0 ? tr("已默认勾选可重建缓存，可自行调整。") : tr("暂无可推荐的未占用缓存，可逐项审阅后选择。"))
                                .font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk).multilineTextAlignment(.trailing)
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 13).leafPanel()
            } else {
                HStack(spacing: 24) {
                    CleaningLeafIllustration(isWorking: model.isScanningCaches || model.isCleaningCaches, cleaning: model.isCleaningCaches)
                        .frame(width: 100, height: 66).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 7) {
                        Text(model.isScanningCaches ? tr("正在查看每片叶子…") : model.isCleaningCaches ? tr("正在整理叶片") : tr("给空间，留一点余地。"))
                            .font(.system(size: 19, weight: .medium))
                        Text(busy ? (model.cleanMessage ?? tr("正在整理叶片")) : tr("扫描 → 审阅 → 整理"))
                            .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk).textSelection(.enabled)
                        if model.isCleaningCaches {
                            HStack(spacing: 10) {
                                ProgressView(value: Double(model.cacheCleanupCompleted), total: Double(max(1, model.cacheCleanupTotal))).frame(maxWidth: 230)
                                Text("\(model.cacheCleanupCompleted) / \(model.cacheCleanupTotal)").font(.system(size: 11)).monospacedDigit()
                            }
                        }
                    }
                    Spacer(minLength: 14)
                    if model.isScanningCaches {
                        VStack(spacing: 8) { ProgressView().controlSize(.small); Button(tr("取消扫描")) { model.cancelCacheScan() }.buttonStyle(SecondaryButtonStyle()) }
                    } else if model.isCleaningCaches {
                        Button(tr("停止清理")) { model.cancelCacheCleanup() }.buttonStyle(SecondaryButtonStyle())
                    } else {
                        Button { Task { await model.scanCaches() } } label: { Label(tr("扫描常用缓存"), systemImage: "magnifyingglass") }
                            .buttonStyle(PrimaryButtonStyle()).disabled(busy)
                    }
                }.padding(16).leafPanel()
            }
        }
    }

    private var inventory: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                TextField(tr("搜索缓存名称或路径"), text: $query).textFieldStyle(.roundedBorder).accessibilityLabel(tr("搜索缓存名称或路径"))
                Text(String(format: tr("%d 项"), visible.count)).font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk).monospacedDigit()
                Button { model.refreshCacheApplicationState() } label: { Image(systemName: "arrow.clockwise").frame(width: 28, height: 28) }
                    .buttonStyle(.plain).help(tr("刷新占用状态")).accessibilityLabel(tr("刷新占用状态"))
            }.padding(14).disabled(busy)
            Divider()
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(formattedBytes(selectedBytes)).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(String(format: tr("已选 %d 项"), model.selectedCleanItems.count)).font(.system(size: 10, weight: .medium)).foregroundStyle(ForestPalette.secondaryInk)
                }
                Button(tr("选择推荐项")) { model.selectRecommendedCaches() }
                    .buttonStyle(SecondaryButtonStyle()).disabled(recommendedCount == 0)
                Menu(tr("选择")) {
                    Button(tr("选择当前列表")) { model.selectedCleanItems.formUnion(visible.filter(\.canClean).map(\.url)) }
                    Button(tr("全不选")) { model.selectedCleanItems = [] }
                }.menuStyle(.borderlessButton).fixedSize()
                Spacer()
                Text(tr("移入废纸篓后仍占用空间")).font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk)
                Button(tr("清理所选缓存")) { confirm = true }.buttonStyle(PrimaryButtonStyle()).disabled(model.selectedCleanItems.isEmpty)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(ForestPalette.fog.opacity(0.30), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .disabled(busy)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        categoryButton(nil)
                        ForEach(categories, id: \.self) { categoryButton($0) }
                    }.padding(10)
                }.scrollIndicators(.hidden).frame(width: 190, height: 340)
                Divider().frame(height: 340)
                List {
                    ForEach(visible) { candidate in
                        candidateRow(candidate).listRowBackground(model.selectedCleanItems.contains(candidate.url) ? ForestPalette.forest.opacity(0.07) : .clear)
                    }
                }.listStyle(.plain).buttonStyle(.borderless).scrollContentBackground(.hidden).frame(height: 340)
                    .overlay { if visible.isEmpty { Text(tr("没有匹配的缓存")).font(.system(size: 13)).foregroundStyle(ForestPalette.secondaryInk) } }
            }
        }.leafPanel()
    }

    private func categoryButton(_ value: String?) -> some View {
        let entries = value.map { value in model.cleanCandidates.filter { $0.category == value } } ?? model.cleanCandidates
        return Button { category = value } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(value.map { tr($0) } ?? tr("全部")).font(.system(size: 12, weight: category == value ? .medium : .regular)).lineLimit(1)
                    Text(formattedBytes(sum(entries))).font(.system(size: 10)).monospacedDigit().foregroundStyle(ForestPalette.secondaryInk)
                }
                Spacer(minLength: 0)
                Text("\(entries.count)").font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk)
            }.padding(.horizontal, 10).padding(.vertical, 10).contentShape(Rectangle())
                .background(category == value ? ForestPalette.card : .clear, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain).accessibilityAddTraits(category == value ? [.isSelected] : [])
            .contextMenu {
                if let value { Button(tr("不再清理此分类")) { model.excludeCleanCategory(value) }.disabled(busy) }
            }
    }

    private func candidateRow(_ candidate: CleanCandidate) -> some View {
        let notes = candidateNotes(candidate)
        let title = candidateTitle(candidate)
        return HStack(spacing: 12) {
            Toggle(title, isOn: Binding(get: { model.selectedCleanItems.contains(candidate.url) }, set: { _ in model.toggleCleanItem(candidate) }))
                .labelsHidden().toggleStyle(.checkbox).accessibilityLabel(title).disabled(busy || !candidate.canClean)
            Image(systemName: candidate.canClean ? "leaf" : "lock").font(.system(size: 17, weight: .light))
                .foregroundStyle(candidate.isInUse ? ForestPalette.clay : ForestPalette.moss).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(candidate.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk).lineLimit(1).truncationMode(.middle)
                if !notes.isEmpty { Text(notes).font(.system(size: 10)).foregroundStyle(candidate.isInUse || candidate.scanIssue != nil ? ForestPalette.clay : ForestPalette.secondaryInk).lineLimit(2).help(notes) }
            }
            Spacer(minLength: 10)
            Text(formattedBytes(candidate.size)).font(.system(size: 11)).monospacedDigit().foregroundStyle(ForestPalette.secondaryInk)
        }.padding(.vertical, 11).help(candidate.url.path)
        .contextMenu {
            Button(tr("在 Finder 中显示")) { NSWorkspace.shared.activateFileViewerSelecting([candidate.url]) }
            Button(tr("复制路径")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(candidate.url.path, forType: .string) }
            Divider()
            Button(tr("不再清理此路径")) { model.excludeCleanPath(candidate.url) }.disabled(busy)
        }
    }
    private func candidateTitle(_ candidate: CleanCandidate) -> String {
        let components = candidate.url.standardizedFileURL.pathComponents
        if let containersIndex = components.firstIndex(of: "Containers"),
           components.count > containersIndex + 4,
           Array(components[(containersIndex + 2)...(containersIndex + 4)]) == ["Data", "Library", "Caches"] {
            return components[containersIndex + 1] + " · " + tr("沙盒缓存")
        }
        guard let recipe = model.cacheRecipeDetails[candidate.url] else { return candidate.name }
        if recipe.risk != .browserCache { return recipe.owner.displayName + " · " + candidate.name }
        let kind = candidate.name == "Cache" ? tr("网页缓存") : tr("脚本缓存")
        return recipe.owner.displayName + " · " + candidate.url.deletingLastPathComponent().lastPathComponent + " · " + kind
    }
    private func candidateNotes(_ candidate: CleanCandidate) -> String {
        var notes: [String] = []
        if let reason = CleanRecommendation.reason(for: candidate, recipe: model.cacheRecipeDetails[candidate.url]) {
            notes.append(tr("推荐") + " · " + tr(reason))
        }
        if candidate.isInUse { notes.append(tr("文件正在使用，暂不清理")) }
        if let issue = candidate.scanIssue { notes.append(tr("暂不清理：") + tr(issue)) }
        if let recipe = model.cacheRecipeDetails[candidate.url] {
            notes.append(recipe.owner.displayName)
            notes.append(recipe.risk == .obsoleteExtension ? tr("保留较新版本，仅审阅旧扩展") : recipe.requiresNetworkForRegeneration ? tr("清理后可能需要联网重新下载") : tr("清理后需要重新生成"))
        }
        if let date = candidate.modifiedAt { notes.append(String(format: tr("修改于 %@"), date.formatted(date: .abbreviated, time: .omitted))) }
        return notes.joined(separator: " · ")
    }
    private func sum(_ entries: [CleanCandidate]) -> Int64 {
        entries.reduce(0) { $0 > Int64.max - $1.size ? Int64.max : $0 + $1.size }
    }
}

private struct CleaningLeafIllustration: View {
    let isWorking: Bool
    var cleaning: Bool = false
    @State private var introCompleted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    private let leaves: [(x: CGFloat, y: CGFloat, scale: CGFloat, angle: Double, gold: Bool)] = [
        (0.27, 0.31, 0.65, -30, true),
        (0.67, 0.25, 0.60, 18, false),
        (0.18, 0.72, 0.40, -64, false),
        (0.81, 0.65, 0.52, 54, true),
        (0.54, 0.84, 0.38, -82, true),
        (0.48, 0.51, 0.85, 5, false)
    ]

    private let carried: [(start: CGPoint, delay: Double, scale: CGFloat, gold: Bool)] = [
        (CGPoint(x: 0.16, y: 0.92), 0.00, 0.20, true),
        (CGPoint(x: 0.42, y: 0.96), 0.34, 0.15, false),
        (CGPoint(x: 0.63, y: 0.90), 0.66, 0.18, false),
        (CGPoint(x: 0.86, y: 0.95), 0.92, 0.14, true)
    ]

    var body: some View {
        // Keep the resting illustration gently alive at a lower frame rate;
        // scanning and cleaning add motion without running a 60 fps redraw.
        let interval = isWorking || cleaning ? 1.0 / 20.0 : 1.0 / 12.0
        let paused = reduceMotion || scenePhase != .active || (introCompleted && !isWorking && !cleaning)
        TimelineView(.animation(minimumInterval: interval, paused: paused)) { timeline in
            let still = reduceMotion || scenePhase != .active
            let time = still ? 0 : timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { proxy in
                let unit = min(proxy.size.width, proxy.size.height)
                let width = proxy.size.width
                let height = proxy.size.height
                ZStack {
                    ambientGlow(unit: unit, width: width, height: height, time: time, still: still)
                    groundShadow(unit: unit, width: width, height: height, time: time, still: still)
                    if isWorking && !still {
                        scanOrbit(unit: unit, width: width, height: height, time: time)
                    }
                    if cleaning && !still {
                        ForEach(Array(carried.enumerated()), id: \.offset) { _, leaf in
                            carriedLeaf(leaf, width: width, height: height, unit: unit, time: time)
                        }
                    }
                    ForEach(Array(leaves.enumerated()), id: \.offset) { index, leaf in
                        leafView(leaf, index: index, width: width, height: height, unit: unit, time: time, still: still)
                    }
                    if !cleaning && !still {
                        floatingPollen(width: width, height: height, time: time)
                    }
                    if cleaning && !still {
                        sweepingLine(width: width, height: height, time: time)
                    }
                }
                .frame(width: width, height: height)
            }
        }
        .onAppear {
            guard !reduceMotion else {
                introCompleted = true
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                introCompleted = true
            }
        }
    }

    private func ambientGlow(unit: CGFloat, width: CGFloat, height: CGFloat, time: Double, still: Bool) -> some View {
        let breath = still ? 0 : sin(time * 0.42) * 0.035
        return Circle()
            .fill(RadialGradient(colors: [ForestPalette.moss.opacity(0.12), ForestPalette.moss.opacity(0)], center: .center, startRadius: 2, endRadius: unit * 0.72))
            .frame(width: unit * (1.35 + breath), height: unit * (1.35 + breath))
            .position(x: width * 0.50, y: height * 0.54)
    }

    private func scanOrbit(unit: CGFloat, width: CGFloat, height: CGFloat, time: Double) -> some View {
        Circle()
            .trim(from: 0.02, to: 0.20)
            .stroke(ForestPalette.forest.opacity(0.30), style: StrokeStyle(lineWidth: max(1, unit / 110), lineCap: .round))
            .frame(width: unit * 1.12, height: unit * 1.12)
            .rotationEffect(.degrees(time * 42))
            .position(x: width * 0.50, y: height * 0.54)
    }

    private func floatingPollen(width: CGFloat, height: CGFloat, time: Double) -> some View {
        ForEach(0..<5, id: \.self) { index in
            let phase = (time * 0.07 + Double(index) * 0.21).truncatingRemainder(dividingBy: 1)
            let wave = sin(phase * .pi * 2 + Double(index))
            let size = CGFloat(3 + index % 3)
            Circle()
                .fill(index.isMultiple(of: 2) ? ForestPalette.leafGold : ForestPalette.moss)
                .frame(width: size, height: size)
                .opacity(0.14 + 0.12 * (0.5 + 0.5 * wave))
                .position(
                    x: width * (0.18 + CGFloat(phase) * 0.64),
                    y: height * (0.34 + CGFloat(phase) * 0.42) + CGFloat(wave) * 5
                )
        }
    }

    private func groundShadow(unit: CGFloat, width: CGFloat, height: CGFloat, time: Double, still: Bool) -> some View {
        let breath = still ? 0 : sin(time * 0.7) * 0.02
        return Ellipse()
            .fill(ForestPalette.forest.opacity(0.10))
            .frame(width: width * (0.44 + breath), height: unit * 0.075)
            .blur(radius: unit * 0.03)
            .position(x: width * 0.5, y: height * 0.94)
            .animation(.easeInOut(duration: 0.4), value: cleaning)
    }

    private func leafView(_ leaf: (x: CGFloat, y: CGFloat, scale: CGFloat, angle: Double, gold: Bool), index: Int, width: CGFloat, height: CGFloat, unit: CGFloat, time: Double, still: Bool) -> some View {
        let swaySpeed = isWorking ? 1.35 : 0.55
        let wave = still ? 0 : sin(time * swaySpeed + Double(index) * 1.13)
        let bob = still ? 0 : sin(time * swaySpeed * 0.8 + Double(index) * 0.7)
        let breath = still ? 0 : sin(time * 0.68 + Double(index) * 0.9)

        let removal = cleaning && !still ? removalProgress(time: time, index: index) : RemovalProgress(offset: .zero, rotation: 0, scale: 1, opacity: 1)
        let appear = max(0.001, removal.scale)
        let swayX = wave * (isWorking ? 3.4 : 2.2)
        let swayY = bob * (isWorking ? 4.2 : 2.8)
        let veinGlow = still ? 0 : 0.06 * (0.5 + 0.5 * sin(time * 0.82 + Double(index)))

        return ZStack {
            BotanicalDiskLeaf().fill(LinearGradient(
                colors: leaf.gold ? [ForestPalette.leafGold, ForestPalette.leafGoldShade] : [ForestPalette.moss, ForestPalette.forest],
                startPoint: .topLeading, endPoint: .bottomTrailing))
            BotanicalDiskVeins().stroke(.white.opacity((leaf.gold ? 0.38 : 0.28) + veinGlow), lineWidth: max(0.4, unit / 200))
        }
        .frame(width: unit * leaf.scale, height: unit * leaf.scale)
        .scaleEffect(appear)
        .scaleEffect(1 + breath * (isWorking ? 0.012 : 0.018))
        .rotationEffect(.degrees(leaf.angle + wave * (isWorking ? 7 : 2.5) + removal.rotation))
        .shadow(color: ForestPalette.forest.opacity(0.10 * removal.opacity), radius: unit * 0.05, x: 0, y: unit * 0.025)
        .opacity(removal.opacity)
        .position(x: width * leaf.x + swayX + removal.offset.width * width,
                  y: height * leaf.y + swayY + removal.offset.height * height)
    }

    private struct RemovalProgress {
        let offset: CGSize
        let rotation: Double
        let scale: CGFloat
        let opacity: Double
    }

    private func removalProgress(time: Double, index: Int) -> RemovalProgress {
        let cycle = 3.0
        let stagger = Double(index) * 0.14
        let phase = (time / cycle + stagger).truncatingRemainder(dividingBy: 1)
        switch phase {
        case ..<0.34:
            let p = easeInOut(phase / 0.34)
            return RemovalProgress(
                offset: CGSize(width: 0.30 * p, height: -0.16 * p - 0.05 * p * p),
                rotation: 46 * p,
                scale: 1 - 0.55 * p,
                opacity: 1 - p
            )
        case ..<0.72:
            return RemovalProgress(offset: CGSize(width: 0.30, height: -0.21), rotation: 46, scale: 0.45, opacity: 0)
        case ..<0.92:
            let p = easeOut((phase - 0.72) / 0.20)
            return RemovalProgress(offset: CGSize(width: 0.10 * (1 - p), height: 0.04 * (1 - p)), rotation: 12 * (1 - p), scale: 0.55 + 0.5 * p, opacity: p)
        default:
            let p = easeInOut((phase - 0.92) / 0.08)
            return RemovalProgress(offset: .zero, rotation: 0, scale: 1.05 - 0.05 * p, opacity: 1)
        }
    }

    private func carriedLeaf(_ leaf: (start: CGPoint, delay: Double, scale: CGFloat, gold: Bool), width: CGFloat, height: CGFloat, unit: CGFloat, time: Double) -> some View {
        let cycle = 2.4
        let phase = (time / cycle + leaf.delay).truncatingRemainder(dividingBy: 1)
        let p = easeOut(phase)
        let fade = sin(min(1, phase) * .pi)
        return ZStack {
            BotanicalDiskLeaf().fill(LinearGradient(
                colors: leaf.gold ? [ForestPalette.leafGold.opacity(0.9), ForestPalette.leafGoldShade.opacity(0.9)] : [ForestPalette.moss.opacity(0.9), ForestPalette.forest.opacity(0.9)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
            BotanicalDiskVeins().stroke(.white.opacity(0.3), lineWidth: max(0.3, unit / 260))
        }
        .frame(width: unit * leaf.scale, height: unit * leaf.scale)
        .rotationEffect(.degrees(180 * p + 20))
        .opacity(fade * 0.85)
        .position(x: width * leaf.start.x + width * 0.34 * p,
                  y: height * leaf.start.y - height * 0.5 * p - height * 0.10 * sin(p * .pi))
    }

    private func sweepingLine(width: CGFloat, height: CGFloat, time: Double) -> some View {
        let cycle = 3.0
        let phase = (time / cycle).truncatingRemainder(dividingBy: 1)
        let p = easeInOut(min(1, phase / 0.45))
        let fade = phase < 0.45 ? sin(phase / 0.45 * .pi) : 0
        var path = Path()
        path.move(to: CGPoint(x: width * 0.10, y: height * 0.98))
        path.addQuadCurve(to: CGPoint(x: width * (0.10 + 0.86 * p), y: height * 0.86),
                          control: CGPoint(x: width * (0.10 + 0.4 * p), y: height * 0.55))
        return path.stroke(
            LinearGradient(colors: [ForestPalette.moss.opacity(0), ForestPalette.moss.opacity(0.35), ForestPalette.moss.opacity(0)],
                           startPoint: .leading, endPoint: .trailing),
            style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
        )
        .opacity(fade * 0.9)
    }

    private func easeInOut(_ t: Double) -> CGFloat {
        let clamped = min(max(t, 0), 1)
        return CGFloat(clamped * clamped * (3 - 2 * clamped))
    }

    private func easeOut(_ t: Double) -> CGFloat {
        let clamped = min(max(t, 0), 1)
        return CGFloat(1 - pow(1 - clamped, 3))
    }
}
