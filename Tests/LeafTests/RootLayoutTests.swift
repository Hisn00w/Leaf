import AppKit
import SwiftUI
import XCTest
@testable import Leaf

final class RootLayoutTests: XCTestCase {
    @MainActor func testWindowBackgroundDoesNotDisplaceForeground() {
        for size in [NSSize(width: 1080, height: 700),
                     NSSize(width: 1267, height: 833),
                     NSSize(width: 1600, height: 1000)] {
            let marker = NSView()
            let host = NSHostingView(rootView: LeafWindowSurface { size in
                    VStack(spacing: 0) {
                        LayoutMarker(view: marker)
                            .frame(width: size.width, height: 84)
                        Color.clear
                    }
            })
            host.frame = NSRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()

            let foreground = marker.convert(marker.bounds, to: host)
            XCTAssertEqual(foreground.minX, 0, accuracy: 0.5, "Window \(size)")
            XCTAssertEqual(foreground.minY, 0, accuracy: 0.5, "Window \(size)")
            XCTAssertEqual(foreground.width, size.width, accuracy: 0.5)
            XCTAssertEqual(foreground.height, 84, accuracy: 0.5)
        }
    }

    @MainActor func testLongScanResultsAndResizingKeepNavigationInsideWindow() {
        let state = LayoutScanState()
        let navigation = NSView()
        let viewport = NSView()
        let host = NSHostingView(rootView: ScanLayoutFixture(state: state, navigation: navigation, viewport: viewport))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1267, height: 833),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }

        for expanded in [false, true, false, true] {
            state.hasResults = expanded
            for size in [NSSize(width: 1267, height: 833), NSSize(width: 1080, height: 700),
                         NSSize(width: 760, height: 560), NSSize(width: 680, height: 520),
                         NSSize(width: 1600, height: 1000)] {
                window.setContentSize(size)
                RunLoop.main.run(until: Date().addingTimeInterval(0.03))
                host.layoutSubtreeIfNeeded()
                let bar = navigation.convert(navigation.bounds, to: host)
                let scroll = viewport.convert(viewport.bounds, to: host)
                XCTAssertEqual(bar.minX, 0, accuracy: 0.5)
                XCTAssertEqual(bar.minY, 0, accuracy: 0.5)
                XCTAssertEqual(bar.width, size.width, accuracy: 0.5)
                XCTAssertEqual(bar.height, 84, accuracy: 0.5)
                XCTAssertEqual(scroll.minX, 0, accuracy: 0.5)
                XCTAssertEqual(scroll.minY, 84, accuracy: 0.5)
                XCTAssertEqual(scroll.width, size.width, accuracy: 0.5)
                XCTAssertEqual(scroll.height, size.height - 84, accuracy: 0.5)
            }
        }
    }

    func testWindowMinimumAndDefaultSizesAllowSmallerDisplayModes() {
        XCTAssertEqual(LeafWindowLayout.minimumSize, CGSize(width: 680, height: 520))
        XCTAssertEqual(LeafWindowLayout.defaultSize, CGSize(width: 1100, height: 660))
        XCTAssertGreaterThan(LeafWindowLayout.defaultSize.width, LeafWindowLayout.minimumSize.width)
        XCTAssertGreaterThan(LeafWindowLayout.defaultSize.height, LeafWindowLayout.minimumSize.height)
        XCTAssertGreaterThan(LeafWindowLayout.compactNavigationBreakpoint, LeafWindowLayout.minimumSize.width)
    }

    func testMenuPanelUsesNarrowHorizontalMargins() {
        XCTAssertEqual(LeafMenuPanelLayout.width, 388)
        XCTAssertEqual(LeafMenuPanelLayout.horizontalPadding, 12)
        XCTAssertGreaterThan(LeafMenuPanelLayout.verticalPadding, 0)
    }
}

private final class LayoutScanState: ObservableObject {
    @Published var hasResults = false
}

private struct ScanLayoutFixture: View {
    @ObservedObject var state: LayoutScanState
    let navigation: NSView
    let viewport: NSView

    var body: some View {
        LeafWindowSurface { size in
            VStack(spacing: 0) {
                LayoutMarker(view: navigation).frame(width: size.width, height: 84)
                ScrollView {
                    VStack(spacing: 14) {
                        Text("Scan")
                        if state.hasResults {
                            ForEach(0..<30) { index in
                                Text("Attachment \(index)")
                                    .frame(maxWidth: .infinity, minHeight: 90)
                            }
                        }
                    }
                    .padding(30)
                    .frame(maxWidth: 1160)
                    .frame(maxWidth: .infinity)
                }
                .frame(width: size.width)
                .overlay { LayoutMarker(view: viewport).allowsHitTesting(false) }
            }
        }
    }
}

private struct LayoutMarker: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
