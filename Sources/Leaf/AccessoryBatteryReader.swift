import CoreFoundation
import Foundation
import IOKit
import IOKit.hid

private enum AccessoryReportMode {
    case output
    case feature
}

private struct VendorBatteryProtocol {
    let displayName: String
    let reportID: UInt8
    let reportLength: Int
    let payload: [UInt8]
    let batteryOffset: Int
    let scale: Int
    let maximumRawValue: Int?
    let expectedBytes: [(Int, UInt8)]
    let mode: AccessoryReportMode

    init(
        displayName: String,
        reportID: UInt8,
        reportLength: Int,
        payload: [UInt8],
        batteryOffset: Int,
        scale: Int = 1,
        maximumRawValue: Int? = 100,
        expectedBytes: [(Int, UInt8)] = [],
        mode: AccessoryReportMode = .output
    ) {
        self.displayName = displayName
        self.reportID = reportID
        self.reportLength = reportLength
        self.payload = payload
        self.batteryOffset = batteryOffset
        self.scale = scale
        self.maximumRawValue = maximumRawValue
        self.expectedBytes = expectedBytes
        self.mode = mode
    }
}

enum AccessoryDeviceKind: String, Equatable, Sendable {
    case mouse = "鼠标"
    case keyboard = "键盘"

    var symbol: String {
        switch self {
        case .mouse: "computermouse"
        case .keyboard: "keyboard"
        }
    }
}

struct AccessoryBattery: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let percentage: Int?
    let status: String?
    let kind: AccessoryDeviceKind?
    let modelName: String?

    init(
        id: String,
        name: String,
        percentage: Int?,
        status: String?,
        kind: AccessoryDeviceKind? = nil,
        modelName: String? = nil
    ) {
        self.id = id
        self.name = name
        self.percentage = percentage
        self.status = status
        self.kind = kind
        self.modelName = modelName
    }
}

