import AppKit
import ApplicationServices
import Combine
import IOKit.pwr_mgt
import SwiftUI

enum AwakeMode: String, CaseIterable, Identifiable {
    case display, system
    var id: String { rawValue }
    @MainActor var title: String { tr(self == .display ? "屏幕与任务" : "仅任务") }
}

@MainActor
final class KeepAwakeController: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var deadline: Date?
    @Published private(set) var mode: AwakeMode = .display
    @Published private(set) var message: String?
    private(set) var assertionIDs: [IOPMAssertionID] = []
    private var timer: Timer?

    deinit {
        timer?.invalidate()
        assertionIDs.forEach { IOPMAssertionRelease($0) }
    }

    func start(duration: TimeInterval?, mode: AwakeMode = .display) {
        guard duration == nil || (duration!.isFinite && duration! > 0) else { return }
        let types = mode == .display
            ? [kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionTypePreventUserIdleDisplaySleep]
            : [kIOPMAssertionTypePreventUserIdleSystemSleep]
        var acquired: [IOPMAssertionID] = []
        for type in types {
            var identifier: IOPMAssertionID = 0
            let status = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Leaf keep awake" as CFString, &identifier)
            guard status == kIOReturnSuccess else {
                acquired.forEach { IOPMAssertionRelease($0) }
                message = String(format: tr("无法保持常亮：%d"), status)
                return
            }
            acquired.append(identifier)
        }
        stop()
        assertionIDs = acquired
        self.mode = mode
        isActive = true
        message = nil
        deadline = duration.map { Date().addingTimeInterval($0) }
        if let duration {
            timer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.stop() }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        assertionIDs.forEach { IOPMAssertionRelease($0) }
        assertionIDs = []
        deadline = nil
        isActive = false
    }
}

struct EjectableVolume: Identifiable {
    let url: URL
    let name: String
    var id: URL { url }
}

@MainActor
final class VolumeEjectController: ObservableObject {
    @Published private(set) var volumes: [EjectableVolume] = []
    @Published private(set) var isEjecting = false
    @Published private(set) var message: String?

    func refresh() {
        let keys: Set<URLResourceKey> = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeLocalizedNameKey]
        volumes = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? [])
            .compactMap { url in
                guard let values = try? url.resourceValues(forKeys: keys),
                      values.volumeIsInternal != true,
                      values.volumeIsEjectable == true || values.volumeIsRemovable == true else { return nil }
                return EjectableVolume(url: url, name: values.volumeLocalizedName ?? url.lastPathComponent)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func eject(_ requested: [EjectableVolume]) async {
        guard !isEjecting else { return }
        refresh()
        let mounted = Set(volumes.map(\.url))
        let targets = requested.filter { mounted.contains($0.url) }
        guard !targets.isEmpty else { return }
        isEjecting = true
        defer { isEjecting = false; refresh() }
        var failures: [String] = []
        for volume in targets {
            refresh()
            guard volumes.contains(where: { $0.url == volume.url }) else { continue }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: volume.url)
                }.value
            } catch { failures.append(volume.name + ": " + error.localizedDescription) }
        }
        message = failures.isEmpty ? tr("磁盘已推出。") : failures.joined(separator: "\n")
    }
}

private func screenCleaningEvent(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ context: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let context else { return Unmanaged.passUnretained(event) }
    let controller = Unmanaged<ScreenCleaningController>.fromOpaque(context).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        Task { @MainActor in controller.reenableTap() }
        return Unmanaged.passUnretained(event)
    }
    if type == .keyDown && event.getIntegerValueField(.keyboardEventKeycode) == 53 {
        Task { @MainActor in controller.stop() }
    }
    return nil
}

@MainActor
final class ScreenCleaningController: ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var deadline: Date?
    @Published private(set) var message: String?
    private var windows: [NSWindow] = []
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var timer: Timer?

    func start(duration: TimeInterval? = 120) {
        guard !isActive, duration == nil || (duration!.isFinite && duration! > 0) else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            message = tr("请先在系统设置中允许 Leaf 使用辅助功能，再启动清洁屏幕。")
            return
        }
        let events: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel]
        let mask = events.reduce(CGEventMask(1) << 14) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                         eventsOfInterest: mask, callback: screenCleaningEvent,
                                         userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            message = tr("无法锁定输入，请检查辅助功能权限。")
            return
        }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        guard let source else { CFMachPortInvalidate(tap); self.tap = nil; return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        deadline = duration.map { Date().addingTimeInterval($0) }
        isActive = true
        message = nil
        for screen in NSScreen.screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.backgroundColor = .black
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ScreenCleaningOverlay(controller: self))
            window.orderFrontRegardless()
            windows.append(window)
        }
        if let duration {
            timer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.stop() }
            }
        }
    }

    func reenableTap() { if let tap { CGEvent.tapEnable(tap: tap, enable: true) } }

    func stop() {
        timer?.invalidate(); timer = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil; source = nil
        windows.forEach { $0.close() }; windows = []
        deadline = nil; isActive = false
    }
}

