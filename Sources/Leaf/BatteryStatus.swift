import AppKit
import Foundation
import IOKit
import IOKit.ps
import SwiftUI

enum BatteryPowerSource: String, Equatable, Sendable {
    case battery
    case adapter
    case unknown
}

enum BatteryActivity: Equatable, Sendable {
    case missing
    case full
    case charging
    case dischargingWhilePluggedIn
    case idleOnAdapter
    case discharging
}

struct DeviceBatteryReading: Equatable, Sendable {
    var isPresent = false
    var percentage = 0
    var isCharging = false
    var isFullyCharged = false
    var powerSource: BatteryPowerSource = .unknown
    var timeRemainingMinutes: Int?
    var temperatureCelsius: Double?
    var voltageVolts: Double?
    var batteryWatts: Double?
    var adapterInputWatts: Double?
    var systemLoadWatts: Double?
    var cycleCount: Int?
    var healthPercent: Double?
    var adapter = AdapterIdentity.disconnected

    var showsCharging: Bool {
        isCharging || (batteryWatts ?? 0) > 0.8
    }

    var activity: BatteryActivity {
        guard isPresent else { return .missing }
        if isFullyCharged && !showsCharging { return .full }
        if showsCharging { return .charging }
        if powerSource == .adapter {
            return (batteryWatts ?? 0) < -0.8 ? .dischargingWhilePluggedIn : .idleOnAdapter
        }
        return .discharging
    }
}

enum BatteryHealth {
    static func percent(fullChargeMilliampHours: Int, designMilliampHours: Int) -> Double? {
        guard designMilliampHours > 0, fullChargeMilliampHours >= 0 else { return nil }
        return min(100, Double(fullChargeMilliampHours) / Double(designMilliampHours) * 100)
    }

    static func percent(in registry: [String: Any]) -> Double? {
        let data = registry["BatteryData"] as? [String: Any]
        let design = integer(data?["DesignCapacity"]) ?? integer(registry["DesignCapacity"])
        let full = integer(data?["FullChargeCapacity"])
            ?? integer(registry["AppleRawMaxCapacity"])
            ?? integer(data?["NominalChargeCapacity"])
            ?? integer(registry["NominalChargeCapacity"])
        if let design, let full, let percent = percent(fullChargeMilliampHours: full, designMilliampHours: design) {
            return percent
        }
        if let reported = integer(registry["MaxCapacity"]), (1...100).contains(reported) {
            return Double(reported)
        }
        return nil
    }

    private static func integer(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber: number.intValue
        case let value as Int: value
        default: nil
        }
    }
}

enum ChargingControl {
    /// Leaf ships without the signed root helper that Battery Harbor uses to
    /// write the SMC charge keys, so pause stays display-only.
    static let isPrivilegedControlAvailable = false

    static func canPause(_ reading: DeviceBatteryReading) -> Bool {
        guard isPrivilegedControlAvailable else { return false }
        return reading.isPresent && reading.powerSource == .adapter && !reading.isFullyCharged
    }

    @MainActor
    static func explanation(_ reading: DeviceBatteryReading) -> String {
        if !reading.isPresent { return tr("未检测到电池。") }
        if reading.powerSource != .adapter { return tr("接入电源适配器后才能暂停充电。") }
        if reading.isFullyCharged { return tr("电池已充满，没有可暂停的充电。") }
        if isPrivilegedControlAvailable { return tr("暂停后由适配器继续为系统供电。") }
        return tr("暂停充电需要特权充电控制模块。Leaf 目前只显示充电状态，不写入硬件。")
    }
}

enum BatteryTemperatureResolver {
    /// Registry first, then SMC. Intel Macs still publish `Temperature` in the
    /// battery registry; Apple Silicon exposes the pack sensors over SMC only.
    static func resolve(registryCelsius: Double?, smcCelsius: Double?) -> Double? {
        if let registryCelsius, registryCelsius.isFinite { return registryCelsius }
        if let smcCelsius, smcCelsius.isFinite { return smcCelsius }
        return nil
    }
}

enum BatteryReadout {    static func charge(_ reading: DeviceBatteryReading) -> String {
        reading.isPresent ? "\(reading.percentage)%" : "—"
    }

    static func health(_ reading: DeviceBatteryReading) -> String {
        guard let health = reading.healthPercent else { return "—" }
        return "\(Int(health.rounded()))%"
    }

    static func cycles(_ reading: DeviceBatteryReading) -> String {
        reading.cycleCount.map(String.init) ?? "—"
    }
}