/// Reads standard battery properties first, then queries the known HID++ and
/// vendor-specific 2.4 GHz protocols without seizing the device.
enum AccessoryBatteryReader {
    static func read() -> [AccessoryBattery] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOHIDDevice"),
            &iterator
        ) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var readings: [AccessoryBattery] = []
        var seen = Set<String>()
        var service = IOIteratorNext(iterator)
        while service != IO_OBJECT_NULL {
            let currentService = service
            service = IOIteratorNext(iterator)

            guard let properties = properties(for: currentService) else {
                IOObjectRelease(currentService)
                continue
            }

            let vendor = (properties["VendorID"] as? NSNumber)?.intValue ?? 0
            let product = (properties["ProductID"] as? NSNumber)?.intValue ?? 0
            let usagePage = (properties["PrimaryUsagePage"] as? NSNumber)?.intValue ?? 0
            let usage = (properties["PrimaryUsage"] as? NSNumber)?.intValue ?? 0
            let modelName = AccessoryDeviceCatalog.modelName(vendorID: vendor, productID: product)
            guard AccessoryDeviceCatalog.shouldReadInterface(
                vendorID: vendor,
                productID: product,
                usagePage: usagePage,
                usage: usage
            ) else {
                IOObjectRelease(currentService)
                continue
            }

            let reportedName = (properties["Product"] as? String)
                ?? (properties["DeviceName"] as? String)
                ?? "外接设备"
            let name = modelName ?? reportedName
            let kind = modelName == nil ? deviceKind(properties: properties) : .mouse
            let serial = (properties["SerialNumber"] as? String)
                ?? (properties["SerialNumberString"] as? String)
            let deviceKey = modelName == nil
                ? "\(vendor):\(product):\(usagePage):\(reportedName)"
                : "\(vendor):\(product):\(serial ?? "receiver")"

            if let rawBattery = (properties["BatteryPercent"] as? NSNumber)
                ?? (properties["BatteryLevel"] as? NSNumber) {
                let percentage = rawBattery.intValue
                if (0...100).contains(percentage),
                   !name.localizedCaseInsensitiveContains("internal") {
                    seen.insert(deviceKey)
                    readings.append(AccessoryBattery(
                        id: deviceKey,
                        name: name,
                        percentage: percentage,
                        status: nil,
                        kind: kind,
                        modelName: modelName
                    ))
                }
            }

            if !seen.contains(deviceKey),
               let device = IOHIDDeviceCreate(kCFAllocatorDefault, currentService) {
                var deviceReadings = readStandardHIDBattery(
                    device,
                    productName: name,
                    deviceKey: deviceKey,
                    kind: kind,
                    modelName: modelName
                )
                if deviceReadings.isEmpty {
                    switch (vendor, product, usagePage, usage) {
                    case (0x3854, 0x0302, 0xFF60, 0x61), (0x3854, 0x0201, 0xFF60, 0x61):
                        deviceReadings = readHorus(device, productID: product, deviceKey: deviceKey)
                    case (0x046D, _, 0xFF00, _):
                        deviceReadings = readLogitech(device, productName: name, deviceKey: deviceKey, properties: properties)
                    case (0x373B, _, _, _), (0x3554, _, _, _), (0x3367, _, _, _), (0x3057, _, _, _), (0x1915, _, _, _):
                        deviceReadings = readVendorBattery(
                            device,
                            vendor: vendor,
                            deviceKey: deviceKey,
                            usagePage: usagePage,
                            properties: properties
                        )
                    case (0x3654, _, 0xFF02, _):
                        deviceReadings = readDarkrimHeadset(
                            device,
                            deviceKey: deviceKey,
                            outputSize: (properties["MaxOutputReportSize"] as? NSNumber)?.intValue ?? 0
                        )
                    default:
                        deviceReadings = []
                    }
                }
                if deviceReadings.isEmpty, let modelName {
                    deviceReadings = [AccessoryBattery(
                        id: deviceKey,
                        name: name,
                        percentage: nil,
                        status: "未收到电量数据",
                        kind: kind,
                        modelName: modelName
                    )]
                }
                if !deviceReadings.isEmpty {
                    seen.insert(deviceKey)
                    readings.append(contentsOf: deviceReadings)
                }
            }
            IOObjectRelease(currentService)
        }

        return Array(Dictionary(grouping: readings, by: \.id).compactMap { $0.value.first })
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func properties(for service: io_service_t) -> [String: Any]? {
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let properties = unmanaged?.takeRetainedValue() as? [String: Any] else { return nil }
        return properties
    }

    private static func deviceKind(properties: [String: Any]) -> AccessoryDeviceKind? {
        let usagePage = (properties["PrimaryUsagePage"] as? NSNumber)?.intValue
        let usage = (properties["PrimaryUsage"] as? NSNumber)?.intValue
        guard usagePage == 0x01 else { return nil }
        switch usage ?? -1 {
        case 0x02: return .mouse
        case 0x06: return .keyboard
        default: return nil
        }
    }

    private static func readStandardHIDBattery(
        _ device: IOHIDDevice,
        productName: String,
        deviceKey: String,
        kind: AccessoryDeviceKind?,
        modelName: String?
    ) -> [AccessoryBattery] {
        guard let elementsArray = IOHIDDeviceCopyMatchingElements(
            device,
            nil,
            IOOptionBits(kIOHIDOptionsTypeNone)
        ) else { return [] }
        let elements = elementsArray as? [IOHIDElement] ?? []
        let usages: Set<String> = ["6:32", "13:59", "133:1", "133:101", "133:102"]
        let batteryElements = elements.filter { element in
            IOHIDElementGetType(element) == kIOHIDElementTypeFeature
                && usages.contains("\(IOHIDElementGetUsagePage(element)):\(IOHIDElementGetUsage(element))")
        }
        guard !batteryElements.isEmpty,
              IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return [] }
        defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }

        for element in batteryElements {
            let usagePage = IOHIDElementGetUsagePage(element)
            let usage = IOHIDElementGetUsage(element)
            guard usages.contains("\(usagePage):\(usage)") else { continue }

            let placeholder = IOHIDValueCreateWithIntegerValue(kCFAllocatorDefault, element, 0, 0)
            var unmanagedValue = Unmanaged.passUnretained(placeholder)
            guard IOHIDDeviceGetValue(device, element, &unmanagedValue) == kIOReturnSuccess else { continue }
            let value = unmanagedValue.takeUnretainedValue()
            let raw = Double(IOHIDValueGetIntegerValue(value))
            let minimum = Double(IOHIDElementGetLogicalMin(element))
            let maximum = Double(IOHIDElementGetLogicalMax(element))
            guard maximum > minimum else { continue }
            let percentage = Int(((raw - minimum) / (maximum - minimum) * 100).rounded())
            guard (0...100).contains(percentage) else { continue }

            return [AccessoryBattery(
                id: deviceKey,
                name: productName,
                percentage: percentage,
                status: nil,
                kind: kind,
                modelName: modelName
            )]
        }
        return []
    }

    private static func readHorus(_ device: IOHIDDevice, productID: Int, deviceKey: String) -> [AccessoryBattery] {
        guard let session = HIDAccessorySession(device: device),
              let report = session.receive(
                timeout: HorusBatteryProtocol.listenTimeout,
                matching: { HorusBatteryProtocol.percentage(in: $0.bytes, reportID: $0.id, productID: productID) != nil }
              ),
              let percentage = HorusBatteryProtocol.percentage(in: report.bytes, reportID: report.id, productID: productID)
        else { return [] }

        // Transport-related flags have not been independently verified as
        // charging flags. Do not infer charging or full status from them.
        return [AccessoryBattery(
            id: deviceKey, name: "MelGeek HORUS", percentage: percentage,
            status: nil, kind: .mouse, modelName: "MelGeek HORUS"
        )]
    }

    private static func readLogitech(
        _ device: IOHIDDevice,
        productName: String,
        deviceKey: String,
        properties: [String: Any]
    ) -> [AccessoryBattery] {
        let outputSize = (properties["MaxOutputReportSize"] as? NSNumber)?.intValue ?? 0
        let reportIDs: [(UInt8, Int)] = [(0x11, 20), (0x10, 7)].filter { outputSize >= $0.1 }
        guard !reportIDs.isEmpty, let session = HIDAccessorySession(device: device) else { return [] }

        var found: [AccessoryBattery] = []
        for (reportID, reportLength) in reportIDs {
            var consecutiveMissing = 0
            for index in [UInt8(0xFF), 1, 2, 3, 4, 5, 6] {
                if let result = readLogitechBattery(session, reportID: reportID, reportLength: reportLength, index: UInt8(index)) {
                    let deviceInfo = readLogitechDeviceInfo(
                        session,
                        reportID: reportID,
                        reportLength: reportLength,
                        index: UInt8(index)
                    )
                    let fallbackName = index == 0xFF
                        ? "\(productName)"
                        : productName.localizedCaseInsensitiveContains("receiver")
                            ? "Logitech 外设 \(index)"
                            : "\(productName) \(index)"
                    let name = deviceInfo?.modelName ?? fallbackName
                    found.append(AccessoryBattery(
                        id: "\(deviceKey):\(index)",
                        name: name,
                        percentage: result.percentage,
                        status: result.status,
                        kind: deviceInfo?.kind ?? deviceKind(properties: properties),
                        modelName: deviceInfo?.modelName
                    ))
                    consecutiveMissing = 0
                } else {
                    consecutiveMissing += 1
                    if consecutiveMissing >= 2 { break }
                }
            }
            if !found.isEmpty { break }
        }
        return found
    }

    private static func readLogitechDeviceInfo(
        _ session: HIDAccessorySession,
        reportID: UInt8,
        reportLength: Int,
        index: UInt8
    ) -> (modelName: String?, kind: AccessoryDeviceKind?)? {
        guard let featureIndex = logitechFeatureIndex(
            session,
            reportID: reportID,
            reportLength: reportLength,
            index: index,
            featureID: 0x0005
        ) else { return nil }

        let modelName = readLogitechDeviceName(
            session,
            reportID: reportID,
            reportLength: reportLength,
            index: index,
            featureIndex: featureIndex
        )

        let request = logitechRequest(
            reportID: reportID,
            reportLength: reportLength,
            index: index,
            featureIndex: featureIndex,
            function: 2,
            parameters: []
        )
        guard let reply = session.exchange(
            request,
            reportID: reportID,
            timeout: 0.09,
            matching: { report in
                report.count >= 5 && report[0] == reportID && report[1] == index
                    && report[2] == featureIndex && report[3] == 0x21
            }
        ) else { return (modelName, nil) }

        switch reply[4] {
        case 0: return (modelName, .keyboard)
        case 3: return (modelName, .mouse)
        default: return (modelName, nil)
        }
    }

    private static func readLogitechDeviceName(
        _ session: HIDAccessorySession,
        reportID: UInt8,
        reportLength: Int,
        index: UInt8,
        featureIndex: UInt8
    ) -> String? {
        let countRequest = logitechRequest(
            reportID: reportID,
            reportLength: reportLength,
            index: index,
            featureIndex: featureIndex,
            function: 0,
            parameters: []
        )
        guard let countReply = session.exchange(
            countRequest,
            reportID: reportID,
            timeout: 0.09,
            matching: { report in
                report.count >= 5 && report[0] == reportID && report[1] == index
                    && report[2] == featureIndex && report[3] == 0x01
            }
        ) else { return nil }

        let nameLength = Int(countReply[4])
        guard (1...128).contains(nameLength) else { return nil }

        let chunkCapacity = reportLength - 4
        guard chunkCapacity > 0 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(nameLength)
        var offset = 0
        while offset < nameLength {
            let request = logitechRequest(
                reportID: reportID,
                reportLength: reportLength,
                index: index,
                featureIndex: featureIndex,
                function: 1,
                parameters: [UInt8(offset)]
            )
            guard let reply = session.exchange(
                request,
                reportID: reportID,
                timeout: 0.09,
                matching: { report in
                    report.count >= 5 && report[0] == reportID && report[1] == index
                        && report[2] == featureIndex && report[3] == 0x11
                }
            ) else { return nil }

            let count = min(chunkCapacity, nameLength - offset)
            guard reply.count >= 4 + count else { return nil }
            bytes.append(contentsOf: reply[4..<(4 + count)])
            offset += count
        }

        let name = String(decoding: bytes, as: UTF8.self)
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    private static func readLogitechBattery(
        _ session: HIDAccessorySession,
        reportID: UInt8,
        reportLength: Int,
        index: UInt8
    ) -> (percentage: Int?, status: String?)? {
        // Unified Battery (0x1004) carries an actual state-of-charge value;
        // the legacy 0x1000 feature is only used when that percentage is absent.
        for featureID: UInt16 in [0x1004, 0x1000] {
            guard let featureIndex = logitechFeatureIndex(
                session,
                reportID: reportID,
                reportLength: reportLength,
                index: index,
                featureID: featureID
            ) else { continue }

            if featureID == 0x1004 {
                guard logitechUnifiedBatterySupportsPercentage(
                    session,
                    reportID: reportID,
                    reportLength: reportLength,
                    index: index,
                    featureIndex: featureIndex
                ) else { continue }
            }

            let function: UInt8 = featureID == 0x1004 ? 1 : 0
            let minimumReplyLength = featureID == 0x1004 ? 8 : 7
            let request = logitechRequest(
                reportID: reportID,
                reportLength: reportLength,
                index: index,
                featureIndex: featureIndex,
                function: function,
                parameters: []
            )
            guard let reply = session.exchange(
                request,
                reportID: reportID,
                timeout: 0.09,
                matching: { report in
                    report.count >= minimumReplyLength && report[0] == reportID && report[1] == index
                        && report[2] == featureIndex && report[3] == ((function << 4) | 0x01)
                }
            ) else { continue }

            let level = Int(reply[4])
            guard level <= 100 else { continue }
            let rawStatus = Int(reply[6])
            if featureID == 0x1004 {
                guard let status = logitechUnifiedStatus(rawStatus) else { continue }
                return (level, status)
            }

            guard let status = logitechLegacyStatus(rawStatus) else { continue }
            // HID++ 0x1000 uses 0 to mean that the percentage is unknown,
            // including while the device is discharging. Preserve its charge
            // state, but never turn that sentinel into a real 0% reading.
            let percentage: Int? = rawStatus == 3 ? 100 : (level == 0 ? nil : level)
            return (percentage, status)
        }
        return nil
    }

    private static func logitechUnifiedBatterySupportsPercentage(
        _ session: HIDAccessorySession,
        reportID: UInt8,
        reportLength: Int,
        index: UInt8,
        featureIndex: UInt8
    ) -> Bool {
        let request = logitechRequest(
            reportID: reportID,
            reportLength: reportLength,
            index: index,
            featureIndex: featureIndex,
            function: 0,
            parameters: []
        )
        guard let reply = session.exchange(
            request,
            reportID: reportID,
            timeout: 0.09,
            matching: { report in
                report.count >= 6 && report[0] == reportID && report[1] == index
                    && report[2] == featureIndex && report[3] == 0x01
            }
        ) else { return false }

        // GetCapabilities returns supported-level flags followed by feature
        // flags; bit 1 means the device exposes state-of-charge percentage.
        return (reply[5] & 0x02) != 0
    }

    private static func logitechFeatureIndex(
        _ session: HIDAccessorySession,
        reportID: UInt8,
        reportLength: Int,
        index: UInt8,
        featureID: UInt16
    ) -> UInt8? {
        let request = logitechRequest(
            reportID: reportID,
            reportLength: reportLength,
            index: index,
            featureIndex: 0,
            function: 0,
            parameters: [UInt8(featureID >> 8), UInt8(featureID & 0xFF)]
        )
        guard let reply = session.exchange(
            request,
            reportID: reportID,
            timeout: 0.09,
            matching: { report in
                report.count >= 5 && report[0] == reportID && report[1] == index
                    && report[2] == 0 && report[3] == 0x01
            }
        ) else { return nil }
        guard reply.count >= 5 else { return nil }
        let featureIndex = reply[4]
        return featureIndex != 0 && featureIndex != 0xFF ? featureIndex : nil
    }

    private static func logitechRequest(
        reportID: UInt8,
        reportLength: Int,
        index: UInt8,
        featureIndex: UInt8,
        function: UInt8,
        parameters: [UInt8]
    ) -> [UInt8] {
        var report = [reportID, index, featureIndex, (function << 4) | 0x01] + parameters
        report += Array(repeating: 0, count: max(0, reportLength - report.count))
        return Array(report.prefix(reportLength))
    }

    private static func logitechLegacyStatus(_ raw: Int) -> String? {
        switch raw {
        case 0: "放电中"
        case 1, 2, 4: "充电中"
        case 3: "已充满"
        default: nil
        }
    }

    private static func logitechUnifiedStatus(_ raw: Int) -> String? {
        switch raw {
        case 0: "放电中"
        case 1, 2: "充电中"
        case 3: "已充满"
        case 4: "充电异常"
        default: nil
        }
    }

    private static func readVendorBattery(
        _ device: IOHIDDevice,
        vendor: Int,
        deviceKey: String,
        usagePage: Int,
        properties: [String: Any]
    ) -> [AccessoryBattery] {
        let outputSize = (properties["MaxOutputReportSize"] as? NSNumber)?.intValue ?? 0
        let inputSize = (properties["MaxInputReportSize"] as? NSNumber)?.intValue ?? 0
        guard inputSize > 0 else { return [] }

        let protocolSpec: VendorBatteryProtocol?
        if vendor == 0x373B, usagePage == 0xFF05, outputSize >= 64 {
            protocolSpec = VendorBatteryProtocol(
                displayName: "ATK / VXE 鼠标",
                reportID: 0x08,
                reportLength: 64,
                payload: [0x7D, 0x72, 0x02, 0x00, 0x01, 0x07, 0x01],
                batteryOffset: 7,
                expectedBytes: [(1, 0x72), (5, 0x07)]
            )
        } else if (vendor == 0x373B || vendor == 0x3554), usagePage == 0xFF02, outputSize >= 17 {
            protocolSpec = VendorBatteryProtocol(
                displayName: vendor == 0x373B ? "ATK / VXE 鼠标" : "VXE / VGN 鼠标",
                reportID: 0x08,
                reportLength: 17,
                payload: [0x04] + Array(repeating: 0, count: 15),
                batteryOffset: 6,
                expectedBytes: []
            )
        } else if vendor == 0x3367, usagePage == 0xFF01, outputSize >= 64 {
            protocolSpec = VendorBatteryProtocol(
                displayName: "Endgame Gear 鼠标",
                reportID: 0xA1,
                reportLength: 64,
                payload: [0xB4],
                batteryOffset: 16,
                maximumRawValue: nil,
                expectedBytes: [(1, 0x01)],
                mode: .feature
            )
        } else if vendor == 0x3057, usagePage == 0xFF05, outputSize >= 64 {
            protocolSpec = VendorBatteryProtocol(
                displayName: "VAXEE / ZYGEN 鼠标",
                reportID: 0x0E,
                reportLength: 64,
                payload: [0xA5, 0x0B, 0x01, 0x01],
                batteryOffset: 5,
                scale: 5,
                maximumRawValue: 20,
                mode: .feature
            )
        } else if vendor == 0x1915, usagePage == 0xFFA0, outputSize >= 32 {
            protocolSpec = VendorBatteryProtocol(
                displayName: "Nordic 2.4G 外设",
                reportID: 0x05,
                reportLength: 32,
                payload: [0x15, 0x00, 0x00, 0x01],
                batteryOffset: 9,
                maximumRawValue: nil,
                mode: .feature
            )
        } else {
            return []
        }

        guard let protocolSpec else { return [] }
        for _ in 0..<3 {
            var request = [protocolSpec.reportID] + protocolSpec.payload
            request += Array(repeating: 0, count: max(0, protocolSpec.reportLength - request.count))
            request = Array(request.prefix(protocolSpec.reportLength))
            let reply: [UInt8]?
            switch protocolSpec.mode {
            case .output:
                guard let session = HIDAccessorySession(device: device) else { return [] }
                reply = session.exchange(
                    request,
                    reportID: protocolSpec.reportID,
                    timeout: 0.25,
                    matching: { report in
                        guard report.count > protocolSpec.batteryOffset,
                              report.first == protocolSpec.reportID else { return false }
                        return protocolSpec.expectedBytes.allSatisfy { offset, expected in
                            report.indices.contains(offset) && report[offset] == expected
                        }
                    }
                )
            case .feature:
                reply = readFeatureReport(device, request: request, protocolSpec: protocolSpec)
            }

            if let reply, reply.count > protocolSpec.batteryOffset {
                let rawValue = Int(reply[protocolSpec.batteryOffset])
                if let maximumRawValue = protocolSpec.maximumRawValue, rawValue > maximumRawValue { continue }
                let percentage = min(100, max(0, rawValue * protocolSpec.scale))
                return [AccessoryBattery(id: deviceKey, name: protocolSpec.displayName, percentage: percentage, status: nil)]
            }
        }
        return []
    }

    private static func readFeatureReport(
        _ device: IOHIDDevice,
        request: [UInt8],
        protocolSpec: VendorBatteryProtocol
    ) -> [UInt8]? {
        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return nil }
        defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let setResult = request.withUnsafeBufferPointer { buffer in
            IOHIDDeviceSetReport(
                device,
                kIOHIDReportTypeFeature,
                CFIndex(protocolSpec.reportID),
                buffer.baseAddress!,
                CFIndex(buffer.count)
            )
        }
        guard setResult == kIOReturnSuccess else { return nil }
        Thread.sleep(forTimeInterval: 0.12)

        var report = [UInt8](repeating: 0, count: protocolSpec.reportLength)
        var reportLength = CFIndex(report.count)
        let getResult = report.withUnsafeMutableBufferPointer { buffer in
            IOHIDDeviceGetReport(
                device,
                kIOHIDReportTypeFeature,
                CFIndex(protocolSpec.reportID),
                buffer.baseAddress!,
                &reportLength
            )
        }
        guard getResult == kIOReturnSuccess else { return nil }
        report = Array(report.prefix(max(0, min(report.count, Int(reportLength)))))
        guard protocolSpec.expectedBytes.allSatisfy({ offset, expected in
            report.indices.contains(offset) && report[offset] == expected
        }) else { return nil }
        return report
    }

    private static func readDarkrimHeadset(_ device: IOHIDDevice, deviceKey: String, outputSize: Int) -> [AccessoryBattery] {
        guard outputSize == 65 else { return [] }
        guard let session = HIDAccessorySession(device: device) else { return [] }
        let request = darkrimFrame(sequence: 0, payload: [0x01, 0x00])
        guard let reply = session.exchange(
            request,
            reportID: 0,
            timeout: 0.35,
            matching: { report in
                report.count >= 14 && report[1] == 0xFE && report[2] == 0
                    && validDarkrimCRC(report)
            }
        ), let level = darkrimBattery(reply), (0...100).contains(level) else { return [] }

        return [AccessoryBattery(id: deviceKey, name: "DARKRIM SHADOW", percentage: level, status: nil)]
    }

    private static func darkrimFrame(sequence: UInt8, payload: [UInt8]) -> [UInt8] {
        var frame = [UInt8](repeating: 0, count: 65)
        frame[1] = 0xFE
        frame[2] = sequence
        frame[3] = 0x10
        frame[5] = 0x02
        frame[8] = UInt8(payload.count & 0xFF)
        frame[9] = UInt8((payload.count >> 8) & 0xFF)
        frame.replaceSubrange(10..<(10 + payload.count), with: payload)
        let crc = crc16CCITT(Array(frame[1..<(10 + payload.count)]))
        frame[10 + payload.count] = UInt8(crc >> 8)
        frame[11 + payload.count] = UInt8(crc & 0xFF)
        return frame
    }

    private static func validDarkrimCRC(_ frame: [UInt8]) -> Bool {
        guard frame.count >= 14 else { return false }
        let payloadLength = Int(frame[8]) | (Int(frame[9]) << 8)
        guard 10 + payloadLength + 2 <= frame.count else { return false }
        let expected = (UInt16(frame[10 + payloadLength]) << 8) | UInt16(frame[11 + payloadLength])
        return expected == crc16CCITT(Array(frame[1..<(10 + payloadLength)]))
    }

    private static func darkrimBattery(_ frame: [UInt8]) -> Int? {
        let payloadLength = Int(frame[8]) | (Int(frame[9]) << 8)
        var cursor = 10
        let end = min(10 + payloadLength, frame.count)
        while cursor + 2 <= end {
            let type = frame[cursor]
            let length = Int(frame[cursor + 1])
            let valueStart = cursor + 2
            guard valueStart + length <= end else { return nil }
            if type == 0x01, length > 0 { return Int(frame[valueStart]) }
            cursor = valueStart + length
        }
        return nil
    }

    private static func crc16CCITT(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1
            }
        }
        return crc
    }
}

