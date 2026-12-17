import XCTest
@testable import Leaf

final class ProtectionIndicatorTests: XCTestCase {
    func testMenuBarPacingRestartAndFlipBackoff() {
        var pacing = ProtectionMenuBarPacing()
        XCTAssertTrue(pacing.canFlip(at: 0, pending: false, remaining: 3, failures: 0, limit: 1))

        pacing.restarted(at: 100)
        XCTAssertEqual(pacing.restartAfter, 130)
        XCTAssertEqual(pacing.flipAfter, 110)
        XCTAssertFalse(pacing.canFlip(at: 105, pending: false, remaining: 2, failures: 0, limit: 1))
        XCTAssertTrue(pacing.canFlip(at: 110, pending: false, remaining: 2, failures: 0, limit: 1))

        XCTAssertTrue(pacing.replacementReady(at: 102))
        XCTAssertEqual(pacing.flipAfter, 102)

        pacing.flipped(at: 102)
        XCTAssertEqual(pacing.flipAfter, 112)
        // Once a flip happened after restart, replacementReady does not advance again
        XCTAssertFalse(pacing.replacementReady(at: 105))

        pacing.flipped(at: 112)
        XCTAssertEqual(pacing.flipAfter, 132)

        pacing.restarted(at: 200)
        XCTAssertEqual(pacing.restartAfter, 290)
    }

    func testLogWatcherConnectedAgentParser() {
        let validLine = #"2026-12-17 09:30:01.123 Df MenuBarAgent[4321:99] [com.apple.menubar:scenes] SceneWorkspace clientDidConnectWith: "com.apple.accessibility.AXVisualSupportAgent""#
        XCTAssertEqual(ProtectionIndicatorLogWatcher.connectedAgent(in: validLine), 4321)

        let wrongApp = #"2026-12-17 09:30:01.123 Df MenuBarAgent[4321:99] SceneWorkspace clientDidConnectWith: "com.apple.Finder""#
        XCTAssertNil(ProtectionIndicatorLogWatcher.connectedAgent(in: wrongApp))

        let malformed = #"Filtering the log data using predicate"#
        XCTAssertNil(ProtectionIndicatorLogWatcher.connectedAgent(in: malformed))
    }

    func testHiddenClientsParsingAndUpdating() {
        XCTAssertNil(ProtectionOverrideLiveActivity.hiddenClients(in: nil))
        XCTAssertEqual(ProtectionOverrideLiveActivity.hiddenClients(in: [:]), [])
        XCTAssertNil(ProtectionOverrideLiveActivity.hiddenClients(in: ["APIUsageLiveActivityHiddenClients": 123]))
        XCTAssertEqual(
            ProtectionOverrideLiveActivity.hiddenClients(in: ["APIUsageLiveActivityHiddenClients": ["com.a", "com.b"]]),
            ["com.a", "com.b"]
        )

        let added = ProtectionOverrideLiveActivity.updatedHiddenClients(
            ["com.a", "com.a", "com.b"],
            ids: ["com.b", "com.c"],
            hidden: true
        )
        XCTAssertEqual(added, ["com.a", "com.b", "com.c"])

        let removed = ProtectionOverrideLiveActivity.updatedHiddenClients(
            ["com.a", "com.b", "com.c"],
            ids: ["com.b"],
            hidden: false
        )
        XCTAssertEqual(removed, ["com.a", "com.c"])
    }

    func testIdentityKeyNormalizationAndTrackedKeyParsing() {
        XCTAssertEqual(ProtectionOverrideLiveActivity.normalizeIdentityKey("bundle:com.example.App"), "com.example.App")
        XCTAssertEqual(ProtectionOverrideLiveActivity.normalizeIdentityKey("path:/usr/local/bin/tool"), "/usr/local/bin/tool")
        XCTAssertEqual(ProtectionOverrideLiveActivity.normalizeIdentityKey("com.plain.App"), "com.plain.App")

        let keyDict: [String: Any] = ["bundle": ["_0": "com.apple.accessibility.AXVisualSupportAgent"]]
        XCTAssertEqual(ProtectionIndicatorHider.bundleID(fromKey: keyDict), "com.apple.accessibility.AXVisualSupportAgent")
        XCTAssertNil(ProtectionIndicatorHider.bundleID(fromKey: ["other": 1]))
    }

    func testSymmetricalCardGridNeverProducesThreePlusOneOrphan() {
        XCTAssertEqual(SymmetricalCardGridLayout.resolveColumns(for: 1100, columnCounts: [4, 2, 1], minColumnWidth: 230, spacing: 12), 4)
        XCTAssertEqual(SymmetricalCardGridLayout.resolveColumns(for: 960, columnCounts: [4, 2, 1], minColumnWidth: 230, spacing: 12), 4)
        XCTAssertEqual(SymmetricalCardGridLayout.resolveColumns(for: 900, columnCounts: [4, 2, 1], minColumnWidth: 230, spacing: 12), 2)
        XCTAssertEqual(SymmetricalCardGridLayout.resolveColumns(for: 620, columnCounts: [4, 2, 1], minColumnWidth: 230, spacing: 12), 2)
        XCTAssertEqual(SymmetricalCardGridLayout.resolveColumns(for: 400, columnCounts: [4, 2, 1], minColumnWidth: 230, spacing: 12), 1)
    }
}
