import AppKit
import SwiftUI
import XCTest
@testable import Leaf

/// Bug-condition exploration tests for the scrollbar appearance bugfix.
///
/// These tests encode the EXPECTED behavior: the main-window root scroll view and the
/// WeChat attachment-list scroll view must not install a vertical scroller (the
/// `.scrollIndicators(.hidden)` semantics from design.md), and the content layout width
/// must equal the window width regardless of scroller configuration.
///
/// On UNFIXED code these tests MUST FAIL: `RootView.swift` attaches no
/// `.scrollIndicators` modifier to the root `ScrollView`, and `WeChatCleanupPage.swift`
/// configures the attachment list with `.scrollIndicators(.automatic)`. AppKit then
/// resolves an `NSScrollView` with `hasVerticalScroller == true`, which renders a light
/// legacy scroller on the dark ForestPalette theme whenever the system "Show scroll
/// bars" preference is "Always" or a mouse is attached.
///
/// The fixtures are structural replicas of the production views:
/// - `RootScrollReplica` mirrors RootView.swift (LeafWindowSurface + ScrollViewReader +
///   ScrollView + page content column, frame (0, 84, w, h - 84), `.id(section)`,
///   `.clipped()`).
/// - `WeChatAttachmentListReplica` mirrors WeChatCleanupPage.swift's attachment list
///   (ScrollView + LazyVStack, fixed height 340, `.scrollIndicators(.automatic)`).
///
/// Both replicas must stay in sync with their production counterparts; when the fix
/// lands in production, the same modifier change is applied to the replica so the
/// assertions below (which encode the expected behavior) validate the fix.
///
/// **Validates: Requirements 1.1, 1.2** (bug condition) — expected behavior per
/// Requirements 2.1, 2.2, 2.3 (scroller hidden, no system-preference fallback, layout
/// width invariant).
final class ScrollbarAppearanceTests: XCTestCase {

    private static let windowSizes: [NSSize] = [
        NSSize(width: 1100, height: 660),   // default window
        NSSize(width: 1267, height: 833),
        NSSize(width: 680, height: 520),    // minimum window
        NSSize(width: 1600, height: 1000),
    ]

    /// Property 1 (Bug Condition): for every functional section x window size x
    /// overflowing content height, the root scroll view must not install a vertical
    /// scroller, and the content area must span the full window width.
    ///
    /// **Validates: Requirements 1.1, 1.2**
    @MainActor
    func testRootScrollViewDoesNotInstallVerticalScroller() {
        _ = NSApplication.shared
        let window = makeWindow()
        defer { window.contentView = nil; window.close() }

        XCTAssertEqual(AppSection.allCases.count, 9, "input domain must cover the nine functional sections")

        for section in AppSection.allCases {
            for size in Self.windowSizes {
                let viewportHeight = size.height - 84
                for contentHeight in [viewportHeight + 1, viewportHeight * 3] {
                    let viewport = NSView()
                    let host = NSHostingView(rootView: RootScrollReplica(section: section, contentHeight: contentHeight, viewport: viewport))
                    layout(host, in: window, size: size)

                    let label = "section=\(section.rawValue) window=\(Int(size.width))x\(Int(size.height)) content=\(Int(contentHeight))pt (viewport=\(Int(viewportHeight))pt)"
                    let scrollViews = descendants(of: host, NSScrollView.self)
                    guard let scrollView = scrollViews.first else {
                        XCTFail("\(label): no NSScrollView found in the root view hierarchy — the 'missing indicator configuration' root cause is refuted and design.md approach B must be re-evaluated")
                        continue
                    }
                    XCTAssertEqual(scrollViews.count, 1, "\(label): expected exactly one NSScrollView in the root replica")

                    // EXPECTED behavior (post-fix): the scroller is disabled entirely.
                    XCTAssertFalse(
                        scrollView.hasVerticalScroller,
                        "\(label): root NSScrollView installs a vertical scroller, so the system scroller preference can render a light legacy scroller against the dark theme. \(describe(scrollView))"
                    )

                    // Layout invariance: a legacy scroller would steal ~15pt of layout
                    // width from the clip view; the content area must keep full width.
                    XCTAssertEqual(
                        scrollView.contentView.frame.width, size.width, accuracy: 1.0,
                        "\(label): content clip width must equal the window width (no horizontal clipping from a legacy scroller). \(describe(scrollView))"
                    )

                    // Viewport geometry, identical to RootLayoutTests: (0, 84, w, h - 84).
                    let frame = viewport.convert(viewport.bounds, to: host)
                    XCTAssertEqual(frame.minX, 0, accuracy: 0.5, label)
                    XCTAssertEqual(frame.minY, 84, accuracy: 0.5, label)
                    XCTAssertEqual(frame.width, size.width, accuracy: 0.5, label)
                    XCTAssertEqual(frame.height, viewportHeight, accuracy: 0.5, label)
                }
            }
        }
    }

