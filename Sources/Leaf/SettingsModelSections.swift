import SwiftUI

struct SettingsFanMenuToggle: View {
    @EnvironmentObject private var model: LeafModel
    @Binding var isOn: Bool

    var body: some View {
        if model.shouldShowFanControls {
            Toggle(tr("风扇控制"), isOn: $isOn)
        }
    }
}

struct SettingsFanTimerSection: View {
    @EnvironmentObject private var model: LeafModel

    var body: some View {
        if model.shouldShowFanControls {
            Section(tr("风扇定时")) {
                Text(tr("手动调速开始后，经过设定的分钟数就交还给系统。"))
                    .leafFont(.footnote)
                    .foregroundStyle(ForestPalette.secondaryInk)
                FanRestoreControl()
            }
        }
    }
}

struct SettingsCleanExclusionSection: View {
    @EnvironmentObject private var model: LeafModel

    var body: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("保护系统路径"))
                        .leafFont(.callout, weight: .medium)
                    Text(tr("系统保护规则始终生效。"))
                        .leafFont(.caption)
                        .foregroundStyle(ForestPalette.secondaryInk)
                }
                Spacer()
                Label(tr("已启用"), systemImage: "lock.shield")
                    .leafFont(.footnote)
                    .foregroundStyle(ForestPalette.forest)
            }
            DisclosureGroup {
                exclusions
            } label: {
                HStack {
                    Text(tr("清理排除项"))
                    Spacer()
                    Text("\(model.excludedCleanPaths.count + model.excludedCleanCategories.count)")
                        .foregroundStyle(ForestPalette.secondaryInk)
                        .monospacedDigit()
                }
            }
        }
    }

    private var exclusions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("移除排除规则后，重新扫描即可恢复显示。"))
                .leafFont(.footnote)
                .foregroundStyle(ForestPalette.secondaryInk)
            if model.excludedCleanPaths.isEmpty && model.excludedCleanCategories.isEmpty {
                Text(tr("暂无排除项，可在清理结果中右键添加。"))
                    .leafFont(.footnote)
                    .foregroundStyle(ForestPalette.secondaryInk)
            }
            ForEach(model.excludedCleanCategories.sorted(), id: \.self) { value in
                HStack {
                    Text(tr(value)).leafFont(.callout)
                    Spacer()
                    Button(tr("恢复扫描")) { model.restoreCleanExclusion(category: value) }
                }
            }
            ForEach(model.excludedCleanPaths.sorted(), id: \.self) { value in
                HStack {
                    Text(value).leafFont(.footnote, design: .monospaced).lineLimit(2).truncationMode(.middle)
                    Spacer()
                    Button(tr("恢复扫描")) { model.restoreCleanExclusion(path: value) }
                }
            }
        }
        .padding(.vertical, 10)
        .disabled(model.isCleaningCaches)
    }
}
struct SettingsDiagnosticsSection: View {
    @EnvironmentObject private var model: LeafModel
    @StateObject private var preferences = ApplicationPreferencesController()

    var body: some View {
        Section(tr("诊断")) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("本机诊断报告"))
                        .leafFont(.body, weight: .medium)
                    Text(tr("用于排查系统指标和功能状态。"))
                        .leafFont(.footnote)
                        .foregroundStyle(ForestPalette.secondaryInk)
                }
                .padding(.vertical, 4)
                Spacer()
                Button(tr("导出…")) { preferences.exportDiagnostics(model: model) }
                    .disabled(preferences.exporting)
            }
            Text(tr("报告只含系统版本、指标和功能状态，不含会话、文件清单或进程名称。"))
                .leafFont(.footnote)
                .foregroundStyle(ForestPalette.secondaryInk)
            if let message = preferences.exportMessage {
                Text(message)
                    .leafFont(.footnote)
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .textSelection(.enabled)
            }
        }
    }
}
