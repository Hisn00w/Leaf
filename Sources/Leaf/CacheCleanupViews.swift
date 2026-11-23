import AppKit
import SwiftUI

@MainActor
func localizedCacheScanIssue(_ issue: String) -> String {
    let reasons = [
        "unreadable-or-entry-limit": tr("目录读取不完整或超过扫描上限"),
        "not-directory-or-symbolic-link": tr("路径不是普通目录，已保留"),
        "directory-unreadable": tr("目录无法读取"),
        "browser-profile-not-supported": tr("浏览器配置目录结构未确认，已保留"),
        "extension-registration-unreadable-preserve-root": tr("扩展登记清单无法读取，保留整个扩展目录"),
        "extension-registration-missing-preserve-root": tr("未找到扩展登记清单，保留整个扩展目录"),
        "extension-manifest-or-layout-unknown-preserve-root": tr("扩展信息或版本结构无法确认，保留整个扩展目录")
    ]
    for (code, reason) in reasons where issue.hasSuffix(": " + code) {
        return String(issue.dropLast(code.count)) + reason
    }
    return tr(issue)
}

struct CacheApplicationReview: View {
    @EnvironmentObject private var model: LeafModel
    @State private var showQuitConfirmation = false
    @State private var expanded = false

    private var applications: [RunningCacheApplication] {
        model.pendingCacheCleanup.isEmpty ? model.runningCacheApplications : model.cacheApplicationsToQuit
    }

    var body: some View {
        if !applications.isEmpty || model.isQuittingCacheApplications || !model.pendingCacheCleanup.isEmpty {
            DisclosureGroup(isExpanded: Binding(
                get: { expanded || model.isQuittingCacheApplications || !model.pendingCacheCleanup.isEmpty },
                set: { expanded = $0 }
            )) {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("无需退出所有应用；使用中的缓存会跳过，其他项目可以正常清理。"))
                    .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
                if applications.isEmpty {
                    Text(tr("相关命令行工具仍占用，或状态无法确认。请关闭相关任务后重新扫描。"))
                        .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
                }
                if applications.contains(where: { !$0.canRequestQuit }) {
                    Text(tr("系统应用与辅助进程不会自动退出；仍占用的项目将保留。"))
                        .font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk)
                }
                HStack(spacing: 10) {
                    if model.isQuittingCacheApplications {
                        ProgressView().controlSize(.small)
                        Text(tr("正在等待应用退出…")).font(.system(size: 11))
                        Spacer()
                        Button(tr("停止等待")) { model.cancelPendingCacheCleanup() }.buttonStyle(SecondaryButtonStyle())
                    } else {
                        Button(model.pendingCacheCleanup.isEmpty ? tr("可选：退出相关应用后审阅更多缓存") : tr("退出并继续清理")) {
                            if model.pendingCacheCleanup.isEmpty { model.requestCacheApplicationReview() }
                            showQuitConfirmation = true
                        }.buttonStyle(SecondaryButtonStyle()).disabled(!applications.contains(where: \.canRequestQuit) || model.isCleaningCaches)
                        if !model.pendingCacheCleanup.isEmpty {
                            Button(tr("跳过占用项并继续")) { Task { await model.skipOccupiedCachesAndContinue() } }
                                .buttonStyle(SecondaryButtonStyle())
                            Spacer()
                            Button(tr("取消此次清理")) { model.cancelPendingCacheCleanup() }.buttonStyle(.plain)
                        }
                        if model.pendingCacheCleanup.isEmpty {
                            Spacer()
                            Button(tr("刷新占用状态")) { model.refreshCacheApplicationState() }
                                .buttonStyle(.plain).font(.system(size: 11))
                                .disabled(model.isCleaningCaches)
                        }
                    }
                }
            }.padding(.top, 8)
            } label: {
                HStack(spacing: 10) {
                    Label(tr("使用中的缓存已跳过"), systemImage: "shield.lefthalf.filled").font(.system(size: 12, weight: .medium))
                    Text(tr("不影响清理其他项目"))
                        .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
                }
            }
            .padding(13).background(ForestPalette.card, in: RoundedRectangle(cornerRadius: 13))
            .confirmationDialog(tr("正常退出这些应用？"), isPresented: $showQuitConfirmation, titleVisibility: .visible) {
                Button(tr("退出应用")) { Task { await model.quitCacheApplicationsAndContinue() } }
                Button(tr("取消"), role: .cancel) { }
            } message: {
                Text(model.cacheApplicationsToQuit.filter(\.canRequestQuit).map(\.name).joined(separator: "\n") + "\n\n" + tr("请先保存工作。应用可能显示保存提示；15 秒后仍未退出会停止等待，不会强制退出。继续清理前会重新核对占用和文件变化。"))
            }
        }
    }
}

struct CacheCleanupSummaryCard: View {
    static let scrollAnchor = "cache-cleanup-summary"
    let summary: CacheCleanupSummary
    let rescan: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: summary.movedCount > 0 ? "checkmark.circle.fill" : "info.circle.fill")
                .font(.system(size: 28)).foregroundStyle(summary.movedCount > 0 ? ForestPalette.forest : ForestPalette.clay)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(summary.wasCancelled ? tr("清理已停止") : summary.untouchedCount > 0 ? tr("清理部分完成") : tr("清理完成"))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(ForestPalette.secondaryInk)
                Text(String(format: tr("已整理 %@ 缓存"), formattedBytes(summary.movedBytes)))
                    .font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                    .accessibilityAddTraits(.isHeader)
                Text(String(format: tr("已移入废纸篓 %d 项 · 未处理 %d 项"), summary.movedCount, summary.untouchedCount))
                    .font(.system(size: 12))
                Text(tr("可从废纸篓恢复；清空废纸篓后才会释放磁盘空间。"))
                    .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 10) {
                Button(tr("重新扫描"), action: rescan).buttonStyle(SecondaryButtonStyle())
                Button(tr("打开废纸篓")) {
                    NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash"))
                }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(ForestPalette.forest)
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).leafPanel()
    }
}

struct CacheCleanupResultList: View {
    @EnvironmentObject private var model: LeafModel
    var body: some View {
        DisclosureGroup(tr("上次清理的逐项结果")) {
            LazyVStack(alignment: .leading, spacing: 9) {
                ForEach(model.cacheCleanupResults) { result in
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: result.outcome == .moved ? "checkmark.circle" : "info.circle")
                            .foregroundStyle(result.outcome == .moved ? ForestPalette.forest : ForestPalette.clay)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.url.path).font(.system(size: 9, design: .monospaced)).textSelection(.enabled)
                            Text(label(result)).font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk)
                        }
                        Spacer()
                        if result.bytes > 0 { Text(formattedBytes(result.bytes)).font(.system(size: 10, design: .monospaced)) }
                    }
                }
            }.padding(.top, 8)
        }.padding(13).background(ForestPalette.card, in: RoundedRectangle(cornerRadius: 13))
    }

    private func label(_ result: CacheCleanupItemResult) -> String {
        switch result.outcome {
        case .moved: tr("已移入废纸篓")
        case .changed: tr("已变化，请重新审阅")
        case .active: tr("文件正在使用，暂不清理")
        case .cancelled: tr("已取消")
        case .excluded: tr("已排除")
        case .failed: result.error ?? tr("失败")
        }
    }
}
