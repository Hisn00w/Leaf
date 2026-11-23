import XCTest
import IOKit.pwr_mgt
@testable import Leaf

final class KeepAwakeTests: XCTestCase {
    @MainActor func testSystemAssertionsExistAndReleaseOnStop() {
        let controller = KeepAwakeController()
        controller.start(duration: nil, mode: .display)
        defer { controller.stop() }
        XCTAssertTrue(controller.isActive, controller.message ?? "No assertion")
        XCTAssertEqual(controller.assertionIDs.count, 2)
        let identifiers = controller.assertionIDs
        for identifier in identifiers {
            XCTAssertNotNil(IOPMAssertionCopyProperties(identifier)?.takeRetainedValue())
        }
        controller.stop()
        XCTAssertFalse(controller.isActive)
        XCTAssertNil(controller.deadline)
        for identifier in identifiers {
            XCTAssertNil(IOPMAssertionCopyProperties(identifier)?.takeRetainedValue())
        }
    }

    @MainActor func testModeReplacementAndInvalidDuration() {
        let controller = KeepAwakeController()
        controller.start(duration: -1)
        XCTAssertFalse(controller.isActive)
        controller.start(duration: 60, mode: .display)
        let oldIDs = controller.assertionIDs
        controller.start(duration: nil, mode: .system)
        defer { controller.stop() }
        XCTAssertTrue(controller.isActive)
        XCTAssertEqual(controller.assertionIDs.count, 1)
        XCTAssertEqual(controller.mode, .system)
        XCTAssertNil(controller.deadline)
        XCTAssertTrue(Set(oldIDs).isDisjoint(with: controller.assertionIDs))
    }
}
