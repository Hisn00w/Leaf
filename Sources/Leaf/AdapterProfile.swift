import AppKit
import Foundation

/// Read-only description of the charger currently feeding the Mac.
///
/// macOS exposes very little about a USB-C brick: `AdapterDetails` carries the
/// negotiated watts and often nothing else, and the USB PD `FedDetails` entry
/// usually reports only a vendor/product id. Third-party chargers therefore
/// resolve to a generic name until the user names them.
struct AdapterIdentity: Equatable, Sendable {
    var isConnected = false
    var name: String?
    var manufacturer: String?
    var modelHex: String?
    var ratedWatts: Int?
    var vendorHex: String?
    var productHex: String?
    var voltageVolts: Double?
    var currentAmps: Double?

    static let disconnected = AdapterIdentity()

    /// Stable key for user overrides. `VID:PID` wins because it survives a
    /// different wattage negotiation; Apple bricks fall back to their wattage
    /// class, and everything else shares one generic bucket.
    var identityKey: String {
        if let vendorHex, let productHex { return "\(vendorHex):\(productHex)" }
        if let ratedWatts { return "watt-\(ratedWatts)" }
        return "unknown"
    }

    var marketingModel: String? {
        modelHex.flatMap { AdapterDetector.marketingModels[$0] }
    }

    var vendorName: String? {
        vendorHex.flatMap { AdapterDetector.usbVendors[$0] }
    }

    var ratedWattsLabel: String? {
        ratedWatts.map { "\($0) W" }
    }

    var negotiationLabel: String? {
        guard let voltageVolts, let currentAmps else { return nil }
        return String(format: "%.0f V · %.1f A", voltageVolts, currentAmps)
    }

    var protocolLabel: String? {
        if vendorHex != nil { return "USB PD" }
        if name != nil || modelHex != nil { return "USB PD" }
        return nil
    }
}

enum AdapterDetector {
    /// Field-verified only. There is no authoritative public table for Apple
    /// adapter model numbers, so unknown values stay unresolved instead of
    /// guessed.
    static let marketingModels: [String: String] = [
        "0x7016": "A2518",
        "0x7002": "A2166"
    ]

    static let usbVendors: [String: String] = [
        "22D9": "OPPO"
    ]

    /// WattLite's bundled Apple adapter art is keyed by the adapter's
    /// marketed wattage class. The 65 W report maps to 67 W only when the
    /// system also identifies the adapter as model A2518.
    static func appleWattageClass(_ identity: AdapterIdentity) -> Int? {
        let isApple = identity.manufacturer?.localizedCaseInsensitiveContains("Apple") == true
            || identity.vendorHex?.uppercased() == "05AC"
            || identity.name?.localizedCaseInsensitiveContains("Apple") == true
            || identity.marketingModel == "A2518"
        guard isApple else { return nil }

        if identity.marketingModel == "A2518" { return 67 }
        if let watts = identity.ratedWatts,
           [20, 29, 35, 61, 67, 70, 87, 96, 140].contains(watts) {
            return watts
        }
        return nil
    }

    static func identity(adapterDetails: [String: Any]?, fedDetails: [[String: Any]]?) -> AdapterIdentity {
        let adapter = adapterDetails ?? [:]
        let fed = fedDetails?.first {
            integer($0["FedExternalConnected"]) == 1 && integer($0["FedVendorID"]).map { $0 != 0 } == true
        }

        var identity = AdapterIdentity(isConnected: true)
        identity.name = (adapter["Name"] as? String) ?? (adapter["Description"] as? String)
        identity.manufacturer = adapter["Manufacturer"] as? String
        identity.modelHex = hex32(adapter["Model"])
        identity.ratedWatts = integer(adapter["Watts"]).flatMap { (1...400).contains($0) ? $0 : nil }
        identity.voltageVolts = integer(adapter["AdapterVoltage"]).map { Double($0) / 1_000 }
        identity.currentAmps = integer(adapter["Current"]).map { Double($0) / 1_000 }
        if let fed {
            identity.vendorHex = hex16(fed["FedVendorID"])
            identity.productHex = hex16(fed["FedProductID"])
        }
        return identity
    }

    /// Whether the PD identity came back with a usable vendor/product pair.
    static func hasStableIdentity(_ identity: AdapterIdentity) -> Bool {
        guard let vendorHex = identity.vendorHex, let productHex = identity.productHex else { return false }
        return !vendorHex.isEmpty && !productHex.isEmpty && productHex != "0000"
    }

