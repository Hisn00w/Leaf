import Combine
import SwiftUI

struct StatusBarSettingsSection: View {
    @ObservedObject private var store = StatusBarSettingsStore.shared
    @State private var selectedPaletteCategory: StatusBarModule = .cpu
    @State private var editingLabelCellID: UUID?
    @State private var labelDraft = ""

    private var unplacedMetrics: [StatusBarMetric] {
        let placed = store.placedMetrics
        return StatusBarMetric.allCases.filter { !placed.contains($0) }
    }

    var body: some View {
        Group {
            Section {
                Text(tr("状态栏图标按两行对齐网格显示；标签、数值都是独立格子，可在下方网格中拖动组合。"))
                    .leafFont(.footnote)
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                StatusBarPreviewView()
                Picker(tr("文字大小"), selection: styleBinding(\.fontSize)) {
                    ForEach(StatusBarFontSize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                Picker(tr("列分隔"), selection: styleBinding(\.separator)) {
                    ForEach(StatusBarSeparator.allCases) { separator in
                        Text(separator.title).tag(separator)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(tr("监控图标样式"))
            }

            Section {
                Text(tr("拖动格子左侧的把手放到任意位置；从「可添加的数据」拖入空位或已占用的格子。"))
                    .leafFont(.footnote)
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                gridEditor
                palette
            } header: {
                Text(tr("状态栏网格"))
            } footer: {
                Text(tr("按住 ⌘ 可拖动菜单栏图标调整它在菜单栏中的位置。"))
                    .leafFont(.footnote)
                    .foregroundStyle(ForestPalette.secondaryInk)
            }
        }
    }

    private var gridEditor: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .trailing, spacing: 6) {
                Text(StatusBarGridRow.top.title)
                    .leafFont(.micro)
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .frame(height: 40)
                Text(StatusBarGridRow.bottom.title)
                    .leafFont(.micro)
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .frame(height: 40)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(store.columns) { column in
                        VStack(spacing: 6) {
                            slot(column: column, row: .top)
                            slot(column: column, row: .bottom)
                            Button {
                                store.removeColumn(column.id)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .leafFont(.caption, weight: .medium)
                                    .foregroundStyle(ForestPalette.secondaryInk)
                                    .frame(width: 24, height: 16)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .help(tr("删除列"))
                            .accessibilityLabel(tr("删除列"))
                        }
                    }
                    Button {
                        store.addColumn()
                    } label: {
                        Image(systemName: "plus")
                            .leafFont(.footnote, weight: .semibold)
                            .frame(width: 24, height: 102)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .help(tr("添加一列"))
                    .accessibilityLabel(tr("添加一列"))
                }
                .padding(.vertical, 1)
            }
        }
    }

    @ViewBuilder
    private func slot(column: StatusBarGridColumn, row: StatusBarGridRow) -> some View {
        let cell = column.cell(at: row)
        Group {
            if let cell {
                cellChip(cell)
            } else {
                Text(tr("拖放到此"))
                    .leafFont(.micro)
                    .foregroundStyle(ForestPalette.secondaryInk)
            }
        }
        .frame(width: 108, height: 40)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(
                    ForestPalette.border,
                    style: cell == nil ? StrokeStyle(lineWidth: 1, dash: [3, 2]) : StrokeStyle(lineWidth: 0)
                )
        )
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            handleDrop(items.first, columnID: column.id, row: row)
        }
    }

