import XCTest
@testable import Leaf

final class DisplayScalingTests: XCTestCase {
    func testResolutionSliderKeepsHigherModesAndPrefersCurrentRenderingStyle() {
        let modes = [
            mode(1, 1280, 720, hidpi: true, refresh: "100 Hz", current: true),
            mode(2, 1280, 720, hidpi: false, refresh: "100 Hz"),
            mode(3, 1600, 900, hidpi: true, refresh: "100 Hz"),
            mode(4, 1920, 1080, hidpi: false, refresh: "100 Hz"),
            mode(5, 2048, 1152, hidpi: true, refresh: "100 Hz")
        ]

        let result = DisplayScaleModeSelector.resolutionSliderModes(from: modes, current: modes[0])

        XCTAssertEqual(result.map(\.resolution), ["1280 × 720", "1600 × 900", "1920 × 1080", "2048 × 1152"])
        XCTAssertTrue(result[0].isCurrent)
        XCTAssertTrue(result[1].isHiDPI)
        XCTAssertFalse(result[2].isHiDPI, "Use a size's only available rendering style when the current style is unavailable")
        XCTAssertEqual(result.last?.resolution, "2048 × 1152", "The slider must include the highest available size")
    }

    func testRefreshRateChoicesStayOnCurrentResolutionAndRenderingStyle() {
        let modes = [
            mode(1, 1920, 1080, hidpi: true, refresh: "60 Hz"),
            mode(2, 1920, 1080, hidpi: true, refresh: "120 Hz", current: true),
            mode(3, 1920, 1080, hidpi: false, refresh: "144 Hz"),
            mode(4, 2560, 1440, hidpi: true, refresh: "120 Hz")
        ]

        let result = DisplayScaleModeSelector.refreshModes(from: modes, current: modes[1])

        XCTAssertEqual(result.map(\.refreshLabel), ["60 Hz", "120 Hz"])
        XCTAssertTrue(result.contains(where: \.isCurrent))
        XCTAssertTrue(result.allSatisfy { $0.width == 1920 && $0.height == 1080 && $0.isHiDPI })
    }

    func testScaledCatalogPreservesLogicalSizeAndSwitchingIdentifier() {
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 0xD4, alignment: 8)
        defer { buffer.deallocate() }
        buffer.initializeMemory(as: UInt8.self, repeating: 0, count: 0xD4)
        buffer.storeBytes(of: Int32(42), toByteOffset: 0, as: Int32.self)
        buffer.storeBytes(of: UInt32(2048), toByteOffset: 8, as: UInt32.self)
        buffer.storeBytes(of: UInt32(1152), toByteOffset: 12, as: UInt32.self)
        buffer.storeBytes(of: UInt16(100), toByteOffset: 190, as: UInt16.self)
        buffer.storeBytes(of: Float(2), toByteOffset: 208, as: Float.self)
        let high = NativeScaledDisplayModes.decode(buffer, current: 1)!
        XCTAssertEqual(high.resolution, "2048 × 1152")
        XCTAssertEqual(high.pixelWidth, 4096)
        XCTAssertEqual(high.scaledModeNumber, 42)
        XCTAssertTrue(high.isHiDPI)
        let low = mode(1, 1280, 720, hidpi: true, refresh: "100 Hz", current: true)
        let choices = DisplayScaleModeSelector.resolutionSliderModes(from: [low, high], current: low)
        XCTAssertEqual(choices.last?.scaledModeNumber, 42)
        XCTAssertFalse(choices.last!.isCurrent)
        buffer.storeBytes(of: Float.nan, toByteOffset: 208, as: Float.self)
        XCTAssertNil(NativeScaledDisplayModes.decode(buffer, current: 1))
    }

    func testMainDisplayTranslationPreservesRelativePositions() {
        let origins: [UInt32: CGPoint] = [1: CGPoint(x: 0, y: 0), 2: CGPoint(x: -2048, y: -100), 3: CGPoint(x: 1728, y: 300)]
        let placements = MainDisplayConfiguration.placements(origins: origins, mainID: 2)!
        XCTAssertEqual(placements.first, DisplayPlacement(id: 2, x: 0, y: 0))
        XCTAssertTrue(placements.contains(DisplayPlacement(id: 1, x: 2048, y: 100)))
        XCTAssertTrue(placements.contains(DisplayPlacement(id: 3, x: 3776, y: 400)))
        XCTAssertNil(MainDisplayConfiguration.placements(origins: origins, mainID: 99))
        XCTAssertNil(MainDisplayConfiguration.placements(origins: [1: .zero, 2: CGPoint(x: CGFloat.infinity, y: 0)], mainID: 1))
    }

    func testBuiltInDisplayReportsNoSwitchableResolutions() {
        // The built-in panel keeps Apple-managed scaling; the page must not
        // offer a resolution slider there even though modes exist.
        let display = DisplayScaleDisplay(
            id: 1,
            name: "Built-in",
            isBuiltIn: true,
            externalIndex: nil,
            currentResolution: "1728 × 1117",
            isHiDPI: true,
            modes: [mode(1, 1728, 1117, hidpi: true, refresh: "120 Hz", current: true)],
            availableModes: [mode(1, 1728, 1117, hidpi: true, refresh: "120 Hz", current: true)]
        )
        XCTAssertTrue(display.isBuiltIn)
        XCTAssertEqual(display.modes.count, 1, "The built-in path exposes modes for facts only, not for switching")
    }

    private func mode(
        _ number: Int,
        _ width: Int,
        _ height: Int,
        hidpi: Bool,
        refresh: String,
        current: Bool = false
    ) -> DisplayScaleMode {
        DisplayScaleMode(
            number: number,
            width: width,
            height: height,
            pixelWidth: hidpi ? width * 2 : width,
            pixelHeight: hidpi ? height * 2 : height,
            isHiDPI: hidpi,
            refreshLabel: refresh,
            isCurrent: current,
            isNative: false
        )
    }
}
