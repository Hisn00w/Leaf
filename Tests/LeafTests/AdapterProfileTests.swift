import XCTest
@testable import Leaf

final class AdapterProfileTests: XCTestCase {
    func testIdentityPrefersVendorProductKeyOverWattage() {
        let identity = AdapterIdentity(
            isConnected: true,
            ratedWatts: 100,
            vendorHex: "22D9",
            productHex: "001B"
        )
        XCTAssertEqual(identity.identityKey, "22D9:001B")
        XCTAssertEqual(identity.vendorName, "OPPO")

        let apple = AdapterIdentity(isConnected: true, ratedWatts: 67)
        XCTAssertEqual(apple.identityKey, "watt-67")
        XCTAssertNil(apple.vendorName)

        XCTAssertEqual(AdapterIdentity.disconnected.identityKey, "unknown")
    }

    func testDetectorReadsAdapterAndPDIdentity() {
        let adapter: [String: Any] = [
            "Name": "pd charger",
            "Watts": 96,
            "AdapterVoltage": 20_000,
            "Current": 4_800,
            "Model": NSNumber(value: 0x7016)
        ]
        let fed: [[String: Any]] = [
            ["FedExternalConnected": 0, "FedVendorID": 0, "FedProductID": 0],
            ["FedExternalConnected": 1, "FedVendorID": 0x22D9, "FedProductID": 0x001B]
        ]
        let identity = AdapterDetector.identity(adapterDetails: adapter, fedDetails: fed)
        XCTAssertTrue(identity.isConnected)
        XCTAssertEqual(identity.name, "pd charger")
        XCTAssertEqual(identity.ratedWatts, 96)
        XCTAssertEqual(identity.voltageVolts ?? 0, 20, accuracy: 0.001)
        XCTAssertEqual(identity.currentAmps ?? 0, 4.8, accuracy: 0.001)
        XCTAssertEqual(identity.modelHex, "0x7016")
        XCTAssertEqual(identity.marketingModel, "A2518")
        XCTAssertEqual(identity.vendorHex, "22D9")
        XCTAssertEqual(identity.productHex, "001B")
        XCTAssertTrue(AdapterDetector.hasStableIdentity(identity))
    }

    func testDetectorRejectsImplausibleWattsAndUnknownModel() {
        let adapter: [String: Any] = ["Watts": 9_999, "Model": NSNumber(value: 0x1234)]
        let identity = AdapterDetector.identity(adapterDetails: adapter, fedDetails: nil)
        XCTAssertNil(identity.ratedWatts)
        XCTAssertEqual(identity.modelHex, "0x1234")
        XCTAssertNil(identity.marketingModel)
        XCTAssertFalse(AdapterDetector.hasStableIdentity(identity))
    }

    @MainActor
    func testDisplayFallsBackWithoutInventingDetails() {
        let bare = AdapterIdentity(isConnected: true, ratedWatts: 100)
        XCTAssertEqual(AdapterDisplay.title(identity: bare, override: nil), "100 W USB-C 电源适配器")
        XCTAssertEqual(AdapterDisplay.subtitle(identity: bare, override: nil), "100 W")

        let vendor = AdapterIdentity(isConnected: true, vendorHex: "22D9", productHex: "001B")
        XCTAssertEqual(AdapterDisplay.title(identity: vendor, override: nil), "OPPO USB-C")
        XCTAssertEqual(AdapterDisplay.model(identity: vendor, override: nil), "22D9:001B")

        let override = AdapterOverride(name: "桌面充电头", model: "A2518", protocols: "PD · PPS")
        XCTAssertEqual(AdapterDisplay.title(identity: vendor, override: override), "桌面充电头")
        XCTAssertEqual(AdapterDisplay.model(identity: vendor, override: override), "A2518")
        XCTAssertEqual(AdapterDisplay.protocols(identity: vendor, override: override), "PD · PPS")
    }

    func testSessionEnergyIntegratesAndResets() {
        var session = SessionEnergy()
        let start = Date(timeIntervalSince1970: 1_000)
        session.record(watts: 60, connected: true, at: start)
        XCTAssertTrue(session.isActive)
        XCTAssertEqual(session.wattHours, 0, accuracy: 0.0001)

        session.record(watts: 60, connected: true, at: start.addingTimeInterval(60))
        XCTAssertEqual(session.wattHours, 1.0, accuracy: 0.0001)
        XCTAssertEqual(session.seconds, 60, accuracy: 0.0001)
        XCTAssertEqual(session.averageWatts ?? 0, 60, accuracy: 0.001)

        // Unplugging clears the session.
        session.record(watts: nil, connected: false, at: start.addingTimeInterval(120))
        XCTAssertFalse(session.isActive)
        XCTAssertNil(session.averageWatts)
    }

    func testSessionEnergyIgnoresSleepGapsAndBackwardsTime() {
        var session = SessionEnergy()
        let start = Date(timeIntervalSince1970: 2_000)
        session.record(watts: 30, connected: true, at: start)
        session.record(watts: 30, connected: true, at: start.addingTimeInterval(600))
        XCTAssertEqual(session.wattHours, 0, accuracy: 0.0001, "a 10 minute gap is not attributable to one sample")
        XCTAssertEqual(session.seconds, 600, accuracy: 0.0001)
        XCTAssertNil(session.averageWatts, "no measured interval means no average")

        session.record(watts: 30, connected: true, at: start.addingTimeInterval(500))
        XCTAssertEqual(session.wattHours, 0, accuracy: 0.0001, "backwards timestamps add nothing")
    }

    func testSessionAverageIgnoresIntervalsWithoutTelemetry() {
        var session = SessionEnergy()
        let start = Date(timeIntervalSince1970: 3_000)
        session.record(watts: 60, connected: true, at: start)
        session.record(watts: 60, connected: true, at: start.addingTimeInterval(60))
        session.record(watts: nil, connected: true, at: start.addingTimeInterval(120))
        XCTAssertEqual(session.seconds, 120, accuracy: 0.0001)
        XCTAssertEqual(session.wattHours, 1.0, accuracy: 0.0001)
        XCTAssertEqual(session.averageWatts ?? 0, 60, accuracy: 0.001, "the missing interval must not dilute the average")
    }

    @MainActor
    func testSquareImageKeepsTransparentCanvas() {
        let source = NSImage(size: NSSize(width: 40, height: 20))
        let square = AdapterProfileStore.square(source, side: 64)
        XCTAssertEqual(square.size.width, 64, accuracy: 0.5)
        XCTAssertEqual(square.size.height, 64, accuracy: 0.5)
    }
}
