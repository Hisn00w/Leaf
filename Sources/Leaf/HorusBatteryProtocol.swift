import Foundation

/// HORUS status frames verified against Hive at 80%, 81% and 100%.
/// Report ID is separate metadata: the first 0x08 is payload, not an ID.
enum HorusBatteryProtocol {
    static let listenTimeout: TimeInterval = 12

    static func percentage(in bytes: [UInt8], reportID: UInt32, productID: Int) -> Int? {
        let deviceIndex: UInt8
        switch productID {
        case 0x0302: deviceIndex = 1 // PYRAMID_DONGLE
        case 0x0201: deviceIndex = 0 // HORUS AF, wired
        default: return nil
        }
        guard reportID == 0, bytes.count == 64,
              bytes[0] == 0x08, bytes[1] == 0x08,
              bytes[2] == 0x0F, bytes[3] == 0,
              bytes[4] == deviceIndex, bytes[5] == 0,
              bytes[8] == 1, bytes[10] <= 100 else { return nil }
        return Int(bytes[10])
    }
}
