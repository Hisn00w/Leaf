import AppKit
import CoreFoundation
import Darwin
import Foundation
import notify
import os

struct ProtectionOverrideClient: Identifiable, Hashable, Sendable {
    let id: String
    let displayName: String
    var isLiveActivityHidden: Bool
}

/// Manages hiding the macOS 27.3+ "System & App Protection Override" Live Activity
/// for apps granted Accessibility / Protection Override permissions.
/// Adapted from Disbar (MIT License, github.com/stuible/disbar).
enum ProtectionOverrideLiveActivity {
    private static let universalAccessDomainName = "com.apple.universalaccess"
    private static var universalAccessDomain: CFString { universalAccessDomainName as CFString }
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.leaf.app", category: "protectionLiveActivity")

    private typealias GetHiddenFn = @convention(c) (CFString) -> Bool
    private typealias SetHiddenFn = @convention(c) (CFString, Bool) -> Bool

    private static func libAccessibilityHandle() -> UnsafeMutableRawPointer? {
        dlopen("/usr/lib/libAccessibility.dylib", RTLD_LAZY)
    }

    private static let getHiddenSymbol: GetHiddenFn? = {
        guard let handle = libAccessibilityHandle(),
              let sym = dlsym(handle, "_AXAPIUsageLiveActivityHiddenForClient") else {
            return nil
        }
        return unsafeBitCast(sym, to: GetHiddenFn.self)
    }()

    private static let setHiddenSymbol: SetHiddenFn? = {
        guard let handle = libAccessibilityHandle(),
              let sym = dlsym(handle, "_AXAPIUsageSetLiveActivityHiddenForClient") else {
            return nil
        }
        return unsafeBitCast(sym, to: SetHiddenFn.self)
    }()

