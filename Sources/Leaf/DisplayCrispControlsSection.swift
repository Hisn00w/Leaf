import AppKit
import CoreGraphics
import SwiftUI

struct DisplayCrispControlsSection: View {
    let display: DisplayScaleDisplay
    let applyMode: (DisplayScaleMode, DisplayScaleDisplay) -> Void
    let isSwitchingMode: Bool

    @ObservedObject private var control = LeafDisplayControlService.shared
    @ObservedObject private var coreBrightness = LeafCoreBrightnessService.shared
    @ObservedObject private var colorControls = LeafDisplayColorControls.shared
    @ObservedObject private var gamma = LeafGammaService.shared
    @ObservedObject private var systemVolume = SystemVolumeController.shared

    @State private var showImageAdjustment = false

    private var state: LeafDisplayControlService.DisplayControlState {
        control.state(for: display.id)
    }

    private var currentGamma: LeafGammaAdjustment {
        gamma.adjustment(for: display.id)
    }

    private var brightnessModeBadge: String {
        if state.extraBrightnessEnabled && state.brightness > 100 {
            return tr("EDR 增亮")
        }
        if state.usesNativeBrightness {
            return tr("原生亮度")
        }
        if state.usesDDCBrightness {
            return tr("DDC 硬件")
        }
        return tr("软件调暗")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(tr("亮度与色彩控制"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ForestPalette.ink)
                Text(tr("亮度调节、XDR 超高亮度、外接屏 DDC 硬件控制、夜览与画面微调"))
                    .font(.system(size: 11))
                    .foregroundStyle(ForestPalette.secondaryInk)
            }

            SymmetricalCardGridLayout(columnCounts: [2, 1], minColumnWidth: 420, spacing: 12) {
                brightnessAndDDCCard
                colorAndAppearanceCard
            }
        }
        .onAppear { refreshSelectedDisplay() }
        .onChange(of: display.id) { _, _ in refreshSelectedDisplay() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshSelectedDisplay()
        }
    }

    private func refreshSelectedDisplay() {
        control.refresh(displayID: display.id)
        colorControls.refresh(displayID: display.id)
        coreBrightness.refresh()
        systemVolume.refresh()
        gamma.reapplySavedIfNeeded(for: display.id)
    }

    // MARK: - Left Card: Brightness, Extra Brightness (EDR), DDC Volume & Input

    private var brightnessAndDDCCard: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: state.extraBrightnessEnabled && state.brightness > 100 ? "sun.max.trianglebadge.exclamationmark.fill" : "sun.max.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ForestPalette.straw)
                    .frame(width: 36, height: 36)
                    .background(ForestPalette.straw.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("亮度与音量控制"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(ForestPalette.ink)
                    Text(brightnessModeBadge)
                        .font(.system(size: 10.5))
                        .foregroundStyle(ForestPalette.secondaryInk)
                }

                Spacer(minLength: 8)

                Text("\(Int(state.brightness.rounded()))%")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(state.brightness > 100 ? ForestPalette.ember : ForestPalette.ink)
                    .monospacedDigit()
            }

            // Brightness slider
            VStack(alignment: .leading, spacing: 6) {
                Slider(
                    value: Binding(
                        get: { state.brightness },
                        set: { control.setBrightness($0, for: display.id) }
                    ),
                    in: 5...max(100, state.maxBrightness),
                    step: 1
                )
                .tint(state.brightness > 100 ? ForestPalette.ember : ForestPalette.forest)
                .accessibilityLabel(tr("显示亮度"))

                HStack {
                    Text("5%")
                    Spacer()
                    if state.maxBrightness > 100 {
                        Text(tr("100% 标准上限"))
                            .foregroundStyle(ForestPalette.forest)
                        Spacer()
                        Text("\(Int(state.maxBrightness.rounded()))%")
                            .foregroundStyle(ForestPalette.ember)
                    } else {
                        Text("100%")
                    }
                }
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .foregroundStyle(ForestPalette.secondaryInk)
                .monospacedDigit()
            }

            // Extra Brightness (EDR boost) toggle
            if state.extraBrightnessEligible {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("超高亮度（Extra Brightness）"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(ForestPalette.ink)
                        Text(tr("突破 100% SDR 上限，调用 XDR / HDR 亮度余量；功耗更高。"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(ForestPalette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Toggle("", isOn: Binding(
                        get: { state.extraBrightnessEnabled },
                        set: { control.setExtraBrightnessEnabled($0, for: display.id) }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .accessibilityLabel(tr("超高亮度（Extra Brightness）"))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(ForestPalette.forest.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // Volume slider: External DDC monitor volume when supported, otherwise live macOS system volume
            if state.ddcVolumeAvailable {
                Divider().overlay(ForestPalette.border)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(tr("显示器音量（DDC）"), systemImage: state.volume <= 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ForestPalette.ink)
                        Spacer()
                        Text("\(Int(state.volume.rounded()))%")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(ForestPalette.secondaryInk)
                            .monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { state.volume },
                            set: { control.setVolume($0, for: display.id) }
                        ),
                        in: 0...100,
                        step: 1
                    )
                    .tint(ForestPalette.forest)
                    .accessibilityLabel(tr("显示器音量（DDC）"))
                }
            } else if systemVolume.isAvailable {
                Divider().overlay(ForestPalette.border)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Button {
                            systemVolume.toggleMute()
                        } label: {
                            Image(systemName: systemVolume.isMuted || systemVolume.volume <= 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(systemVolume.isMuted ? ForestPalette.clay : ForestPalette.forest)
                                .frame(width: 24, height: 24)
                                .background(ForestPalette.forest.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help(systemVolume.isMuted ? tr("取消静音") : tr("静音"))

                        Text(tr("系统音量"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ForestPalette.ink)
                        if let name = systemVolume.outputDeviceName, !name.isEmpty {
                            Text(name)
                                .font(.system(size: 10.5))
                                .foregroundStyle(ForestPalette.secondaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        Spacer()
                        Text(systemVolume.isMuted ? tr("已静音") : "\(Int(systemVolume.volume.rounded()))%")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(systemVolume.isMuted ? ForestPalette.clay : ForestPalette.secondaryInk)
                            .monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { systemVolume.isMuted ? 0 : systemVolume.volume },
                            set: { systemVolume.setVolume($0) }
                        ),
                        in: 0...100,
                        step: 1
                    )
                    .tint(systemVolume.isMuted ? ForestPalette.clay : ForestPalette.forest)
                    .accessibilityLabel(tr("系统音量"))
                }
            }

            // External DDC Input Source switcher
            if state.ddcInputAvailable {
                Divider().overlay(ForestPalette.border)
                HStack(spacing: 10) {
                    Label(tr("输入源切换（DDC）"), systemImage: "cable.connector")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ForestPalette.ink)
                    Spacer()
                    Menu {
                        ForEach(state.inputOptions, id: \.self) { code in
                            Button {
                                control.switchInput(to: code, for: display.id)
                            } label: {
                                if state.currentInput == code {
                                    Label(LeafDDCInputSource.name(for: code), systemImage: "checkmark")
                                } else {
                                    Text(LeafDDCInputSource.name(for: code))
                                }
                            }
                        }
                        Divider()
                        Button(state.isReadingInputs ? tr("正在读取显示器端口…") : tr("扫描显示器支持的端口")) {
                            control.loadInputCapabilities(for: display.id)
                        }
                        .disabled(state.isReadingInputs)
                    } label: {
                        HStack(spacing: 5) {
                            Text(state.currentInput.map(LeafDDCInputSource.name(for:)) ?? tr("选择输入源"))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9))
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .fixedSize(horizontal: true, vertical: false)
                }
                if let msg = state.inputStatusMessage {
                    Text(msg)
                        .font(.system(size: 10.5))
                        .foregroundStyle(ForestPalette.secondaryInk)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ForestPalette.card, in: shape)
        .overlay(shape.strokeBorder(ForestPalette.border, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.03), radius: 5, x: 0, y: 2)
    }

    // MARK: - Right Card: Night Shift, True Tone, Dark Mode, HDR, Color Mode, Notch, Gamma

    private var colorAndAppearanceCard: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "paintpalette.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ForestPalette.moss)
                    .frame(width: 36, height: 36)
                    .background(ForestPalette.moss.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("色彩与显示开关"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(ForestPalette.ink)
                    Text(tr("系统夜览、原彩、深色模式与单屏色彩调节"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(ForestPalette.secondaryInk)
                }
                Spacer(minLength: 8)
            }

            // System toggles row: Night Shift, True Tone, Dark Mode
            HStack(spacing: 8) {
                if coreBrightness.nightShiftAvailable {
                    quickToggleChip(
                        title: tr("夜览"),
                        symbol: "moon.stars.fill",
                        tint: ForestPalette.ember,
                        isOn: coreBrightness.nightShiftEnabled
                    ) {
                        coreBrightness.setNightShift(!coreBrightness.nightShiftEnabled)
                    }
                }
                if coreBrightness.trueToneAvailable {
                    quickToggleChip(
                        title: tr("原彩"),
                        symbol: "sun.haze.fill",
                        tint: ForestPalette.sky,
                        isOn: coreBrightness.trueToneEnabled
                    ) {
                        coreBrightness.setTrueTone(!coreBrightness.trueToneEnabled)
                    }
                }
                if coreBrightness.darkModeAvailable {
                    quickToggleChip(
                        title: tr("深色模式"),
                        symbol: "circle.lefthalf.filled",
                        tint: ForestPalette.forest,
                        isOn: coreBrightness.darkModeEnabled
                    ) {
                        coreBrightness.setDarkMode(!coreBrightness.darkModeEnabled)
                    }
                }
            }

            // Per-display options: Notch Hiding, HDR, Color Mode
            VStack(alignment: .leading, spacing: 8) {
                if LeafNotchHider.isSupported(for: display) {
                    let hidden = LeafNotchHider.isNotchHidden(for: display)
                    HStack(spacing: 10) {
                        Label(tr("隐藏刘海区域"), systemImage: hidden ? "eye.slash" : "eye")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ForestPalette.ink)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { hidden },
                            set: { hide in
                                if let target = LeafNotchHider.targetMode(for: display, hideNotch: hide) {
                                    applyMode(target, display)
                                }
                            }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .disabled(isSwitchingMode)
                        .accessibilityLabel(tr("隐藏刘海区域"))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(ForestPalette.forest.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if colorControls.supportsHDR(displayID: display.id) {
                    let hdrOn = colorControls.isHDREnabled(displayID: display.id)
                    HStack(spacing: 10) {
                        Label(tr("高动态范围（HDR）"), systemImage: "sparkles.tv")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ForestPalette.ink)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { hdrOn },
                            set: { colorControls.setHDR($0, for: display.id) }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .accessibilityLabel(tr("高动态范围（HDR）"))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(ForestPalette.forest.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if let snapshot = colorControls.colorModes[display.id], snapshot.canSet {
                    HStack(spacing: 10) {
                        Label(tr("色彩模式"), systemImage: "square.stack.3d.down.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ForestPalette.ink)
                        Spacer()
                        Menu {
                            ForEach(snapshot.compatibleModes) { mode in
                                Button {
                                    colorControls.selectColorMode(mode, for: display.id)
                                } label: {
                                    if mode.id == snapshot.current.id {
                                        Label(mode.label, systemImage: "checkmark")
                                    } else {
                                        Text(mode.label)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(snapshot.current.label)
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 9))
                            }
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(colorControls.isSwitchingColorMode)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(ForestPalette.forest.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            Divider().overlay(ForestPalette.border)

            // Image Adjustment (Gamma / Contrast / Gain / Color Temp / Invert)
            DisclosureGroup(isExpanded: $showImageAdjustment) {
                VStack(alignment: .leading, spacing: 10) {
                    gammaSlider(title: tr("对比度"), value: currentGamma.contrast) { val in
                        var next = currentGamma
                        next.contrast = val
                        gamma.set(next, for: display.id)
                    }
                    gammaSlider(title: tr("伽马（Gamma）"), value: currentGamma.gammaVal) { val in
                        var next = currentGamma
                        next.gammaVal = val
                        gamma.set(next, for: display.id)
                    }
                    gammaSlider(title: tr("增益"), value: currentGamma.gain) { val in
                        var next = currentGamma
                        next.gain = val
                        gamma.set(next, for: display.id)
                    }
                    gammaSlider(title: tr("色温（冷 ↔ 暖）"), value: currentGamma.colorTemperature) { val in
                        var next = currentGamma
                        next.colorTemperature = val
                        gamma.set(next, for: display.id)
                    }

                    HStack {
                        Toggle(tr("反转颜色"), isOn: Binding(
                            get: { currentGamma.isInverted },
                            set: { inv in
                                var next = currentGamma
                                next.isInverted = inv
                                gamma.set(next, for: display.id)
                            }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .font(.system(size: 11.5))

                        Spacer()

                        if !currentGamma.isNeutral {
                            Button(tr("重置画面")) {
                                gamma.resetSingleDisplay(display.id)
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(.top, 8)
            } label: {
                HStack(spacing: 8) {
                    Text(tr("画面微调（Gamma / 对比度 / 色温）"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ForestPalette.ink)
                    if !currentGamma.isNeutral {
                        Text(tr("已调整"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(ForestPalette.forest)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(ForestPalette.forest.opacity(0.12), in: Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ForestPalette.card, in: shape)
        .overlay(shape.strokeBorder(ForestPalette.border, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.03), radius: 5, x: 0, y: 2)
    }

    private func quickToggleChip(
        title: String,
        symbol: String,
        tint: Color,
        isOn: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isOn ? tint : ForestPalette.secondaryInk)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isOn ? ForestPalette.ink : ForestPalette.secondaryInk)
                    .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(
                isOn ? tint.opacity(0.15) : ForestPalette.forest.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isOn ? tint.opacity(0.35) : ForestPalette.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func gammaSlider(title: String, value: Double, onChange: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(ForestPalette.secondaryInk)
                Spacer()
                Text(value == 0 ? "0" : String(format: "%+.0f", value))
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(value == 0 ? ForestPalette.secondaryInk : ForestPalette.forest)
                    .monospacedDigit()
            }
            Slider(
                value: Binding(get: { value }, set: { onChange($0) }),
                in: -100...100,
                step: 1
            )
            .tint(ForestPalette.forest)
        }
    }
}