    /// Secondary instance of the same defect: WeChatCleanupPage's attachment-list
    /// inner ScrollView (currently `.scrollIndicators(.automatic)`) must also keep its
    /// vertical scroller disabled.
    ///
    /// **Validates: Requirements 1.1, 1.2**
    @MainActor
    func testWeChatAttachmentListDoesNotInstallVerticalScroller() {
        _ = NSApplication.shared
        let window = makeWindow()
        defer { window.contentView = nil; window.close() }

        let listViewport: CGFloat = 340
        for size in Self.windowSizes {
            for contentHeight in [listViewport + 1, listViewport * 3] {
                let viewport = NSView()
                let host = NSHostingView(rootView: WeChatAttachmentListReplica(contentHeight: contentHeight, viewport: viewport))
                layout(host, in: window, size: size)

                let label = "wechat-attachments window=\(Int(size.width))x\(Int(size.height)) content=\(Int(contentHeight))pt (viewport=340pt)"
                guard let scrollView = descendants(of: host, NSScrollView.self).first else {
                    XCTFail("\(label): no NSScrollView found in the attachment-list replica hierarchy")
                    continue
                }
                XCTAssertFalse(
                    scrollView.hasVerticalScroller,
                    "\(label): attachment-list NSScrollView installs a vertical scroller via `.automatic`. \(describe(scrollView))"
                )
                XCTAssertEqual(
                    scrollView.contentView.frame.width, size.width, accuracy: 1.0,
                    "\(label): attachment-list clip width must equal the window width. \(describe(scrollView))"
                )
                let frame = viewport.convert(viewport.bounds, to: host)
                XCTAssertEqual(frame.width, size.width, accuracy: 0.5, label)
                XCTAssertEqual(frame.height, listViewport, accuracy: 0.5, label)
            }
        }
    }

    /// Edge case: content exactly one point taller than the viewport still counts as
    /// overflowing, so the bug condition applies and no scroller may appear.
    ///
    /// **Validates: Requirements 1.1**
    @MainActor
    func testContentOnePointTallerThanViewportInstallsNoScroller() {
        _ = NSApplication.shared
        let window = makeWindow()
        defer { window.contentView = nil; window.close() }

        let size = NSSize(width: 680, height: 520)      // minimum window = smallest viewport
        let viewportHeight = size.height - 84           // 436pt
        let viewport = NSView()
        let host = NSHostingView(rootView: RootScrollReplica(section: .clean, contentHeight: viewportHeight + 1, viewport: viewport))
        layout(host, in: window, size: size)

        guard let scrollView = descendants(of: host, NSScrollView.self).first else {
            XCTFail("edge case: no NSScrollView found in the root view hierarchy")
            return
        }
        XCTAssertEqual(
            scrollView.documentView?.frame.height ?? 0, viewportHeight + 1, accuracy: 1.0,
            "edge case requires content overflowing the viewport by exactly 1pt"
        )
        XCTAssertFalse(
            scrollView.hasVerticalScroller,
            "edge case content == viewport + 1pt: no scroller may be installed. \(describe(scrollView))"
        )
    }

