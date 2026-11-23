import AppKit
import SwiftUI

struct OptimizePage: View {
    @EnvironmentObject private var model: LeafModel
    @StateObject private var controller = MaintenanceTaskController()
    @AppStorage("leaf.optimize.selectedTaskKinds")
    private var selectedKindIDs = "quickLookGenerators,quickLookThumbnails,invalidPreferences,brokenCommandLinks,oldSavedWindowStates"
    @State private var details: Set<MaintenanceTaskKind> = []
    @State private var pendingTrash: MaintenanceCandidate?
    private var busy: Bool { controller.isBusy || controller.isBatchRunning }
    private var selected: Set<MaintenanceTaskKind> {
        Set(selectedKindIDs.split(separator: ",").compactMap { MaintenanceTaskKind(rawValue: String($0)) })
    }

    private func setSelected(_ kind: MaintenanceTaskKind, to isSelected: Bool) {
        var next = selected
        if isSelected { next.insert(kind) } else { next.remove(kind) }
        selectedKindIDs = next.map(\.rawValue).sorted().joined(separator: ",")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("系统优化")).font(.system(size: 24, weight: .semibold))
                    Text(tr("把日常维护理顺。")).font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk)
                }
            }
            overview
            taskGroup(tr("快速预览"), detail: tr("修复预览异常，重建可再生缓存。"), kinds: [.quickLookGenerators, .quickLookThumbnails])
            taskGroup(tr("用户环境"), detail: tr("先检查，发现的问题由你逐项决定。"), kinds: [.invalidPreferences, .brokenCommandLinks, .oldSavedWindowStates])
            Text(tr("其他数据库、网络与权限维护仍在接入中。"))
                .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
        }
        .foregroundStyle(ForestPalette.ink)
        .onDisappear { controller.cancel() }
        .confirmationDialog(tr("仅移走这一项？"), isPresented: Binding(get: { pendingTrash != nil }, set: { if !$0 { pendingTrash = nil } }), titleVisibility: .visible) {
            if let candidate = pendingTrash {
                Button(tr("移入废纸篓"), role: .destructive) { controller.trash(candidate, onResult: record); pendingTrash = nil }
            }
            Button(tr("取消"), role: .cancel) { pendingTrash = nil }
        } message: {
            if let candidate = pendingTrash {
                Text(candidate.url.path + "\n\n" + candidate.kind.trashExplanation)
            }
        }
    }

    private var overview: some View {
        HStack(spacing: 24) {
            OrganizingLeaves(states: controller.states, selected: selected)
                .frame(width: 200, height: 110).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text(busy ? tr("正在整理，让每片叶子归位。") : tr("选好项目，再开始。"))
                    .font(.system(size: 20, weight: .medium))
                Text(tr("诊断只读取信息；预览维护会重建服务或缓存。"))
                    .font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk)
                HStack(spacing: 14) {
                    if busy {
                        ProgressView().controlSize(.small)
                        if controller.isBatchRunning {
                            Text(String(format: tr("已处理 %d / %d 项"), controller.batchCompleted, controller.batchTotal))
                                .font(.system(size: 12)).monospacedDigit()
                        }
                        Button(tr("停止")) { controller.cancel() }.buttonStyle(SecondaryButtonStyle())
                    } else {
                        Button { controller.runBatch(selected, onResult: record) } label: {
                            Label(selected.isEmpty ? tr("运行所选") : String(format: tr("运行所选 · %d 项"), selected.count), systemImage: "leaf")
                        }.buttonStyle(PrimaryButtonStyle()).disabled(selected.isEmpty)
                        if !selected.isEmpty {
                            Button(tr("清除选择")) { selectedKindIDs = "" }.buttonStyle(.plain)
                                .font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk)
                        }
                    }
                }.padding(.top, 3)
            }
            Spacer(minLength: 0)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(ForestPalette.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(ForestPalette.border, lineWidth: 1))
    }

    private func taskGroup(_ title: String, detail: String, kinds: [MaintenanceTaskKind]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            }.padding(.horizontal, 3)
            VStack(spacing: 0) {
                ForEach(Array(kinds.enumerated()), id: \.element) { index, kind in
                    if index > 0 { Divider().padding(.leading, 54) }
                    task(kind)
                }
            }
            .background(ForestPalette.card.opacity(0.78), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(ForestPalette.border, lineWidth: 1))
        }
    }

    private func task(_ kind: MaintenanceTaskKind) -> some View {
        let state = controller.states[kind] ?? .idle
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 13) {
                Toggle(isOn: Binding(get: { selected.contains(kind) }, set: { setSelected(kind, to: $0) })) { EmptyView() }
                    .toggleStyle(.checkbox).labelsHidden().accessibilityLabel(kind.title).disabled(busy)
                VStack(alignment: .leading, spacing: 5) {
                    Text(kind.title).font(.system(size: 13, weight: .medium))
                    Text(kind.explanation).font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 16)
                stateLabel(state, diagnostic: kind.isDiagnostic, hasNotices: !(controller.notices[kind] ?? []).isEmpty)
            }
            if let candidates = controller.candidates[kind], !candidates.isEmpty {
                VStack(spacing: 8) {
                    ForEach(candidates) { candidate in
                        candidateRow(candidate)
                    }
                }.padding(.leading, 26)
            }
            if let notices = controller.notices[kind], !notices.isEmpty {
                DisclosureGroup(isExpanded: Binding(get: { details.contains(kind) }, set: { if $0 { details.insert(kind) } else { details.remove(kind) } })) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(notices, id: \.self) { Text($0).font(.system(size: 11, design: .monospaced)).textSelection(.enabled) }
                    }.foregroundStyle(ForestPalette.secondaryInk).padding(.vertical, 8)
                } label: { Text(tr("查看详细结果")).font(.system(size: 11)) }
                .padding(.leading, 26)
            }
            if case .failed(let message) = state {
                Label(message, systemImage: "exclamationmark.circle").font(.system(size: 11)).foregroundStyle(ForestPalette.clay).padding(.leading, 26)
            }
        }.padding(17)
    }

    private func candidateRow(_ candidate: MaintenanceCandidate) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(candidate.url.path).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                if candidate.kind == .brokenCommandLinks { Text("→ " + candidate.reason).font(.system(size: 10)).foregroundStyle(ForestPalette.secondaryInk) }
                if let review = candidate.savedWindowState {
                    Text(candidate.reason + " · " + formattedBytes(review.size) + " · " + review.latestModification.formatted(date: .abbreviated, time: .omitted))
                        .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
                }
                if let message = controller.itemMessages[candidate.url] { Text(message).font(.system(size: 11)).foregroundStyle(ForestPalette.clay) }
            }
            Spacer()
            Button { NSWorkspace.shared.activateFileViewerSelecting([candidate.url]) } label: { Image(systemName: "arrow.up.forward.app").frame(width: 28, height: 28) }
                .buttonStyle(.plain).accessibilityLabel(tr("在访达中显示") + " " + candidate.url.lastPathComponent)
            Button(tr("移入废纸篓…"), role: .destructive) { pendingTrash = candidate }.disabled(busy).font(.system(size: 11))
        }.padding(12).background(ForestPalette.fog.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private func stateLabel(_ state: MaintenanceTaskState, diagnostic: Bool, hasNotices: Bool) -> some View {
        switch state {
        case .idle: Text(diagnostic ? tr("只读诊断") : tr("维护操作")).foregroundStyle(ForestPalette.secondaryInk)
        case .scanning, .running: ProgressView().controlSize(.small)
        case .ready(let count):
            if count == 0 && hasNotices { Text(tr("部分项目已保留")).foregroundStyle(ForestPalette.clay) }
            else if count == 0 { Label(tr("未发现问题"), systemImage: "checkmark").foregroundStyle(ForestPalette.forest) }
            else { Text(String(format: tr("%d 项待审阅"), count)).foregroundStyle(ForestPalette.clay) }
        case .succeeded: Label(tr("已完成"), systemImage: "checkmark").foregroundStyle(ForestPalette.forest)
        case .partial: Text(tr("部分完成")).foregroundStyle(ForestPalette.clay)
        case .failed: Text(tr("未完成")).foregroundStyle(ForestPalette.clay)
        case .cancelled: Text(tr("已取消")).foregroundStyle(ForestPalette.secondaryInk)
        }
    }

    private func record(_ result: MaintenanceRunRecord) {
        model.recordActivity(ActivityRecord(date: result.completedAt, kind: .optimization, title: result.task.title,
            detail: result.detail + (result.affectedURLs.isEmpty ? "" : "\n" + result.affectedURLs.map(\.path).joined(separator: "\n")),
            itemCount: result.performedCount, bytes: 0, succeeded: result.outcome == .succeeded))
    }
}

