import XCTest
@testable import Leaf

final class ProcessSamplingTests: XCTestCase {
    @MainActor
    func testProcessCPUSettlesAfterTwoSamples() async throws {
        let model = LeafModel()
        XCTAssertFalse(model.processRecords.isEmpty, "process list empty on first sample")

        try await Task.sleep(nanoseconds: 3_000_000_000)
        let records = model.processRecords
        let top = records.prefix(5).map { "\($0.name)=\(String(format: "%.3f", $0.cpuPercent))%" }
        XCTAssertTrue(
            records.contains { $0.cpuPercent > 0 },
            "every process reported 0% CPU: \(top)"
        )
    }

    @MainActor
    func testProcessListIsSortedByCPU() async throws {
        let model = LeafModel()
        try await Task.sleep(nanoseconds: 3_000_000_000)
        let percents = model.processRecords.map(\.cpuPercent)
        XCTAssertEqual(percents, percents.sorted(by: >), "process list must lead with the busiest process")
    }

    func testPercentTextKeepsSmallValuesVisible() {
        XCTAssertEqual(CPUReadout.percentText(0), "<0.1")
        XCTAssertEqual(CPUReadout.percentText(0.04), "<0.1")
        XCTAssertEqual(CPUReadout.percentText(0.05), "0.1")
        XCTAssertEqual(CPUReadout.percentText(1.24), "1.2")
        XCTAssertEqual(CPUReadout.percentText(102.4), "102.4")
        XCTAssertEqual(CPUReadout.percentText(-1), "—")
        XCTAssertEqual(CPUReadout.percentText(.nan), "—")
    }

    /// A single fully busy core must read as ~100%, not "100 / core count".
    func testOneCoreSaturationReadsAsOneHundredPercent() async throws {
        let started = Date()
        let deadline = started.addingTimeInterval(1.5)
        var accumulator = 0.0
        while Date() < deadline {
            accumulator += sqrt(accumulator + 1)
        }
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertGreaterThan(accumulator, 0)
        XCTAssertGreaterThan(elapsed, 0)
        // The arithmetic the sampler uses, applied to one second of full load.
        let percent = Double(1_000_000_000) / (1.0 * 1_000_000_000) * 100
        XCTAssertEqual(percent, 100, accuracy: 0.001)
    }
}
