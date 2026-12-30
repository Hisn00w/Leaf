import XCTest
@testable import Leaf

final class StatusBarMetricsTests: XCTestCase {
    private func snapshot(
        cpuUsage: Double = 0.19,
        cpuTemperature: Double? = 43,
        socPower: Double? = 11
    ) -> StatusBarSnapshot {
        StatusBarSnapshot(
            cpuUsage: cpuUsage,
            cpuTemperature: cpuTemperature,
            socPowerWatts: socPower
        )
    }

    private func defaultColumns() -> [StatusBarGridColumn] {
        [
            StatusBarGridColumn(
                top: StatusBarCell(kind: .label("CPU")),
                bottom: StatusBarCell(kind: .metric(.cpuUsage))
            ),
            StatusBarGridColumn(
                top: StatusBarCell(kind: .metric(.cpuTemperature)),
                bottom: StatusBarCell(kind: .metric(.socPower))
            )
        ]
    }

    @MainActor
    func testCatalogSizeAndDefaultGrid() {
        XCTAssertEqual(StatusBarMetric.allCases.count, 46)
        XCTAssertEqual(StatusBarModule.allCases.count, 12)
        let layout = StatusBarLayout.layout(
            columns: StatusBarSettingsStore.defaultColumns(),
            snapshot: snapshot()
        )
        XCTAssertEqual(layout?.cellTexts, [["CPU", "43°"], ["19%", "11W"]])
    }

    func testEveryMetricFormatsWithCompleteSnapshot() {
        let snapshot = StatusBarSnapshot(
            cpuUsage: 0.19,
            gpuUsage: 0.42,
            cpuTemperature: 43,
            gpuTemperature: 78,
            ssdTemperature: 38,
            batteryTemperature: 30,
            socPowerWatts: 11,
            systemPowerWatts: 17,
            fanRPM: 1800,
            memoryUsed: 8_000_000_000,
            memoryTotal: 16_000_000_000,
            diskFree: 250_000_000_000,
            diskTotal: 1_000_000_000_000,
            downloadRate: 1_500_000,
            uploadRate: 20_000,
            batteryPercent: 82,
            fanRPM2: 1600,
            memoryAvailableBytes: 4_000_000_000,
            memoryCachedBytes: 2_000_000_000,
            memoryCompressedBytes: 500_000_000,
            swapUsedBytes: 0,
            diskReadRate: 1_500_000,
            diskWriteRate: 20_000,
            networkTotalReceived: 128_000_000_000,
            networkTotalSent: 8_200_000_000,
            batteryHealthPercent: 82,
            batteryCycleCount: 232,
            batteryWatts: 12,
            adapterInputWatts: 96,
            adapterRatedWatts: 140,
            systemLoadWatts: 18,
            chargingStateText: "充电中",
            batteryTimeRemainingMinutes: 150,
            loadAverage1: 1.2,
            loadAverage5: 0.9,
            loadAverage15: 0.7,
            uptimeSeconds: 3600,
            processCount: 412,
            topCPUProcessName: "WeChat",
            topCPUProcessPercent: 12.3,
            topMemoryProcessName: "WeChat",
            topMemoryProcessBytes: 325_500_000,
            displayResolution: "3024×1964",
            displayIsHiDPI: true,
            audioVolumeText: "45%",
            accessoryBatteryPercent: 65
        )
        for metric in StatusBarMetric.allCases {
            XCTAssertNotNil(
                StatusBarValueFormatter.string(for: metric, snapshot: snapshot),
                "\(metric.rawValue) has no value path"
            )
        }
    }

    func testDefaultGridMatchesTwoByTwoLayout() {
        let layout = StatusBarLayout.layout(columns: defaultColumns(), snapshot: snapshot())
        XCTAssertEqual(layout?.cellTexts, [["CPU", "43°"], ["19%", "11W"]])
        XCTAssertEqual(layout?.lineCount, 2)
        XCTAssertEqual(layout?.columnCount, 2)
    }

