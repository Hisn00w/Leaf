import AppKit
import Combine
import CoreGraphics
import Darwin
import Foundation

/// One menu bar item of live data. Each module can render independently so the
/// menu bar can be configured like iStat Menus.
enum StatusBarModule: String, CaseIterable, Identifiable {
    case cpu, gpu, memory, disk, network, battery, sensors, power, system, display, audio, accessory

    var id: String { rawValue }

    var token: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "RAM"
        case .disk: "DISK"
        case .network: "NET"
        case .battery: "BATT"
        case .sensors: "SENSOR"
        case .power: "PWR"
        case .system: "SYS"
        case .display: "DISP"
        case .audio: "VOL"
        case .accessory: "EXT"
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "square.stack.3d.up"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        case .battery: "battery.75percent"
        case .sensors: "thermometer.medium"
        case .power: "bolt.fill"
        case .system: "speedometer"
        case .display: "display"
        case .audio: "speaker.wave.2.fill"
        case .accessory: "computermouse"
        }
    }

    @MainActor var title: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: tr("内存")
        case .disk: tr("磁盘")
        case .network: tr("网络")
        case .battery: tr("电池")
        case .sensors: tr("传感器")
        case .power: tr("功率")
        case .system: tr("系统")
        case .display: tr("显示")
        case .audio: tr("音频")
        case .accessory: tr("外设")
        }
    }

    var metrics: [StatusBarMetric] {
        switch self {
        case .cpu: [.cpuTemperature, .cpuUsage, .socPower]
        case .gpu: [.gpuTemperature, .gpuUsage]
        case .memory: [.memoryUsage, .memoryUsedBytes, .memoryAvailableBytes, .memoryTotalBytes, .memoryCached, .memoryCompressed, .swapUsed]
        case .disk: [.diskFree, .diskUsage, .diskUsedBytes, .diskReadRate, .diskWriteRate]
        case .network: [.networkDownload, .networkUpload, .networkTotalReceived, .networkTotalSent]
        case .battery: [.batteryLevel, .batteryHealth, .batteryCycles, .batteryPower, .adapterInputPower, .adapterRatedPower, .systemLoadPower, .chargingState, .batteryTimeRemaining]
        case .sensors: [.ssdTemperature, .batteryTemperature, .fanRPM, .fanRPM2]
        case .power: [.systemPower]
        case .system: [.loadAverage1, .loadAverage5, .loadAverage15, .uptime, .processCount, .topCPUProcess, .topMemoryProcess]
        case .display: [.displayResolution, .displayHiDPI]
        case .audio: [.audioVolume]
        case .accessory: [.accessoryBattery]
        }
    }

    var isEnabledByDefault: Bool { self == .cpu }
}

