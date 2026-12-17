import AppKit
import Combine
import CoreGraphics
@preconcurrency import ColorSync
import Foundation
import ObjectiveC.runtime
import QuartzCore

// MARK: - System Color & Appearance (Night Shift, True Tone, Dark Mode)

private let leafSLSGetAppearanceTheme: (@convention(c) () -> Bool)? = {
    guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
          let sym = dlsym(h, "SLSGetAppearanceThemeLegacy") else { return nil }
    return unsafeBitCast(sym, to: (@convention(c) () -> Bool).self)
}()

private let leafSLSSetAppearanceTheme: (@convention(c) (Bool) -> Void)? = {
    guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
          let sym = dlsym(h, "SLSSetAppearanceThemeLegacy") else { return nil }
    return unsafeBitCast(sym, to: (@convention(c) (Bool) -> Void).self)
}()

private let leafSLSSetAppearanceThemeNotifying: (@convention(c) (Bool, Bool) -> Void)? = {
    guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
          let sym = dlsym(h, "SLSSetAppearanceThemeNotifying") else { return nil }
    return unsafeBitCast(sym, to: (@convention(c) (Bool, Bool) -> Void).self)
}()

private struct LeafUncheckedBox<T>: @unchecked Sendable {
    let value: T
}

/// System-level Night Shift, True Tone, and Dark Mode controls.
/// Adapted from Crisp (MIT License, github.com/didriksg/Crisp).
@MainActor
final class LeafCoreBrightnessService: ObservableObject {
    static let shared = LeafCoreBrightnessService()

    @Published var nightShiftEnabled = false
    @Published var trueToneEnabled = false
    @Published var darkModeEnabled = false
    @Published private(set) var nightShiftAvailable = false
    @Published private(set) var trueToneAvailable = false
    var darkModeAvailable: Bool { leafSLSGetAppearanceTheme != nil && leafSLSSetAppearanceTheme != nil }

    private var blueLightClient: NSObject?
    private var trueToneClient: NSObject?
    private var lastDarkModeSetAt = Date.distantPast

    private init() {
        if dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil {
            if let cls = NSClassFromString("CBBlueLightClient") as? NSObject.Type {
                blueLightClient = cls.init()
                nightShiftAvailable = true
            }
            if let cls = NSClassFromString("CBTrueToneClient") as? NSObject.Type {
                let client = cls.init()
                trueToneClient = client
                trueToneAvailable = Self.boolCall(client, "supported") && Self.boolCall(client, "available")
            }
        }
        refresh()
        observeSystemChanges()
    }

    private func observeSystemChanges() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        let onChange: @convention(block) () -> Void = { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        let sel = NSSelectorFromString("setStatusNotificationBlock:")
        for client in [blueLightClient, trueToneClient].compactMap({ $0 }) where client.responds(to: sel) {
            typealias Fn = @convention(c) (NSObject, Selector, @convention(block) () -> Void) -> Void
            unsafeBitCast(client.method(for: sel), to: Fn.self)(client, sel, onChange)
        }
    }

    func refresh() {
        let blueBox = LeafUncheckedBox(value: blueLightClient)
        let ttBox = LeafUncheckedBox(value: trueToneClient)
        DispatchQueue.global(qos: .userInitiated).async {
            var nightShift: Bool?
            if let c = blueBox.value {
                var buf = [UInt8](repeating: 0, count: 64)
                let sel = NSSelectorFromString("getBlueLightStatus:")
                if c.responds(to: sel) {
                    typealias Fn = @convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool
                    let ok = buf.withUnsafeMutableBytes {
                        unsafeBitCast(c.method(for: sel), to: Fn.self)(c, sel, $0.baseAddress!)
                    }
                    if ok { nightShift = buf[1] != 0 }
                }
            }
            var trueTone: Bool?
            var ttAvailable = false
            if let c = ttBox.value {
                ttAvailable = Self.boolCall(c, "supported") && Self.boolCall(c, "available")
                if ttAvailable { trueTone = Self.boolCall(c, "enabled") }
            }
            let dark = leafSLSGetAppearanceTheme?()
            DispatchQueue.main.async {
                if let nightShift { self.nightShiftEnabled = nightShift }
                if self.trueToneAvailable != ttAvailable { self.trueToneAvailable = ttAvailable }
                if let trueTone { self.trueToneEnabled = trueTone }
                if let dark, Date().timeIntervalSince(self.lastDarkModeSetAt) > 3.0 {
                    self.darkModeEnabled = dark
                }
            }
        }
    }

