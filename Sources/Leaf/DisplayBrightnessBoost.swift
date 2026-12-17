import AppKit
import Combine
import CoreGraphics
import Foundation
import Metal
import QuartzCore

/// Pure mapping logic for Extra Brightness (EDR upscaling).
/// Adapted from Crisp (MIT License, github.com/didriksg/Crisp).
enum LeafBrightnessBoostMath {
    static let hdrReadyThreshold = 1.05
    static let pendingHDRBrightnessFactor = 1.12
    static let externalBoostCeilingLuminance = 4.0
    static let externalDisplayGamma = 2.2

    static func sliderMax(potentialHeadroom: Double) -> Double {
        guard potentialHeadroom > 1.05 else { return 100 }
        return (100 * min(potentialHeadroom, 2.0)).rounded()
    }

    static func overlayFactor(brightness: Double, sliderMax: Double, currentEDR: Double, potentialHeadroom: Double) -> Double {
        guard brightness > 100, sliderMax > 100 else { return 1.0 }
        guard potentialHeadroom > hdrReadyThreshold else { return 1.0 }
        guard currentEDR > hdrReadyThreshold else { return pendingHDRBrightnessFactor }
        let t = min(1.0, (brightness - 100) / (sliderMax - 100))
        return pow(currentEDR, t)
    }

    static func externalBoostFactor(brightness: Double, sliderMax: Double) -> Double {
        guard brightness > 100, sliderMax > 100 else { return 1.0 }
        let t = min(1.0, (brightness - 100) / (sliderMax - 100))
        return pow(pow(externalBoostCeilingLuminance, 1.0 / externalDisplayGamma), t)
    }
}

extension NSScreen {
    static func leafScreen(for displayID: CGDirectDisplayID) -> NSScreen? {
        screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID
        }
    }
}

/// Fullscreen invisible Metal EDR multiply overlay for pushing XDR panels past 100% SDR brightness.
/// Adapted from Crisp (MIT License, github.com/didriksg/Crisp).
@MainActor
final class LeafEDROverlayManager {
    static let shared = LeafEDROverlayManager()

    private struct Overlay {
        let window: NSWindow
        let layer: CAMetalLayer
        var factor: Double
        var timer: Timer?
        var revealed: Bool = false
        var presentsPending: Int = 0
        var lastPresentActivity: Date = Date()
        var renderPending: Bool = false
    }

    private var overlays: [CGDirectDisplayID: Overlay] = [:]
    private let device = MTLCreateSystemDefaultDevice()
    private lazy var commandQueue = device?.makeCommandQueue()

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    @discardableResult
    func setFactor(_ factor: Double, for displayID: CGDirectDisplayID) -> Bool {
        let clamped = max(1.0, factor)
        if overlays[displayID] == nil {
            guard clamped > 1.001 else { return true }
            guard makeOverlay(for: displayID) else { return false }
        }
        guard var overlay = overlays[displayID] else { return false }
        guard abs(overlay.factor - clamped) > 0.005 else { return true }
        overlay.factor = clamped
        overlays[displayID] = overlay
        render(for: displayID)
        return true
    }

    func removeOverlay(for displayID: CGDirectDisplayID) {
        overlays[displayID]?.timer?.invalidate()
        overlays[displayID]?.window.close()
        overlays.removeValue(forKey: displayID)
    }

    func removeAll() {
        for id in Array(overlays.keys) { removeOverlay(for: id) }
    }

