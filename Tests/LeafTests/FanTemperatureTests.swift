import Darwin
import HardwareSensors
import XCTest
@testable import Leaf

/// All fan writes in this suite use a fake runtime. Real SMC writes and
/// administrator prompts must never be triggered by automated checks.
final class FanTemperatureTests: XCTestCase {
    func testPresetWorkerConnectsToExpectedParentWithoutWriting() throws {
        let path = "/private/tmp/leaf-test-" + UUID().uuidString
        let listener = FanPresetSocket.socketFD()
        defer { close(listener); unlink(path) }
        guard FanPresetSocket.address(path, { Darwin.bind(listener, $0, $1) }) == 0,
              listen(listener, 1) == 0 else { throw POSIXError(.EIO) }
        let done = expectation(description: "Connected and closed")
        DispatchQueue.global().async {
            XCTAssertEqual(FanPresetSocket.run(path: path, parent: getpid()), 0)
            done.fulfill()
        }
        var event = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
        if poll(&event, 1, 2000) > 0 { close(accept(listener, nil, nil)) }
        wait(for: [done], timeout: 3)
    }

    func testPresetConnectionReusesWorkerAndRestoresOnDisconnect() throws {
        for commands: [UInt8] in [[1, 2, 3], [1, 2, 3, 0], [1, 2, 3, 255]] {
            var pair: [Int32] = [-1, -1]
            guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { throw POSIXError(.EIO) }
            defer { close(pair[0]); close(pair[1]) }
            let client = pair[0]
            XCTAssertEqual(commands.withUnsafeBytes { write(client, $0.baseAddress, $0.count) }, commands.count)
            shutdown(client, SHUT_WR)
            var writes: [Double] = []
            FanPresetSocket.serve(pair[1]) { writes.append($0); return 0 }
            XCTAssertEqual(writes, [0.35, 0.50, 0.80, -1])
        }
    }

    private let rule = FanTemperatureRule(threshold: 70, rpm: 3000)

    private func sample(_ cpu: Double?, gpu: Double? = nil, age: TimeInterval = 0) -> HardwareTelemetry {
        HardwareTelemetry(sampledAt: Date().addingTimeInterval(-age), cpuTemperature: cpu,
                          gpuTemperature: gpu, ssdTemperature: nil, batteryTemperature: nil,
                          socPowerWatts: nil, systemPowerWatts: nil,
                          fans: [FanTelemetry(index: 0, currentRPM: 2000, minimumRPM: 1200, maximumRPM: 5800)], readError: nil)
    }

    func testThresholdAndThreeDegreeHysteresis() {
        var thermostat = FanThermostat()
        XCTAssertEqual(thermostat.evaluate(rule: rule, telemetry: sample(69)).command, .system)
        XCTAssertEqual(thermostat.evaluate(rule: rule, telemetry: sample(70)).command, .rpm(3000))
        XCTAssertEqual(thermostat.evaluate(rule: rule, telemetry: sample(68)).command, .rpm(3000))
        XCTAssertEqual(thermostat.evaluate(rule: rule, telemetry: sample(67)).command, .system)
        XCTAssertEqual(thermostat.evaluate(rule: rule, telemetry: sample(68)).command, .system)
        XCTAssertEqual(thermostat.evaluate(rule: rule, telemetry: sample(50, gpu: 75)).command, .rpm(3000))
    }

    func testHeatProtectionLatchesUntilNinetyDegrees() {
        var thermostat = FanThermostat()
        XCTAssertEqual(thermostat.evaluate(rule: rule, telemetry: sample(95)).status.phase, .heatProtection)
        XCTAssertEqual(thermostat.evaluate(rule: rule, telemetry: sample(93)).command, .system)
        XCTAssertTrue(thermostat.isProtecting)
        XCTAssertEqual(thermostat.evaluate(rule: rule, telemetry: sample(90)).command, .rpm(3000))
        XCTAssertFalse(thermostat.isProtecting)
    }

    func testMissingInvalidOrStaleTemperatureReturnsToSystem() {
        for telemetry in [sample(nil), sample(.nan), sample(150), sample(75, age: 30)] {
            var thermostat = FanThermostat()
            _ = thermostat.evaluate(rule: rule, telemetry: sample(75))
            let result = thermostat.evaluate(rule: rule, telemetry: telemetry)
            XCTAssertEqual(result.command, .system)
            XCTAssertEqual(result.status.phase, .sensorUnavailable)
        }
    }