private struct HIDReport {
    let id: UInt32
    let bytes: [UInt8]
}

private final class HIDReportCollector {
    private let lock = NSLock()
    private var reports: [HIDReport] = []
    let buffer: UnsafeMutablePointer<UInt8>
    let capacity: Int

    init(capacity: Int) {
        self.capacity = max(128, capacity)
        buffer = .allocate(capacity: self.capacity)
        buffer.initialize(repeating: 0, count: self.capacity)
    }

    deinit {
        buffer.deinitialize(count: capacity)
        buffer.deallocate()
    }

    func append(id: UInt32, bytes: [UInt8]) {
        lock.lock()
        reports.append(HIDReport(id: id, bytes: bytes))
        if reports.count > 32 { reports.removeFirst(reports.count - 32) }
        lock.unlock()
    }

    func clear() {
        lock.lock()
        reports.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    func take(where predicate: ([UInt8]) -> Bool) -> [UInt8]? {
        lock.lock()
        defer { lock.unlock() }
        for index in reports.indices {
            let report = reports[index]
            var bytes = report.bytes
            if bytes.first != UInt8(truncatingIfNeeded: report.id) {
                bytes.insert(UInt8(truncatingIfNeeded: report.id), at: 0)
            }
            if predicate(bytes) {
                reports.removeSubrange(0...index)
                return bytes
            }
        }
        return nil
    }

    /// Preserve unnumbered payloads exactly; the HID++ path above normalizes IDs.
    func takeRaw(where predicate: (HIDReport) -> Bool) -> HIDReport? {
        lock.lock()
        defer { lock.unlock() }
        for index in reports.indices where predicate(reports[index]) {
            let report = reports[index]
            reports.removeSubrange(0...index)
            return report
        }
        return nil
    }
}

private func accessoryInputReportCallback(
    _ context: UnsafeMutableRawPointer?,
    _ result: IOReturn,
    _ sender: UnsafeMutableRawPointer?,
    _ type: IOHIDReportType,
    _ reportID: UInt32,
    _ report: UnsafeMutablePointer<UInt8>,
    _ reportLength: CFIndex
) {
    guard result == kIOReturnSuccess,
          let context,
          reportLength > 0 else { return }
    let collector = Unmanaged<HIDReportCollector>.fromOpaque(context).takeUnretainedValue()
    collector.append(id: reportID, bytes: Array(UnsafeBufferPointer(start: report, count: Int(reportLength))))
}

private final class HIDAccessorySession {
    private let device: IOHIDDevice
    private let collector: HIDReportCollector
    private let runLoop: CFRunLoop
    private let context: UnsafeMutableRawPointer
    private let runLoopMode = CFRunLoopMode.defaultMode!.rawValue