enum StatusBarMetric: String, CaseIterable, Identifiable, Hashable, Codable {
    case cpuTemperature, cpuUsage, socPower
    case gpuTemperature, gpuUsage
    case memoryUsage, memoryUsedBytes, memoryAvailableBytes, memoryTotalBytes, memoryCached, memoryCompressed, swapUsed
    case diskFree, diskUsage, diskUsedBytes, diskReadRate, diskWriteRate
    case networkDownload, networkUpload, networkTotalReceived, networkTotalSent
    case batteryLevel, batteryHealth, batteryCycles, batteryPower, adapterInputPower, adapterRatedPower, systemLoadPower, chargingState, batteryTimeRemaining
    case batteryTemperature, ssdTemperature, fanRPM, fanRPM2
    case systemPower
    case loadAverage1, loadAverage5, loadAverage15, uptime, processCount, topCPUProcess, topMemoryProcess
    case displayResolution, displayHiDPI
    case audioVolume
    case accessoryBattery

    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .cpuTemperature, .gpuTemperature: tr("温度")
        case .cpuUsage, .gpuUsage, .memoryUsage, .diskUsage: tr("使用率")
        case .socPower: tr("SoC 功耗")
        case .systemPower: tr("整机功耗")
        case .diskFree: tr("可用空间")
        case .networkDownload: tr("下载速度")
        case .networkUpload: tr("上传速度")
        case .batteryLevel: tr("电量")
        case .batteryTemperature: tr("电池温度")
        case .ssdTemperature: tr("SSD 温度")
        case .fanRPM: tr("风扇 1 转速")
        case .fanRPM2: tr("风扇 2 转速")
        case .memoryUsedBytes: tr("已用内存")
        case .memoryAvailableBytes: tr("可用内存")
        case .memoryTotalBytes: tr("内存总量")
        case .memoryCached: tr("缓存内存")
        case .memoryCompressed: tr("压缩内存")
        case .swapUsed: tr("交换空间")
        case .diskUsedBytes: tr("已用空间")
        case .diskReadRate: tr("磁盘读取")
        case .diskWriteRate: tr("磁盘写入")
        case .networkTotalReceived: tr("累计下载")
        case .networkTotalSent: tr("累计上传")
        case .batteryHealth: tr("电池健康")
        case .batteryCycles: tr("循环次数")
        case .batteryPower: tr("电池功率")
        case .adapterInputPower: tr("充电头输入")
        case .adapterRatedPower: tr("充电头额定")
        case .systemLoadPower: tr("系统负载功耗")
        case .chargingState: tr("充电状态")
        case .batteryTimeRemaining: tr("剩余时间")
        case .loadAverage1: tr("1 分钟负载")
        case .loadAverage5: tr("5 分钟负载")
        case .loadAverage15: tr("15 分钟负载")
        case .uptime: tr("运行时间")
        case .processCount: tr("进程数")
        case .topCPUProcess: tr("CPU 最高进程")
        case .topMemoryProcess: tr("内存最高进程")
        case .displayResolution: tr("分辨率")
        case .displayHiDPI: tr("HiDPI 状态")
        case .audioVolume: tr("音量")
        case .accessoryBattery: tr("外设电量")
        }
    }

    /// Category is only a catalog hint in settings; cells are configured
    /// individually and never grouped by it at render time.
    var category: StatusBarModule {
        switch self {
        case .cpuTemperature, .cpuUsage, .socPower: .cpu
        case .gpuTemperature, .gpuUsage: .gpu
        case .memoryUsage, .memoryUsedBytes, .memoryAvailableBytes, .memoryTotalBytes, .memoryCached, .memoryCompressed, .swapUsed: .memory
        case .diskFree, .diskUsage, .diskUsedBytes, .diskReadRate, .diskWriteRate: .disk
        case .networkDownload, .networkUpload, .networkTotalReceived, .networkTotalSent: .network
        case .batteryLevel, .batteryHealth, .batteryCycles, .batteryPower, .adapterInputPower, .adapterRatedPower, .systemLoadPower, .chargingState, .batteryTimeRemaining: .battery
        case .ssdTemperature, .batteryTemperature, .fanRPM, .fanRPM2: .sensors
        case .systemPower: .power
        case .loadAverage1, .loadAverage5, .loadAverage15, .uptime, .processCount, .topCPUProcess, .topMemoryProcess: .system
        case .displayResolution, .displayHiDPI: .display
        case .audioVolume: .audio
        case .accessoryBattery: .accessory
        }
    }

    var defaultLabel: String {
        switch self {
        case .cpuTemperature: "CPU"
        case .gpuTemperature: "GPU"
        case .memoryUsage: "RAM"
        case .diskFree: "DISK"
        case .networkDownload: "NET"
        case .batteryLevel: "BATT"
        case .ssdTemperature: "SSD"
        case .batteryTemperature: "BATT"
        case .fanRPM: "FAN"
        case .systemPower: "PWR"
        case .fanRPM2: "FAN2"
        case .accessoryBattery: "EXT"
        case .audioVolume: "VOL"
        default: ""
        }
    }

    var defaultRow: StatusBarRowPlacement {
        switch self {
        case .cpuTemperature: .top
        case .cpuUsage, .socPower: .bottom
        default: .auto
        }
    }

    var isEnabledByDefault: Bool {
        switch self {
        case .cpuTemperature, .cpuUsage, .socPower: true
        default: false
        }
    }
}



enum StatusBarRowPlacement: String, Codable, CaseIterable, Identifiable {
    case auto, top, bottom

    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .auto: tr("自动")
        case .top: tr("第一行")
        case .bottom: tr("第二行")
        }
    }
}

enum StatusBarFontSize: String, Codable, CaseIterable, Identifiable {
    case small, medium, large

    var id: String { rawValue }

    var pointSize: CGFloat {
        switch self {
        case .small: 8
        case .medium: 9
        case .large: 10
        }
    }

    var lineHeight: CGFloat {
        switch self {
        case .small: 9.5
        case .medium: 10.5
        case .large: 10.5
        }
    }

    @MainActor var title: String {
        switch self {
        case .small: tr("小")
        case .medium: tr("中")
        case .large: tr("大")
        }
    }
}

enum StatusBarSeparator: String, Codable, CaseIterable, Identifiable {
    case spacing, line, dot

    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .spacing: tr("留白")
        case .line: tr("竖线")
        case .dot: tr("圆点")
        }
    }
}

struct StatusBarDisplayStyle: Codable, Equatable {
    var fontSize: StatusBarFontSize = .medium
    var separator: StatusBarSeparator = .spacing
}

enum StatusBarGridRow: String, Codable, CaseIterable {
    case top, bottom

    @MainActor var title: String {
        switch self {
        case .top: tr("第一行")
        case .bottom: tr("第二行")
        }
    }
}

struct StatusBarCell: Codable, Equatable, Identifiable {
    enum Kind: Codable, Equatable {
        case label(String)
        case metric(StatusBarMetric)
    }

    var id: UUID
    var kind: Kind

    init(id: UUID = UUID(), kind: Kind) {
        self.id = id
        self.kind = kind
    }

    var metric: StatusBarMetric? {
        if case .metric(let metric) = kind { return metric }
        return nil
    }

    var labelText: String? {
        if case .label(let text) = kind { return text }
        return nil
    }
}

struct StatusBarGridColumn: Codable, Equatable, Identifiable {
    var id: UUID
    var top: StatusBarCell?
    var bottom: StatusBarCell?

    init(id: UUID = UUID(), top: StatusBarCell? = nil, bottom: StatusBarCell? = nil) {
        self.id = id
        self.top = top
        self.bottom = bottom
    }

    func cell(at row: StatusBarGridRow) -> StatusBarCell? {
        row == .top ? top : bottom
    }

    mutating func setCell(_ cell: StatusBarCell?, at row: StatusBarGridRow) {
        if row == .top {
            top = cell
        } else {
            bottom = cell
        }
    }
}

