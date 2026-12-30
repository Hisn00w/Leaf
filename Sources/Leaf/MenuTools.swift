import SwiftUI

/// Quick tools shown in the four-column row at the bottom of the menu panel.
/// Each column can be reassigned in Settings → Menu Bar; assignments stay
/// unique by swapping when a tool already occupies another column.
enum MenuTool: String, CaseIterable, Identifiable {
    case awake
    case screenCleaning
    case pixelRefresh
    case colorInspection
    case eject
    case clamshell
    case appearance

    static let storageKey = "menu.tools"
    static let columnCount = 4
    static let defaultSlots: [MenuTool] = [.awake, .screenCleaning, .pixelRefresh, .eject]
    static let defaultRaw = "awake,screenCleaning,pixelRefresh,eject"

    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .awake: tr("常亮")
        case .screenCleaning: tr("屏幕清洁")
        case .pixelRefresh: tr("屏幕刷新")
        case .colorInspection: tr("颜色检查")
        case .eject: tr("推出")
        case .clamshell: tr("合盖常亮")
        case .appearance: tr("外观")
        }
    }

    static func slots(from raw: String) -> [MenuTool] {
        var result: [MenuTool] = []
        for id in raw.split(separator: ",") {
            guard let tool = MenuTool(rawValue: String(id)), !result.contains(tool) else { continue }
            result.append(tool)
            if result.count == columnCount { break }
        }
        for tool in defaultSlots where result.count < columnCount && !result.contains(tool) {
            result.append(tool)
        }
        for tool in MenuTool.allCases where result.count < columnCount && !result.contains(tool) {
            result.append(tool)
        }
        return Array(result.prefix(columnCount))
    }

    static func encode(_ slots: [MenuTool]) -> String {
        slots.prefix(columnCount).map(\.rawValue).joined(separator: ",")
    }

    /// Assigns a tool to a column, swapping with the column that already holds it.
    static func assigning(_ tool: MenuTool, to column: Int, in slots: [MenuTool]) -> [MenuTool] {
        var result = slots
        guard result.indices.contains(column) else { return result }
        if let existing = result.firstIndex(of: tool), existing != column {
            result.swapAt(existing, column)
        } else {
            result[column] = tool
        }
        return result
    }
}

struct MenuToolsSettingsSection: View {
    @AppStorage(MenuTool.storageKey) private var raw = MenuTool.defaultRaw

    var body: some View {
        Section(tr("快捷工具")) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(0..<MenuTool.columnCount, id: \.self) { column in
                    VStack(spacing: 6) {
                        Text(String(format: tr("第 %d 列"), column + 1))
                            .leafFont(.caption)
                            .foregroundStyle(ForestPalette.secondaryInk)
                        Menu {
                            ForEach(MenuTool.allCases) { tool in
                                Button {
                                    assign(tool, to: column)
                                } label: {
                                    if MenuTool.slots(from: raw)[column] == tool {
                                        Label(tool.title, systemImage: "checkmark")
                                    } else {
                                        Text(tool.title)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(MenuTool.slots(from: raw)[column].title)
                                    .leafFont(.callout)
                                    .foregroundStyle(ForestPalette.ink)
                                Image(systemName: "chevron.up.chevron.down")
                                    .leafFont(.caption, weight: .semibold)
                                    .foregroundStyle(ForestPalette.secondaryInk)
                            }
                            .contentShape(Rectangle())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel(tr("快捷工具") + " \(column + 1)")
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func assign(_ tool: MenuTool, to column: Int) {
        let current = MenuTool.slots(from: raw)
        raw = MenuTool.encode(MenuTool.assigning(tool, to: column, in: current))
    }
}

struct MenuAwakePopover: View {
    @ObservedObject var awake: KeepAwakeController
    @AppStorage("leaf.awakeMode") private var awakeMode = AwakeMode.display.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(tr("常亮模式"), selection: $awakeMode) {
                ForEach(AwakeMode.allCases) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(tr("常亮模式"))
            VStack(alignment: .leading, spacing: 2) {
                ForEach([15, 30, 60, 120], id: \.self) { minutes in
                    Button(String(format: tr("%d 分钟"), minutes)) {
                        awake.start(duration: Double(minutes * 60), mode: AwakeMode(rawValue: awakeMode) ?? .display)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }
                Button(tr("一直保持")) {
                    awake.start(duration: nil, mode: AwakeMode(rawValue: awakeMode) ?? .display)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
                if awake.isActive {
                    Button(tr("停止常亮")) { awake.stop() }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                }
            }
        }
        .leafFont(.callout)
        .foregroundStyle(ForestPalette.ink)
        .padding(10)
        .frame(width: 176)
    }
}

struct MenuAppearancePopover: View {
    @ObservedObject private var coreBrightness = LeafCoreBrightnessService.shared

    private var hasAnyToggle: Bool {
        coreBrightness.darkModeAvailable || coreBrightness.trueToneAvailable || coreBrightness.nightShiftAvailable
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if coreBrightness.darkModeAvailable {
                appearanceToggle(tr("深色模式"), systemImage: "circle.lefthalf.filled", isOn: Binding(
                    get: { coreBrightness.darkModeEnabled },
                    set: { coreBrightness.setDarkMode($0) }
                ))
            }
            if coreBrightness.trueToneAvailable {
                appearanceToggle(tr("原彩"), systemImage: "sun.haze.fill", isOn: Binding(
                    get: { coreBrightness.trueToneEnabled },
                    set: { coreBrightness.setTrueTone($0) }
                ))
            }
            if coreBrightness.nightShiftAvailable {
                appearanceToggle(tr("夜览"), systemImage: "moon.stars.fill", isOn: Binding(
                    get: { coreBrightness.nightShiftEnabled },
                    set: { coreBrightness.setNightShift($0) }
                ))
            }
            if !hasAnyToggle {
                Text(tr("当前设备不支持这些显示开关。"))
                    .leafFont(.footnote)
                    .foregroundStyle(ForestPalette.secondaryInk)
            }
        }
        .foregroundStyle(ForestPalette.ink)
        .padding(10)
        .frame(width: 190)
        .onAppear { coreBrightness.refresh() }
    }

    private func appearanceToggle(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Label(title, systemImage: systemImage)
                .leafFont(.footnote, weight: .medium)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }
}
