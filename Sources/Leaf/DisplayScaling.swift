import AppKit
import Combine
import CoreGraphics
import Foundation
import SwiftUI

struct DisplayScaleMode: Identifiable, Hashable, Sendable {
    let number: Int
    let width: Int
    let height: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let isHiDPI: Bool
    let refreshLabel: String?
    let isCurrent: Bool
    let isNative: Bool
    var isDefault = false
    var scaledModeNumber: Int32? = nil

    var id: String { "\(number)-\(width)x\(height)-\(pixelWidth)x\(pixelHeight)-\(refreshLabel ?? "variable")" }
    var resolution: String { "\(width) × \(height)" }
}

struct DisplayScaleDisplay: Identifiable, Sendable {
    let id: UInt32
    let name: String
    let isBuiltIn: Bool
    let externalIndex: Int?
    let currentResolution: String?
    let isHiDPI: Bool?
    let modes: [DisplayScaleMode]
    let availableModes: [DisplayScaleMode]
    var isMain = false
    var isMirror = false

    var currentMode: DisplayScaleMode? {
        availableModes.first(where: \.isCurrent) ?? modes.first(where: \.isCurrent)
    }

    var canToggleHiDPIAtCurrentResolution: Bool {
        guard let currentMode else { return false }
        return availableModes.contains {
            $0.width == currentMode.width && $0.height == currentMode.height && $0.isHiDPI != currentMode.isHiDPI
        }
    }
}

enum DisplayScaleModeSelector {
    private struct Resolution: Hashable {
        let width: Int
        let height: Int
    }

    /// Returns one mode per logical resolution, preferring the current rendering
    /// style and refresh rate. The slider stays useful when a display exposes
    /// only one rendering style for some resolutions.
    static func resolutionSliderModes(from modes: [DisplayScaleMode], current: DisplayScaleMode?) -> [DisplayScaleMode] {
        Dictionary(grouping: modes) { Resolution(width: $0.width, height: $0.height) }
            .values
            .compactMap { variants in
                let renderingMatches = variants.filter { $0.isHiDPI == current?.isHiDPI }
                let hiDPIFallback = variants.filter(\.isHiDPI)
                let candidates = renderingMatches.isEmpty
                    ? (hiDPIFallback.isEmpty ? variants : hiDPIFallback)
                    : renderingMatches
                return candidates.first(where: \.isCurrent)
                    ?? candidates.first(where: { $0.refreshLabel == current?.refreshLabel })
                    ?? candidates.max { refreshPriority($0) < refreshPriority($1) }
            }
            .sorted {
                let leftArea = $0.width * $0.height
                let rightArea = $1.width * $1.height
                if leftArea != rightArea { return leftArea < rightArea }
                if $0.width != $1.width { return $0.width < $1.width }
                return $0.height < $1.height
            }
    }

    static func refreshModes(from modes: [DisplayScaleMode], current: DisplayScaleMode?) -> [DisplayScaleMode] {
        guard let current else { return [] }
        let matching = modes.filter {
            $0.width == current.width && $0.height == current.height && $0.isHiDPI == current.isHiDPI
        }
        return Dictionary(grouping: matching) { $0.refreshLabel ?? "" }
            .values
            .compactMap { candidates in candidates.first(where: \.isCurrent) ?? candidates.first }
            .sorted { refreshPriority($0) < refreshPriority($1) }
    }

    private static func refreshPriority(_ mode: DisplayScaleMode) -> Double {
        Double(mode.refreshLabel?.replacingOccurrences(of: " Hz", with: "") ?? "0") ?? 0
    }
}

@MainActor
final class DisplayScalingController: ObservableObject {
    @Published private(set) var displays: [DisplayScaleDisplay] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var isApplying = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var refreshFailed = false

    private var refreshID = UUID()
    private var scheduledRefreshTask: Task<Void, Never>?

    func refresh() {
        guard !isRefreshing, !isApplying else { return }
        isRefreshing = true
        statusMessage = nil
        refreshFailed = false
        let requestID = UUID()
        refreshID = requestID
        let references = NativeDisplayBridge.displayReferences(screens: NSScreen.screens)

        Task {
            let result = await Task.detached(priority: .utility) {
                NativeDisplayBridge.readDisplays(references)
            }.value
            guard refreshID == requestID else { return }
            displays = result
            isRefreshing = false
            if !result.isEmpty && result.allSatisfy({ $0.modes.isEmpty }) {
                refreshFailed = true
                statusMessage = tr("macOS 暂时没有提供可切换的显示模式。")
            }
        }
    }

