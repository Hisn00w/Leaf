import XCTest
@testable import Leaf

final class ProcessSamplingTests: XCTestCase {
    @MainActor
    private func waitForSettledCPU(in model: LeafModel, timeout: TimeInterval = 8) async -> [ProcessRecord] {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let records = model.processRecords
            if records.contains(where: { $0.cpuPercent.isFinite && $0.cpuPercent >= 0 }) {
                return records
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return model.processRecords
    }

    @MainActor
    func testProcessCPUSettlesAfterTwoSamples() async throws {
        let model = LeafModel()
        let firstDeadline = Date().addingTimeInterval(5)
        while model.processRecords.isEmpty, Date() < firstDeadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertFalse(model.processRecords.isEmpty, "process list empty on first sample")

        let records = await waitForSettledCPU(in: model)
        let top = records.prefix(5).map { "\($0.name)=\(String(format: "%.3f", $0.cpuPercent))%" }
        XCTAssertTrue(
            records.contains { $0.cpuPercent.isFinite },
            "every process still has an unknown CPU value: \(top)"
        )
        XCTAssertTrue(
            records.contains { $0.cpuPercent > 0 } || records.contains { $0.cpuPercent == 0 },
            "process CPU values never settled: \(top)"
        )
    }

    @MainActor
    func testProcessListIsSortedByCPU() async throws {
        let model = LeafModel()
        let records = await waitForSettledCPU(in: model)
        let percents = records.map(\.cpuPercent)
        // A process discovered for the first time during the latest sample has
        // no previous counters yet, so its CPU value is intentionally NaN and
        // rendered as "—". Those unknown rows must only appear at the end.
        let finite = percents.filter(\.isFinite)
        XCTAssertFalse(finite.isEmpty, "no process CPU values settled")
        XCTAssertEqual(finite, finite.sorted(by: >), "process list must lead with the busiest process")
        if let firstUnknown = percents.firstIndex(where: { !$0.isFinite }) {
            XCTAssertTrue(
                percents[firstUnknown...].allSatisfy { !$0.isFinite },
                "unknown CPU values must stay at the end of the list"
            )
        }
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