    func testTargetIsClampedForEachFanAndInvalidRangesAreRejected() {
        var thermostat = FanThermostat()
        var telemetry = sample(75)
        // Construct another snapshot to cover two different physical ranges.
        telemetry = HardwareTelemetry(sampledAt: Date(), cpuTemperature: 75, gpuTemperature: nil,
            ssdTemperature: nil, batteryTemperature: nil,
            socPowerWatts: nil, systemPowerWatts: nil,
            fans: [FanTelemetry(index: 0, currentRPM: 0, minimumRPM: 1200, maximumRPM: 2500),
                   FanTelemetry(index: 1, currentRPM: 0, minimumRPM: 3500, maximumRPM: 6000)], readError: nil)
        XCTAssertEqual(thermostat.evaluate(rule: rule, telemetry: telemetry).status.effectiveRPMs, [2500, 3500])
        XCTAssertEqual(fw_clamped_fan_rpm(3000, 1200, 2500), 2500)
        XCTAssertEqual(fw_clamped_fan_rpm(3000, 3500, 6000), 3500)
        XCTAssertEqual(fw_clamped_fan_rpm(0, 0, 6000), -1)
        XCTAssertEqual(fw_clamped_fan_rpm(3000, 7000, 6000), -1)
        XCTAssertEqual(fw_clamped_fan_rpm(3000, 1000, 20000), -1)
        XCTAssertFalse(FanTemperatureRule(threshold: 91, rpm: 3000).isValid)
        XCTAssertFalse(FanTemperatureRule(threshold: 70, rpm: 0).isValid)
    }

    private func withWorkerFiles(_ body: (URL, URL, FanTemperatureWorker.Options) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let lease = directory.appendingPathComponent("lease")
        let status = directory.appendingPathComponent("status")
        try Data().write(to: lease)
        try Data().write(to: status)
        let parent = try XCTUnwrap(FanParentIdentity.read(pid: getpid()))
        let options = try XCTUnwrap(FanTemperatureWorker.Options(arguments: ["70", "3000", "\(parent.pid)",
            "\(parent.seconds)", "\(parent.microseconds)", lease.path, status.path, "0"]))
        try body(lease, status, options)
    }

    func testWorkerRestoresOnLeaseRemovalWithoutWritingRealHardware() throws {
        try withWorkerFiles { lease, status, options in
            var commands: [FanTemperatureCommand] = []
            let runtime = FanTemperatureWorker.Runtime(read: { self.sample(75) }, apply: { command in
                commands.append(command); return 0
            }, uptime: { 0 }, pause: { _ in try? FileManager.default.removeItem(at: lease) },
            stopping: { false }, installSignals: {})
            XCTAssertEqual(FanTemperatureWorker.run(options, runtime: runtime), 0)
            XCTAssertEqual(commands, [.system, .rpm(3000), .system])
            let result = try JSONDecoder().decode(FanTemperatureStatus.self, from: Data(contentsOf: status))
            XCTAssertEqual(result.phase, .stopped)
        }
    }

    func testWorkerRestoresAfterTimerAndDoesNotRepeatUnchangedTarget() throws {
        try withWorkerFiles { _, _, options in
            let timed = try XCTUnwrap(FanTemperatureWorker.Options(arguments: ["70", "3000", "\(options.parent.pid)",
                "\(options.parent.seconds)", "\(options.parent.microseconds)", options.lease, options.status, "5"]))
            var now: TimeInterval = 0
            var commands: [FanTemperatureCommand] = []
            let runtime = FanTemperatureWorker.Runtime(read: { self.sample(75) }, apply: { commands.append($0); return 0 },
                uptime: { now }, pause: { now += Double($0) / 1e6 }, stopping: { false }, installSignals: {})
            XCTAssertEqual(FanTemperatureWorker.run(timed, runtime: runtime), 0)
            XCTAssertEqual(commands, [.system, .rpm(3000), .system])
            XCTAssertGreaterThanOrEqual(now, 5)
        }
    }

    func testWorkerRejectsExpiredLeaseAndSymlinkedStatusBeforeHardwareAccess() throws {
        try withWorkerFiles { lease, status, options in
            var touchedHardware = false
            let runtime = FanTemperatureWorker.Runtime(read: { self.sample(75) }, apply: { _ in touchedHardware = true; return 0 },
                uptime: { 0 }, pause: { _ in }, stopping: { true }, installSignals: {})
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-60)], ofItemAtPath: lease.path)
            XCTAssertEqual(FanTemperatureWorker.run(options, runtime: runtime), Int32(FW_FAN_INVALID))
            try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: lease.path)
            try FileManager.default.removeItem(at: status)
            try FileManager.default.createSymbolicLink(at: status, withDestinationURL: lease)
            XCTAssertEqual(FanTemperatureWorker.run(options, runtime: runtime), Int32(FW_FAN_INVALID))
            XCTAssertFalse(touchedHardware)
        }
    }
}