@MainActor
final class StatusBarSettingsStore: ObservableObject {
    static let shared = StatusBarSettingsStore()
    static let gridKey = "leaf.statusBar.grid.v1"
    static let styleKey = "leaf.statusBar.style.v1"
    static let didChangeNotification = Notification.Name("leaf.statusBar.modulesDidChange")

    private static let legacyMetricsKey = "leaf.statusBar.metrics.v1"
    private static let legacyMetricOrderKey = "leaf.statusBar.metricOrder.v1"

    @Published private(set) var columns: [StatusBarGridColumn]
    @Published private(set) var style: StatusBarDisplayStyle

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let loaded = Self.loadColumns(defaults: defaults)
        self.columns = loaded.columns
        self.style = Self.loadStyle(defaults: defaults)
        if loaded.didCreate || loaded.didMigrate {
            Self.saveColumns(loaded.columns, defaults: defaults)
        }
    }

    /// Default 2×2 grid: CPU / 43° on top, 19% / 11W below.
    static func defaultColumns() -> [StatusBarGridColumn] {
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

    private struct LegacyMetricConfig: Codable {
        var isEnabled: Bool
        var row: StatusBarRowPlacement?
        var label: String?
    }

    private static func loadColumns(
        defaults: UserDefaults
    ) -> (columns: [StatusBarGridColumn], didCreate: Bool, didMigrate: Bool) {
        if let data = defaults.data(forKey: gridKey),
           let stored = try? JSONDecoder().decode([StatusBarGridColumn].self, from: data) {
            if stored.isEmpty {
                return (defaultColumns(), true, false)
            }
            let sanitized = Self.sanitize(stored)
            return (sanitized.columns, false, sanitized.changed)
        }
        if let data = defaults.data(forKey: legacyMetricsKey),
           let stored = try? JSONDecoder().decode([String: LegacyMetricConfig].self, from: data) {
            var order: [StatusBarMetric] = []
            if let raw = defaults.stringArray(forKey: legacyMetricOrderKey) {
                for value in raw {
                    if let metric = StatusBarMetric(rawValue: value), !order.contains(metric) {
                        order.append(metric)
                    }
                }
            }
            for metric in StatusBarMetric.allCases where !order.contains(metric) {
                order.append(metric)
            }
            var topRow: [StatusBarCell] = []
            var bottomRow: [StatusBarCell] = []
            var topWeight = 0
            var bottomWeight = 0
            for metric in order {
                guard let config = stored[metric.rawValue], config.isEnabled else { continue }
                var row = config.row ?? .auto
                if row == .auto {
                    row = topWeight <= bottomWeight ? .top : .bottom
                }
                let label = (config.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                var cells: [StatusBarCell] = []
                if !label.isEmpty {
                    cells.append(StatusBarCell(kind: .label(label)))
                }
                cells.append(StatusBarCell(kind: .metric(metric)))
                for cell in cells {
                    let weight = max(1, cell.labelText?.count ?? cell.metric?.title.count ?? 1) + 2
                    if row == .top {
                        topRow.append(cell)
                        topWeight += weight
                    } else {
                        bottomRow.append(cell)
                        bottomWeight += weight
                    }
                }
            }
            if topRow.isEmpty && bottomRow.isEmpty {
                return (defaultColumns(), false, true)
            }
            let count = max(topRow.count, bottomRow.count)
            var columns: [StatusBarGridColumn] = []
            for index in 0..<count {
                columns.append(StatusBarGridColumn(
                    top: topRow.indices.contains(index) ? topRow[index] : nil,
                    bottom: bottomRow.indices.contains(index) ? bottomRow[index] : nil
                ))
            }
            return (columns, false, true)
        }
        return (defaultColumns(), true, false)
    }

    /// Earlier builds created label cells with the literal placeholder "标签"
    /// as content, which made typing append to it ("标签 CPU"). Strip that
    /// accidental prefix once while loading.
    private static func sanitize(_ columns: [StatusBarGridColumn]) -> (columns: [StatusBarGridColumn], changed: Bool) {
        var changed = false
        func cleaned(_ text: String) -> String {
            if text == "标签" { return "" }
            if text.hasPrefix("标签 ") { return String(text.dropFirst(3)) }
            return text
        }
        let result = columns.map { column -> StatusBarGridColumn in
            var updated = column
            for row in StatusBarGridRow.allCases {
                guard var cell = updated.cell(at: row), case .label(let text) = cell.kind else { continue }
                let value = cleaned(text)
                if value != text {
                    cell.kind = .label(value)
                    updated.setCell(cell, at: row)
                    changed = true
                }
            }
            return updated
        }
        return (result, changed)
    }

    private static func loadStyle(defaults: UserDefaults) -> StatusBarDisplayStyle {
        if let data = defaults.data(forKey: styleKey),
           let stored = try? JSONDecoder().decode(StatusBarDisplayStyle.self, from: data) {
            return stored
        }
        return StatusBarDisplayStyle()
    }

    private static func saveColumns(_ columns: [StatusBarGridColumn], defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(columns) {
            defaults.set(data, forKey: gridKey)
        }
    }

    private static func saveStyle(_ style: StatusBarDisplayStyle, defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(style) {
            defaults.set(data, forKey: styleKey)
        }
    }

    var placedMetrics: Set<StatusBarMetric> {
        var placed: Set<StatusBarMetric> = []
        for column in columns {
            for cell in [column.top, column.bottom].compactMap({ $0 }) {
                if let metric = cell.metric {
                    placed.insert(metric)
                }
            }
        }
        return placed
    }

    func locateCell(_ id: UUID) -> (columnID: UUID, row: StatusBarGridRow)? {
        for column in columns {
            if column.top?.id == id { return (column.id, .top) }
            if column.bottom?.id == id { return (column.id, .bottom) }
        }
        return nil
    }

    func addColumn() {
        if let last = columns.last, last.top == nil, last.bottom == nil {
            return
        }
        columns.append(StatusBarGridColumn())
        persistColumns()
    }

    func placeMetric(_ metric: StatusBarMetric, in columnID: UUID, row: StatusBarGridRow) {
        guard let targetIndex = columns.firstIndex(where: { $0.id == columnID }) else { return }
        var updated = columns
        // A metric only appears once in the grid.
        for index in updated.indices {
            for slot in StatusBarGridRow.allCases {
                if updated[index].cell(at: slot)?.metric == metric {
                    updated[index].setCell(nil, at: slot)
                }
            }
        }
        guard let index = updated.firstIndex(where: { $0.id == columnID }) ?? (updated.indices.contains(targetIndex) ? targetIndex : nil) else { return }
        updated[index].setCell(StatusBarCell(kind: .metric(metric)), at: row)
        columns = updated
        persistColumns()
    }

    func placeLabel(in columnID: UUID, row: StatusBarGridRow) {
        guard let index = columns.firstIndex(where: { $0.id == columnID }) else { return }
        var updated = columns
        updated[index].setCell(StatusBarCell(kind: .label("")), at: row)
        columns = updated
        persistColumns()
    }

    func removeColumn(_ id: UUID) {
        guard columns.contains(where: { $0.id == id }) else { return }
        var updated = columns.filter { $0.id != id }
        if updated.isEmpty {
            updated = [StatusBarGridColumn()]
        }
        columns = updated
        persistColumns()
    }

    func moveCell(_ id: UUID, to columnID: UUID, row: StatusBarGridRow) {
        guard let source = locateCell(id),
              let sourceIndex = columns.firstIndex(where: { $0.id == source.columnID }),
              let targetIndex = columns.firstIndex(where: { $0.id == columnID }) else { return }
        if source.columnID == columnID, source.row == row { return }
        var updated = columns
        let movingCell = updated[sourceIndex].cell(at: source.row)
        let targetCell = updated[targetIndex].cell(at: row)
        updated[sourceIndex].setCell(nil, at: source.row)
        updated[targetIndex].setCell(movingCell, at: row)
        if let targetCell {
            updated[sourceIndex].setCell(targetCell, at: source.row)
        }
        columns = updated
        persistColumns()
    }

    func removeCell(_ id: UUID) {
        guard let location = locateCell(id),
              let index = columns.firstIndex(where: { $0.id == location.columnID }) else { return }
        var updated = columns
        updated[index].setCell(nil, at: location.row)
        columns = updated
        persistColumns()
    }

    func updateLabel(_ id: UUID, text: String) {
        let limited = String(text.prefix(8))
        for index in columns.indices {
            for row in StatusBarGridRow.allCases {
                guard var cell = columns[index].cell(at: row),
                      cell.id == id,
                      case .label = cell.kind else { continue }
                cell.kind = .label(limited)
                var updated = columns
                updated[index].setCell(cell, at: row)
                columns = updated
                persistColumns()
                return
            }
        }
    }

    func updateStyle(_ mutate: (inout StatusBarDisplayStyle) -> Void) {
        var updated = style
        mutate(&updated)
        guard updated != style else { return }
        style = updated
        Self.saveStyle(updated, defaults: defaults)
        notifyChange()
    }

    func resetToDefaults() {
        columns = Self.defaultColumns()
        style = StatusBarDisplayStyle()
        Self.saveColumns(columns, defaults: defaults)
        Self.saveStyle(style, defaults: defaults)
        notifyChange()
    }

    private func persistColumns() {
        Self.saveColumns(columns, defaults: defaults)
        notifyChange()
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }
}





struct StatusBarSnapshot {
    var cpuUsage: Double = 0
    var gpuUsage: Double?
    var cpuTemperature: Double?
    var gpuTemperature: Double?
    var ssdTemperature: Double?
    var batteryTemperature: Double?
    var socPowerWatts: Double?
    var systemPowerWatts: Double?
    var fanRPM: Int?
    var memoryUsed: Int64 = 0
    var memoryTotal: Int64 = 0
    var diskFree: Int64 = 0
    var diskTotal: Int64 = 0
    var downloadRate: Int64 = 0
    var uploadRate: Int64 = 0
    var batteryPercent: Int?
    var fanRPM2: Int?
    var memoryAvailableBytes: Int64?
    var memoryCachedBytes: Int64?
    var memoryCompressedBytes: Int64?
    var swapUsedBytes: Int64?
    var diskReadRate: Int64 = 0
    var diskWriteRate: Int64 = 0
    var networkTotalReceived: Int64 = 0
    var networkTotalSent: Int64 = 0
    var batteryHealthPercent: Double?
    var batteryCycleCount: Int?
    var batteryWatts: Double?
    var adapterInputWatts: Double?
    var adapterRatedWatts: Int?
    var systemLoadWatts: Double?
    var chargingStateText: String?
    var batteryTimeRemainingMinutes: Int?
    var loadAverage1: Double?
    var loadAverage5: Double?
    var loadAverage15: Double?
    var uptimeSeconds: TimeInterval?
    var processCount: Int?
    var topCPUProcessName: String?
    var topCPUProcessPercent: Double?
    var topMemoryProcessName: String?
    var topMemoryProcessBytes: Int64?
    var displayResolution: String?
    var displayIsHiDPI: Bool?
    var audioVolumeText: String?
    var accessoryBatteryPercent: Int?

    @MainActor
    static func live(from model: LeafModel) -> StatusBarSnapshot {
        let hardware = model.hardwareTelemetry
        let battery = model.battery
        let memoryDetails = readMemoryDetails()
        let swap = readSwapUsed()
        let loads = readLoadAverages()
        let display = readDisplayInfo()
        let volume = SystemVolumeController.shared
        let audioText: String? = volume.isAvailable
            ? (volume.isMuted ? tr("静音") : "\(Int(volume.volume.rounded()))%")
            : nil
        let topCPU = model.processRecords.max { $0.cpuPercent < $1.cpuPercent }
        let topMemory = model.processRecords.max { $0.memoryBytes < $1.memoryBytes }
        let processCount = model.processDiscoveredCount > 0 ? model.processDiscoveredCount : model.processRecords.count
        let chargingText: String? = battery.isPresent ? chargingStateText(battery.activity) : nil
        return StatusBarSnapshot(
            cpuUsage: model.cpuUsage,
            gpuUsage: model.gpuUsage,
            cpuTemperature: hardware?.cpuTemperature,
            gpuTemperature: hardware?.gpuTemperature,
            ssdTemperature: hardware?.ssdTemperature,
            batteryTemperature: model.batteryTemperature,
            socPowerWatts: hardware?.socPowerWatts,
            systemPowerWatts: hardware?.systemPowerWatts,
            fanRPM: hardware?.fans.first?.currentRPM,
            memoryUsed: model.memoryUsed,
            memoryTotal: model.memoryTotal,
            diskFree: max(0, model.diskTotal - model.diskUsed),
            diskTotal: model.diskTotal,
            downloadRate: model.networkDownloadRate,
            uploadRate: model.networkUploadRate,
            batteryPercent: model.batteryPercent,
            fanRPM2: hardware?.fans.dropFirst().first?.currentRPM,
            memoryAvailableBytes: memoryDetails?.available,
            memoryCachedBytes: memoryDetails?.cached,
            memoryCompressedBytes: memoryDetails?.compressed,
            swapUsedBytes: swap,
            diskReadRate: model.diskReadRate,
            diskWriteRate: model.diskWriteRate,
            networkTotalReceived: model.networkTotalReceived,
            networkTotalSent: model.networkTotalSent,
            batteryHealthPercent: battery.isPresent ? battery.healthPercent : nil,
            batteryCycleCount: battery.isPresent ? battery.cycleCount : nil,
            batteryWatts: battery.isPresent ? battery.batteryWatts : nil,
            adapterInputWatts: battery.isPresent ? battery.adapterInputWatts : nil,
            adapterRatedWatts: battery.adapter.ratedWatts,
            systemLoadWatts: battery.isPresent ? battery.systemLoadWatts : nil,
            chargingStateText: chargingText,
            batteryTimeRemainingMinutes: battery.isPresent ? battery.timeRemainingMinutes : nil,
            loadAverage1: loads.0,
            loadAverage5: loads.1,
            loadAverage15: loads.2,
            uptimeSeconds: ProcessInfo.processInfo.systemUptime,
            processCount: processCount > 0 ? processCount : nil,
            topCPUProcessName: topCPU?.name,
            topCPUProcessPercent: topCPU?.cpuPercent,
            topMemoryProcessName: topMemory?.name,
            topMemoryProcessBytes: topMemory?.memoryBytes,
            displayResolution: display?.resolution,
            displayIsHiDPI: display?.hiDPI,
            audioVolumeText: audioText,
            accessoryBatteryPercent: model.accessoryBatteries.compactMap { $0.percentage }.min()
        )
    }

    private static func readMemoryDetails() -> (available: Int64, cached: Int64, compressed: Int64)? {
        var statistics = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = Int64(vm_page_size)
        let available = Int64(statistics.free_count + statistics.inactive_count + statistics.purgeable_count) * page
        let cached = Int64(statistics.external_page_count + statistics.purgeable_count) * page
        let compressed = Int64(statistics.compressor_page_count) * page
        return (max(0, available), max(0, cached), max(0, compressed))
    }

    private static func readSwapUsed() -> Int64? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return Int64(clamping: usage.xsu_used)
    }

    private static func readLoadAverages() -> (Double?, Double?, Double?) {
        var loads = [Double](repeating: 0, count: 3)
        let count = loads.withUnsafeMutableBufferPointer { buffer in
            getloadavg(buffer.baseAddress, 3)
        }
        guard count == 3 else { return (nil, nil, nil) }
        return (loads[0], loads[1], loads[2])
    }

    private static func readDisplayInfo() -> (resolution: String, hiDPI: Bool)? {
        let id = CGMainDisplayID()
        guard let mode = CGDisplayCopyDisplayMode(id) else {
            let width = CGDisplayPixelsWide(id)
            let height = CGDisplayPixelsHigh(id)
            guard width > 0, height > 0 else { return nil }
            return ("\(width)×\(height)", false)
        }
        let hiDPI = mode.pixelWidth > mode.width && mode.pixelHeight > mode.height
        return ("\(mode.width)×\(mode.height)", hiDPI)
    }

    @MainActor
    private static func chargingStateText(_ activity: BatteryActivity) -> String {
        switch activity {
        case .missing: tr("无电池")
        case .full: tr("已充满")
        case .charging: tr("充电中")
        case .dischargingWhilePluggedIn: tr("充电异常")
        case .idleOnAdapter: tr("已接电源")
        case .discharging: tr("放电中")
        }
    }
}

