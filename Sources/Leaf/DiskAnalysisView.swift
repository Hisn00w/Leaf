import AppKit
import SwiftUI

struct AnalyzePage: View {
    @EnvironmentObject private var model: LeafModel
    @State private var entryToTrash: DiskEntry?
    @State private var showsLargestFiles = false
    @State private var hovered: URL?
    @State private var showsSmallItems = false
    private var groups: [DiskLeafGroup] { DiskLeafGroup.make(model.diskEntries) }
    private var smallEntries: [DiskEntry] { groups.filter { $0.entries.count > 1 }.flatMap(\.entries) }
    private var visibleEntries: [DiskEntry] {
        if showsLargestFiles { return model.largestDiskFiles }
        return showsSmallItems ? smallEntries : model.diskEntries
    }
    private var total: Int64 { model.diskEntries.reduce(0) { $0 > Int64.max - $1.size ? Int64.max : $0 + $1.size } }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            toolbar
            if let message = model.diskOperationMessage {
                Label(message, systemImage: "info.circle").font(.system(size: 12)).textSelection(.enabled)
            }
            if let error = model.scanError {
                EmptyStateCard(title: tr("无法读取此文件夹"), detail: error, symbol: "exclamationmark.triangle")
            } else if model.scanRoot == nil {
                emptyState
            } else {
                breadcrumbs
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20) {
                        mapPanel.frame(minWidth: 420)
                        filePanel.frame(width: 270)
                    }
                    VStack(spacing: 20) { mapPanel; filePanel }
                }
                if model.isAnalyzingDisk {
                    HStack(spacing: 10) { ProgressView().controlSize(.small); Text(tr("正在计算叶片面积…")) }
                        .font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk)
                }
                footer
            }
        }
        .onChange(of: model.scanRoot) { _, _ in hovered = nil; showsSmallItems = false }
        .confirmationDialog(tr("将所选文件或目录移入废纸篓？"), isPresented: Binding(get: { entryToTrash != nil }, set: { if !$0 { entryToTrash = nil } }), titleVisibility: .visible) {
            Button(tr("移入废纸篓"), role: .destructive) {
                guard let entry = entryToTrash else { return }
                Task { await model.moveDiskEntryToTrash(entry) }
                entryToTrash = nil
            }
            Button(tr("取消"), role: .cancel) { entryToTrash = nil }
        } message: {
            if let entry = entryToTrash { Text(entry.url.path + "\n" + formattedBytes(entry.size) + "\n" + tr("可从废纸篓恢复。")) }
        }
    }

    private var toolbar: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("磁盘空间")).font(.system(size: 24, weight: .semibold)).foregroundStyle(ForestPalette.ink)
                Text(tr("看清空间的去向。"))
                    .font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk)
            }
            Spacer(minLength: 12)
            if model.scanRoot != nil {
                Button { model.resetDiskAnalysis() } label: {
                    Label(tr("返回位置选择"), systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .disabled(model.isTrashingDiskEntry)
            }
            if model.isAnalyzingDisk {
                Button(tr("取消")) { model.cancelDiskAnalysis() }.buttonStyle(SecondaryButtonStyle())
            } else if model.scanRoot != nil {
                Button { Task { await model.refreshDiskAnalysis() } } label: { Image(systemName: "arrow.clockwise").frame(width: 30, height: 30) }
                    .buttonStyle(.plain).help(tr("刷新当前目录")).accessibilityLabel(tr("刷新当前目录"))
                    .disabled(model.isTrashingDiskEntry)
            }
            Menu {
                Button(tr("扫描整个磁盘")) { Task { await model.analyzeWholeDisk() } }
                Button(tr("选择文件夹")) { model.chooseFolderAndAnalyze() }
            } label: { Label(tr("选择位置"), systemImage: "folder") }
                .menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 13).padding(.vertical, 10)
                .background(ForestPalette.card, in: Capsule())
                .overlay(Capsule().stroke(ForestPalette.border, lineWidth: 1))
                .disabled(model.isTrashingDiskEntry || model.isAnalyzingDisk)
        }
    }

    private var breadcrumbs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                Image(systemName: "internaldrive").foregroundStyle(ForestPalette.secondaryInk)
                ForEach(Array(model.analysisBreadcrumbs.enumerated()), id: \.offset) { index, url in
                    if index > 0 { Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(ForestPalette.secondaryInk) }
                    Button(url.path == "/" ? tr("整个磁盘") : url.lastPathComponent) { model.navigateToFolder(url) }
                        .buttonStyle(.plain).foregroundStyle(index == model.analysisBreadcrumbs.count - 1 ? ForestPalette.ink : ForestPalette.secondaryInk)
                        .disabled(model.isAnalyzingDisk || model.isTrashingDiskEntry)
                }
            }.font(.system(size: 12, weight: .medium)).padding(.vertical, 3)
        }
    }

    private var mapPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(formattedBytes(total)).font(.system(size: 25, weight: .medium, design: .rounded)).foregroundStyle(ForestPalette.ink)
                Text(tr("已读取")).font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
                Spacer()
                Text(String(format: tr("%d 项"), model.diskEntries.count)).font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            }.padding(.horizontal, 24).padding(.top, 22)
            DiskLeafMap(groups: groups, hovered: $hovered, open: open, trash: requestTrash) {
                showsSmallItems = true; showsLargestFiles = false
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .overlay {
                if total == 0 {
                    VStack(spacing: 10) {
                        Image(systemName: "leaf").font(.system(size: 30, weight: .ultraLight))
                        Text(model.isAnalyzingDisk ? tr("正在读取…") : tr("没有已读取的文件"))
                            .font(.system(size: 13))
                    }.foregroundStyle(ForestPalette.secondaryInk)
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "leaf").font(.system(size: 11))
                Text(tr("叶片面积代表容量")).font(.system(size: 11))
                Spacer()
                if !smallEntries.isEmpty {
                    Button(String(format: tr("另有 %d 个小项目"), smallEntries.count)) {
                        showsSmallItems.toggle(); showsLargestFiles = false
                    }.buttonStyle(.plain).font(.system(size: 11, weight: .medium))
                }
            }
            .foregroundStyle(ForestPalette.secondaryInk).padding(.horizontal, 24).padding(.bottom, 20)
        }
        .frame(height: 380)
        .background(ForestPalette.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(ForestPalette.border, lineWidth: 1))
    }

    private var filePanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            LeafSegments(selection: $showsLargestFiles, choices: [LeafChoice(id: false, title: tr("当前目录")), LeafChoice(id: true, title: tr("最大文件"))])
                .onChange(of: showsLargestFiles) { _, _ in showsSmallItems = false }
            if showsSmallItems {
                HStack {
                    Text(tr("小项目")).font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Button(tr("显示全部")) { showsSmallItems = false }.buttonStyle(.plain).font(.system(size: 11))
                }
            }
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(visibleEntries) { entry in
                        fileRow(entry)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }.frame(height: 380)
    }

    private func fileRow(_ entry: DiskEntry) -> some View {
        HStack(spacing: 10) {
            Button { open(entry) } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2).fill(DiskLeafPalette.color(for: entry, in: groups)).frame(width: 3, height: 27).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(entry.name).font(.system(size: 12, weight: .medium)).foregroundStyle(ForestPalette.ink).lineLimit(1).truncationMode(.middle)
                        HStack(spacing: 5) {
                            Text(entry.isCalculating && entry.size == 0 ? tr("计算中") : formattedBytes(entry.size)).monospacedDigit()
                            if entry.isCalculating && entry.size > 0 { Text(tr("计算中")) }
                            if entry.unreadableItemCount > 0 { Image(systemName: "exclamationmark.triangle").help(tr("部分不可读")) }
                            if entry.isSymbolicLink { Image(systemName: "link") }
                        }.font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
                        if showsLargestFiles {
                            Text(entry.url.deletingLastPathComponent().path).font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    Spacer(minLength: 0)
                    if entry.isDirectory { Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(ForestPalette.secondaryInk) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(model.isAnalyzingDisk || model.isTrashingDiskEntry)
            Menu {
                DiskEntryMenu(entry: entry, trash: requestTrash)
            } label: { Image(systemName: "ellipsis").frame(width: 25, height: 30).contentShape(Rectangle()) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(tr("文件操作") + " " + entry.name).disabled(model.isTrashingDiskEntry || model.isAnalyzingDisk)
        }
        .padding(.horizontal, 9).padding(.vertical, 9)
        .background(hovered == entry.url ? ForestPalette.card : .clear, in: RoundedRectangle(cornerRadius: 10))
        .onHover { hovered = $0 ? entry.url : nil }
        .contextMenu { DiskEntryMenu(entry: entry, trash: requestTrash) }
        .help(entry.url.path + (entry.isCalculating ? " · " + tr("计算中") : ""))
    }

    private var emptyState: some View {
        VStack(spacing: 22) {
            BotanicalDiskLeaf().fill(LinearGradient(colors: [ForestPalette.moss, ForestPalette.forest], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 110, height: 110).overlay { BotanicalDiskVeins().stroke(.white.opacity(0.28), lineWidth: 0.8).frame(width: 110, height: 110) }
                .accessibilityHidden(true)
            Text(tr("从一个文件夹开始")).font(.system(size: 20, weight: .medium))
            Text(tr("每片叶子是一处空间，大小随容量变化。"))
                .font(.system(size: 13)).foregroundStyle(ForestPalette.secondaryInk)
            HStack(spacing: 12) {
                Button(tr("扫描整个磁盘")) { Task { await model.analyzeWholeDisk() } }.buttonStyle(PrimaryButtonStyle())
                Button(tr("选择文件夹")) { model.chooseFolderAndAnalyze() }.buttonStyle(SecondaryButtonStyle())
            }
        }.frame(maxWidth: .infinity).frame(height: 420)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "internaldrive")
                Text(String(format: tr("可用 %@ · 总容量 %@"), formattedBytes(max(0, model.diskTotal - model.diskUsed)), formattedBytes(model.diskTotal)))
                Spacer()
                if let date = model.diskScannedAt { Text(date, style: .time) }
            }
            Text(tr("文件大小按逻辑容量统计；共享磁盘块可能重复计入，部分不可读目录仅显示已读取大小。"))
                .font(.system(size: 10))
        }.font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
    }

    private func open(_ entry: DiskEntry) {
        if entry.isDirectory && !entry.isSymbolicLink { model.navigateToFolder(entry.url) }
        else { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
    }
    private func requestTrash(_ entry: DiskEntry) { entryToTrash = entry }
}