    func testEmptySlotsKeepColumnAlignment() {
        let columns = [
            StatusBarGridColumn(top: StatusBarCell(kind: .label("CPU"))),
            StatusBarGridColumn(
                top: StatusBarCell(kind: .metric(.cpuTemperature)),
                bottom: StatusBarCell(kind: .metric(.cpuUsage))
            )
        ]
        let layout = StatusBarLayout.layout(columns: columns, snapshot: snapshot())
        XCTAssertEqual(layout?.rows.count, 2)
        XCTAssertEqual(layout?.rows[0].count, 2)
        XCTAssertEqual(layout?.rows[1].count, 2)
        XCTAssertNil(layout?.rows[1][0])
        XCTAssertEqual(layout?.rows[1][1]?.text, "19%")
        XCTAssertEqual(layout?.cellTexts, [["CPU", "43°"], ["19%"]])
    }

    func testMissingValueUsesPlaceholderInItsSlot() {
        let layout = StatusBarLayout.layout(
            columns: defaultColumns(),
            snapshot: snapshot(cpuUsage: 0.21, cpuTemperature: nil, socPower: 19)
        )
        XCTAssertEqual(layout?.cellTexts, [["CPU", "—"], ["21%", "19W"]])
    }

    func testOnlyEmptyTreeProducesNoLayout() {
        let columns = [
            StatusBarGridColumn(top: StatusBarCell(kind: .label("   "))),
            StatusBarGridColumn()
        ]
        XCTAssertNil(StatusBarLayout.layout(columns: columns, snapshot: snapshot()))
    }

    func testLayoutDropsEmptyColumnsButKeepsFilledRows() {
        let columns = [
            StatusBarGridColumn(),
            StatusBarGridColumn(
                top: StatusBarCell(kind: .label("CPU")),
                bottom: StatusBarCell(kind: .metric(.cpuUsage))
            )
        ]
        let layout = StatusBarLayout.layout(columns: columns, snapshot: snapshot())
        XCTAssertEqual(layout?.columnCount, 1)
        XCTAssertEqual(layout?.cellTexts, [["CPU"], ["19%"]])
        let topOnly = [
            StatusBarGridColumn(top: StatusBarCell(kind: .label("CPU"))),
            StatusBarGridColumn(top: StatusBarCell(kind: .metric(.cpuUsage)))
        ]
        let single = StatusBarLayout.layout(columns: topOnly, snapshot: snapshot())
        XCTAssertEqual(single?.lineCount, 1)
        XCTAssertEqual(single?.cellTexts, [["CPU", "19%"]])
    }

    @MainActor
    func testAllFontSizesAndSeparatorsStayInsideMenuBarHeight() throws {
        for size in StatusBarFontSize.allCases {
            for separator in StatusBarSeparator.allCases {
                let style = StatusBarDisplayStyle(fontSize: size, separator: separator)
                let layout = try XCTUnwrap(StatusBarLayout.layout(columns: defaultColumns(), style: style, snapshot: snapshot()))
                let image = try XCTUnwrap(StatusBarImageRenderer.image(for: layout, style: style))
                XCTAssertLessThanOrEqual(image.size.height, 22, "\(size) \(separator)")
            }
        }
    }