    func setNightShift(_ on: Bool) {
        guard let c = blueLightClient else { return }
        Self.setBoolCall(c, "setEnabled:", on)
        nightShiftEnabled = on
    }

    func setTrueTone(_ on: Bool) {
        guard let c = trueToneClient else { return }
        Self.setBoolCall(c, "setEnabled:", on)
        trueToneEnabled = on
    }

    func setDarkMode(_ on: Bool) {
        darkModeEnabled = on
        lastDarkModeSetAt = Date()
        Task.detached(priority: .userInitiated) {
            try? await Task.sleep(nanoseconds: 100_000_000)
            let transition = (NSClassFromString("NSGlobalPreferenceTransition") as? NSObject.Type)?
                .perform(NSSelectorFromString("transition"))?.takeUnretainedValue() as? NSObject
            if let setNotifying = leafSLSSetAppearanceThemeNotifying {
                setNotifying(on, transition == nil)
            } else {
                leafSLSSetAppearanceTheme?(on)
            }
            if let transition {
                let sel = NSSelectorFromString("postChangeNotification:completionHandler:")
                typealias Post = @convention(c) (NSObject, Selector, Int, @escaping @convention(block) () -> Void) -> Void
                unsafeBitCast(transition.method(for: sel), to: Post.self)(transition, sel, 0, { _ = transition })
            }
        }
    }

    private nonisolated static func boolCall(_ obj: NSObject, _ name: String) -> Bool {
        let sel = NSSelectorFromString(name)
        guard obj.responds(to: sel) else { return false }
        typealias Fn = @convention(c) (NSObject, Selector) -> Bool
        return unsafeBitCast(obj.method(for: sel), to: Fn.self)(obj, sel)
    }

    private nonisolated static func setBoolCall(_ obj: NSObject, _ name: String, _ v: Bool) {
        let sel = NSSelectorFromString(name)
        guard obj.responds(to: sel) else { return }
        typealias Fn = @convention(c) (NSObject, Selector, Bool) -> Void
        unsafeBitCast(obj.method(for: sel), to: Fn.self)(obj, sel, v)
    }
}

// MARK: - Display Color Mode (RGB / YCbCr, Bit Depth, Range) & HDR Toggle

struct LeafDisplayColorMode: Identifiable, Equatable, Sendable {
    let id: UInt64
    let width: Int
    let height: Int
    let refreshRate: Double
    let bitDepth: Int
    let colorMode: String
    let hdrMode: String
    var isVRR: Bool = false

    var colorEncoding: String {
        if colorMode.localizedCaseInsensitiveContains("YCbCr444") { return "YCbCr 4:4:4" }
        if colorMode.localizedCaseInsensitiveContains("YCbCr422") { return "YCbCr 4:2:2" }
        if colorMode.localizedCaseInsensitiveContains("YCbCr420") { return "YCbCr 4:2:0" }
        if colorMode.localizedCaseInsensitiveContains("YCbCr") { return "YCbCr" }
        if colorMode.localizedCaseInsensitiveContains("RGB") { return "RGB" }
        return colorMode
    }

    var isFullRange: Bool? {
        if colorMode.localizedCaseInsensitiveContains("FullRange") { return true }
        if colorMode.localizedCaseInsensitiveContains("LimitedRange") { return false }
        return nil
    }

    @MainActor var label: String {
        var parts = ["\(bitDepth)-bit", colorEncoding]
        if let full = isFullRange {
            parts.append(full ? tr("全范围") : tr("有限范围"))
        }
        return parts.joined(separator: " · ")
    }