private struct DiskEntryMenu: View {
    let entry: DiskEntry
    let trash: (DiskEntry) -> Void
    var body: some View {
        Button(tr("在访达中显示")) { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
        Button(tr("复制路径")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(entry.url.path, forType: .string) }
        Divider()
        Button(tr("移入废纸篓"), role: .destructive) { trash(entry) }
    }
}

private enum DiskLeafPalette {
    static let colors: [Color] = [
        Color(red: 0.19, green: 0.34, blue: 0.25),
        Color(red: 0.29, green: 0.43, blue: 0.30),
        Color(red: 0.34, green: 0.45, blue: 0.27),
        Color(red: 0.25, green: 0.40, blue: 0.35),
        Color(red: 0.35, green: 0.44, blue: 0.34)
    ]
    static func color(for entry: DiskEntry, in groups: [DiskLeafGroup]) -> Color {
        let index = groups.firstIndex { $0.entries.contains { $0.url == entry.url } } ?? 0
        return colors[index % colors.count]
    }
}

private struct DiskLeafMap: View {
    let groups: [DiskLeafGroup]
    @Binding var hovered: URL?
    let open: (DiskEntry) -> Void
    let trash: (DiskEntry) -> Void
    let showSmall: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let circles = DiskLeafLayout.circles(weights: groups.map(\.bytes), in: CGRect(origin: .zero, size: proxy.size).insetBy(dx: 12, dy: 12))
            ZStack {
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    if index < circles.count {
                        let circle = circles[index]
                        leaf(group, index: index, diameter: circle.radius * 2)
                            .position(circle.center)
                    }
                }
            }
        }
    }

    private func leaf(_ group: DiskLeafGroup, index: Int, diameter: CGFloat) -> some View {
        let color = DiskLeafPalette.colors[index % DiskLeafPalette.colors.count]
        let active = group.entries.contains { $0.url == hovered }
        let angle = Double([0, -16, 12, -8, 18][index % 5])
        let titleSize: CGFloat = diameter > 220 ? 18 : 12
        let valueSize: CGFloat = diameter > 220 ? 13 : 10
        let name = group.entry?.name ?? String(format: tr("%d 个小项目"), group.entries.count)
        let size = formattedBytes(Int64(min(Double(Int64.max - 1024), group.bytes)))
        return Button {
            if let entry = group.entry { open(entry) } else { showSmall() }
        } label: {
            ZStack {
                BotanicalDiskLeaf()
                    .fill(LinearGradient(colors: [color.opacity(0.92), color], startPoint: .topLeading, endPoint: .bottomTrailing))
                BotanicalDiskVeins().stroke(.white.opacity(active ? 0.28 : 0.16), style: StrokeStyle(lineWidth: max(0.5, diameter / 480), lineCap: .round))
                BotanicalDiskLeaf().stroke(.white.opacity(active ? 0.75 : 0.16), lineWidth: active ? 1.5 : 0.6)
            }
            .rotationEffect(.degrees(angle))
            .overlay {
                if diameter > 95 {
                    VStack(spacing: diameter > 180 ? 6 : 3) {
                        Text(name).font(.system(size: titleSize, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        Text(size).font(.system(size: valueSize)).monospacedDigit().opacity(0.85)
                        if diameter > 220 {
                            let total = groups.reduce(0) { $0 + $1.bytes }
                            Text((total > 0 ? group.bytes / total : 0).formatted(.percent.precision(.fractionLength(1))))
                                .font(.system(size: 11)).opacity(0.65).padding(.top, 2)
                        }
                    }.foregroundStyle(.white).frame(width: diameter * 0.48)
                        .offset(x: -diameter * 0.015, y: -diameter * 0.015)
                }
            }
            .shadow(color: color.opacity(active ? 0.16 : 0.06), radius: active ? 9 : 4, x: 0, y: 5)
            .opacity(hovered == nil || active ? 1 : 0.72)
            .scaleEffect(active ? 1.015 : 1)
            .contentShape(BotanicalDiskLeaf().rotation(.degrees(angle)))
        }
        .buttonStyle(.plain)
        .frame(width: diameter, height: diameter)
        .onHover { hovered = $0 ? group.entries.first?.url : nil }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: active)
        .help(name + " · " + size)
        .accessibilityLabel(name + " · " + size)
        .contextMenu { if let entry = group.entry { DiskEntryMenu(entry: entry, trash: trash) } }
    }
}

struct BotanicalDiskLeaf: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y) }
        var path = Path()
        path.move(to: p(0.12, 0.86))
        path.addCurve(to: p(0.88, 0.12), control1: p(-0.01, 0.36), control2: p(0.38, 0.04))
        path.addCurve(to: p(0.12, 0.86), control1: p(0.99, 0.64), control2: p(0.56, 0.96))
        path.closeSubpath()
        return path
    }
}

struct BotanicalDiskVeins: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y) }
        var path = Path()
        path.move(to: p(0.12, 0.86))
        path.addCurve(to: p(0.85, 0.16), control1: p(0.42, 0.70), control2: p(0.65, 0.39))
        for branch in [(0.29, 0.74, 0.17, 0.48), (0.43, 0.62, 0.32, 0.27), (0.57, 0.48, 0.53, 0.17),
                       (0.34, 0.70, 0.62, 0.79), (0.49, 0.57, 0.80, 0.62), (0.64, 0.40, 0.86, 0.40)] {
            path.move(to: p(branch.0, branch.1))
            path.addQuadCurve(to: p(branch.2, branch.3), control: p((branch.0 + branch.2) / 2, branch.1))
        }
        return path
    }
}