    func scheduleRefresh() {
        scheduledRefreshTask?.cancel()
        scheduledRefreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    func setMainDisplay(_ display: DisplayScaleDisplay) {
        guard !isApplying, !isRefreshing, !display.isMain, !display.isMirror else { return }
        isApplying = true
        statusMessage = nil
        Task {
            let success = await Task.detached(priority: .userInitiated) {
                MainDisplayConfiguration.apply(mainID: display.id)
            }.value
            isApplying = false
            refreshFailed = !success
            statusMessage = tr(success ? "已切换主显示器。" : "macOS 无法切换主显示器。")
            scheduleRefresh()
        }
    }

    func setHiDPI(_ enabled: Bool, on display: DisplayScaleDisplay) {
        guard !isApplying, display.canToggleHiDPIAtCurrentResolution else { return }
        guard let current = display.currentMode,
              let target = display.modes.first(where: {
                  $0.width == current.width && $0.height == current.height && $0.isHiDPI == enabled
              }) else { return }
        setMode(target, on: display, successMessage: enabled ? tr("已启用 HiDPI。") : tr("已关闭 HiDPI。"))
    }

    func setMode(_ mode: DisplayScaleMode, on display: DisplayScaleDisplay) {
        setMode(mode, on: display, successMessage: tr("显示模式已切换。"))
    }

    private func setMode(_ mode: DisplayScaleMode, on display: DisplayScaleDisplay, successMessage: String) {
        guard !isApplying else { return }
        isApplying = true
        statusMessage = nil
        Task {
            let succeeded = await Task.detached(priority: .utility) {
                NativeDisplayBridge.setMode(mode, displayID: display.id)
            }.value
            isApplying = false
            statusMessage = succeeded
                ? successMessage
                : tr("macOS 无法切换到此显示模式。")
            try? await Task.sleep(nanoseconds: 700_000_000)
            scheduleRefresh()
        }
    }
}

private struct DisplayReference: Sendable {
    let id: UInt32
    let name: String
    let isBuiltIn: Bool
    let externalIndex: Int?
}

private enum NativeDisplayBridge {
    static func displayReferences(screens: [NSScreen]) -> [DisplayReference] {
        var externalIndex = 0
        return screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let displayID = number.uint32Value
            let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0
            if !isBuiltIn { externalIndex += 1 }
            return DisplayReference(
                id: displayID,
                name: screen.localizedName,
                isBuiltIn: isBuiltIn,
                externalIndex: isBuiltIn ? nil : externalIndex
            )
        }
    }

    static func readDisplays(_ references: [DisplayReference]) -> [DisplayScaleDisplay] {
        references.map(readDisplay)
    }

