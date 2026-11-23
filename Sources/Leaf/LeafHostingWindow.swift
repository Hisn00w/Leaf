import AppKit
import SwiftUI

/// A menu-only launch can create the main UI without a SwiftUI WindowGroup.
/// Pin that hosting view to a neutral AppKit container, so its intrinsic size
/// cannot keep an old viewport when the user resizes the window.
@MainActor
enum LeafHostingWindow {
    static func make<Content: View>(rootView: Content) -> NSWindow {
        let host = NSHostingController(rootView: rootView)
        host.sizingOptions = []
        let container = NSViewController()
        container.view = NSView(frame: NSRect(origin: .zero, size: LeafWindowLayout.defaultSize))
        container.addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        container.view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: container.view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: container.view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: container.view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: container.view.bottomAnchor)
        ])
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: LeafWindowLayout.defaultSize),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.contentViewController = container
        window.title = "Leaf"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = LeafWindowLayout.minimumSize
        window.center()
        return window
    }
}
