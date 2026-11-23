import CoreGraphics
import Darwin
import Foundation

/// Optional WindowServer bridge. Resolve symbols at runtime so unsupported macOS
/// versions retain the public Core Graphics path rather than failing to launch.
enum NativeScaledDisplayModes {
    private typealias ReadIndex = @convention(c) (UInt32, UnsafeMutablePointer<Int32>) -> Void
    private typealias ReadDescription = @convention(c) (UInt32, Int32, UnsafeMutableRawPointer, Int32) -> Void
    private typealias Configure = @convention(c) (CGDisplayConfigRef, UInt32, Int32) -> Int32
    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let library, let address = dlsym(library, name) else { return nil }
        return unsafeBitCast(address, to: type)
    }

    static func read(displayID: UInt32) -> [DisplayScaleMode] {
        guard let countModes = symbol("CGSGetNumberOfDisplayModes", as: ReadIndex.self),
              let currentMode = symbol("CGSGetCurrentDisplayMode", as: ReadIndex.self),
              let describe = symbol("CGSGetDisplayModeDescriptionOfLength", as: ReadDescription.self),
              symbol("CGSConfigureDisplayMode", as: Configure.self) != nil else { return [] }
        var count: Int32 = 0
        var current: Int32 = -1
        countModes(displayID, &count)
        currentMode(displayID, &current)
        guard count > 0, count < 10_000 else { return [] }
        return (0..<count).compactMap { index in
            // The 0xD4 description includes logical dimensions, refresh and density.
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: 0xD4, alignment: 8)
            defer { buffer.deallocate() }
            buffer.initializeMemory(as: UInt8.self, repeating: 0, count: 0xD4)
            describe(displayID, index, buffer, 0xD4)
            return decode(buffer, current: current)
        }
    }

    static func decode(_ buffer: UnsafeRawPointer, current: Int32) -> DisplayScaleMode? {
        let flags = buffer.load(fromByteOffset: 4, as: UInt32.self)
        let number = buffer.load(fromByteOffset: 0, as: Int32.self)
        let width = Int(buffer.load(fromByteOffset: 8, as: UInt32.self))
        let height = Int(buffer.load(fromByteOffset: 12, as: UInt32.self))
        let refresh = buffer.load(fromByteOffset: 190, as: UInt16.self)
        let density = buffer.load(fromByteOffset: 208, as: Float.self)
        guard number >= 0, width > 0, height > 0,
              width <= 32768, height <= 32768,
              density.isFinite, density >= 1, density <= 4 else { return nil }
        let pixelWidth = Int((Float(width) * density).rounded())
        let pixelHeight = Int((Float(height) * density).rounded())
        guard width > 0, height > 0 else { return nil }
        return DisplayScaleMode(
            number: -Int(number) - 1, width: width, height: height,
            pixelWidth: pixelWidth, pixelHeight: pixelHeight,
            isHiDPI: density > 1, refreshLabel: refresh > 1 ? "\(refresh) Hz" : nil,
            isCurrent: number == current, isNative: flags & 0x02000000 != 0 && density == 1,
            isDefault: flags & 0x00000004 != 0, scaledModeNumber: number
        )
    }

    static func set(_ target: DisplayScaleMode, displayID: UInt32) -> Bool {
        guard let number = target.scaledModeNumber,
              let configure = symbol("CGSConfigureDisplayMode", as: Configure.self),
              read(displayID: displayID).contains(where: {
                  $0.scaledModeNumber == number && $0.width == target.width
                      && $0.height == target.height && $0.pixelWidth == target.pixelWidth
                      && $0.pixelHeight == target.pixelHeight && $0.refreshLabel == target.refreshLabel
              }) else { return false }
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success,
              let configuration else { return false }
        guard configure(configuration, displayID, number) == CGError.success.rawValue else {
            CGCancelDisplayConfiguration(configuration)
            return false
        }
        return CGCompleteDisplayConfiguration(configuration, .permanently) == .success
    }
}
