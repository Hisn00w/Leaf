import Foundation

/// Leaf's independent default-selection policy. Eligibility still requires a
/// complete review and mutation-time ownership/fingerprint checks.
enum CleanRecommendation {
    private static let rebuildableCaches: Set<String> = [
        "com.apple.helpd", "com.apple.nsservicescache.plist", "com.apple.iconservices",
        "com.apple.quicklook.thumbnailsagent", "com.apple.quicklook.thumbnailcache",
        "com.apple.safari", "com.google.chrome", "org.mozilla.firefox",
        "com.microsoft.edgemac", "com.microsoft.vscode", "com.todesktop.230313mzl4w4u92",
        "com.openai.chat", "com.openai.codex", "com.anthropic.claudefordesktop",
        "com.apple.python", "com.apple.applemediaservices", "com.apple.parsecd"
    ]

    static func updaterOwner(for url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> CleanupRecipeOwner? {
        let parent = url.deletingLastPathComponent().standardizedFileURL
        let name = url.lastPathComponent.lowercased()
        let supported = ["com.microsoft.vscode", "com.todesktop.230313mzl4w4u92",
                         "com.openai.chat", "com.openai.codex", "com.anthropic.claudefordesktop"]
        guard parent.path == home.appendingPathComponent("Library/Caches").standardizedFileURL.path,
              supported.contains(where: { name == $0 + ".shipit" }) else { return nil }
        return .init(id: "updater-" + name, displayName: url.lastPathComponent,
                     bundleIDs: [], processNames: ["ShipIt", "Squirrel"])
    }

    static func owner(for candidate: CleanCandidate, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> CleanupRecipeOwner? {
        if let updater = updaterOwner(for: candidate.url, home: home) { return updater }
        let name = candidate.name.lowercased()
        let services: [String: Set<String>] = [
            "com.apple.helpd": ["helpd"], "com.apple.nsservicescache.plist": ["pbs"],
            "com.apple.iconservices": ["iconservicesagent", "iconservicesd"],
            "com.apple.quicklook.thumbnailsagent": ["quicklookthumbnailsagent"],
            "com.apple.quicklook.thumbnailcache": ["quicklookthumbnailsagent", "quicklookuiservice"],
            "com.apple.safari": ["safari"], "com.google.chrome": ["google chrome"],
            "org.mozilla.firefox": ["firefox"], "com.microsoft.edgemac": ["microsoft edge"],
            "com.microsoft.vscode": ["code"], "com.todesktop.230313mzl4w4u92": ["cursor"],
            "com.openai.chat": ["chatgpt"], "com.openai.codex": ["codex"],
            "com.anthropic.claudefordesktop": ["claude"],
            "com.apple.python": ["python", "python3"],
            "com.apple.applemediaservices": ["amsaccountsd", "amsengagementd", "appstoreagent"],
            "com.apple.parsecd": ["parsecd"]
        ]
        if let processes = services[name] {
            return .init(id: "cache-" + name, displayName: candidate.name, bundleIDs: [name], processNames: processes)
        }
        // Explicit log ownership; an arbitrary filename is not enough evidence
        // to infer which process owns it.
        if name == "lemonmonitor.log" {
            return .init(id: "log-lemonmonitor", displayName: "LemonMonitor", bundleIDs: ["com.tencent.LemonMonitor"], processNames: ["LemonMonitor"])
        }
        return nil
    }

    static func reason(for candidate: CleanCandidate, recipe: CleanupRecipeCandidate?,
                       home: URL = FileManager.default.homeDirectoryForCurrentUser,
                       now: Date = Date()) -> String? {
        guard candidate.canClean, candidate.size > 0 else { return nil }
        if let recipe {
            guard recipe.recommendation != .blocked,
                  recipe.ownerActivity == .inactiveVerified, !recipe.isPartial,
                  recipe.skippedSymbolicLinkCount == 0 else { return nil }
            if recipe.risk == .browserCache, recipe.recommendation == .recommended {
                return "已知可重建的浏览器缓存，保留历史与登录数据"
            }
            if recipe.risk == .rebuildCache, !recipe.requiresNetworkForRegeneration {
                return "已知可重建的应用缓存"
            }
            return nil
        }
        if updaterOwner(for: candidate.url, home: home) != nil {
            return "已下载的应用更新缓存，可重新下载"
        }
        guard owner(for: candidate, home: home) != nil else { return nil }
        let parent = candidate.url.deletingLastPathComponent().standardizedFileURL
        if parent.path == home.appendingPathComponent("Library/Caches").standardizedFileURL.path,
           rebuildableCaches.contains(candidate.name.lowercased()) {
            return "已知可重建的应用缓存"
        }
        // Only standalone old log files. Directory mtimes cannot establish that
        // every nested log is old, so log directories remain an explicit choice.
        if parent.path == home.appendingPathComponent("Library/Logs").standardizedFileURL.path,
           candidate.url.pathExtension.lowercased() == "log",
           candidate.review?.itemCount == 1,
           let modified = candidate.modifiedAt, now.timeIntervalSince(modified) >= 7 * 86_400 {
            return "超过 7 天未修改的日志"
        }
        return nil
    }
}