    static func readDisplay(_ reference: DisplayReference) -> DisplayScaleDisplay {
        let displayID = CGDirectDisplayID(reference.id)
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let rawModes = (CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode]) ?? []
        let current = CGDisplayCopyDisplayMode(displayID)
        var modes = rawModes.compactMap { makeMode($0, displayID: displayID, current: current) }
        if let current, !modes.contains(where: \.isCurrent),
           let mode = makeMode(current, displayID: displayID, current: current) {
            modes.append(mode)
        }
        // Public Core Graphics enumeration can omit scaled modes after switching
        // to a lower resolution. Enumerate WindowServer's scaled catalog too.
        let scaled = NativeScaledDisplayModes.read(displayID: displayID)
        for mode in scaled where !modes.contains(where: {
            $0.width == mode.width && $0.height == mode.height
                && $0.pixelWidth == mode.pixelWidth && $0.pixelHeight == mode.pixelHeight
                && $0.refreshLabel == mode.refreshLabel
        }) {
            modes.append(mode)
        }
        let preferred = preferredModes(from: modes)
        let currentMode = preferred.first(where: \.isCurrent)
        return DisplayScaleDisplay(
            id: reference.id,
            name: reference.name,
            isBuiltIn: reference.isBuiltIn,
            externalIndex: reference.externalIndex,
            currentResolution: currentMode?.resolution,
            isHiDPI: currentMode?.isHiDPI,
            modes: preferred,
            availableModes: modes,
            isMain: CGMainDisplayID() == reference.id,
            isMirror: CGDisplayMirrorsDisplay(reference.id) != kCGNullDirectDisplay
        )
    }

    static func setMode(_ target: DisplayScaleMode, displayID: UInt32) -> Bool {
        let display = CGDirectDisplayID(displayID)
        if target.scaledModeNumber != nil {
            return NativeScaledDisplayModes.set(target, displayID: display)
        }
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let rawModes = (CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode]) ?? []
        guard let mode = rawModes.first(where: { raw in
            guard let candidate = makeMode(raw, displayID: display, current: nil) else { return false }
            return candidate.number == target.number
                && candidate.width == target.width && candidate.height == target.height
                && candidate.pixelWidth == target.pixelWidth && candidate.pixelHeight == target.pixelHeight
                && candidate.refreshLabel == target.refreshLabel
        }) else { return false }

        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else { return false }
        guard CGConfigureDisplayWithDisplayMode(configuration, display, mode, nil) == .success else {
            CGCancelDisplayConfiguration(configuration)
            return false
        }
        return CGCompleteDisplayConfiguration(configuration, .permanently) == .success
    }

    private static func makeMode(_ mode: CGDisplayMode, displayID: CGDirectDisplayID, current: CGDisplayMode?) -> DisplayScaleMode? {
        guard mode.isUsableForDesktopGUI() else { return nil }
        let width = Int(mode.width)
        let height = Int(mode.height)
        let pixelWidth = Int(mode.pixelWidth)
        let pixelHeight = Int(mode.pixelHeight)
        guard width > 0, height > 0, pixelWidth > 0, pixelHeight > 0 else { return nil }
        let refreshRate = mode.refreshRate
        let refreshLabel: String? = refreshRate > 1
            ? String(format: refreshRate.rounded() == refreshRate ? "%.0f Hz" : "%.1f Hz", refreshRate)
            : nil
        let isCurrent = current.map { modesMatch(mode, $0) } ?? false
        return DisplayScaleMode(
            number: Int(mode.ioDisplayModeID),
            width: width,
            height: height,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            isHiDPI: pixelWidth > width || pixelHeight > height,
            refreshLabel: refreshLabel,
            isCurrent: isCurrent,
            isNative: mode.ioFlags & 0x02000000 != 0 && width == pixelWidth && height == pixelHeight,
            isDefault: mode.ioFlags & 0x00000004 != 0
        )
    }

    private static func modesMatch(_ lhs: CGDisplayMode, _ rhs: CGDisplayMode) -> Bool {
        lhs.ioDisplayModeID == rhs.ioDisplayModeID
            && lhs.width == rhs.width
            && lhs.height == rhs.height
            && lhs.pixelWidth == rhs.pixelWidth
            && lhs.pixelHeight == rhs.pixelHeight
            && abs(lhs.refreshRate - rhs.refreshRate) < 0.1
    }

    /// Core Graphics may expose several refresh timings for one scale. Keep
    /// one per logical size and HiDPI state, preferring the active timing.
    private static func preferredModes(from modes: [DisplayScaleMode]) -> [DisplayScaleMode] {
        struct Key: Hashable { let width: Int; let height: Int; let isHiDPI: Bool }
        return Dictionary(grouping: modes) { Key(width: $0.width, height: $0.height, isHiDPI: $0.isHiDPI) }
            .values
            .compactMap { candidates in candidates.first(where: \.isCurrent) ?? candidates.max { refreshPriority($0) < refreshPriority($1) } }
            .sorted {
                let leftArea = $0.width * $0.height
                let rightArea = $1.width * $1.height
                if leftArea != rightArea { return leftArea > rightArea }
                if $0.isHiDPI != $1.isHiDPI { return $0.isHiDPI && !$1.isHiDPI }
                return $0.number < $1.number
            }
    }

    private static func refreshPriority(_ mode: DisplayScaleMode) -> Double {
        Double(mode.refreshLabel?.replacingOccurrences(of: " Hz", with: "") ?? "0") ?? 0
    }
}

struct DisplayPage: View {
    @StateObject private var controller = DisplayScalingController()
    @EnvironmentObject private var awake: KeepAwakeController
    @EnvironmentObject private var screenCleaning: ScreenCleaningController
    @EnvironmentObject private var screenUtility: ScreenUtilityController
    @AppStorage("leaf.awakeMode") private var awakeMode = AwakeMode.display.rawValue
    @State private var selectedDisplayID: UInt32?
    @State private var showsOnlyHiDPI = true
    @State private var pendingMode: DisplayScaleMode?
    @State private var pendingHiDPI: Bool?
    @State private var resolutionSliderIndex: Double?


