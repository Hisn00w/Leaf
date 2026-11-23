import XCTest
@testable import Leaf

private actor BatteryReadSequence {
    var values: [[AccessoryBattery]]
    var calls = 0
    var active = 0
    var maximumConcurrent = 0

    init(_ values: [[AccessoryBattery]]) { self.values = values }
    func read() async -> [AccessoryBattery] {
        active += 1
        maximumConcurrent = max(maximumConcurrent, active)
        calls += 1
        await Task.yield()
        active -= 1
        return values.isEmpty ? [] : values.removeFirst()
    }
}

@MainActor
final class AccessoryBatteryPollingTests: XCTestCase {
    private var mouse: AccessoryBattery { AccessoryBattery(id: "mouse", name: "Mouse", percentage: 85, status: nil, kind: .mouse) }

    func testStartupEmptyResponseAutomaticallyRetries() async {
        let reader = BatteryReadSequence([[], [mouse]])
        var updates: [AccessoryBatteryPoller.Snapshot] = []
        let poller = AccessoryBatteryPoller(retryDelays: [0], read: { await reader.read() }, onUpdate: { updates.append($0) })
        poller.refresh()
        await poller.waitUntilIdle()
        XCTAssertEqual(poller.snapshot.readings, [mouse])
        XCTAssertFalse(poller.snapshot.isReading)
        let calls = await reader.calls
        XCTAssertEqual(calls, 2)
        XCTAssertTrue(updates.first?.isReading == true)
    }

    func testTransientEmptyResponsePreservesSuccessfulReadingUntilRetryCompletes() async {
        let reader = BatteryReadSequence([[mouse], [], [mouse]])
        var updates: [AccessoryBatteryPoller.Snapshot] = []
        let poller = AccessoryBatteryPoller(retryDelays: [0], read: { await reader.read() }, onUpdate: { updates.append($0) })
        poller.refresh()
        await poller.waitUntilIdle()
        updates.removeAll()
        poller.refresh()
        await poller.waitUntilIdle()
        XCTAssertTrue(updates.allSatisfy { $0.readings == [mouse] })
    }

    func testDisconnectedDevicesAreRemovedAfterRetryBudget() async {
        let reader = BatteryReadSequence([[mouse], [], []])
        let poller = AccessoryBatteryPoller(retryDelays: [0], read: { await reader.read() }, onUpdate: { _ in })
        poller.refresh()
        await poller.waitUntilIdle()
        poller.refresh()
        await poller.waitUntilIdle()
        XCTAssertTrue(poller.snapshot.readings.isEmpty)
        XCTAssertFalse(poller.snapshot.isReading)
    }

    func testPanelRefreshAndConnectionEventsDoNotRunConcurrentHIDQueries() async {
        let reader = BatteryReadSequence([[mouse], [mouse]])
        let poller = AccessoryBatteryPoller(retryDelays: [], read: { await reader.read() }, onUpdate: { _ in })
        poller.refresh()
        poller.refreshIfNeeded()
        poller.refresh()
        poller.refresh()
        await poller.waitUntilIdle()
        let calls = await reader.calls
        let maximumConcurrent = await reader.maximumConcurrent
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(maximumConcurrent, 1)
        poller.refreshIfNeeded()
        await poller.waitUntilIdle()
        let finalCalls = await reader.calls
        XCTAssertEqual(finalCalls, 2)
    }
}
