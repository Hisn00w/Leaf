import AppKit
import SwiftUI
import XCTest
@testable import Leaf

final class LeafHostingWindowTests: XCTestCase {
    func testNavigationStaysInsideNarrowAndWideWindows() {
        for width: CGFloat in [680, 750, 980, 1100, 1400] {
            let bounds = CGRect(x: 0, y: 0, width: width, height: 84)
            let frames = LeafNavigationLayout.frames(in: bounds)
            XCTAssertEqual(frames.count, 3)
            XCTAssertTrue(frames.allSatisfy { bounds.contains($0) })
            XCTAssertLessThan(frames[0].maxX, frames[1].minX)
            XCTAssertLessThan(frames[1].maxX, frames[2].minX)
            XCTAssertGreaterThanOrEqual(frames[1].width, 6 * 40 + 18)
        }
    }

    @MainActor
    func testMenuOnlyMainWindowHostingViewTracksWindowResizes() throws {
        _ = NSApplication.shared
        let window = LeafHostingWindow.make(rootView: Color.clear)
        defer { window.close() }
        let container = try XCTUnwrap(window.contentViewController)
        let host = try XCTUnwrap(container.children.first)
        for size in [CGSize(width: 1100, height: 660), CGSize(width: 750, height: 940), CGSize(width: 680, height: 916), CGSize(width: 680, height: 520), CGSize(width: 1000, height: 540)] {
            window.setContentSize(size)
            container.view.layoutSubtreeIfNeeded()
            XCTAssertEqual(host.view.frame.width, container.view.bounds.width, accuracy: 1)
            XCTAssertEqual(host.view.frame.height, container.view.bounds.height, accuracy: 1)
            XCTAssertEqual(host.view.frame.origin.x, 0, accuracy: 1)
            XCTAssertEqual(host.view.frame.origin.y, 0, accuracy: 1)
        }
    }
}