enum BatteryPowerFormat {
    static func watts(_ value: Double?, fractionDigits: Int = 1, signed: Bool = false) -> String {
        guard let value, value.isFinite else { return "— W" }
        let threshold = 0.5 / pow(10, Double(fractionDigits))
        let normalized = abs(value) < threshold ? 0 : value
        let magnitude = String(format: "%.\(fractionDigits)f", abs(normalized))
        if signed {
            if normalized > 0 { return "+\(magnitude) W" }
            if normalized < 0 { return "−\(magnitude) W" }
        }
        return "\(magnitude) W"
    }
}

enum BatterySymbols {
    static func symbol(percentage: Int) -> String {
        let level: String
        switch percentage {
        case 88...: level = "battery.100percent"
        case 63...: level = "battery.75percent"
        case 38...: level = "battery.50percent"
        case 13...: level = "battery.25percent"
        default: level = "battery.0percent"
        }
        // SF Symbols only provides the charging variant for the 100% glyph.
        // Appending `.bolt` to lower percentage symbols returns an empty image,
        // so use the supported charge-level glyph and let the status text carry
        // the charging state.
        return level
    }
}

enum DeviceBatteryReader {
    static func read() -> DeviceBatteryReading {
        var reading = readPowerSources()
        if let registry = registryProperties() {
            merge(registry, into: &reading)
        }
        return reading
    }

    private static func readPowerSources() -> DeviceBatteryReading {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return DeviceBatteryReading() }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType
            else { continue }

            let current = integer(description[kIOPSCurrentCapacityKey]) ?? 0
            let maximum = integer(description[kIOPSMaxCapacityKey]) ?? 100
            let percentage = maximum > 0 ? Int((Double(current) / Double(maximum) * 100).rounded()) : 0
            let charging = boolean(description[kIOPSIsChargingKey]) ?? false
            let state = description[kIOPSPowerSourceStateKey] as? String
            let timeKey = charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let minutes = integer(description[timeKey]).flatMap { $0 > 0 ? $0 : nil }
            return DeviceBatteryReading(
                isPresent: boolean(description[kIOPSIsPresentKey]) ?? true,
                percentage: min(100, max(0, percentage)),
                isCharging: charging,
                isFullyCharged: boolean(description[kIOPSIsChargedKey]) ?? false,
                powerSource: state == kIOPSACPowerValue ? .adapter : .battery,
                timeRemainingMinutes: minutes
            )
        }
        return DeviceBatteryReading()
    }

    private static func registryProperties() -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        var unmanaged: Unmanaged<CFMutableDictionary>?
        let result = IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0)
        guard result == KERN_SUCCESS,
              let properties = unmanaged?.takeRetainedValue() as? [String: Any]
        else { return nil }
        return properties
    }

    private static func merge(_ registry: [String: Any], into reading: inout DeviceBatteryReading) {
        if let installed = boolean(registry["BatteryInstalled"]) {
            reading.isPresent = installed
        }
        if reading.percentage == 0, let capacity = integer(registry["CurrentCapacity"]), reading.isPresent {
            reading.percentage = min(100, max(0, capacity))
        }
        if let charging = boolean(registry["IsCharging"]) { reading.isCharging = charging }
        if let full = boolean(registry["FullyCharged"]) { reading.isFullyCharged = full }
        reading.temperatureCelsius = integer(registry["Temperature"]).map(celsius(fromRegistry:))
        reading.voltageVolts = integer(registry["Voltage"]).map(volts(fromMillivolts:))
        reading.cycleCount = integer(registry["CycleCount"])
        reading.healthPercent = BatteryHealth.percent(in: registry)

        guard reading.isPresent else { return }
        reading.adapter = AdapterDetector.identity(
            adapterDetails: (registry["AdapterDetails"] as? [String: Any])
                ?? (registry["AppleRawAdapterDetails"] as? [[String: Any]])?.first,
            fedDetails: registry["FedDetails"] as? [[String: Any]]
        )
        if reading.powerSource != .adapter {
            reading.adapter = .disconnected
        }
        if let telemetry = registry["PowerTelemetryData"] as? [String: Any] {
            reading.batteryWatts = milliwatts(telemetry["BatteryPower"])
            reading.adapterInputWatts = milliwatts(telemetry["SystemPowerIn"]).map { max($0, 0) }
            reading.systemLoadWatts = milliwatts(telemetry["SystemLoad"]).map { max($0, 0) }
        } else if let volts = reading.voltageVolts, let amps = signedInteger(registry["Amperage"]).map({ Double($0) / 1_000 }) {
            reading.batteryWatts = volts * amps
        }
    }

    private static func celsius(fromRegistry value: Int) -> Double {
        abs(value) > 200 ? Double(value) / 100 : Double(value)
    }

    private static func volts(fromMillivolts value: Int) -> Double {
        abs(value) > 100 ? Double(value) / 1_000 : Double(value)
    }

    private static func milliwatts(_ value: Any?) -> Double? {
        signedInteger(value).map { Double($0) / 1_000 }
    }

    private static func integer(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber: number.intValue
        case let value as Int: value
        default: nil
        }
    }

    private static func signedInteger(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber else { return integer(value) }
        return Int(truncatingIfNeeded: Int64(bitPattern: number.uint64Value))
    }

    private static func boolean(_ value: Any?) -> Bool? {
        switch value {
        case let number as NSNumber: number.boolValue
        case let value as Bool: value
        default: nil
        }
    }
}

