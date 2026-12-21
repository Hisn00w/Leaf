import AppKit
import SwiftUI

@main
struct LeafApp: App {
    @NSApplicationDelegateAdaptor(LeafApplicationDelegate.self) private var appDelegate
    // App protocol values are recreated as SwiftUI updates its scene graph.
    // Keep the long-lived controllers outside that value so rebuilding a scene
    // can never start duplicate telemetry timers.
    private let services: AppServices
    private let startsMenuBarOnly: Bool
    @AppStorage("leaf.appearance") private var appearanceRaw = AppAppearanceMode.dark.rawValue

    private var preferredColorScheme: ColorScheme? {
        AppAppearanceMode(rawValue: appearanceRaw)?.colorScheme
    }

    init() {
        // Packaging smoke test. Exit before starting services or touching hardware.
        if CommandLine.arguments.dropFirst().elementsEqual(["--verify-launch"]) {
            print("Leaf launch check passed")
            exit(0)
        }
        FanCommandLine.performIfRequested()
        services = AppServices.shared
        startsMenuBarOnly = UserDefaults.standard.bool(forKey: MenuBarOnlyController.storageKey)
    }
    var body: some Scene {
        WindowGroup("Leaf", id: "main") {
            root
        }
        .defaultSize(
            width: LeafWindowLayout.defaultSize.width,
            height: LeafWindowLayout.defaultSize.height
        )
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .leafLaunchBehavior(menuBarOnly: startsMenuBarOnly)
    }

    private var root: some View { LeafMainContent(services: services) }
}

private struct LeafMainContent: View {
    let services: AppServices
    @AppStorage(AppAppearanceMode.storageKey) private var appearanceRaw = AppAppearanceMode.dark.rawValue
    private var appearanceMode: AppAppearanceMode {
        AppAppearanceMode(rawValue: appearanceRaw) ?? .dark
    }
    var body: some View {
        RootView()
            .environmentObject(services.model)
            .environmentObject(services.navigation)
            .environmentObject(LanguageStore.shared)
            .environmentObject(services.awake)
            .environmentObject(services.clamshellAwake)
            .environmentObject(services.screenCleaning)
            .environmentObject(services.screenUtility)
            .environmentObject(services.volumeEject)
            .frame(
                minWidth: LeafWindowLayout.minimumSize.width,
                minHeight: LeafWindowLayout.minimumSize.height,
                alignment: .topLeading
            )
            .modifier(PreferredAppearance(mode: appearanceMode))
            .background(MainWindowRegistration())
    }
}

@MainActor
private final class LeafApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppAppearanceMode.stored.applyToApplication()
        LeafUpdater.shared.start()
        StatusBarItemController.shared.configure(services: AppServices.shared)
        MenuBarOnlyController.shared.createMainWindow = {
            LeafHostingWindow.make(rootView: LeafMainContent(services: AppServices.shared))
        }
        MenuBarOnlyController.shared.configureAtLaunch()
        ProtectionIndicatorHider.shared.startIfEnabled()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { MenuBarOnlyController.shared.openMainWindow() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        let services = AppServices.shared
        services.model.restoreFanDriveOnQuit()
        services.awake.stop()
        services.clamshellAwake.stopForTermination()
        services.screenCleaning.stop()
        services.screenUtility.stop()
        LeafDisplayControlService.shared.prepareForTermination()
        LeafGammaService.shared.prepareForTermination()
        ProtectionIndicatorHider.shared.handleApplicationWillTerminate()
    }
}

/// Use AppKit's stable status item instead of a second SwiftUI scene. On macOS
/// 27, the window-style MenuBarExtra scene can repeatedly invalidate the main
/// window's scene graph while the app is responding to clicks.
@MainActor
final class StatusBarItemController: NSObject {
    static let shared = StatusBarItemController()

    private var services: AppServices?
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var localClickMonitor: Any?
    private var globalClickMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?