    func sameTiming(as other: LeafDisplayColorMode) -> Bool {
        width == other.width && height == other.height
            && abs(refreshRate - other.refreshRate) < 0.02
            && hdrMode.caseInsensitiveCompare(other.hdrMode) == .orderedSame
            && isVRR == other.isVRR
    }

    static func menuOrder(_ a: LeafDisplayColorMode, _ b: LeafDisplayColorMode) -> Bool {
        let rank = ["RGB": 0, "YCbCr 4:4:4": 1, "YCbCr 4:2:2": 2, "YCbCr 4:2:0": 3, "YCbCr": 4]
        let ra = rank[a.colorEncoding] ?? 5
        let rb = rank[b.colorEncoding] ?? 5
        if ra != rb { return ra < rb }
        if a.bitDepth != b.bitDepth { return a.bitDepth > b.bitDepth }
        return (a.isFullRange == true) && (b.isFullRange != true)
    }
}

struct LeafDisplayColorModeSnapshot: Equatable, Sendable {
    let current: LeafDisplayColorMode
    let compatibleModes: [LeafDisplayColorMode]
    var canSet: Bool { compatibleModes.contains { $0.id != current.id } }
}

/// Manages per-display HDR toggle (MonitorPanel.framework) and CADisplay Color Mode switching.
/// Adapted from Crisp (MIT License, github.com/didriksg/Crisp).
@MainActor
final class LeafDisplayColorControls: ObservableObject {
    static let shared = LeafDisplayColorControls()

    @Published private(set) var hdrSupported: [CGDirectDisplayID: Bool] = [:]
    @Published private(set) var hdrEnabled: [CGDirectDisplayID: Bool] = [:]
    @Published private(set) var colorModes: [CGDirectDisplayID: LeafDisplayColorModeSnapshot] = [:]
    @Published private(set) var isSwitchingColorMode: Bool = false