    private func makeOverlay(for displayID: CGDirectDisplayID) -> Bool {
        guard let screen = NSScreen.leafScreen(for: displayID), let device else { return false }
        let window = NSWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.ignoresMouseEvents = true
        window.collectionBehavior = [
            .stationary, .canJoinAllSpaces, .ignoresCycle,
            .canJoinAllApplications, .fullScreenAuxiliary
        ]
        window.hasShadow = false
        window.alphaValue = 0

        let metalLayer = CAMetalLayer()
        metalLayer.device = device
        metalLayer.pixelFormat = .rgba16Float
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        metalLayer.wantsExtendedDynamicRangeContent = true
        metalLayer.isOpaque = false
        metalLayer.frame = CGRect(origin: .zero, size: screen.frame.size)
        metalLayer.drawableSize = CGSize(width: 1, height: 1)
        metalLayer.compositingFilter = "multiply"

        let host = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        host.wantsLayer = true
        host.layer = metalLayer
        window.contentView = host
        window.orderFrontRegardless()

        overlays[displayID] = Overlay(window: window, layer: metalLayer, factor: 1.0, timer: nil, revealed: false)

        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.render(for: displayID)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        overlays[displayID]?.timer = timer

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.revealWindow(for: displayID)
        }
        return true
    }

    private func render(for displayID: CGDirectDisplayID) {
        guard var overlay = overlays[displayID] else { return }
        if let screen = NSScreen.leafScreen(for: displayID), overlay.window.frame != screen.frame {
            overlay.window.setFrame(screen.frame, display: true)
            overlay.layer.frame = CGRect(origin: .zero, size: screen.frame.size)
        }
        if overlay.presentsPending >= 2 {
            if Date().timeIntervalSince(overlay.lastPresentActivity) < 1.0 {
                overlay.renderPending = true
                overlays[displayID] = overlay
                return
            }
            overlay.presentsPending = 0
            overlay.lastPresentActivity = Date()
        }
        guard let commandQueue, let drawable = overlay.layer.nextDrawable() else { return }
        overlay.presentsPending += 1
        overlay.renderPending = false
        overlays[displayID] = overlay

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let f = overlay.factor
        pass.colorAttachments[0].clearColor = MTLClearColor(red: f, green: f, blue: f, alpha: 1.0)
        guard let cmd = commandQueue.makeCommandBuffer(),
              let encoder = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.endEncoding()
        drawable.addPresentedHandler { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, var done = self.overlays[displayID] else { return }
                done.presentsPending = max(0, done.presentsPending - 1)
                done.lastPresentActivity = Date()
                self.overlays[displayID] = done
                if done.renderPending { self.render(for: displayID) }
            }
        }
        cmd.present(drawable)
        if !overlay.revealed {
            cmd.addCompletedHandler { [weak self] _ in
                DispatchQueue.main.async { self?.revealWindow(for: displayID) }
            }
        }
        cmd.commit()
    }

    private func revealWindow(for displayID: CGDirectDisplayID) {
        guard var overlay = overlays[displayID], !overlay.revealed else { return }
        overlay.revealed = true
        overlays[displayID] = overlay
        overlay.window.alphaValue = 1
    }

    @objc private func screenParametersChanged() {
        for (displayID, overlay) in overlays {
            guard let screen = NSScreen.leafScreen(for: displayID) else {
                removeOverlay(for: displayID)
                continue
            }
            overlay.window.setFrame(screen.frame, display: true)
            overlay.layer.frame = CGRect(origin: .zero, size: screen.frame.size)
        }
    }
}

// MARK: - DisplayServices Runtime Loader (Built-in & Apple Displays)

private enum LeafDisplayServicesAPI {
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    static let getBrightness: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32)? = {
        guard let handle, let sym = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self)
    }()

    static let setBrightness: (@convention(c) (CGDirectDisplayID, Float) -> Int32)? = {
        guard let handle, let sym = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(sym, to: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self)
    }()

    static let canChangeBrightness: (@convention(c) (CGDirectDisplayID) -> Bool)? = {
        guard let handle, let sym = dlsym(handle, "DisplayServicesCanChangeBrightness") else { return nil }
        return unsafeBitCast(sym, to: (@convention(c) (CGDirectDisplayID) -> Bool).self)
    }()
}

/// Unified brightness, software dimming, Extra Brightness (EDR boost), DDC volume, and DDC input controller.
/// Adapted from Crisp (MIT License, github.com/didriksg/Crisp).
@MainActor
final class LeafDisplayControlService: ObservableObject {
    static let shared = LeafDisplayControlService()

    struct DisplayControlState {
        var brightness: Double = 100
        var maxBrightness: Double = 100
        var usesNativeBrightness: Bool = false
        var usesDDCBrightness: Bool = false
        var usesSoftwareDimming: Bool = false
        var extraBrightnessEligible: Bool = false
        var extraBrightnessEnabled: Bool = false
        var ddcBrightnessMax: UInt16 = 100

        var ddcVolumeAvailable: Bool = false
        var volume: Double = 50
        var ddcVolumeMax: UInt16 = 100

        var ddcInputAvailable: Bool = false
        var inputOptions: [UInt16] = LeafDDCInputSource.standard
        var currentInput: UInt16? = nil
        var isReadingInputs: Bool = false
        var inputStatusMessage: String? = nil
    }

    @Published private(set) var states: [CGDirectDisplayID: DisplayControlState] = [:]