private struct OrganizingLeaves: View {
    let states: [MaintenanceTaskKind: MaintenanceTaskState]
    let selected: Set<MaintenanceTaskKind>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let scatteredY: [Double] = [0.25, 0.72, 0.28, 0.70, 0.25]

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                ForEach(Array(MaintenanceTaskKind.allCases.enumerated()), id: \.element) { index, kind in
                    let state = states[kind] ?? .idle
                    let organized = isOrganized(state)
                    let working = state == .scanning || state == .running
                    // Each task keeps a lane so completing just one task cannot
                    // place its leaf on top of an idle task's leaf.
                    let lane = 0.12 + Double(index) * 0.76 / Double(max(1, MaintenanceTaskKind.allCases.count - 1))
                    let point = CGPoint(x: lane, y: organized ? 0.54 : working ? 0.36 : scatteredY[index % scatteredY.count])
                    let needsReview: Bool = { if case .ready(let count) = state { return count > 0 }; return false }()
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(needsReview ? ForestPalette.clay : organized ? ForestPalette.forest : selected.contains(kind) ? ForestPalette.moss : ForestPalette.moss.opacity(0.30))
                        .rotationEffect(.degrees(organized ? -38 : working ? -18 : Double([28, -35, -8, 65, -50][index % 5])))
                        .scaleEffect(working ? 1.12 : organized ? 0.9 : 1)
                        .position(x: point.x * proxy.size.width, y: point.y * proxy.size.height)
                        .animation(reduceMotion ? nil : .spring(response: 0.8, dampingFraction: 0.78).delay(Double(index) * 0.04), value: state)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: selected.contains(kind))
                }
                Path { path in
                    path.move(to: CGPoint(x: proxy.size.width * 0.10, y: proxy.size.height * 0.85))
                    path.addQuadCurve(to: CGPoint(x: proxy.size.width * 0.90, y: proxy.size.height * 0.85), control: CGPoint(x: proxy.size.width * 0.5, y: proxy.size.height * 0.92))
                }.stroke(ForestPalette.forest.opacity(0.13), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }
        }
    }
    private func isOrganized(_ state: MaintenanceTaskState) -> Bool {
        switch state { case .ready, .succeeded: return true; default: return false }
    }
}