    private lazy var monitorPanelManager: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/MonitorPanel.framework/MonitorPanel", RTLD_LAZY) != nil,
              let cls = NSClassFromString("MPDisplayMgr") as? NSObject.Type else { return nil }
        return autoreleasepool { cls.init() }
    }()

    private init() {}

    func refresh(displayID: CGDirectDisplayID) {
        let isExternal = CGDisplayIsOnline(displayID) != 0 && CGDisplayIsBuiltin(displayID) == 0
        if isExternal, let mp = mpDisplay(for: displayID) {
            let hasHDR = (mp.value(forKey: "hasHDRModes") as? Bool) == true
            hdrSupported[displayID] = hasHDR
            hdrEnabled[displayID] = hasHDR && ((mp.value(forKey: "preferHDRModes") as? Bool) == true)
        } else {
            hdrSupported[displayID] = false
            hdrEnabled[displayID] = false
        }

        if isExternal, let ctx = colorModeContext(for: displayID) {
            colorModes[displayID] = LeafDisplayColorModeSnapshot(
                current: ctx.current,
                compatibleModes: ctx.compatibleModes.map(\.mode)
            )
        } else {
            colorModes.removeValue(forKey: displayID)
        }
    }

    func supportsHDR(displayID: CGDirectDisplayID) -> Bool {
        if let cached = hdrSupported[displayID] { return cached }
        guard CGDisplayIsOnline(displayID) != 0, CGDisplayIsBuiltin(displayID) == 0,
              let mp = mpDisplay(for: displayID) else { return false }
        let supported = (mp.value(forKey: "hasHDRModes") as? Bool) == true
        hdrSupported[displayID] = supported
        return supported
    }

    func isHDREnabled(displayID: CGDirectDisplayID) -> Bool {
        hdrEnabled[displayID] ?? false
    }

    func setHDR(_ enabled: Bool, for displayID: CGDirectDisplayID) {
        guard CGDisplayIsOnline(displayID) != 0, CGDisplayIsBuiltin(displayID) == 0,
              let mp = mpDisplay(for: displayID) else { return }
        let sel = NSSelectorFromString("setPreferHDRModes:")
        guard mp.responds(to: sel) else { return }
        typealias Fn = @convention(c) (NSObject, Selector, Bool) -> Void
        unsafeBitCast(mp.method(for: sel), to: Fn.self)(mp, sel, enabled)
        hdrEnabled[displayID] = enabled
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.refresh(displayID: displayID)
        }
    }

    func selectColorMode(_ mode: LeafDisplayColorMode, for displayID: CGDirectDisplayID) {
        guard !isSwitchingColorMode,
              let ctx = colorModeContext(for: displayID),
              let target = ctx.compatibleModes.first(where: { $0.mode.id == mode.id }) else { return }
        if target.mode.id == ctx.current.id { return }

        let selector = NSSelectorFromString("setCurrentMode:")
        guard let klass = object_getClass(ctx.display),
              let method = class_getInstanceMethod(klass, selector) else { return }
        typealias SetCurrentMode = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        let impl = unsafeBitCast(method_getImplementation(method), to: SetCurrentMode.self)

        isSwitchingColorMode = true
        impl(ctx.display, selector, target.object)
        Task { @MainActor [weak self] in
            defer { self?.isSwitchingColorMode = false }
            for _ in 0..<15 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if let next = self?.colorModeContext(for: displayID) {
                    self?.colorModes[displayID] = LeafDisplayColorModeSnapshot(
                        current: next.current,
                        compatibleModes: next.compatibleModes.map(\.mode)
                    )
                    if next.current.id == target.mode.id { break }
                }
            }
        }
    }

    private func mpDisplay(for displayID: CGDirectDisplayID) -> NSObject? {
        guard let displays = monitorPanelManager?.value(forKey: "displays") as? [NSObject] else { return nil }
        return displays.first { ($0.value(forKey: "displayID") as? UInt32) == displayID }
    }

    private struct ColorModeContext {
        let display: NSObject
        let current: LeafDisplayColorMode
        let compatibleModes: [(object: NSObject, mode: LeafDisplayColorMode)]
    }

    private func colorModeContext(for displayID: CGDirectDisplayID) -> ColorModeContext? {
        guard let displayClass = NSClassFromString("CADisplay") as? NSObject.Type else { return nil }
        let selector = NSSelectorFromString("displays")
        guard displayClass.responds(to: selector),
              let displays = displayClass.perform(selector)?.takeUnretainedValue() as? [NSObject],
              let displayObj = displays.first(where: { (readValue($0, "displayId") as? NSNumber)?.uint32Value == displayID }),
              (readValue(displayObj, "external") as? NSNumber)?.boolValue == true else { return nil }

        let updateSel = NSSelectorFromString("update")
        guard displayObj.responds(to: updateSel),
              displayObj.responds(to: NSSelectorFromString("setCurrentMode:")) else { return nil }
        _ = displayObj.perform(updateSel)

        guard let activeObj = readValue(displayObj, "currentMode") as? NSObject,
              let current = makeColorMode(activeObj),
              let rawModes = readValue(displayObj, "availableModes") as? [NSObject] else { return nil }

        let compatible = rawModes.compactMap { obj -> (object: NSObject, mode: LeafDisplayColorMode)? in
            guard let m = makeColorMode(obj), current.sameTiming(as: m) else { return nil }
            return (obj, m)
        }.sorted { LeafDisplayColorMode.menuOrder($0.mode, $1.mode) }
        return ColorModeContext(display: displayObj, current: current, compatibleModes: compatible)
    }

    private func makeColorMode(_ object: NSObject) -> LeafDisplayColorMode? {
        guard let id = (readValue(object, "internalRepresentation") as? NSNumber)?.uint64Value,
              let width = (readValue(object, "width") as? NSNumber)?.intValue,
              let height = (readValue(object, "height") as? NSNumber)?.intValue,
              let refreshRate = (readValue(object, "refreshRate") as? NSNumber)?.doubleValue,
              let bitDepth = (readValue(object, "bitDepth") as? NSNumber)?.intValue,
              let colorMode = readValue(object, "colorMode") as? String,
              let hdrMode = readValue(object, "hdrMode") as? String else { return nil }
        return LeafDisplayColorMode(
            id: id,
            width: width,
            height: height,
            refreshRate: refreshRate,
            bitDepth: bitDepth,
            colorMode: colorMode,
            hdrMode: hdrMode,
            isVRR: (readValue(object, "isVRR") as? NSNumber)?.boolValue ?? false
        )
    }

    private func readValue(_ object: NSObject, _ key: String) -> Any? {
        let direct = NSSelectorFromString(key)
        let boolGetter = NSSelectorFromString("is\(key.prefix(1).uppercased())\(key.dropFirst())")
        guard object.responds(to: direct) || object.responds(to: boolGetter) else { return nil }
        return object.value(forKey: key)
    }
}