    private var softwareFactors: [CGDirectDisplayID: Double] = [:]
    private var ddcWriteTasks: [CGDirectDisplayID: Task<Void, Never>] = [:]
    private var volumeWriteTasks: [CGDirectDisplayID: Task<Void, Never>] = [:]
    private var headroomPollTask: Task<Void, Never>?

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                LeafDDCService.shared.invalidateAllChannelMappings()
                self?.reconcileOverlays()
            }
        }
    }

    func state(for displayID: CGDirectDisplayID) -> DisplayControlState {
        states[displayID] ?? DisplayControlState()
    }

    func currentSoftwareBrightnessFactor(for displayID: CGDirectDisplayID) -> Double? {
        softwareFactors[displayID]
    }

    private func setSoftwareFactor(_ factor: Double?, for displayID: CGDirectDisplayID) {
        if let factor {
            softwareFactors[displayID] = factor
        } else {
            softwareFactors.removeValue(forKey: displayID)
        }
    }

    // MARK: - Refresh Display Capabilities & Live Values

    func refresh(displayID: CGDirectDisplayID) {
        let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0
        var st = states[displayID] ?? DisplayControlState()

        // Native brightness check (built-in or Apple Studio Display / Pro Display XDR)
        var nativeVal: Float = 0
        let hasNative = (LeafDisplayServicesAPI.canChangeBrightness?(displayID) == true || isBuiltIn)
            && (LeafDisplayServicesAPI.getBrightness?(displayID, &nativeVal) == 0)
        st.usesNativeBrightness = hasNative
        if hasNative && !st.extraBrightnessEnabled {
            st.brightness = (Double(nativeVal) * 100.0).rounded()
        } else if hasNative && st.brightness <= 100 {
            st.brightness = (Double(nativeVal) * 100.0).rounded()
        }

        // EDR / Extra Brightness eligibility
        let potential = potentialHeadroom(for: displayID)
        let hdrSupported = !isBuiltIn && LeafDisplayColorControls.shared.supportsHDR(displayID: displayID)
        st.extraBrightnessEligible = potential > 1.05 || hdrSupported
        if st.extraBrightnessEnabled {
            let ceiling = LeafBrightnessBoostMath.sliderMax(potentialHeadroom: potential)
            if ceiling > 100 {
                st.maxBrightness = ceiling
            } else {
                st.extraBrightnessEnabled = false
                st.maxBrightness = 100
                st.brightness = min(st.brightness, 100)
                LeafEDROverlayManager.shared.removeOverlay(for: displayID)
            }
        } else {
            st.maxBrightness = 100
        }

        if !hasNative && !isBuiltIn {
            st.usesSoftwareDimming = true
        }

        states[displayID] = st

        // Async DDC probe for external non-Apple monitors
        if !isBuiltIn && !hasNative {
            Task { @MainActor [weak self] in
                await self?.probeExternalDDC(displayID: displayID)
            }
        }
    }

    private func probeExternalDDC(displayID: CGDirectDisplayID) async {
        let brightnessReply = await LeafDDCService.shared.readVCP(displayID: displayID, command: LeafDDCService.brightnessVCP)
        let volumeReply = await LeafDDCService.shared.readVCP(displayID: displayID, command: LeafDDCService.volumeVCP)
        let inputReply = await LeafDDCService.shared.readInput(displayID: displayID)

        var st = states[displayID] ?? DisplayControlState()
        if let br = brightnessReply {
            st.usesDDCBrightness = true
            st.usesSoftwareDimming = false
            st.ddcBrightnessMax = max(1, br.max)
            let pct = (Double(br.current) / Double(max(1, br.max)) * 100.0).rounded()
            if st.brightness <= 100 {
                st.brightness = max(0, min(100, pct))
            }
        } else {
            st.usesDDCBrightness = false
            st.usesSoftwareDimming = true
        }

        if let vol = volumeReply {
            st.ddcVolumeAvailable = true
            st.ddcVolumeMax = max(1, vol.max)
            st.volume = max(0, min(100, (Double(vol.current) / Double(max(1, vol.max)) * 100.0).rounded()))
        } else {
            st.ddcVolumeAvailable = false
        }

        st.ddcInputAvailable = (brightnessReply != nil || volumeReply != nil || inputReply != nil)
        if let inputReply {
            st.currentInput = inputReply
            if !st.inputOptions.contains(inputReply) {
                st.inputOptions.append(inputReply)
            }
        }
        states[displayID] = st
    }

    // MARK: - Brightness & Extra Brightness (EDR)

    func setBrightness(_ value: Double, for displayID: CGDirectDisplayID) {
        var st = states[displayID] ?? DisplayControlState()
        let clamped = max(5, min(st.maxBrightness, value))
        st.brightness = clamped
        states[displayID] = st

        let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0

        if clamped > 100, st.extraBrightnessEnabled {
            // Pin underlying hardware backlight to 100%
            applyStandardBrightness(100, state: st, displayID: displayID)
            if isBuiltIn {
                syncEDROverlay(displayID: displayID, brightness: clamped, maxBrightness: st.maxBrightness)
                startHeadroomPollIfNeeded()
            } else {
                let factor = LeafBrightnessBoostMath.externalBoostFactor(brightness: clamped, sliderMax: st.maxBrightness)
                applySoftwareTransferFactor(factor, for: displayID)
            }
        } else {
            if isBuiltIn {
                LeafEDROverlayManager.shared.setFactor(1.0, for: displayID)
            }
            applyStandardBrightness(clamped, state: st, displayID: displayID)
        }
    }

    func setExtraBrightnessEnabled(_ enabled: Bool, for displayID: CGDirectDisplayID) {
        var st = states[displayID] ?? DisplayControlState()
        let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0

        if enabled {
            Task { @MainActor [weak self] in
                guard let self else { return }
                var potential = self.potentialHeadroom(for: displayID)
                if !isBuiltIn && potential <= 1.05 && LeafDisplayColorControls.shared.supportsHDR(displayID: displayID) {
                    LeafDisplayColorControls.shared.setHDR(true, for: displayID)
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    potential = self.potentialHeadroom(for: displayID)
                }
                let ceiling = LeafBrightnessBoostMath.sliderMax(potentialHeadroom: potential)
                guard ceiling > 100 else { return }
                var next = self.states[displayID] ?? DisplayControlState()
                next.extraBrightnessEnabled = true
                next.maxBrightness = ceiling
                self.states[displayID] = next
                if next.brightness > 100 {
                    self.setBrightness(next.brightness, for: displayID)
                }
                self.startHeadroomPollIfNeeded()
            }
        } else {
            st.extraBrightnessEnabled = false
            st.maxBrightness = 100
            if st.brightness > 100 {
                st.brightness = 100
            }
            states[displayID] = st
            LeafEDROverlayManager.shared.removeOverlay(for: displayID)
            if !isBuiltIn {
                setSoftwareFactor(nil, for: displayID)
                LeafGammaService.shared.reapplyOrReset(for: displayID)
            }
            applyStandardBrightness(st.brightness, state: st, displayID: displayID)
        }
    }

    private func applyStandardBrightness(_ pct: Double, state st: DisplayControlState, displayID: CGDirectDisplayID) {
        let clamped = max(5, min(100, pct))
        if st.usesNativeBrightness {
            _ = LeafDisplayServicesAPI.setBrightness?(displayID, Float(clamped / 100.0))
            if currentSoftwareBrightnessFactor(for: displayID) != nil {
                setSoftwareFactor(nil, for: displayID)
                LeafGammaService.shared.reapplyOrReset(for: displayID)
            }
        } else if st.usesDDCBrightness {
            if currentSoftwareBrightnessFactor(for: displayID) != nil {
                setSoftwareFactor(nil, for: displayID)
                LeafGammaService.shared.reapplyOrReset(for: displayID)
            }
            let maxVal = max(1, st.ddcBrightnessMax)
            let ddcTarget = UInt16((clamped / 100.0 * Double(maxVal)).rounded())
            ddcWriteTasks[displayID]?.cancel()
            ddcWriteTasks[displayID] = Task {
                try? await Task.sleep(nanoseconds: 40_000_000)
                guard !Task.isCancelled else { return }
                _ = await LeafDDCService.shared.writeVCP(
                    displayID: displayID,
                    command: LeafDDCService.brightnessVCP,
                    value: ddcTarget
                )
            }
        } else {
            // Pure software dimming via gamma table
            let factor = max(0.15, clamped / 100.0)
            applySoftwareTransferFactor(factor, for: displayID)
        }
    }

    func applySoftwareTransferFactor(_ factor: Double, for displayID: CGDirectDisplayID) {
        if abs(factor - 1.0) < 0.005 {
            setSoftwareFactor(nil, for: displayID)
            LeafGammaService.shared.reapplyOrReset(for: displayID)
            return
        }
        setSoftwareFactor(factor, for: displayID)
        if LeafGammaService.shared.hasActiveAdjustment(for: displayID) {
            LeafGammaService.shared.reapply(for: displayID)
        } else {
            let size = 256
            let cap = max(1.0, factor)
            var table = (0..<size).map { idx -> CGGammaValue in
                let v = (Double(idx) / Double(size - 1)) * factor
                return CGGammaValue(max(0.0, min(cap, v)))
            }
            var g = table
            var b = table
            CGSetDisplayTransferByTable(displayID, UInt32(size), &table, &g, &b)
        }
    }

    // MARK: - DDC Volume & Input Switching

    func setVolume(_ pct: Double, for displayID: CGDirectDisplayID) {
        var st = states[displayID] ?? DisplayControlState()
        let clamped = max(0, min(100, pct))
        st.volume = clamped
        states[displayID] = st
        let maxVal = max(1, st.ddcVolumeMax)
        let target = UInt16((clamped / 100.0 * Double(maxVal)).rounded())
        volumeWriteTasks[displayID]?.cancel()
        volumeWriteTasks[displayID] = Task {
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard !Task.isCancelled else { return }
            _ = await LeafDDCService.shared.writeVCP(
                displayID: displayID,
                command: LeafDDCService.volumeVCP,
                value: target
            )
        }
    }

    func loadInputCapabilities(for displayID: CGDirectDisplayID) {
        var st = states[displayID] ?? DisplayControlState()
        guard !st.isReadingInputs else { return }
        st.isReadingInputs = true
        st.inputStatusMessage = nil
        states[displayID] = st

        Task { @MainActor [weak self] in
            guard let self else { return }
            let caps = await LeafDDCService.shared.readCapabilities(displayID: displayID)
            var next = self.states[displayID] ?? DisplayControlState()
            next.isReadingInputs = false
            if let caps, let parsed = LeafDDCInputSource.values(inCapabilities: caps), !parsed.isEmpty {
                next.inputOptions = parsed
            }
            self.states[displayID] = next
        }
    }

    func switchInput(to value: UInt16, for displayID: CGDirectDisplayID) {
        var st = states[displayID] ?? DisplayControlState()
        st.inputStatusMessage = nil
        states[displayID] = st

        Task { @MainActor [weak self] in
            guard let self else { return }
            let ok = await LeafDDCService.shared.writeInput(displayID: displayID, value: value)
            var next = self.states[displayID] ?? DisplayControlState()
            if ok {
                next.currentInput = value
                next.inputStatusMessage = String(format: tr("已发送输入源切换指令：%@"), LeafDDCInputSource.name(for: value))
            } else {
                next.inputStatusMessage = tr("显示器未响应输入源切换指令。")
            }
            self.states[displayID] = next
        }
    }

    // MARK: - Headroom Polling & Lifecycle

    private func potentialHeadroom(for displayID: CGDirectDisplayID) -> Double {
        guard let screen = NSScreen.leafScreen(for: displayID) else { return 1.0 }
        return Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue)
    }

    private func currentHeadroom(for displayID: CGDirectDisplayID) -> Double {
        guard let screen = NSScreen.leafScreen(for: displayID) else { return 1.0 }
        return Double(screen.maximumExtendedDynamicRangeColorComponentValue)
    }

    private func syncEDROverlay(displayID: CGDirectDisplayID, brightness: Double, maxBrightness: Double) {
        let factor = LeafBrightnessBoostMath.overlayFactor(
            brightness: brightness,
            sliderMax: maxBrightness,
            currentEDR: currentHeadroom(for: displayID),
            potentialHeadroom: potentialHeadroom(for: displayID)
        )
        LeafEDROverlayManager.shared.setFactor(factor, for: displayID)
    }

    private func startHeadroomPollIfNeeded() {
        guard headroomPollTask == nil else { return }
        headroomPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self else { return }
                var anyBoosted = false
                for (displayID, st) in self.states where st.extraBrightnessEnabled && st.brightness > 100 {
                    anyBoosted = true
                    if CGDisplayIsBuiltin(displayID) != 0 {
                        self.syncEDROverlay(displayID: displayID, brightness: st.brightness, maxBrightness: st.maxBrightness)
                    }
                }
                if !anyBoosted {
                    self.headroomPollTask = nil
                    return
                }
            }
        }
    }

    private func reconcileOverlays() {
        for (displayID, st) in states where st.extraBrightnessEnabled && st.brightness > 100 {
            if CGDisplayIsBuiltin(displayID) != 0 {
                syncEDROverlay(displayID: displayID, brightness: st.brightness, maxBrightness: st.maxBrightness)
            }
        }
    }

    func prepareForTermination() {
        headroomPollTask?.cancel()
        headroomPollTask = nil
        LeafEDROverlayManager.shared.removeAll()
        let dimmedIDs = Array(softwareFactors.keys)
        softwareFactors.removeAll()
        for id in dimmedIDs {
            LeafGammaService.shared.resetSingleDisplay(id)
        }
    }
}