    init?(device: IOHIDDevice) {
        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return nil }
        self.device = device
        runLoop = CFRunLoopGetCurrent()
        collector = HIDReportCollector(capacity: 256)
        context = Unmanaged.passUnretained(collector).toOpaque()
        IOHIDDeviceScheduleWithRunLoop(device, runLoop, runLoopMode)
        IOHIDDeviceRegisterInputReportCallback(
            device,
            collector.buffer,
            CFIndex(collector.capacity),
            accessoryInputReportCallback,
            context
        )
    }

    deinit {
        IOHIDDeviceUnscheduleFromRunLoop(device, runLoop, runLoopMode)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// Wait for unsolicited reports without sending Feature or Output commands.
    func receive(timeout: TimeInterval, matching: (HIDReport) -> Bool) -> HIDReport? {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while ProcessInfo.processInfo.systemUptime < deadline {
            if let report = collector.takeRaw(where: matching) { return report }
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            if remaining > 0 {
                CFRunLoopRunInMode(CFRunLoopMode.defaultMode!, min(0.2, remaining), true)
            }
        }
        return collector.takeRaw(where: matching)
    }

    func exchange(
        _ report: [UInt8],
        reportID: UInt8,
        timeout: TimeInterval,
        matching: ([UInt8]) -> Bool
    ) -> [UInt8]? {
        collector.clear()
        let result = report.withUnsafeBufferPointer { buffer in
            IOHIDDeviceSetReport(
                device,
                kIOHIDReportTypeOutput,
                CFIndex(reportID),
                buffer.baseAddress!,
                CFIndex(buffer.count)
            )
        }
        guard result == kIOReturnSuccess else { return nil }

        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while ProcessInfo.processInfo.systemUptime < deadline {
            if let reply = collector.take(where: matching) { return reply }
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            CFRunLoopRunInMode(CFRunLoopMode.defaultMode!, min(0.02, remaining), true)
        }
        return collector.take(where: matching)
    }
}
