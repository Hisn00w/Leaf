import AppKit
import Combine
import SwiftUI

enum ScreenUtilityMode: Equatable {
    case pixelRefresh
    case inspection
}

@MainActor
final class ScreenUtilityController: ObservableObject {
    @Published private(set) var mode: ScreenUtilityMode?
    @Published private(set) var inspectionIndex = 0

    private var windows: [ScreenUtilityWindow] = []
    private var keyMonitor: Any?

    var isPixelRefreshActive: Bool { mode == .pixelRefresh }
    var isInspectionActive: Bool { mode == .inspection }

    func startPixelRefresh() { start(.pixelRefresh) }
    func startInspection() { start(.inspection) }

    func advanceInspection(_ amount: Int = 1) {
        guard mode == .inspection else { return }
        inspectionIndex = (inspectionIndex + amount + ScreenUtilityPalette.colors.count) % ScreenUtilityPalette.colors.count
    }

    func stop() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        windows.forEach { $0.orderOut(nil); $0.close() }
        windows = []
        mode = nil
    }

    private func start(_ newMode: ScreenUtilityMode) {
        guard mode == nil, !NSScreen.screens.isEmpty else { return }
        mode = newMode
        inspectionIndex = 0
        NSApp.activate(ignoringOtherApps: true)

        windows = NSScreen.screens.map { screen in
            let window = ScreenUtilityWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.backgroundColor = .black
            window.isOpaque = true
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            window.keyHandler = { [weak self] keyCode in
                switch keyCode {
                case 53: self?.stop()
                case 123 where self?.mode == .inspection: self?.advanceInspection(-1)
                case 124 where self?.mode == .inspection: self?.advanceInspection(1)
                default: break
                }
            }
            window.contentView = NSHostingView(rootView: ScreenUtilityOverlay(controller: self))
            window.makeKeyAndOrderFront(nil)
            return window
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            switch event.keyCode {
            case 53:
                Task { @MainActor in self.stop() }
                return nil
            case 123 where self.mode == .inspection:
                Task { @MainActor in self.advanceInspection(-1) }
                return nil
            case 124 where self.mode == .inspection:
                Task { @MainActor in self.advanceInspection(1) }
                return nil
            default: return event
            }
        }
    }
}

@MainActor
private final class ScreenUtilityWindow: NSWindow {
    var keyHandler: ((UInt16) -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        keyHandler?(event.keyCode)
        if event.keyCode != 53 && event.keyCode != 123 && event.keyCode != 124 {
            super.keyDown(with: event)
        }
    }
}

private enum ScreenUtilityPalette {
    static let colors: [(name: String, color: Color)] = [
        ("白色", .white),
        ("黑色", .black),
        ("红色", Color(red: 0.92, green: 0.10, blue: 0.12)),
        ("绿色", Color(red: 0.10, green: 0.72, blue: 0.28)),
        ("蓝色", Color(red: 0.10, green: 0.32, blue: 0.95)),
        ("灰色", Color(red: 0.48, green: 0.50, blue: 0.52))
    ]
}

@MainActor
private struct ScreenUtilityOverlay: View {
    @ObservedObject var controller: ScreenUtilityController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if controller.isPixelRefreshActive {
                let interval = reduceMotion ? 2.0 : 0.5
                TimelineView(.periodic(from: Date(), by: interval)) { timeline in
                    let index = Int(timeline.date.timeIntervalSinceReferenceDate / interval) % ScreenUtilityPalette.colors.count
                    ScreenUtilityPalette.colors[index].color
                }
            } else {
                ScreenUtilityPalette.colors[controller.inspectionIndex].color
            }
        }
        .ignoresSafeArea()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            VStack(spacing: 6) {
                if controller.isPixelRefreshActive {
                    Text(tr("屏幕刷新"))
                    Text(tr("缓慢循环纯色，尝试唤醒卡住的像素"))
                } else {
                    Text(tr("屏幕颜色检查") + " · " + tr(ScreenUtilityPalette.colors[controller.inspectionIndex].name))
                    Text(tr("点击屏幕或使用左右方向键切换颜色"))
                }
                Button(tr("退出 · Esc")) { controller.stop() }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.white.opacity(0.14), in: Capsule())
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.top, 24)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if controller.isInspectionActive { controller.advanceInspection() }
        }
    }
}
