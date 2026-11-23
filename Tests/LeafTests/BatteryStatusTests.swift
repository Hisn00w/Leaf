import XCTest
@testable import Leaf

final class BatteryStatusTests: XCTestCase {
    func testLevelSymbolFollowsSupportedQuarterSymbols() {
        XCTAssertEqual(BatterySymbols.symbol(percentage: 100), "battery.100percent")
        XCTAssertEqual(BatterySymbols.symbol(percentage: 87), "battery.75percent")
        XCTAssertEqual(BatterySymbols.symbol(percentage: 50), "battery.50percent")
        XCTAssertEqual(BatterySymbols.symbol(percentage: 12), "battery.0percent")
        XCTAssertEqual(BatterySymbols.symbol(percentage: 0), "battery.0percent")
    }

    func testSignedWattsCollapseNearZero() {
        XCTAssertEqual(BatteryPowerFormat.watts(nil), "— W")
        XCTAssertEqual(BatteryPowerFormat.watts(0.04, signed: true), "0.0 W")
        XCTAssertEqual(BatteryPowerFormat.watts(26.56, signed: true), "+26.6 W")
        XCTAssertEqual(BatteryPowerFormat.watts(-7.5, signed: true), "−7.5 W")
        XCTAssertEqual(BatteryPowerFormat.watts(34.06), "34.1 W")
    }

    func testActivityFromPowerFlow() {
        XCTAssertEqual(DeviceBatteryReading().activity, .missing)
        XCTAssertEqual(
            DeviceBatteryReading(isPresent: true, percentage: 100, isFullyCharged: true, powerSource: .adapter).activity,
            .full
        )
        XCTAssertEqual(
            DeviceBatteryReading(isPresent: true, percentage: 87, isCharging: true, powerSource: .adapter, batteryWatts: 26).activity,
            .charging
        )
        XCTAssertEqual(
            DeviceBatteryReading(isPresent: true, percentage: 90, powerSource: .adapter, batteryWatts: -2).activity,
            .dischargingWhilePluggedIn
        )
        XCTAssertEqual(
            DeviceBatteryReading(isPresent: true, percentage: 80, powerSource: .adapter, batteryWatts: 0).activity,
            .idleOnAdapter
        )
        XCTAssertEqual(
            DeviceBatteryReading(isPresent: true, percentage: 64, powerSource: .battery, batteryWatts: -8).activity,
            .discharging
        )
    }

    func testHealthUsesFullChargeAgainstDesignCapacity() {
        let percent = BatteryHealth.percent(fullChargeMilliampHours: 8379, designMilliampHours: 8694)
        XCTAssertEqual(percent ?? 0, 96.4, accuracy: 0.1)
        XCTAssertNil(BatteryHealth.percent(fullChargeMilliampHours: 100, designMilliampHours: 0))
    }

    func testPowerFlowSplitsInputIntoBatteryAndSystem() {
        let reading = DeviceBatteryReading(
            isPresent: true,
            percentage: 80,
            isCharging: true,
            powerSource: .adapter,
            batteryWatts: 26.56,
            adapterInputWatts: 34.06,
            systemLoadWatts: 7.5
        )
        let amounts = PowerFlowAmounts.make(from: reading)
        XCTAssertTrue(amounts.pluggedIn)
        XCTAssertEqual(amounts.input, 34.06, accuracy: 0.001)
        XCTAssertEqual(amounts.intoBattery, 26.56, accuracy: 0.001)
        XCTAssertEqual(amounts.system, 7.5, accuracy: 0.001)
        XCTAssertEqual(amounts.loss, 0, accuracy: 0.001)
    }

    func testPowerFlowFallsBackToSystemLoadWhenIdleOnAdapter() {
        let reading = DeviceBatteryReading(
            isPresent: true,
            percentage: 100,
            isFullyCharged: true,
            powerSource: .adapter,
            batteryWatts: 0,
            adapterInputWatts: 16.3,
            systemLoadWatts: 16.3
        )
        let amounts = PowerFlowAmounts.make(from: reading)
        XCTAssertEqual(amounts.intoBattery, 0, accuracy: 0.001)
        XCTAssertEqual(amounts.system, 16.3, accuracy: 0.001)
        XCTAssertTrue(amounts.hasFlow)
    }