@MainActor
enum BatteryStatusText {
    static func activity(_ reading: DeviceBatteryReading) -> String {
        switch reading.activity {
        case .missing: tr("未检测到电池")
        case .full: tr("已充满")
        case .charging: tr("正在充电")
        case .dischargingWhilePluggedIn: tr("外接电源下放电")
        case .idleOnAdapter: tr("已接电源，未充电")
        case .discharging: tr("正在放电")
        }
    }

    static func timeRemaining(_ minutes: Int?) -> String? {
        guard let minutes, minutes > 0 else { return nil }
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours > 0 { return String(format: tr("约 %d 小时 %d 分钟"), hours, remainder) }
        return String(format: tr("约 %d 分钟"), minutes)
    }
}

struct BatteryStatusCard: View {
    @EnvironmentObject private var model: LeafModel
    let cpuUsage: Double

    var body: some View {
        let battery = model.battery
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("实时电量"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ForestPalette.secondaryInk)
                    Text(BatteryReadout.charge(battery))
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .foregroundStyle(ForestPalette.ink)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    Label(BatteryStatusText.activity(battery), systemImage: BatterySymbols.symbol(percentage: battery.percentage))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ForestPalette.ink)
                    if let remaining = BatteryStatusText.timeRemaining(battery.timeRemainingMinutes) {
                        Text(remaining)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(ForestPalette.secondaryInk)
                    }
                }
            }

            HStack(spacing: 10) {
                BatteryFact(title: tr("电池健康"), value: BatteryReadout.health(battery))
                BatteryFact(title: tr("循环次数"), value: BatteryReadout.cycles(battery))
                BatteryFact(title: tr("电池温度"), value: model.batteryTemperature.map { String(format: "%.1f°C", $0) } ?? "—")
                BatteryFact(title: tr("电压"), value: battery.voltageVolts.map { String(format: "%.2f V", $0) } ?? "—")
            }

            Divider().overlay(ForestPalette.border)

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(tr("功率分配")).font(.system(size: 11, weight: .semibold)).foregroundStyle(ForestPalette.ink)
                    Spacer(minLength: 8)
                    Text(tr("按 CPU 负载估算分流"))
                        .font(.system(size: 9))
                        .foregroundStyle(ForestPalette.secondaryInk)
                }
                PowerFlowDiagram(amounts: .make(from: battery), cpuUsage: cpuUsage, height: 124)
                    .padding(.vertical, 10)
            }
            .padding(.vertical, 6)

            Divider().overlay(ForestPalette.border)
            AdapterChargerCard(identity: battery.adapter, session: model.batterySession, embedded: true)


        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(BatteryGlassSurface())
    }
}

/// Render the glass in a separate background container. The tall battery card's
/// labels and power-flow diagram stay above the material's rendering group.
private struct BatteryGlassSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        content
            .background {
                if #available(macOS 26.0, *) {
                    GlassEffectContainer(spacing: 0) {
                        shape.fill(ForestPalette.card.opacity(0.34))
                            .glassEffect(.regular, in: shape)
                    }
                } else {
                    shape.fill(ForestPalette.card)
                }
            }
            .overlay(shape.strokeBorder(ForestPalette.border, lineWidth: 0.8))
    }
}

