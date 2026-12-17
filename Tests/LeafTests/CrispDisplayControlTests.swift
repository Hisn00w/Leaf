import XCTest
@testable import Leaf

final class CrispDisplayControlTests: XCTestCase {
    func testParseSleepDisabledFromPmset() {
        let enabledOutput = """
        System-wide power settings:
         SleepDisabled\t\t1
        Currently in use:
         sleep                1
        """
        let disabledOutput = """
        System-wide power settings:
         SleepDisabled\t\t0
        """
        XCTAssertTrue(ClamshellSleepController.parseSleepDisabled(from: enabledOutput))
        XCTAssertFalse(ClamshellSleepController.parseSleepDisabled(from: disabledOutput))
        XCTAssertFalse(ClamshellSleepController.parseSleepDisabled(from: ""))
    }

    func testDDCServiceMatcherLocationSerialAndFallback() {
        let idA = LeafDDCServiceMatcher.Identity(vendor: 0x10AC, product: 0x4201, serial: 111, location: "IOService:/a")
        let idB = LeafDDCServiceMatcher.Identity(vendor: 0x10AC, product: 0x4201, serial: 222, location: "IOService:/b")
        let matched = LeafDDCServiceMatcher.match(
            services: [idB, idA],
            displays: [(id: 1, identity: idA), (id: 2, identity: idB)]
        )
        XCTAssertEqual(matched.byDisplayID[1], 1)
        XCTAssertEqual(matched.byDisplayID[2], 0)
        XCTAssertFalse(matched.ambiguous)

        let fallback = LeafDDCServiceMatcher.match(
            services: [nil, nil],
            displays: [(id: 10, identity: idA), (id: 20, identity: idB)]
        )
        XCTAssertEqual(fallback.byDisplayID[10], 0)
        XCTAssertEqual(fallback.byDisplayID[20], 1)
        XCTAssertTrue(fallback.ambiguous)
    }

    func testDDCInputCapabilitiesParser() {
        let caps = "(prot(monitor)type(LCD)vcp(02 04 10 12 60(0F 11 12 1B) 62 D6))"
        XCTAssertEqual(LeafDDCInputSource.values(inCapabilities: caps), [0x0F, 0x11, 0x12, 0x1B])
        XCTAssertEqual(LeafDDCInputSource.name(for: 0x1B), "USB-C")
        XCTAssertEqual(LeafDDCInputSource.current(fromReply: 0x0111), 0x11)

        let req = LeafDDCCapabilities.request(offset: 32)
        XCTAssertEqual(req.count, 5)
        XCTAssertEqual(req[0], 0x83)
        XCTAssertEqual(req[1], 0xF3)
    }

    func testBrightnessBoostMath() {
        XCTAssertEqual(LeafBrightnessBoostMath.sliderMax(potentialHeadroom: 1.0), 100)
        XCTAssertEqual(LeafBrightnessBoostMath.sliderMax(potentialHeadroom: 2.0), 200)
        XCTAssertEqual(LeafBrightnessBoostMath.sliderMax(potentialHeadroom: 4.0), 200)

        XCTAssertEqual(LeafBrightnessBoostMath.overlayFactor(brightness: 100, sliderMax: 200, currentEDR: 2.0, potentialHeadroom: 2.0), 1.0)
        XCTAssertEqual(LeafBrightnessBoostMath.overlayFactor(brightness: 150, sliderMax: 200, currentEDR: 1.0, potentialHeadroom: 2.0), 1.12)
        XCTAssertEqual(LeafBrightnessBoostMath.overlayFactor(brightness: 200, sliderMax: 200, currentEDR: 2.0, potentialHeadroom: 2.0), 2.0, accuracy: 0.001)

        XCTAssertGreaterThan(LeafBrightnessBoostMath.externalBoostFactor(brightness: 150, sliderMax: 200), 1.0)
    }

    func testDisplayColorModeOrderingAndTimingMatch() {
        let rgb10 = LeafDisplayColorMode(id: 1, width: 3840, height: 2160, refreshRate: 60, bitDepth: 10, colorMode: "RGBFullRange", hdrMode: "SDR")
        let rgb8 = LeafDisplayColorMode(id: 2, width: 3840, height: 2160, refreshRate: 60, bitDepth: 8, colorMode: "RGBFullRange", hdrMode: "SDR")
        let ycbcr10 = LeafDisplayColorMode(id: 3, width: 3840, height: 2160, refreshRate: 60, bitDepth: 10, colorMode: "YCbCr444LimitedRange", hdrMode: "SDR")
        let sorted = [ycbcr10, rgb8, rgb10].sorted(by: LeafDisplayColorMode.menuOrder)
        XCTAssertEqual(sorted.map(\.id), [1, 2, 3])
        XCTAssertTrue(rgb10.sameTiming(as: ycbcr10))
    }

    func testGammaColorTemperatureDirection() {
        let neutral = LeafGammaService.colorTempFactors(0)
        XCTAssertEqual(neutral.r, 1.0)
        XCTAssertEqual(neutral.g, 1.0)
        XCTAssertEqual(neutral.b, 1.0)

        let warm = LeafGammaService.colorTempFactors(60)
        XCTAssertLessThan(warm.b, warm.r)

        let cool = LeafGammaService.colorTempFactors(-60)
        XCTAssertLessThan(cool.r, cool.b)
    }

    func testNotchHiderAspectAndTwinMatching() {
        let notchedMode = DisplayScaleMode(number: 1, width: 1728, height: 1117, pixelWidth: 3456, pixelHeight: 2234, isHiDPI: true, refreshLabel: "120 Hz", isCurrent: true, isNative: true)
        let twinMode = DisplayScaleMode(number: 2, width: 1728, height: 1080, pixelWidth: 3456, pixelHeight: 2160, isHiDPI: true, refreshLabel: "120 Hz", isCurrent: false, isNative: false)
        let display = DisplayScaleDisplay(
            id: 1,
            name: "Built-in",
            isBuiltIn: true,
            externalIndex: nil,
            currentResolution: "1728 × 1117",
            isHiDPI: true,
            modes: [notchedMode, twinMode],
            availableModes: [notchedMode, twinMode]
        )

        XCTAssertTrue(LeafNotchHider.isSupported(for: display))
        XCTAssertFalse(LeafNotchHider.isNotchHidden(for: display))
        XCTAssertEqual(LeafNotchHider.targetMode(for: display, hideNotch: true)?.number, 2)
    }
}
