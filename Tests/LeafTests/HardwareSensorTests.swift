import XCTest
@testable import Leaf

/// The sensor card reads CPU/GPU/SSD/battery from SMC. These checks pin the
/// shapes the UI relies on rather than the machine-specific readings.
final class HardwareSensorTests: XCTestCase {
    func testSnapshotReportsEachSensorIndependently() {
        let telemetry = HardwareTelemetry.read()
        // A failed SMC open reports an error and no readings; otherwise every
        // reading that exists must be a plausible temperature.
        if let error = telemetry.readError {
            XCTAssertFalse(error.isEmpty)
            XCTAssertNil(telemetry.cpuTemperature)
            XCTAssertNil(telemetry.gpuTemperature)
            XCTAssertNil(telemetry.ssdTemperature)
            XCTAssertNil(telemetry.batteryTemperature)
            XCTAssertNil(telemetry.socPowerWatts)
            XCTAssertNil(telemetry.systemPowerWatts)
        } else {
            for temperature in [
                telemetry.cpuTemperature,
                telemetry.gpuTemperature,
                telemetry.ssdTemperature,
                telemetry.batteryTemperature
            ].compactMap({ $0 }) {
                XCTAssertTrue((10...120).contains(temperature), "implausible temperature \(temperature)")
            }
            for power in [telemetry.socPowerWatts, telemetry.systemPowerWatts].compactMap({ $0 }) {
                XCTAssertTrue((0...1000).contains(power), "implausible power \(power)")
            }
        }
    }

    @MainActor
    func testBatteryTemperatureFallsBackToSMCSensor() {
        XCTAssertEqual(BatteryTemperatureResolver.resolve(registryCelsius: 31.5, smcCelsius: 33.6) ?? 0, 31.5, accuracy: 0.001)
        XCTAssertEqual(BatteryTemperatureResolver.resolve(registryCelsius: nil, smcCelsius: 33.6) ?? 0, 33.6, accuracy: 0.001)
        XCTAssertNil(BatteryTemperatureResolver.resolve(registryCelsius: nil, smcCelsius: nil))
        XCTAssertEqual(
            BatteryTemperatureResolver.resolve(registryCelsius: .nan, smcCelsius: 33.6) ?? 0,
            33.6,
            accuracy: 0.001,
            "a non-finite registry value must not mask a usable SMC reading"
        )
    }

    func testGPUUtilizationNormalizesPercentWithoutOnePercentSpike() {
        XCTAssertEqual(GPUUtilizationReader.normalize(12) ?? -1, 0.12, accuracy: 0.0001)
        XCTAssertEqual(GPUUtilizationReader.normalize(0.4) ?? -1, 0.004, accuracy: 0.0001)
        XCTAssertEqual(GPUUtilizationReader.normalize(1) ?? -1, 0.01, accuracy: 0.0001)
        XCTAssertEqual(GPUUtilizationReader.utilization(in: ["Device Utilization %": 1]) ?? -1, 0.01, accuracy: 0.0001)
        XCTAssertEqual(GPUUtilizationReader.normalize(100) ?? -1, 1.0, accuracy: 0.0001)
        XCTAssertNil(GPUUtilizationReader.normalize(-3))
        XCTAssertNil(GPUUtilizationReader.normalize(250))
        XCTAssertEqual(
            GPUUtilizationReader.utilization(in: ["Device Utilization %": 37]) ?? -1,
            0.37,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            GPUUtilizationReader.utilization(in: ["Renderer Utilization %": 8]) ?? -1,
            0.08,
            accuracy: 0.0001
        )
    }

    func testTransientMissingTemperatureCarriesLastGoodValue() {
        let now = Date()
        let previous = HardwareTelemetry(
            sampledAt: now.addingTimeInterval(-4),
            cpuTemperature: 44.5, gpuTemperature: 43.0, ssdTemperature: 30,
            batteryTemperature: 29, socPowerWatts: 10, systemPowerWatts: 18,
            fans: [FanTelemetry(index: 0, currentRPM: 1800, minimumRPM: 1200, maximumRPM: 5000)],
            readError: nil
        )
        let transient = HardwareTelemetry(
            sampledAt: now,
            cpuTemperature: nil, gpuTemperature: nil, ssdTemperature: nil,
            batteryTemperature: nil, socPowerWatts: nil, systemPowerWatts: nil,
            fans: [], readError: nil
        )
        let merged = transient.carryingForwardMissingValues(from: previous)
        XCTAssertEqual(merged.cpuTemperature, 44.5)
        XCTAssertEqual(merged.gpuTemperature, 43.0)
        XCTAssertEqual(merged.socPowerWatts, 10)
        XCTAssertEqual(merged.fans.first?.currentRPM, 1800)

        let stalePrevious = HardwareTelemetry(
            sampledAt: now.addingTimeInterval(-120),
            cpuTemperature: 44.5, gpuTemperature: nil, ssdTemperature: nil,
            batteryTemperature: nil, socPowerWatts: nil, systemPowerWatts: nil,
            fans: [], readError: nil
        )
        XCTAssertNil(transient.carryingForwardMissingValues(from: stalePrevious).cpuTemperature)
        let failed = HardwareTelemetry(
            sampledAt: now,
            cpuTemperature: nil, gpuTemperature: nil, ssdTemperature: nil,
            batteryTemperature: nil, socPowerWatts: nil, systemPowerWatts: nil,
            fans: [], readError: "AppleSMC 读取不可用"
        )
        XCTAssertNil(failed.carryingForwardMissingValues(from: previous).cpuTemperature)
    }

    func testFanTelemetryStaysInsideReportedRange() {
        let telemetry = HardwareTelemetry.read()
        for fan in telemetry.fans {
            if fan.maximumRPM > 0 {
                XCTAssertLessThanOrEqual(fan.minimumRPM, fan.maximumRPM)
            }
            XCTAssertGreaterThanOrEqual(fan.currentRPM, 0)
            XCTAssertEqual(fan.id, fan.index)
        }
    }
}
