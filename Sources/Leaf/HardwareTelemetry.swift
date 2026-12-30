import Foundation
import HardwareSensors
import IOKit

enum FanDrive: String, CaseIterable, Identifiable {
    case system
    case quiet
    case balanced
    case strong
    case custom

    nonisolated var id: String { rawValue }

    var fraction: Double {
        switch self {
        case .system: -1
        case .quiet: 0.35
        case .balanced: 0.50
        case .strong: 0.80
        case .custom: -1 // Temperature rules use an explicit RPM worker.
        }
    }

    @MainActor
    var title: String {
        switch self {
        case .system: tr("系统")
        case .quiet: tr("轻声")
        case .balanced: tr("均衡")
        case .strong: tr("强劲")
        case .custom: tr("自定义")
        }
    }

    @MainActor
    var help: String {
        switch self {
        case .system: tr("停止手动调速，把风扇交还给 macOS。")
        case .quiet: tr("目标约为这台机器每个风扇最高转速的 35%，声音更小。")
        case .balanced: tr("目标约为最高转速的 50%，在安静和散热之间取中。")
        case .strong: tr("目标约为最高转速的 80%，散热更强，风扇声音也更大。")
        case .custom: tr("设置触发温度与目标转速，降温后自动交还系统。")
        }
    }

    @MainActor
    static func message(for code: Int32) -> String? {
        switch code {
        case Int32(FW_FAN_OK): nil
        case Int32(FW_FAN_NO_SMC): tr("无法连接风扇控制器。")
        case Int32(FW_FAN_NO_FANS): tr("没有读到可控制的风扇。")
        case Int32(FW_FAN_NO_MODE): tr("这台 Mac 没有风扇模式键，无法手动调速。")
        case Int32(FW_FAN_UNLOCK): tr("解锁风扇超时，已交还系统管理。")
        case FanController.cancelled: tr("已取消授权，风扇仍由系统管理。")
        case Int32(FW_FAN_INVALID): tr("自定义温度或转速无效，请检查输入。")
        default: tr("转速写入失败，已交还系统管理。")
        }
    }
}

enum FanCommandLine {
    static func performIfRequested() {
        let arguments = CommandLine.arguments
        if arguments.count == 4, arguments[1] == "--fan-preset-worker", let pid = pid_t(arguments[3]) {
            exit(FanPresetSocket.run(path: arguments[2], parent: pid))
        }
        if let index = arguments.firstIndex(of: "--fan-temperature-worker") {
            guard let options = FanTemperatureWorker.Options(arguments: Array(arguments.dropFirst(index + 1))) else {
                exit(Int32(FW_FAN_INVALID))
            }
            exit(FanTemperatureWorker.run(options))
        }
        guard let index = arguments.firstIndex(of: "--fan-fraction"),
              arguments.indices.contains(index + 1),
              let fraction = Double(arguments[index + 1]) else { return }
        let code = fw_apply_fan_fraction(fraction)
        print(code)
        fflush(stdout)
        exit(0)
    }
}

enum FanController {
    static let cancelled: Int32 = -128

    static func apply(fraction: Double) -> Int32 {
        fw_apply_fan_fraction(fraction)
    }

    static func apply(rpm: Int) -> Int32 {
        guard (1...16383).contains(rpm) else { return Int32(FW_FAN_INVALID) }
        return fw_apply_fan_rpm(Int32(rpm))
    }

    static func needsAdministrator(_ code: Int32) -> Bool {
        code == Int32(FW_FAN_WRITE) || code == Int32(FW_FAN_UNLOCK) || code == Int32(FW_FAN_NO_SMC)
    }

    static func succeeded(_ code: Int32) -> Bool {
        code == Int32(FW_FAN_OK)
    }
}

struct FanTelemetry: Identifiable {
    let index: Int
    let currentRPM: Int
    let minimumRPM: Int
    let maximumRPM: Int

    var id: Int { index }
}

struct HardwareTelemetry {
    let sampledAt: Date
    let cpuTemperature: Double?
    let gpuTemperature: Double?
    let ssdTemperature: Double?
    let batteryTemperature: Double?
    let socPowerWatts: Double?
    let systemPowerWatts: Double?
    let fans: [FanTelemetry]
    let readError: String?