    func testPowerFlowUsesDischargeWhenUnplugged() {
        let reading = DeviceBatteryReading(
            isPresent: true,
            percentage: 60,
            powerSource: .battery,
            batteryWatts: -12.4
        )
        let amounts = PowerFlowAmounts.make(from: reading)
        XCTAssertFalse(amounts.pluggedIn)
        XCTAssertEqual(amounts.input, 12.4, accuracy: 0.001)
        XCTAssertEqual(amounts.system, 12.4, accuracy: 0.001)
        XCTAssertEqual(amounts.intoBattery, 0, accuracy: 0.001)
    }

    func testCPUEstimateStaysInReasonableBand() {
        XCTAssertEqual(PowerFlowSplit.cpuShare(cpuUsage: 0), 0.25, accuracy: 0.001)
        XCTAssertEqual(PowerFlowSplit.cpuShare(cpuUsage: 1), 0.80, accuracy: 0.001)
        XCTAssertEqual(PowerFlowSplit.cpuShare(cpuUsage: 0.5), 0.525, accuracy: 0.001)
        XCTAssertEqual(PowerFlowSplit.cpuShare(cpuUsage: -1), 0.25, accuracy: 0.001)
    }

    func testLayoutKeepsEveryNodeInsideTheCanvasAndSeparated() {
        let sizes = [CGSize(width: 316, height: 176), CGSize(width: 380, height: 176), CGSize(width: 280, height: 176)]
        let scenarios: [(PowerFlowAmounts, Double)] = [
            (PowerFlowAmounts(input: 85, intoBattery: 61.2, system: 23.7, pluggedIn: true), 0.42),
            (PowerFlowAmounts(input: 16.3, intoBattery: 0, system: 16.3, pluggedIn: true), 0.05),
            (PowerFlowAmounts(input: 30, intoBattery: 0, system: 30, pluggedIn: false), 0.9),
            (PowerFlowAmounts(input: 100, intoBattery: 2, system: 10, pluggedIn: true), 0.55),
            (PowerFlowAmounts(input: 65, intoBattery: 0.4, system: 62, pluggedIn: true), 0.8),
            (PowerFlowAmounts(input: 10, intoBattery: 9.6, system: 0.4, pluggedIn: true), 0.02),
            (PowerFlowAmounts(input: 0, intoBattery: 0, system: 0, pluggedIn: false), 0)
        ]
        for size in sizes {
            for (amounts, cpu) in scenarios {
                let layout = PowerFlowLayout(size: size, amounts: amounts, cpuUsage: cpu)
                for node in layout.nodes {
                    XCTAssertGreaterThanOrEqual(node.frame.minX, -0.5, "\(node.id) at \(size)")
                    XCTAssertLessThanOrEqual(node.frame.maxX, size.width + 0.5, "\(node.id) at \(size)")
                    XCTAssertGreaterThanOrEqual(node.frame.minY, -0.5, "\(node.id) at \(size)")
                    XCTAssertLessThanOrEqual(node.frame.maxY, size.height + 0.5, "\(node.id) at \(size)")
                }
                for ribbon in layout.ribbons {
                    XCTAssertLessThan(ribbon.start.maxX, ribbon.end.minX, "\(ribbon.id) at \(size)")
                    XCTAssertGreaterThanOrEqual(ribbon.start.height, 3.9, "\(ribbon.id) at \(size)")
                }
                for label in layout.labels {
                    XCTAssertLessThanOrEqual(label.point.x, size.width - 4, "\(label.id) at \(size)")
                    XCTAssertGreaterThanOrEqual(label.point.y, 8, "\(label.id) at \(size)")
                    XCTAssertLessThanOrEqual(label.point.y, size.height - 8, "\(label.id) at \(size)")
                }
                for outer in layout.labels {
                    for inner in layout.labels where inner.id != outer.id {
                        guard abs(inner.point.x - outer.point.x) < 45 else { continue }
                        XCTAssertGreaterThan(
                            abs(inner.point.y - outer.point.y),
                            13,
                            "\(outer.id) overlaps \(inner.id) at \(size) \(amounts)"
                        )
                    }
                }
                if let battery = layout.nodes.first(where: { $0.id == "battery" }),
                   let system = layout.nodes.first(where: { $0.id == "system" }) {
                    XCTAssertLessThan(battery.frame.maxY, system.frame.minY, "battery/system overlap at \(size)")
                }
            }
        }
    }