enum StatusBarValueFormatter {
    static func string(for metric: StatusBarMetric, snapshot: StatusBarSnapshot) -> String? {
        switch metric {
        case .cpuUsage:
            return percentString(snapshot.cpuUsage)
        case .gpuUsage:
            return snapshot.gpuUsage.flatMap(percentString)
        case .cpuTemperature:
            return snapshot.cpuTemperature.flatMap(temperatureString)
        case .gpuTemperature:
            return snapshot.gpuTemperature.flatMap(temperatureString)
        case .socPower:
            return snapshot.socPowerWatts.flatMap(wattsString)
        case .systemPower:
            return snapshot.systemPowerWatts.flatMap(wattsString)
        case .memoryUsage:
            guard snapshot.memoryTotal > 0 else { return nil }
            return percentString(Double(snapshot.memoryUsed) / Double(snapshot.memoryTotal))
        case .memoryUsedBytes:
            guard snapshot.memoryTotal > 0 else { return nil }
            return compactBytes(snapshot.memoryUsed)
        case .memoryAvailableBytes:
            return snapshot.memoryAvailableBytes.map(compactBytes)
        case .memoryTotalBytes:
            guard snapshot.memoryTotal > 0 else { return nil }
            return compactBytes(snapshot.memoryTotal)
        case .memoryCached:
            return snapshot.memoryCachedBytes.map(compactBytes)
        case .memoryCompressed:
            return snapshot.memoryCompressedBytes.map(compactBytes)
        case .swapUsed:
            return snapshot.swapUsedBytes.map(compactBytes)
        case .diskFree:
            guard snapshot.diskTotal > 0 else { return nil }
            return compactBytes(snapshot.diskFree)
        case .diskUsage:
            guard snapshot.diskTotal > 0 else { return nil }
            let used = max(0, snapshot.diskTotal - snapshot.diskFree)
            return percentString(Double(used) / Double(snapshot.diskTotal))
        case .diskUsedBytes:
            guard snapshot.diskTotal > 0 else { return nil }
            return compactBytes(max(0, snapshot.diskTotal - snapshot.diskFree))
        case .diskReadRate:
            return rateString(snapshot.diskReadRate, prefix: "R")
        case .diskWriteRate:
            return rateString(snapshot.diskWriteRate, prefix: "W")
        case .networkDownload:
            return rateString(snapshot.downloadRate, prefix: "↓")
        case .networkUpload:
            return rateString(snapshot.uploadRate, prefix: "↑")
        case .networkTotalReceived:
            return "↓\(compactBytes(snapshot.networkTotalReceived))"
        case .networkTotalSent:
            return "↑\(compactBytes(snapshot.networkTotalSent))"
        case .batteryLevel:
            return snapshot.batteryPercent.map { "\($0)%" }
        case .batteryHealth:
            guard let health = snapshot.batteryHealthPercent, health.isFinite else { return nil }
            return "\(Int(health.rounded()))%"
        case .batteryCycles:
            return snapshot.batteryCycleCount.map(String.init)
        case .batteryPower:
            guard let watts = snapshot.batteryWatts, watts.isFinite, abs(watts) <= 1000 else { return nil }
            let rounded = Int(watts.rounded())
            return rounded > 0 ? "+\(rounded)W" : "\(rounded)W"
        case .adapterInputPower:
            return snapshot.adapterInputWatts.flatMap(wattsString)
        case .adapterRatedPower:
            return snapshot.adapterRatedWatts.map { "\($0)W" }
        case .systemLoadPower:
            return snapshot.systemLoadWatts.flatMap(wattsString)
        case .chargingState:
            return snapshot.chargingStateText
        case .batteryTimeRemaining:
            return snapshot.batteryTimeRemainingMinutes.flatMap(timeRemainingString)
        case .batteryTemperature:
            return snapshot.batteryTemperature.flatMap(temperatureString)
        case .ssdTemperature:
            return snapshot.ssdTemperature.flatMap(temperatureString)
        case .fanRPM:
            guard let rpm = snapshot.fanRPM, rpm > 0 else { return nil }
            return "\(rpm)rpm"
        case .fanRPM2:
            guard let rpm = snapshot.fanRPM2, rpm > 0 else { return nil }
            return "\(rpm)rpm"
        case .loadAverage1:
            return snapshot.loadAverage1.flatMap(loadString)
        case .loadAverage5:
            return snapshot.loadAverage5.flatMap(loadString)
        case .loadAverage15:
            return snapshot.loadAverage15.flatMap(loadString)
        case .uptime:
            guard let seconds = snapshot.uptimeSeconds else { return nil }
            return uptimeString(seconds)
        case .processCount:
            return snapshot.processCount.map(String.init)
        case .topCPUProcess:
            guard let name = snapshot.topCPUProcessName, let percent = snapshot.topCPUProcessPercent else { return nil }
            return "\(shortProcessName(name)) \(String(format: "%.1f", percent))%"
        case .topMemoryProcess:
            guard let name = snapshot.topMemoryProcessName, let bytes = snapshot.topMemoryProcessBytes else { return nil }
            return "\(shortProcessName(name)) \(compactBytes(bytes))"
        case .displayResolution:
            return snapshot.displayResolution
        case .displayHiDPI:
            return snapshot.displayIsHiDPI.map { $0 ? "HiDPI" : "LoDPI" }
        case .audioVolume:
            return snapshot.audioVolumeText
        case .accessoryBattery:
            return snapshot.accessoryBatteryPercent.map { "\($0)%" }
        }
    }

