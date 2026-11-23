import AppKit
import SwiftUI

/// Uses the matching Apple charger artwork when the system identifies a
/// supported Apple wattage class; otherwise keeps a clear generic illustration.
struct AdapterArtwork: View {
    let identity: AdapterIdentity
    var image: NSImage?

    private var resolvedImage: NSImage? {
        if let image { return image }
        guard let watts = AdapterDetector.appleWattageClass(identity) else { return nil }
        let fileName = "apple-\(watts)w"
        guard let url = Bundle.main.url(forResource: fileName, withExtension: "png", subdirectory: "Adapters") else { return nil }
        return ThumbnailImageCache.image(at: url)
    }

    private var brickScale: CGFloat {
        guard let watts = identity.ratedWatts else { return 0.82 }
        let clamped = min(max(Double(watts), 20), 140)
        let fraction = (clamped - 20) / 120
        return 0.76 + CGFloat(fraction) * 0.34
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                if let resolvedImage {
                    Image(nsImage: resolvedImage)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: side, height: side)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: side * 0.16, style: .continuous))
                } else {
                    drawnBrick(in: side)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }

    private func drawnBrick(in side: CGFloat) -> some View {
        let width = side * 0.52 * brickScale
        let height = side * 0.60 * brickScale
        let corner = side * 0.10 * brickScale
        let tint = identity.vendorName == nil ? ForestPalette.forest : ForestPalette.moss

        return ZStack {
            // soft ground shadow
            Ellipse()
                .fill(ForestPalette.forest.opacity(0.16))
                .frame(width: width * 1.05, height: side * 0.10)
                .blur(radius: side * 0.02)
                .offset(y: height * 0.56)

            // prongs behind the body
            HStack(spacing: width * 0.26) {
                prong(side: side)
                prong(side: side)
            }
            .offset(y: -height * 0.56)

            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(0.92), tint.opacity(0.62)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .stroke(.white.opacity(0.22), lineWidth: 1)
                }
                .frame(width: width, height: height)

            VStack(spacing: height * 0.10) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: side * 0.13 * brickScale, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Text(identity.ratedWatts.map { "\($0)W" } ?? "USB-C")
                    .font(.system(size: side * 0.10 * brickScale, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.95))
                    .monospacedDigit()
            }

            // USB-C port at the bottom edge
            Capsule()
                .fill(ForestPalette.forest.opacity(0.55))
                .frame(width: width * 0.34, height: height * 0.055)
                .offset(y: height * 0.44)
        }
    }

    private func prong(side: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: side * 0.012, style: .continuous)
            .fill(ForestPalette.secondaryInk.opacity(0.55))
            .frame(width: side * 0.05, height: side * 0.13)
    }
}

struct AdapterChargerCard: View {
    let identity: AdapterIdentity
    let session: SessionEnergy
    /// When embedded inside another card, the charger drops its own surface so
    /// the two read as one block instead of a card inside a card.
    var embedded = false
    @ObservedObject private var store = AdapterProfileStore.shared
    @State private var showsEditor = false

