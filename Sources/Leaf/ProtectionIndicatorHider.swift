import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import Foundation
import os

/// Coordinates hiding the macOS 27.3+ "System & App Protection Override" Live Activity
/// and fallback `AXVisualSupportAgent` menu bar icon without disabling SIP.
/// Adapted from Disbar (MIT License, github.com/stuible/disbar).
@MainActor
final class ProtectionIndicatorHider: ObservableObject {
    static let shared = ProtectionIndicatorHider()

    private static let hideMenuBarIconKey = "leaf.protectionIndicator.hideMenuBarIcon"
    private nonisolated static let visibleBackupKey = "leaf.protectionIndicator.originalMenuVisibility"
    private nonisolated static let trackedBackupKey = "leaf.protectionIndicator.originalTrackedEntry"

    private let targetBundleID = "com.apple.accessibility.AXVisualSupportAgent"
    private let statusItemKey = "NSStatusItem VisibleCC Item-0"
    private let workQueue = DispatchQueue(label: "com.leaf.protectionIndicator.controlCenter", qos: .utility)

    @Published private(set) var hideMenuBarIcon: Bool
    @Published private(set) var hideLiveActivities: Bool
    @Published private(set) var hasFullDiskAccess: Bool = false
    @Published private(set) var isAccessibilityTrusted: Bool = false
    @Published private(set) var isControlCenterApplied: Bool = false
    @Published private(set) var iconCurrentlyVisible: Bool? = nil
    @Published private(set) var statusError: String? = nil
    @Published private(set) var detectedClients: [ProtectionOverrideClient] = []
    @Published private(set) var isUpdatingLiveActivities: Bool = false
    @Published private(set) var isRestoring: Bool = false
    @Published private(set) var restoreMessage: String? = nil

    var isSupportedOS: Bool {
        ProtectionOverrideLiveActivity.isSupportedOS || ProtectionOverrideLiveActivity.isPrivateAPIAvailable
    }

    var isPrivateAPIAvailable: Bool {
        ProtectionOverrideLiveActivity.isPrivateAPIAvailable
    }

    var hasSavedBackups: Bool {
        UserDefaults.standard.object(forKey: Self.visibleBackupKey) != nil
            || UserDefaults.standard.object(forKey: Self.trackedBackupKey) != nil
            || ProtectionOverrideLiveActivity.hasSavedOriginals
    }

    // MARK: - Internal runtime state

    private var isMenuBarWatcherRunning = false
    private var isLiveActivityWatcherRunning = false
    private var session = 0
    private let sessionLock = OSAllocatedUnfairLock(initialState: 0)
    private var isApplying = false
    private var isFlipping = false
    private var pacing = ProtectionMenuBarPacing()
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var lastFlipAttempt: Date = .distantPast
    private var lastBlindFlipAt: Date = .distantPast
    private let blindFlipCooldown: TimeInterval = 5
    private var workspaceObservers: [NSObjectProtocol] = []
    private var verifyTimer: Timer?
    private var logWatcher: ProtectionIndicatorLogWatcher?
    private var pendingEventWork: [DispatchWorkItem] = []

    private var consecutiveFlipFailures = 0
    private var flipCooldownRounds = 0
    private var flipCooldown: TimeInterval { min(120 * pow(2, Double(flipCooldownRounds)), 30 * 60) }
    private var didStartOnce = false
    private var launchWindowEnds: Date = .distantPast
    private let iconSettleDelay: TimeInterval = 3
    private let loginSettleDelay: TimeInterval = 1.5
    private var restartPending = false
    private var connectedAgent: pid_t?
    private var replacementRetry: Task<Void, Never>?