    fileprivate func configure(services: AppServices) {
        self.services = services
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 388, height: 460)
        installPopoverDismissalMonitors()
        setVisible(UserDefaults.standard.object(forKey: "showMenuBarItem") as? Bool ?? true)
    }

    private func installPopoverDismissalMonitors() {
        guard localClickMonitor == nil else { return }
        let mouseDowns: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseDowns) { [weak self] event in
            let location = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.closePopoverIfClickOutside(at: location)
            }
            return event
        }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseDowns) { [weak self] _ in
            let location = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.closePopoverIfClickOutside(at: location)
            }
        }
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: NSApp,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopoverIfShown()
            }
        }
    }

    private func closePopoverIfClickOutside(at location: NSPoint) {
        guard popover.isShown else { return }
        if let popoverFrame = popover.contentViewController?.view.window?.frame,
           popoverFrame.contains(location) { return }
        if let button = statusItem?.button, let window = button.window {
            let buttonFrame = window.convertToScreen(button.convert(button.bounds, to: nil))
            if buttonFrame.contains(location) { return }
        }
        popover.performClose(nil)
    }

    private func closePopoverIfShown() {
        guard popover.isShown else { return }
        popover.performClose(nil)
    }

    func dismissPanel() { popover.performClose(nil) }

    func setVisible(_ visible: Bool) {
        let visible = visible || UserDefaults.standard.bool(forKey: MenuBarOnlyController.storageKey)
        guard visible else {
            popover.performClose(nil)
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            return
        }
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "leaf.fill", accessibilityDescription: "Leaf")
            button.image?.isTemplate = true
            button.toolTip = "Leaf"
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        statusItem = item
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            let maximumHeight = maximumPanelHeight(for: button.window?.screen ?? NSScreen.main)
            let initialHeight = min(460, maximumHeight)
            popover.contentSize = NSSize(width: 388, height: initialHeight)
            if let services {
                services.model.refreshAccessoryBatteriesIfNeeded()
                let host = StatusBarPanelHost(services: services, maximumHeight: maximumHeight) { [weak self] height in
                    guard let self, abs(self.popover.contentSize.height - height) > 1 else { return }
                    self.popover.contentSize = NSSize(width: 388, height: height)
                }
                if let controller = popover.contentViewController as? NSHostingController<StatusBarPanelHost> {
                    controller.rootView = host
                } else {
                    popover.contentViewController = NSHostingController(rootView: host)
                }
            }
            // The popover window material follows the system appearance unless
            // the window itself carries one; NSApp.appearance does not reach
            // popovers, so mirror the stored mode onto the panel window.
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.appearance = AppAppearanceMode.stored.nsAppearance
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func maximumPanelHeight(for screen: NSScreen?) -> CGFloat {
        let available = screen?.visibleFrame.height ?? 900
        return max(220, min(800, available - 40))
    }
}

@MainActor
private struct StatusBarPanelHost: View {
    let services: AppServices
    let maximumHeight: CGFloat
    let onHeightChange: @MainActor (CGFloat) -> Void
    @State private var contentHeight: CGFloat = 460
    @AppStorage(AppAppearanceMode.storageKey) private var appearanceRaw = AppAppearanceMode.dark.rawValue

    private var appearanceMode: AppAppearanceMode {
        AppAppearanceMode(rawValue: appearanceRaw) ?? .dark
    }

    var body: some View {
        ScrollView(.vertical) {
            MenuBarPanel()
                .fixedSize(horizontal: false, vertical: true)
                .environmentObject(services.model)
                .environmentObject(LanguageStore.shared)
                .environmentObject(services.awake)
                .environmentObject(services.screenCleaning)
                .environmentObject(services.screenUtility)
                .environmentObject(services.volumeEject)
                .modifier(PreferredAppearance(mode: appearanceMode))
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: MenuPanelHeightPreferenceKey.self, value: proxy.size.height)
                    }
                }
                .background(MenuPanelOverlayScroller())
        }
        .frame(width: 388, height: min(maximumHeight, contentHeight))
        .onPreferenceChange(MenuPanelHeightPreferenceKey.self) { measuredHeight in
            guard measuredHeight.isFinite, measuredHeight > 0 else { return }
            let fittedHeight = min(maximumHeight, max(220, measuredHeight))
            guard abs(contentHeight - fittedHeight) > 1 else { return }
            contentHeight = fittedHeight
            onHeightChange(fittedHeight)
        }
    }
}

/// Apply only to the status panel; honor scrolling without the legacy gutter
/// even when macOS's global scroll bar preference is set to Always.
private struct MenuPanelOverlayScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> ScrollerAnchor { ScrollerAnchor() }
    func updateNSView(_ view: ScrollerAnchor, context: Context) { view.configureLater() }

    final class ScrollerAnchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configureLater()
        }
        func configureLater() {
            DispatchQueue.main.async { [weak self] in
                guard let scroll = self?.enclosingScrollView else { return }
                scroll.scrollerStyle = .overlay
                scroll.autohidesScrollers = true
                scroll.hasHorizontalScroller = false
                scroll.hasVerticalScroller = true
                scroll.drawsBackground = false
                scroll.verticalScroller?.controlSize = .mini
            }
        }
    }
}

private struct MenuPanelHeightPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Applying `preferredColorScheme(nil)` still publishes a scene preference.
/// That preference does not compare equal across updates, so the window host
/// schedules another transaction and the main thread never returns to events.
/// Syncing `NSApp.appearance` ensures AppKit-backed `ForestPalette` colors and
/// `LeafHostingWindow` windows resolve the chosen theme immediately.
private struct PreferredAppearance: ViewModifier {
    let mode: AppAppearanceMode

    func body(content: Content) -> some View {
        Group {
            if let scheme = mode.colorScheme {
                content.preferredColorScheme(scheme)
            } else {
                content
            }
        }
        .onAppear { mode.applyToApplication() }
        .onChange(of: mode) { _, newMode in
            newMode.applyToApplication()
        }
    }
}

@MainActor
private final class AppServices {
    static let shared = AppServices()

    let model = LeafModel()
    let navigation = AppNavigationState()
    let awake = KeepAwakeController()
    let clamshellAwake = ClamshellSleepController()
    let screenCleaning = ScreenCleaningController()
    let screenUtility = ScreenUtilityController()
    let volumeEject = VolumeEjectController()

    private init() {}
}