    private var override: AdapterOverride? {
        store.override(for: identity.identityKey)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: embedded ? 9 : 12) {
            HStack(spacing: embedded ? 11 : 14) {
                AdapterArtwork(identity: identity, image: store.image(for: identity.identityKey))
                    .frame(width: embedded ? 62 : 86, height: embedded ? 62 : 86)
                    .background(ForestPalette.forest.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("充电头档案"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(ForestPalette.secondaryInk)
                    Text(AdapterDisplay.title(identity: identity, override: override))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(ForestPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    let subtitle = AdapterDisplay.subtitle(identity: identity, override: override)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(ForestPalette.secondaryInk)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let protocols = AdapterDisplay.protocols(identity: identity, override: override) {
                        Text(protocols)
                            .font(.system(size: 9))
                            .foregroundStyle(ForestPalette.secondaryInk)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 6) {
                    Button { showsEditor = true } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ForestPalette.forest)
                            .frame(width: 26, height: 26)
                            .background(ForestPalette.forest.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .help(tr("编辑充电头名称与图片"))
                    .accessibilityLabel(tr("编辑充电头名称与图片"))
                }
            }

            if !identity.isConnected {
                Label(tr("未连接电源适配器。接上后这里会显示识别到的充电头。"), systemImage: "powerplug")
                    .font(.system(size: 10))
                    .foregroundStyle(ForestPalette.secondaryInk)
            } else {
                Divider().overlay(ForestPalette.border)
                HStack(spacing: 10) {
                    AdapterFact(title: tr("本次接电"), value: session.durationText ?? tr("刚刚接入"))
                    AdapterFact(title: tr("累计输入"), value: session.wattHoursText ?? "—")
                    AdapterFact(title: tr("平均功率"), value: session.averageWattsText ?? "—")
                }
                Text(tr("识别信息来自系统电源协商结果；第三方充电头通常只上报厂商与产品编号，可手动命名并配图。"))
                    .font(.system(size: 9))
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(embedded ? 10 : 14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .modifier(GlassCardSurface(cornerRadius: embedded ? 12 : 14, tint: ForestPalette.moss, usesGlass: false))
        .sheet(isPresented: $showsEditor) {
            AdapterEditorSheet(identity: identity)
        }
    }
}

private struct AdapterFact: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 8, weight: .medium)).foregroundStyle(ForestPalette.secondaryInk).lineLimit(1)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(ForestPalette.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AdapterEditorSheet: View {
    let identity: AdapterIdentity
    @ObservedObject private var store = AdapterProfileStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var model = ""
    @State private var protocols = ""
    @State private var pickedImage: NSImage?
    @State private var didLoad = false
    @State private var imageMessage: String?

    private var key: String { identity.identityKey }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AdapterArtwork(identity: identity, image: pickedImage ?? store.image(for: key))
                    .frame(width: 64, height: 64)
                    .background(ForestPalette.forest.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("编辑充电头")).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(ForestPalette.ink)
                    Text(AdapterDisplay.subtitle(identity: identity, override: nil))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(ForestPalette.secondaryInk)
                        .lineLimit(1)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 10) {
                LabeledField(title: tr("显示名称"), placeholder: tr("例如 桌面 100 W 充电头"), text: $name)
                LabeledField(title: tr("型号"), placeholder: tr("例如 A2518"), text: $model)
                LabeledField(title: tr("协议"), placeholder: tr("例如 PD · PPS"), text: $protocols)
            }

            HStack(spacing: 10) {
                Button(tr("选择图片")) { pickImage() }
                if pickedImage != nil || store.hasImage(for: key) {
                    Button(tr("清除图片")) {
                        pickedImage = nil
                        removeImage()
                    }
                }
                Spacer()
                if let imageMessage {
                    Text(imageMessage).font(.system(size: 9)).foregroundStyle(ForestPalette.clay)
                }
            }

            Text(tr("名称、型号与图片只保存在本机，用于这台 Mac 上识别这个充电头。"))
                .font(.system(size: 9))
                .foregroundStyle(ForestPalette.secondaryInk)

            HStack {
                Button(tr("恢复自动识别")) {
                    store.removeOverride(key: key)
                    dismiss()
                }
                .disabled(store.override(for: key) == nil && !store.hasImage(for: key))
                Spacer()
                Button(tr("取消")) { dismiss() }
                Button(tr("保存")) { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 420)
        .background(ForestPalette.window)
        .onAppear(perform: load)
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        let existing = store.override(for: key)
        name = existing?.name ?? ""
        model = existing?.model ?? ""
        protocols = existing?.protocols ?? ""
    }

    private func save() {
        store.save(
            AdapterOverride(name: name, model: model, protocols: protocols),
            key: key,
            image: pickedImage
        )
        dismiss()
    }

    private func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let image = NSImage(contentsOf: url) else {
            imageMessage = tr("无法读取这张图片。")
            return
        }
        pickedImage = image
        imageMessage = nil
    }

    private func removeImage() {
        pickedImage = nil
        store.save(AdapterOverride(name: name, model: model, protocols: protocols), key: key, image: nil)
        store.removeImage(key: key)
        imageMessage = tr("已清除自定义图片。")
    }
}

private struct LabeledField: View {
    let title: String
    let placeholder: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 9, weight: .medium)).foregroundStyle(ForestPalette.secondaryInk)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(ForestPalette.fog.opacity(0.86), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(ForestPalette.forest.opacity(0.22), lineWidth: 1))
        }
    }
}
