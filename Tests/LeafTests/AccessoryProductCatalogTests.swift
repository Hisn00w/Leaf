import XCTest
@testable import Leaf

final class AccessoryProductCatalogTests: XCTestCase {
    func testMelGeekHorusReceiverIsRecognizedByVIDAndPID() {
        XCTAssertEqual(AccessoryDeviceCatalog.modelName(vendorID: 0x3854, productID: 0x0302), "MelGeek HORUS")
        XCTAssertEqual(AccessoryDeviceCatalog.modelName(vendorID: 0x3854, productID: 0x0201), "MelGeek HORUS")
        XCTAssertNil(AccessoryDeviceCatalog.modelName(vendorID: 0x3854, productID: 0x0303))
    }

    func testMelGeekHorusOnlyUsesItsDocumentedRawHIDInterface() {
        XCTAssertTrue(AccessoryDeviceCatalog.shouldReadInterface(
            vendorID: 0x3854,
            productID: 0x0302,
            usagePage: 0xFF60,
            usage: 0x61
        ))
        XCTAssertFalse(AccessoryDeviceCatalog.shouldReadInterface(
            vendorID: 0x3854,
            productID: 0x0302,
            usagePage: 0x01,
            usage: 0x02
        ))
        XCTAssertTrue(AccessoryDeviceCatalog.shouldReadInterface(
            vendorID: 0x3854, productID: 0x0201, usagePage: 0xFF60, usage: 0x61
        ))
        XCTAssertFalse(AccessoryDeviceCatalog.shouldReadInterface(
            vendorID: 0x3854, productID: 0x0201, usagePage: 0x01, usage: 0x06
        ))
        XCTAssertTrue(AccessoryDeviceCatalog.shouldReadInterface(
            vendorID: 0x046D,
            productID: 0xC548,
            usagePage: 0x01,
            usage: 0x02
        ))
    }

    func testMelGeekHorusArtworkDefaultsToTheSuppliedWhiteImage() {
        let artwork = AccessoryProductCatalog.artwork(for: "MelGeek HORUS")
        XCTAssertEqual(artwork?.modelName, "MelGeek HORUS")
        XCTAssertEqual(artwork?.defaultImageResource, "melgeek-horus-white")
        XCTAssertEqual(artwork?.variants.map(\.imageResource), ["melgeek-horus-white"])
        XCTAssertEqual(
            AccessoryProductCatalog.displayVariantID(for: "MelGeek HORUS", selectedVariantID: nil),
            "melgeek-horus-white"
        )
    }
}
