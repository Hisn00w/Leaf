import AppKit
import XCTest
@testable import Leaf

final class AppearanceModeTests: XCTestCase {
    func testAppearanceModesMapToExpectedNSAppearance() {
        XCTAssertNil(AppAppearanceMode.system.nsAppearance)
        XCTAssertEqual(AppAppearanceMode.light.nsAppearance?.name, .aqua)
        XCTAssertEqual(AppAppearanceMode.dark.nsAppearance?.name, .darkAqua)
    }

    @MainActor
    func testApplyToApplicationUpdatesNSAppAppearance() {
        let app = NSApplication.shared
        let previous = app.appearance
        defer { app.appearance = previous }

        AppAppearanceMode.dark.applyToApplication()
        XCTAssertEqual(app.appearance?.name, .darkAqua)

        AppAppearanceMode.light.applyToApplication()
        XCTAssertEqual(app.appearance?.name, .aqua)

        AppAppearanceMode.system.applyToApplication()
        XCTAssertNil(app.appearance)
    }
}