private struct ScreenCleaningOverlay: View {
    @ObservedObject var controller: ScreenCleaningController
    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Text(tr("屏幕与键盘已锁定，按 Esc 退出。"))
            if let deadline = controller.deadline { Text(deadline, style: .timer).monospacedDigit() }
        }
        .font(.system(size: 15)).foregroundStyle(.white.opacity(0.65))
        .padding(40).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
    }
}

struct SystemToolControls: View {
    @EnvironmentObject private var awake: KeepAwakeController
    @EnvironmentObject private var screen: ScreenCleaningController
    @EnvironmentObject private var eject: VolumeEjectController
    @AppStorage("leaf.awakeMode") private var awakeMode = AwakeMode.display.rawValue
    @AppStorage("leaf.cleanScreenSeconds") private var cleaningSeconds = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Menu {
                    ForEach([15, 30, 60, 120], id: \.self) { minutes in
                        Button(String(format: tr("%d 分钟"), minutes)) {
                            awake.start(duration: Double(minutes * 60), mode: AwakeMode(rawValue: awakeMode) ?? .display)
                        }
                    }
                    Button(tr("一直保持")) { awake.start(duration: nil, mode: AwakeMode(rawValue: awakeMode) ?? .display) }
                    if awake.isActive { Divider(); Button(tr("停止常亮")) { awake.stop() } }
                } label: {
                    Label(tr("常亮"), systemImage: awake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                }
                .menuStyle(.borderlessButton).fixedSize()

                Button {
                    if screen.isActive { screen.stop() } else { screen.start(duration: cleaningSeconds == 0 ? nil : Double(cleaningSeconds)) }
                } label: { Label(tr("清洁屏幕"), systemImage: "display") }.buttonStyle(.plain)

                Menu {
                    if eject.volumes.isEmpty { Text(tr("没有可推出的磁盘")) }
                    ForEach(eject.volumes) { volume in
                        Button(volume.name) { Task { await eject.eject([volume]) } }
                    }
                    if eject.volumes.count > 1 {
                        Divider()
                        Button(tr("全部推出")) { Task { await eject.eject(eject.volumes) } }
                    }
                } label: { Label(tr("推出"), systemImage: "eject") }
                    .menuStyle(.borderlessButton).fixedSize().disabled(eject.isEjecting)
            }
            .font(.system(size: 12))
            if awake.isActive {
                HStack(spacing: 5) {
                    Text(tr("已开启常亮"))
                    if let deadline = awake.deadline { Text(deadline, style: .timer).monospacedDigit() }
                }.font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            }
            if let message = screen.message ?? eject.message ?? awake.message {
                Text(message).font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { eject.refresh() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in eject.refresh() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in eject.refresh() }
    }
}

struct SystemToolPreferences: View {
    @AppStorage("leaf.awakeMode") private var awakeMode = AwakeMode.display.rawValue
    @AppStorage("leaf.cleanScreenSeconds") private var cleaningSeconds = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("工具")).font(.system(size: 14, weight: .semibold))
            HStack {
                Text(tr("常亮模式")).font(.system(size: 12))
                Spacer()
                LeafSelect(
                    label: tr("常亮模式"),
                    selection: $awakeMode,
                    choices: AwakeMode.allCases.map { LeafChoice(id: $0.rawValue, title: $0.title) }
                )
            }
            HStack {
                Text(tr("清洁屏幕时长")).font(.system(size: 12))
                Spacer()
                LeafSelect(
                    label: tr("清洁屏幕时长"),
                    selection: $cleaningSeconds,
                    choices: [60, 120, 300].map { LeafChoice(id: $0, title: String(format: tr("%d 分钟"), $0 / 60)) }
                        + [LeafChoice(id: 0, title: tr("手动退出"))]
                )
            }
            SystemToolControls()
            Text(tr("常亮会阻止闲置休眠；清洁屏幕需要辅助功能权限，按 Esc 或等待计时结束即可退出。"))
                .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            Button(tr("打开辅助功能设置")) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
            }.buttonStyle(.plain).font(.system(size: 11))
        }
        .padding(16).background(ForestPalette.card, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(ForestPalette.border, lineWidth: 1))
    }
}