    private func cellChip(_ cell: StatusBarCell) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "line.3.horizontal")
                .leafFont(.micro, weight: .semibold)
                .foregroundStyle(ForestPalette.secondaryInk)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .draggable("cell:\(cell.id.uuidString)")
                .help(tr("拖动"))
            if let labelText = cell.labelText {
                VStack(alignment: .leading, spacing: 1) {
                    Text(labelText.isEmpty ? "—" : labelText)
                        .leafFont(.caption, weight: .semibold)
                        .foregroundStyle(labelText.isEmpty ? ForestPalette.secondaryInk.opacity(0.45) : ForestPalette.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(tr("标签"))
                        .leafFont(.micro)
                        .foregroundStyle(ForestPalette.secondaryInk)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    labelDraft = labelText
                    editingLabelCellID = cell.id
                }
                .help(tr("点击编辑标签"))
                .accessibilityLabel(labelText.isEmpty ? tr("标签") : labelText)
                .popover(
                    isPresented: Binding(
                        get: { editingLabelCellID == cell.id },
                        set: { if !$0 { editingLabelCellID = nil } }
                    ),
                    arrowEdge: .bottom
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(tr("标签"))
                            .leafFont(.footnote, weight: .semibold)
                        TextField(tr("标签"), text: $labelDraft)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 150)
                            .onChange(of: labelDraft) { _, newValue in
                                let limited = String(newValue.prefix(8))
                                if limited != newValue {
                                    labelDraft = limited
                                }
                                store.updateLabel(cell.id, text: limited)
                            }
                        HStack {
                            Spacer()
                            Button(tr("完成")) { editingLabelCellID = nil }
                        }
                    }
                    .padding(12)
                }
            } else if let metric = cell.metric {
                VStack(alignment: .leading, spacing: 1) {
                    StatusBarLiveValueText(metric: metric)
                        .leafFont(.caption, weight: .medium, design: .monospaced)
                    Text(metric.title)
                        .leafFont(.micro)
                        .foregroundStyle(ForestPalette.secondaryInk)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Button {
                store.removeCell(cell.id)
            } label: {
                Image(systemName: "xmark")
                    .leafFont(.micro, weight: .bold)
                    .padding(2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(tr("移除"))
            .accessibilityLabel(tr("移除"))
        }
        .padding(.horizontal, 5)
        .frame(width: 108, height: 40)
        .leafCard(cornerRadius: 7)
    }

    private var unplacedGroups: [(module: StatusBarModule, metrics: [StatusBarMetric])] {
        let placed = store.placedMetrics
        return StatusBarModule.allCases.map { module in
            (module, module.metrics.filter { !placed.contains($0) })
        }
    }

    private func unplacedMetrics(in module: StatusBarModule) -> [StatusBarMetric] {
        let placed = store.placedMetrics
        return module.metrics.filter { !placed.contains($0) }
    }

    private var paletteColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 100, maximum: 132), spacing: 6, alignment: .leading)]
    }

    private var palette: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(tr("可添加的数据")) (\(unplacedMetrics.count))")
                .leafFont(.footnote, weight: .semibold)
                .foregroundStyle(ForestPalette.secondaryInk)
            HStack(spacing: 4) {
                Image(systemName: "textformat")
                    .leafFont(.micro, weight: .medium)
                Text(tr("标签"))
                    .leafFont(.caption, weight: .semibold)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(width: 108, alignment: .leading)
            .leafCard(cornerRadius: 7)
            .contentShape(Rectangle())
            .draggable("newlabel")
            .help(tr("拖到空位添加标签"))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(StatusBarModule.allCases) { module in
                        let count = unplacedMetrics(in: module).count
                        Button {
                            selectedPaletteCategory = module
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: module.symbol)
                                    .leafFont(.micro, weight: .medium)
                                Text(module.title)
                                    .leafFont(.caption, weight: .medium)
                                Text("\(count)")
                                    .leafFont(.micro)
                                    .foregroundStyle(ForestPalette.secondaryInk)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(
                                selectedPaletteCategory == module
                                    ? ForestPalette.forest.opacity(0.24)
                                    : Color.primary.opacity(0.08),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(
                                    selectedPaletteCategory == module
                                        ? ForestPalette.forest.opacity(0.55)
                                        : ForestPalette.border,
                                    lineWidth: 1
                                )
                            )
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help(module.title)
                    }
                }
                .padding(.vertical, 1)
            }

            let metrics = unplacedMetrics(in: selectedPaletteCategory)
            if metrics.isEmpty {
                Text(tr("该分类已全部放入网格"))
                    .leafFont(.caption)
                    .foregroundStyle(ForestPalette.secondaryInk)
            } else {
                LazyVGrid(columns: paletteColumns, alignment: .leading, spacing: 6) {
                    ForEach(metrics) { metric in
                        HStack(spacing: 4) {
                            Image(systemName: metric.category.symbol)
                                .leafFont(.micro, weight: .medium)
                            Text(metric.title)
                                .leafFont(.caption)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .leafCard(cornerRadius: 7)
                        .contentShape(Rectangle())
                        .draggable("metric:\(metric.rawValue)")
                        .help(metric.title)
                    }
                }
            }
        }
    }

    private func handleDrop(_ payload: String?, columnID: UUID, row: StatusBarGridRow) -> Bool {
        guard let payload else { return false }
        if payload.hasPrefix("cell:"), let id = UUID(uuidString: String(payload.dropFirst(5))) {
            store.moveCell(id, to: columnID, row: row)
            return true
        }
        if payload.hasPrefix("metric:"), let metric = StatusBarMetric(rawValue: String(payload.dropFirst(7))) {
            store.placeMetric(metric, in: columnID, row: row)
            return true
        }
        if payload == "newlabel" {
            store.placeLabel(in: columnID, row: row)
            return true
        }
        return false
    }

    private func styleBinding<Value>(_ keyPath: WritableKeyPath<StatusBarDisplayStyle, Value>) -> Binding<Value> {
        Binding(
            get: { store.style[keyPath: keyPath] },
            set: { newValue in
                store.updateStyle { $0[keyPath: keyPath] = newValue }
            }
        )
    }


}
private struct StatusBarPreviewView: View {
    @ObservedObject private var store = StatusBarSettingsStore.shared
    @EnvironmentObject private var model: LeafModel
    @State private var renderedImage: NSImage?
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 10) {
            Text(tr("预览"))
                .leafFont(.footnote)
                .foregroundStyle(ForestPalette.secondaryInk)
            Spacer()
            if let renderedImage {
                Image(nsImage: renderedImage)
                    .renderingMode(.template)
                    .foregroundStyle(ForestPalette.ink)
            } else {
                Text(tr("未选择指标"))
                    .leafFont(.footnote)
                    .foregroundStyle(ForestPalette.secondaryInk)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .leafCard(cornerRadius: 10)
        .onAppear { refreshPreview() }
        .onReceive(timer) { _ in refreshPreview() }
        .onChange(of: store.columns) { _, _ in refreshPreview() }
        .onChange(of: store.style) { _, _ in refreshPreview() }
    }

    private func refreshPreview() {
        let snapshot = StatusBarSnapshot.live(from: model)
        guard let layout = StatusBarLayout.layout(
            columns: store.columns,
            style: store.style,
            snapshot: snapshot
        ) else {
            renderedImage = nil
            return
        }
        renderedImage = StatusBarImageRenderer.image(for: layout, style: store.style)
    }
}

private struct StatusBarLiveValueText: View {
    @EnvironmentObject private var model: LeafModel
    let metric: StatusBarMetric
    @State private var text = "—"
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Text(text)
            .onAppear { refresh() }
            .onReceive(timer) { _ in refresh() }
    }

    private func refresh() {
        text = StatusBarValueFormatter.string(for: metric, snapshot: StatusBarSnapshot.live(from: model)) ?? "—"
    }
}