    static var isSupportedOS: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
        )
    }

    static var isPrivateAPIAvailable: Bool {
        getHiddenSymbol != nil && setHiddenSymbol != nil
    }

    static func isLiveActivityHidden(forClient clientID: String) -> Bool {
        guard let fn = getHiddenSymbol else { return false }
        return fn(clientID as CFString)
    }

    // MARK: - Reading persisted settings

    private static let hiddenClientsKey = "APIUsageLiveActivityHiddenClients"
    private static let hiddenClientsChanged = "com.apple.accessibility.api-usage.live-activity-hidden-clients.changed"

    private static func persistedDomain() -> [String: Any]? {
        guard let data = runDefaults(["export", universalAccessDomainName, "-"]) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    static func hiddenClients(in domain: [String: Any]?) -> [String]? {
        guard let domain else { return nil }
        guard let value = domain[hiddenClientsKey] else { return [] }
        return value as? [String]
    }

    static func persistedHiddenClients() -> [String]? {
        hiddenClients(in: persistedDomain())
    }

    /// Returns `current` with `ids` appended (preserving order, no duplicates) or removed.
    static func updatedHiddenClients(_ current: [String], ids: [String], hidden: Bool) -> [String] {
        var seen = Set<String>()
        let deduped = current.filter { seen.insert($0).inserted }
        if hidden {
            return deduped + ids.filter { seen.insert($0).inserted }
        }
        let removing = Set(ids)
        return deduped.filter { !removing.contains($0) }
    }

    @discardableResult
    private static func runDefaults(_ arguments: [String]) -> Data? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = arguments
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return proc.terminationStatus == 0 ? data : nil
    }

    // MARK: - Detected clients

    static func detectedClients() -> [ProtectionOverrideClient] {
        detectedClients(saved: persistedDomain())
    }

    private static func detectedClients(saved: [String: Any]?) -> [ProtectionOverrideClient] {
        let stateData: Data?
        let hiddenIDs: [String]
        let persisted = hiddenClients(in: saved)
        if let saved, let persisted {
            stateData = saved["DisplayInUseState"] as? Data
            hiddenIDs = persisted
        } else {
            CFPreferencesAppSynchronize(universalAccessDomain)
            stateData = CFPreferencesCopyValue(
                "DisplayInUseState" as CFString,
                universalAccessDomain,
                kCFPreferencesCurrentUser,
                kCFPreferencesAnyHost
            ) as? Data
            hiddenIDs = CFPreferencesCopyValue(
                hiddenClientsKey as CFString,
                universalAccessDomain,
                kCFPreferencesCurrentUser,
                kCFPreferencesAnyHost
            ) as? [String] ?? []
        }

        var clientsByID: [String: String] = [:]

        if let stateData,
           let plist = try? PropertyListSerialization.propertyList(from: stateData, options: [], format: nil) as? [String: Any],
           let entries = plist["clients"] as? [[String: Any]] {
            for entry in entries {
                guard let clientDict = entry["client"] as? [String: Any],
                      let identityKey = clientDict["identityKey"] as? String else {
                    continue
                }
                let clientID = normalizeIdentityKey(identityKey)
                let displayName = (clientDict["displayName"] as? String) ?? clientID
                clientsByID[clientID] = displayName
            }
        }

        for hiddenID in hiddenIDs where clientsByID[hiddenID] == nil {
            clientsByID[hiddenID] = friendlyName(for: hiddenID)
        }

        return clientsByID.map { id, name in
            ProtectionOverrideClient(
                id: id,
                displayName: name,
                isLiveActivityHidden: persisted.map { $0.contains(id) } ?? isLiveActivityHidden(forClient: id)
            )
        }
        .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    // MARK: - Writing

    private static let queue = DispatchQueue(label: "com.leaf.protectionIndicator.liveActivity", qos: .utility)
    private static let hideAllQueued = OSAllocatedUnfairLock(initialState: false)

    static let automaticKey = "leaf.protectionIndicator.hideLiveActivities"
    private static let originalsKey = "leaf.protectionIndicator.originalLiveActivityStates"
    private static let restoring = OSAllocatedUnfairLock(initialState: false)

    static var isAutomaticEnabled: Bool {
        UserDefaults.standard.bool(forKey: automaticKey)
    }

    static var hasSavedOriginals: Bool {
        UserDefaults.standard.dictionary(forKey: originalsKey) != nil
    }

    static func hideAllInBackground() {
        guard isPrivateAPIAvailable else { return }
        let alreadyQueued = hideAllQueued.withLock { queued in
            defer { queued = true }
            return queued
        }
        guard !alreadyQueued else { return }
        queue.async {
            hideAllQueued.withLock { $0 = false }
            guard !restoring.withLock({ $0 }),
                  UserDefaults.standard.bool(forKey: automaticKey) else { return }
            guard ProtectionIndicatorHider.fullDiskAccessGranted() else { return }
            setAllDetected(true, includingSelf: true)
        }
    }

    static func setAllDetectedInBackground(
        _ hidden: Bool,
        completion: @escaping @MainActor @Sendable ([ProtectionOverrideClient]) -> Void
    ) {
        guard ProtectionIndicatorHider.fullDiskAccessGranted() else {
            loadDetectedClients(completion: completion)
            return
        }
        UserDefaults.standard.set(hidden, forKey: automaticKey)
        queue.async {
            if !restoring.withLock({ $0 }) && isPrivateAPIAvailable {
                setAllDetected(hidden, includingSelf: hidden)
            }
            let clients = detectedClients()
            DispatchQueue.main.async { completion(clients) }
        }
    }

    static func loadDetectedClients(
        completion: @escaping @MainActor @Sendable ([ProtectionOverrideClient]) -> Void
    ) {
        queue.async {
            let clients = detectedClients()
            DispatchQueue.main.async { completion(clients) }
        }
    }

    static func restore() async -> Bool {
        restoring.withLock { $0 = true }
        return await withCheckedContinuation { continuation in
            queue.async {
                let ok = restoreOriginals()
                restoring.withLock { $0 = false }
                continuation.resume(returning: ok)
            }
        }
    }

    private static func restoreOriginals() -> Bool {
        let defaults = UserDefaults.standard
        guard let originals = defaults.dictionary(forKey: originalsKey) as? [String: Bool] else { return true }
        for hidden in [true, false] {
            let ids = originals.filter { $0.value == hidden }.map(\.key)
            guard !ids.isEmpty else { continue }
            guard let saved = persistedHiddenClients() else { return false }
            setHidden(hidden, forClients: ids, savedBefore: saved)
        }
        guard let saved = persistedHiddenClients(),
              originals.allSatisfy({ saved.contains($0.key) == $0.value }) else { return false }
        defaults.removeObject(forKey: originalsKey)
        return true
    }

    private static func setAllDetected(_ hidden: Bool, includingSelf: Bool) {
        let saved = persistedDomain()
        var ids = detectedClients(saved: saved).map(\.id)
        if includingSelf, let bid = Bundle.main.bundleIdentifier, !ids.contains(bid) {
            ids.append(bid)
        }
        guard let before = hiddenClients(in: saved) else {
            log.error("Cannot save original Live Activity settings. Skipping change.")
            return
        }
        let defaults = UserDefaults.standard
        var originals = defaults.dictionary(forKey: originalsKey) as? [String: Bool] ?? [:]
        if hidden {
            for (id, wasHidden) in originals.sorted(by: { $0.key < $1.key }) where wasHidden && !ids.contains(id) {
                ids.append(id)
            }
        }
        let candidates = ids.filter { originals[$0] == nil && before.contains($0) != hidden }
        setHidden(hidden, forClients: ids, savedBefore: before)
        guard !candidates.isEmpty, let after = persistedHiddenClients() else { return }
        let changed = candidates.filter { after.contains($0) == hidden }
        guard !changed.isEmpty else { return }
        for id in changed { originals[id] = !hidden }
        defaults.set(originals, forKey: originalsKey)
    }

    private static func setHidden(_ hidden: Bool, forClients ids: [String], savedBefore: [String]) {
        let pending = ids.filter { savedBefore.contains($0) != hidden }
        guard !pending.isEmpty else { return }
        if let setter = setHiddenSymbol {
            for id in pending { _ = setter(id as CFString, hidden) }
        }

        let verb = hidden ? "hidden" : "shown"
        guard let afterSetter = persistedHiddenClients() else {
            log.error("Couldn't read back com.apple.universalaccess to verify Live Activity changes")
            return
        }
        let unsaved = pending.filter { afterSetter.contains($0) != hidden }
        if unsaved.isEmpty {
            log.notice("Live Activity \(verb, privacy: .public) for \(pending.count) app(s); saved on disk")
            return
        }

        log.notice("macOS didn't save Live Activity change for \(unsaved.joined(separator: ", "), privacy: .public); writing with defaults")
        let updated = updatedHiddenClients(afterSetter, ids: unsaved, hidden: hidden)
        if runDefaults(["write", universalAccessDomainName, hiddenClientsKey, "-array"] + updated) != nil {
            notify_post(hiddenClientsChanged)
        }

        let stillUnsaved = persistedHiddenClients().map { saved in unsaved.filter { saved.contains($0) != hidden } } ?? unsaved
        if stillUnsaved.isEmpty {
            log.notice("Live Activity \(verb, privacy: .public) for \(pending.count) app(s); saved on disk via defaults")
        } else {
            log.error("Couldn't save Live Activity change for \(stillUnsaved.joined(separator: ", "), privacy: .public); check Full Disk Access")
        }
    }

    static func normalizeIdentityKey(_ key: String) -> String {
        if key.hasPrefix("bundle:") {
            return String(key.dropFirst("bundle:".count))
        }
        if key.hasPrefix("path:") {
            return String(key.dropFirst("path:".count))
        }
        return key
    }

    private static func friendlyName(for clientID: String) -> String {
        if clientID.hasPrefix("/") {
            return URL(fileURLWithPath: clientID).lastPathComponent
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: clientID) {
            return url.deletingPathExtension().lastPathComponent
        }
        return clientID
    }
}