    private var selectedDisplay: DisplayScaleDisplay? {
        controller.displays.first { $0.id == selectedDisplayID } ?? controller.displays.first
    }

    private var filteredModes: [DisplayScaleMode] {
        guard let selectedDisplay else { return [] }
        return selectedDisplay.modes.filter { !showsOnlyHiDPI || $0.isHiDPI }
    }

    private var resolutionSliderModes: [DisplayScaleMode] {
        guard let display = selectedDisplay else { return [] }
        if showsOnlyHiDPI {
            return display.modes.filter(\.isHiDPI).sorted {
                let leftArea = $0.width * $0.height
                let rightArea = $1.width * $1.height
                if leftArea != rightArea { return leftArea < rightArea }
                return $0.number < $1.number
            }
        }
        return DisplayScaleModeSelector.resolutionSliderModes(from: display.modes, current: display.currentMode)
    }

    private var resolutionSliderCurrentIndex: Double {
        Double(resolutionSliderModes.firstIndex(where: \.isCurrent) ?? 0)
    }

    private var resolutionSliderSelectedMode: DisplayScaleMode? {
        let modes = resolutionSliderModes
        guard !modes.isEmpty else { return nil }
        let index = Int((resolutionSliderIndex ?? resolutionSliderCurrentIndex).rounded())
        return modes[min(max(index, 0), modes.count - 1)]
    }

    private var isDisplayAwakeActive: Bool {
        awake.isActive && awake.mode == .display
    }

    private var isClamshellKeepAwakeActive: Bool {
        awake.isActive && awake.mode == .system
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            pageHeader

            if controller.displays.count > 1 {
                displayPicker
            }

            if let statusMessage = controller.statusMessage {
                statusNotice(statusMessage)
            }

            if let display = selectedDisplay {
                currentDisplayCard(display)
            } else if controller.isRefreshing {
                EmptyStateCard(
                    title: tr("正在读取显示器…"),
                    detail: tr("只读取当前模式和可用分辨率。"),
                    symbol: "display"
                )
            } else {
                EmptyStateCard(
                    title: tr("没有检测到显示器"),
                    detail: tr("Leaf 会读取当前连接的内建与外接显示器，并显示 macOS 提供的分辨率。"),
                    symbol: "display"
                )
            }
            screenToolsSection
        }
        .onAppear { controller.refresh() }
        .onChange(of: selectedDisplay?.currentMode?.id) { _, _ in
            resolutionSliderIndex = nil
            if selectedDisplay?.isHiDPI == false { showsOnlyHiDPI = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            controller.scheduleRefresh()
        }
        .confirmationDialog(tr("切换显示模式？"), isPresented: Binding(
            get: { pendingMode != nil },
            set: { if !$0 { pendingMode = nil } }
        ), titleVisibility: .visible) {
            Button(tr("切换模式")) {
                guard let mode = pendingMode, let display = selectedDisplay else { return }
                pendingMode = nil
                controller.setMode(mode, on: display)
            }
            Button(tr("取消"), role: .cancel) { pendingMode = nil }
        } message: {
            if let mode = pendingMode, let display = selectedDisplay {
                Text("\(displayName(display)) · \(mode.resolution) · \(mode.isHiDPI ? "HiDPI" : "LoDPI")\(mode.refreshLabel.map { " · \($0)" } ?? "")\n" + tr("屏幕会短暂刷新；如果文字大小不合适，可再选一个模式。"))
            }
        }
        .confirmationDialog(pendingHiDPI == true ? tr("启用 HiDPI？") : tr("关闭 HiDPI？"), isPresented: Binding(
            get: { pendingHiDPI != nil },
            set: { if !$0 { pendingHiDPI = nil } }
        ), titleVisibility: .visible) {
            Button(tr("确认切换")) {
                guard let enabled = pendingHiDPI, let display = selectedDisplay else { return }
                pendingHiDPI = nil
                controller.setHiDPI(enabled, on: display)
            }
            Button(tr("取消"), role: .cancel) { pendingHiDPI = nil }
        } message: {
            Text(tr("HiDPI 切换会改变当前显示模式，屏幕可能短暂闪烁。"))
        }
    }

