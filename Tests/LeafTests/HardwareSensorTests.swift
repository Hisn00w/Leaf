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
        } else {
            for temperature in [
                telemetry.cpuTemperature,
                telemetry.gpuTemperature,
                telemetry.ssdTemperature,
                telemetry.batteryTemperature
            ].compactMap({ $0 }) {
                XCTAssertTrue((10...120).contains(temperature), "implausible temperature \(temperature)")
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
