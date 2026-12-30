import XCTest
@testable import Leaf

final class MenuToolTests: XCTestCase {
    func testDefaultSlotsKeepFourUniqueColumns() {
        let slots = MenuTool.slots(from: MenuTool.defaultRaw)
        XCTAssertEqual(slots, [.awake, .screenCleaning, .pixelRefresh, .eject])
        XCTAssertEqual(slots.count, MenuTool.columnCount)
        XCTAssertTrue(MenuTool.allCases.contains(.clamshell))
    }

    func testSlotsDecodeDeduplicatesAndFillsMissingColumns() {
        XCTAssertEqual(MenuTool.slots(from: "awake,awake,clamshell,unknown"), [.awake, .clamshell, .screenCleaning, .pixelRefresh])
        XCTAssertEqual(MenuTool.slots(from: "clamshell,appearance"), [.clamshell, .appearance, .awake, .screenCleaning])
        XCTAssertEqual(MenuTool.slots(from: "awake,clamshell,appearance,colorInspection"), [.awake, .clamshell, .appearance, .colorInspection])
        XCTAssertEqual(MenuTool.slots(from: "awake,volume,screenCleaning,eject"), [.awake, .screenCleaning, .eject, .pixelRefresh])
    }

    func testAssigningSwapsExistingColumnOrReplacesEmptySlot() {
        let slots: [MenuTool] = [.awake, .screenCleaning, .pixelRefresh, .eject]
        XCTAssertEqual(MenuTool.assigning(.clamshell, to: 1, in: slots), [.awake, .clamshell, .pixelRefresh, .eject])
        XCTAssertEqual(MenuTool.assigning(.eject, to: 0, in: slots), [.eject, .screenCleaning, .pixelRefresh, .awake])
        XCTAssertEqual(MenuTool.assigning(.awake, to: 0, in: slots), slots)
    }

    func testEncodingRoundTripsFourColumns() {
        let slots: [MenuTool] = [.clamshell, .appearance, .awake, .colorInspection]
        XCTAssertEqual(MenuTool.slots(from: MenuTool.encode(slots)), slots)
    }
}
