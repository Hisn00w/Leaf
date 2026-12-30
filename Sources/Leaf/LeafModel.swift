import AppKit
import Combine
import Darwin
import Foundation

@MainActor
final class LeafModel: ObservableObject {
    @Published private(set) var cpuUsage: Double = 0
    @Published private(set) var cpuSamples: [Double] = []
    @Published private(set) var gpuUsage: Double?
    @Published private(set) var gpuSamples: [Double] = []
    @Published private(set) var memoryUsed: Int64 = 0
    @Published private(set) var memoryTotal: Int64 = Int64(ProcessInfo.processInfo.physicalMemory)
    @Published private(set) var diskUsed: Int64 = 0
    @Published private(set) var diskTotal: Int64 = 0
    @Published private(set) var networkDownloadRate: Int64 = 0
    @Published private(set) var networkUploadRate: Int64 = 0
    @Published private(set) var networkTotalReceived: Int64 = 0
    @Published private(set) var networkTotalSent: Int64 = 0
    @Published private(set) var diskReadRate: Int64 = 0
    @Published private(set) var diskWriteRate: Int64 = 0
    @Published private(set) var battery = DeviceBatteryReading()
    @Published private(set) var batterySession = SessionEnergy()
    @Published private(set) var batteryPercent: Int?
    @Published private(set) var hardwareTelemetry: HardwareTelemetry?
    @Published private(set) var isReadingHardware = false
    @Published private(set) var accessoryBatteries: [AccessoryBattery] = []
    @Published private(set) var isReadingAccessoryBatteries = false
    @Published private(set) var accessoryNames = AccessoryNameStore.load()
    var shouldShowFanControls: Bool {
        guard let hardwareTelemetry else { return false }
        return hardwareTelemetry.readError != nil || !hardwareTelemetry.fans.isEmpty
    }
    private var hardwareConfirmsNoFans: Bool {
        guard let hardwareTelemetry, hardwareTelemetry.readError == nil else { return false }
        return hardwareTelemetry.fans.isEmpty
    }
    @Published private(set) var fanDrive: FanDrive = .system
    @Published private(set) var fanRestoreMinutes: Int = min(1440, max(0, UserDefaults.standard.object(forKey: "leaf.fanRestoreMinutes") as? Int ?? 30))
    @Published private(set) var fanRestoreDeadline: Date?
    @Published private(set) var fanDriveMessage: String?
    @Published private(set) var isAdjustingFans = false
    @Published private(set) var customFanRule = FanTemperatureRule(
        threshold: UserDefaults.standard.object(forKey: "leaf.customFanTemperature") as? Int ?? 70,
        rpm: UserDefaults.standard.object(forKey: "leaf.customFanRPM") as? Int ?? 3000
    )
    @Published private(set) var customFanStatus = FanTemperatureStatus(phase: .idle)
    @Published private(set) var isCustomFanEnabled = false
    @Published private(set) var processRecords: [ProcessRecord] = []
    @Published private(set) var processDiscoveredCount = 0
    @Published private(set) var processSampleIsPartial = false
    @Published private(set) var processSampleDate: Date?
    @Published private(set) var processSampleError: String?
    @Published private(set) var stoppingProcesses: Set<ProcessIdentity> = []
    @Published private(set) var processActionMessage: String?
    private var processScanTask: Task<Void, Never>?
    @Published private(set) var scanRoot: URL?
    @Published private(set) var analysisRoot: URL?
    @Published private(set) var diskEntries: [DiskEntry] = []
    @Published private(set) var largestDiskFiles: [DiskEntry] = []
    @Published private(set) var diskScannedAt: Date?
    @Published private(set) var isAnalyzingDisk = false
    @Published private(set) var isTrashingDiskEntry = false
    @Published private(set) var diskOperationMessage: String?
    private var diskScanTask: Task<DiskAnalysisSnapshot, Error>?
    private var diskScanGeneration = UUID()
    @Published private(set) var appRecords: [AppRecord] = []
    @Published private(set) var appOperationMessage: String?
    @Published private(set) var cleanCandidates: [CleanCandidate] = []
    @Published var selectedCleanItems: Set<URL> = []
    @Published private(set) var cleanMessage: String?
    @Published private(set) var hasScannedCaches = false
    @Published private(set) var isScanningCaches = false
    @Published private(set) var isQuittingCacheApplications = false
    @Published private(set) var cacheApplicationsToQuit: [RunningCacheApplication] = []
    @Published private(set) var runningCacheApplications: [RunningCacheApplication] = []
    @Published private(set) var pendingCacheCleanup: Set<URL> = []
    @Published private(set) var cacheCleanupResults: [CacheCleanupItemResult] = []
    @Published private(set) var cacheCleanupSummary: CacheCleanupSummary?
    @Published private(set) var cacheCleanupCompleted = 0
    @Published private(set) var cacheCleanupTotal = 0
    private var cancelCacheOperationRequested = false
    @Published private(set) var cacheRecipeDetails: [URL: CleanupRecipeCandidate] = [:]
    @Published private(set) var cacheScanIssues: [String] = []
    private var cacheScanTask: Task<CacheScanSnapshot, Error>?
    private var cacheScanGeneration = UUID()
    private var cacheItemValidationTask: Task<CacheTreeReview, Error>?
    @Published private(set) var excludedCleanPaths: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "leaf.clean.excludedPaths") ?? [])
    @Published private(set) var excludedCleanCategories: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "leaf.clean.excludedCategories") ?? [])
    @Published private(set) var aiDataRecords: [AIDataRecord] = []
    @Published var selectedAIItems: Set<URL> = []
    @Published private(set) var aiMessage: String?
    @Published private(set) var hasScannedAI = false
    @Published var aiConversationAge: AIConversationAge = .keepAll
    @Published private(set) var isCleaningAI = false
    @Published private(set) var activityEvents: [ActivityRecord] = []
    @Published private(set) var isOptimizingQuickLook = false
    @Published private(set) var isScanning = false
    @Published private(set) var isCleaningCaches = false
    @Published private(set) var scanError: String?
    @Published var searchText = ""

    private var timer: Timer?
    private var processTimer: Timer?
    private var hardwareTimer: Timer?
    private var accessoryBatteryTimer: Timer?
    private var batteryTask: Task<Void, Never>?
    private lazy var accessoryBatteryPoller = AccessoryBatteryPoller { [weak self] snapshot in
        self?.accessoryBatteries = snapshot.readings
        self?.isReadingAccessoryBatteries = snapshot.isReading
    }
    private var accessoryBatteryConnectionObserver: AccessoryBatteryConnectionObserver?
    private var lastCPUTicks: (UInt64, UInt64)?
    private var lastNetworkSample: (UInt64, UInt64, Date)?
    private var lastDiskActivitySample: (UInt64, UInt64, Date)?
    private var lastProcessTimes: [ProcessIdentity: ProcessCPUSample] = [:]
    private let fanPresets = FanPresetSession()
    private var fanDriveEngaged = false
    private var fanRestoreTask: Task<Void, Never>?
    private var fanTemperatureSession: FanTemperatureSession?
    private var fanTemperatureSessionID: UUID?
    private var pendingSystemFanRestore = false

    init() {
        if let data = UserDefaults.standard.data(forKey: "leaf.activityEvents")
            ?? UserDefaults.standard.data(forKey: "forestWatch.activityEvents"),
           let events = try? JSONDecoder().decode([ActivityRecord].self, from: data) {
            activityEvents = events.sorted { $0.date > $1.date }
        }
        applyBattery(DeviceBatteryReader.read())
        refreshMetrics()
        refreshProcesses()
        refreshHardwareTelemetry()
        refreshAccessoryBatteries()
        let connectionObserver = AccessoryBatteryConnectionObserver { [weak self] in
            self?.refreshAccessoryBatteries()
        }
        accessoryBatteryConnectionObserver = connectionObserver
        connectionObserver.start()
        batteryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                let reading = await Task.detached(priority: .utility) {
                    DeviceBatteryReader.read()
                }.value
                guard let self else { return }
                self.applyBattery(reading)
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshMetrics() }
        }
        processTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshProcesses() }
        }
        hardwareTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshHardwareTelemetry() }
        }
        accessoryBatteryTimer = Timer.scheduledTimer(withTimeInterval: AccessoryBatteryPoller.refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.accessoryBatteryPoller.refresh(force: false) }
        }
    }

    deinit {
        timer?.invalidate()
        processTimer?.invalidate()
        processScanTask?.cancel()
        hardwareTimer?.invalidate()
        accessoryBatteryTimer?.invalidate()
        batteryTask?.cancel()
    }

    func refreshMetrics() {
        refreshCPU()
        refreshGPU()
        refreshMemory()
        refreshDisk()
        refreshNetwork()
    }

    /// Battery pack temperature. Apple Silicon stopped publishing it in the
    /// AppleSmartBattery registry, so fall back to the SMC pack sensors.
    var batteryTemperature: Double? {
        BatteryTemperatureResolver.resolve(
            registryCelsius: battery.temperatureCelsius,
            smcCelsius: hardwareTelemetry?.batteryTemperature
        )
    }

    private func applyBattery(_ reading: DeviceBatteryReading) {
        battery = reading
        batteryPercent = reading.isPresent ? reading.percentage : nil
        batterySession.record(
            watts: reading.adapterInputWatts,
            connected: reading.powerSource == .adapter,
            at: Date()
        )
    }

    func refreshHardwareTelemetry() {
        guard !isReadingHardware else { return }
        isReadingHardware = true
        Task { [weak self] in
            let reading = await Task.detached(priority: .utility) {
                HardwareTelemetry.read()
            }.value
            guard let self else { return }
            if let previous = self.hardwareTelemetry {
                self.hardwareTelemetry = reading.carryingForwardMissingValues(from: previous)
            } else {
                self.hardwareTelemetry = reading
            }
            self.isReadingHardware = false
        }
    }

    func refreshAccessoryBatteries() {
        accessoryBatteryPoller.refresh()
    }

    func refreshAccessoryBatteriesIfNeeded() {
        accessoryBatteryPoller.refreshIfNeeded()
    }

    func accessoryName(for accessory: AccessoryBattery) -> String {
        accessoryNames[accessory.id] ?? accessory.name
    }

    func renameAccessory(_ accessory: AccessoryBattery, to name: String?) {
        accessoryNames = AccessoryNameStore.rename(accessory, to: name, in: accessoryNames)
        AccessoryNameStore.save(accessoryNames)
    }

    func setFanDrive(_ drive: FanDrive) {
        guard drive != fanDrive || drive == .system else { return }
        guard !isAdjustingFans else {
            if drive == .system { pendingSystemFanRestore = true }
            return
        }
        guard drive == .system || !hardwareConfirmsNoFans else { return }
        let needsRelease = fanDriveEngaged
        fanDrive = drive
        fanDriveMessage = nil
        clearFanRestore()
        isAdjustingFans = true
        Task { [weak self] in
            guard let self else { return }
            let hadSession = self.fanTemperatureSession != nil
            let stopped = await self.stopCustomFanSession()
            guard FanController.succeeded(stopped) else {
                self.fanDrive = .system
                self.isAdjustingFans = false
                self.fanDriveEngaged = true
                self.fanDriveMessage = tr("未能确认风扇已交还系统，请重试交给系统。")
                return
            }
            let code: Int32
            if drive == .custom {
                // Selecting the editor never enables a saved rule implicitly.
                code = !needsRelease || hadSession ? 0 : await self.applyFanPreset(.system)
                self.customFanStatus = FanTemperatureStatus(phase: .idle)
            } else {
                code = drive == .system && hadSession ? 0 : await self.applyFanPreset(drive)
            }
            self.isAdjustingFans = false
            self.fanDriveMessage = FanDrive.message(for: code)
            self.fanDriveEngaged = FanController.succeeded(code) ? (drive != .system && drive != .custom) : true
            if FanController.succeeded(code), drive != .system, drive != .custom {
                self.scheduleFanRestore()
            } else if !FanController.succeeded(code) {
                self.fanDrive = .system
                self.clearFanRestore()
            }
            self.performPendingFanRestore()
            self.refreshHardwareTelemetry()
        }
    }

    private func applyFanPreset(_ drive: FanDrive) async -> Int32 {
        await fanPresets.apply(drive)
    }

    func enableCustomFanRule(threshold: Int, rpm: Int) {
        guard fanDrive == .custom, !isAdjustingFans, !hardwareConfirmsNoFans else { return }
        let rule = FanTemperatureRule(threshold: threshold, rpm: rpm)
        guard rule.isValid else {
            fanDriveMessage = tr("自定义温度或转速无效，请检查输入。")
            return
        }
        customFanRule = rule
        UserDefaults.standard.set(threshold, forKey: "leaf.customFanTemperature")
        UserDefaults.standard.set(rpm, forKey: "leaf.customFanRPM")
        fanDriveMessage = nil
        isAdjustingFans = true
        Task { [weak self] in
            guard let self else { return }
            let stopped = await self.stopCustomFanSession()
            guard FanController.succeeded(stopped) else {
                self.isAdjustingFans = false
                self.fanDriveEngaged = true
                self.fanDriveMessage = tr("未能确认风扇已交还系统，请重试交给系统。")
                return
            }
            let id = UUID()
            self.fanTemperatureSessionID = id
            self.isCustomFanEnabled = true
            self.fanDriveEngaged = true
            let session = FanTemperatureSession(rule: rule, duration: Double(self.fanRestoreMinutes * 60), onStatus: { [weak self] status in
                guard let self, self.fanTemperatureSessionID == id else { return }
                self.customFanStatus = status
                self.isAdjustingFans = status.phase == .starting
                self.performPendingFanRestore()
            }, onFinish: { [weak self] code in
                guard let self, self.fanTemperatureSessionID == id else { return }
                self.fanTemperatureSession = nil
                self.fanTemperatureSessionID = nil
                self.isCustomFanEnabled = false
                self.isAdjustingFans = false
                self.fanDrive = .system
                self.fanDriveEngaged = !FanController.succeeded(code) && code != FanController.cancelled
                self.customFanStatus = FanTemperatureStatus(phase: code == 0 ? .stopped : .failed, errorCode: code == 0 ? nil : code)
                self.fanDriveMessage = FanDrive.message(for: code)
                self.clearFanRestore()
                self.pendingSystemFanRestore = false
            })
            self.fanTemperatureSession = session
            session.start()
            self.scheduleFanRestore()
        }
    }

    private func stopCustomFanSession() async -> Int32 {
        guard let session = fanTemperatureSession else { return 0 }
        fanTemperatureSessionID = nil
        fanTemperatureSession = nil
        isCustomFanEnabled = false
        return await session.stopAndWait()
    }

    private func performPendingFanRestore() {
        guard pendingSystemFanRestore, !isAdjustingFans else { return }
        pendingSystemFanRestore = false
        setFanDrive(.system)
    }

    func setFanRestoreMinutes(_ minutes: Int) {
        let clamped = min(max(minutes, 0), 24 * 60)
        guard clamped != fanRestoreMinutes, !isAdjustingFans else { return }
        fanRestoreMinutes = clamped
        UserDefaults.standard.set(clamped, forKey: "leaf.fanRestoreMinutes")
        if isCustomFanEnabled {
            enableCustomFanRule(threshold: customFanRule.threshold, rpm: customFanRule.rpm)
        } else if fanDrive != .system { scheduleFanRestore() }
    }

    private func scheduleFanRestore() {
        fanRestoreTask?.cancel()
        guard fanDrive != .system, fanDrive != .custom || isCustomFanEnabled, fanRestoreMinutes > 0 else {
            fanRestoreDeadline = nil
            fanRestoreTask = nil
            return
        }
        let interval = TimeInterval(fanRestoreMinutes * 60)
        fanRestoreDeadline = Date().addingTimeInterval(interval)
        fanRestoreTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            guard !Task.isCancelled, let self, self.fanDrive != .system else { return }
            self.setFanDrive(.system)
        }
    }

    private func clearFanRestore() {
        fanRestoreTask?.cancel()
        fanRestoreTask = nil
        fanRestoreDeadline = nil
    }

    func restoreFanDriveOnQuit() {
        if let fanTemperatureSession {
            fanTemperatureSession.requestStop()
            return
        }
        guard fanDriveEngaged else { return }
        _ = FanController.apply(fraction: -1)
    }

    func chooseFolderAndAnalyze() {
        let panel = NSOpenPanel()
        panel.title = LanguageStore.shared.text(.chooseFolderTitle)
        panel.message = LanguageStore.shared.text(.chooseFolderMessage)
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = LanguageStore.shared.text(.chooseFolderPrompt)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        analysisRoot = resolved
        Task { await analyze(folder: resolved) }
    }

    func analyze(folder: URL) async {
        let folder = folder.resolvingSymlinksInPath().standardizedFileURL
        analysisRoot = analysisRoot?.resolvingSymlinksInPath().standardizedFileURL
        diskScanTask?.cancel()
        let generation = UUID()
        diskScanGeneration = generation
        isAnalyzingDisk = true
        scanError = nil
        if scanRoot != folder { diskEntries = []; largestDiskFiles = []; diskScannedAt = nil }
        scanRoot = folder
        let progress: @Sendable (DiskAnalysisSnapshot) -> Void = { [weak self] snapshot in
                Task { @MainActor [weak self] in
                    guard let self, self.diskScanGeneration == generation, self.isAnalyzingDisk else { return }
                    self.diskEntries = snapshot.entries
                    self.largestDiskFiles = snapshot.largestFiles
                }
        }
        let worker = Task.detached(priority: .utility) {
            try DiskAnalyzer.scan(root: folder, progress: progress)
        }
        diskScanTask = worker
        do {
            let snapshot = try await worker.value
            guard generation == diskScanGeneration else { return }
            diskEntries = snapshot.entries
            largestDiskFiles = snapshot.largestFiles
            diskScannedAt = snapshot.measuredAt
        } catch is CancellationError {
            guard generation == diskScanGeneration else { return }
        } catch {
            guard generation == diskScanGeneration else { return }
            scanError = error.localizedDescription
        }
        isAnalyzingDisk = false
        diskScanTask = nil
    }

    func cancelDiskAnalysis() {
        diskScanTask?.cancel()
        diskScanTask = nil
        diskScanGeneration = UUID()
        isAnalyzingDisk = false
    }

    func resetDiskAnalysis() {
        guard !isTrashingDiskEntry else { return }
        cancelDiskAnalysis()
        scanRoot = nil
        analysisRoot = nil
        diskEntries = []
        largestDiskFiles = []
        diskScannedAt = nil
        scanError = nil
        diskOperationMessage = nil
    }

    func refreshDiskAnalysis() async {
        guard let scanRoot else { return }
        await analyze(folder: scanRoot)
    }

    func analyzeWholeDisk() async {
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        analysisRoot = root
        await analyze(folder: root)
    }

    func moveDiskEntryToTrash(_ entry: DiskEntry) async {
        guard !isTrashingDiskEntry, !isAnalyzingDisk, !entry.isCalculating,
              diskEntries.contains(entry) || largestDiskFiles.contains(entry),
              let root = analysisRoot, let current = scanRoot else { return }
        do {
            let parent = largestDiskFiles.contains(entry) ? entry.url.deletingLastPathComponent() : current
            let url = try DiskPathPolicy.validateTrash(entry.url, currentFolder: parent, selectedRoot: root)
            isTrashingDiskEntry = true
            defer { isTrashingDiskEntry = false }
            try await Task.detached(priority: .userInitiated) {
                var resultingURL: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
            }.value
            diskOperationMessage = String(format: tr("已将 %@ 移入废纸篓，可从废纸篓恢复。"), entry.name)
            recordActivity(ActivityRecord(kind: .cleanup, title: tr("磁盘文件整理"),
                                          detail: entry.url.path, itemCount: 1, bytes: entry.size, succeeded: true))
            if scanRoot == current && analysisRoot == root { await analyze(folder: current) }
        } catch is DiskAnalysisError {
            diskOperationMessage = tr("此位置受到保护或已离开所选目录，请重新扫描。")
        } catch {
            diskOperationMessage = String(format: tr("无法移入废纸篓：%@"), error.localizedDescription)
        }
    }

    func navigateToFolder(_ folder: URL) {
        guard let base = analysisRoot, DiskPathPolicy.canNavigate(to: folder, within: base) else { return }
        Task { await analyze(folder: folder) }
    }

    var analysisBreadcrumbs: [URL] {
        guard let base = analysisRoot, let current = scanRoot else { return [] }
        let basePath = base.standardizedFileURL.path
        let currentPath = current.standardizedFileURL.path
        guard currentPath == basePath || currentPath.hasPrefix(basePath.hasSuffix("/") ? basePath : basePath + "/") else { return [base] }
        let relative = currentPath == basePath ? [] : currentPath.dropFirst(basePath.count).split(separator: "/").map(String.init)
        return relative.reduce(into: [base]) { urls, component in
            urls.append(urls[urls.count - 1].appendingPathComponent(component, isDirectory: true))
        }
    }

    func scanCaches(selectRecommended: Bool = true, preservingCleanupResults: Bool = false) async {
        guard !isScanning, !isCleaningCaches, !isQuittingCacheApplications else { return }
        isScanning = true
        isScanningCaches = true
        let generation = UUID()
        cacheScanGeneration = generation
        cleanMessage = nil
        selectedCleanItems = []
        if !preservingCleanupResults {
            cacheCleanupResults = []
            cacheCleanupSummary = nil
        }
        pendingCacheCleanup = []
        cacheApplicationsToQuit = []
        let runningApps = NSWorkspace.shared.runningApplications
        let runningBundleIDs = Set(runningApps.compactMap { $0.bundleIdentifier?.lowercased() })
        let runningAppNames = Set(runningApps.compactMap { $0.localizedName?.lowercased() })
        do {
            let task = Task.detached(priority: .utility) { [weak self] in
                try CacheScanner.scan(runningBundleIDs: runningBundleIDs, runningAppNames: runningAppNames) { [weak self] name in
                    Task { @MainActor [weak self] in
                        guard let self, self.cacheScanGeneration == generation, self.isScanningCaches else { return }
                        self.cleanMessage = tr("正在审阅：") + name
                    }
                }
            }
            cacheScanTask = task
            let snapshot = try await task.value
            guard cacheScanGeneration == generation else { return }
            cleanCandidates = snapshot.candidates.filter { !isExcludedFromCleanup($0) }
            cacheRecipeDetails = snapshot.recipes
            cacheScanIssues = snapshot.issues
            refreshCacheApplicationState()
            if selectRecommended { selectRecommendedCaches() }
            hasScannedCaches = true
            cleanMessage = cleanCandidates.isEmpty
                ? LanguageStore.shared.text(.cleanNone)
                : String(format: tr("读取 %d 项，已勾选 %d 项推荐清理内容。"), cleanCandidates.count, selectedCleanItems.count)
        } catch {
            guard cacheScanGeneration == generation else { return }
            cleanMessage = LanguageStore.shared.text(.scanFailed(error.localizedDescription))
        }
        cacheScanTask = nil
        isScanningCaches = false
        isScanning = false
    }

    func cancelCacheScan() {
        guard isScanningCaches else { return }
        cacheScanTask?.cancel()
        cacheScanTask = nil
        cacheScanGeneration = UUID()
        isScanningCaches = false
        isScanning = false
        cleanMessage = tr("扫描已取消，未改动文件。")
    }

    func resetCacheScan() {
        guard !isScanningCaches, !isCleaningCaches, !isQuittingCacheApplications else { return }
        hasScannedCaches = false
        cleanCandidates = []
        selectedCleanItems = []
        pendingCacheCleanup = []
        cacheApplicationsToQuit = []
        cacheRecipeDetails = [:]
        cacheScanIssues = []
        cacheCleanupResults = []
        cacheCleanupSummary = nil
        cleanMessage = nil
    }

    func toggleCleanItem(_ candidate: CleanCandidate) {
        guard candidate.canClean, !isExcludedFromCleanup(candidate), !isCleaningCaches, !isQuittingCacheApplications else { return }
        if selectedCleanItems.contains(candidate.url) {
            selectedCleanItems.remove(candidate.url)
        } else {
            selectedCleanItems.insert(candidate.url)
        }
    }

    func selectRecommendedCaches() {
        guard !isCleaningCaches, !isQuittingCacheApplications else { return }
        selectedCleanItems = Set(cleanCandidates.filter {
            !isExcludedFromCleanup($0) && CleanRecommendation.reason(for: $0, recipe: cacheRecipeDetails[$0.url]) != nil
        }.map(\.url))
    }

    func isExcludedFromCleanup(_ candidate: CleanCandidate) -> Bool {
        excludedCleanCategories.contains(candidate.category) || excludedCleanPaths.contains { path in
            DiskPathPolicy.contains(candidate.url, in: URL(fileURLWithPath: path))
                || DiskPathPolicy.contains(candidate.url.resolvingSymlinksInPath(), in: URL(fileURLWithPath: path).resolvingSymlinksInPath())
        }
    }

    func excludeCleanPath(_ url: URL) {
        guard !isCleaningCaches else { return }
        excludedCleanPaths.insert(url.standardizedFileURL.path)
        persistCleanExclusions()
    }

    func excludeCleanCategory(_ category: String) {
        guard !isCleaningCaches else { return }
        excludedCleanCategories.insert(category)
        persistCleanExclusions()
    }

    func restoreCleanExclusion(path: String? = nil, category: String? = nil) {
        guard !isCleaningCaches else { return }
        if let path { excludedCleanPaths.remove(path) }
        if let category { excludedCleanCategories.remove(category) }
        persistCleanExclusions()
    }

    private func persistCleanExclusions() {
        UserDefaults.standard.set(excludedCleanPaths.sorted(), forKey: "leaf.clean.excludedPaths")
        UserDefaults.standard.set(excludedCleanCategories.sorted(), forKey: "leaf.clean.excludedCategories")
        cleanCandidates.removeAll { isExcludedFromCleanup($0) }
        selectedCleanItems.formIntersection(Set(cleanCandidates.map(\.url)))
    }

    func scanAIData() async {
        guard !isScanning, !isCleaningAI else { return }
        isScanning = true
        aiMessage = nil
        selectedAIItems = []
        do {
            let age = aiConversationAge
            let records = try await Task.detached(priority: .utility) {
                try await AIDataScanner.scan(age: age)
            }.value
            aiDataRecords = records
            hasScannedAI = true
            aiMessage = records.isEmpty ? LanguageStore.shared.text(.aiNone) : LanguageStore.shared.text(.aiFound(records.count))
        } catch {
            aiMessage = LanguageStore.shared.text(.scanFailed(error.localizedDescription))
        }
        isScanning = false
    }

    var selectedAIRecords: [AIDataRecord] {
        aiDataRecords.filter { selectedAIItems.contains($0.url) }
    }

    var aiTrashCandidates: [AIDataRecord] {
        selectedAIRecords.filter { $0.canMoveToTrash }
    }

    func toggleAIItem(_ record: AIDataRecord) {
        guard !isCleaningAI, !isScanning else { return }
        if selectedAIItems.contains(record.url) {
            selectedAIItems.remove(record.url)
        } else {
            selectedAIItems.insert(record.url)
        }
    }

    func moveSelectedAIDataToTrash() async {
        guard !isCleaningAI, !isScanning else { return }
        let selected = aiTrashCandidates
        guard !selected.isEmpty else { return }
        isCleaningAI = true
        var moved = 0
        var failures = 0
        var movedBytes: Int64 = 0
        for record in selected {
            do {
                if let snapshot = record.sessionSnapshot {
                    guard !(try AIToolActivity.activeTools()).contains(record.tool) else { throw AISessionError.activeTool }
                    try AISessionCatalog.validate(session: record.url, reviewed: snapshot)
                } else {
                    let idle = await Task.detached(priority: .utility) {
                        AIDataScanner.cacheIsIdle(record.url)
                    }.value
                    guard idle, !Task.isCancelled else { throw AISessionError.activeTool }
                }
                var resultingURL: NSURL?
                try FileManager.default.trashItem(at: record.url, resultingItemURL: &resultingURL)
                if let companion = record.sessionSnapshot?.companion {
                    do {
                        try FileManager.default.trashItem(at: companion, resultingItemURL: nil)
                    } catch {
                        // Restore the transcript when its associated files cannot move.
                        if let trashed = resultingURL { try FileManager.default.moveItem(at: trashed as URL, to: record.url) }
                        throw error
                    }
                }
                moved += 1
                movedBytes += record.size
            } catch {
                failures += 1
            }
        }
        selectedAIItems = []
        isCleaningAI = false
        if moved > 0 || failures > 0 {
            recordActivity(ActivityRecord(kind: .cleanup,
                                          title: LanguageStore.shared.text(.aiTrashTitle),
                                          detail: failures == 0 ? LanguageStore.shared.text(.aiTrashDetailSuccess) : LanguageStore.shared.text(.aiTrashDetailPartial),
                                          itemCount: moved,
                                          bytes: movedBytes,
                                          succeeded: failures == 0))
        }
        Task {
            await scanAIData()
            aiMessage = LanguageStore.shared.text(.aiTrashSummary(moved: moved, failed: failures))
            if failures > 0 { aiMessage = (aiMessage ?? "") + " " + tr("部分项目已变化或工具正在运行，请退出工具并重新扫描。") }
        }
    }

    func refreshCacheApplicationState() {
        let applications = CacheApplicationOwnership.runningOwners(of: cleanCandidates.map(\.url))
        runningCacheApplications = applications
        let bundles = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let activeRecipes = CleanupRecipeIntegration.activeURLs(details: cacheRecipeDetails, runningBundleIDs: bundles, recommendedCandidates: cleanCandidates)
        cleanCandidates = cleanCandidates.map { candidate in
            var refreshed = candidate
            refreshed.isInUse = activeRecipes.contains(candidate.url)
            return refreshed
        }
    }

    func requestCacheApplicationReview() {
        guard !isScanning, !isCleaningCaches, !isQuittingCacheApplications else { return }
        refreshCacheApplicationState()
        cacheApplicationsToQuit = runningCacheApplications
        pendingCacheCleanup = []
    }

    func cancelPendingCacheCleanup() {
        pendingCacheCleanup = []
        cacheApplicationsToQuit = []
        cancelCacheOperationRequested = true
    }

    func quitCacheApplicationsAndContinue() async {
        guard !isScanning, !isCleaningCaches, !isQuittingCacheApplications else { return }
        let applications = cacheApplicationsToQuit.filter(\.canRequestQuit)
        guard !applications.isEmpty else { return }
        isQuittingCacheApplications = true
        cancelCacheOperationRequested = false
        for app in applications { _ = CacheApplicationOwnership.requestNormalQuit(app) }
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline, !cancelCacheOperationRequested {
            let remaining = applications.contains { reviewed in
                guard let current = NSRunningApplication(processIdentifier: reviewed.id) else { return false }
                return current.launchDate == reviewed.launchDate && !current.isTerminated
            }
            if !remaining { break }
            try? await Task.sleep(for: .milliseconds(200))
        }
        isQuittingCacheApplications = false
        refreshCacheApplicationState()
        if cancelCacheOperationRequested {
            cleanMessage = tr("已停止等待退出，未开始清理。")
            return
        }
        let intended = pendingCacheCleanup
        let scope = intended.isEmpty ? cleanCandidates.map(\.url) : Array(intended)
        cacheApplicationsToQuit = CacheApplicationOwnership.runningOwners(of: scope)
        guard cacheApplicationsToQuit.isEmpty else {
            cleanMessage = tr("部分应用尚未退出，请处理保存提示后重试；不会强制退出。")
            return
        }
        if intended.isEmpty {
            await scanCaches()
            cleanMessage = tr("应用已退出，请审阅并选择缓存项目。")
        } else {
            // Quitting can flush caches. Rebuild the review for the same selected
            // catalog paths before continuing the already confirmed cleanup.
            await scanCaches()
            selectedCleanItems = intended
            pendingCacheCleanup = []
            await moveSelectedCachesToTrash()
        }
    }

    func skipOccupiedCachesAndContinue() async {
        guard !isQuittingCacheApplications, !isCleaningCaches else { return }
        let intended = pendingCacheCleanup
        pendingCacheCleanup = []
        cacheApplicationsToQuit = []
        refreshCacheApplicationState()
        selectedCleanItems = intended
        guard !selectedCleanItems.isEmpty else {
            cleanMessage = tr("没有可继续清理的未占用项目。")
            return
        }
        await moveSelectedCachesToTrash(skippingOccupied: true)
    }

    func cancelCacheCleanup() {
        cancelCacheOperationRequested = true
        cacheItemValidationTask?.cancel()
    }

    func moveSelectedCachesToTrash(skippingOccupied: Bool = true) async {
        guard !isCleaningCaches, !isScanning, !isQuittingCacheApplications else { return }
        refreshCacheApplicationState()
        let selected = cleanCandidates.filter { selectedCleanItems.contains($0.url) && !isExcludedFromCleanup($0) }
        guard !selected.isEmpty else { return }
        let occupied = selected.filter(\.isInUse)
        if !occupied.isEmpty && !skippingOccupied {
            pendingCacheCleanup = Set(selected.map(\.url))
            cacheApplicationsToQuit = CacheApplicationOwnership.runningOwners(of: occupied.map(\.url))
            cleanMessage = tr("清理前发现应用占用，请选择退出应用或跳过占用项。")
            return
        }
        isCleaningCaches = true
        cancelCacheOperationRequested = false
        cacheCleanupResults = []
        cacheCleanupSummary = nil
        cacheCleanupCompleted = 0
        cacheCleanupTotal = selected.count
        for candidate in selected {
            if cancelCacheOperationRequested {
                cacheCleanupResults.append(CacheCleanupItemResult(url: candidate.url, bytes: 0, outcome: .cancelled))
            } else if isExcludedFromCleanup(candidate) {
                cacheCleanupResults.append(CacheCleanupItemResult(url: candidate.url, bytes: 0, outcome: .excluded))
            } else if candidate.isInUse {
                cacheCleanupResults.append(CacheCleanupItemResult(url: candidate.url, bytes: 0, outcome: .active))
            } else {
                do {
                    guard let review = candidate.review else { throw CacheReviewError.unreadable }
                    let recipe = cacheRecipeDetails[candidate.url]
                    let bundles = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
                    let validator = Task.detached(priority: .utility) {
                        if let recipe {
                            try CleanupRecipeIntegration.validateBeforeTrash(recipe, runningBundleIDs: bundles)
                        }
                        try Task.checkCancellation()
                        let review = try CacheTreeReview.capture(candidate.url)
                        return review
                    }
                    cacheItemValidationTask = validator
                    defer { cacheItemValidationTask = nil }
                    let current = try await validator.value
                    guard current == review else { throw CacheReviewError.changed }
                    guard !cancelCacheOperationRequested else { throw CancellationError() }
                    
                    if let recipe {
                        let currentBundles = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
                        guard CleanupRecipeIntegration.activeURLs(details: [candidate.url: recipe], runningBundleIDs: currentBundles).isEmpty else {
                            throw CacheReviewError.activeApplication
                        }
                    }
                    try await Task.detached(priority: .userInitiated) {
                        switch FileUsageProbe.treeStatus(of: candidate.url) {
                        case .inUse: throw CacheReviewError.activeApplication
                        case .unknown: throw CacheReviewError.unreadable
                        case .idle: break
                        }
                        guard try CacheTreeReview.capture(candidate.url) == current else { throw CacheReviewError.changed }
                        try FileManager.default.trashItem(at: candidate.url, resultingItemURL: nil)
                    }.value
                    cacheCleanupResults.append(CacheCleanupItemResult(url: candidate.url, bytes: current.size, outcome: .moved))
                } catch is CancellationError {
                    cacheCleanupResults.append(CacheCleanupItemResult(url: candidate.url, bytes: 0, outcome: .cancelled))
                } catch CacheReviewError.changed {
                    cacheCleanupResults.append(CacheCleanupItemResult(url: candidate.url, bytes: 0, outcome: .changed))
                } catch CacheReviewError.activeApplication {
                    cacheCleanupResults.append(CacheCleanupItemResult(url: candidate.url, bytes: 0, outcome: .active))
                } catch CacheReviewError.unreadable {
                    cacheCleanupResults.append(CacheCleanupItemResult(url: candidate.url, bytes: 0, outcome: .failed, error: tr("无法完整审阅目录，已保留此项。")))
                } catch let error as CleanupRecipeIntegrationError {
                    let outcome: CacheCleanupItemResult.Outcome
                    switch error {
                    case .changed: outcome = .changed
                    case .ownerActive, .activityUnknown: outcome = .active
                    case .outsideCatalog, .incomplete: outcome = .failed
                    }
                    cacheCleanupResults.append(CacheCleanupItemResult(url: candidate.url, bytes: 0, outcome: outcome, error: tr(error.localizedDescription)))
                } catch {
                    cacheCleanupResults.append(CacheCleanupItemResult(url: candidate.url, bytes: 0, outcome: .failed, error: tr(error.localizedDescription)))
                }
            }
            cacheCleanupCompleted += 1
        }
        let results = cacheCleanupResults
        let moved = results.filter { $0.outcome == .moved }
        let incomplete = results.count - moved.count
        let summary = CacheCleanupSummary(results: results)
        cacheCleanupSummary = summary
        let detail = results.map { result in
            let status: String
            switch result.outcome {
            case .moved: status = tr("已移入废纸篓")
            case .changed: status = tr("已变化，请重新审阅")
            case .active: status = tr("应用占用，已跳过")
            case .cancelled: status = tr("已取消")
            case .excluded: status = tr("已排除")
            case .failed: status = result.error ?? tr("失败")
            }
            return result.url.path + " — " + status
        }.joined(separator: "\n")
        recordActivity(ActivityRecord(kind: .cleanup, title: LanguageStore.shared.text(.cacheTrashTitle),
            detail: detail, itemCount: moved.count, bytes: summary.movedBytes, succeeded: incomplete == 0))
        selectedCleanItems = []
        isCleaningCaches = false
        await scanCaches(selectRecommended: false, preservingCleanupResults: true)
        cleanMessage = String(format: tr("已移入废纸篓 %d 项（%@）；%d 项未处理，可从废纸篓恢复。"), moved.count, formattedBytes(summary.movedBytes), incomplete)
    }

    func refreshQuickLookCache() async {
        guard !isOptimizingQuickLook else { return }
        isOptimizingQuickLook = true
        let result = await Task.detached(priority: .utility) { () -> (Bool, String) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
            process.arguments = ["-r", "cache"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                return (process.terminationStatus == 0, "qlmanage 退出状态：\(process.terminationStatus)")
            } catch {
                return (false, error.localizedDescription)
            }
        }.value
        recordActivity(ActivityRecord(kind: .optimization,
                                      title: LanguageStore.shared.text(.quickLookTitle),
                                      detail: result.0 ? LanguageStore.shared.text(.quickLookSuccess(result.1)) : LanguageStore.shared.text(.quickLookFailure(result.1)),
                                      itemCount: 0,
                                      bytes: 0,
                                      succeeded: result.0))
        isOptimizingQuickLook = false
    }

    func recordActivity(_ event: ActivityRecord) {
        activityEvents.insert(event, at: 0)
        if activityEvents.count > 500 { activityEvents = Array(activityEvents.prefix(500)) }
        if let data = try? JSONEncoder().encode(activityEvents) {
            UserDefaults.standard.set(data, forKey: "leaf.activityEvents")
        }
    }

    func adoptApplicationInventory(_ applications: [InstalledApplication]) {
        appRecords = applications.map { app in
            AppRecord(id: app.id, name: app.name, url: app.url, version: app.version, updateSource: app.source.rawValue)
        }
    }

    func loadApplications() async {
        guard !isScanning else { return }
        isScanning = true
        appOperationMessage = nil
        defer { isScanning = false }
        do {
            let snapshot = try await Task.detached(priority: .utility) { try ApplicationInventory.scan() }.value
            adoptApplicationInventory(snapshot.applications)
            if !snapshot.issues.isEmpty {
                appOperationMessage = softwareText("部分位置无法完整读取：\(snapshot.issues.count) 项。", "Some locations could not be read completely: \(snapshot.issues.count).")
            }
        } catch { appOperationMessage = error.localizedDescription }
    }

    private func refreshCPU() {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let user = UInt64(info.cpu_ticks.0)
        let system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2)
        let nice = UInt64(info.cpu_ticks.3)
        let current = (user + system + nice, idle)
        if let previous = lastCPUTicks {
            let busyDelta = current.0 &- previous.0
            let idleDelta = current.1 &- previous.1
            let total = busyDelta + idleDelta
            if total > 0 {
                cpuUsage = min(1, Double(busyDelta) / Double(total))
                cpuSamples.append(cpuUsage)
                if cpuSamples.count > 18 { cpuSamples.removeFirst(cpuSamples.count - 18) }
            }
        }
        lastCPUTicks = current
    }

    private func refreshGPU() {
        gpuUsage = GPUUtilizationReader.fraction()
        guard let gpuUsage else { return }
        gpuSamples.append(gpuUsage)
        if gpuSamples.count > 18 { gpuSamples.removeFirst(gpuSamples.count - 18) }
    }

    private func refreshMemory() {
        var statistics = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let pageSize = Int64(vm_page_size)
        let usedPages = Int64(statistics.active_count + statistics.wire_count + statistics.compressor_page_count)
        memoryUsed = max(0, usedPages * pageSize)
    }

    private func refreshDisk() {
        do {
            let values = try URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey])
            diskTotal = Int64(values.volumeTotalCapacity ?? 0)
            let available = Int64(values.volumeAvailableCapacity ?? 0)
            diskUsed = max(0, diskTotal - available)
        } catch {
            diskTotal = 0
            diskUsed = 0
        }
        refreshDiskActivity()
    }

    private func refreshDiskActivity() {
        let placed = StatusBarSettingsStore.shared.placedMetrics
        guard placed.contains(.diskReadRate) || placed.contains(.diskWriteRate) else {
            diskReadRate = 0
            diskWriteRate = 0
            lastDiskActivitySample = nil
            return
        }
        guard let counters = DiskActivityReader.cumulativeBytes() else { return }
        let now = Date()
        if let previous = lastDiskActivitySample {
            let elapsed = max(now.timeIntervalSince(previous.2), 0.001)
            diskReadRate = networkRate(current: counters.read, previous: previous.0, elapsed: elapsed)
            diskWriteRate = networkRate(current: counters.write, previous: previous.1, elapsed: elapsed)
        }
        lastDiskActivitySample = (counters.read, counters.write, now)
    }

    private func refreshNetwork() {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return }
        defer { freeifaddrs(head) }
        var incoming: UInt64 = 0
        var outgoing: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let interface = current.pointee
            let name = String(cString: interface.ifa_name)
            if name != "lo0", let raw = interface.ifa_data {
                let data = raw.assumingMemoryBound(to: if_data.self).pointee
                incoming &+= UInt64(data.ifi_ibytes)
                outgoing &+= UInt64(data.ifi_obytes)
            }
            cursor = interface.ifa_next
        }
        let now = Date()
        if let previous = lastNetworkSample {
            let elapsed = max(now.timeIntervalSince(previous.2), 0.001)
            // Interface counters can reset when a network service reconnects.
            // Treat a reset as a fresh sample and clamp before converting so
            // a wrapped UInt64 delta cannot trap the process as an Int64.
            networkDownloadRate = networkRate(current: incoming, previous: previous.0, elapsed: elapsed)
            networkUploadRate = networkRate(current: outgoing, previous: previous.1, elapsed: elapsed)
        }
        networkTotalReceived = incoming > UInt64(Int64.max) ? Int64.max : Int64(incoming)
        networkTotalSent = outgoing > UInt64(Int64.max) ? Int64.max : Int64(outgoing)
        lastNetworkSample = (incoming, outgoing, now)
    }

    private func networkRate(current: UInt64, previous: UInt64, elapsed: TimeInterval) -> Int64 {
        guard current >= previous else { return 0 }
        let rate = Double(current - previous) / elapsed
        guard rate.isFinite, rate > 0 else { return 0 }
        // Double(Int64.max) rounds up to 2^63, which is outside Int64's
        // representable range. Keep a wide safety margin before conversion.
        guard rate < Double(Int64.max) / 2 else { return Int64.max }
        return Int64(rate)
    }

    func requestProcessStop(_ review: ProcessInspection) {
        guard let identity = review.record.identity, !stoppingProcesses.contains(identity) else { return }
        stoppingProcesses.insert(identity)
        processActionMessage = nil
        Task { [weak self] in
            let message: String
            do { message = try await ProcessActions.requestStop(review) }
            catch { message = (error as? ProcessActionError)?.message ?? error.localizedDescription }
            guard let self else { return }
            self.processActionMessage = review.record.name + ": " + message
            self.stoppingProcesses.remove(identity)
            self.refreshProcesses()
        }
    }

    private func refreshProcesses() {
        guard processScanTask == nil else { return }
        let previous = lastProcessTimes
        processScanTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) { try autoreleasepool { try ProcessSampler.sample(previous: previous) } }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                guard let self, !Task.isCancelled else { return }
                self.processRecords = result.records
                self.lastProcessTimes = result.times
                self.processDiscoveredCount = result.discovered
                self.processSampleIsPartial = result.isPartial
                self.processSampleDate = result.sampledAt
                self.processSampleError = nil
            } catch {
                guard let self else { return }
                if !(error is CancellationError) { self.processSampleError = error.localizedDescription }
            }
            self?.processScanTask = nil
        }
    }

}

