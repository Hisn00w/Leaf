import AppKit
import Combine
import Foundation

actor ApplicationMutationGate {
    static let shared = ApplicationMutationGate()
    private var held = false
    func acquire() -> Bool { guard !held else { return false }; held = true; return true }
    func release() { held = false }
}

struct ApplicationRemovalResult: Identifiable {
    enum Outcome { case moved, running, changed, protected, failed, cancelled }
    let id = UUID()
    let url: URL
    let applicationName: String
    let isBundle: Bool
    let outcome: Outcome
    let bytes: Int64
    var recoveryURL: URL? = nil
    var detail: String? = nil
}

@MainActor
func softwareText(_ chinese: String, _ english: String) -> String {
    LanguageStore.shared.code.hasPrefix("zh") ? chinese : english
}

@MainActor
final class ApplicationUninstallController: ObservableObject {
    @Published private(set) var applications: [InstalledApplication] = []
    @Published var selection: Set<String> = []
    @Published private(set) var reviewed: [InstalledApplication] = []
    @Published var selectedBundles: Set<String> = []
    @Published private(set) var selectedData: Set<String> = []
    @Published private(set) var dataReviews: [String: CacheTreeReview] = [:]
    @Published private(set) var issues: [String] = []
    @Published private(set) var results: [ApplicationRemovalResult] = []
    @Published private(set) var isBusy = false
    @Published private(set) var operation = ""
    @Published private(set) var message: String?
    @Published private(set) var scannedAt: Date?
    @Published private(set) var completed = 0
    @Published private(set) var total = 0
    private var work: Task<Void, Never>?