    static func read() -> HardwareTelemetry {
        var raw = FWHardwareSnapshot()
        let result = fw_read_hardware_snapshot(&raw)
        guard result == 0 else {
            return HardwareTelemetry(
                sampledAt: Date(), cpuTemperature: nil, gpuTemperature: nil,
                ssdTemperature: nil, batteryTemperature: nil,
                socPowerWatts: nil, systemPowerWatts: nil, fans: [],
                readError: "AppleSMC 读取不可用"
            )
        }

        let count = max(0, min(8, Int(fw_hardware_fan_count(&raw))))
        let fans = (0..<count).map { index in
            let fan = fw_hardware_fan_at_index(&raw, Int32(index))
            return FanTelemetry(
                index: Int(fan.index),
                currentRPM: Int(fan.current_rpm),
                minimumRPM: Int(fan.minimum_rpm),
                maximumRPM: Int(fan.maximum_rpm)
            )
        }

        return HardwareTelemetry(
            sampledAt: Date(),
            cpuTemperature: raw.has_cpu_temperature == 1 ? raw.cpu_temperature : nil,
            gpuTemperature: raw.has_gpu_temperature == 1 ? raw.gpu_temperature : nil,
            ssdTemperature: raw.has_ssd_temperature == 1 ? raw.ssd_temperature : nil,
            batteryTemperature: raw.has_battery_temperature == 1 ? raw.battery_temperature : nil,
            socPowerWatts: raw.has_soc_power == 1 ? raw.soc_power : nil,
            systemPowerWatts: raw.has_system_power == 1 ? raw.system_power : nil,
            fans: fans,
            readError: nil
        )
    }

    /// Sensor keys occasionally fail a single SMC read (for example right
    /// after wake). Keep the last good reading for a short grace period so the
    /// menu bar does not flash a missing-value dash for one refresh cycle.
    func carryingForwardMissingValues(
        from previous: HardwareTelemetry,
        maximumAge: TimeInterval = 30
    ) -> HardwareTelemetry {
        guard readError == nil, previous.readError == nil else { return self }
        let age = sampledAt.timeIntervalSince(previous.sampledAt)
        guard age >= 0, age <= maximumAge else { return self }
        return HardwareTelemetry(
            sampledAt: sampledAt,
            cpuTemperature: cpuTemperature ?? previous.cpuTemperature,
            gpuTemperature: gpuTemperature ?? previous.gpuTemperature,
            ssdTemperature: ssdTemperature ?? previous.ssdTemperature,
            batteryTemperature: batteryTemperature ?? previous.batteryTemperature,
            socPowerWatts: socPowerWatts ?? previous.socPowerWatts,
            systemPowerWatts: systemPowerWatts ?? previous.systemPowerWatts,
            fans: fans.isEmpty ? previous.fans : fans,
            readError: readError
        )
    }
}

enum DiskActivityReader {
    /// Cumulative bytes read/written across physical block storage drivers.
    static func cumulativeBytes() -> (read: UInt64, write: UInt64)? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOBlockStorageDriver"),
            &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0
        var found = false
        var service = IOIteratorNext(iterator)
        while service != IO_OBJECT_NULL {
            defer { IOObjectRelease(service) }
            var unmanaged: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let properties = unmanaged?.takeRetainedValue() as? [String: Any],
               let statistics = properties["Statistics"] as? [String: Any] {
                let read = number(statistics["Bytes (Read)"])
                let write = number(statistics["Bytes (Write)"])
                if let read, let write {
                    totalRead &+= read
                    totalWrite &+= write
                    found = true
                }
            }
            service = IOIteratorNext(iterator)
        }
        return found ? (totalRead, totalWrite) : nil
    }

    private static func number(_ raw: Any?) -> UInt64? {
        if let value = raw as? UInt64 { return value }
        if let value = raw as? Int64 { return value >= 0 ? UInt64(value) : nil }
        if let value = raw as? NSNumber { return value.uint64Value }
        return nil
    }
}

enum GPUUtilizationReader {
    static func fraction() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var highest: Double?
        var service = IOIteratorNext(iterator)
        while service != IO_OBJECT_NULL {
            defer { IOObjectRelease(service) }
            var unmanaged: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let properties = unmanaged?.takeRetainedValue() as? [String: Any],
               let stats = properties["PerformanceStatistics"] as? [String: Any],
               let value = utilization(in: stats) {
                highest = max(highest ?? 0, value)
            }
            service = IOIteratorNext(iterator)
        }
        return highest
    }

    static func utilization(in stats: [String: Any]) -> Double? {
        let keys = [
            "Device Utilization %",
            "GPU Activity(%)",
            "Renderer Utilization %",
            "Tiler Utilization %"
        ]
        for key in keys {
            if let value = normalize(stats[key]) { return value }
        }
        return nil
    }

    static func normalize(_ raw: Any?) -> Double? {
        let number: Double
        if let value = raw as? Double { number = value }
        else if let value = raw as? Int { number = Double(value) }
        else if let value = raw as? NSNumber { number = value.doubleValue }
        else { return nil }
        guard number.isFinite, number >= 0 else { return nil }
        // Every supported registry key explicitly reports percent. In particular,
        // 1 means one percent, never a fully occupied GPU.
        if number <= 100 { return number / 100 }
        return nil
    }
}
