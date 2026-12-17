import CoreGraphics
import Foundation
import IOKit
import IOKit.graphics
import IOKit.i2c
import os.log

/// Pairs DDC I2C channels (`IOAVService`) to external `CGDirectDisplayID`s on Apple Silicon.
/// Adapted from Crisp (MIT License, github.com/didriksg/Crisp).
enum LeafDDCServiceMatcher {
    struct Identity: Equatable, Sendable {
        let vendor: UInt32
        let product: UInt32
        let serial: UInt32
        let location: String?

        init(vendor: UInt32, product: UInt32, serial: UInt32, location: String? = nil) {
            self.vendor = vendor
            self.product = product
            self.serial = serial
            self.location = location
        }
    }

    struct Result: Equatable, Sendable {
        let byDisplayID: [CGDirectDisplayID: Int]
        let ambiguous: Bool
    }

    static func match(
        services: [Identity?],
        displays: [(id: CGDirectDisplayID, identity: Identity)]
    ) -> Result {
        var serviceByDisplayID: [CGDirectDisplayID: Int] = [:]
        var usedDisplays = Set<CGDirectDisplayID>()
        var unmatched: [Int] = []

        for i in services.indices {
            guard let idty = services[i] else {
                unmatched.append(i)
                continue
            }
            let byLocation = displays.first {
                guard let location = idty.location, !location.isEmpty else { return false }
                return !usedDisplays.contains($0.id) && $0.identity.location == location
            }
            let exact = byLocation ?? displays.first {
                !usedDisplays.contains($0.id)
                    && idty.serial != 0
                    && $0.identity.serial != 0
                    && $0.identity.vendor == idty.vendor
                    && $0.identity.product == idty.product
                    && $0.identity.serial == idty.serial
            }
            let byModel = exact ?? displays.first {
                !usedDisplays.contains($0.id)
                    && $0.identity.vendor == idty.vendor
                    && $0.identity.product == idty.product
            }
            if let matched = byModel {
                serviceByDisplayID[matched.id] = i
                usedDisplays.insert(matched.id)
            } else {
                unmatched.append(i)
            }
        }

        let leftovers = displays.map(\.id).filter { !usedDisplays.contains($0) }.sorted()
        for (n, i) in unmatched.enumerated() where n < leftovers.count {
            serviceByDisplayID[leftovers[n]] = i
        }
        let ambiguous = !unmatched.isEmpty && leftovers.count > 1
        return Result(byDisplayID: serviceByDisplayID, ambiguous: ambiguous)
    }
}

/// Standard MCCS DDC/CI input source codes and capabilities parser (VCP 0x60).
/// Adapted from Crisp (MIT License, github.com/didriksg/Crisp).
enum LeafDDCInputSource {
    static let vcp: UInt8 = 0x60
    static let standard: [UInt16] = [0x0F, 0x10, 0x11, 0x12, 0x1B]

    private static let names: [UInt16: String] = [
        0x01: "VGA 1", 0x02: "VGA 2",
        0x03: "DVI 1", 0x04: "DVI 2",
        0x0F: "DisplayPort 1", 0x10: "DisplayPort 2",
        0x11: "HDMI 1", 0x12: "HDMI 2",
        0x1B: "USB-C"
    ]

    static func name(for value: UInt16) -> String {
        names[value] ?? String(format: "Input 0x%02X", value)
    }

    static func current(fromReply value: UInt16) -> UInt16 {
        value & 0xFF
    }

    static func values(inCapabilities capabilities: String) -> [UInt16]? {
        let chars = Array(capabilities.uppercased())
        guard let start = vcpListStart(in: chars) else { return nil }
        var depth = 1
        var token = ""
        var index = start
        while index < chars.count, depth > 0 {
            let char = chars[index]
            index += 1
            switch char {
            case "(":
                let code = String(token.suffix(2))
                token = ""
                var inner = ""
                var level = 1
                while index < chars.count {
                    let next = chars[index]
                    index += 1
                    if next == "(" {
                        level += 1
                    } else if next == ")" {
                        level -= 1
                        if level == 0 { break }
                    }
                    inner.append(next)
                }
                if code == "60" { return hexValues(inner) }
            case ")":
                depth -= 1
            case " ", "\t", "\n", "\r":
                token = ""
            default:
                token.append(char)
            }
        }
        return nil
    }

    private static func vcpListStart(in chars: [Character]) -> Int? {
        let marker: [Character] = ["V", "C", "P", "("]
        guard chars.count >= marker.count else { return nil }
        for index in 0...(chars.count - marker.count) where Array(chars[index..<(index + marker.count)]) == marker {
            if index > 0, chars[index - 1].isLetter { continue }
            return index + marker.count
        }
        return nil
    }