    private var pageHeader: some View {
        HStack(alignment: .center, spacing: 18) {
            Image(systemName: "display.2")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(ForestPalette.forest)
                .frame(width: 48, height: 48)
                .background(ForestPalette.forest.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(tr("显示与屏幕工具"))
                    .font(.system(size: 23, weight: .semibold, design: .rounded))
                    .foregroundStyle(ForestPalette.ink)
                Text(tr("管理内建与外接显示器的分辨率，并检查屏幕与保持任务运行。"))
                    .font(.system(size: 12))
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            HStack(spacing: 9) {
                if controller.isRefreshing || controller.isApplying {
                    ProgressView().controlSize(.small)
                }
                Button { controller.refresh() } label: {
                    Label(tr("刷新显示器"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(controller.isRefreshing || controller.isApplying)
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .contain)
    }

    private var screenToolsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(tr("屏幕工具")).font(.system(size: 16, weight: .semibold)).foregroundStyle(ForestPalette.ink)
                Text(tr("屏幕常亮、合盖任务保持、坏点刷新与颜色检查")).font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
                screenToolCard(
                    title: tr("屏幕常亮"),
                    detail: isDisplayAwakeActive ? (awake.deadline.map { tr("保持到") + " " + $0.formatted(date: .omitted, time: .shortened) } ?? tr("保持常亮中，直到手动停止")) : tr("临时阻止显示器与系统进入睡眠。"),
                    symbol: "sun.max.fill",
                    tint: ForestPalette.straw,
                    active: isDisplayAwakeActive
                ) {
                    Menu {
                        ForEach([15, 30, 60, 120], id: \.self) { minutes in
                            Button(String(format: tr("%d 分钟"), minutes)) {
                                awake.start(duration: Double(minutes * 60), mode: AwakeMode(rawValue: awakeMode) ?? .display)
                            }
                        }
                        Button(tr("一直保持")) { awake.start(duration: nil, mode: AwakeMode(rawValue: awakeMode) ?? .display) }
                        if awake.isActive {
                            Divider()
                            Button(tr("停止常亮"), role: .destructive) { awake.stop() }
                        }
                    } label: {
                        Label(isDisplayAwakeActive ? tr("调整时长") : tr("开启常亮"), systemImage: "sun.max")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }

                screenToolCard(
                    title: tr("屏幕刷新"),
                    detail: tr("缓慢循环纯色，尝试唤醒卡住的像素；无法修复物理坏点。"),
                    symbol: "sparkles.rectangle.stack",
                    tint: ForestPalette.moss,
                    active: screenUtility.isPixelRefreshActive
                ) {
                    Button(screenUtility.isPixelRefreshActive ? tr("停止刷新") : tr("开始刷新"), systemImage: screenUtility.isPixelRefreshActive ? "stop.fill" : "play.fill") {
                        if screenUtility.isPixelRefreshActive { screenUtility.stop() } else { screenUtility.startPixelRefresh() }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(awake.isActive || screenCleaning.isActive || screenUtility.isInspectionActive)
                }

                screenToolCard(
                    title: tr("屏幕检查"),
                    detail: tr("逐屏显示纯色，检查坏点、色斑和亮度不均。"),
                    symbol: "viewfinder", tint: ForestPalette.clay,
                    active: screenUtility.isInspectionActive
                ) {
                    Button(screenUtility.isInspectionActive ? tr("退出检查") : tr("开始检查"), systemImage: screenUtility.isInspectionActive ? "xmark" : "display") {
                        if screenUtility.isInspectionActive { screenUtility.stop() } else { screenUtility.startInspection() }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(awake.isActive || screenCleaning.isActive || screenUtility.isPixelRefreshActive)
                }

                screenToolCard(
                    title: tr("合盖常亮"),
                    detail: isClamshellKeepAwakeActive
                        ? tr("任务常亮已开启，直到手动停止。")
                        : tr("避免合盖锁屏导致 Codex 等 AI 工具停止任务。"),
                    symbol: "laptopcomputer",
                    tint: ForestPalette.forest,
                    active: isClamshellKeepAwakeActive
                ) {
                    Button(isClamshellKeepAwakeActive ? tr("停止合盖常亮") : tr("开启合盖常亮"), systemImage: isClamshellKeepAwakeActive ? "stop.fill" : "laptopcomputer") {
                        if isClamshellKeepAwakeActive {
                            awake.stop()
                        } else {
                            awake.start(duration: nil, mode: .system)
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(screenCleaning.isActive || screenUtility.mode != nil)
                }
            }
        }
    }

    private func screenToolCard<Action: View>(
        title: String,
        detail: String,
        symbol: String,
        tint: Color,
        active: Bool,
        @ViewBuilder action: () -> Action
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(ForestPalette.ink)
                    if active {
                        Label(tr("正在运行"), systemImage: "circle.fill")
                            .font(.system(size: 9, weight: .medium))
                            .labelStyle(.titleAndIcon)
                            .foregroundStyle(ForestPalette.forest)
                            .imageScale(.small)
                    }
                }
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 8)
            action()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
        .background(active ? ForestPalette.forest.opacity(0.045) : ForestPalette.card, in: shape)
        .overlay(shape.strokeBorder(active ? tint.opacity(0.25) : ForestPalette.border, lineWidth: 1))
    }

    private var displayPicker: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
            ForEach(controller.displays) { display in
                let selected = selectedDisplay?.id == display.id
                Button { displaySelection.wrappedValue = display.id } label: {
                    HStack(spacing: 12) {
                        Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                            .font(.system(size: 21)).foregroundStyle(ForestPalette.forest)
                            .frame(width: 40, height: 40)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(displayName(display)).font(.system(size: 13, weight: .semibold))
                                if display.isMain {
                                    Text(tr("主显示器")).font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(ForestPalette.forest)
                                }
                            }
                            Text(display.currentResolution ?? tr("未知分辨率"))
                                .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? ForestPalette.forest : ForestPalette.secondaryInk)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(ForestPalette.ink)
                    .padding(14).frame(maxWidth: .infinity, minHeight: 70)
                    .background(selected ? ForestPalette.forest.opacity(0.12) : ForestPalette.card,
                                in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(selected ? ForestPalette.forest.opacity(0.55) : ForestPalette.border, lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
                .disabled(controller.isApplying)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var displaySelection: Binding<UInt32> {
        Binding(
            get: { selectedDisplayID ?? selectedDisplay?.id ?? 0 },
            set: {
                selectedDisplayID = $0
                pendingMode = nil
                pendingHiDPI = nil
                resolutionSliderIndex = nil
            }
        )
    }

    private func currentDisplayCard(_ display: DisplayScaleDisplay) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 28) {
                    displayIllustration(display).frame(width: 220)
                    displaySummary(display).frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(alignment: .leading, spacing: 18) {
                    displaySummary(display)
                }
            }
            Divider().overlay(ForestPalette.border)
            modeSection(display)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    Text(tr("在同一分辨率下切换 Retina 与标准渲染。"))
                        .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
                    Spacer(minLength: 8)
                    renderModeChoices(display)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("在同一分辨率下切换 Retina 与标准渲染。"))
                        .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
                    renderModeChoices(display)
                }
            }
            if !display.canToggleHiDPIAtCurrentResolution {
                Text(tr("当前分辨率没有成对的 HiDPI / LoDPI 模式，请选择其他分辨率。"))
                    .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            }
        }
        .padding(24)
        .modifier(GlassCardSurface(cornerRadius: 24, tint: ForestPalette.forest))
    }

    private func displayIllustration(_ display: DisplayScaleDisplay) -> some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [ForestPalette.forest.opacity(0.20), ForestPalette.moss.opacity(0.06)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 12).strokeBorder(ForestPalette.forest.opacity(0.4), lineWidth: 2)
                VStack(spacing: 10) {
                    Image(systemName: "leaf.fill").font(.system(size: 27)).foregroundStyle(ForestPalette.forest)
                    Text(display.currentResolution ?? "—")
                        .font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(ForestPalette.ink)
                }
            }
            .frame(height: 128)
            Rectangle().fill(ForestPalette.forest.opacity(0.35)).frame(width: 28, height: 12)
            Capsule().fill(ForestPalette.forest.opacity(0.35)).frame(width: 74, height: 4)
        }
        .accessibilityHidden(true)
    }

    private func displaySummary(_ display: DisplayScaleDisplay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Label(displayName(display), systemImage: display.isBuiltIn ? "laptopcomputer" : "display")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(ForestPalette.secondaryInk)
                Spacer(minLength: 0)
                if display.isMain {
                    Label(tr("主显示器"), systemImage: "menubar.rectangle")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(ForestPalette.forest)
                } else {
                    Button(tr("设为主显示器")) { controller.setMainDisplay(display) }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(display.isMirror || controller.isApplying || controller.isRefreshing)
                }
            }
            Text(display.currentResolution ?? tr("未知分辨率"))
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .monospacedDigit().foregroundStyle(ForestPalette.ink)
                .lineLimit(1).minimumScaleFactor(0.65)
            if let current = display.currentMode {
                HStack(spacing: 10) {
                    Text(current.isHiDPI ? "HiDPI" : "LoDPI")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(ForestPalette.forest)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(ForestPalette.forest.opacity(0.12), in: Capsule())
                    Text(current.refreshLabel ?? tr("可变"))
                    Text("\(current.pixelWidth) × \(current.pixelHeight) px")
                }
                .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func renderModeChoices(_ display: DisplayScaleDisplay) -> some View {
        HStack(spacing: 3) {
            renderModeButton(
                title: "HiDPI",
                enabled: true,
                selected: display.isHiDPI == true,
                canChange: display.canToggleHiDPIAtCurrentResolution
            )
            renderModeButton(
                title: tr("标准渲染"),
                enabled: false,
                selected: display.isHiDPI == false,
                canChange: display.canToggleHiDPIAtCurrentResolution
            )
        }
        .padding(4)
        .background(ForestPalette.forest.opacity(0.07), in: Capsule())
    }

    private func renderModeButton(title: String, enabled: Bool, selected: Bool, canChange: Bool) -> some View {
        Button {
            guard !selected else { return }
            pendingHiDPI = enabled
        } label: {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(selected ? .white : ForestPalette.ink.opacity(0.78))
                .padding(.horizontal, 13)
                .frame(minHeight: 34)
                .background {
                    if selected {
                        Capsule().fill(ForestPalette.forest)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!canChange || controller.isApplying)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func modeSection(_ display: DisplayScaleDisplay) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(tr("分辨率与 HiDPI 模式"))
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(ForestPalette.ink)
                    Spacer(minLength: 16)
                    modeScope
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("分辨率与 HiDPI 模式")).font(.system(size: 15, weight: .semibold))
                    modeScope
                }
            }
            if filteredModes.isEmpty {
                Text(tr(showsOnlyHiDPI ? "没有 HiDPI 模式" : "没有读取到模式"))
                    .font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk)
            } else {
                resolutionSlider(display)
                refreshRatePicker(display)
            }
        }
    }

    private var modeScope: some View {
        LeafSegments(selection: $showsOnlyHiDPI, choices: [
            LeafChoice(id: true, title: "HiDPI", help: tr("Retina 渲染")),
            LeafChoice(id: false, title: tr("所有模式"), help: tr("可用显示模式"))
        ], isEnabled: !controller.isApplying)
        .frame(width: 200)
        .accessibilityLabel(tr("模式范围"))
        .onChange(of: showsOnlyHiDPI) { _, _ in resolutionSliderIndex = nil }
    }

    private func modeTitle(_ mode: DisplayScaleMode) -> String {
        mode.resolution + (mode.isDefault ? " · " + tr("默认") : (mode.isNative ? " · " + tr("原生") : ""))
    }

    private func referenceModes(_ display: DisplayScaleDisplay) -> [DisplayScaleMode] {
        var result: [DisplayScaleMode] = []
        if let preferred = display.availableModes.first(where: \.isDefault) { result.append(preferred) }
        if let native = display.availableModes.first(where: \.isNative),
           !result.contains(where: { $0.width == native.width && $0.height == native.height && $0.isHiDPI == native.isHiDPI }) {
            result.append(native)
        }
        return result
    }

    private func resolutionSlider(_ display: DisplayScaleDisplay) -> some View {
        let modes = resolutionSliderModes
        let selectedMode = resolutionSliderSelectedMode
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label(tr("分辨率"), systemImage: "arrow.left.and.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ForestPalette.ink)
                Spacer()
                if let selectedMode {
                    Menu {
                        ForEach(resolutionSliderModes) { mode in
                            Button {
                                if !mode.isCurrent { pendingMode = mode }
                            } label: {
                                if mode.isCurrent { Label(modeTitle(mode), systemImage: "checkmark") }
                                else { Text(modeTitle(mode)) }
                            }
                            .disabled(mode.isCurrent || controller.isApplying)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(selectedMode.resolution)
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                        }
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel(tr("分辨率"))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ForestPalette.ink)
                    if selectedMode.isDefault || selectedMode.isNative {
                        Text(tr(selectedMode.isDefault ? "默认" : "原生"))
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(ForestPalette.forest)
                    }
                    Text(selectedMode.isHiDPI ? "HiDPI" : "LoDPI")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(ForestPalette.forest)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(ForestPalette.forest.opacity(0.10), in: Capsule())
                }
            }

            Slider(
                value: Binding(
                    get: { resolutionSliderIndex ?? resolutionSliderCurrentIndex },
                    set: { resolutionSliderIndex = $0 }
                ),
                in: 0...Double(max(modes.count - 1, 0)),
                step: 1,
                onEditingChanged: { isEditing in
                    guard !isEditing else { return }
                    defer { resolutionSliderIndex = nil }
                    guard let target = resolutionSliderSelectedMode, !target.isCurrent else { return }
                    pendingMode = target
                }
            )
            .tint(ForestPalette.forest)
            .disabled(modes.count < 2 || controller.isApplying)
            .accessibilityLabel(tr("分辨率"))
            .accessibilityValue(selectedMode?.resolution ?? tr("未知分辨率"))
            .accessibilityHint(tr("拖动滑块预览分辨率，松开后确认切换。"))

            GeometryReader { geometry in
                ForEach(Array(modes.enumerated()), id: \.element.id) { index, mode in
                    let reference = mode.isDefault || mode.isNative
                    Circle()
                        .fill(reference ? ForestPalette.forest : ForestPalette.secondaryInk.opacity(0.45))
                        .frame(width: reference ? 6 : 3, height: reference ? 6 : 3)
                        .position(x: 8 + (geometry.size.width - 16) * CGFloat(index) / CGFloat(max(modes.count - 1, 1)), y: 4)
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)

            HStack(spacing: 12) {
                ForEach(referenceModes(display)) { reference in
                    Button { if !reference.isCurrent { pendingMode = reference } } label: {
                        Label(modeTitle(reference), systemImage: reference.isDefault ? "star.fill" : "display")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(ForestPalette.forest)
                    }
                    .buttonStyle(.plain)
                    .disabled(controller.isApplying)
                    .help(reference.isHiDPI ? "HiDPI" : "LoDPI")
                }
            }

            HStack {
                Text(modes.first?.resolution ?? "—")
                Spacer()
                Text(modes.last?.resolution ?? "—")
            }
            .font(.system(size: 9, weight: .medium, design: .rounded))
            .foregroundStyle(ForestPalette.secondaryInk)
            .monospacedDigit()
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .background(ForestPalette.forest.opacity(0.035), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(ForestPalette.border, lineWidth: 1))
    }

    @ViewBuilder
    private func refreshRatePicker(_ display: DisplayScaleDisplay) -> some View {
        let refreshModes = DisplayScaleModeSelector.refreshModes(from: display.availableModes, current: display.currentMode)
        if refreshModes.count > 1, let currentMode = display.currentMode {
            HStack(spacing: 12) {
                Label(tr("刷新率"), systemImage: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ForestPalette.ink)
                Spacer()
                Menu {
                    ForEach(refreshModes) { mode in
                        Button {
                            if !mode.isCurrent { pendingMode = mode }
                        } label: {
                            if mode.isCurrent {
                                Label(mode.refreshLabel ?? tr("可变"), systemImage: "checkmark")
                            } else {
                                Text(mode.refreshLabel ?? tr("可变"))
                            }
                        }
                        .disabled(mode.isCurrent || controller.isApplying)
                    }
                } label: {
                    HStack(spacing: 7) {
                        Text(currentMode.refreshLabel ?? tr("可变"))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ForestPalette.forest)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(ForestPalette.forest.opacity(0.09), in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .accessibilityLabel(tr("刷新率"))
                .accessibilityValue(currentMode.refreshLabel ?? tr("可变"))
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 10)
            .background(ForestPalette.forest.opacity(0.035), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(ForestPalette.border, lineWidth: 1))
        }
    }

    private func statusNotice(_ message: String) -> some View {
        HStack(alignment: .center, spacing: 11) {
            Image(systemName: controller.refreshFailed ? "exclamationmark.circle.fill" : "info.circle.fill")
                .foregroundStyle(controller.refreshFailed ? ForestPalette.clay : ForestPalette.forest)
                .accessibilityHidden(true)
            Text(message)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ForestPalette.ink)
            Spacer(minLength: 8)
            Button(tr("重新读取")) { controller.refresh() }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(controller.isRefreshing)
        }
        .padding(14)
        .modifier(GlassCardSurface(cornerRadius: 16, tint: controller.refreshFailed ? ForestPalette.clay : ForestPalette.forest))
        .accessibilityElement(children: .contain)
    }

    private func displayName(_ display: DisplayScaleDisplay) -> String {
        if !display.name.isEmpty { return display.name }
        if display.isBuiltIn { return tr("内建显示器") }
        guard let externalIndex = display.externalIndex else { return tr("外接显示器") }
        return String(format: tr("外接显示器 %d"), externalIndex)
    }
}
