import XCTest
@testable import Leaf

final class StatusBarItemVisibilityTests: XCTestCase {
    func testLeafIconFollowsSettingWhenMetricsExist() {
        XCTAssertTrue(StatusBarItemVisibility.showsLeafIcon(explicitLeaf: true, hasMetrics: true))
        XCTAssertFalse(StatusBarItemVisibility.showsLeafIcon(explicitLeaf: false, hasMetrics: true))
    }

    func testLeafIconFallsBackWithoutMetrics() {
        XCTAssertTrue(StatusBarItemVisibility.showsLeafIcon(explicitLeaf: false, hasMetrics: false))
        XCTAssertTrue(StatusBarItemVisibility.showsLeafIcon(explicitLeaf: true, hasMetrics: false))
    }
}
