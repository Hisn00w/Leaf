import AppKit
import ApplicationServices
import SwiftUI

struct ProtectionIndicatorDisplaySection: View {
    @ObservedObject private var hider = ProtectionIndicatorHider.shared
    @State private var showingRestoreConfirm = false
    @State private var showingClients = false

    private var hiddenClientsCount: Int {
        hider.detectedClients.filter(\.isLiveActivityHidden).count
    }

    private var allClientsHidden: Bool {
        !hider.detectedClients.isEmpty && hiddenClientsCount == hider.detectedClients.count
    }

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(tr("菜单栏权限指示器"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ForestPalette.ink)
                Text(tr("隐藏 macOS 27.3+ 菜单栏实时活动指示器与蓝点"))
                    .font(.system(size: 11))
                    .foregroundStyle(ForestPalette.secondaryInk)
            }

            VStack(alignment: .leading, spacing: 14) {
                headerRow

                if !hider.isSupportedOS {
                    Text(tr("此功能仅适用于 macOS 27.3 及以上版本，用于隐藏系统与软件保护覆盖的实时活动和菜单栏蓝色权限图标。"))
                        .font(.system(size: 11))
                        .foregroundStyle(ForestPalette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Divider().overlay(ForestPalette.border)

                    SymmetricalCardGridLayout(columnCounts: [2, 1], minColumnWidth: 300, spacing: 12) {
                        toggleCard(
                            title: tr("隐藏菜单栏的实时活动指示器"),
                            detail: tr("更新控制中心允许列表以隐藏 AXVisualSupportAgent 图标，无需关闭 SIP，登录与唤醒后自动校验。"),
                            isOn: Binding(
                                get: { hider.hideMenuBarIcon },
                                set: { hider.setHideMenuBarIcon($0) }
                            ),
                            disabled: !hider.hasFullDiskAccess || hider.isRestoring,
                            dimmed: !hider.hasFullDiskAccess
                        )

                        toggleCard(
                            title: tr("隐藏蓝点"),
                            detail: tr("隐藏系统与软件保护覆盖的实时活动提示，并通过系统日志监听自动处理新启动的应用。"),
                            isOn: Binding(
                                get: { hider.hideLiveActivities },
                                set: { hider.setHideLiveActivities($0) }
                            ),
                            disabled: !hider.isPrivateAPIAvailable || !hider.hasFullDiskAccess || hider.isUpdatingLiveActivities || hider.isRestoring,
                            dimmed: !hider.isPrivateAPIAvailable || !hider.hasFullDiskAccess
                        )
                    }

                    permissionsSection

                    if !hider.detectedClients.isEmpty {
                        detectedClientsDisclosure
                    } else if hider.hasFullDiskAccess && hider.isPrivateAPIAvailable {
                        Text(tr("暂未检测到使用系统保护覆盖权限的应用。"))
                            .font(.system(size: 11))
                            .foregroundStyle(ForestPalette.secondaryInk)
                    }

                    if let error = hider.statusError {
                        Text(error)
                            .font(.system(size: 11))
                            .foregroundStyle(ForestPalette.clay)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let restoreMessage = hider.restoreMessage {
                        Text(restoreMessage)
                            .font(.system(size: 11))
                            .foregroundStyle(ForestPalette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ForestPalette.card, in: cardShape)
            .overlay(cardShape.strokeBorder(ForestPalette.border, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.03), radius: 5, x: 0, y: 2)
        }
        .onAppear { hider.refreshStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hider.refreshStatus()
        }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            hider.refreshStatus()
        }
        .confirmationDialog(
            tr("恢复实时活动与菜单栏默认设置？"),
            isPresented: $showingRestoreConfirm,
            titleVisibility: .visible
        ) {
            Button(tr("恢复默认设置"), role: .destructive) {
                hider.restoreAllDefaults()
            }
            Button(tr("取消"), role: .cancel) {}
        } message: {
            Text(tr("将关闭两项隐藏开关，并把修改前备份的系统实时活动和控制中心菜单栏设置恢复原样。"))
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 14) {
            ProtectionIndicatorBadge(size: 42, isWhite: hider.hideLiveActivities)

            VStack(alignment: .leading, spacing: 6) {
                Text(tr("权限蓝点与实时活动（macOS 27.3+）"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ForestPalette.ink)
                if hider.isSupportedOS {
                    HStack(spacing: 14) {
                        statusPill(icon: iconStatusSymbol, color: iconStatusColor, text: iconStatusText)
                        statusPill(icon: liveActivityStatusSymbol, color: liveActivityStatusColor, text: liveActivityStatusText)
                    }
                }
            }

            Spacer(minLength: 10)

            if hider.isSupportedOS {
                HStack(spacing: 8) {
                    if hider.hideMenuBarIcon || hider.hideLiveActivities {
                        Button(tr("立即重新应用")) {
                            hider.reapplyNow()
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(!hider.hasFullDiskAccess || hider.isRestoring)
                    }
                    Button(tr("刷新状态")) {
                        hider.refreshStatus()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(hider.isRestoring)
                    if hider.hasSavedBackups || hider.hideMenuBarIcon || hider.hideLiveActivities {
                        Button(tr("恢复默认设置")) {
                            showingRestoreConfirm = true
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(hider.isRestoring)
                    }
                }
            }
        }
    }

    private func toggleCard(
        title: String,
        detail: String,
        isOn: Binding<Bool>,
        disabled: Bool,
        dimmed: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ForestPalette.ink)
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .accessibilityLabel(title)
                .disabled(disabled)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            isOn.wrappedValue ? ForestPalette.forest.opacity(0.05) : ForestPalette.forest.opacity(0.025),
            in: shape
        )
        .overlay(
            shape.strokeBorder(
                isOn.wrappedValue ? ProtectionIndicatorGlyph.indicatorBlue.opacity(0.28) : ForestPalette.border,
                lineWidth: 1
            )
        )
        .opacity(dimmed ? 0.5 : 1)
    }

    @ViewBuilder
    private var permissionsSection: some View {
        if !hider.hasFullDiskAccess {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(ForestPalette.clay)
                Text(tr("需要先授予「完全磁盘访问」权限，才能读写控制中心允许列表与实时活动配置。"))
                    .font(.system(size: 11))
                    .foregroundStyle(ForestPalette.clay)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(tr("打开设置")) {
                    openPrivacySettings("Privacy_AllFiles")
                }
                .buttonStyle(SecondaryButtonStyle())
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(ForestPalette.clay.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }

        if !hider.isAccessibilityTrusted {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(ForestPalette.secondaryInk)
                Text(tr("推荐授予「辅助功能」权限，以便自动检测并在图标重新出现时即时移除。"))
                    .font(.system(size: 11))
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(tr("打开设置")) {
                    openAccessibilitySettings()
                }
                .buttonStyle(SecondaryButtonStyle())
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(ForestPalette.forest.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private var detectedClientsDisclosure: some View {
        DisclosureGroup(isExpanded: $showingClients) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(hider.detectedClients) { client in
                    HStack(spacing: 8) {
                        DetectedClientIcon(identifier: client.id)
                        Text(client.displayName)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ForestPalette.ink)
                        Text(client.id)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(ForestPalette.secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text(client.isLiveActivityHidden ? tr("已隐藏") : tr("显示中"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(client.isLiveActivityHidden ? ForestPalette.forest : ForestPalette.secondaryInk)
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(.top, 6)
        } label: {
            HStack(spacing: 8) {
                Text(tr("已检测到的高权限应用"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ForestPalette.ink)
                Text("\(hiddenClientsCount) / \(hider.detectedClients.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .monospacedDigit()
            }
        }
    }

    private func statusPill(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(ForestPalette.secondaryInk)
        }
    }

    private var iconStatusSymbol: String {
        if !hider.hasFullDiskAccess { return "exclamationmark.triangle.fill" }
        if !hider.hideMenuBarIcon { return "circle.dashed" }
        if hider.iconCurrentlyVisible == true || !hider.isControlCenterApplied { return "clock.fill" }
        return "checkmark.circle.fill"
    }

    private var iconStatusColor: Color {
        if !hider.hasFullDiskAccess { return ForestPalette.clay }
        if !hider.hideMenuBarIcon { return ForestPalette.secondaryInk }
        if hider.iconCurrentlyVisible == true || !hider.isControlCenterApplied { return ForestPalette.ember }
        return ForestPalette.forest
    }

    private var iconStatusText: String {
        if !hider.hasFullDiskAccess {
            return tr("菜单栏指示器：需要「完全磁盘访问」权限")
        }
        if !hider.hideMenuBarIcon {
            return tr("菜单栏指示器：未启用隐藏")
        }
        if hider.iconCurrentlyVisible == true {
            return tr("菜单栏指示器：仍可见，正在尝试移除…")
        }
        if !hider.isControlCenterApplied {
            return tr("菜单栏指示器：正在应用控制中心设置…")
        }
        if hider.iconCurrentlyVisible == nil {
            return tr("菜单栏指示器：规则已应用（授予辅助功能可自动校验）")
        }
        return tr("菜单栏指示器：已隐藏")
    }

    private var liveActivityStatusSymbol: String {
        if !hider.isPrivateAPIAvailable { return "exclamationmark.triangle.fill" }
        if hider.detectedClients.isEmpty { return "checkmark.circle" }
        return allClientsHidden ? "checkmark.circle.fill" : "clock.fill"
    }

    private var liveActivityStatusColor: Color {
        if !hider.isPrivateAPIAvailable { return ForestPalette.clay }
        if hider.detectedClients.isEmpty { return ForestPalette.secondaryInk }
        return allClientsHidden ? ForestPalette.forest : ForestPalette.ember
    }

    private var liveActivityStatusText: String {
        if !hider.isPrivateAPIAvailable {
            return tr("实时活动：当前系统不支持此接口")
        }
        if hider.detectedClients.isEmpty {
            return tr("实时活动：暂未检测到高权限应用")
        }
        if allClientsHidden {
            return String(format: tr("实时活动：已隐藏全部 %d 个应用"), hider.detectedClients.count)
        }
        return String(format: tr("实时活动：已隐藏 %d / %d 个应用"), hiddenClientsCount, hider.detectedClients.count)
    }

    private func openPrivacySettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func openAccessibilitySettings() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openPrivacySettings("Privacy_Accessibility")
        hider.refreshStatus()
    }
}

private struct DetectedClientIcon: View {
    let identifier: String
    @State private var icon: NSImage?

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "app.dashed").foregroundStyle(ForestPalette.secondaryInk)
            }
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
        .task(id: identifier) {
            let workspace = NSWorkspace.shared
            if identifier.hasPrefix("/") {
                icon = workspace.icon(forFile: identifier)
            } else if let app = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first,
                      let image = app.icon {
                icon = image
            } else {
                icon = workspace.urlForApplication(withBundleIdentifier: identifier)
                    .map { workspace.icon(forFile: $0.path) }
            }
        }
    }
}