    private static func hexValues(_ text: String) -> [UInt16] {
        var values: [UInt16] = []
        for word in text.split(whereSeparator: \.isWhitespace) {
            let digits = Array(word)
            guard digits.count.isMultiple(of: 2) else { continue }
            for pair in stride(from: 0, to: digits.count, by: 2) {
                if let value = UInt16(String(digits[pair...(pair + 1)]), radix: 16),
                   value != 0,
                   !values.contains(value) {
                    values.append(value)
                }
            }
        }
        return values
    }
}

enum LeafDDCCapabilities {
    static let replyLength = 38

    static func request(offset: Int) -> [UInt8] {
        let payload: [UInt8] = [0x83, 0xF3, UInt8((offset >> 8) & 0xFF), UInt8(offset & 0xFF)]
        return payload + [payload.reduce(UInt8(0x6E ^ 0x51), ^)]
    }

    static func data(fromReply reply: [UInt8], offset: Int) -> [UInt8]? {
        guard reply.count >= 6, reply[0] == 0x6E, reply[2] == 0xE3 else { return nil }
        let length = Int(reply[1] & 0x7F)
        guard length >= 3, length <= 35, reply.count > length + 2,
              Int(reply[3]) << 8 | Int(reply[4]) == offset else { return nil }
        let checksum = reply[0..<(length + 2)].reduce(UInt8(0x50), ^)
        guard checksum == reply[length + 2] else { return nil }
        return Array(reply[5..<(length + 2)])
    }
}

// MARK: - Runtime Private API Loaders (CoreDisplay + IOAVService)

private let leafCoreDisplayCreateInfoDictionary:
    (@convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?)? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY),
              let sym = dlsym(handle, "CoreDisplay_DisplayCreateInfoDictionary") else { return nil }
        return unsafeBitCast(sym, to: (@convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?).self)
    }()

#if arch(arm64)
private typealias IOAVServiceCreateWithServiceFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
private typealias IOAVServiceReadI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
private typealias IOAVServiceWriteI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

private enum LeafIOAVServiceAPI {
    private static let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)

    static let createWithService: IOAVServiceCreateWithServiceFn? = {
        guard let handle, let sym = dlsym(handle, "IOAVServiceCreateWithService") else { return nil }
        return unsafeBitCast(sym, to: IOAVServiceCreateWithServiceFn.self)
    }()

    static let readI2C: IOAVServiceReadI2CFn? = {
        guard let handle, let sym = dlsym(handle, "IOAVServiceReadI2C") else { return nil }
        return unsafeBitCast(sym, to: IOAVServiceReadI2CFn.self)
    }()

    static let writeI2C: IOAVServiceWriteI2CFn? = {
        guard let handle, let sym = dlsym(handle, "IOAVServiceWriteI2C") else { return nil }
        return unsafeBitCast(sym, to: IOAVServiceWriteI2CFn.self)
    }()
}
#endif

/// DDC/CI I2C service for external monitors (Apple Silicon IOAVService + Intel IOFramebuffer I2C).
/// Adapted from Crisp (MIT License, github.com/didriksg/Crisp).
final class LeafDDCService: @unchecked Sendable {
    static let shared = LeafDDCService()

    static let brightnessVCP: UInt8 = 0x10
    static let volumeVCP: UInt8 = 0x62

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.leaf.mac", category: "ddc")

    private let queuesLock = NSLock()
    private var queues: [CGDirectDisplayID: DispatchQueue] = [:]

    private struct VCPCacheEntry {
        let current: UInt16
        let max: UInt16
        let timestamp: Date
        var isExpired: Bool { Date().timeIntervalSince(timestamp) > 4.0 }
    }
    private let cacheLock = NSLock()
    private var vcpCache: [CGDirectDisplayID: [UInt8: VCPCacheEntry]] = [:]

    private let readStateLock = NSLock()
    private var readFailStreak: [CGDirectDisplayID: Int] = [:]
    private var readQuarantineUntil: [CGDirectDisplayID: Date] = [:]
    private let readQuarantineThreshold = 5
    private let readQuarantineInterval: TimeInterval = 300

#if arch(arm64)
    private let avLock = NSLock()
    private let avBuildLock = NSLock()
    private var avServiceCache: [CGDirectDisplayID: CFTypeRef] = [:]
    private var noChannelSince: [CGDirectDisplayID: Date] = [:]
    private var avTopology: UInt64 = 0
#endif

    private init() {}