    // MARK: - Fixture hosting helpers

    @MainActor
    private func makeWindow() -> NSWindow {
        NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 660),
                 styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    }

    @MainActor
    private func layout<Content: View>(_ host: NSHostingView<Content>, in window: NSWindow, size: NSSize) {
        window.setContentSize(size)
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        host.layoutSubtreeIfNeeded()
    }

    private func descendants<T: NSView>(of view: NSView, _ type: T.Type) -> [T] {
        var result: [T] = []
        for subview in view.subviews {
            if let match = subview as? T { result.append(match) }
            result.append(contentsOf: descendants(of: subview, type))
        }
        return result
    }

    /// Records the resolved AppKit scroller state so a failing run documents whether
    /// the scroller resolved to the light legacy style or to an overlay scroller.
    private func describe(_ scrollView: NSScrollView) -> String {
        let style: String
        switch scrollView.scrollerStyle {
        case .legacy: style = "legacy"
        case .overlay: style = "overlay"
        @unknown default: style = "unknown"
        }
        return "Actual NSScrollView state: hasVerticalScroller=\(scrollView.hasVerticalScroller) "
            + "scrollerStyle=\(style) autohidesScrollers=\(scrollView.autohidesScrollers) "
            + "verticalScroller=\(scrollView.verticalScroller == nil ? "nil" : "present") "
            + "clipWidth=\(scrollView.contentView.frame.width)"
    }
}

/// Structural replica of `RootView`'s root scroll container (RootView.swift):
/// LeafWindowSurface + ScrollViewReader + ScrollView + centered page column,
/// frame (0, 84, w, h - 84), `.id(section)`, `.clipped()`. The filler stands in for
/// the per-section page so the total content height matches `contentHeight` exactly
/// (the page column adds 24pt top + 30pt bottom padding, like production).
///
/// Must stay in sync with RootView.swift: when the fix adds `.scrollIndicators(.hidden)`
/// to the production ScrollView, the same modifier is applied here.
private struct RootScrollReplica: View {
    let section: AppSection
    let contentHeight: CGFloat
    let viewport: NSView

    private let verticalPadding: CGFloat = 24 + 30

    var body: some View {
        LeafWindowSurface { size in
            ZStack(alignment: .topLeading) {
                ScrollViewReader { scroll in
                    ScrollView {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            VStack(alignment: .leading, spacing: 24) {
                                Color.clear
                                    .frame(height: max(0, contentHeight - verticalPadding))
                            }
                            .padding(.horizontal, 30)
                            .padding(.top, 24)
                            .padding(.bottom, 30)
                            .frame(maxWidth: 1160, alignment: .leading)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .frame(width: size.width, height: max(0, size.height - 84), alignment: .topLeading)
                    .id(section)
                    .clipped()
                    .overlay { LayoutMarker(view: viewport).allowsHitTesting(false) }
                }
                .frame(width: size.width, height: max(0, size.height - 84), alignment: .topLeading)
                .offset(y: 84)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
    }
}

/// Structural replica of WeChatCleanupPage's attachment-list inner ScrollView
/// (WeChatCleanupPage.swift: `ScrollView { LazyVStack ... }.frame(height: 340)
/// .scrollIndicators(.automatic)`), the secondary instance of the defect.
///
/// Must stay in sync with WeChatCleanupPage.swift: when the fix replaces `.automatic`
/// with `.hidden`, the same change is applied here.
private struct WeChatAttachmentListReplica: View {
    let contentHeight: CGFloat
    let viewport: NSView

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                Color.clear.frame(height: contentHeight)
            }
            .padding(.horizontal, 10)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 340)
        .scrollIndicators(.automatic)
        .overlay { LayoutMarker(view: viewport).allowsHitTesting(false) }
    }
}

private struct LayoutMarker: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
