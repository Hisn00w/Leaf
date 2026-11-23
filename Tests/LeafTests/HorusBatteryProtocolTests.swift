import XCTest
@testable import Leaf

final class HorusBatteryProtocolTests: XCTestCase {
    private func wirelessFrame() -> [UInt8] {
        let prefix: [UInt8] = [
            0x08, 0x08, 0x0F, 0x00, 0x01, 0x00, 0xAA, 0x47,
            0x01, 0x0A, 0x51, 0xCA, 0x0F, 0x19, 0xFF, 0xFF,
            0x00, 0x00, 0x00, 0x4D, 0x61
        ]
        return prefix + Array(repeating: 0, count: 64 - prefix.count)
    }

    func testVerifiedPercentagesUseByteTenRatherThanCounterAtTwenty() {
        for level: UInt8 in [0, 20, 80, 81, 100] {
            var bytes = wirelessFrame()
            bytes[10] = level
            XCTAssertEqual(HorusBatteryProtocol.percentage(in: bytes, reportID: 0, productID: 0x0302), Int(level))
        }
    }

    func testWiredStatusUsesIndexZeroAndSameBatteryOffset() {
        var bytes = wirelessFrame()
        bytes[4] = 0
        bytes[9] = 0x09
        bytes[10] = 100
        bytes[15] = 0
        XCTAssertEqual(HorusBatteryProtocol.percentage(in: bytes, reportID: 0, productID: 0x0201), 100)
        XCTAssertNil(HorusBatteryProtocol.percentage(in: bytes, reportID: 0, productID: 0x0302))
        XCTAssertNil(HorusBatteryProtocol.percentage(in: wirelessFrame(), reportID: 0, productID: 0x0201))
    }

    func testRejectsWrongReportIDTruncatedPaddedAndQueryReplyFrames() {
        let frame = wirelessFrame()
        XCTAssertNil(HorusBatteryProtocol.percentage(in: frame, reportID: 8, productID: 0x0302))
        XCTAssertNil(HorusBatteryProtocol.percentage(in: Array(frame.prefix(11)), reportID: 0, productID: 0x0302))
        XCTAssertNil(HorusBatteryProtocol.percentage(in: [0] + frame, reportID: 0, productID: 0x0302))
        var reply = frame
        reply[0] = 1
        reply[1] = 0x0B
        XCTAssertNil(HorusBatteryProtocol.percentage(in: reply, reportID: 0, productID: 0x0302))
    }

    func testRejectsInvalidPercentagesAndUnrelatedDeviceOrHeaders() {
        for level: UInt8 in [101, 127, 255] {
            var bytes = wirelessFrame()
            bytes[10] = level
            XCTAssertNil(HorusBatteryProtocol.percentage(in: bytes, reportID: 0, productID: 0x0302))
        }
        XCTAssertNil(HorusBatteryProtocol.percentage(in: wirelessFrame(), reportID: 0, productID: 0x0303))
        for offset in [0, 1, 2, 3, 4, 5, 8] {
            var bytes = wirelessFrame()
            bytes[offset] ^= 0xFF
            XCTAssertNil(HorusBatteryProtocol.percentage(in: bytes, reportID: 0, productID: 0x0302))
        }
    }

    func testUnverifiedTelemetryAndCounterDoNotAffectBattery() {
        var bytes = wirelessFrame()
        for offset in [6, 7, 9, 11, 12, 13, 14, 15, 19, 20] { bytes[offset] = 0 }
        XCTAssertEqual(HorusBatteryProtocol.percentage(in: bytes, reportID: 0, productID: 0x0302), 81)
    }
}