    private var controlCenterPrefsDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.controlcenter/Library/Preferences")
    }

    private var controlCenterDomainPath: String {
        controlCenterPrefsDir
            .appendingPathComponent("group.com.apple.controlcenter")
            .path
    }

    private init() {
        hideMenuBarIcon = UserDefaults.standard.bool(forKey: Self.hideMenuBarIconKey)
        hideLiveActivities = ProtectionOverrideLiveActivity.isAutomaticEnabled
        hasFullDiskAccess = Self.fullDiskAccessGranted()
        isAccessibilityTrusted = AXIsProcessTrusted()
    }

    // MARK: - Public lifecycle & UI actions

    nonisolated static func fullDiskAccessGranted() -> Bool {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.controlcenter/Library/Preferences")
        if FileManager.default.isReadableFile(atPath: dir.appendingPathComponent("group.com.apple.controlcenter.plist").path) {
            return true
        }
        return (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) != nil
    }

    func startIfEnabled() {
        guard isSupportedOS else { return }
        if hideMenuBarIcon {
            startMenuBarHiding(userInitiated: false, triggerFlip: true)
        } else if hideLiveActivities {
            startLiveActivityOnlyWatching()
        }
    }

    /// Stops background watchers on app termination while keeping saved preferences intact.
    func handleApplicationWillTerminate() {
        stopAllWatchers()
    }

    func refreshStatus() {
        let fda = Self.fullDiskAccessGranted()
        let ax = AXIsProcessTrusted()
        hasFullDiskAccess = fda
        isAccessibilityTrusted = ax
        if fda && statusError != nil && !hideMenuBarIcon {
            statusError = nil
        }

        if hideMenuBarIcon && fda && !isMenuBarWatcherRunning {
            startMenuBarHiding(userInitiated: false, triggerFlip: true)
        } else if hideLiveActivities && fda && !isMenuBarWatcherRunning && !isLiveActivityWatcherRunning {
            startLiveActivityOnlyWatching()
        }

        ProtectionOverrideLiveActivity.loadDetectedClients { [weak self] clients in
            self?.detectedClients = clients
        }

        if ax {
            workQueue.async { [weak self] in
                let visible = Self.iconState().visible
                Task { @MainActor [weak self] in
                    self?.iconCurrentlyVisible = visible
                }
            }
        } else {
            iconCurrentlyVisible = nil
        }
    }

    func setHideMenuBarIcon(_ enabled: Bool) {
        restoreMessage = nil
        guard Self.fullDiskAccessGranted() else {
            hasFullDiskAccess = false
            hideMenuBarIcon = false
            UserDefaults.standard.set(false, forKey: Self.hideMenuBarIconKey)
            statusError = tr("需要授予「完全磁盘访问」权限，才能更新系统菜单栏允许列表。")
            return
        }
        hasFullDiskAccess = true
        hideMenuBarIcon = enabled
        UserDefaults.standard.set(enabled, forKey: Self.hideMenuBarIconKey)
        if enabled {
            resetEpisodePacing()
            Self.rearmAutomaticRestart()
            startMenuBarHiding(userInitiated: true, triggerFlip: true)
        } else {
            restoreMenuBarOnly { [weak self] ok in
                guard let self else { return }
                guard !self.hideMenuBarIcon else { return }
                if !ok {
                    self.statusError = tr("无法恢复菜单栏设置，请检查「完全磁盘访问」权限。")
                }
                if self.hideLiveActivities {
                    self.startLiveActivityOnlyWatching()
                }
            }
        }
    }

    func setHideLiveActivities(_ enabled: Bool) {
        restoreMessage = nil
        guard Self.fullDiskAccessGranted() else {
            hasFullDiskAccess = false
            hideLiveActivities = false
            UserDefaults.standard.set(false, forKey: ProtectionOverrideLiveActivity.automaticKey)
            return
        }
        hasFullDiskAccess = true
        hideLiveActivities = enabled
        isUpdatingLiveActivities = true
        ProtectionOverrideLiveActivity.setAllDetectedInBackground(enabled) { [weak self] clients in
            guard let self else { return }
            self.detectedClients = clients
            self.isUpdatingLiveActivities = false
            if enabled && !self.isMenuBarWatcherRunning {
                self.startLiveActivityOnlyWatching()
            } else if enabled && self.hideMenuBarIcon {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                    guard let self, self.hideMenuBarIcon else { return }
                    self.ensureHidden(forceRestart: false, triggerFlip: true, manual: true)
                }
            } else if !enabled && !self.hideMenuBarIcon {
                self.stopAllWatchers()
            }
        }
    }

    func reapplyNow() {
        restoreMessage = nil
        resetEpisodePacing()
        Self.rearmAutomaticRestart()
        if hideLiveActivities {
            ProtectionOverrideLiveActivity.hideAllInBackground()
        }
        if hideMenuBarIcon {
            ensureHidden(forceRestart: true, triggerFlip: true, manual: true)
        }
        refreshStatus()
    }

    func restoreAllDefaults() {
        guard !isRestoring else { return }
        isRestoring = true
        restoreMessage = nil
        statusError = nil

        hideMenuBarIcon = false
        hideLiveActivities = false
        UserDefaults.standard.set(false, forKey: Self.hideMenuBarIconKey)
        UserDefaults.standard.set(false, forKey: ProtectionOverrideLiveActivity.automaticKey)

        restoreMenuBarOnly { [weak self] menuOK in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let liveOK = await ProtectionOverrideLiveActivity.restore()
                self.isRestoring = false
                if menuOK && liveOK {
                    self.restoreMessage = tr("已恢复系统的实时活动与菜单栏默认设置。")
                } else {
                    self.restoreMessage = tr("部分设置未能恢复，请检查「完全磁盘访问」权限后重试。")
                }
                self.refreshStatus()
            }
        }
    }

    // MARK: - Watcher coordination

    private func bumpSession() -> Int {
        session += 1
        let current = session
        sessionLock.withLock { $0 = current }
        return current
    }

    private func startMenuBarHiding(userInitiated: Bool, triggerFlip: Bool) {
        isLiveActivityWatcherRunning = false
        if !didStartOnce {
            didStartOnce = true
            launchWindowEnds = Date().addingTimeInterval(Self.launchWindow)
        }
        if isMenuBarWatcherRunning {
            if userInitiated || triggerFlip {
                ensureHidden(forceRestart: false, triggerFlip: true, manual: userInitiated)
            }
            return
        }
        _ = bumpSession()
        isMenuBarWatcherRunning = true
        statusError = nil

        installObservers()
        ensureHidden(forceRestart: false, triggerFlip: triggerFlip || userInitiated, manual: userInitiated)
        startLogWatcher()

        verifyTimer?.invalidate()
        verifyTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.ensureHidden(forceRestart: false, triggerFlip: false, manual: false)
            }
        }
    }

    private func startLiveActivityOnlyWatching() {
        guard !isMenuBarWatcherRunning else { return }
        guard !isLiveActivityWatcherRunning else {
            ProtectionOverrideLiveActivity.hideAllInBackground()
            return
        }
        isLiveActivityWatcherRunning = true
        installObservers()
        startLogWatcher()
        ProtectionOverrideLiveActivity.hideAllInBackground()
    }

    private func startLogWatcher() {
        guard logWatcher == nil else { return }
        logWatcher = ProtectionIndicatorLogWatcher(
            onConnection: { [weak self] pid in
                self?.connectedAgent = pid
            },
            onEvent: { [weak self] in
                self?.handleLogEvent()
            }
        )
        logWatcher?.start()
    }

    private func stopAllWatchers() {
        _ = bumpSession()
        isMenuBarWatcherRunning = false
        isLiveActivityWatcherRunning = false
        pendingEventWork.forEach { $0.cancel() }
        pendingEventWork.removeAll()
        verifyTimer?.invalidate()
        verifyTimer = nil
        replacementRetry?.cancel()
        replacementRetry = nil
        connectedAgent = nil
        logWatcher?.stop()
        logWatcher = nil
        removeObservers()
    }

    private func restoreMenuBarOnly(completion: @escaping @MainActor (Bool) -> Void) {
        stopAllWatchers()
        let expectedSession = session
        isControlCenterApplied = false
        iconCurrentlyVisible = nil
        statusError = nil
        let domain = controlCenterDomainPath
        let target = targetBundleID
        let key = statusItemKey
        let lock = sessionLock
        workQueue.async {
            guard lock.withLock({ $0 }) == expectedSession else {
                DispatchQueue.main.async { completion(true) }
                return
            }
            let changed = UserDefaults.standard.object(forKey: Self.visibleBackupKey) != nil
                || UserDefaults.standard.object(forKey: Self.trackedBackupKey) != nil
            let ok = Self.restoreMenu(domain: domain, target: target, key: key)
            if ok && changed && lock.withLock({ $0 }) == expectedSession {
                Self.runProcess("/usr/bin/killall", arguments: ["MenuBarAgent"])
            }
            DispatchQueue.main.async { completion(ok) }
        }
    }

    private func handleLogEvent() {
        guard isMenuBarWatcherRunning || isLiveActivityWatcherRunning else { return }
        pendingEventWork.forEach { $0.cancel() }
        if isMenuBarWatcherRunning {
            pendingEventWork = [
                (0.25, DispatchWorkItem { [weak self] in self?.ensureHidden(forceRestart: false, triggerFlip: true, manual: false) }),
                (1.25, DispatchWorkItem { ProtectionOverrideLiveActivity.hideAllInBackground() }),
                (2.75, DispatchWorkItem { [weak self] in self?.ensureHidden(forceRestart: false, triggerFlip: true, manual: false) }),
            ].map { delay, work in
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
                return work
            }
        } else {
            pendingEventWork = [
                (0.3, DispatchWorkItem { ProtectionOverrideLiveActivity.hideAllInBackground() }),
                (1.5, DispatchWorkItem { ProtectionOverrideLiveActivity.hideAllInBackground() }),
            ].map { delay, work in
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
                return work
            }
        }
    }

    func ensureHidden(forceRestart: Bool = false, triggerFlip: Bool = false, manual: Bool = false) {
        guard isMenuBarWatcherRunning || forceRestart else { return }

        if hideLiveActivities {
            ProtectionOverrideLiveActivity.hideAllInBackground()
        }

        let fda = Self.fullDiskAccessGranted()
        hasFullDiskAccess = fda
        guard fda else {
            isControlCenterApplied = false
            statusError = tr("需要授予「完全磁盘访问」权限，才能更新系统菜单栏允许列表。")
            return
        }
        guard !isApplying, forceRestart || manual || !isFlipping else { return }
        isApplying = true

        let domain = controlCenterDomainPath
        let target = targetBundleID
        let key = statusItemKey
        let canRestart = !restartPending && (forceRestart ||
            (Self.automaticRestartsRemaining > 0 && uptime >= pacing.restartAfter))
        let trusted = AXIsProcessTrusted()
        isAccessibilityTrusted = trusted

        let inLaunchWindow = Date() < launchWindowEnds
        let mayEscalate = !forceRestart
            && Self.automaticRestartsRemaining > 0
            && consecutiveFlipFailures >= Self.flipsBeforeRestart
            && trusted
            && canRestart
        let watchIcon = !forceRestart && trusted && Self.episodeActive
        let startedSession = session

        workQueue.async { [weak self] in
            var escalate = false
            var confirmedHidden = false
            if mayEscalate || watchIcon {
                switch Self.iconState() {
                case .visible:
                    Self.noteIconVisible(inLaunchWindow: inLaunchWindow)
                    escalate = mayEscalate
                case .unavailable:
                    Self.interruptAbsence()
                case .hidden:
                    confirmedHidden = Self.noteIconAbsent()
                }
            }
            let result = Self.applyIfNeeded(
                domainPath: domain,
                targetBundleID: target,
                statusItemKey: key
            )
            let requested = forceRestart || escalate

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isApplying = false
                guard self.session == startedSession else { return }
                if confirmedHidden {
                    self.resetEpisodePacing()
                    self.iconCurrentlyVisible = false
                }
                switch result {
                case .alreadyApplied, .applied:
                    self.isControlCenterApplied = true
                    self.statusError = nil
                    if canRestart && requested {
                        self.requestRestart(manual: forceRestart)
                    } else if trusted {
                        self.removeIconIfVisible(manual: manual, allowRestartOnFailure: manual)
                    } else if triggerFlip || manual || result.changed {
                        self.performBlindLiveFlip(manual: manual)
                    }
                case .failed(let message):
                    self.isControlCenterApplied = false
                    self.statusError = message
                }
            }
        }
    }

    // MARK: - Restart budget & automatic icon removal

    private struct RestartBudget {
        var remaining = 3
        var episodeActive = false
        var launchEpisode = false
        var hiddenSince: Date?
    }

    private nonisolated static let confirmHiddenAfter: TimeInterval = 60
    private nonisolated static let budget = OSAllocatedUnfairLock(initialState: RestartBudget())
    private nonisolated static let launchWindow: TimeInterval = 120
    private nonisolated static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.leaf.app", category: "protectionMenuBar")

    private nonisolated static var automaticRestartsRemaining: Int { budget.withLock { $0.remaining } }
    private nonisolated static var episodeActive: Bool { budget.withLock { $0.episodeActive } }

    private nonisolated static var flipsBeforeRestart: Int {
        budget.withLock { ($0.launchEpisode && $0.remaining > 0) ? 1 : 2 }
    }

    private nonisolated static func noteIconVisible(inLaunchWindow: Bool) {
        budget.withLock { b in
            b.hiddenSince = nil
            guard !b.episodeActive else { return }
            b.episodeActive = true
            b.launchEpisode = inLaunchWindow
            if !inLaunchWindow { b.remaining = min(b.remaining, 1) }
        }
    }

    private nonisolated static func noteIconAbsent() -> Bool {
        let now = Date()
        let rearmed = budget.withLock { b -> Bool in
            if b.hiddenSince == nil { b.hiddenSince = now }
            guard b.episodeActive, let since = b.hiddenSince,
                  now.timeIntervalSince(since) >= confirmHiddenAfter else { return false }
            b.episodeActive = false
            b.remaining = 1
            return true
        }
        if rearmed { log.notice("Icon stayed hidden; automatic restart budget re-armed (1)") }
        return rearmed
    }

    private nonisolated static func takeAutomaticRestart() -> Bool {
        let left = budget.withLock { b -> Int? in
            guard b.remaining > 0 else { return nil }
            b.remaining -= 1
            return b.remaining
        }
        if let left {
            log.notice("Automatic MenuBarAgent restart (\(left) left until hidden)")
        } else {
            log.notice("Skipped MenuBarAgent restart: no automatic restarts left")
        }
        return left != nil
    }

    private nonisolated static func rearmAutomaticRestart() {
        budget.withLock { b in
            b.episodeActive = false
            b.hiddenSince = nil
            b.remaining = max(b.remaining, 2)
        }
    }

    private func resetEpisodePacing() {
        pacing = ProtectionMenuBarPacing()
        consecutiveFlipFailures = 0
        flipCooldownRounds = 0
    }

    private func retryAfterReplacement(oldPID: pid_t, manual: Bool = false) {
        replacementRetry?.cancel()
        replacementRetry = Task { @MainActor [weak self] in
            guard let self else { return }
            let deadline = self.uptime + 3
            while !Task.isCancelled && (self.isMenuBarWatcherRunning || manual) {
                let current = NSRunningApplication.runningApplications(
                    withBundleIdentifier: "com.apple.MenuBarAgent"
                ).first?.processIdentifier
                if let pid = current, pid != oldPID,
                   self.connectedAgent == pid || self.uptime >= deadline,
                   !self.isApplying && !self.isFlipping {
                    if AXIsProcessTrusted() {
                        guard manual || self.pacing.replacementReady(at: self.uptime) else { return }
                        self.removeIconIfVisible(manual: manual, allowRestartOnFailure: false)
                    } else {
                        self.performBlindLiveFlip(manual: manual)
                    }
                    return
                }
                if self.uptime >= deadline + 2 { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func requestRestart(manual: Bool) {
        guard !restartPending, isMenuBarWatcherRunning || manual,
              let oldPID = NSRunningApplication.runningApplications(
                withBundleIdentifier: "com.apple.MenuBarAgent"
              ).first?.processIdentifier,
              manual || Self.takeAutomaticRestart() else { return }
        replacementRetry?.cancel()
        connectedAgent = nil
        restartPending = true
        consecutiveFlipFailures = 0
        pacing.restarted(at: uptime)
        let startedSession = session
        Task { @MainActor [weak self] in
            let command = Process()
            command.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            command.arguments = ["MenuBarAgent"]
            command.standardError = FileHandle.nullDevice
            let replaced = await ProtectionRestartMonitor.observe(command: command, oldPID: oldPID) {
                NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent")
                    .first?.processIdentifier
            }
            guard let self else { return }
            self.restartPending = false
            guard self.session == startedSession, self.isMenuBarWatcherRunning || manual else { return }
            if manual {
                if AXIsProcessTrusted() {
                    self.removeIconIfVisible(manual: true, allowRestartOnFailure: false)
                } else {
                    self.retryAfterReplacement(oldPID: oldPID, manual: true)
                }
            } else if replaced && Date() < self.launchWindowEnds {
                self.retryAfterReplacement(oldPID: oldPID)
            } else {
                self.ensureHidden(forceRestart: false, triggerFlip: true, manual: false)
            }
        }
    }

    /// Performs a live `allowed: true -> allowed: false` transition when Accessibility is not granted.
    /// MenuBarAgent treats that live edge as the user disabling the menu bar item without needing a restart.
    private func performBlindLiveFlip(manual: Bool) {
        guard isMenuBarWatcherRunning || manual else { return }
        guard !isFlipping else { return }
        if !manual && Date().timeIntervalSince(lastBlindFlipAt) < blindFlipCooldown {
            return
        }
        isFlipping = true
        lastBlindFlipAt = Date()
        let domain = controlCenterDomainPath
        let target = targetBundleID
        let startedSession = session
        let lock = sessionLock

        workQueue.async { [weak self] in
            if lock.withLock({ $0 }) == startedSession {
                _ = Self.writeTrackedEntry(domainPath: domain, targetBundleID: target, allowed: true)
                Thread.sleep(forTimeInterval: 1.2)
            }
            if lock.withLock({ $0 }) == startedSession {
                _ = Self.writeTrackedEntry(domainPath: domain, targetBundleID: target, allowed: false)
                Self.log.notice("Performed live allowlist flip (no Accessibility verification)")
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isFlipping = false
                self.lastFlipAttempt = Date()
            }
        }
    }

    private func removeIconIfVisible(manual: Bool, allowRestartOnFailure: Bool = false) {
        guard isMenuBarWatcherRunning || manual else { return }
        guard AXIsProcessTrusted() else { return }
        guard !isFlipping else { return }
        if manual {
            consecutiveFlipFailures = 0
        } else if consecutiveFlipFailures >= 2,
                  Self.automaticRestartsRemaining == 0,
                  Date().timeIntervalSince(lastFlipAttempt) > flipCooldown {
            consecutiveFlipFailures = 0
            flipCooldownRounds += 1
        }
        guard manual || pacing.canFlip(
            at: uptime,
            pending: restartPending,
            remaining: Self.automaticRestartsRemaining,
            failures: consecutiveFlipFailures,
            limit: Self.flipsBeforeRestart
        ) else { return }

        isFlipping = true
        let domain = controlCenterDomainPath
        let target = targetBundleID
        let inLaunchWindow = Date() < launchWindowEnds
        let firstLoginFlip = !manual && inLaunchWindow && lastFlipAttempt == .distantPast
        let settle = manual ? 0 : (inLaunchWindow ? loginSettleDelay : iconSettleDelay)
        let startedSession = session
        let lock = sessionLock

        workQueue.async { [weak self] in
            var lastState = IconState.unavailable
            var stable: CGRect?
            var prev: CGRect?
            var count = 0
            var firstSeen: Date?
            let deadline = Date().addingTimeInterval((manual ? 6 : 1) + settle)
            while Date() < deadline {
                guard lock.withLock({ $0 }) == startedSession else { break }
                lastState = Self.iconState()
                if case .unavailable = lastState { Self.interruptAbsence() }
                if case .visible(let f) = lastState {
                    if firstSeen == nil { firstSeen = Date() }
                    if let p = prev, abs(p.midX - f.midX) < 1, abs(p.midY - f.midY) < 1 {
                        count += 1
                        if count >= 2, let firstSeen, Date().timeIntervalSince(firstSeen) >= settle {
                            stable = f
                            break
                        }
                    } else {
                        count = 0
                    }
                    prev = f
                } else {
                    prev = nil
                    count = 0
                    firstSeen = nil
                }
                Thread.sleep(forTimeInterval: 0.15)
            }

            var confirmedHidden = false
            if stable != nil {
                Self.noteIconVisible(inLaunchWindow: inLaunchWindow)
            } else if case .hidden = lastState {
                confirmedHidden = Self.noteIconAbsent()
            } else {
                Self.interruptAbsence()
            }

            var removed = false
            let attempted = stable != nil && lock.withLock({ $0 }) == startedSession
            if attempted {
                _ = Self.writeTrackedEntry(domainPath: domain, targetBundleID: target, allowed: true)
                Thread.sleep(forTimeInterval: 1.5)
                if lock.withLock({ $0 }) == startedSession {
                    _ = Self.writeTrackedEntry(domainPath: domain, targetBundleID: target, allowed: false)
                    let verification: TimeInterval = firstLoginFlip ? 1.2 : 3
                    let verifyDeadline = Date().addingTimeInterval(verification)
                    while Date() < verifyDeadline {
                        Thread.sleep(forTimeInterval: 0.3)
                        lastState = Self.iconState()
                        if case .hidden = lastState {
                            removed = true
                            break
                        }
                    }
                }
            }

            if removed { confirmedHidden = Self.noteIconAbsent() }
            let observedVisibility = lastState.visible
            let sawHidden = confirmedHidden

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isFlipping = false
                guard self.session == startedSession else { return }
                if sawHidden {
                    self.resetEpisodePacing()
                } else if attempted && !manual {
                    self.pacing.flipped(at: self.uptime)
                }
                if attempted {
                    self.lastFlipAttempt = Date()
                    self.consecutiveFlipFailures = removed ? 0 : self.consecutiveFlipFailures + 1
                    if removed { self.flipCooldownRounds = 0 }
                }
                if let observedVisibility { self.iconCurrentlyVisible = observedVisibility }
                if attempted && !removed && !self.restartPending {
                    if allowRestartOnFailure {
                        self.requestRestart(manual: true)
                    } else if !manual && inLaunchWindow && Self.automaticRestartsRemaining > 0 && self.uptime >= self.pacing.restartAfter {
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .seconds(1))
                            self?.ensureHidden(forceRestart: false, triggerFlip: true, manual: false)
                        }
                    }
                }
            }
        }
    }

    // MARK: - AX icon visibility probe

    private enum IconState {
        case unavailable, hidden, visible(CGRect)

        var visible: Bool? {
            switch self {
            case .visible: return true
            case .hidden: return false
            case .unavailable: return nil
            }
        }
    }

    private nonisolated static func interruptAbsence() {
        budget.withLock { $0.hiddenSince = nil }
    }

    private nonisolated static func iconState() -> IconState {
        guard let app = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.accessibility.AXVisualSupportAgent"
        ).first else {
            return .unavailable
        }

        let axPID = app.processIdentifier
        let appEl = AXUIElementCreateApplication(axPID)
        AXUIElementSetMessagingTimeout(appEl, 0.2)

        var extrasRef: CFTypeRef?
        let extrasStatus = AXUIElementCopyAttributeValue(appEl, "AXExtrasMenuBar" as CFString, &extrasRef)
        guard extrasStatus == .success,
              let extrasRef,
              CFGetTypeID(extrasRef) == AXUIElementGetTypeID() else {
            return .unavailable
        }
        let extrasEl = extrasRef as! AXUIElement

        var childrenRef: CFTypeRef?
        let childrenStatus = AXUIElementCopyAttributeValue(extrasEl, kAXChildrenAttribute as CFString, &childrenRef)
        guard childrenStatus == .success,
              let children = childrenRef as? [AXUIElement] else {
            return .unavailable
        }

        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.2)

        var uncertain = false
        for child in children {
            guard let rect = axElementFrame(child), rect.width > 4, rect.height > 4 else {
                uncertain = true
                continue
            }

            var hitEl: AXUIElement?
            let err = AXUIElementCopyElementAtPosition(
                systemWide,
                Float(rect.midX),
                Float(rect.midY),
                &hitEl
            )
            if err == .success, let hitEl {
                var hitPID: pid_t = 0
                guard AXUIElementGetPid(hitEl, &hitPID) == .success, hitPID > 0 else {
                    uncertain = true
                    continue
                }
                if hitPID == axPID {
                    return .visible(rect)
                }
            } else {
                uncertain = true
            }
        }
        return uncertain ? .unavailable : .hidden
    }

    private nonisolated static func axElementFrame(_ element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }
        var pos = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posRef as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        return CGRect(origin: pos, size: size)
    }

    // MARK: - Workspace observers

    private func installObservers() {
        removeObservers()
        let nc = NSWorkspace.shared.notificationCenter

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(1.5))
                    guard let self else { return }
                    if self.isMenuBarWatcherRunning {
                        self.ensureHidden(forceRestart: false, triggerFlip: true, manual: false)
                    } else if self.isLiveActivityWatcherRunning {
                        ProtectionOverrideLiveActivity.hideAllInBackground()
                    }
                }
            }
        )

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let bid = app?.bundleIdentifier ?? ""
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.hideLiveActivities {
                        ProtectionOverrideLiveActivity.hideAllInBackground()
                    }
                    if self.isMenuBarWatcherRunning,
                       bid == "com.apple.MenuBarAgent" || bid == self.targetBundleID {
                        try? await Task.sleep(for: .seconds(1))
                        self.ensureHidden(forceRestart: false, triggerFlip: true, manual: false)
                    }
                }
            }
        )
    }

    private func removeObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            nc.removeObserver(obs)
        }
        workspaceObservers.removeAll()
    }

    // MARK: - Control Center plist manipulation

    private enum ApplyResult {
        case alreadyApplied
        case applied
        case failed(String)

        var changed: Bool {
            if case .applied = self { return true }
            return false
        }
    }

    private nonisolated static func applyIfNeeded(
        domainPath: String,
        targetBundleID: String,
        statusItemKey: String
    ) -> ApplyResult {
        var didChange = false

        let currentVisible = runProcessOutput(
            "/usr/bin/defaults",
            arguments: ["-currentHost", "read", targetBundleID, statusItemKey]
        )?.trimmingCharacters(in: .whitespacesAndNewlines)

        if currentVisible != "0" {
            let defaults = UserDefaults.standard
            if defaults.object(forKey: visibleBackupKey) == nil {
                defaults.set(currentVisible ?? "missing", forKey: visibleBackupKey)
            }
            let status = runProcess(
                "/usr/bin/defaults",
                arguments: ["-currentHost", "write", targetBundleID, statusItemKey, "-bool", "false"]
            )
            if status != 0 {
                return .failed("Failed to write AXVisualSupportAgent preference (exit \(status)).")
            }
            didChange = true
        }

        guard let outerData = runProcessData("/usr/bin/defaults", arguments: ["export", domainPath, "-"]),
              !outerData.isEmpty else {
            return .failed("Could not read group.com.apple.controlcenter (check Full Disk Access).")
        }

        guard let outerObj = try? PropertyListSerialization.propertyList(from: outerData, options: [], format: nil),
              let outerDict = outerObj as? [String: Any] else {
            return .failed("Could not parse group.com.apple.controlcenter plist.")
        }

        var trackedArray: [Any] = []
        if let raw = outerDict["trackedApplications"] {
            guard let trackedData = raw as? Data else { return .failed("Invalid trackedApplications data.") }
            if let innerObj = try? PropertyListSerialization.propertyList(from: trackedData, options: [], format: nil),
               let arr = innerObj as? [Any], arr.count.isMultiple(of: 2) {
                trackedArray = arr
            } else {
                return .failed("Could not parse trackedApplications binary plist.")
            }
        }

        var alreadyDisallowed = false
        var existingIndex: Int?
        var i = 0
        while i + 1 < trackedArray.count {
            if bundleID(fromKey: trackedArray[i]) == targetBundleID {
                existingIndex = i
                if let valDict = trackedArray[i + 1] as? [String: Any],
                   let allowed = valDict["isAllowed"] as? Bool,
                   allowed == false {
                    alreadyDisallowed = true
                }
                break
            }
            i += 2
        }

        if !alreadyDisallowed {
            saveTrackedEntry(trackedArray, target: targetBundleID)
            if let idx = existingIndex {
                trackedArray.remove(at: idx + 1)
                trackedArray.remove(at: idx)
            }

            let keyDict: [String: Any] = ["bundle": ["_0": targetBundleID]]
            let valDict: [String: Any] = [
                "isAllowed": false,
                "location": keyDict,
                "menuItemLocations": [keyDict]
            ]

            trackedArray.insert(valDict, at: 0)
            trackedArray.insert(keyDict, at: 0)

            guard let newTrackedData = try? PropertyListSerialization.data(
                fromPropertyList: trackedArray,
                format: .binary,
                options: 0
            ) else {
                return .failed("Failed to serialize updated trackedApplications plist.")
            }

            let hexString = newTrackedData.map { String(format: "%02x", $0) }.joined()
            let writeStatus = runProcess(
                "/usr/bin/defaults",
                arguments: ["write", domainPath, "trackedApplications", "-data", hexString]
            )
            if writeStatus != 0 {
                return .failed("Failed to write trackedApplications (exit \(writeStatus)).")
            }
            didChange = true
        }

        return didChange ? .applied : .alreadyApplied
    }

    private nonisolated static func readTrackedArray(domainPath: String) -> [Any]? {
        guard let outerData = runProcessData("/usr/bin/defaults", arguments: ["export", domainPath, "-"]),
              let outerDict = (try? PropertyListSerialization.propertyList(from: outerData, options: [], format: nil)) as? [String: Any] else {
            return nil
        }
        guard let raw = outerDict["trackedApplications"] else { return [] }
        guard let data = raw as? Data,
              let entries = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [Any],
              entries.count.isMultiple(of: 2) else { return nil }
        return entries
    }

    private nonisolated static func writeTrackedEntry(domainPath: String, targetBundleID: String, allowed: Bool) -> Bool {
        guard var arr = readTrackedArray(domainPath: domainPath) else { return false }
        saveTrackedEntry(arr, target: targetBundleID)
        var i = 0
        while i + 1 < arr.count {
            if bundleID(fromKey: arr[i]) == targetBundleID {
                arr.remove(at: i + 1)
                arr.remove(at: i)
                break
            }
            i += 2
        }
        let keyDict: [String: Any] = ["bundle": ["_0": targetBundleID]]
        arr.insert(["isAllowed": allowed, "location": keyDict, "menuItemLocations": [keyDict]] as [String: Any], at: 0)
        arr.insert(keyDict, at: 0)
        guard let data = try? PropertyListSerialization.data(fromPropertyList: arr, format: .binary, options: 0) else { return false }
        let hex = data.map { String(format: "%02x", $0) }.joined()
        return runProcess("/usr/bin/defaults", arguments: ["write", domainPath, "trackedApplications", "-data", hex]) == 0
    }

    private nonisolated static func saveTrackedEntry(_ entries: [Any], target: String) {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: trackedBackupKey) == nil else { return }
        let index = stride(from: 0, to: entries.count - 1, by: 2).first { bundleID(fromKey: entries[$0]) == target }
        let pair: [Any] = index.map { [entries[$0], entries[$0 + 1]] } ?? []
        defaults.set(pair, forKey: trackedBackupKey)
    }

    private nonisolated static func restoreMenu(domain: String, target: String, key: String) -> Bool {
        let defaults = UserDefaults.standard
        let pair = defaults.array(forKey: trackedBackupKey)
        let visibility = defaults.string(forKey: visibleBackupKey)
        guard pair != nil || visibility != nil else { return true }
        if let pair {
            guard var entries = readTrackedArray(domainPath: domain), entries.count.isMultiple(of: 2),
                  pair.isEmpty || pair.count == 2 else { return false }
            if let index = stride(from: 0, to: entries.count, by: 2).first(where: { bundleID(fromKey: entries[$0]) == target }) {
                entries.removeSubrange(index..<(index + 2))
            }
            entries.insert(contentsOf: pair, at: 0)
            guard let data = try? PropertyListSerialization.data(fromPropertyList: entries, format: .binary, options: 0),
                  runProcess("/usr/bin/defaults", arguments: [
                    "write", domain, "trackedApplications", "-data",
                    data.map { String(format: "%02x", $0) }.joined()
                  ]) == 0 else { return false }
        }
        if let visibility {
            let args = visibility == "missing"
                ? ["delete", target, key]
                : ["write", target, key, "-bool", visibility == "1" ? "true" : "false"]
            if runProcess("/usr/bin/defaults", arguments: ["-currentHost"] + args) != 0 {
                guard visibility == "missing", runProcessOutput("/usr/bin/defaults",
                    arguments: ["-currentHost", "read", target, key]) == nil else { return false }
            }
        }
        defaults.removeObject(forKey: trackedBackupKey)
        defaults.removeObject(forKey: visibleBackupKey)
        return true
    }

    nonisolated static func bundleID(fromKey key: Any) -> String? {
        guard let dict = key as? [String: Any],
              let bundle = dict["bundle"] as? [String: Any],
              let id = bundle["_0"] as? String else {
            return nil
        }
        return id
    }

    // MARK: - Subprocess helpers

    @discardableResult
    private nonisolated static func runProcess(_ path: String, arguments: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = arguments
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }

    private nonisolated static func runProcessData(_ path: String, arguments: [String]) -> Data? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = arguments
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return proc.terminationStatus == 0 ? data : nil
        } catch {
            return nil
        }
    }

    private nonisolated static func runProcessOutput(_ path: String, arguments: [String]) -> String? {
        guard let data = runProcessData(path, arguments: arguments) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