// MARK: - Software Image Adjustment (Gamma, Contrast, Gain, Color Temp, Invert)

struct LeafGammaAdjustment: Codable, Equatable, Sendable {
    var contrast: Double = 0
    var gammaVal: Double = 0
    var gain: Double = 0
    var colorTemperature: Double = 0
    var isInverted: Bool = false

    var isNeutral: Bool {
        contrast == 0 && gammaVal == 0 && gain == 0 && colorTemperature == 0 && !isInverted
    }
}

/// Applies per-display software image adjustments via CoreGraphics transfer tables,
/// cooperating with software dimming and resetting cleanly on termination.
/// Adapted from Crisp (MIT License, github.com/didriksg/Crisp).
@MainActor
final class LeafGammaService: ObservableObject {
    static let shared = LeafGammaService()

    @Published private(set) var adjustments: [CGDirectDisplayID: LeafGammaAdjustment] = [:]

    private var activeTable: [CGDirectDisplayID: LeafGammaAdjustment] = [:]
    private var profileObservers: [NSObjectProtocol] = []

    private init() {
        let names = [
            kColorSyncDeviceProfilesNotification,
            kColorSyncDisplayDeviceProfilesNotification
        ].compactMap { $0?.takeUnretainedValue() as String? }
        for name in names {
            profileObservers.append(
                DistributedNotificationCenter.default().addObserver(
                    forName: Notification.Name(name),
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.reapplyAll()
                    }
                }
            )
        }
    }

    func adjustment(for displayID: CGDirectDisplayID) -> LeafGammaAdjustment {
        if let live = adjustments[displayID] { return live }
        if let saved = loadSaved(for: displayID) {
            adjustments[displayID] = saved
            return saved
        }
        return LeafGammaAdjustment()
    }

    func hasActiveAdjustment(for displayID: CGDirectDisplayID) -> Bool {
        guard let adj = activeTable[displayID] else { return false }
        return !adj.isNeutral
    }

    func set(_ adjustment: LeafGammaAdjustment, for displayID: CGDirectDisplayID) {
        adjustments[displayID] = adjustment
        if adjustment.isNeutral {
            clearSaved(for: displayID)
            resetSingleDisplay(displayID)
        } else {
            save(adjustment, for: displayID)
            activeTable[displayID] = adjustment
            applyTable(adjustment, for: displayID)
        }
    }

    func resetSingleDisplay(_ displayID: CGDirectDisplayID) {
        adjustments[displayID] = LeafGammaAdjustment()
        clearSaved(for: displayID)
        activeTable.removeValue(forKey: displayID)

        if let factor = LeafDisplayControlService.shared.currentSoftwareBrightnessFactor(for: displayID) {
            LeafDisplayControlService.shared.applySoftwareTransferFactor(factor, for: displayID)
            return
        }
        writeIdentityTable(for: displayID)
    }

    func reapply(for displayID: CGDirectDisplayID) {
        guard let adj = activeTable[displayID], !adj.isNeutral else { return }
        applyTable(adj, for: displayID)
    }

    func reapplyOrReset(for displayID: CGDirectDisplayID) {
        if hasActiveAdjustment(for: displayID) {
            reapply(for: displayID)
        } else {
            writeIdentityTable(for: displayID)
        }
    }

    func reapplySavedIfNeeded(for displayID: CGDirectDisplayID) {
        guard let saved = loadSaved(for: displayID), !saved.isNeutral else { return }
        adjustments[displayID] = saved
        activeTable[displayID] = saved
        applyTable(saved, for: displayID)
    }

    func prepareForTermination() {
        let ids = Array(activeTable.keys)
        activeTable.removeAll()
        for id in ids {
            writeIdentityTable(for: id)
        }
    }

    private func reapplyAll() {
        for id in Array(activeTable.keys) { reapply(for: id) }
    }

    private func writeIdentityTable(for displayID: CGDirectDisplayID) {
        let size = 256
        var r = (0..<size).map { CGGammaValue($0) / CGGammaValue(size - 1) }
        var g = r
        var b = r
        CGSetDisplayTransferByTable(displayID, UInt32(size), &r, &g, &b)
    }

    private func applyTable(_ adj: LeafGammaAdjustment, for displayID: CGDirectDisplayID) {
        let gammaExp = pow(2.0, -adj.gammaVal / 100.0)
        let globalGain = max(0.0, 1.0 + adj.gain / 100.0)
        let (tempR, tempG, tempB) = Self.colorTempFactors(adj.colorTemperature)
        let contrastShift = adj.contrast / 250.0

        var rLo = -contrastShift
        var gLo = -contrastShift
        var bLo = -contrastShift
        var rHi = globalGain * tempR + contrastShift
        var gHi = globalGain * tempG + contrastShift
        var bHi = globalGain * tempB + contrastShift

        if adj.isInverted {
            swap(&rLo, &rHi)
            swap(&gLo, &gHi)
            swap(&bLo, &bHi)
        }

        let brightnessFactor = max(0.05, LeafDisplayControlService.shared.currentSoftwareBrightnessFactor(for: displayID) ?? 1.0)
        rHi *= brightnessFactor
        gHi *= brightnessFactor
        bHi *= brightnessFactor
        let cap = max(1.0, brightnessFactor)

        let size = 256
        var red = [CGGammaValue](repeating: 0, count: size)
        var green = [CGGammaValue](repeating: 0, count: size)
        var blue = [CGGammaValue](repeating: 0, count: size)
        for i in 0..<size {
            let input = Double(i) / Double(size - 1)
            let p = pow(input, gammaExp)
            red[i] = CGGammaValue(max(0.0, min(cap, rLo + (rHi - rLo) * p)))
            green[i] = CGGammaValue(max(0.0, min(cap, gLo + (gHi - gLo) * p)))
            blue[i] = CGGammaValue(max(0.0, min(cap, bLo + (bHi - bLo) * p)))
        }
        CGSetDisplayTransferByTable(displayID, UInt32(size), &red, &green, &blue)
    }

    nonisolated static func colorTempFactors(_ sliderValue: Double) -> (r: Double, g: Double, b: Double) {
        guard sliderValue != 0 else { return (1, 1, 1) }
        let kelvin = sliderValue > 0
            ? 6500.0 - sliderValue / 100.0 * 4500.0
            : 6500.0 - sliderValue / 100.0 * 5500.0
        let (r, g, b) = kelvinToRGB(kelvin)
        let (rN, gN, bN) = kelvinToRGB(6500.0)
        return (rN > 0 ? r / rN : r, gN > 0 ? g / gN : g, bN > 0 ? b / bN : b)
    }

    private nonisolated static func kelvinToRGB(_ kelvin: Double) -> (Double, Double, Double) {
        let temp = max(1000.0, min(40000.0, kelvin)) / 100.0
        let r = temp <= 66 ? 1.0 : max(0, min(1, 1.292936186 * pow(temp - 60, -0.1332047592)))
        let g = temp <= 66
            ? max(0, min(1, 0.390081579 * log(temp) - 0.631841444))
            : max(0, min(1, 1.129890861 * pow(temp - 60, -0.0755148492)))
        let b: Double = temp >= 66 ? 1.0 : (temp <= 19 ? 0.0 : max(0, min(1, 0.543206789 * log(temp - 10) - 1.196254089)))
        return (r, g, b)
    }

    private func persistenceKey(for displayID: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let str = CFUUIDCreateString(nil, uuid) as String? else { return nil }
        return "leaf.display.gamma.\(str)"
    }

    private func save(_ adj: LeafGammaAdjustment, for displayID: CGDirectDisplayID) {
        guard let key = persistenceKey(for: displayID),
              let data = try? JSONEncoder().encode(adj) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    private func loadSaved(for displayID: CGDirectDisplayID) -> LeafGammaAdjustment? {
        guard let key = persistenceKey(for: displayID),
              let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(LeafGammaAdjustment.self, from: data)
    }

    private func clearSaved(for displayID: CGDirectDisplayID) {
        guard let key = persistenceKey(for: displayID) else { return }
        UserDefaults.standard.removeObject(forKey: key)
    }
}

