import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Temperature tiles for CPU, GPU, SSD, and the battery pack. Kept as a view of
/// its own so the status page and the layout previews render one definition.
struct HardwareSensorCard: View {
    let telemetry: HardwareTelemetry?
    let batteryTemperature: Double?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "leaf.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(ForestPalette.forest)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("硬件传感器"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ForestPalette.ink)
                    Text(tr("CPU、GPU、SSD 与电池的温度采样"))
                        .font(.system(size: 10))
                        .foregroundStyle(ForestPalette.secondaryInk)
                }
                Spacer(minLength: 6)
                Text(telemetry?.readError ?? tr("每 4 秒刷新"))
                    .font(.system(size: 9))
                    .foregroundStyle(ForestPalette.secondaryInk)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider().overlay(ForestPalette.border)
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                tile(tr("CPU"), telemetry?.cpuTemperature, tr("处理器温度"), "cpu", ForestPalette.clay)
                tile(tr("GPU"), telemetry?.gpuTemperature, tr("图形处理器温度"), "square.stack.3d.up", ForestPalette.forest)
                tile(tr("SSD"), telemetry?.ssdTemperature, tr("存储温度"), "internaldrive", ForestPalette.straw)
                tile(tr("电池"), batteryTemperature, tr("电池温度"), "battery.75percent", ForestPalette.moss)
            }
            .padding(9)
        }
        .modifier(GlassCardSurface(cornerRadius: 13))
    }

    private func tile(
        _ title: String,
        _ value: Double?,
        _ detail: String,
        _ symbol: String,
        _ tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 19, height: 19)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                Text(title)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(value.map { String(format: "%.1f°C", $0) } ?? "—")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(ForestPalette.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail)
                .font(.system(size: 8))
                .foregroundStyle(ForestPalette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ForestPalette.fog.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(ForestPalette.border, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

struct AccessoryBatteryCard: View {
    @EnvironmentObject private var model: LeafModel

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: min(2, max(1, model.accessoryBatteries.count)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "battery.100percent")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(ForestPalette.moss)
                    .frame(width: 30, height: 30)
                    .background(ForestPalette.moss.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                Text(tr("外设电量"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ForestPalette.ink)
                Spacer()
                Text(tr("每 10 分钟刷新"))
                    .font(.system(size: 9))
                    .foregroundStyle(ForestPalette.secondaryInk)
                Button { model.refreshAccessoryBatteries() } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tr("刷新外设电量"))
                .accessibilityLabel(tr("刷新外设电量"))
                .disabled(model.isReadingAccessoryBatteries)
            }

            if model.accessoryBatteries.isEmpty {
                HStack(spacing: 9) {
                    Image(systemName: model.isReadingAccessoryBatteries ? "arrow.triangle.2.circlepath" : "antenna.radiowaves.left.and.right")
                        .foregroundStyle(ForestPalette.secondaryInk)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.isReadingAccessoryBatteries ? tr("正在读取外设电量…") : tr("未发现可读取电量的外设"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(ForestPalette.ink)
                        Text(tr("支持系统上报电量、Logitech HID++、ATK / VXE、Endgame Gear、VAXEE、Nordic 和 DARKRIM 设备。"))
                            .font(.system(size: 9))
                            .foregroundStyle(ForestPalette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if model.isReadingAccessoryBatteries { ProgressView().controlSize(.small) }
                }
                .padding(.vertical, 4)
            } else {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(model.accessoryBatteries) { accessory in
                        batteryTile(accessory)
                    }
                }
            }
        }
        .padding(12)
        .modifier(GlassCardSurface(cornerRadius: 13))
        .onAppear { model.refreshAccessoryBatteriesIfNeeded() }
    }

    private func batteryTile(_ accessory: AccessoryBattery) -> some View {
        HStack(spacing: 10) {
            AccessoryArtworkView(
                accessory: accessory,
                fallbackSymbol: accessory.kind?.symbol ?? batterySymbol(for: accessory.percentage),
                fallbackColor: tint(for: accessory.percentage)
            )
                .frame(width: 76, height: 76)
                .background(ForestPalette.window.opacity(0.30), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Text(model.accessoryName(for: accessory))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ForestPalette.secondaryInk)
                        .lineLimit(1)
                        .help(model.accessoryName(for: accessory))
                    AccessoryRenameButton(accessory: accessory)
                    AccessoryImageMenu(accessory: accessory)
                    Spacer(minLength: 0)
                }
                if let modelName = accessory.modelName,
                   modelName.localizedCaseInsensitiveCompare(model.accessoryName(for: accessory)) != .orderedSame {
                    Text(modelName)
                        .font(.system(size: 8))
                        .foregroundStyle(ForestPalette.secondaryInk)
                        .lineLimit(1)
                }
                if let status = accessory.status {
                    Text(tr(status))
                        .font(.system(size: 9))
                        .foregroundStyle(ForestPalette.secondaryInk)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            AccessoryBatteryRing(
                percentage: accessory.percentage,
                tint: tint(for: accessory.percentage),
                isCharging: accessory.status == "充电中",
                size: 64,
                lineWidth: 5.5,
                fontSize: 14
            )
            .padding(.trailing, 8)
        }
        .padding(9)
        .background(ForestPalette.fog.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(ForestPalette.border, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private func tint(for percentage: Int?) -> Color {
        guard let percentage else { return ForestPalette.secondaryInk }
        if percentage <= 20 { return ForestPalette.lowBattery }
        if percentage < 45 { return ForestPalette.straw }
        return ForestPalette.moss
    }

    private func batterySymbol(for percentage: Int?) -> String {
        guard let percentage else { return "questionmark.circle" }
        switch percentage {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

struct AccessoryArtworkView: View {
    let accessory: AccessoryBattery
    let fallbackSymbol: String
    let fallbackColor: Color
    @ObservedObject private var store = AccessoryImageStore.shared

    var body: some View {
        if let image = store.image(for: accessory.id) ?? productImage {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityLabel(accessory.modelName ?? accessory.name)
        } else {
            Image(systemName: fallbackSymbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(fallbackColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel(accessory.kind.map { tr($0.rawValue) } ?? tr("外设图片"))
        }
    }

    private var productImage: NSImage? {
        let modelName = accessory.modelName ?? accessory.name
        guard let artwork = AccessoryProductCatalog.artwork(for: modelName),
              let variantID = AccessoryProductCatalog.displayVariantID(
                for: modelName,
                selectedVariantID: store.selectedVariant(for: accessory.id)
              ),
              let imageResource = artwork.variants.first(where: { $0.id == variantID })?.imageResource,
              let url = Bundle.main.url(forResource: imageResource, withExtension: "png", subdirectory: "Accessories") else {
            return nil
        }
        return ThumbnailImageCache.image(at: url)
    }
}

struct AccessoryImageMenu: View {
    let accessory: AccessoryBattery
    @ObservedObject private var store = AccessoryImageStore.shared
    @State private var showsImageError = false

    private var actionLabel: String {
        store.hasCustomImage(for: accessory.id) ? tr("更换外设图片") : tr("添加外设图片")
    }

    var body: some View {
        Menu {
            Button { chooseImage() } label: {
                Label(tr("选择图片"), systemImage: "photo")
            }
            if let artwork = AccessoryProductCatalog.artwork(for: accessory.modelName ?? accessory.name) {
                let currentVariantID = AccessoryProductCatalog.displayVariantID(
                    for: accessory.modelName ?? accessory.name,
                    selectedVariantID: store.selectedVariant(for: accessory.id)
                )
                Menu {
                    ForEach(artwork.variants) { variant in
                        Button { store.selectVariant(variant.id, for: accessory.id) } label: {
                            HStack {
                                Text(tr(variant.title))
                                if currentVariantID == variant.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label(tr("产品图片"), systemImage: "paintpalette")
                }
            }
            if store.hasCustomImage(for: accessory.id) {
                Button(role: .destructive) { store.removeImage(for: accessory.id) } label: {
                    Label(tr("清除图片"), systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "photo")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(ForestPalette.forest)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(actionLabel)
        .accessibilityLabel(actionLabel)
        .alert(tr("无法读取这张图片。"), isPresented: $showsImageError) {
            Button(tr("关闭"), role: .cancel) {}
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = tr("选择外设图片")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let image = NSImage(contentsOf: url), store.save(image, for: accessory.id) else {
            showsImageError = true
            return
        }
    }
}

struct AccessoryBatteryRing: View {
    let percentage: Int?
    let tint: Color
    let size: CGFloat
    let lineWidth: CGFloat
    let fontSize: CGFloat
    let isCharging: Bool

    init(percentage: Int?, tint: Color, isCharging: Bool = false, size: CGFloat = 42, lineWidth: CGFloat = 3, fontSize: CGFloat = 10) {
        self.percentage = percentage
        self.tint = tint
        self.isCharging = isCharging
        self.size = size
        self.lineWidth = lineWidth
        self.fontSize = fontSize
    }

    private var fraction: CGFloat {
        CGFloat(min(100, max(0, percentage ?? 0))) / 100
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(ForestPalette.border.opacity(0.45), lineWidth: max(1.5, lineWidth - 1.5))
            if percentage != nil {
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Text(percentage.map { "\($0)%" } ?? "—")
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ForestPalette.ink)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .top) {
            if isCharging {
                let boltSize = max(8, size * 0.16)
                ZStack {
                    // A slightly larger silhouette cuts the ring around the bolt,
                    // without introducing a circular badge or a filled pill.
                    Image(systemName: "bolt.fill")
                        .font(.system(size: boltSize + 2, weight: .regular))
                        .foregroundStyle(ForestPalette.fog)
                    Image(systemName: "bolt.fill")
                        .font(.system(size: boltSize, weight: .regular))
                        .foregroundStyle(.white)
                }
                .frame(width: boltSize + 2, height: boltSize + 2)
                .offset(y: -(boltSize + 2) / 2)
                .accessibilityHidden(true)
            }
        }
        .accessibilityLabel((percentage.map { "\($0)%" } ?? tr("未检测到")) + (isCharging ? " · " + tr("充电中") : ""))
    }
}

struct AccessoryRenameButton: View {
    @EnvironmentObject private var model: LeafModel
    let accessory: AccessoryBattery
    @State private var isPresented = false
    @State private var name = ""
    @FocusState private var isEditing: Bool

    private var valid: Bool {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !value.isEmpty && value.count <= AccessoryNameStore.maximumLength
    }

    var body: some View {
        Button {
            name = model.accessoryName(for: accessory)
            isPresented = true
        } label: {
            Image(systemName: "pencil")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(ForestPalette.secondaryInk)
                .frame(width: 22, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tr("重命名外设"))
        .accessibilityLabel(tr("重命名外设") + ": " + model.accessoryName(for: accessory))
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("外设名称")).font(.system(size: 13, weight: .semibold))
                TextField(tr("外设名称"), text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($isEditing)
                    .onSubmit { save() }
                Text(String(format: tr("识别名称：%@"), accessory.name))
                    .font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                if !valid {
                    Text(tr("请输入 1–40 个字符的名称。"))
                        .font(.system(size: 10)).foregroundStyle(ForestPalette.clay)
                }
                HStack(spacing: 9) {
                    Button(tr("恢复默认")) {
                        model.renameAccessory(accessory, to: nil)
                        isPresented = false
                    }
                    Spacer(minLength: 0)
                    Button(tr("取消")) { isPresented = false }.keyboardShortcut(.cancelAction)
                    Button(tr("保存")) { save() }.keyboardShortcut(.defaultAction).disabled(!valid)
                }
                .controlSize(.small)
            }
            .padding(16)
            .frame(width: 290)
            .foregroundStyle(ForestPalette.ink)
            .onAppear { isEditing = true }
        }
    }

    private func save() {
        guard valid else { return }
        model.renameAccessory(accessory, to: name)
        isPresented = false
    }
}
