import AppKit
import ServiceManagement
import SwiftUI

private enum LeafSettingsCategory: String, CaseIterable, Identifiable {
    case general, menuBar, tools, privacy, about
    var id: String { rawValue }
    @MainActor var title: String {
        switch self {
        case .general: tr("通用")
        case .menuBar: tr("菜单栏")
        case .tools: tr("工具偏好")
        case .privacy: tr("权限与数据")
        case .about: tr("关于 Leaf")
        }
    }
    var symbol: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .menuBar: "menubar.rectangle"
        case .tools: "wrench.and.screwdriver"
        case .privacy: "hand.raised"
        case .about: "leaf"
        }
    }
    @MainActor var detail: String {
        switch self {
        case .general: tr("让 Leaf 适合你的使用习惯。")
        case .menuBar: tr("在菜单栏保留需要的信息。")
        case .tools: tr("设置常亮与屏幕清洁工具。")
        case .privacy: tr("了解访问范围，管理清理排除项。")
        case .about: tr("一片叶子，照料这台 Mac。")
        }
    }
}

struct SettingsPage: View {
    @ObservedObject private var language = LanguageStore.shared
    @StateObject private var preferences = ApplicationPreferencesController()
    @ObservedObject private var updater = LeafUpdater.shared
    @State private var category: LeafSettingsCategory = .general
    @AppStorage("showAISection") private var showAISection = true
    @AppStorage("leaf.menuBarOnly") private var menuBarOnly = false
    @AppStorage("showMenuBarItem") private var showMenuBarItem = true
    @AppStorage("showMenuBarMetrics") private var showMenuBarMetrics = true
    @AppStorage("leaf.appearance") private var appearanceRaw = AppAppearanceMode.defaultMode.rawValue
    @AppStorage(AppAppearanceMode.autoDarkStorageKey) private var autoDarkRaw = AppAppearanceMode.graphite.rawValue
    @AppStorage("menu.showProcessor") private var showMenuProcessor = true
    @AppStorage("menu.showMemory") private var showMenuMemory = true
    @AppStorage("menu.showDisk") private var showMenuDisk = true
    @AppStorage("menu.showNetwork") private var showMenuNetwork = true
    @AppStorage("menu.showBattery") private var showMenuBattery = true
    @AppStorage("menu.showAccessoryBattery") private var showMenuAccessoryBattery = true
    @AppStorage("menu.showDisplay") private var showMenuDisplay = true
    @AppStorage("menu.showFan") private var showMenuFan = true
    @AppStorage("menu.showProcesses") private var showMenuProcesses = true
    @AppStorage("leaf.awakeMode") private var awakeMode = AwakeMode.display.rawValue
    @AppStorage("leaf.cleanScreenSeconds") private var cleaningSeconds = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(tr("设置")).leafFont(.pageTitle, weight: .semibold)
            HStack(alignment: .top, spacing: 32) {
                sidebar
                VStack(alignment: .leading, spacing: 7) {
                    Text(category.title).leafFont(.heading, weight: .medium)
                    Text(category.detail).leafFont(.callout).foregroundStyle(ForestPalette.secondaryInk)
                    Form {
                        switch category {
                        case .general: generalSettings
                        case .menuBar: menuSettings
                        case .tools: toolSettings
                        case .privacy: privacySettings
                        case .about: aboutSettings
                        }
                    }
                    .formStyle(.grouped).scrollContentBackground(.hidden)
                    .frame(minHeight: 390, idealHeight: 450, maxHeight: 500)
                    .padding(.horizontal, -20)
                }.frame(maxWidth: 740, alignment: .leading)
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(ForestPalette.ink)
        .onAppear { preferences.refreshPermissions() }
        .onChange(of: showMenuBarItem) { _, visible in
            StatusBarItemController.shared.setVisible(visible)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in preferences.refreshPermissions() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            if category == .privacy { preferences.refreshAccessibility() }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(LeafSettingsCategory.allCases) { item in
                Button { category = item } label: {
                    Label(item.title, systemImage: item.symbol)
                        .leafFont(.body, weight: category == item ? .medium : .regular)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 13).padding(.vertical, 12)
                        .background {
                            if category == item {
                                if #available(macOS 26.0, *) {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color.primary.opacity(0.12))
                                } else {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(ForestPalette.card)
                                }
                            }
                        }
                        .overlay {
                            if category == item {
                                if #available(macOS 26.0, *) {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                                } else {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(ForestPalette.border, lineWidth: 1)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(category == item ? [.isSelected] : [])
            }
        }
        .padding(6)
        .frame(width: 170)
        .modifier(SettingsSidebarSurface())
    }

    private var generalSettings: some View {
        Group {
            Section {
                Picker(selection: $language.preference) {
                    Text(language.text(.languageSystem)).tag(AppLanguage.system)
                    Text(language.text(.languageSimplified)).tag(AppLanguage.simplified)
                    Text(language.text(.languageEnglish)).tag(AppLanguage.english)
                    Text(language.text(.languageGerman)).tag(AppLanguage.german)
                    Text(language.text(.languageFrench)).tag(AppLanguage.french)
                    Text(language.text(.languageJapanese)).tag(AppLanguage.japanese)
                    Text(language.text(.languageKorean)).tag(AppLanguage.korean)
                } label: { rowLabel(tr("应用语言"), tr("跟随系统，或从列表中选择语言")) }
                    .pickerStyle(.menu).accessibilityLabel(tr("应用语言"))
                Picker(tr("外观"), selection: $appearanceRaw) {
                    Text(tr("跟随系统")).tag(AppAppearanceMode.system.rawValue)
                    Text(tr("林间晨曦")).tag(AppAppearanceMode.light.rawValue)
                    Text(tr("月夜松林")).tag(AppAppearanceMode.graphite.rawValue)
                    Text(tr("绿野仙踪")).tag(AppAppearanceMode.dark.rawValue)
                }
                .pickerStyle(.segmented)
                .accessibilityLabel(tr("应用外观"))
                if appearanceRaw == AppAppearanceMode.system.rawValue {
                    Picker(tr("深色时"), selection: $autoDarkRaw) {
                        Text(tr("月夜松林")).tag(AppAppearanceMode.graphite.rawValue)
                        Text(tr("绿野仙踪")).tag(AppAppearanceMode.dark.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(tr("深色时"))
                }
                Toggle(isOn: Binding(get: { preferences.loginStatus == .enabled }, set: preferences.setLoginEnabled)) {
                    rowLabel(tr("登录时打开 Leaf"), tr("在登录 Mac 后自动启动。"))
                }.toggleStyle(.switch).controlSize(.small).accessibilityLabel(tr("登录时打开 Leaf"))
                if preferences.loginStatus == .requiresApproval {
                    Button(tr("在系统设置中批准")) { SMAppService.openSystemSettingsLoginItems() }
                }
                if let message = preferences.loginMessage { Text(message).leafFont(.footnote).foregroundStyle(ForestPalette.clay).textSelection(.enabled) }
            }
            Section {
                menuBarOnlyToggle
                menuBarVisibilityToggle
                Toggle(isOn: $showAISection) {
                    rowLabel(tr("显示 AI 清理入口"), tr("在清理页显示 AI 工具维护。"))
                }.toggleStyle(.switch).controlSize(.small).accessibilityLabel(tr("显示 AI 清理入口"))
            }
        }
    }

    private var menuBarOnlyToggle: some View {
        Toggle(isOn: Binding(get: { menuBarOnly }, set: { enabled in
            menuBarOnly = enabled
            MenuBarOnlyController.shared.apply(enabled)
        })) {
            rowLabel(tr("仅菜单栏运行"), tr("隐藏 Dock 图标和主窗口；可从菜单栏面板打开主窗口。"))
        }
        .toggleStyle(.switch).controlSize(.small)
        .accessibilityLabel(tr("仅菜单栏运行"))
    }

    private var menuBarVisibilityToggle: some View {
        Toggle(isOn: $showMenuBarItem) {
            rowLabel(tr("显示 Leaf 叶子图标"), tr("在监控图标旁显示 Leaf 叶子图标；两者都关闭时仍会保留叶子图标入口。"))
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .accessibilityLabel(tr("显示 Leaf 叶子图标"))
    }

    private var menuSettings: some View {
        Group {
            Section {
                menuBarOnlyToggle
                menuBarVisibilityToggle
                Toggle(isOn: $showMenuBarMetrics) {
                    rowLabel(tr("菜单栏显示实时指标"), tr("允许从菜单栏快速查看 CPU、内存、磁盘和网络"))
                }.toggleStyle(.switch).controlSize(.small).accessibilityLabel(tr("菜单栏显示实时指标"))
            }
            StatusBarSettingsSection()
            MenuToolsSettingsSection()
            Section(tr("状态卡片内容")) {
                Text(tr("选择在菜单栏面板中显示的信息。"))
                    .leafFont(.footnote).foregroundStyle(ForestPalette.secondaryInk)
                Toggle(tr("处理器与显卡"), isOn: $showMenuProcessor)
                Toggle(tr("内存"), isOn: $showMenuMemory)
                Toggle(tr("磁盘空间"), isOn: $showMenuDisk)
                Toggle(tr("网络速度"), isOn: $showMenuNetwork)
                Toggle(tr("电池"), isOn: $showMenuBattery)
                Toggle(isOn: $showMenuAccessoryBattery) {
                    rowLabel(tr("外设电量"), tr("在菜单栏面板中以圆环显示外接鼠标与键盘的电量。"))
                }
                Toggle(tr("分辨率与 HiDPI 模式"), isOn: $showMenuDisplay)
                SettingsFanMenuToggle(isOn: $showMenuFan)
                Toggle(tr("高占用进程"), isOn: $showMenuProcesses)
            }
            .toggleStyle(.switch).controlSize(.small)
            .disabled(!showMenuBarMetrics)
        }
    }

    private var toolSettings: some View {
        Group {
            Section {
                Picker(selection: $awakeMode) {
                    ForEach(AwakeMode.allCases) { mode in Text(mode.title).tag(mode.rawValue) }
                } label: { rowLabel(tr("常亮模式"), tr("常亮会阻止闲置休眠。")) }.pickerStyle(.menu).accessibilityLabel(tr("常亮模式"))
                Picker(selection: $cleaningSeconds) {
                    ForEach([60, 120, 300], id: \.self) { Text(String(format: tr("%d 分钟"), $0 / 60)).tag($0) }
                    Text(tr("手动退出")).tag(0)
                } label: { rowLabel(tr("清洁屏幕时长"), tr("按 Esc 或等待计时结束即可退出。")) }.pickerStyle(.menu).accessibilityLabel(tr("清洁屏幕时长"))
            }
            SettingsFanTimerSection()
            Section(tr("常用工具")) { SystemToolControls() }
        }
    }

    private var privacySettings: some View {
        Group {
            Section(tr("系统权限")) {
                permissionRow(tr("辅助功能"), detail: tr("用于清洁屏幕时拦截输入。"), status: preferences.accessibilityAllowed ? tr("已授权") : tr("未授权"), pane: "Privacy_Accessibility")
                if !preferences.accessibilityAllowed {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tr("若系统开关已打开：更新开发版后，旧授权可能不再匹配。请在系统设置中移除旧 Leaf 条目，再添加当前应用；必要时退出并重新打开 Leaf。"))
                            .leafFont(.footnote).foregroundStyle(ForestPalette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button(tr("重新请求授权")) { preferences.requestAccessibility() }
                            Button(tr("显示当前应用")) { preferences.revealCurrentApplication() }
                            Button(tr("重新检查")) { preferences.refreshAccessibility() }
                        }.leafFont(.footnote)
                    }.padding(.vertical, 4)
                }
                permissionRow(tr("完全磁盘访问"), detail: tr("用于读取受保护目录。"), status: tr("由系统管理"), pane: "Privacy_AllFiles")
                Text(tr("磁盘访问范围由扫描结果反映；不会将部分可读误报为完全授权。"))
                    .leafFont(.footnote).foregroundStyle(ForestPalette.secondaryInk)
            }
            SettingsCleanExclusionSection()
        }
    }

    private var aboutSettings: some View {
        Group {
            Section {
                HStack(spacing: 18) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 64, height: 64).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Leaf").leafFont(.pageTitle, weight: .medium)
                        Text(tr("叶片主题的 Mac 维护工具。")).leafFont(.callout).foregroundStyle(ForestPalette.secondaryInk)
                        Text((Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0") + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1") + ")")
                            .leafFont(.footnote).foregroundStyle(ForestPalette.secondaryInk)
                    }
                }.padding(.vertical, 10)
            }
            Section {
                Toggle(tr("自动检查 Leaf 更新"), isOn: Binding(get: { updater.automatic }, set: updater.setAutomatic))
                HStack {
                    if let status = updater.status {
                        Text(tr(status)).foregroundStyle(ForestPalette.secondaryInk)
                    } else if updater.automatic {
                        Text(tr("每天检查一次，安装前询问。")).foregroundStyle(ForestPalette.secondaryInk)
                    }
                    Spacer()
                    Button(tr("检查 Leaf 更新…")) { updater.check() }.disabled(!updater.canCheck)
                }
            }.disabled(Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") == nil)
            SettingsDiagnosticsSection()
        }
    }

    private func rowLabel(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).leafFont(.body, weight: .medium)
            Text(detail).leafFont(.footnote).foregroundStyle(ForestPalette.secondaryInk).fixedSize(horizontal: false, vertical: true)
        }.padding(.vertical, 4)
    }
    private func permissionRow(_ title: String, detail: String, status: String, pane: String) -> some View {
        HStack(spacing: 15) {
            rowLabel(title, detail)
            Spacer()
            Text(status).leafFont(.footnote).foregroundStyle(ForestPalette.secondaryInk)
            Button(tr("打开设置")) { preferences.openSettings(pane) }
        }
    }
}

/// The settings sidebar is part of the functional layer: a floating glass
/// column on macOS 26+, with the palette card fallback on earlier systems.
private struct SettingsSidebarSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                .overlay(shape.strokeBorder(ForestPalette.border.opacity(0.5), lineWidth: 0.5))
        } else {
            content
                .background(ForestPalette.card.opacity(0.85), in: shape)
                .overlay(shape.strokeBorder(ForestPalette.border, lineWidth: 0.5))
        }
    }
}
