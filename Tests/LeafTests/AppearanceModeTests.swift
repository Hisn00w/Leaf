import AppKit
import XCTest
@testable import Leaf

final class AppearanceModeTests: XCTestCase {
    func testAppearanceModesMapToExpectedNSAppearance() {
        XCTAssertNil(AppAppearanceMode.system.nsAppearance)
        XCTAssertEqual(AppAppearanceMode.light.nsAppearance?.name, .aqua)
        XCTAssertEqual(AppAppearanceMode.dark.nsAppearance?.name, .darkAqua)
        XCTAssertEqual(AppAppearanceMode.graphite.nsAppearance?.name, .darkAqua)
    }

    func testPaletteVariantResolutionFollowsStoredAppearance() {
        let key = AppAppearanceMode.storageKey
        let previous = UserDefaults.standard.string(forKey: key)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        let dark = NSAppearance(named: .darkAqua)!
        let light = NSAppearance(named: .aqua)!

        UserDefaults.standard.set(AppAppearanceMode.graphite.rawValue, forKey: key)
        XCTAssertEqual(LeafThemeRuntime.variant(for: dark), .graphite)
        XCTAssertEqual(LeafThemeRuntime.variant(for: light), .graphite)

        UserDefaults.standard.set(AppAppearanceMode.dark.rawValue, forKey: key)
        XCTAssertEqual(LeafThemeRuntime.variant(for: dark), .forest)

        UserDefaults.standard.set(AppAppearanceMode.light.rawValue, forKey: key)
        XCTAssertEqual(LeafThemeRuntime.variant(for: light), .light)

        UserDefaults.standard.set(AppAppearanceMode.system.rawValue, forKey: key)
        XCTAssertEqual(LeafThemeRuntime.variant(for: dark), .graphite)
        XCTAssertEqual(LeafThemeRuntime.variant(for: light), .light)

        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertEqual(LeafThemeRuntime.mode, .defaultMode)
    }

    func testFollowingSystemResolvesLightAndChosenDarkTheme() {
        XCTAssertEqual(AppAppearanceMode.resolvedTheme(stored: .system, autoDark: .graphite, systemIsDark: false), .light)
        XCTAssertEqual(AppAppearanceMode.resolvedTheme(stored: .system, autoDark: .graphite, systemIsDark: true), .graphite)
        XCTAssertEqual(AppAppearanceMode.resolvedTheme(stored: .system, autoDark: .dark, systemIsDark: true), .dark)
        XCTAssertEqual(AppAppearanceMode.resolvedTheme(stored: .system, autoDark: .light, systemIsDark: true), .graphite)
        XCTAssertEqual(AppAppearanceMode.resolvedTheme(stored: .dark, autoDark: .graphite, systemIsDark: false), .dark)
        XCTAssertEqual(AppAppearanceMode.resolvedTheme(stored: .light, autoDark: .dark, systemIsDark: true), .light)
    }

    func testStoredAutoDarkOnlyAcceptsDarkThemes() {
        let key = AppAppearanceMode.autoDarkStorageKey
        let previous = UserDefaults.standard.string(forKey: key)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        UserDefaults.standard.set(AppAppearanceMode.dark.rawValue, forKey: key)
        XCTAssertEqual(AppAppearanceMode.storedAutoDark, .dark)
        UserDefaults.standard.set(AppAppearanceMode.light.rawValue, forKey: key)
        XCTAssertEqual(AppAppearanceMode.storedAutoDark, .graphite)
        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertEqual(AppAppearanceMode.storedAutoDark, .graphite)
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