    private func performInBackground<T>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        let worker = Task.detached(priority: .utility, operation: body)
        return try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
    }

    func scan(onInventory: @escaping ([InstalledApplication]) -> Void) {
        guard !isBusy else { return }
        isBusy = true; operation = softwareText("正在读取应用…", "Reading applications…"); message = nil
        work = Task { [weak self] in
            guard let self else { return }
            defer { self.finish() }
            do {
                let snapshot = try await self.performInBackground { try ApplicationInventory.scan() }
                try Task.checkCancellation()
                self.applications = snapshot.applications; self.issues = snapshot.issues
                self.scannedAt = snapshot.scannedAt; self.selection = []
                self.reviewed = []; self.selectedData = []; self.dataReviews = [:]
                onInventory(snapshot.applications)
            } catch is CancellationError { self.message = softwareText("读取已取消，未改动应用。", "Reading cancelled. Applications were not changed.") }
            catch { self.message = error.localizedDescription }
        }
    }

    func prepareReview() {
        guard !isBusy else { return }
        let chosen = applications.filter { selection.contains($0.id) && !$0.isProtected }
        guard !chosen.isEmpty else { return }
        isBusy = true; operation = softwareText("正在审阅关联数据…", "Reviewing related data…")
        message = nil; reviewed = []; dataReviews = [:]; selectedData = []; selectedBundles = []
        work = Task { [weak self] in
            guard let self else { return }
            defer { self.finish() }
            for app in chosen {
                if Task.isCancelled { self.message = softwareText("审阅已取消。", "Review cancelled."); return }
                do {
                    try await self.performInBackground { try ApplicationInventory.validateBeforeUninstall(app) }
                    self.reviewed.append(app); self.selectedBundles.insert(app.id)
                    for data in app.data where data.canRemove {
                        do { self.dataReviews[data.id] = try await self.performInBackground { try CacheTreeReview.capture(data.url) } }
                        catch is CancellationError { throw CancellationError() }
                        catch { self.issues.append(data.url.path + ": " + error.localizedDescription) }
                    }
                } catch is CancellationError { self.message = softwareText("审阅已取消。", "Review cancelled."); return }
                catch { self.issues.append(app.url.path + ": " + error.localizedDescription) }
            }
        }
    }

    func toggleData(_ data: InstalledApplicationData) {
        guard !isBusy, data.canRemove, dataReviews[data.id] != nil else { return }
        if selectedData.contains(data.id) { selectedData.remove(data.id) } else { selectedData.insert(data.id) }
    }

    func discardReview() {
        guard !isBusy else { return }
        reviewed = []; selectedData = []; selectedBundles = []; dataReviews = [:]
    }

    var runningApplications: [RunningCacheApplication] { Self.runningOwners(reviewed) }

    private static func runningOwners(_ applications: [InstalledApplication]) -> [RunningCacheApplication] {
        NSWorkspace.shared.runningApplications.compactMap { running in
            guard !running.isTerminated, applications.contains(where: { app in
                (app.bundleID != nil && running.bundleIdentifier == app.bundleID)
                    || running.bundleURL.map { DiskPathPolicy.contains($0.resolvingSymlinksInPath(), in: app.url.resolvingSymlinksInPath()) } == true
            }) else { return nil }
            return RunningCacheApplication(id: running.processIdentifier, bundleID: running.bundleIdentifier ?? "", name: running.localizedName ?? "Application",
                launchDate: running.launchDate, canRequestQuit: running.activationPolicy == .regular && running.processIdentifier != getpid())
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func quitForReview(onRecord: @escaping (ActivityRecord) -> Void) {
        guard !isBusy else { return }
        let owners = runningApplications.filter(\.canRequestQuit)
        guard !owners.isEmpty else { return }
        isBusy = true; operation = softwareText("等待应用正常退出…", "Waiting for apps to quit normally…")
        work = Task { [weak self] in
            guard let self else { return }
            for app in owners { _ = CacheApplicationOwnership.requestNormalQuit(app) }
            let deadline = Date().addingTimeInterval(15)
            while !Task.isCancelled && Date() < deadline && !Self.runningOwners(self.reviewed).isEmpty {
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            let success = !Task.isCancelled && Self.runningOwners(self.reviewed).isEmpty
            onRecord(ActivityRecord(kind: .optimization, title: softwareText("卸载前退出应用", "Quit applications before uninstall"),
                detail: owners.map(\.name).joined(separator: " · ") + "\n" + (success ? softwareText("应用已退出，请重新审阅关联数据。", "Apps quit. Review related data again.") : softwareText("仍有应用未退出或等待已取消；不会强制退出。", "Some apps are still running or waiting was cancelled. Apps are never force quit.")),
                itemCount: success ? owners.count : 0, bytes: 0, succeeded: success))
            self.message = success ? softwareText("应用已退出，请点击重新审阅后再操作。", "Apps quit. Review again before proceeding.") : softwareText("请处理应用保存提示后重试，未开始卸载。", "Respond to app save prompts and retry. Uninstall did not start.")
            // Quitting may flush data. Existing data selections must be reviewed again.
            self.selectedData = []; self.dataReviews = [:]
            self.finish()
        }
    }

    func removeReviewed(onRecord: @escaping (ActivityRecord) -> Void, onInventory: @escaping ([InstalledApplication]) -> Void) {
        guard !isBusy else { return }
        let bundleIDs = selectedBundles, dataIDs = selectedData
        let chosen = reviewed.filter { bundleIDs.contains($0.id) || $0.data.contains { dataIDs.contains($0.id) } }
        guard !chosen.isEmpty else { return }
        isBusy = true; operation = softwareText("正在移入废纸篓…", "Moving to the Trash…"); results = []; completed = 0
        total = chosen.reduce(0) { $0 + (bundleIDs.contains($1.id) ? 1 : 0) + $1.data.filter { dataIDs.contains($0.id) }.count }
        work = Task { [weak self] in
            guard let self else { return }
            guard await ApplicationMutationGate.shared.acquire() else {
                self.message = softwareText("另一项软件修改正在进行，请稍后重试。", "Another application change is running. Retry when it finishes.")
                self.finish(); return
            }
            for app in chosen {
                let data = app.data.filter { dataIDs.contains($0.id) }
                for item in data { await self.move(app, data: item) }
                if bundleIDs.contains(app.id) { await self.move(app, data: nil) }
            }
            await ApplicationMutationGate.shared.release()
            let moved = self.results.filter { $0.outcome == .moved }
            let detail = self.results.map { $0.url.path + " — " + self.status($0) }.joined(separator: "\n")
            onRecord(ActivityRecord(kind: .cleanup, title: softwareText("整理应用与关联数据", "Organize applications and related data"), detail: detail,
                itemCount: moved.count, bytes: moved.reduce(0) { $0 + $1.bytes }, succeeded: moved.count == self.results.count))
            let removed = Set(moved.filter(\.isBundle).map { $0.url.path })
            self.applications.removeAll { removed.contains($0.id) }; self.selection.subtract(removed)
            let removedData = Set(moved.filter { !$0.isBundle }.map { $0.url.path })
            self.applications = self.applications.map { $0.excludingData(at: removedData) }
            onInventory(self.applications)
            self.reviewed = []; self.selectedData = []; self.selectedBundles = []; self.dataReviews = [:]
            self.message = softwareText("已移入废纸篓 \(moved.count) 项，其余 \(self.results.count - moved.count) 项保留。大小为逻辑大小，不代表已释放空间。", "Moved \(moved.count) items to the Trash; kept \(self.results.count - moved.count). Sizes are logical and do not indicate freed disk space.")
            self.finish()
        }
    }

    private func move(_ app: InstalledApplication, data: InstalledApplicationData?) async {
        let url = data?.url ?? app.url, bytes = data?.bytes ?? app.bundleBytes
        var result = ApplicationRemovalResult(url: url, applicationName: app.name, isBundle: data == nil, outcome: .failed, bytes: 0)
        do {
            try Task.checkCancellation()
            guard Self.runningOwners([app]).isEmpty else { throw CacheReviewError.activeApplication }
            try await performInBackground { try ApplicationInventory.validateBeforeUninstall(app) }
            if let data {
                guard let review = dataReviews[data.id] else { throw ApplicationInventoryError.incomplete }
                try await performInBackground { try ApplicationInventory.validateDataBeforeTrash(data, for: app) }
                let current = try await performInBackground { try CacheTreeReview.capture(url) }
                guard current == review else { throw ApplicationInventoryError.changed }
            }
            try Task.checkCancellation()
            guard Self.runningOwners([app]).isEmpty else { throw CacheReviewError.activeApplication }
            let recovery = try await performInBackground { () -> URL? in
                var trashed: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
                return trashed as URL?
            }
            result = ApplicationRemovalResult(url: url, applicationName: app.name, isBundle: data == nil, outcome: .moved, bytes: bytes, recoveryURL: recovery)
        } catch is CancellationError {
            result = .init(url: url, applicationName: app.name, isBundle: data == nil, outcome: .cancelled, bytes: 0)
        } catch CacheReviewError.activeApplication {
            result = .init(url: url, applicationName: app.name, isBundle: data == nil, outcome: .running, bytes: 0)
        } catch ApplicationInventoryError.changed {
            result = .init(url: url, applicationName: app.name, isBundle: data == nil, outcome: .changed, bytes: 0)
        } catch ApplicationInventoryError.protected {
            result = .init(url: url, applicationName: app.name, isBundle: data == nil, outcome: .protected, bytes: 0)
        } catch ApplicationInventoryError.dataNotRemovable {
            result.detail = softwareText("数据归属未能确认，已保留。请重新读取并审阅。", "Data ownership could not be confirmed; kept. Refresh and review again.")
        } catch ApplicationInventoryError.incomplete {
            result.detail = softwareText("读取不完整，已保留。请检查访问权限后重新读取。", "Metadata could not be fully read; kept. Check access permissions and refresh.")
        } catch {
            result.detail = error.localizedDescription
        }
        results.append(result); completed += 1
    }

    func status(_ result: ApplicationRemovalResult) -> String {
        switch result.outcome {
        case .moved: softwareText("已移入废纸篓", "Moved to the Trash")
        case .running: softwareText("应用仍在运行，已保留", "Application is running; kept")
        case .changed: softwareText("已变化，请重新读取", "Changed; refresh inventory")
        case .protected: softwareText("受保护，已保留", "Protected; kept")
        case .cancelled: softwareText("已取消，未处理", "Cancelled; not processed")
        case .failed: result.detail ?? softwareText("操作失败，已保留", "Operation failed; kept")
        }
    }
    func cancel() { work?.cancel() }
    private func finish() { isBusy = false; operation = ""; work = nil }
    deinit { work?.cancel() }
}
