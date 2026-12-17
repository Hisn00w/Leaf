import AppKit
import SwiftUI

private enum ProcessSort: String, CaseIterable, Identifiable {
    case cpu, memory, name, pid
    var id: String { rawValue }
    @MainActor var title: String {
        switch self { case .cpu: "CPU"; case .memory: tr("内存"); case .name: tr("名称"); case .pid: "PID" }
    }
}

struct StatusProcessTable: View {
    @EnvironmentObject private var model: LeafModel
    @State private var sort: ProcessSort = .cpu
    @State private var ascending = false
    @State private var search = ""
    @State private var limit = 12
    @State private var frozen: [ProcessRecord]?
    @State private var frozenAt: Date?
    @State private var pinned: Set<ProcessIdentity> = []
    @State private var inspection: ProcessInspection?
    @State private var error: String?

    private var filtered: [ProcessRecord] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return (frozen ?? model.processRecords).filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || String($0.id).contains(query)
        }.sorted { lhs, rhs in
            let lp = lhs.identity.map { pinned.contains($0) } ?? false
            let rp = rhs.identity.map { pinned.contains($0) } ?? false
            if lp != rp { return lp }
            let comparison: ComparisonResult
            switch sort {
            case .name: comparison = lhs.name.localizedStandardCompare(rhs.name)
            case .pid: comparison = compare(Double(lhs.id), Double(rhs.id))
            case .memory: comparison = compare(Double(lhs.memoryBytes), Double(rhs.memoryBytes))
            case .cpu: comparison = compare(lhs.cpuPercent.isFinite ? lhs.cpuPercent : -1, rhs.cpuPercent.isFinite ? rhs.cpuPercent : -1)
            }
            if comparison == .orderedSame { return lhs.id < rhs.id }
            return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
        }
    }
    private var visible: [ProcessRecord] { limit == 0 ? filtered : Array(filtered.prefix(limit)) }
    private var snapshotDate: Date? { frozen == nil ? model.processSampleDate : frozenAt }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("活动进程")).font(.system(size: 15, weight: .semibold))
                    Text(String(format: tr("显示 %d / %d 项"), visible.count, filtered.count))
                        .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
                }
                Spacer()
                TextField(tr("搜索进程名称或 PID"), text: $search).textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 240).accessibilityLabel(tr("搜索进程名称或 PID"))
                Picker(tr("排序"), selection: $sort) { ForEach(ProcessSort.allCases) { Text($0.title).tag($0) } }
                    .frame(width: 130)
                Button { ascending.toggle() } label: {
                    Image(systemName: ascending ? "arrow.up" : "arrow.down").frame(width: 26, height: 26)
                }.buttonStyle(.plain).accessibilityLabel(ascending ? tr("升序，点击切换") : tr("降序，点击切换"))
                Picker(tr("显示数量"), selection: $limit) {
                    Text("12").tag(12); Text("50").tag(50); Text(tr("全部")).tag(0)
                }.frame(width: 115)
                Button {
                    if frozen == nil { frozen = model.processRecords; frozenAt = model.processSampleDate }
                    else { frozen = nil; frozenAt = nil }
                } label: { Label(frozen == nil ? tr("暂停列表") : tr("恢复列表"), systemImage: frozen == nil ? "pause" : "play") }
                    .buttonStyle(SecondaryButtonStyle())
            }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text(tr("名称")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(tr("内存")).frame(width: 100, alignment: .trailing)
                    Text("% CPU").frame(width: 76, alignment: .trailing)
                    Text("PID").frame(width: 64, alignment: .trailing)
                    Text(tr("操作")).frame(width: 92, alignment: .trailing)
                }.font(.system(size: 11, weight: .medium)).foregroundStyle(ForestPalette.secondaryInk)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                Divider()
                List {
                    ForEach(visible, id: \.stableID) { record in row(record).listRowSeparator(.visible).listRowBackground(Color.clear) }
                }.listStyle(.plain).scrollContentBackground(.hidden)
                    .frame(height: CGFloat(max(1, min(visible.count, 12))) * 42 + 4)
                if visible.isEmpty {
                    Text(tr("没有匹配的可读取进程")).font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk).padding(14)
                }
            }.modifier(GlassCardSurface(cornerRadius: 16))
            HStack(alignment: .top) {
                Text(tr("CPU 100% 表示占满一个核心；首个采样周期显示 —。"))
                Spacer()
                if let snapshotDate {
                    Text((frozen == nil ? tr("采样于") : tr("列表暂停于")) + " " + snapshotDate.formatted(date: .omitted, time: .standard))
                }
            }.font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            if model.processSampleIsPartial {
                Text(String(format: tr("最近采样可读取 %d / %d 个进程；退出或权限受限的进程可能未列出。"), model.processRecords.count, model.processDiscoveredCount))
                    .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
            }
            if let message = model.processSampleError {
                Label(tr("进程采样失败，列表保留上次结果。") + " " + message, systemImage: "exclamationmark.circle")
                    .font(.system(size: 11)).foregroundStyle(ForestPalette.clay)
            }
            if let message = model.processActionMessage {
                Text(message).font(.system(size: 12)).foregroundStyle(ForestPalette.secondaryInk).textSelection(.enabled)
            }
        }
        .sheet(item: $inspection) { ProcessDetailSheet(inspection: $0) }
        .alert(tr("进程信息"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(tr("好"), role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
        .onChange(of: model.processRecords.map(\.identity)) { _, identities in
            if frozen == nil { pinned.formIntersection(Set(identities.compactMap { $0 })) }
        }
    }

    private func row(_ record: ProcessRecord) -> some View {
        HStack(spacing: 10) {
            ProcessIcon(pid: record.id, identity: record.identity)
            Text(record.name).font(.system(size: 12, weight: .medium)).lineLimit(1).help(record.name)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(formattedMemory(record.memoryBytes)).font(.system(size: 12, design: .monospaced)).frame(width: 100, alignment: .trailing)
            Text(CPUReadout.percentText(record.cpuPercent)).font(.system(size: 12, design: .monospaced)).frame(width: 76, alignment: .trailing)
            Text(String(record.id)).font(.system(size: 11, design: .monospaced)).foregroundStyle(ForestPalette.secondaryInk).frame(width: 64, alignment: .trailing)
            HStack(spacing: 4) {
                Button { togglePin(record) } label: {
                    Image(systemName: record.identity.map { pinned.contains($0) } == true ? "pin.fill" : "pin")
                        .frame(width: 26, height: 28)
                }.buttonStyle(.plain)
                    .accessibilityLabel((record.identity.map { pinned.contains($0) } == true ? tr("取消置顶") : tr("置顶")) + " " + record.name)
                Button { inspect(record) } label: { Image(systemName: "info.circle").frame(width: 26, height: 28) }
                    .buttonStyle(.plain).accessibilityLabel(tr("进程信息") + " " + record.name)
                ProcessStopButton(record: record)
            }.frame(width: 92, alignment: .trailing)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .contextMenu {
            Button(tr("进程信息")) { inspect(record) }
            Button(tr("复制 PID")) { copy(String(record.id)) }
            Button(tr("复制名称")) { copy(record.name) }
            Button(tr("置顶或取消置顶")) { togglePin(record) }
        }
    }

    private func compare(_ lhs: Double, _ rhs: Double) -> ComparisonResult {
        lhs == rhs ? .orderedSame : lhs < rhs ? .orderedAscending : .orderedDescending
    }
    private func togglePin(_ record: ProcessRecord) {
        guard let identity = record.identity else { return }
        if !pinned.insert(identity).inserted { pinned.remove(identity) }
    }
    private func inspect(_ record: ProcessRecord) {
        do { inspection = try ProcessActions.inspect(record) }
        catch { self.error = (error as? ProcessActionError)?.message ?? error.localizedDescription }
    }
    private func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}

struct ProcessStopButton: View {
    @EnvironmentObject private var model: LeafModel
    let record: ProcessRecord
    @State private var pending: ProcessInspection?
    @State private var error: String?
    private var stopping: Bool { record.identity.map { model.stoppingProcesses.contains($0) } ?? false }

    private var showsConfirmation: Binding<Bool> {
        Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
    }

    private var dialogTitle: String {
        pending?.usesApplicationQuit == true ? tr("请求应用正常退出？") : tr("请求结束这个进程？")
    }

    private var dialogMessage: String {
        guard let pending else { return "" }
        let path = pending.executableURL?.path ?? "—"
        let warning = pending.usesApplicationQuit
            ? tr("应用可以提示保存或拒绝退出。最多等待 15 秒，不会强制结束。")
            : tr("这是后台或命令行进程。结束可能中断任务或丢失未保存内容；不会自动重试或升级为强制结束。")
        return "\(record.name) · PID \(record.id)\n\(path)\n\n\(warning)"
    }

    @ViewBuilder private var confirmationButtons: some View {
        if let review = pending {
            let title: String = review.usesApplicationQuit ? tr("请求退出") : tr("发送 SIGTERM")
            Button(title, role: .destructive) {
                model.requestProcessStop(review)
                pending = nil
            }
        }
        Button(tr("取消"), role: .cancel) { pending = nil }
    }

    var body: some View {
        Button {
            do {
                let review = try ProcessActions.inspect(record)
                guard review.stopAllowed else { throw ProcessActionError.protected }
                pending = review
            } catch { self.error = (error as? ProcessActionError)?.message ?? error.localizedDescription }
        } label: {
            Group { if stopping { ProgressView().controlSize(.mini) } else { Image(systemName: "xmark") } }
                .font(.system(size: 10, weight: .semibold)).frame(width: 28, height: 28)
        }.buttonStyle(.plain)
            .disabled(stopping || !ProcessActions.mayOfferStop(record))
            .accessibilityLabel(tr("请求退出或结束") + " " + record.name)
            .help(tr("请求退出或结束") + " " + record.name)
            .confirmationDialog(Text(dialogTitle), isPresented: showsConfirmation, titleVisibility: .visible) {
                confirmationButtons
            } message: {
                Text(dialogMessage)
            }
            .alert(tr("进程信息"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(tr("好"), role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
    }
}

private struct ProcessDetailSheet: View {
    let inspection: ProcessInspection
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(inspection.record.name).font(.title2.weight(.semibold)).textSelection(.enabled)
                Spacer()
                Button(tr("完成")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(ProcessActions.explanation(inspection.record)).font(.system(size: 13)).foregroundStyle(ForestPalette.secondaryInk)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 12) {
                GridRow { Text("PID"); Text(String(inspection.record.id)).textSelection(.enabled) }
                GridRow { Text(tr("内存")); Text(formattedMemory(inspection.record.memoryBytes)) }
                GridRow { Text("CPU"); Text(CPUReadout.percentText(inspection.record.cpuPercent) + "%") }
                if let identity = inspection.record.identity {
                    GridRow { Text("UID"); Text(String(identity.uid)).textSelection(.enabled) }
                    GridRow { Text(tr("启动时间")); Text(Date(timeIntervalSince1970: Double(identity.startSeconds)).formatted()).textSelection(.enabled) }
                }
                GridRow { Text(tr("应用标识")); Text(inspection.bundleID ?? tr("未确认")).textSelection(.enabled) }
            }.font(.system(size: 12))
            if let executable = inspection.executableURL {
                Text(tr("可执行文件")).font(.system(size: 12, weight: .medium))
                Text(executable.path).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(tr("复制路径")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(executable.path, forType: .string) }
                    Button(tr("在访达中显示")) { NSWorkspace.shared.activateFileViewerSelecting([executable]) }
                }
            } else { Text(tr("无法确认进程的可执行文件，已保留。")).font(.system(size: 12)) }
            Text(tr("这里显示打开详情时的采样值；不将内存占用或 CPU 比例当作实际耗电。"))
                .font(.system(size: 11)).foregroundStyle(ForestPalette.secondaryInk)
        }.padding(24).frame(width: 580, alignment: .leading)
    }
}