    static func percentString(_ fraction: Double) -> String? {
        guard fraction.isFinite else { return nil }
        let clamped = min(max(fraction, 0), 1)
        return "\(Int((clamped * 100).rounded()))%"
    }

    static func temperatureString(_ celsius: Double) -> String? {
        guard celsius.isFinite, celsius > -50, celsius < 200 else { return nil }
        return "\(Int(celsius.rounded()))°"
    }

    static func wattsString(_ watts: Double) -> String? {
        guard watts.isFinite, watts >= 0, watts <= 1000 else { return nil }
        return "\(Int(watts.rounded()))W"
    }

    static func compactBytes(_ bytes: Int64) -> String {
        let units = ["B", "K", "M", "G", "T"]
        var scaled = Double(max(0, bytes))
        var index = 0
        while scaled >= 1000, index < units.count - 1 {
            scaled /= 1000
            index += 1
        }
        if index == 0 { return "\(Int(scaled))B" }
        if scaled >= 100 { return String(format: "%.0f%@", scaled, units[index]) }
        if scaled >= 10 { return String(format: "%.1f%@", scaled, units[index]) }
        return String(format: "%.2f%@", scaled, units[index])
    }

    static func rateString(_ bytesPerSecond: Int64, prefix: String) -> String {
        "\(prefix)\(compactBytes(max(0, bytesPerSecond)))/s"
    }

