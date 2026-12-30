import AppKit
import Combine
import SwiftUI

@main
struct LeafApp: App {
    @NSApplicationDelegateAdaptor(LeafApplicationDelegate.self) private var appDelegate
    // App protocol values are recreated as SwiftUI updates its scene graph.
    // Keep the long-lived controllers outside that value so rebuilding a scene
    // can never start duplicate telemetry timers.
    private let services: AppServices
    private let startsMenuBarOnly: Bool
    @AppStorage("leaf.appearance") private var appearanceRaw = AppAppearanceMode.defaultMode.rawValue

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
    @AppStorage(AppAppearanceMode.storageKey) private var appearanceRaw = AppAppearanceMode.defaultMode.rawValue
    @AppStorage(AppAppearanceMode.autoDarkStorageKey) private var autoDarkRaw = AppAppearanceMode.graphite.rawValue
    private var appearanceMode: AppAppearanceMode {
        AppAppearanceMode(rawValue: appearanceRaw) ?? .defaultMode
    }
    private var autoDarkMode: AppAppearanceMode {
        AppAppearanceMode(rawValue: autoDarkRaw) ?? .graphite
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
            .modifier(PreferredAppearance(mode: appearanceMode, autoDark: autoDarkMode))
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

/// Use AppKit's stable status items instead of a second SwiftUI scene. On macOS
/// 27, the window-style MenuBarExtra scene can repeatedly invalidate the main
/// window's scene graph while the app is responding to clicks.
@MainActor
final class StatusBarItemController: NSObject, NSPopoverDelegate {
    static let shared = StatusBarItemController()

    private var services: AppServices?
    private var leafStatusItem: NSStatusItem?
    private var metricsStatusItem: NSStatusItem?
    private var activeButton: NSStatusBarButton?
    private let popover = NSPopover()
    private var localClickMonitor: Any?
    private var globalClickMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?
    private var cancellables: Set<AnyCancellable> = []
    private var refreshScheduled = false
    private var lastMetricsRenderKey: String?

    fileprivate func configure(services: AppServices) {
        self.services = services
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentSize = NSSize(width: LeafMenuPanelLayout.width, height: 460)
        installPopoverDismissalMonitors()
        observeLiveData(for: services)
        refreshModuleItems()
    }

    private func observeLiveData(for services: AppServices) {
        services.model.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.scheduleModuleRefresh() }
            }
            .store(in: &cancellables)
        StatusBarSettingsStore.shared.objectWillChange
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.scheduleModuleRefresh() }
            }
            .store(in: &cancellables)
    }

    private func scheduleModuleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.refreshScheduled = false
            self?.refreshModuleItems()
        }
    }

    private var statusButtons: [NSStatusBarButton] {
        var buttons: [NSStatusBarButton] = []
        if let button = leafStatusItem?.button { buttons.append(button) }
        if let button = metricsStatusItem?.button { buttons.append(button) }
        return buttons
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
        for button in statusButtons {
            guard let window = button.window else { continue }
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
        refreshModuleItems()
    }

    private func syncLeafItem(hasMetrics: Bool) {
        let explicitLeaf = UserDefaults.standard.object(forKey: "showMenuBarItem") as? Bool ?? true
        // The leaf icon follows the user's setting. Only when no metrics item
        // can be shown does it stay as the fallback entry to the panel.
        let shouldShow = StatusBarItemVisibility.showsLeafIcon(explicitLeaf: explicitLeaf, hasMetrics: hasMetrics)
        guard shouldShow else {
            // Nothing to remove when the leaf is already hidden. Do not touch
            // the popover here: this method runs on every live data refresh.
            guard let item = leafStatusItem else { return }
            if let button = item.button, button === activeButton {
                activeButton = nil
                if popover.isShown { popover.performClose(nil) }
            }
            NSStatusBar.system.removeStatusItem(item)
            leafStatusItem = nil
            return
        }
        guard leafStatusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "Leaf.LeafIconItem"
        configureButton(item.button)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "leaf.fill", accessibilityDescription: "Leaf")
            button.image?.isTemplate = true
            button.toolTip = "Leaf"
            button.setAccessibilityLabel("Leaf")
        }
        leafStatusItem = item
    }

    private func configureButton(_ button: NSStatusBarButton?) {
        guard let button else { return }
        button.target = self
        button.action = #selector(togglePopover(_:))
    }

    func popoverDidClose(_ notification: Notification) {
        activeButton = nil
        clearStatusButtonHighlights()
    }

    /// AppKit can leave a status item button in its highlighted (selected pill)
    /// state after the popover closes or the image/length changes underneath
    /// the pointer. Never keep that state when no panel is being interacted
    /// with.
    private func clearStatusButtonHighlights() {
        for button in statusButtons where button.isHighlighted {
            button.highlight(false)
        }
    }

    private func createMetricsItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "Leaf.MetricsItem"
        configureButton(item.button)
        if let button = item.button {
            button.imagePosition = .imageOnly
            button.title = ""
        }
        metricsStatusItem = item
        return item
    }

    private func removeMetricsItem() {
        guard let item = metricsStatusItem else { return }
        metricsStatusItem = nil
        lastMetricsRenderKey = nil
        if let button = item.button, button === activeButton {
            activeButton = nil
            popover.performClose(nil)
        }
        NSStatusBar.system.removeStatusItem(item)
    }

    private func refreshModuleItems() {
        guard let services else { return }
        let snapshot = StatusBarSnapshot.live(from: services.model)
        let store = StatusBarSettingsStore.shared
        let layout = StatusBarLayout.layout(
            columns: store.columns,
            style: store.style,
            snapshot: snapshot
        )
        guard let layout else {
            removeMetricsItem()
            syncLeafItem(hasMetrics: false)
            return
        }
        let renderKey = layout.renderKey
            + "|\(store.style.fontSize.rawValue)|\(store.style.separator.rawValue)"
        if metricsStatusItem != nil, renderKey == lastMetricsRenderKey {
            syncLeafItem(hasMetrics: true)
            clearStatusButtonHighlights()
            return
        }
        guard let image = StatusBarImageRenderer.image(for: layout, style: store.style) else {
            removeMetricsItem()
            syncLeafItem(hasMetrics: false)
            return
        }
        lastMetricsRenderKey = renderKey
        let item = metricsStatusItem ?? createMetricsItem()
        guard let button = item.button else { return }
        let width = ceil(image.size.width) + 2
        if abs(item.length - width) > 0.5 {
            item.length = width
        }
        if button.image !== image {
            button.image = image
        }
        button.setAccessibilityLabel("Leaf \(layout.plainText)")
        button.toolTip = "Leaf: \(layout.plainText) · \(tr("点击打开 Leaf"))"
        syncLeafItem(hasMetrics: true)
        clearStatusButtonHighlights()
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = (sender as? NSStatusBarButton) ?? activeButton ?? leafStatusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        activeButton = button
        let maximumHeight = maximumPanelHeight(for: button.window?.screen ?? NSScreen.main)
        let initialHeight = min(460, maximumHeight)
        popover.contentSize = NSSize(width: LeafMenuPanelLayout.width, height: initialHeight)
        if let services {
            services.model.refreshAccessoryBatteriesIfNeeded()
            let host = StatusBarPanelHost(services: services, maximumHeight: maximumHeight) { [weak self] height in
                guard let self, abs(self.popover.contentSize.height - height) > 1 else { return }
                self.popover.contentSize = NSSize(width: LeafMenuPanelLayout.width, height: height)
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
        // Do not hand first responder to the first panel control when the
        // popover opens; otherwise it draws a focus ring around that card.
        popover.contentViewController?.view.window?.makeFirstResponder(nil)
        DispatchQueue.main.async { [weak self] in
            self?.clearStatusButtonHighlights()
        }
    }

    private func maximumPanelHeight(for screen: NSScreen?) -> CGFloat {
        let available = screen?.visibleFrame.height ?? 900
        return max(220, min(800, available - 40))
    }
}

enum StatusBarItemVisibility {
    /// The leaf icon is optional while the metrics item exists; without a
    /// metrics item it must remain so the menu panel stays reachable.
    static func showsLeafIcon(explicitLeaf: Bool, hasMetrics: Bool) -> Bool {
        explicitLeaf || !hasMetrics
    }
}

@MainActor
private struct StatusBarPanelHost: View {
    let services: AppServices
    let maximumHeight: CGFloat
    let onHeightChange: @MainActor (CGFloat) -> Void
    @State private var contentHeight: CGFloat = 460
    @AppStorage(AppAppearanceMode.storageKey) private var appearanceRaw = AppAppearanceMode.defaultMode.rawValue
    @AppStorage(AppAppearanceMode.autoDarkStorageKey) private var autoDarkRaw = AppAppearanceMode.graphite.rawValue

    private var appearanceMode: AppAppearanceMode {
        AppAppearanceMode(rawValue: appearanceRaw) ?? .defaultMode
    }
    private var autoDarkMode: AppAppearanceMode {
        AppAppearanceMode(rawValue: autoDarkRaw) ?? .graphite
    }

    var body: some View {
        ScrollView(.vertical) {
            MenuBarPanel()
                .fixedSize(horizontal: false, vertical: true)
                .environmentObject(services.model)
                .environmentObject(LanguageStore.shared)
                .environmentObject(services.awake)
                .environmentObject(services.clamshellAwake)
                .environmentObject(services.screenCleaning)
                .environmentObject(services.screenUtility)
                .environmentObject(services.volumeEject)
                .modifier(PreferredAppearance(mode: appearanceMode, autoDark: autoDarkMode))
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: MenuPanelHeightPreferenceKey.self, value: proxy.size.height)
                    }
                }
        }
        .scrollIndicators(.hidden)
        .focusEffectDisabled()
        .frame(width: LeafMenuPanelLayout.width, height: min(maximumHeight, contentHeight))
        .onPreferenceChange(MenuPanelHeightPreferenceKey.self) { measuredHeight in
            guard measuredHeight.isFinite, measuredHeight > 0 else { return }
            let fittedHeight = min(maximumHeight, max(220, measuredHeight))
            guard abs(contentHeight - fittedHeight) > 1 else { return }
            contentHeight = fittedHeight
            onHeightChange(fittedHeight)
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
    let autoDark: AppAppearanceMode
    @Environment(\.colorScheme) private var environmentScheme

    private var resolvedTheme: AppAppearanceMode {
        AppAppearanceMode.resolvedTheme(stored: mode,
                                        autoDark: autoDark,
                                        systemIsDark: environmentScheme == .dark)
    }

    func body(content: Content) -> some View {
        Group {
            if let scheme = mode.colorScheme {
                content.preferredColorScheme(scheme)
            } else {
                content
            }
        }
        // Palette colors are dynamic NSColors that read the stored appearance
        // while drawing; rebuilding the subtree makes a switch between themes
        // (including a system appearance change while following the system)
        // repaint every surface with the new palette.
        .id(resolvedTheme)
        .onAppear { mode.applyToApplication() }
        .onChange(of: mode) { _, newMode in
            newMode.applyToApplication()
        }
        .onChange(of: resolvedTheme) { _, _ in
            mode.applyToApplication()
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