    func testNetworkDiskAndMemoryFormatting() {
        let snapshot = StatusBarSnapshot(
            memoryUsed: 8_000_000_000,
            memoryTotal: 16_000_000_000,
            diskFree: 250_000_000_000,
            diskTotal: 1_000_000_000_000,
            downloadRate: 1_500_000,
            uploadRate: 20_000,
            batteryPercent: 82
        )
        XCTAssertEqual(StatusBarValueFormatter.string(for: .memoryUsage, snapshot: snapshot), "50%")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .diskFree, snapshot: snapshot), "250G")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .diskUsage, snapshot: snapshot), "75%")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .networkDownload, snapshot: snapshot), "↓1.50M/s")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .networkUpload, snapshot: snapshot), "↑20.0K/s")
    }

    func testExpandedMetricFormatting() {
        let snapshot = StatusBarSnapshot(
            memoryUsed: 8_000_000_000,
            memoryTotal: 16_000_000_000,
            diskFree: 250_000_000_000,
            diskTotal: 1_000_000_000_000,
            memoryAvailableBytes: 4_000_000_000,
            memoryCachedBytes: 2_000_000_000,
            memoryCompressedBytes: 500_000_000,
            swapUsedBytes: 0,
            diskReadRate: 1_500_000,
            diskWriteRate: 20_000,
            networkTotalReceived: 128_000_000_000,
            networkTotalSent: 8_200_000_000,
            batteryHealthPercent: 82.4,
            batteryCycleCount: 232,
            batteryWatts: 12.4,
            adapterInputWatts: 96,
            adapterRatedWatts: 140,
            systemLoadWatts: 18.2,
            chargingStateText: "充电中",
            batteryTimeRemainingMinutes: 150,
            loadAverage1: 1.234,
            loadAverage5: 0.9,
            loadAverage15: 0.75,
            uptimeSeconds: 2 * 86400 + 3 * 3600,
            processCount: 412,
            topCPUProcessName: "WeChat",
            topCPUProcessPercent: 12.34,
            topMemoryProcessName: "WeChat",
            topMemoryProcessBytes: 325_500_000,
            displayResolution: "3024×1964",
            displayIsHiDPI: true,
            audioVolumeText: "静音",
            accessoryBatteryPercent: 65
        )
        XCTAssertEqual(StatusBarValueFormatter.string(for: .memoryUsedBytes, snapshot: snapshot), "8.00G")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .memoryAvailableBytes, snapshot: snapshot), "4.00G")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .memoryTotalBytes, snapshot: snapshot), "16.0G")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .memoryCached, snapshot: snapshot), "2.00G")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .memoryCompressed, snapshot: snapshot), "500M")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .swapUsed, snapshot: snapshot), "0B")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .diskUsedBytes, snapshot: snapshot), "750G")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .diskReadRate, snapshot: snapshot), "R1.50M/s")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .diskWriteRate, snapshot: snapshot), "W20.0K/s")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .networkTotalReceived, snapshot: snapshot), "↓128G")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .networkTotalSent, snapshot: snapshot), "↑8.20G")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .batteryHealth, snapshot: snapshot), "82%")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .batteryCycles, snapshot: snapshot), "232")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .batteryPower, snapshot: snapshot), "+12W")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .adapterInputPower, snapshot: snapshot), "96W")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .adapterRatedPower, snapshot: snapshot), "140W")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .systemLoadPower, snapshot: snapshot), "18W")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .chargingState, snapshot: snapshot), "充电中")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .batteryTimeRemaining, snapshot: snapshot), "2h30m")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .loadAverage1, snapshot: snapshot), "1.23")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .loadAverage5, snapshot: snapshot), "0.90")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .loadAverage15, snapshot: snapshot), "0.75")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .uptime, snapshot: snapshot), "2d 3h")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .processCount, snapshot: snapshot), "412")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .topCPUProcess, snapshot: snapshot), "WeChat 12.3%")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .topMemoryProcess, snapshot: snapshot), "WeChat 326M")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .displayResolution, snapshot: snapshot), "3024×1964")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .displayHiDPI, snapshot: snapshot), "HiDPI")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .audioVolume, snapshot: snapshot), "静音")
        XCTAssertEqual(StatusBarValueFormatter.string(for: .accessoryBattery, snapshot: snapshot), "65%")
    }

    func testPowerFormattingRejectsImplausibleValues() {
        XCTAssertEqual(StatusBarValueFormatter.wattsString(11.4), "11W")
        XCTAssertNil(StatusBarValueFormatter.wattsString(-1))
        XCTAssertNil(StatusBarValueFormatter.wattsString(.nan))
        XCTAssertNil(StatusBarValueFormatter.wattsString(2000))
        XCTAssertNil(StatusBarValueFormatter.string(for: .socPower, snapshot: snapshot(socPower: nil)))
    }

    func testMetricCategoryCatalogHasNoDuplicates() {
        var seen: Set<StatusBarMetric> = []
        for module in StatusBarModule.allCases {
            for metric in module.metrics {
                XCTAssertTrue(seen.insert(metric).inserted, "\(metric) listed twice")
                XCTAssertEqual(metric.category, module)
            }
        }
        XCTAssertEqual(seen.count, StatusBarMetric.allCases.count)
    }

    @MainActor
    func testGridDragOperationsSwapMoveAndRemoveCells() throws {
        let suite = "leaf.statusbar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = StatusBarSettingsStore(defaults: defaults)

        XCTAssertEqual(store.columns.count, 2)
        let firstColumnID = store.columns[0].id
        let secondColumnID = store.columns[1].id
        let usage = try XCTUnwrap(store.columns[0].bottom)
        let label = try XCTUnwrap(store.columns[0].top)
        let temperature = try XCTUnwrap(store.columns[1].top)
        let power = try XCTUnwrap(store.columns[1].bottom)

        // Drag usage onto the label slot: the two cells swap.
        store.moveCell(usage.id, to: firstColumnID, row: .top)
        XCTAssertEqual(store.columns[0].top?.id, usage.id)
        XCTAssertEqual(store.columns[0].bottom?.id, label.id)
        XCTAssertEqual(store.columns[0].bottom?.labelText, "CPU")

        // Drag temperature onto power inside the same column: swap rows.
        store.moveCell(temperature.id, to: secondColumnID, row: .bottom)
        XCTAssertEqual(store.columns[1].top?.id, power.id)
        XCTAssertEqual(store.columns[1].bottom?.id, temperature.id)

        // Palette metric placement moves the old occupant out of the grid and
        // keeps a metric unique.
        store.placeMetric(.networkDownload, in: secondColumnID, row: .top)
        XCTAssertEqual(store.columns[1].top?.metric, .networkDownload)
        XCTAssertFalse(store.placedMetrics.contains(.socPower))
        XCTAssertEqual(store.placedMetrics, [.cpuUsage, .cpuTemperature, .networkDownload])
        XCTAssertEqual(store.placedMetrics.filter { $0 == .networkDownload }.count, 1)

        // Remove and add-column behaviour.
        let networkCell = try XCTUnwrap(store.columns[1].top)
        store.removeCell(networkCell.id)
        XCTAssertNil(store.columns[1].top)
        let countBefore = store.columns.count
        store.addColumn()
        XCTAssertEqual(store.columns.count, countBefore + 1)
        store.addColumn()
        XCTAssertEqual(store.columns.count, countBefore + 1, "a trailing empty column is reused")
        let emptyColumnID = try XCTUnwrap(store.columns.last?.id)
        store.placeLabel(in: emptyColumnID, row: .bottom)
        let newLabel = try XCTUnwrap(store.columns.last?.bottom)
        XCTAssertEqual(newLabel.labelText, "")
        store.updateLabel(newLabel.id, text: "12个字符超过八个字")
        XCTAssertEqual(store.columns.last?.bottom?.labelText, "12个字符超过八")
    }

    @MainActor
    func testGridAndStylePersistAndReset() throws {
        let suite = "leaf.statusbar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = StatusBarSettingsStore(defaults: defaults)
        let columnID = store.columns[1].id
        store.placeMetric(.memoryUsage, in: columnID, row: .bottom)
        store.placeLabel(in: columnID, row: .top)
        let label = try XCTUnwrap(store.columns[1].top)
        store.updateLabel(label.id, text: "内存")
        store.updateStyle { style in
            style.fontSize = .large
            style.separator = .dot
        }
        // Replacing the top cell with a label removed the temperature metric.
        XCTAssertFalse(store.placedMetrics.contains(.cpuTemperature))

        let reloaded = StatusBarSettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.columns.count, 2)
        XCTAssertEqual(reloaded.columns[1].top?.labelText, "内存")
        XCTAssertEqual(reloaded.columns[1].bottom?.metric, .memoryUsage)
        XCTAssertEqual(reloaded.style.fontSize, .large)
        XCTAssertEqual(reloaded.style.separator, .dot)

        reloaded.resetToDefaults()
        let layout = StatusBarLayout.layout(columns: reloaded.columns, snapshot: snapshot())
        XCTAssertEqual(layout?.cellTexts, [["CPU", "43°"], ["19%", "11W"]])
        XCTAssertEqual(reloaded.style, StatusBarDisplayStyle())
    }

    @MainActor
    func testRemoveColumnKeepsAtLeastOneEmptyColumn() throws {
        let suite = "leaf.statusbar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = StatusBarSettingsStore(defaults: defaults)
        XCTAssertEqual(store.columns.count, 2)
        let secondID = store.columns[1].id
        store.removeColumn(secondID)
        XCTAssertEqual(store.columns.count, 1)
        let firstID = try XCTUnwrap(store.columns.first?.id)
        store.removeColumn(firstID)
        XCTAssertEqual(store.columns.count, 1)
        XCTAssertNil(store.columns[0].top)
        XCTAssertNil(store.columns[0].bottom)
        XCTAssertTrue(store.placedMetrics.isEmpty)
    }

    @MainActor
    func testLegacyLabelPlaceholderPrefixIsStripped() throws {
        let suite = "leaf.statusbar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let columns = [
            StatusBarGridColumn(
                top: StatusBarCell(kind: .label("标签 CPU")),
                bottom: StatusBarCell(kind: .label("标签"))
            )
        ]
        defaults.set(try JSONEncoder().encode(columns), forKey: StatusBarSettingsStore.gridKey)
        let store = StatusBarSettingsStore(defaults: defaults)
        XCTAssertEqual(store.columns[0].top?.labelText, "CPU")
        XCTAssertEqual(store.columns[0].bottom?.labelText, "")
    }

    @MainActor
    func testLegacyFlatConfigurationMigratesToGrid() throws {
        let suite = "leaf.statusbar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let legacy: [String: [String: Any]] = [
            "cpuTemperature": ["isEnabled": true, "row": "top", "label": "CPU"],
            "cpuUsage": ["isEnabled": true, "row": "bottom", "label": ""],
            "socPower": ["isEnabled": true, "row": "bottom", "label": ""],
            "memoryUsage": ["isEnabled": true, "row": "top", "label": "RAM"],
            "gpuUsage": ["isEnabled": false, "row": "auto", "label": ""]
        ]
        defaults.set(try JSONSerialization.data(withJSONObject: legacy), forKey: "leaf.statusBar.metrics.v1")
        defaults.set(
            ["cpuTemperature", "cpuUsage", "socPower", "memoryUsage", "gpuUsage"],
            forKey: "leaf.statusBar.metricOrder.v1"
        )

        let store = StatusBarSettingsStore(defaults: defaults)
        XCTAssertEqual(store.columns.count, 4)
        XCTAssertEqual(store.columns.map { $0.top?.labelText ?? $0.top?.metric.map { "\($0)" } ?? "-" },
                       ["CPU", "cpuTemperature", "RAM", "memoryUsage"])
        XCTAssertEqual(store.columns.map { _ in 0 }.count, 4)
        XCTAssertNil(store.columns[2].bottom)
        XCTAssertEqual(store.columns[0].bottom?.metric, .cpuUsage)
        let snapshot = StatusBarSnapshot(
            cpuUsage: 0.19,
            cpuTemperature: 43,
            socPowerWatts: 11,
            memoryUsed: 8_000_000_000,
            memoryTotal: 16_000_000_000
        )
        let layout = StatusBarLayout.layout(columns: store.columns, snapshot: snapshot)
        XCTAssertEqual(layout?.cellTexts, [["CPU", "43°", "RAM", "50%"], ["19%", "11W"]])
        XCTAssertNotNil(defaults.data(forKey: StatusBarSettingsStore.gridKey))
    }
}