    private func queue(for displayID: CGDirectDisplayID) -> DispatchQueue {
        queuesLock.lock()
        defer { queuesLock.unlock() }
        if let existing = queues[displayID] { return existing }
        let q = DispatchQueue(label: "com.leaf.ddc.\(displayID)", qos: .userInitiated)
        queues[displayID] = q
        return q
    }

    func invalidateAllChannelMappings() {
        cacheLock.lock()
        vcpCache.removeAll()
        cacheLock.unlock()

        readStateLock.lock()
        readFailStreak.removeAll()
        readQuarantineUntil.removeAll()
        readStateLock.unlock()

#if arch(arm64)
        avLock.lock()
        avTopology &+= 1
        avServiceCache.removeAll()
        noChannelSince.removeAll()
        avLock.unlock()
#endif
    }

    // MARK: - Public Async API

    func readVCP(displayID: CGDirectDisplayID, command: UInt8, bypassCache: Bool = false) async -> (current: UInt16, max: UInt16)? {
        if !bypassCache {
            let cached = cacheLock.withLock { vcpCache[displayID]?[command] }
            if let cached, !cached.isExpired {
                return (cached.current, cached.max)
            }
        }
        return await withCheckedContinuation { continuation in
            queue(for: displayID).async { [weak self] in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }
                let result = self.readSynchronous(displayID: displayID, command: command)
                if let result {
                    self.cacheLock.lock()
                    self.vcpCache[displayID, default: [:]][command] = VCPCacheEntry(
                        current: result.current, max: result.max, timestamp: Date()
                    )
                    self.cacheLock.unlock()
                }
                continuation.resume(returning: result)
            }
        }
    }

    func writeVCP(displayID: CGDirectDisplayID, command: UInt8, value: UInt16) async -> Bool {
        await withCheckedContinuation { continuation in
            queue(for: displayID).async { [weak self] in
                guard let self else {
                    continuation.resume(returning: false)
                    return
                }
                let ok = self.writeSynchronous(displayID: displayID, command: command, value: value)
                if ok {
                    self.cacheLock.lock()
                    if let prev = self.vcpCache[displayID]?[command] {
                        self.vcpCache[displayID]?[command] = VCPCacheEntry(
                            current: value, max: prev.max, timestamp: Date()
                        )
                    }
                    self.cacheLock.unlock()
                }
                continuation.resume(returning: ok)
            }
        }
    }

    func readInput(displayID: CGDirectDisplayID) async -> UInt16? {
        guard let reply = await readVCP(displayID: displayID, command: LeafDDCInputSource.vcp, bypassCache: true) else {
            return nil
        }
        let val = LeafDDCInputSource.current(fromReply: reply.current)
        return val == 0 ? nil : val
    }

    func writeInput(displayID: CGDirectDisplayID, value: UInt16) async -> Bool {
        await writeVCP(displayID: displayID, command: LeafDDCInputSource.vcp, value: value)
    }

    func readCapabilities(displayID: CGDirectDisplayID) async -> String? {
        await withCheckedContinuation { continuation in
            queue(for: displayID).async { [weak self] in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: self.readCapabilitiesSynchronous(displayID: displayID))
            }
        }
    }

    // MARK: - Core Sync Read/Write

    private func channelLocation(for displayID: CGDirectDisplayID) -> String? {
        guard let dict = leafCoreDisplayCreateInfoDictionary?(displayID)?.takeRetainedValue() as NSDictionary? else {
            return nil
        }
        return dict[kIODisplayLocationKey] as? String
    }

    private func writeSynchronous(displayID: CGDirectDisplayID, command: UInt8, value: UInt16) -> Bool {
#if arch(arm64)
        return arm64Write(displayID: displayID, command: command, value: value)
#else
        return intelWriteSynchronous(displayID: displayID, command: command, value: value)
#endif
    }

    private func readSynchronous(displayID: CGDirectDisplayID, command: UInt8) -> (current: UInt16, max: UInt16)? {
        let quarantined: Bool = {
            readStateLock.lock()
            defer { readStateLock.unlock() }
            guard let until = readQuarantineUntil[displayID] else { return false }
            if Date() < until { return true }
            readQuarantineUntil.removeValue(forKey: displayID)
            readFailStreak[displayID] = 0
            return false
        }()
        guard !quarantined else { return nil }

        let start = DispatchTime.now()
#if arch(arm64)
        let result = arm64Read(displayID: displayID, command: command)
#else
        let result = intelReadSynchronous(displayID: displayID, command: command)
#endif
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000

        readStateLock.lock()
        if result == nil {
            var streak = readFailStreak[displayID, default: 0] + 1
            if elapsedMs >= 3000 { streak = max(streak, readQuarantineThreshold) }
            readFailStreak[displayID] = streak
            if streak >= readQuarantineThreshold {
                readQuarantineUntil[displayID] = Date().addingTimeInterval(readQuarantineInterval)
            }
        } else {
            readFailStreak[displayID] = 0
        }
        readStateLock.unlock()

        return result
    }

    private func readCapabilitiesSynchronous(displayID: CGDirectDisplayID) -> String? {
#if arch(arm64)
        var bytes: [UInt8] = []
        var offset = 0
        for _ in 0..<64 {
            var chunk: [UInt8]?
            for _ in 0..<3 {
                if let data = arm64CapabilitiesChunk(displayID: displayID, offset: offset) {
                    chunk = data
                    break
                }
                Thread.sleep(forTimeInterval: 0.04)
            }
            guard let chunk else { return nil }
            if chunk.isEmpty { break }
            bytes.append(contentsOf: chunk)
            offset += chunk.count
        }
        return bytes.isEmpty ? nil : String(decoding: bytes, as: UTF8.self)
#else
        return nil
#endif
    }