struct MenuBarBatteryRow: View {
    let battery: DeviceBatteryReading

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: BatterySymbols.symbol(percentage: battery.percentage))
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 22)
                Text(tr("电池"))
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 8)
                Text(BatteryReadout.charge(battery))
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ForestPalette.secondaryInk)
            }
            HStack(spacing: 16) {
                BatteryInlineFact(title: tr("电池健康"), value: BatteryReadout.health(battery))
                BatteryInlineFact(title: tr("循环次数"), value: BatteryReadout.cycles(battery))
            }
        }
        .foregroundStyle(ForestPalette.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(MenuCardSurface())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(
            format: tr("电池，电量 %@，健康 %@，循环 %@"),
            BatteryReadout.charge(battery),
            BatteryReadout.health(battery),
            BatteryReadout.cycles(battery)
        ))
    }
}

struct BatteryHarborMenuPage: View {
    let battery: DeviceBatteryReading
    let cpuUsage: Double
    var session = SessionEnergy()
    var showsBackButton: Bool = true
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsBackButton {
                Button(action: onBack) {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                        Text(tr("电池")).font(.system(size: 15, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(ForestPalette.ink)
                }
                .buttonStyle(.plain)
                .help(tr("返回概览"))
            }

            VStack(spacing: 6) {
                BatteryStatLine(title: tr("电池电量"), value: BatteryReadout.charge(battery), symbol: BatterySymbols.symbol(percentage: battery.percentage))
                BatteryStatLine(title: tr("电池健康"), value: BatteryReadout.health(battery), symbol: "heart")
                BatteryStatLine(title: tr("循环次数"), value: BatteryReadout.cycles(battery), symbol: "arrow.triangle.2.circlepath")
            }

            ChargingStatusCard(battery: battery)
            AdapterChargerCard(identity: battery.adapter, session: session)
            PowerAllocationCard(battery: battery, cpuUsage: cpuUsage)
        }
    }
}

private struct ChargingStatusCard: View {
    let battery: DeviceBatteryReading

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("充电暂停")).font(.system(size: 12, weight: .semibold)).foregroundStyle(ForestPalette.ink)
                Spacer(minLength: 8)
                Label(BatteryStatusText.activity(battery), systemImage: "bolt.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ChargingControl.isPrivilegedControlAvailable ? ForestPalette.moss : ForestPalette.secondaryInk)
                    .lineLimit(1)
            }

            Toggle(isOn: .constant(false)) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("暂停充电")).font(.system(size: 12, weight: .semibold)).foregroundStyle(ForestPalette.ink)
                    Text(tr("由适配器继续为系统供电，电池不再充入。"))
                        .font(.system(size: 10))
                        .foregroundStyle(ForestPalette.secondaryInk)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(!ChargingControl.canPause(battery))

            Label(ChargingControl.explanation(battery), systemImage: ChargingControl.isPrivilegedControlAvailable ? "checkmark.shield" : "lock")
                .font(.system(size: 10))
                .foregroundStyle(ChargingControl.isPrivilegedControlAvailable ? ForestPalette.moss : ForestPalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                openBatterySettings()
            } label: {
                textLink(tr("打开系统电池设置"))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(MenuCardSurface())
    }

    private func textLink(_ title: String) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.system(size: 10, weight: .medium))
            Image(systemName: "arrow.up.right").font(.system(size: 8, weight: .bold))
        }
        .foregroundStyle(ForestPalette.forest)
        .contentShape(Rectangle())
    }

    private func openBatterySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}

private struct PowerAllocationCard: View {
    let battery: DeviceBatteryReading
    let cpuUsage: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("功率分配")).font(.system(size: 12, weight: .semibold)).foregroundStyle(ForestPalette.ink)
                Spacer(minLength: 8)
                Text(tr("按 CPU 负载估算分流"))
                    .font(.system(size: 9))
                    .foregroundStyle(ForestPalette.secondaryInk)
            }
            PowerFlowDiagram(amounts: .make(from: battery), cpuUsage: cpuUsage, height: 132)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(MenuCardSurface())
    }
}

struct MenuBarStatusLabel: View {
    var body: some View {
        Image(systemName: "leaf.fill")
            .accessibilityLabel("Leaf")
    }
}

private struct BatteryFact: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 8, weight: .medium)).foregroundStyle(ForestPalette.secondaryInk).lineLimit(1)
            Text(value).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(ForestPalette.ink).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct BatteryInlineFact: View {
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            Text(value).font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
        }
    }
}

private struct BatteryStatLine: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .regular))
                .frame(width: 20)
            Text(title).font(.system(size: 13, weight: .medium))
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(ForestPalette.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(ForestPalette.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