    static func timeRemainingString(_ minutes: Int) -> String? {
        guard minutes >= 0 else { return nil }
        if minutes < 60 { return "\(minutes)m" }
        return "\(minutes / 60)h\(minutes % 60)m"
    }

    static func loadString(_ value: Double) -> String? {
        guard value.isFinite, value >= 0 else { return nil }
        return String(format: "%.2f", value)
    }

    static func uptimeString(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds >= 0 else { return nil }
        let totalMinutes = Int(seconds) / 60
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        if days > 0 {
            return "\(days)d \(hours)h"
        }
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }

    static func shortProcessName(_ name: String) -> String {
        String(name.prefix(8))
    }
}



struct StatusBarGridCell: Equatable {
    let text: String
    let isLabel: Bool
}

struct StatusBarGridLayout: Equatable {
    /// Row-major grid slots; nil keeps an intentionally empty cell so both
    /// rows share the same aligned columns.
    let rows: [[StatusBarGridCell?]]

    var lineCount: Int { rows.count }
    var columnCount: Int { rows.first?.count ?? 0 }

    var cellTexts: [[String]] {
        rows.map { row in row.compactMap { $0?.text } }
    }

    var rowTexts: [String] {
        rows.map { row in row.compactMap { $0?.text }.joined(separator: "  ") }
    }