    private static func integer(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber: number.intValue
        case let value as Int: value
        default: nil
        }
    }

    private static func hex16(_ value: Any?) -> String? {
        integer(value).flatMap { $0 > 0 ? String(format: "%04X", $0 & 0xFFFF) : nil }
    }

    private static func hex32(_ value: Any?) -> String? {
        guard let number = value as? NSNumber, number != 0 else { return nil }
        return String(format: "0x%04X", number.uint32Value & 0xFFFF)
    }
}

/// User-provided charger name, model and product image. Stored next to the
/// app's other preferences so a custom name survives relaunches.
struct AdapterOverride: Codable, Equatable, Sendable {
    var name: String = ""
    var model: String = ""
    var protocols: String = ""

    var isEmpty: Bool {
        name.trimmingCharacters(in: .whitespaces).isEmpty
            && model.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

@MainActor
final class AdapterProfileStore: ObservableObject {
    static let shared = AdapterProfileStore()

    @Published private(set) var overrides: [String: AdapterOverride] = [:]

    private static var rootDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Leaf", isDirectory: true)
    }
    private static var storeURL: URL? {
        rootDirectory?.appendingPathComponent("adapters.json")
    }
    private static var imageDirectory: URL? {
        rootDirectory?.appendingPathComponent("adapters", isDirectory: true)
    }

    private init() {
        guard let url = Self.storeURL,
              let data = try? Data(contentsOf: url),
              let loaded = try? JSONDecoder().decode([String: AdapterOverride].self, from: data)
        else { return }
        overrides = loaded
    }

    func override(for key: String) -> AdapterOverride? {
        overrides[key]
    }

    func save(_ entry: AdapterOverride, key: String, image: NSImage?) {
        if entry.isEmpty {
            overrides.removeValue(forKey: key)
            removeImage(key: key)
        } else {
            overrides[key] = entry
        }
        persist()
        if let image, !entry.isEmpty { writeImage(image, key: key) }
    }

    func removeOverride(key: String) {
        overrides.removeValue(forKey: key)
        persist()
        removeImage(key: key)
    }
    func image(for key: String) -> NSImage? {
        guard let url = Self.imageDirectory?.appendingPathComponent("\(Self.fileSafe(key)).png") else { return nil }
        return ThumbnailImageCache.image(at: url)
    }

    func hasImage(for key: String) -> Bool {
        guard let url = Self.imageDirectory?.appendingPathComponent("\(Self.fileSafe(key)).png") else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    func removeImage(key: String) {
        guard let url = Self.imageDirectory?.appendingPathComponent("\(Self.fileSafe(key)).png") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func persist() {
        guard let url = Self.storeURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(overrides) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func writeImage(_ image: NSImage, key: String) {
        guard let directory = Self.imageDirectory else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let square = AdapterProfileStore.square(image, side: 600)
        guard let tiff = square.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else { return }
        try? png.write(to: directory.appendingPathComponent("\(Self.fileSafe(key)).png"), options: .atomic)
    }

    private static func fileSafe(_ key: String) -> String {
        key.replacingOccurrences(of: ":", with: "-")
    }

    /// Centre-crop then letterbox onto a transparent square so user photos of
    /// different shapes line up with the built-in drawing.
    static func square(_ image: NSImage, side: CGFloat) -> NSImage {
        let target = NSSize(width: side, height: side)
        let output = NSImage(size: target)
        output.lockFocus()
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: target).fill()
        let sourceSize = image.size
        guard sourceSize.width > 0, sourceSize.height > 0 else {
            output.unlockFocus()
            return output
        }
        let scale = min(side / sourceSize.width, side / sourceSize.height)
        let drawn = NSSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
        let origin = NSPoint(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2)
        image.draw(in: NSRect(origin: origin, size: drawn))
        output.unlockFocus()
        return output
    }
}

enum AdapterDisplay {
    /// Resolution order: user override, PD vendor table, adapter-reported
    /// name, then a generic label. Nothing is invented beyond what the device
    /// or the user supplied.
    @MainActor
    static func title(identity: AdapterIdentity, override: AdapterOverride?) -> String {
        if let custom = override?.name.nonEmptyTrimmed { return custom }
        if let watts = AdapterDetector.appleWattageClass(identity) {
            return String(format: tr("%d W USB-C 电源适配器"), watts)
        }
        if let name = identity.name?.nonEmptyTrimmed { return name }
        if let vendor = identity.vendorName { return "\(vendor) USB-C" }
        if let watts = identity.ratedWatts { return String(format: tr("%d W USB-C 电源适配器"), watts) }
        return tr("未知 USB-C 电源适配器")
    }

    static func model(identity: AdapterIdentity, override: AdapterOverride?) -> String? {
        if let custom = override?.model.nonEmptyTrimmed { return custom }
        if let marketing = identity.marketingModel { return marketing }
        if let raw = identity.modelHex, AdapterDetector.marketingModels[raw] == nil { return raw }
        if let vendorHex = identity.vendorHex, let productHex = identity.productHex {
            return "\(vendorHex):\(productHex)"
        }
        return nil
    }

    static func protocols(identity: AdapterIdentity, override: AdapterOverride?) -> String? {
        if let custom = override?.protocols.nonEmptyTrimmed { return custom }
        return identity.protocolLabel
    }

    @MainActor
    static func subtitle(identity: AdapterIdentity, override: AdapterOverride?) -> String {
        let appleWatts = AdapterDetector.appleWattageClass(identity)
        let maker = identity.manufacturer?.nonEmptyTrimmed ?? appleWatts.map { _ in "Apple Inc." }
        let modelText = model(identity: identity, override: override).map { tr("型号") + " " + $0 }
        let wattsText = appleWatts.map { "\($0) W" } ?? identity.ratedWattsLabel
        let identityLine = [maker, modelText].compactMap { $0 }.joined(separator: " · ")
        let specificationLine = [wattsText, identity.negotiationLabel].compactMap { $0 }.joined(separator: " · ")
        return [identityLine, specificationLine].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

extension String {
    var nonEmptyTrimmed: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Accumulates energy for one adapter session, so the panel can say how long
/// the Mac has been plugged in and how much it took in.
struct SessionEnergy: Equatable, Sendable {
    private(set) var startedAt: Date?
    private(set) var lastSampleAt: Date?
    private(set) var wattHours: Double = 0
    private(set) var seconds: Double = 0
    /// Seconds that actually carried a wattage reading. Sleep gaps and missing
    /// telemetry advance `seconds` but not this, so the average never pretends
    /// to cover time it did not measure.
    private(set) var sampledSeconds: Double = 0

    var isActive: Bool { startedAt != nil }
    var averageWatts: Double? {
        sampledSeconds > 0 ? wattHours / (sampledSeconds / 3600) : nil
    }

    /// Starts a session, ends it, or integrates one interval. Duplicate or
    /// backwards timestamps contribute nothing.
    mutating func record(watts: Double?, connected: Bool, at date: Date) {
        guard connected else {
            reset()
            return
        }
        guard let startedAt else {
            self.startedAt = date
            self.lastSampleAt = date
            self.wattHours = 0
            self.seconds = 0
            self.sampledSeconds = 0
            return
        }
        guard let last = lastSampleAt else {
            lastSampleAt = date
            return
        }
        let elapsed = date.timeIntervalSince(last)
        guard elapsed > 0 else { return }
        guard elapsed < 120 else {
            // Long gaps (sleep, clock change) are not attributable to a wattage
            // we only sampled once, so keep the timeline without inventing Wh.
            lastSampleAt = date
            seconds += elapsed
            return
        }
        seconds += elapsed
        lastSampleAt = date
        if let watts, watts.isFinite, watts >= 0 {
            wattHours += watts * elapsed / 3600
            sampledSeconds += elapsed
        }
    }

    mutating func reset() {
        startedAt = nil
        lastSampleAt = nil
        wattHours = 0
        seconds = 0
        sampledSeconds = 0
    }

    @MainActor
    var durationText: String? {
        guard startedAt != nil else { return nil }
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 { return String(format: tr("%d 小时 %d 分"), hours, minutes) }
        return String(format: tr("%d 分钟"), max(minutes, 1))
    }
    var wattHoursText: String? {
        guard startedAt != nil else { return nil }
        return String(format: "%.1f Wh", wattHours)
    }

    var averageWattsText: String? {
        guard let averageWatts, averageWatts.isFinite else { return nil }
        return String(format: "%.1f W", averageWatts)
    }
}