#if arch(arm64)
    private func findAVService(for displayID: CGDirectDisplayID) -> CFTypeRef? {
        avLock.lock()
        if let cached = avServiceCache[displayID] {
            avLock.unlock()
            return cached
        }
        if let since = noChannelSince[displayID], Date().timeIntervalSince(since) < 15 {
            avLock.unlock()
            return nil
        }
        avLock.unlock()

        avBuildLock.lock()
        defer { avBuildLock.unlock() }

        avLock.lock()
        if let cached = avServiceCache[displayID] {
            avLock.unlock()
            return cached
        }
        let topology = avTopology
        avLock.unlock()

        let map = buildAVServiceMap()
        avLock.lock()
        defer { avLock.unlock() }
        guard topology == avTopology else { return nil }
        for (id, svc) in map { avServiceCache[id] = svc }
        let found = avServiceCache[displayID]
        noChannelSince[displayID] = found == nil ? Date() : nil
        return found
    }

    private func buildAVServiceMap() -> [CGDirectDisplayID: CFTypeRef] {
        guard let createWithService = LeafIOAVServiceAPI.createWithService else { return [:] }
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &displayCount)
        guard displayCount > 0 else { return [:] }
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        CGGetOnlineDisplayList(displayCount, &displayIDs, &displayCount)
        let externalIDs = displayIDs.prefix(Int(displayCount)).filter { CGDisplayIsBuiltin($0) == 0 }
        guard !externalIDs.isEmpty else { return [:] }

        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(
            root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator
        ) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }

        var ordered: [CFTypeRef] = []
        var identities: [LeafDDCServiceMatcher.Identity?] = []
        var lastIdentity: LeafDDCServiceMatcher.Identity? = nil

        var entry = IOIteratorNext(iterator)
        while entry != IO_OBJECT_NULL {
            if let da = IORegistryEntryCreateCFProperty(entry, "DisplayAttributes" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
               let pa = da["ProductAttributes"] as? [String: Any],
               let id = Self.displayIdentity(from: pa, location: ioRegistryPath(for: entry)) {
                lastIdentity = id
            }
            if ioClassName(entry) == "DCPAVServiceProxy" {
                let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
                if (location == nil || location == "External"),
                   let svc = createWithService(kCFAllocatorDefault, entry)?.takeRetainedValue() {
                    ordered.append(svc)
                    identities.append(lastIdentity)
                }
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }

        let displays: [(id: CGDirectDisplayID, identity: LeafDDCServiceMatcher.Identity)] = externalIDs.map {
            (id: $0, identity: LeafDDCServiceMatcher.Identity(
                vendor: CGDisplayVendorNumber($0),
                product: CGDisplayModelNumber($0),
                serial: CGDisplaySerialNumber($0),
                location: channelLocation(for: $0)
            ))
        }
        let result = LeafDDCServiceMatcher.match(services: identities, displays: displays)
        var map: [CGDirectDisplayID: CFTypeRef] = [:]
        for (did, idx) in result.byDisplayID where idx < ordered.count {
            map[did] = ordered[idx]
        }
        return map
    }

    private func ioRegistryPath(for entry: io_service_t) -> String? {
        let path = UnsafeMutablePointer<CChar>.allocate(capacity: 1024)
        defer { path.deallocate() }
        guard IORegistryEntryGetPath(entry, kIOServicePlane, path) == KERN_SUCCESS else { return nil }
        return String(cString: path)
    }

    private func ioClassName(_ entry: io_service_t) -> String? {
        let buf = UnsafeMutablePointer<CChar>.allocate(capacity: 128)
        defer { buf.deallocate() }
        guard IOObjectGetClass(entry, buf) == KERN_SUCCESS else { return nil }
        return String(cString: buf)
    }

    private func arm64Send(_ avService: CFTypeRef, _ buf: inout [UInt8]) -> IOReturn {
        guard let writeI2C = LeafIOAVServiceAPI.writeI2C else { return kIOReturnUnsupported }
        var ret = kIOReturnSuccess
        for _ in 0..<2 {
            Thread.sleep(forTimeInterval: 0.01)
            ret = writeI2C(avService, 0x37, 0x51, &buf, UInt32(buf.count))
            guard ret == kIOReturnSuccess else { break }
        }
        return ret
    }

    private func arm64Write(displayID: CGDirectDisplayID, command: UInt8, value: UInt16) -> Bool {
        guard let avService = findAVService(for: displayID) else { return false }
        let payload: [UInt8] = [0x84, 0x03, command, UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
        let checksum = payload.reduce(UInt8(0x6E ^ 0x51), ^)
        var buf = payload + [checksum]
        return arm64Send(avService, &buf) == kIOReturnSuccess
    }

    private func arm64Read(displayID: CGDirectDisplayID, command: UInt8) -> (current: UInt16, max: UInt16)? {
        guard let avService = findAVService(for: displayID),
              let readI2C = LeafIOAVServiceAPI.readI2C else { return nil }
        let payload: [UInt8] = [0x82, 0x01, command]
        let checksum = payload.reduce(UInt8(0x6E ^ 0x51), ^)
        var reqBuf = payload + [checksum]
        guard arm64Send(avService, &reqBuf) == kIOReturnSuccess else { return nil }

        Thread.sleep(forTimeInterval: 0.05)
        var reply = [UInt8](repeating: 0, count: 11)
        guard readI2C(avService, 0x37, 0x51, &reply, UInt32(reply.count)) == kIOReturnSuccess else { return nil }
        guard reply[0] == 0x6E, reply[2] == 0x02, reply[3] == 0x00, reply[4] == command else { return nil }
        let expected = reply[0...9].reduce(UInt8(0x50), ^)
        guard expected == reply[10] else { return nil }
        let maxVal = (UInt16(reply[6]) << 8) | UInt16(reply[7])
        let curVal = (UInt16(reply[8]) << 8) | UInt16(reply[9])
        guard maxVal > 0 || command == LeafDDCInputSource.vcp else { return nil }
        return (curVal, maxVal)
    }

    private func arm64CapabilitiesChunk(displayID: CGDirectDisplayID, offset: Int) -> [UInt8]? {
        guard let avService = findAVService(for: displayID),
              let writeI2C = LeafIOAVServiceAPI.writeI2C,
              let readI2C = LeafIOAVServiceAPI.readI2C else { return nil }
        var req = LeafDDCCapabilities.request(offset: offset)
        guard writeI2C(avService, 0x37, 0x51, &req, UInt32(req.count)) == kIOReturnSuccess else { return nil }
        Thread.sleep(forTimeInterval: 0.05)
        var reply = [UInt8](repeating: 0, count: LeafDDCCapabilities.replyLength)
        guard readI2C(avService, 0x37, 0x51, &reply, UInt32(reply.count)) == kIOReturnSuccess else { return nil }
        return LeafDDCCapabilities.data(fromReply: reply, offset: offset)
    }
#else
    private func intelWriteSynchronous(displayID: CGDirectDisplayID, command: UInt8, value: UInt16) -> Bool {
        false
    }
    private func intelReadSynchronous(displayID: CGDirectDisplayID, command: UInt8) -> (current: UInt16, max: UInt16)? {
        nil
    }
#endif

    static func displayIdentity(
        from productAttributes: [String: Any],
        location: String? = nil
    ) -> LeafDDCServiceMatcher.Identity? {
        func u32(_ value: Any?) -> UInt32? {
            if let v = value as? UInt32 { return v }
            if let v = value as? Int { return UInt32(bitPattern: Int32(truncatingIfNeeded: v)) }
            if let v = value as? NSNumber { return v.uint32Value }
            return nil
        }
        guard let vendor = u32(productAttributes["LegacyManufacturerID"]),
              let product = u32(productAttributes["ProductID"]) else { return nil }
        return LeafDDCServiceMatcher.Identity(
            vendor: vendor,
            product: product,
            serial: u32(productAttributes["SerialNumber"]) ?? 0,
            location: location
        )
    }
}
