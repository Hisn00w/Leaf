import AppKit
import SwiftUI

/// Shares enumeration and switching with the main display page; no polling or
/// independent mode cache is needed while the menu panel is closed.
struct MenuDisplayScalingCard: View {
    @StateObject private var controller = DisplayScalingController()
    @State private var selectedDisplayID: UInt32?
    @State private var expanded = false
    @State private var hiDPIOnly = true
    @State private var previewIndex: Double?
    @State private var pendingMode: DisplayScaleMode?

    private var display: DisplayScaleDisplay? {
        controller.displays.first { $0.id == selectedDisplayID } ?? controller.displays.first
    }

    private var modes: [DisplayScaleMode] {
        guard let display else { return [] }
        let available = hiDPIOnly ? display.availableModes.filter(\.isHiDPI) : display.availableModes
        return DisplayScaleModeSelector.resolutionSliderModes(from: available, current: display.currentMode)
    }

    private var currentIndex: Double { Double(modes.firstIndex(where: \.isCurrent) ?? 0) }
    private var preview: DisplayScaleMode? {
        guard !modes.isEmpty else { return nil }
        return modes[min(max(Int((previewIndex ?? currentIndex).rounded()), 0), modes.count - 1)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "display")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("分辨率与 HiDPI 模式"))
                            .font(.system(size: 11, weight: .semibold))
                        Text(display?.name ?? tr("正在读取显示器…"))
                            .font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(display?.currentResolution ?? "—")
                        .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(ForestPalette.ink)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(display?.currentResolution ?? "—")

            if expanded, let display {
                HStack {
                    Menu {
                        ForEach(controller.displays) { item in
                            Button {
                                selectedDisplayID = item.id
                                previewIndex = nil
                                pendingMode = nil
                            } label: {
                                if item.id == display.id {
                                    Label(item.name, systemImage: "checkmark")
                                } else { Text(item.name) }
                            }
                        }
                    } label: { Text(display.name).lineLimit(1) }
                    .menuStyle(.borderlessButton)
                    .accessibilityLabel(tr("显示器"))
                    Spacer(minLength: 8)
                    if !display.isBuiltIn {
                        Toggle("HiDPI", isOn: $hiDPIOnly)
                            .toggleStyle(.switch).controlSize(.mini).fixedSize()
                    }
                }
                .font(.system(size: 11))
                .disabled(controller.isApplying)

                // Built-in panels keep Apple-managed scaling; only the
                // refresh rate is user-switchable there.
                if !display.isBuiltIn {
                    HStack {
                        Text(tr("分辨率"))
                        Spacer()
                        Text(preview?.resolution ?? "—").monospacedDigit()
                        if let preview {
                            Text(preview.isHiDPI ? "HiDPI" : "LoDPI")
                                .foregroundStyle(ForestPalette.secondaryInk)
                        }
                    }
                    .font(.system(size: 11, weight: .medium))

                    Slider(value: Binding(
                        get: { previewIndex ?? currentIndex },
                        set: { previewIndex = $0 }
                    ), in: 0...Double(max(1, modes.count - 1)), step: 1) { editing in
                        guard !editing else { return }
                        if let target = preview, !target.isCurrent { pendingMode = target }
                        previewIndex = nil
                    }
                    .tint(ForestPalette.forest)
                    .disabled(modes.count < 2 || controller.isApplying || controller.isRefreshing)
                    .accessibilityLabel(tr("分辨率"))
                    .accessibilityValue(preview?.resolution ?? "—")
                    .accessibilityHint(tr("拖动滑块预览分辨率，松开后确认切换。"))

                    if modes.isEmpty {
                        Text(tr("没有 HiDPI 模式")).font(.system(size: 10))
                            .foregroundStyle(ForestPalette.secondaryInk)
                    }
                }
                HStack {
                    Text(LanguageStore.shared.text(.displayRefreshRate))
                    Spacer()
                    let rates = DisplayScaleModeSelector.refreshModes(from: display.availableModes, current: display.currentMode)
                    if rates.count > 1 {
                        Menu {
                            ForEach(rates) { mode in
                                Button(mode.refreshLabel ?? tr("可变")) { pendingMode = mode }
                                    .disabled(mode.isCurrent)
                            }
                        } label: { Text(display.currentMode?.refreshLabel ?? tr("可变")) }
                        .menuStyle(.borderlessButton).fixedSize()
                        .disabled(controller.isApplying)
                        .accessibilityLabel(LanguageStore.shared.text(.displayRefreshRate))
                    } else { Text(display.currentMode?.refreshLabel ?? tr("可变")) }
                }
                .font(.system(size: 11))
            }
            if controller.isApplying {
                ProgressView().controlSize(.mini)
            } else if let status = controller.statusMessage {
                Text(status).font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk)
            }
        }
        .padding(10)
        .modifier(MenuCardSurface())
        .onAppear { controller.refresh() }
        .onChange(of: hiDPIOnly) { _, _ in previewIndex = nil }
        .onChange(of: display?.id) { _, _ in previewIndex = nil; pendingMode = nil }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            previewIndex = nil
            controller.scheduleRefresh()
        }
        .confirmationDialog(tr("切换显示模式？"), isPresented: Binding(
            get: { pendingMode != nil },
            set: { if !$0 { pendingMode = nil } }
        ), titleVisibility: .visible) {
            Button(tr("切换模式")) {
                guard let mode = pendingMode, let display else { return }
                pendingMode = nil
                controller.setMode(mode, on: display)
            }
            Button(tr("取消"), role: .cancel) { pendingMode = nil }
        } message: {
            if let mode = pendingMode, let display {
                Text("\(display.name) · \(mode.resolution) · \(mode.isHiDPI ? "HiDPI" : "LoDPI")\n" + tr("屏幕会短暂刷新；如果文字大小不合适，可再选一个模式。"))
            }
        }
    }
}