    var plainText: String { rowTexts.joined(separator: " / ") }

    /// Stable identity of the rendered content, including empty slots.
    var renderKey: String {
        rows.map { row in
            row.map { cell in
                cell.map { "\($0.isLabel ? "L" : "V"):\($0.text)" } ?? "-"
            }.joined(separator: "|")
        }.joined(separator: "/")
    }
}

enum StatusBarLayout {
    static func layout(
        columns: [StatusBarGridColumn],
        style: StatusBarDisplayStyle = StatusBarDisplayStyle(),
        snapshot: StatusBarSnapshot
    ) -> StatusBarGridLayout? {
        var resolved: [(top: StatusBarGridCell?, bottom: StatusBarGridCell?)] = []
        for column in columns {
            let top = resolve(column.top, snapshot: snapshot)
            let bottom = resolve(column.bottom, snapshot: snapshot)
            if top == nil && bottom == nil { continue }
            resolved.append((top: top, bottom: bottom))
        }
        guard !resolved.isEmpty else { return nil }
        let topRow = resolved.map(\.top)
        let bottomRow = resolved.map(\.bottom)
        var rows: [[StatusBarGridCell?]] = []
        if topRow.contains(where: { $0 != nil }) {
            rows.append(topRow)
        }
        if bottomRow.contains(where: { $0 != nil }) {
            rows.append(bottomRow)
        }
        return rows.isEmpty ? nil : StatusBarGridLayout(rows: rows)
    }

