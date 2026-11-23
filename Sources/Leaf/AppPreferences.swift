import AppKit
import ApplicationServices
import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class ApplicationPreferencesController: ObservableObject {
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var loginMessage: String?
    @Published private(set) var exporting = false
    @Published private(set) var exportMessage: String?
    @Published private(set) var accessibilityAllowed = AXIsProcessTrusted()

    func refreshPermissions() {
        loginStatus = SMAppService.mainApp.status
        refreshAccessibility()
    }

    func refreshAccessibility() {
        let allowed = AXIsProcessTrusted()
        if accessibilityAllowed != allowed { accessibilityAllowed = allowed }
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshAccessibility()
    }

    func revealCurrentApplication() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    func setLoginEnabled(_ enabled: Bool) {
        loginMessage = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { loginMessage = error.localizedDescription }
        loginStatus = SMAppService.mainApp.status
    }

    func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }

    func exportDiagnostics(model: LeafModel) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Leaf-diagnostics.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exporting = true
        defer { exporting = false }
        let report: [String: Any] = [
            "schemaVersion": 1,
            "createdAt": ISO8601DateFormatter().string(from: Date()),
            "appVersion": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development",
            "operatingSystem": ProcessInfo.processInfo.operatingSystemVersionString,
            "processorCount": ProcessInfo.processInfo.activeProcessorCount,
            "cpuUsageFraction": model.cpuUsage,
            "gpuUsageFraction": model.gpuUsage ?? -1,
            "physicalMemoryBytes": model.memoryTotal,
            "usedMemoryBytes": model.memoryUsed,
            "diskTotalBytes": model.diskTotal,
            "diskUsedBytes": model.diskUsed,
            "downloadBytesPerSecond": model.networkDownloadRate,
            "uploadBytesPerSecond": model.networkUploadRate,
            "accessibilityAllowed": AXIsProcessTrusted(),
            "launchAtLoginStatus": SMAppService.mainApp.status.rawValue,
            "batteryPercentage": model.battery.isPresent ? model.battery.percentage : -1,
            "batteryWatts": model.battery.batteryWatts ?? 0,
            "adapterInputWatts": model.battery.adapterInputWatts ?? 0,
            "systemLoadWatts": model.battery.systemLoadWatts ?? 0,
            "hardwareTelemetryAvailable": model.hardwareTelemetry != nil,
            "fanMode": model.fanDrive.rawValue,
            "limitations": ["Independent reconstruction is incomplete.", "Hardware writes and privileged functionality require separate support checks."]
        ]
        do {
            let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: [.atomic])
            exportMessage = tr("诊断报告已保存：") + url.path
        } catch { exportMessage = error.localizedDescription }
    }
}