// MARK: - Notch Hiding Geometry & Twin Mode Matcher

/// Identifies notched MacBook panels and finds the 16:10 letterboxed twin mode that hides the notch.
/// Adapted from Crisp (MIT License, github.com/didriksg/Crisp).
enum LeafNotchHider {
    static func nativeAspect(for display: DisplayScaleDisplay) -> Double {
        let unscaled = display.availableModes.filter { $0.pixelWidth == $0.width && $0.pixelHeight == $0.height }
        let candidates = unscaled.isEmpty ? display.availableModes : unscaled
        guard let largest = candidates.max(by: { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }),
              largest.height > 0 else { return 0 }
        return Double(largest.width) / Double(largest.height)
    }

    static func isNotchedPanelAspect(_ nativeAspect: Double) -> Bool {
        let sixteenTen = 16.0 / 10.0
        return nativeAspect > 1 && (sixteenTen - nativeAspect) / sixteenTen >= 0.02
    }

    static func matchesNativeAspect(width: Int, height: Int, nativeAspect: Double) -> Bool {
        guard height > 0, nativeAspect > 0 else { return false }
        return abs(Double(width) / Double(height) - nativeAspect) / nativeAspect < 0.02
    }

    static func isSupported(for display: DisplayScaleDisplay) -> Bool {
        guard display.isBuiltIn else { return false }
        let aspect = nativeAspect(for: display)
        guard isNotchedPanelAspect(aspect), let current = display.currentMode else { return false }
        let currentlyHidden = !matchesNativeAspect(width: current.width, height: current.height, nativeAspect: aspect)
        return targetMode(for: display, hideNotch: !currentlyHidden) != nil
    }

