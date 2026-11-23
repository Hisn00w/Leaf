import SwiftUI

struct SoftwarePage: View {
    @EnvironmentObject private var model: LeafModel
    @State private var tab = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("应用管理")).font(.system(size: 24, weight: .semibold)).foregroundStyle(ForestPalette.ink)
                    Text(tr("整理应用，留意每一处占用。"))
                        .font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk)
                }
                Spacer()
                LeafSegments(selection: $tab, choices: [LeafChoice(id: 0, title: tr("卸载")), LeafChoice(id: 1, title: tr("更新")), LeafChoice(id: 2, title: tr("启动项"))]).frame(width: 280)
            }
            switch tab {
            case 0:
                InstalledApplicationsView(onRecord: model.recordActivity, onInventory: model.adoptApplicationInventory)
            case 1:
                updatePage
            default:
                StartupItemsView { title, detail, succeeded in
                    model.recordActivity(ActivityRecord(kind: .optimization, title: title, detail: detail, itemCount: succeeded ? 1 : 0, bytes: 0, succeeded: succeeded))
                }.padding(20).leafPanel()
            }
        }
    }
    private var updatePage: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(ForestPalette.forest)
                Text(tr("按来源检查更新，安装前再次确认。"))
                    .font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk)
                Spacer()
                Button { Task { await model.loadApplications() } } label: {
                    Label(tr("读取已安装应用"), systemImage: "arrow.clockwise")
                }.buttonStyle(SecondaryButtonStyle()).disabled(model.isScanning)
                if model.isScanning { ProgressView().controlSize(.small) }
            }
            if let message = model.appOperationMessage { Text(message).font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk) }
            ApplicationUpdatesView(apps: model.appRecords).padding(20).leafPanel()
            HomebrewUpdatesView { title, detail, succeeded in
                model.recordActivity(ActivityRecord(kind: .optimization, title: title, detail: detail, itemCount: succeeded ? 1 : 0, bytes: 0, succeeded: succeeded))
            }.padding(20).leafPanel()
        }
    }
}

extension View {
    func leafPanel() -> some View {
        background(ForestPalette.card.opacity(0.76), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(ForestPalette.border, lineWidth: 1))
    }
}

struct SoftwareEmptyState: View {
    let title: String
    let detail: String
    var symbol = "square.stack.3d.up"
    var body: some View {
        VStack(spacing: 13) {
            Image(systemName: symbol).font(.system(size: 28, weight: .light)).foregroundStyle(ForestPalette.moss).accessibilityHidden(true)
            Text(title).font(.system(size: 16, weight: .medium)).foregroundStyle(ForestPalette.ink)
            Text(detail).font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk).multilineTextAlignment(.center).frame(maxWidth: 410)
        }.frame(maxWidth: .infinity).frame(minHeight: 230).padding(20)
    }
}