    func testRibbonThicknessFollowsWatts() {
        let layout = PowerFlowLayout(
            size: CGSize(width: 316, height: 176),
            amounts: PowerFlowAmounts(input: 100, intoBattery: 70, system: 30, pluggedIn: true),
            cpuUsage: 0.4
        )
        guard let batteryRibbon = layout.ribbons.first(where: { $0.id == "source-battery" }),
              let systemRibbon = layout.ribbons.first(where: { $0.id == "source-system" })
        else { return XCTFail("missing ribbons") }
        XCTAssertEqual(batteryRibbon.start.height / systemRibbon.start.height, 70.0 / 30.0, accuracy: 0.15)
    }

    func testChargingPauseStaysUnavailableWithoutPrivilegedControl() {
        let charging = DeviceBatteryReading(
            isPresent: true,
            percentage: 80,
            isCharging: true,
            powerSource: .adapter,
            batteryWatts: 26
        )
        XCTAssertFalse(ChargingControl.isPrivilegedControlAvailable)
        XCTAssertFalse(ChargingControl.canPause(charging))

        var unplugged = charging
        unplugged.powerSource = .battery
        XCTAssertFalse(ChargingControl.canPause(unplugged))

        var full = charging
        full.isFullyCharged = true
        XCTAssertFalse(ChargingControl.canPause(full))
        XCTAssertFalse(ChargingControl.canPause(DeviceBatteryReading()))
    }

    func testPowerFlowKeepsActualPercentageForUnpluggedSource() {
        let reading = DeviceBatteryReading(
            isPresent: true,
            percentage: 42,
            powerSource: .battery,
            batteryWatts: -8
        )
        let amounts = PowerFlowAmounts.make(from: reading)
        XCTAssertEqual(amounts.percentage, 42)
        XCTAssertFalse(amounts.pluggedIn)

        let layout = PowerFlowLayout(size: CGSize(width: 316, height: 176), amounts: amounts, cpuUsage: 0.3)
        guard let source = layout.nodes.first(where: { $0.id == "source" }) else {
            return XCTFail("missing source node")
        }
        XCTAssertEqual(source.symbol, "battery.50percent", "the source icon must reflect the real level, not a full battery")
    }

    func testSingleFlowDoesNotRepeatItsWattage() {
        let pluggedInIdle = PowerFlowLayout(
            size: CGSize(width: 316, height: 176),
            amounts: PowerFlowAmounts(input: 16, intoBattery: 0, system: 16, pluggedIn: true),
            cpuUsage: 0.2
        )
        XCTAssertFalse(pluggedInIdle.labels.contains { $0.id == "system-label" }, "the source caption already shows the only flow")
        XCTAssertFalse(pluggedInIdle.labels.contains { $0.id == "battery-label" })

        let split = PowerFlowLayout(
            size: CGSize(width: 316, height: 176),
            amounts: PowerFlowAmounts(input: 60, intoBattery: 40, system: 20, pluggedIn: true),
            cpuUsage: 0.2
        )
        XCTAssertEqual(split.labels.map(\.id).sorted(), ["battery-label", "cpu-label", "other-label", "system-label"])
    }

    func testLiveReadStaysWithinBatteryRange() {        let reading = DeviceBatteryReader.read()
        if reading.isPresent {
            XCTAssertTrue((0...100).contains(reading.percentage))
        } else {
            XCTAssertNil(reading.batteryWatts)
        }
        if let watts = reading.batteryWatts {
            XCTAssertTrue(watts.isFinite)
        }
        if let input = reading.adapterInputWatts {
            XCTAssertGreaterThanOrEqual(input, 0)
        }
    }
}