    static func isNotchHidden(for display: DisplayScaleDisplay) -> Bool {
        guard display.isBuiltIn, let current = display.currentMode else { return false }
        let aspect = nativeAspect(for: display)
        guard isNotchedPanelAspect(aspect) else { return false }
        return !matchesNativeAspect(width: current.width, height: current.height, nativeAspect: aspect)
    }

    static func targetMode(for display: DisplayScaleDisplay, hideNotch: Bool) -> DisplayScaleMode? {
        guard display.isBuiltIn, let current = display.currentMode else { return nil }
        let aspect = nativeAspect(for: display)
        guard isNotchedPanelAspect(aspect) else { return nil }
        return display.availableModes
            .filter {
                $0.isHiDPI == current.isHiDPI
                    && matchesNativeAspect(width: $0.width, height: $0.height, nativeAspect: aspect) != hideNotch
            }
            .min { a, b in
                let dwA = abs(a.width - current.width)
                let dwB = abs(b.width - current.width)
                if dwA != dwB { return dwA < dwB }
                let sameRefreshA = a.refreshLabel == current.refreshLabel
                let sameRefreshB = b.refreshLabel == current.refreshLabel
                if sameRefreshA != sameRefreshB { return sameRefreshA }
                return a.number < b.number
            }
    }
}