    private static func resolve(_ cell: StatusBarCell?, snapshot: StatusBarSnapshot) -> StatusBarGridCell? {
        guard let cell else { return nil }
        switch cell.kind {
        case .label(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return StatusBarGridCell(text: trimmed, isLabel: true)
        case .metric(let metric):
            let value = StatusBarValueFormatter.string(for: metric, snapshot: snapshot) ?? "—"
            return StatusBarGridCell(text: value, isLabel: false)
        }
    }
}

@MainActor
enum StatusBarImageRenderer {
    static let maximumHeight: CGFloat = 22
    static let horizontalPadding: CGFloat = 2
    static let verticalPadding: CGFloat = 0.5

    private struct FontMetrics {
        let pointSize: CGFloat
        let lineHeight: CGFloat
        let scale: CGFloat
        let regularFont: NSFont
        let labelFont: NSFont

        init(style: StatusBarDisplayStyle) {
            pointSize = style.fontSize.pointSize
            lineHeight = style.fontSize.lineHeight
            scale = pointSize / 9
            regularFont = NSFont.monospacedDigitSystemFont(ofSize: pointSize, weight: .medium)
            labelFont = NSFont.monospacedDigitSystemFont(ofSize: pointSize, weight: .semibold)
        }

        func attributed(for cell: StatusBarGridCell) -> NSAttributedString {
            NSAttributedString(
                string: cell.text,
                attributes: [
                    .font: cell.isLabel ? labelFont : regularFont,
                    .foregroundColor: NSColor.black
                ]
            )
        }
    }

    static func image(
        for layout: StatusBarGridLayout,
        style: StatusBarDisplayStyle = StatusBarDisplayStyle()
    ) -> NSImage? {
        guard !layout.rows.isEmpty, layout.columnCount > 0 else { return nil }
        let metrics = FontMetrics(style: style)
        let rows = layout.rows
        let columnCount = layout.columnCount
        let attributedRows: [[NSAttributedString?]] = rows.map { row in
            row.map { cell in cell.map { metrics.attributed(for: $0) } }
        }
        let sizeRows: [[CGSize?]] = attributedRows.map { row in
            row.map { $0?.size() }
        }
        var columnWidths = [CGFloat](repeating: 0, count: columnCount)
        for rowIndex in sizeRows.indices {
            for columnIndex in 0..<min(columnCount, sizeRows[rowIndex].count) {
                if let size = sizeRows[rowIndex][columnIndex] {
                    columnWidths[columnIndex] = max(columnWidths[columnIndex], size.width)
                }
            }
        }
        let separatorGap = 5 * metrics.scale
        let dividerWidth: CGFloat = 0.75
        let dot = NSAttributedString(
            string: "·",
            attributes: [
                .font: metrics.regularFont,
                .foregroundColor: NSColor.black.withAlphaComponent(0.55)
            ]
        )
        let dotSize = dot.size()
        let betweenWidth: CGFloat
        switch style.separator {
        case .spacing: betweenWidth = 6 * metrics.scale
        case .line: betweenWidth = separatorGap * 2 + dividerWidth
        case .dot: betweenWidth = separatorGap * 2 + dotSize.width
        }
        let totalWidth = ceil(
            horizontalPadding * 2
                + columnWidths.reduce(0, +)
                + betweenWidth * CGFloat(max(0, columnCount - 1))
        )
        let totalHeight = min(
            maximumHeight,
            ceil(verticalPadding * 2 + metrics.lineHeight * CGFloat(rows.count))
        )
        let dividerHeight = ceil(metrics.pointSize * 0.95)
        let image = NSImage(
            size: NSSize(width: max(1, totalWidth), height: max(1, totalHeight)),
            flipped: false
        ) { _ in
            guard NSGraphicsContext.current != nil else { return false }
            var columnX: [CGFloat] = []
            var x = horizontalPadding
            for columnIndex in 0..<columnCount {
                columnX.append(x)
                x += columnWidths[columnIndex]
                if columnIndex < columnCount - 1 {
                    x += betweenWidth
                }
            }
            for rowIndex in rows.indices {
                let centerY = totalHeight - verticalPadding
                    - metrics.lineHeight * (CGFloat(rowIndex) + 0.5)
                for columnIndex in 0..<min(columnCount, attributedRows[rowIndex].count) {
                    guard let string = attributedRows[rowIndex][columnIndex],
                          let size = sizeRows[rowIndex][columnIndex] else { continue }
                    string.draw(at: NSPoint(x: columnX[columnIndex], y: centerY - size.height / 2))
                }
            }
            if columnCount > 1 {
                for columnIndex in 0..<(columnCount - 1) {
                    guard style.separator != .spacing else { break }
                    let separatorX = columnX[columnIndex] + columnWidths[columnIndex] + separatorGap
                    for rowIndex in rows.indices {
                        let centerY = totalHeight - verticalPadding
                            - metrics.lineHeight * (CGFloat(rowIndex) + 0.5)
                        switch style.separator {
                        case .spacing:
                            break
                        case .line:
                            NSColor.black.withAlphaComponent(0.35).setFill()
                            NSRect(
                                x: separatorX,
                                y: centerY - dividerHeight / 2,
                                width: dividerWidth,
                                height: dividerHeight
                            ).fill()
                        case .dot:
                            dot.draw(at: NSPoint(x: separatorX, y: centerY - dotSize.height / 2))
                        }
                    }
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