/// Navigation changes rarely and should not ride on the high-frequency
/// telemetry object. Keeping it separate prevents one-second metric samples
/// from invalidating the entire window tree (especially the display mode grid).
@MainActor
final class AppNavigationState: ObservableObject {
    @Published var selectedSection: AppSection = .clean
}

private enum CacheScanner {
    static func scan(runningBundleIDs: Set<String>, runningAppNames: Set<String>, progress: @Sendable (String) -> Void) throws -> CacheScanSnapshot {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let roots: [(URL, String?)] = [
            (home.appendingPathComponent("Library/Caches", isDirectory: true), nil),
            (home.appendingPathComponent("Library/Developer/Xcode/DerivedData", isDirectory: true), "开发工具"),
            (home.appendingPathComponent("Library/Developer/CoreSimulator/Caches", isDirectory: true), "开发工具"),
            (home.appendingPathComponent("Library/Logs", isDirectory: true), "用户日志")
        ]
        var candidates: [CleanCandidate] = []
        var scanIssues: [String] = []
        var lastProgress = ContinuousClock.now - .seconds(1)
        for (root, fixedCategory) in roots {
            try Task.checkCancellation()
            guard FileManager.default.fileExists(atPath: root.path) else { continue }
            let children = try FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey],
                options: []
            )
            for child in children {
                try Task.checkCancellation()
                if CleanupRecipeScanner.isBrowserCacheContainer(child) { continue }
                if lastProgress.duration(to: .now) >= .milliseconds(250) {
                    progress(child.lastPathComponent)
                    lastProgress = .now
                }
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey])
                guard values?.isSymbolicLink != true else { continue }
                guard values?.isDirectory == true || values?.isRegularFile == true else { continue }
                try Task.checkCancellation()
                var review: CacheTreeReview?
                var issue: String?
                do { review = try CacheTreeReview.capture(child) }
                catch is CancellationError { throw CancellationError() }
                catch { issue = error.localizedDescription }
                guard review == nil || review!.size > 0 else { continue }
                let category = fixedCategory ?? classify(child)
                let isInUse = false
                candidates.append(CleanCandidate(url: child, category: category, size: review?.size ?? 0, modifiedAt: values?.contentModificationDate, isInUse: isInUse, review: review, scanIssue: issue))
            }
        }
        let containersRoot = home.appendingPathComponent("Library/Containers", isDirectory: true)
        if FileManager.default.fileExists(atPath: containersRoot.path) {
            if !isSafeDirectory(containersRoot, within: home) {
                scanIssues.append("\(containersRoot.path): not-directory-or-symbolic-link")
            } else {
                do {
                    let containers = try FileManager.default.contentsOfDirectory(at: containersRoot, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                    for container in containers {
                        try Task.checkCancellation()
                        let identifier = container.lastPathComponent
                        guard identifier.range(of: #"^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$"#, options: .regularExpression) != nil,
                              isSafeDirectory(container, within: home) else { continue }
                        let cacheURL = container.appendingPathComponent("Data", isDirectory: true)
                            .appendingPathComponent("Library", isDirectory: true)
                            .appendingPathComponent("Caches", isDirectory: true)
                        guard isSafeDirectory(cacheURL, within: home) else { continue }
                        if lastProgress.duration(to: .now) >= .milliseconds(250) {
                            progress(identifier + " · sandbox cache")
                            lastProgress = .now
                        }
                        var review: CacheTreeReview?
                        var issue: String?
                        do { review = try CacheTreeReview.capture(cacheURL) }
                        catch is CancellationError { throw CancellationError() }
                        catch { issue = error.localizedDescription }
                        guard review == nil || review!.size > 0 else { continue }
                        let running = false
                        candidates.append(CleanCandidate(url: cacheURL, category: classify(identifier), size: review?.size ?? 0,
                                                         modifiedAt: (try? FileManager.default.attributesOfItem(atPath: cacheURL.path)[.modificationDate]) as? Date,
                                                         isInUse: running, review: review, scanIssue: issue))
                    }
                } catch is CancellationError { throw CancellationError() }
                catch { scanIssues.append("\(containersRoot.path): directory-unreadable") }
            }
        }
        try Task.checkCancellation()
        progress("Chrome / Chromium / npm / pnpm / SwiftPM / Cargo / Gradle")
        let integrated = try CleanupRecipeIntegration.integrate(existing: candidates, runningBundleIDs: runningBundleIDs)
        return CacheScanSnapshot(candidates: integrated.candidates, recipes: integrated.details, issues: integrated.issues + scanIssues)
    }

    private static func isSafeDirectory(_ url: URL, within home: URL) -> Bool {
        let homePath = home.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(homePath.hasSuffix("/") ? homePath : homePath + "/"),
              url.resolvingSymlinksInPath().standardizedFileURL.path == path,
              let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    static func isInUse(_ url: URL, runningBundleIDs: Set<String>, runningAppNames: Set<String>) -> Bool {
        runningBundleIDs.contains { CacheApplicationOwnership.matches(url, bundleID: $0, name: "") }
            || runningAppNames.contains { CacheApplicationOwnership.matches(url, bundleID: "", name: $0) }
    }

    private static func classify(_ url: URL) -> String {
        classify(url.lastPathComponent)
    }

    private static func classify(_ component: String) -> String {
        let name = component.lowercased()
        if ["codex", "claude", "cursor", "ollama", "copilot", "openai", "anthropic", "opencode", "qoder", "trae", "grok", "antigravity"].contains(where: name.contains) {
            return "AI 工具"
        }
        if ["wechat", "weixin", "wx", "discord", "telegram", "slack", "zoom", "teams", "whatsapp", "qq"].contains(where: name.contains) {
            return "通讯工具"
        }
        if ["xcode", "swiftpm", "npm", "yarn", "pnpm", "cargo", "gradle", "maven", "jetbrains", "com.apple.dt"].contains(where: name.contains) {
            return "开发工具"
        }
        if name.hasPrefix("com.apple.") { return "系统缓存" }
        return "App 缓存与日志"
    }

    private static func folderSize(at url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: []) else {
            return Int64((try? url.resourceValues(forKeys: keys).fileSize) ?? 0)
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }
}

enum AIDataScanner {
    static func scan(
        age: AIConversationAge,
        home: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
        activeToolNames: Set<String>? = nil
    ) async throws -> [AIDataRecord] {
        let session = await LanguageStore.shared.text(.aiSession)
        let worktree = await LanguageStore.shared.text(.aiWorktree)
        let visualization = await LanguageStore.shared.text(.aiVisualization)
        let appCache = await LanguageStore.shared.text(.aiAppCache)
        let riskSession = await LanguageStore.shared.text(.riskSession)
        let riskWorktree = await LanguageStore.shared.text(.riskWorktree)
        let riskVisualization = await LanguageStore.shared.text(.riskVisualization)
        let riskClaude = await LanguageStore.shared.text(.riskClaude)
        let riskAppCache = await LanguageStore.shared.text(.riskAppCache)
        let activeTools = try activeToolNames ?? AIToolActivity.activeTools()
        let applicationData = await tr("应用数据")
        let protectedReason = await tr("包含会话、设置或数据库，仅供查看。")
        let activeReason = await tr("工具正在运行，请退出后重新扫描。")
        let cacheReason = await tr("可勾选，清理时跳过占用中或状态不明的缓存。")
        let sessionReason = await tr("旧会话默认不勾选；清理会同时移动关联文件，可从废纸篓恢复。")
        var roots: [(URL, String, String, String, Bool)] = [
            (home.appendingPathComponent(".codex/sessions", isDirectory: true), "Codex", session, riskSession, false),
            (home.appendingPathComponent(".codex/worktrees", isDirectory: true), "Codex", worktree, riskWorktree, false),
            (home.appendingPathComponent(".codex/visualizations", isDirectory: true), "Codex", visualization, riskVisualization, false),
            (home.appendingPathComponent(".claude/projects", isDirectory: true), "Claude Code", session, riskClaude, false),
            (home.appendingPathComponent(".cursor/projects", isDirectory: true), "Grok Build", session, riskSession, false),
            (home.appendingPathComponent(".qoder-cn/app", isDirectory: true), "Qoder", session, riskSession, false),
            (home.appendingPathComponent(".trae-cn", isDirectory: true), "Trae", session, riskSession, false),
            (home.appendingPathComponent(".gemini/antigravity-ide/brain", isDirectory: true), "Antigravity", session, riskSession, false),
            (home.appendingPathComponent(".gemini/antigravity-ide/conversations", isDirectory: true), "Antigravity", session, riskSession, false),
            (home.appendingPathComponent("Library/Application Support/Grok Bot/dune-reliability/sessions", isDirectory: true), "Grok", session, riskSession, false)
        ]
        if age != .keepAll { roots.removeAll { $0.0.path == home.appendingPathComponent(".claude/projects").path } }

        // Include only explicitly named, regenerable cache directories inside
        // each tool's own support folder. Project, conversation, and database
        // locations remain visible for accounting but are never removable here.
        let cacheLocations: [(tool: String, base: String, paths: [String])] = [
            ("Grok Build", "Library/Application Support/Cursor", [
                "Cache", "Code Cache", "GPUCache", "DawnGraphiteCache", "DawnWebGPUCache",
                "CachedData", "CachedProfilesData", "Shared Dictionary/cache",
                "Service Worker/ScriptCache"
            ]),
            ("Qoder", "Library/Application Support/QoderCN", [
                "Cache", "Code Cache", "GPUCache", "DawnGraphiteCache", "DawnWebGPUCache",
                "CachedData", "CachedProfilesData", "CachedExtensionVSIXs", "Shared Dictionary/cache"
            ]),
            ("Trae", ".trae-cn", ["Cache", "cache", "Code Cache", "GPUCache"]),
            ("Antigravity", ".gemini/antigravity-ide", ["Cache", "cache", "Code Cache", "GPUCache"]),
            ("Grok", "Library/Application Support/Grok Bot", [
                "Cache", "Code Cache", "GPUCache", "DawnGraphiteCache", "DawnWebGPUCache",
                "attachment-image-cache", "v8-code-cache", "link-favicon-cache", "link-preview-cache",
                "plugin-logo-cache", "Shared Dictionary/cache"
            ])
        ]
        let riskCache = riskAppCache
        for entry in cacheLocations {
            let base = home.appendingPathComponent(entry.base, isDirectory: true)
            for relativePath in entry.paths {
                appendCacheRoot(base.appendingPathComponent(relativePath, isDirectory: true), tool: entry.tool,
                               category: appCache, risk: riskCache, to: &roots)
            }
            appendPartitionCaches(under: base, tool: entry.tool, category: appCache, risk: riskCache, to: &roots)
        }
        // Qoder keeps a small set of endpoint and DNS cache files in this
        // dedicated cache directory; its app databases remain read-only.
        appendCacheRoot(home.appendingPathComponent(".qoder-cn/.cache", isDirectory: true), tool: "Qoder",
                        category: appCache, risk: riskCache, to: &roots)

        for tool in AIToolCatalog.additionalTools {
            for directory in tool.protectedDirectories {
                roots.append((home.appendingPathComponent(directory, isDirectory: true), tool.name,
                              applicationData, protectedReason, false))
            }
            for directory in tool.cacheDirectories {
                appendCacheRoot(home.appendingPathComponent(directory, isDirectory: true), tool: tool.name,
                                category: appCache, risk: riskCache, to: &roots)
            }
            for directory in tool.supportDirectories {
                let base = home.appendingPathComponent("Library/Application Support", isDirectory: true)
                    .appendingPathComponent(directory, isDirectory: true)
                for leaf in AIToolCatalog.generatedCacheLeaves {
                    appendCacheRoot(base.appendingPathComponent(leaf, isDirectory: true), tool: tool.name,
                                    category: appCache, risk: riskCache, to: &roots)
                }
                appendPartitionCaches(under: base, tool: tool.name, category: appCache, risk: riskCache, to: &roots)
            }
        }

        let appCaches = home.appendingPathComponent("Library/Caches", isDirectory: true)
        if let children = try? FileManager.default.contentsOfDirectory(at: appCaches, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) {
            for child in children {
                guard isSafeDirectory(child), let tool = toolName(forCacheDirectory: child.lastPathComponent) else { continue }
                roots.append((child, tool, appCache, riskAppCache, true))
            }
        }

        var results: [AIDataRecord] = []
        var seenDirectories = Set<String>()
        for (url, tool, category, risk, removable) in roots {
            try Task.checkCancellation()
            guard isSafeDirectory(url) else { continue }
            // Alias spellings can refer to the same directory on macOS's
            // case-insensitive volumes. Count and offer it only once.
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let device = attributes[.systemNumber] as? NSNumber,
                  let inode = attributes[.systemFileNumber] as? NSNumber,
                  seenDirectories.insert("\(device):\(inode)").inserted else { continue }
            let measurements = folderMeasurements(at: url)
            let active = activeTools.contains(tool)
            let highRisk = [riskSession, riskWorktree, riskClaude].contains(risk)
            results.append(AIDataRecord(url: url, tool: tool, category: category, size: measurements.size,
                                        itemCount: measurements.count, risk: removable && active ? cacheReason : risk,
                                        canMoveToTrash: removable, isHighRisk: highRisk, isInUse: active && !removable))
        }
        let oldSessions = try AISessionCatalog.claudeSessions(home: home, age: age)
        for (url, snapshot) in oldSessions {
            let active = activeTools.contains("Claude Code")
            results.append(AIDataRecord(url: url, tool: "Claude Code", category: session, size: snapshot.size,
                                        itemCount: snapshot.files.filter { $0.bytes > 0 }.count,
                                        risk: active ? activeReason : sessionReason, canMoveToTrash: !active,
                                        isHighRisk: true, sessionSnapshot: snapshot, isInUse: active))
        }
        return results.sorted { $0.size > $1.size }
    }

    static func toolName(forCacheDirectory name: String) -> String? {
        if let tool = AIToolCatalog.toolName(forCacheDirectory: name) { return tool }
        let lower = name.lowercased()
        if lower.contains("codex") { return "Codex" }
        if lower.contains("claude") || lower.contains("anthropic") { return "Claude Code" }
        if lower.contains("cursor") || lower.contains("com.todesktop.230313mzl4w4u92") || lower.contains("grok build") { return "Grok Build" }
        if lower.contains("qoder") { return "Qoder" }
        if lower.contains("trae") { return "Trae" }
        if lower.contains("antigravity") { return "Antigravity" }
        if lower == "grok" || lower.contains("grok bot") || lower.contains("com.anysphere.sand") { return "Grok" }
        if lower.contains("ollama") { return "Ollama" }
        if lower.contains("copilot") { return "Copilot" }
        return nil
    }

    private static func appendCacheRoot(
        _ url: URL,
        tool: String,
        category: String,
        risk: String,
        to roots: inout [(URL, String, String, String, Bool)]
    ) {
        guard isSafeDirectory(url) else { return }
        let standardized = url.standardizedFileURL
        guard !roots.contains(where: { $0.0.standardizedFileURL == standardized }) else { return }
        roots.append((standardized, tool, category, risk, true))
    }

    private static func appendPartitionCaches(
        under base: URL,
        tool: String,
        category: String,
        risk: String,
        to roots: inout [(URL, String, String, String, Bool)]
    ) {
        let partitionRoot = base.appendingPathComponent("Partitions", isDirectory: true)
        if isSafeDirectory(partitionRoot),
           let partitions = try? FileManager.default.contentsOfDirectory(at: partitionRoot, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) {
            for partition in partitions where isSafeDirectory(partition) {
                for name in ["Cache", "Code Cache", "GPUCache", "DawnGraphiteCache", "DawnWebGPUCache", "Service Worker/CacheStorage"] {
                    appendCacheRoot(partition.appendingPathComponent(name, isDirectory: true), tool: tool, category: category, risk: risk, to: &roots)
                }
            }
        }
        let webStorageRoot = base.appendingPathComponent("WebStorage", isDirectory: true)
        if isSafeDirectory(webStorageRoot),
           let stores = try? FileManager.default.contentsOfDirectory(at: webStorageRoot, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) {
            for store in stores where isSafeDirectory(store) {
                appendCacheRoot(store.appendingPathComponent("CacheStorage", isDirectory: true), tool: tool, category: category, risk: risk, to: &roots)
            }
        }
    }

    static func cacheIsIdle(_ url: URL, probe: (URL) -> FileUsageProbe.Status = FileUsageProbe.treeStatus) -> Bool {
        isSafeDirectory(url) && probe(url) == .idle && isSafeDirectory(url)
    }

    private static func isSafeDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              values.isDirectory == true,
              values.isSymbolicLink != true else { return false }
        return url.resolvingSymlinksInPath().standardizedFileURL.path == url.standardizedFileURL.path
    }

    private static func folderMeasurements(at url: URL) -> (size: Int64, count: Int) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        var count = 0
        var total: Int64 = 0
        if let children = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: []) {
            count = children.count
        }
        if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: []) {
            for case let fileURL as URL in enumerator {
                guard let values = try? fileURL.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
                total += Int64(values.fileSize ?? 0)
            }
        } else {
            total = Int64((try? url.resourceValues(forKeys: keys).fileSize) ?? 0)
        }
        return (total, count)
    }
}

