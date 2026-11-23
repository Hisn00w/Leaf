import AppKit
import SwiftUI

/// Keeps window ownership weak so hiding the app doesn't introduce a new
/// long-lived owner for its views. The preference survives normal restarts.
@MainActor
final class MenuBarOnlyController {
    static let shared = MenuBarOnlyController()
    static let storageKey = "leaf.menuBarOnly"
    private let windows = NSHashTable<NSWindow>.weakObjects()
    var createMainWindow: (() -> NSWindow)?
    private var standaloneWindow: NSWindow?
    private var closeObserver: NSObjectProtocol?
    private var allowsMainWindow = !UserDefaults.standard.bool(forKey: storageKey)
    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.storageKey) }

    func configureAtLaunch() {
        if closeObserver == nil {
            closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] notification in
                guard let window = notification.object as? NSWindow else { return }
                Task { @MainActor [weak self] in
                    if self?.standaloneWindow === window { self?.standaloneWindow = nil }
                }
            }
        }
        apply(isEnabled)
    }

    func openMainWindow() {
        allowsMainWindow = true
        if showExistingMainWindow() { return }
        guard let window = createMainWindow?() else { return }
        standaloneWindow = window
        register(window)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        maintainActivationPolicy()
    }

    private func maintainActivationPolicy() {
        NSApp.setActivationPolicy(isEnabled ? .accessory : .regular)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            NSApp.setActivationPolicy(self.isEnabled ? .accessory : .regular)
        }
    }

    func apply(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Self.storageKey)
        allowsMainWindow = !enabled
        if enabled {
            UserDefaults.standard.set(true, forKey: "showMenuBarItem")
            StatusBarItemController.shared.setVisible(true)
            windows.allObjects.forEach { $0.orderOut(nil) }
        }
        NSApp.setActivationPolicy(enabled ? .accessory : .regular)
        if !enabled { _ = showExistingMainWindow() }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isEnabled == enabled else { return }
            NSApp.setActivationPolicy(enabled ? .accessory : .regular)
            if enabled && !self.allowsMainWindow {
                self.windows.allObjects.forEach { $0.orderOut(nil) }
            }
        }
    }

    func register(_ window: NSWindow) {
        windows.add(window)
        if isEnabled && !allowsMainWindow {
            window.orderOut(nil)
            // SwiftUI can finish restoring a scene after its hosting view mounts.
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, self.isEnabled, !self.allowsMainWindow else { return }
                window?.orderOut(nil)
            }
        }
    }

    /// Returns false only when the SwiftUI scene needs to be created explicitly.
    @discardableResult
    func showExistingMainWindow() -> Bool {
        allowsMainWindow = true
        guard let window = windows.allObjects.first else { return false }
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        maintainActivationPolicy()
        return true
    }
}

struct MainWindowRegistration: NSViewRepresentable {
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {}
    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { MenuBarOnlyController.shared.register(window) }
        }
    }
}

extension Scene {
    func leafLaunchBehavior(menuBarOnly: Bool) -> some Scene {
        let scene: any Scene
        if #available(macOS 15, *) {
            scene = self.defaultLaunchBehavior(menuBarOnly ? .suppressed : .automatic)
                .restorationBehavior(menuBarOnly ? .disabled : .automatic)
        } else {
            scene = self
        }
        // SceneBuilder supports availability erasure, but not an if/else with
        // different scene types. Both paths still declare exactly one scene.
        return SceneBuilder.buildOptional(SceneBuilder.buildLimitedAvailability(scene))
    }
}
