import Combine
import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case simplified = "zh-Hans"
    case english = "en"
    case german = "de"
    case french = "fr"
    case japanese = "ja"
    case korean = "ko"

    var id: String { rawValue }

    var resolvedCode: String {
        switch self {
        case .simplified: "zh-Hans"
        case .english: "en"
        case .german: "de"
        case .french: "fr"
        case .japanese: "ja"
        case .korean: "ko"
        case .system: AppLanguage.match(Locale.preferredLanguages.first ?? "en")
        }
    }

    static func match(_ identifier: String) -> String {
        let lowered = identifier.lowercased()
        if lowered.hasPrefix("zh-hant") || lowered.contains("-tw") || lowered.contains("-hk") || lowered.contains("-mo") {
            return "zh-Hant"
        }
        if lowered.hasPrefix("zh") { return "zh-Hans" }
        let language = lowered.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? lowered
        switch language {
        case "de": return "de"
        case "fr": return "fr"
        case "ja": return "ja"
        case "ko": return "ko"
        default: return "en"
        }
    }

    static func resolvedCode(for setting: String) -> String {
        setting == "system" ? match(Locale.preferredLanguages.first ?? "en") : match(setting)
    }
}

@MainActor
final class LanguageStore: ObservableObject {
    static let shared = LanguageStore()

    @Published var preference: AppLanguage {
        didSet { UserDefaults.standard.set(preference.rawValue, forKey: Self.storageKey) }
    }

    var code: String { preference.resolvedCode }

    private static let storageKey = "appLanguage"

    private init() {
        let stored = UserDefaults.standard.string(forKey: Self.storageKey) ?? AppLanguage.system.rawValue
        preference = AppLanguage(rawValue: stored) ?? .system
    }

    func text(_ key: L10n) -> String {
        key.resolve(code)
    }
}

enum L10n {
    case appName
    case tagline
    case localOnly
    case refreshStatus
    case languageMenu
    case languageSystem
    case languageSimplified
    case languageTraditional
    case languageEnglish
    case languageGerman
    case languageFrench
    case languageJapanese
    case languageKorean
    case sectionHome
    case sectionClean
    case sectionAI
    case sectionSoftware
    case sectionOptimize
    case sectionAnalyze
    case sectionDisplay
    case sectionStatus
    case sectionHistory
    case sectionSettings
    case subtitleHome
    case subtitleClean
    case subtitleAI
    case subtitleSoftware
    case subtitleOptimize
    case subtitleAnalyze
    case subtitleDisplay
    case subtitleStatus
    case subtitleHistory
    case subtitleSettings
    case activityCleanup
    case activityOptimization
    case chooseFolderTitle
    case chooseFolderMessage
    case chooseFolderPrompt
    case cleanNone
    case cleanFound(Int)
    case scanFailed(String)
    case aiNone
    case aiFound(Int)
    case aiTrashTitle
    case aiTrashDetailSuccess
    case aiTrashDetailPartial
    case aiTrashSummary(moved: Int, failed: Int)
    case cacheTrashSummary(Int)
    case cacheTrashPartial(moved: Int, failed: Int, sample: String)
    case cacheTrashTitle
    case cacheTrashDetail
    case quickLookTitle
    case quickLookSuccess(String)
    case quickLookFailure(String)
    case residueNone
    case residueFound(Int)
    case residueTitle(String)
    case residueDetailSuccess
    case residueDetailPartial
    case uninstallTitle(String)
    case uninstallDetail
    case uninstallMessage(String)
    case uninstallFailedMessage(name: String, error: String)
    case uninstallFailedTitle(String)
    case homebrewMissing
    case versionUnknown
    case homebrewNone
    case homebrewFound(Int)
    case homebrewReadFailed(String)
    case updateTitle(String)
    case updateFailedTitle(String)
    case updateDetailSuccess
    case updateDetailFailure(String)
    case updateMessageSuccess(String)
    case updateMessageFailure(String)
    case processFallback(Int32)
    case categoryDeveloper
    case categoryLogs
    case categoryCommunication
    case categorySystemCache
    case aiSession
    case aiWorktree
    case aiVisualization
    case aiAppCache
    case riskSession
    case riskWorktree
    case riskVisualization
    case riskClaude
    case riskAppCache
    case sourceAppStore
    case sourceHomebrew
    case sourceSparkle
    case sourceUnknown
    case residueSupport
    case residueCache
    case residuePreferences
    case residueState
    case residueLogs
    case residueContainer
    case residueLoginItem
    case displayManagementSubtitle
    case displayNoDisplay
    case displayNoDisplayDetail
    case displayResolutionLabel
    case displayRefreshRate
    case displayVariableRefresh
    case displaySliderHint
    case displaySliderContext

    func resolve(_ code: String) -> String {
        let table = Self.tables[code] ?? Self.tables["en"]!
        let fallback = Self.tables["en"]!
        switch self {
        case .appName: return "Leaf"
        case .cleanFound(let count): return String(format: table[.cleanFound] ?? fallback[.cleanFound]!, locale: Locale(identifier: code), count)
        case .scanFailed(let error): return String(format: table[.scanFailed] ?? fallback[.scanFailed]!, locale: Locale(identifier: code), error)
        case .aiFound(let count): return String(format: table[.aiFound] ?? fallback[.aiFound]!, locale: Locale(identifier: code), count)
        case .aiTrashSummary(let moved, let failed): return String(format: table[.aiTrashSummary] ?? fallback[.aiTrashSummary]!, locale: Locale(identifier: code), moved, failed)
        case .cacheTrashSummary(let count): return String(format: table[.cacheTrashSummary] ?? fallback[.cacheTrashSummary]!, locale: Locale(identifier: code), count)
        case .cacheTrashPartial(let moved, let failed, let sample): return String(format: table[.cacheTrashPartial] ?? fallback[.cacheTrashPartial]!, locale: Locale(identifier: code), moved, failed, sample)
        case .quickLookSuccess(let output): return String(format: table[.quickLookSuccess] ?? fallback[.quickLookSuccess]!, locale: Locale(identifier: code), output)
        case .quickLookFailure(let output): return String(format: table[.quickLookFailure] ?? fallback[.quickLookFailure]!, locale: Locale(identifier: code), output)
        case .residueFound(let count): return String(format: table[.residueFound] ?? fallback[.residueFound]!, locale: Locale(identifier: code), count)
        case .residueTitle(let name): return String(format: table[.residueTitle] ?? fallback[.residueTitle]!, locale: Locale(identifier: code), name)
        case .uninstallTitle(let name): return String(format: table[.uninstallTitle] ?? fallback[.uninstallTitle]!, locale: Locale(identifier: code), name)
        case .uninstallMessage(let name): return String(format: table[.uninstallMessage] ?? fallback[.uninstallMessage]!, locale: Locale(identifier: code), name)
        case .uninstallFailedMessage(let name, let error): return String(format: table[.uninstallFailedMessage] ?? fallback[.uninstallFailedMessage]!, locale: Locale(identifier: code), name, error)
        case .uninstallFailedTitle(let name): return String(format: table[.uninstallFailedTitle] ?? fallback[.uninstallFailedTitle]!, locale: Locale(identifier: code), name)
        case .homebrewFound(let count): return String(format: table[.homebrewFound] ?? fallback[.homebrewFound]!, locale: Locale(identifier: code), count)
        case .homebrewReadFailed(let error): return String(format: table[.homebrewReadFailed] ?? fallback[.homebrewReadFailed]!, locale: Locale(identifier: code), error)
        case .updateTitle(let name): return String(format: table[.updateTitle] ?? fallback[.updateTitle]!, locale: Locale(identifier: code), name)
        case .updateFailedTitle(let name): return String(format: table[.updateFailedTitle] ?? fallback[.updateFailedTitle]!, locale: Locale(identifier: code), name)
        case .updateDetailFailure(let detail): return String(format: table[.updateDetailFailure] ?? fallback[.updateDetailFailure]!, locale: Locale(identifier: code), detail)
        case .updateMessageSuccess(let name): return String(format: table[.updateMessageSuccess] ?? fallback[.updateMessageSuccess]!, locale: Locale(identifier: code), name)
        case .updateMessageFailure(let detail): return String(format: table[.updateMessageFailure] ?? fallback[.updateMessageFailure]!, locale: Locale(identifier: code), detail)
        case .processFallback(let pid): return String(format: table[.processFallback] ?? fallback[.processFallback]!, locale: Locale(identifier: code), pid)
        default:
            guard let phrase = plain else { return "" }
            return table[phrase] ?? fallback[phrase] ?? ""
        }
    }

    enum Plain: Hashable {
        case tagline, localOnly, refreshStatus, languageMenu
        case languageSystem, languageSimplified, languageTraditional, languageEnglish, languageGerman, languageFrench, languageJapanese, languageKorean
        case sectionHome, sectionClean, sectionAI, sectionSoftware, sectionOptimize, sectionAnalyze, sectionDisplay, sectionStatus, sectionHistory, sectionSettings
        case subtitleHome, subtitleClean, subtitleAI, subtitleSoftware, subtitleOptimize, subtitleAnalyze, subtitleDisplay, subtitleStatus, subtitleHistory, subtitleSettings
        case activityCleanup, activityOptimization
        case chooseFolderTitle, chooseFolderMessage, chooseFolderPrompt
        case cleanNone, cleanFound, scanFailed, aiNone, aiFound
        case aiTrashTitle, aiTrashDetailSuccess, aiTrashDetailPartial, aiTrashSummary
        case cacheTrashSummary, cacheTrashPartial, cacheTrashTitle, cacheTrashDetail
        case quickLookTitle, quickLookSuccess, quickLookFailure
        case residueNone, residueFound, residueTitle, residueDetailSuccess, residueDetailPartial
        case uninstallTitle, uninstallDetail, uninstallMessage, uninstallFailedMessage, uninstallFailedTitle
        case homebrewMissing, versionUnknown, homebrewNone, homebrewFound, homebrewReadFailed
        case updateTitle, updateFailedTitle, updateDetailSuccess, updateDetailFailure, updateMessageSuccess, updateMessageFailure
        case processFallback
        case categoryDeveloper, categoryLogs, categoryCommunication, categorySystemCache
        case aiSession, aiWorktree, aiVisualization, aiAppCache
        case riskSession, riskWorktree, riskVisualization, riskClaude, riskAppCache
        case sourceAppStore, sourceHomebrew, sourceSparkle, sourceUnknown
        case residueSupport, residueCache, residuePreferences, residueState, residueLogs, residueContainer, residueLoginItem
        case displayManagementSubtitle, displayNoDisplay, displayNoDisplayDetail
        case displayResolutionLabel, displayRefreshRate, displayVariableRefresh
        case displaySliderHint, displaySliderContext
    }

    private var plain: Plain? {
        switch self {
        case .tagline: .tagline
        case .localOnly: .localOnly
        case .refreshStatus: .refreshStatus
        case .languageMenu: .languageMenu
        case .languageSystem: .languageSystem
        case .languageSimplified: .languageSimplified
        case .languageTraditional: .languageTraditional
        case .languageEnglish: .languageEnglish
        case .languageGerman: .languageGerman
        case .languageFrench: .languageFrench
        case .languageJapanese: .languageJapanese
        case .languageKorean: .languageKorean
        case .sectionHome: .sectionHome
        case .sectionClean: .sectionClean
        case .sectionAI: .sectionAI
        case .sectionSoftware: .sectionSoftware
        case .sectionOptimize: .sectionOptimize
        case .sectionAnalyze: .sectionAnalyze
        case .sectionDisplay: .sectionDisplay
        case .sectionStatus: .sectionStatus
        case .sectionHistory: .sectionHistory
        case .sectionSettings: .sectionSettings
        case .subtitleHome: .subtitleHome
        case .subtitleClean: .subtitleClean
        case .subtitleAI: .subtitleAI
        case .subtitleSoftware: .subtitleSoftware
        case .subtitleOptimize: .subtitleOptimize
        case .subtitleAnalyze: .subtitleAnalyze
        case .subtitleDisplay: .subtitleDisplay
        case .subtitleStatus: .subtitleStatus
        case .subtitleHistory: .subtitleHistory
        case .subtitleSettings: .subtitleSettings
        case .activityCleanup: .activityCleanup
        case .activityOptimization: .activityOptimization
        case .chooseFolderTitle: .chooseFolderTitle
        case .chooseFolderMessage: .chooseFolderMessage
        case .chooseFolderPrompt: .chooseFolderPrompt
        case .cleanNone: .cleanNone
        case .cleanFound: .cleanFound
        case .scanFailed: .scanFailed
        case .aiNone: .aiNone
        case .aiFound: .aiFound
        case .aiTrashTitle: .aiTrashTitle
        case .aiTrashDetailSuccess: .aiTrashDetailSuccess
        case .aiTrashDetailPartial: .aiTrashDetailPartial
        case .aiTrashSummary: .aiTrashSummary
        case .cacheTrashSummary: .cacheTrashSummary
        case .cacheTrashPartial: .cacheTrashPartial
        case .cacheTrashTitle: .cacheTrashTitle
        case .cacheTrashDetail: .cacheTrashDetail
        case .quickLookTitle: .quickLookTitle
        case .quickLookSuccess: .quickLookSuccess
        case .quickLookFailure: .quickLookFailure
        case .residueNone: .residueNone
        case .residueFound: .residueFound
        case .residueTitle: .residueTitle
        case .residueDetailSuccess: .residueDetailSuccess
        case .residueDetailPartial: .residueDetailPartial
        case .uninstallTitle: .uninstallTitle
        case .uninstallDetail: .uninstallDetail
        case .uninstallMessage: .uninstallMessage
        case .uninstallFailedMessage: .uninstallFailedMessage
        case .uninstallFailedTitle: .uninstallFailedTitle
        case .homebrewMissing: .homebrewMissing
        case .versionUnknown: .versionUnknown
        case .homebrewNone: .homebrewNone
        case .homebrewFound: .homebrewFound
        case .homebrewReadFailed: .homebrewReadFailed
        case .updateTitle: .updateTitle
        case .updateFailedTitle: .updateFailedTitle
        case .updateDetailSuccess: .updateDetailSuccess
        case .updateDetailFailure: .updateDetailFailure
        case .updateMessageSuccess: .updateMessageSuccess
        case .updateMessageFailure: .updateMessageFailure
        case .processFallback: .processFallback
        case .categoryDeveloper: .categoryDeveloper
        case .categoryLogs: .categoryLogs
        case .categoryCommunication: .categoryCommunication
        case .categorySystemCache: .categorySystemCache
        case .aiSession: .aiSession
        case .aiWorktree: .aiWorktree
        case .aiVisualization: .aiVisualization
        case .aiAppCache: .aiAppCache
        case .riskSession: .riskSession
        case .riskWorktree: .riskWorktree
        case .riskVisualization: .riskVisualization
        case .riskClaude: .riskClaude
        case .riskAppCache: .riskAppCache
        case .sourceAppStore: .sourceAppStore
        case .sourceHomebrew: .sourceHomebrew
        case .sourceSparkle: .sourceSparkle
        case .sourceUnknown: .sourceUnknown
        case .residueSupport: .residueSupport
        case .residueCache: .residueCache
        case .residuePreferences: .residuePreferences
        case .residueState: .residueState
        case .residueLogs: .residueLogs
        case .residueContainer: .residueContainer
        case .residueLoginItem: .residueLoginItem
        case .displayManagementSubtitle: .displayManagementSubtitle
        case .displayNoDisplay: .displayNoDisplay
        case .displayNoDisplayDetail: .displayNoDisplayDetail
        case .displayResolutionLabel: .displayResolutionLabel
        case .displayRefreshRate: .displayRefreshRate
        case .displayVariableRefresh: .displayVariableRefresh
        case .displaySliderHint: .displaySliderHint
        case .displaySliderContext: .displaySliderContext
        default: nil
        }
    }
}

@MainActor
enum AppLocalization {
    // Reuse the typed language tables for phrases shared by both lookup APIs.
    private static func phrases(from table: [L10n.Plain: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, source) in L10n.hans {
            if let translated = table[key] { result[source] = translated }
        }
        return result
    }

    private static let germanPhrases = phrases(from: L10n.german).merging(L10n.germanPhrases) { direct, _ in direct }
    private static let frenchPhrases = phrases(from: L10n.french).merging(L10n.frenchPhrases) { direct, _ in direct }
    private static let japanesePhrases = phrases(from: L10n.japanese).merging(L10n.japanesePhrases) { direct, _ in direct }
    private static let koreanPhrases = phrases(from: L10n.korean).merging(L10n.koreanPhrases) { direct, _ in direct }

    static func text(_ source: String) -> String {
        switch LanguageStore.shared.code {
        case "en": return englishPhrases[source] ?? source
        case "zh-Hant": return traditionalPhrases[source] ?? source
        case "de": return germanPhrases[source] ?? englishPhrases[source] ?? source
        case "fr": return frenchPhrases[source] ?? englishPhrases[source] ?? source
        case "ja": return japanesePhrases[source] ?? englishPhrases[source] ?? source
        case "ko": return koreanPhrases[source] ?? englishPhrases[source] ?? source
        default: return source
        }
    }

    static func catalog(for code: String) -> [String: String] {
        switch code {
        case "en": return englishPhrases
        case "zh-Hant": return traditionalPhrases
        case "de": return germanPhrases
        case "fr": return frenchPhrases
        case "ja": return japanesePhrases
        case "ko": return koreanPhrases
        default: return [:]
        }
    }

    private static let englishPhrases: [String: String] = [
        "高风险": "High risk",
        "可整理 %d 项，跳过 %d 项只读数据。": "Eligible for cleanup: %d. Read-only items skipped: %d.",
        "可勾选，清理时跳过占用中或状态不明的缓存。": "You can select this cache. Cleanup skips busy caches and those whose status is unknown.",
        "发现新版本": "Update available",
        "暂无可用更新": "No updates available",
        "检查更新失败": "Update check failed",
        "正在检查更新…": "Checking for updates…",
        "自动检查 Leaf 更新": "Automatically check for Leaf updates",
        "每天检查一次，安装前询问。": "Check daily and ask before installing.",
        "检查 Leaf 更新…": "Check for Leaf updates…",
        "渲染模式": "Rendering", "显示缩放": "Scaling", "物理像素": "Pixels", "%d × %d px": "%d × %d px",
        "所选附件正在使用、已变化或无法确认状态，已保留。请稍后重新扫描。": "Selected attachments are in use, changed, or could not be verified. They were preserved. Scan again later.",
        "微信运行中也可扫描；清理时会跳过正在使用或已经变化的附件。": "You can scan while WeChat is running. Attachments in use or changed since scanning are skipped during cleanup.",
        "已下载的应用更新缓存，可重新下载": "Downloaded app update cache; can be downloaded again",
        "无需退出所有应用；使用中的缓存会跳过，其他项目可以正常清理。": "You can keep your apps open. Caches in use are skipped while other items are cleaned.",
        "可选：退出相关应用后审阅更多缓存": "Optional: quit related apps to review more caches",
        "使用中的缓存已跳过": "Caches in use are skipped",
        "不影响清理其他项目": "Other items can still be cleaned",
        "扫描结果": "Scan results",
        "共 %d 项 · 已选 %d 项（%@）": "%d items · %d selected (%@)",
        "已默认勾选可重建缓存，可自行调整。": "Rebuildable caches are selected by default. Adjust as needed.",
        "暂无可推荐的未占用缓存，可逐项审阅后选择。": "No unused caches can be recommended right now. Review items to select them.",
        "清理所选缓存": "Clean selected caches",
        "清理已停止": "Cleanup stopped",
        "清理部分完成": "Cleanup partially completed",
        "清理完成": "Cleanup complete",
        "已整理 %@ 缓存": "Tidied %@ of caches",
        "已移入废纸篓 %d 项 · 未处理 %d 项": "%d items moved to Trash · %d left untouched",
        "可从废纸篓恢复；清空废纸篓后才会释放磁盘空间。": "Restore items from the Trash if needed. Disk space is freed after the Trash is emptied.",
        "打开废纸篓": "Open Trash",
        "缓存清理": "Cache cleanup",
        "微信专清": "WeChat cleanup",
        "只整理微信已下载到本机的附件。": "Review attachments that WeChat has downloaded to this Mac.",
        "扫描微信附件": "Scan WeChat attachments",
        "添加附件文件夹…": "Add attachment folder…",
        "扫描只读取文件信息，附件默认未勾选；不读取聊天内容或数据库。": "The scan reads file metadata only. Attachments start unselected; chat content and databases are not read.",
        "仅整理已下载附件": "Review downloaded attachments",
        "扫描常见微信数据目录，或手动添加附件文件夹。不会读取聊天文字、数据库或云端文件。": "Scan common WeChat folders or add an attachment folder. Chat text, databases, and cloud files are not read.",
        "请只选择微信附件目录。扫描只读取文件名和文件元数据。": "Select only a WeChat attachment folder. The scan reads filenames and file metadata only.",
        "选择微信附件文件夹": "Choose WeChat attachment folder",
        "添加文件夹": "Add folder",
        "扫描位置已添加。": "Scan location added.",
        "这个扫描位置已添加。": "This scan location has already been added.",
        "移除扫描位置": "Remove scan location",
        "扫描了 %d 个位置": "Scanned %d locations",
        "手动添加": "Added manually",
        "全部附件": "All attachments",
        "当前筛选": "Filtered",
        "已选附件": "Selected",
        "全部类型": "All types",
        "全部账号": "All accounts",
        "全部月份": "All months",
        "全部来源": "All sources",
        "聊天附件": "Chat attachments",
        "缓存与缩略图": "Cache and thumbnails",
        "按文件名或路径筛选": "Filter by filename or path",
        "不限大小": "Any size",
        "至少 %@": "At least %@",
        "不限时间": "Any date",
        "%d 天以前": "Older than %d days",
        "选择筛选结果": "Select filtered",
        "清空选择": "Clear selection",
        "更多筛选": "More filters",
        "重置筛选": "Reset filters",
        "将所选微信附件移入废纸篓？": "Move selected WeChat attachments to the Trash?",
        "所选附件移入废纸篓后，可能无法在微信中再次打开。聊天数据库不会被修改。": "After moving these attachments to the Trash, WeChat may no longer open them. Chat databases will not be changed.",
        "请先退出微信再清理": "Quit WeChat before cleaning",
        "微信正在运行，请先退出微信后再清理附件。": "WeChat is running. Quit it before cleaning attachments.",
        "请先退出微信": "Quit WeChat first",
        "请先完全退出微信，再扫描已下载附件。": "Quit WeChat completely before scanning downloaded attachments.",
        "请先完全退出微信，再扫描附件。微信运行时不能扫描。": "Quit WeChat completely before scanning. Scanning is unavailable while WeChat is running.",
        "需要完全磁盘访问": "Full Disk Access is required",
        "macOS 仍拒绝 Leaf 读取微信附件目录。若“完全磁盘访问”中 Leaf 已开启，请选中旧 Leaf 条目点“−”移除，再点“+”添加当前的 /Applications/Leaf.app 并开启。然后完全退出并重新打开 Leaf，再重新扫描。": "macOS is still denying Leaf access to WeChat's attachment folder. If Leaf is already enabled under Full Disk Access, select the old Leaf entry and click − to remove it, then click + to add the current /Applications/Leaf.app and enable it. Quit and reopen Leaf completely, then scan again.",
        "打开完全磁盘访问设置": "Open Full Disk Access settings",
        "没有发现微信附件": "No WeChat attachments found",
        "可添加实际附件目录，或检查微信是否已下载文件。": "Add an attachment folder or check whether WeChat has downloaded files.",
        "没有匹配的附件": "No matching attachments",
        "更改筛选条件后再查看。": "Change the filters to see other files.",
        "有 %d 个位置未能读取": "%d locations could not be read",
        "另有 %d 个位置未能读取": "%d more locations could not be read",
        "已检查 %d 项，发现 %d 个附件（%@）": "Checked %d entries and found %d attachments (%@)",
        "已检查 %d 项，发现 %d 个附件": "Checked %d entries and found %d attachments",
        "扫描达到安全上限，可添加更具体的附件目录后继续。": "The scan reached its safety limit. Add a more specific attachment folder to continue.",
        "扫描已取消，原有结果仍保留。": "Scan canceled. Previous results are retained.",
        "正在停止扫描…": "Stopping scan…",
        "缓存": "Cache",
        "选择 %@": "Select %@",
        "已移入废纸篓 %d 项（%@）；%d 项未处理，可从废纸篓恢复。": "Moved %d items (%@) to the Trash; %d were not moved. Items in the Trash can be restored.",
        "所选附件已变化或无法访问，请重新扫描后再试。": "Selected attachments changed or could not be accessed. Scan again and retry.",
        "微信附件整理": "WeChat attachment cleanup",
        "移入废纸篓 %d 个已下载附件": "Moved %d downloaded attachments to the Trash",
        "图片": "Images", "视频": "Videos", "音频": "Audio", "文档": "Documents", "压缩包": "Archives", "其他附件": "Other attachments",
        "网页缓存": "Web cache", "沙盒缓存": "Sandboxed app cache",
        "脚本缓存": "Code cache",
        "浏览器配置目录结构未确认，已保留": "Unrecognized browser profile layout; preserved",
        "已知可重建的浏览器缓存，保留历史与登录数据": "Known rebuildable browser cache; history and sign-in data are preserved",
        "若系统开关已打开：更新开发版后，旧授权可能不再匹配。请在系统设置中移除旧 Leaf 条目，再添加当前应用；必要时退出并重新打开 Leaf。": "If the system switch is already on, an updated development build may no longer match the old grant. Remove the old Leaf entry in System Settings and add the current app. Quit and reopen Leaf if needed.",
        "重新请求授权": "Request access again",
        "显示当前应用": "Show current app",
        "显示与屏幕工具": "Display and screen tools",
        "管理外接显示器分辨率，并检查屏幕与保持任务运行。": "Manage external display resolutions, inspect screens, and keep tasks running.",
        "屏幕工具": "Screen tools",
        "屏幕常亮、合盖任务保持、坏点刷新与颜色检查": "Keep the display awake, keep tasks running with the lid closed, refresh stuck pixels, and inspect colors",
        "屏幕常亮": "Keep display awake",
        "保持到": "Until",
        "保持常亮中，直到手动停止": "Display stays awake until you stop it",
        "临时阻止显示器与系统进入睡眠。": "Temporarily prevent the display and Mac from sleeping.",
        "开启常亮": "Keep awake",
        "调整时长": "Change duration",
        "坏点刷新": "Pixel refresh",
        "屏幕刷新": "Screen refresh",
        "缓慢循环纯色，尝试唤醒卡住的像素；无法修复物理坏点。": "Cycle solid colors slowly to try to revive stuck pixels. It cannot repair physically dead pixels.",
        "缓慢循环纯色，尝试唤醒卡住的像素": "Slowly cycle solid colors to try to revive stuck pixels",
        "开始刷新": "Start refresh",
        "停止刷新": "Stop refresh",
        "屏幕检查": "Screen inspection",
        "逐屏显示纯色，检查坏点、色斑和亮度不均。": "Show solid colors on each display to check for pixel, color, and brightness issues.",
        "开始检查": "Start inspection",
        "退出检查": "Exit inspection",
        "屏幕颜色检查": "Screen color inspection",
        "点击屏幕或使用左右方向键切换颜色": "Click the screen or use the arrow keys to change color",
        "退出 · Esc": "Exit · Esc",
        "白色": "White", "黑色": "Black", "红色": "Red", "绿色": "Green", "蓝色": "Blue", "灰色": "Gray", "粉色": "Pink", "黄色": "Yellow",
        "正在运行": "Running",
        "合盖常亮": "Clamshell keep awake",
        "避免合盖锁屏导致 Codex 等 AI 工具停止任务。": "Help prevent Codex and other AI tools from stopping when the lid is closed or the Mac locks.",
        "任务常亮已开启，直到手动停止。": "Task keep-awake is on until you stop it.",
        "开启合盖常亮": "Keep tasks running",
        "停止合盖常亮": "Stop keeping tasks running",
        "屏幕清洁": "Screen cleaning",
        "屏幕已锁定，按 Esc 退出。": "Screen input is locked. Press Esc to exit.",
        "暂时锁定屏幕输入，方便擦拭屏幕。": "Temporarily lock screen input while you wipe the display.",
        "开始清洁": "Start cleaning",
        "退出清洁": "Exit cleaning",
        "读取 %d 项，已勾选 %d 项推荐清理内容。": "Read %d items; selected %d recommended items.",
        "已默认勾选推荐清理项，可自行调整。": "Recommended items are selected. Adjust your selection as needed.",
        "选择推荐项": "Select recommended",
        "已知可重建的应用缓存": "Known rebuildable app cache",
        "超过 7 天未修改的日志": "Log unchanged for over 7 days",
        "从一簇叶子开始": "Start with a handful of leaves",
        "正在审阅：": "Reviewing: ",
        "目录审阅超过时间或条目上限，已保留。": "Directory review exceeded the time or entry limit; preserved.",
        "从一片叶子开始": "Start with a leaf",
        "扫描缓存与日志，先审阅，再决定如何整理。": "Scan caches and logs. Review them before deciding what to tidy up.",
        "整理应用，留意每一处占用。": "Keep apps and their space in view.",
        "按来源检查更新，安装前再次确认。": "Check updates by source. Review before installing.",
        "先看清，再轻轻整理。": "Review first. Then make room.",
        "正在查看每片叶子…": "Taking a look at each leaf…",
        "给空间，留一点余地。": "Make a little room.",
        "已读取缓存 · 不会自动勾选": "Scanned caches · nothing selected automatically",
        "读取用户缓存、开发缓存和日志，不改动文件。": "Read user caches, developer caches and logs without changing files.",
        "扫描 → 审阅 → 整理": "Scan → Review → Tidy up",
        "重新扫描": "Scan again",
        "搜索缓存名称或路径": "Search cache name or path",
        "没有匹配的缓存": "No matching caches",
        "选择当前列表": "Select visible items",
        "移入废纸篓后仍占用空间": "Items in the Trash still use space",
        "整理所选": "Tidy up selected",
        "把日常维护理顺。": "Keep everyday maintenance in order.",
        "快速预览": "Quick Look",
        "修复预览异常，重建可再生缓存。": "Refresh previews and rebuild their caches.",
        "用户环境": "User environment",
        "先检查，发现的问题由你逐项决定。": "Inspect first, then review each finding.",
        "其他数据库、网络与权限维护仍在接入中。": "Additional database, network and permission maintenance is in development.",
        "仅移走这一项？": "Move only this item?",
        "偏好文件可能影响应用设置。退出相关应用后再操作；可从废纸篓恢复。只处理此文件。": "This preference may affect app settings. Quit the associated app first. Only this file is moved and can be restored from the Trash.",
        "仅移走失效链接，不移走链接目标。可从废纸篓恢复。": "Only the broken link is moved, never its target. It can be restored from the Trash.",
        "正在整理，让每片叶子归位。": "Putting each leaf in its place.",
        "选好项目，再开始。": "Choose what to maintain.",
        "诊断只读取信息；预览维护会重建服务或缓存。": "Diagnostics are read-only. Preview maintenance rebuilds services or caches.",
        "已处理 %d / %d 项": "Processed %d of %d tasks",
        "停止": "Stop",
        "运行所选": "Run selected",
        "运行所选 · %d 项": "Run selected · %d tasks",
        "清除选择": "Clear selection",
        "查看详细结果": "View details",
        "移入废纸篓…": "Move to Trash…",
        "只读诊断": "Read-only check",
        "维护操作": "Maintenance",
        "未发现问题": "No issues found",
        "置顶": "Pin",
        "取消置顶": "Unpin",
        "全部": "All",
        "启动时间": "Started at",
        "好": "OK",
        "完成": "Done",
        "排序": "Sort",
        "操作": "Actions",
        "未确认": "Unconfirmed",
        "显示 %d / %d 项": "Showing %d of %d items",
        "搜索进程名称或 PID": "Search process name or PID",
        "升序，点击切换": "Ascending; click to change",
        "降序，点击切换": "Descending; click to change",
        "显示数量": "Rows",
        "暂停列表": "Pause list",
        "恢复列表": "Resume list",
        "没有匹配的可读取进程": "No readable processes match",
        "CPU 100% 表示占满一个核心；首个采样周期显示 —。": "100% CPU means one full core; the first sample shows —.",
        "采样于": "Sampled at",
        "列表暂停于": "List paused at",
        "最近采样可读取 %d / %d 个进程；退出或权限受限的进程可能未列出。": "The latest sample could read %d of %d processes; exited or restricted processes may be omitted.",
        "进程采样失败，列表保留上次结果。": "Process sampling failed; the previous list is retained.",
        "进程信息": "Process information",
        "置顶或取消置顶": "Pin or unpin",
        "复制 PID": "Copy PID",
        "复制名称": "Copy name",
        "请求退出或结束": "Request quit or termination of",
        "请求应用正常退出？": "Request a normal app quit?",
        "请求结束这个进程？": "Request termination of this process?",
        "请求退出": "Request quit",
        "发送 SIGTERM": "Send SIGTERM",
        "应用可以提示保存或拒绝退出。最多等待 15 秒，不会强制结束。": "The app may ask you to save or decline to quit. Waits up to 15 seconds without force quitting.",
        "这是后台或命令行进程。结束可能中断任务或丢失未保存内容；不会自动重试或升级为强制结束。": "This is a background or command-line process. Termination may interrupt work or lose unsaved data; it will not automatically retry or escalate to a force kill.",
        "应用标识": "App identifier",
        "可执行文件": "Executable",
        "这里显示打开详情时的采样值；不将内存占用或 CPU 比例当作实际耗电。": "Values are from the sample used to open this view; memory use and CPU percentage are not measured energy consumption.",
        "进程已退出或身份发生变化，请刷新后重试。": "The process exited or its identity changed. Refresh and try again.",
        "此进程属于系统、其他用户或 Leaf 自身，不能在这里结束。": "This process belongs to the system, another user or Leaf itself and cannot be terminated here.",
        "无法确认进程的可执行文件，已保留。": "The executable could not be confirmed; the process is preserved.",
        "应用没有接受退出请求，请检查是否有保存提示。": "The app did not accept the quit request. Check for a save prompt.",
        "系统拒绝了进程结束请求。": "The system denied the process termination request.",
        "已确认原进程退出。": "The original process was observed to exit.",
        "已发送请求，15 秒内未确认退出；没有强制结束。": "Request sent; exit was not confirmed within 15 seconds. No force kill was used.",
        "macOS 的窗口合成与显示服务。显示器数量、窗口和屏幕共享都可能影响其负载。": "The macOS window compositing and display service. Displays, windows and screen sharing may affect its workload.",
        "macOS 内核任务。其负载可能涉及驱动、设备与温度管理，不能直接当作应用耗电。": "The macOS kernel task. Its workload may involve drivers, devices and thermal management; it is not a measure of app energy use.",
        "Spotlight 的索引相关进程。文件变化后可能暂时忙碌。": "A Spotlight indexing process. It may be temporarily busy after file changes.",
        "Swift 编译工具。构建或索引期间可能使用较多 CPU 与内存。": "A Swift compiler tool. Builds and indexing may use substantial CPU and memory.",
        "Leaf 自身的维护与状态监测进程。": "Leaf’s own maintenance and status monitoring process.",
        "应用辅助进程。可执行文件路径有助于确认其来源；此处不读取进程参数或内存内容。": "An app helper process. Its executable path helps identify its source; command-line arguments and memory contents are not read.",
        "此处没有该进程的专用说明。可通过可执行文件路径和应用标识确认来源。": "No specific description is available for this process. Use its executable path and app identifier to identify the source.",
        "部分项目已保留": "Some items were preserved",
        "%d 项待审阅": "%d items to review",
        "部分完成": "Partially completed",
        "未完成": "Not completed",
        "已取消": "Cancelled",
        "通用": "General",
        "菜单栏": "Menu bar",
        "工具偏好": "Tool preferences",
        "权限与数据": "Permissions & data",
        "让 Leaf 适合你的使用习惯。": "Make Leaf work the way you do.",
        "在菜单栏保留需要的信息。": "Keep useful information in your menu bar.",
        "设置常亮与屏幕清洁工具。": "Configure keep awake and screen cleaning tools.",
        "了解访问范围，管理清理排除项。": "Review access and manage cleanup exclusions.",
        "一片叶子，照料这台 Mac。": "A little care for your Mac.",
        "在登录 Mac 后自动启动。": "Start automatically when you log in to your Mac.",
        "在清理页显示 AI 工具维护。": "Show AI tool maintenance on the Clean page.",
        "随时打开状态面板和常用工具。": "Keep status and everyday tools within reach.",
        "常亮会阻止闲置休眠。": "Keep awake prevents idle sleep.",
        "按 Esc 或等待计时结束即可退出。": "Press Esc or wait for the timer to exit.",
        "风扇定时": "Fan timer",
        "手动调速开始后，经过设定的分钟数就交还给系统。": "Return fan control to macOS after the specified time.",
        "常用工具": "Everyday tools",
        "系统权限": "System permissions",
        "辅助功能": "Accessibility",
        "用于清洁屏幕时拦截输入。": "Used to block input while cleaning the screen.",
        "用于读取受保护目录。": "Used to read protected folders.",
        "已启用": "Enabled",
        "诊断": "Diagnostics",
        "本机诊断报告": "Local diagnostics report",
        "用于排查系统指标和功能状态。": "Helps diagnose system metrics and feature status.",
        "导出…": "Export…",
        "打开设置": "Open Settings",
        "目录读取不完整或超过扫描上限": "Directory read incomplete or scan limit reached",
        "路径不是普通目录，已保留": "Not a regular directory; kept",
        "目录无法读取": "Directory could not be read",
        "扩展登记清单无法读取，保留整个扩展目录": "Extension registration could not be read; the extension folder is kept",
        "未找到扩展登记清单，保留整个扩展目录": "Extension registration was not found; the extension folder is kept",
        "扩展信息或版本结构无法确认，保留整个扩展目录": "Extension metadata or version layout could not be verified; the extension folder is kept",
        "所属工具正在运行，请退出后重新扫描。": "The owning tool is running. Quit it and scan again.",
        "无法完整确认所属工具的进程状态，已保留此项。": "The owning tool's process state could not be confirmed. This item was kept.",
        "此目录已不符合受支持的清理配方，已保留。": "This directory no longer matches a supported cleanup recipe. It was kept.",
        "扫描期间目录已变化，请重新扫描。": "The directory changed during scanning. Scan again.",
        "缓存扫描不完整或目录结构不受支持，已保留此项。": "The cache scan is incomplete or its layout is unsupported. This item was kept.",
        "部分进程状态无法读取，开发工具缓存暂不可清理。": "Some process states could not be read. Developer caches are currently protected.",
        "无法完整审阅目录，已保留此项。": "The directory could not be reviewed completely. It was kept.",
        "相关命令行工具仍占用，或状态无法确认。请关闭相关任务后重新扫描。": "A related command-line tool is active or its state is unknown. Stop the relevant tasks and scan again.",
        "部分范围未纳入本次清理": "Some locations were excluded from this cleanup",
        "相关工具正在运行或状态无法确认，暂不清理": "The tool is active or its state is unknown; kept",
        "暂不清理：": "Kept: ",
        "保留较新版本，仅审阅旧扩展": "Newer versions kept; review older extensions only",
        "清理后可能需要联网重新下载": "May require downloading again after cleanup",
        "清理后需要重新生成": "Must be regenerated after cleanup",
        "扫描已取消，未改动文件。": "Scan cancelled. No files were changed.",
        "已停止等待退出，未开始清理。": "Stopped waiting for apps to quit. Cleanup did not start.",
        "部分应用尚未退出，请处理保存提示后重试；不会强制退出。": "Some apps have not quit. Respond to their save prompts and retry. Apps will not be force quit.",
        "应用已退出，请审阅并选择缓存项目。": "Apps have quit. Review and select cache items.",
        "没有可继续清理的未占用项目。": "No unoccupied items are available to clean.",
        "清理前发现应用占用，请选择退出应用或跳过占用项。": "Apps are using selected data. Quit them or skip occupied items.",
        "已移入废纸篓": "Moved to the Trash",
        "已变化，请重新审阅": "Changed since review; scan and review again",
        "应用占用，已跳过": "In use by an app; skipped",
        "已排除": "Excluded",
        "已移入废纸篓 %d 项，另有 %d 项未处理。": "Moved %d items to the Trash; %d items were left untouched.",
        "取消扫描": "Cancel scan", "停止清理": "Stop cleanup",
        "读取不完整，暂不清理：": "Incomplete read; kept: ",
        "应用占用": "Apps using cache data", "刷新占用状态": "Refresh app activity",
        "系统应用与辅助进程不会自动退出；仍占用的项目将保留。": "System apps and helper processes are not quit automatically. Items still in use are kept.",
        "正在等待应用退出…": "Waiting for apps to quit…", "停止等待": "Stop waiting",
        "退出并审阅": "Quit and review", "退出并继续清理": "Quit and continue cleanup",
        "跳过占用项并继续": "Skip occupied items and continue", "取消此次清理": "Cancel this cleanup",
        "正常退出这些应用？": "Quit these apps normally?", "退出应用": "Quit apps",
        "请先保存工作。应用可能显示保存提示；15 秒后仍未退出会停止等待，不会强制退出。继续清理前会重新核对占用和文件变化。": "Save your work first. Apps may show save prompts. Waiting stops after 15 seconds; apps are never force quit. App activity and file changes are checked again before cleanup.",
        "上次清理的逐项结果": "Last cleanup: results by item",
        "分别管理卸载、更新和启动项；应用包与相关数据分开审阅。": "Manage uninstall, updates and startup separately. Review app bundles and related data independently.",
        "启动项": "Startup",
        "系统保护规则始终生效。": "System path protections are always active.",
        "启动与菜单栏": "Startup and menu bar",
        "登录启动状态由 macOS 返回。": "Login status is reported by macOS.",
        "登录时打开 Leaf": "Open Leaf at login",
        "在系统设置中批准": "Approve in System Settings",
        "显示菜单栏图标": "Show menu bar icon",
        "权限与诊断": "Permissions and diagnostics",
        "按所需功能打开对应的系统授权页面。": "Open the system permission page for the feature you need.",
        "已授权": "Allowed", "未授权": "Not allowed",
        "完全磁盘访问": "Full Disk Access", "由系统管理": "Managed by macOS",
        "磁盘访问范围由扫描结果反映；不会将部分可读误报为完全授权。": "Scan results report actual file access. Partial access is not reported as full permission.",
        "导出本机诊断报告": "Export local diagnostics", "关于 Leaf": "About Leaf",
        "关闭": "Close", "最小化": "Minimize", "缩放": "Zoom",
        "显示应用名称与版本": "Shows the app name and version",
        "叶片主题的 Mac 维护工具。": "A leaf-inspired Mac maintenance tool.",
        "报告只含系统版本、指标和功能状态，不含会话、文件清单或进程名称。": "The report includes system version, metrics and feature status. It excludes conversations, file lists and process names.",
        "诊断报告已保存：": "Diagnostics saved to: ",
        "不再清理此分类": "Exclude this category from cleanup",
        "不再清理此路径": "Exclude this path from cleanup",
        "清理排除项": "Cleanup exclusions",
        "移除排除规则后，重新扫描即可恢复显示。": "Remove an exclusion and scan again to show its items.",
        "暂无排除项，可在清理结果中右键添加。": "No exclusions yet. Add one from a cleanup result's context menu.",
        "恢复扫描": "Include in scans",
        "整理工具缓存，\n审阅旧会话。": "Clear tool caches.\nReview older conversations.",
        "按时间筛选 Claude 文件会话，逐项确认后移入废纸篓。不读取对话内容；数据库会话与工作目录暂时只读。": "Filter Claude file conversations by age and review each before moving it to the Trash. Conversation text is never read; database conversations and worktrees remain read-only for now.",
        "会话保留时间": "Conversation retention",
        "保留全部会话": "Keep all conversations",
        "审阅 %d 天前的会话": "Review conversations older than %d days",
        "整理所选项目": "Move selected items to the Trash",
        "将所选 AI 数据移入废纸篓？": "Move selected AI data to the Trash?",
        "所选会话及关联目录会从原位置移走，可能从工具历史中消失。可从废纸篓放回原路径；数据库和 worktree 不会改动。": "Selected conversations and associated folders will be removed from their original locations and may disappear from the tool's history. Restore them from the Trash to their original paths if needed. Databases and worktrees are left untouched.",
        "工具正在运行，请退出后重新扫描。": "The tool is running. Quit it and scan again.",
        "旧会话默认不勾选；清理会同时移动关联文件，可从废纸篓恢复。": "Older conversations are not selected by default. Cleanup includes associated files; restore them from the Trash if needed.",
        "部分项目已变化或工具正在运行，请退出工具并重新扫描。": "Some items changed or their tools are running. Quit the tools and scan again.",
        "扫描整个磁盘": "Scan whole disk",
        "整个磁盘": "Whole disk",
        "显示内容": "Show",
        "当前目录": "Current folder",
        "最大文件": "Largest files",
        "看清空间的去向。": "See where your space goes.",
        "选择位置": "Choose location",
        "已读取": "scanned",
        "没有已读取的文件": "No files measured",
        "计算中": "Calculating",
        "叶片面积代表容量": "Leaf area represents size",
        "另有 %d 个小项目": "%d smaller items",
        "%d 个小项目": "%d smaller items",
        "小项目": "Smaller items",
        "显示全部": "Show all",
        "文件操作": "File actions",
        "每片叶子是一处空间，大小随容量变化。": "Each leaf is a place on your disk, sized by its contents.",
        "可用 %@ · 总容量 %@": "%@ free · %@ total",

        "屏幕与任务": "Display and tasks",
        "仅任务": "Tasks only",
        "无法保持常亮：%d": "Could not keep awake: %d",
        "磁盘已推出。": "Disk ejected.",
        "请先在系统设置中允许 Leaf 使用辅助功能，再启动清洁屏幕。": "Allow Leaf in System Settings → Accessibility, then start Clean Screen again.",
        "无法锁定输入，请检查辅助功能权限。": "Could not lock input. Check Accessibility permission.",
        "屏幕与键盘已锁定，按 Esc 退出。": "Screen and keyboard locked. Press Esc to exit.",
        "%d 分钟": "%d minutes",
        "一直保持": "Keep on indefinitely",
        "停止常亮": "Turn off Awake",
        "常亮": "Awake",
        "清洁屏幕": "Clean Screen",
        "没有可推出的磁盘": "No ejectable disks",
        "全部推出": "Eject All",
        "推出": "Eject",
        "已开启常亮": "Awake is on",
        "工具": "Tools",
        "常亮模式": "Awake mode",
        "清洁屏幕时长": "Clean Screen duration",
        "手动退出": "Exit manually",
        "常亮会阻止闲置休眠；清洁屏幕需要辅助功能权限，按 Esc 或等待计时结束即可退出。": "Awake prevents idle sleep. Clean Screen requires Accessibility; press Esc or wait for its timer to exit.",
        "打开辅助功能设置": "Open Accessibility settings",

        "AI 维护": "AI Care",
        "返回清理": "Back to Clean",
        "返回扫描入口": "Back to scan start",
        "返回位置选择": "Back to location selection",
        "刷新当前目录": "Refresh folder",
        "文件大小按逻辑容量统计；共享磁盘块可能重复计入，部分不可读目录仅显示已读取大小。": "File totals use logical sizes. Shared blocks may be counted more than once; unreadable folders show only measured content.",
        "部分不可读": "Partially unreadable",
        "将所选文件或目录移入废纸篓？": "Move this file or folder to the Trash?",
        "可从废纸篓恢复。": "You can restore it from the Trash.",
        "在访达中显示": "Reveal in Finder",
        "复制路径": "Copy path",
        "已将 %@ 移入废纸篓，可从废纸篓恢复。": "Moved %@ to the Trash. You can restore it from there.",
        "磁盘文件整理": "Disk cleanup",
        "此位置受到保护或已离开所选目录，请重新扫描。": "This location is protected or outside the selected folder. Scan again.",
        "无法移入废纸篓：%@": "Could not move to the Trash: %@",

        "Mac 巡检工坊": "Mac Care Studio", "仅在本机处理": "Processed on this Mac", "刷新状态": "Refresh status",
        "功能总览": "Feature overview", "缓存、日志与残留": "Caches, logs, and leftovers", "会话、缓存与工作目录": "Sessions, caches, and worktrees",
        "更新、卸载与应用残留": "Updates, uninstall, and app leftovers", "常用系统维护任务": "Routine system maintenance", "目录占用与大文件": "Folder usage and large files",
        "CPU、内存与进程": "CPU, memory, and processes", "清理和优化记录": "Cleanup and optimization history", "界面与扫描偏好": "Interface and scan preferences",
        "叶片索引": "Leaf index", "每片叶子通向一项工具。选择它，开始检查这台 Mac。": "Each leaf opens a tool. Choose one to inspect this Mac.",
        "本机运行": "Runs locally", "巡检工作台": "Care workspace", "扫描、整理和维护都由你决定。每项操作会先说明范围与影响。": "You choose what to scan, clean, and maintain. Each action explains its scope first.",
        "只读扫描": "Read-only scan", "可撤销清理": "Recoverable cleanup", "CPU": "CPU", "磁盘": "Disk",
        "实时总体使用率": "Live overall usage", "活动、连线与压缩页估算": "Active, wired, and compressed memory", "当前启动卷": "Current startup volume",
        "清理": "Clean", "先审阅缓存，再决定哪些叶片可以移入废纸篓。": "Review caches before moving selected leaves to the Trash.",
        "%d 项 · %@": "%d items · %@", "正在读取…": "Reading…", "扫描常用缓存": "Scan common caches",
        "扫描用户缓存、开发工具缓存和用户日志；不扫描系统目录": "Scans user, developer, and log caches. System directories are excluded.",
        "正在计算叶片大小…": "Measuring leaf sizes…", "扫描后按类别检查": "Review results by category", "扫描只读取文件信息。项目不会自动勾选；推荐项仅包含可重新生成的开发缓存。": "Scanning only reads file information. Nothing is selected automatically. Recommendations include regenerable developer caches only.",
        "没有发现缓存项目": "No cache items found", "所选扫描范围当前没有可显示的内容。": "There is nothing to show in the selected scan scope.",
        "已选 %d 项": "%d items selected", "约 %@": "About %@", "全选": "Select all", "全不选": "Select none",
        "推荐：30 天未修改": "Recommend: unchanged for 30 days", "整理叶片": "Move to Trash", "将所选缓存移入废纸篓？": "Move selected caches to the Trash?",
        "移入废纸篓": "Move to Trash", "取消": "Cancel", "所选项目可从废纸篓恢复。请先关闭可能正在使用这些缓存的应用。": "You can restore items from the Trash. Quit apps that may be using these caches first.",
        "选择分类": "Select category", "点开查看每片叶子的来源与大小": "Expand to review each item's source and size", "修改于 %@": "Modified %@",
        "文件正在使用，暂不清理": "Files are in use; skipped for now",
        "对应应用正在运行，暂不清理": "Related app is running; cleanup is paused", "取消选择": "Deselect", "选择": "Select",
        "正在整理叶片": "Moving selected leaves", "所选项目正移入废纸篓；完成后可从那里恢复。": "Selected items are moving to the Trash, where you can restore them later.",
        "AI 工具维护": "AI tool care", "收拢缓存叶片，\n保留正在生长的会话。": "Gather cache leaves,\nkeep active sessions growing.",
        "检查已识别的缓存与旧会话，文件内容不会被读取。": "Review recognized caches and older sessions. File contents are not read.", "已识别数据": "Recognized data",
        "只枚举已知的 AI 会话、worktree 与应用缓存目录；不读取对话内容。会话与工作目录始终保留。": "Lists known AI sessions, worktrees, and app caches without reading conversations. Sessions and worktrees are always kept.",
        "扫描 AI 工具数据": "Scan AI tool data", "会话与 worktree 只读，不会提供删除操作": "Sessions and worktrees are read-only and cannot be deleted here",
        "扫描已识别的 AI 工具": "Scan recognized AI tools", "只读取已知目录名、项目数量与文件大小，不会打开对话内容。": "Reads known directory names, item counts, and sizes without opening conversation content.",
        "应用数据": "App data", "包含会话、设置或数据库，仅供查看。": "Contains sessions, settings, or databases. View only.",
        "没有发现已识别的数据": "No recognized data found", "当前用户目录中没有匹配项。": "No matching items were found in this user folder.",
        "将所选 AI 缓存移入废纸篓？": "Move selected AI caches to the Trash?", "会话、worktree 和可视化数据始终保留；只处理明确标记为缓存的项目。": "Sessions, worktrees, and visualizations are kept. Only items explicitly marked as caches are handled.",
        "应用管理": "App management", "把应用叶片归拢好，\n卸载时看清每一处残留。": "Gather app leaves,\nreview leftovers before uninstalling.",
        "应用包与相关用户数据分开审阅。Homebrew 更新可先检查，再逐项运行。": "Review app bundles and user data separately. Check Homebrew updates before running them individually.",
        "读取已安装应用": "Load installed apps", "检查 Homebrew 更新": "Check Homebrew updates", "%d 个应用": "%d apps",
        "可更新应用": "Apps with updates", "只运行经 Homebrew 管理的 cask": "Only runs casks managed by Homebrew", "正在更新…": "Updating…", "更新": "Update",
        "先读取应用列表": "Load the app list first", "只枚举 /Applications 与个人 Applications 目录，不会改动应用。": "Lists apps in /Applications and your Applications folder without changing them.",
        "搜索应用名称或 Bundle ID": "Search app name or Bundle ID", "版本未知": "Version unknown", "整理残留": "Review leftovers", "卸载": "Uninstall",
        "将应用移入废纸篓？": "Move this app to the Trash?", "%@ 的应用包会移入废纸篓。相关数据需要单独检查。": "The %@ app bundle will move to the Trash. Review its related data separately.",
        "%@ 的相关叶片": "Related items for %@", "检查应用支持、缓存和偏好文件": "Review application support, caches, and preferences",
        "正在读取常见用户数据位置…": "Reading common user data locations…", "容器和支持文件可能包含用户文稿，请逐项核对。": "Containers and support folders may include personal documents. Review each item.",
        "将所选应用数据移入废纸篓？": "Move selected app data to the Trash?", "整理所选叶片": "Move selected items to Trash",
        "系统优化": "System maintenance", "让小小的调整，\n慢慢长成稳定。": "Small adjustments\ncan grow into stability.",
        "可用任务会先检查条件和权限。每项结果都会写进本机活动记录。": "Tasks check requirements and permissions first. Results are recorded locally.",
        "可执行维护": "Available maintenance", "目前接入的任务可以直接运行": "Connected tasks are ready to run", "刷新快速预览缓存": "Refresh Quick Look cache",
        "调用 macOS Quick Look 刷新命令，不删除个人文件。": "Runs the macOS Quick Look refresh command. Personal files are not deleted.", "正在生长…": "Growing…", "运行": "Run",
        "待接入的维护项": "Planned maintenance", "需要系统授权与逐项验证": "Requires system authorization and individual verification",
        "系统数据库维护": "System database maintenance", "通知、邮件与 Spotlight 索引": "Notifications, Mail, and Spotlight indexes", "登录项整理": "Login item review",
        "检查已卸载应用留下的后台启动项": "Find background items left by uninstalled apps", "网络与搜索修复": "Network and search repair",
        "诊断 DNS、网络服务与搜索索引": "Diagnose DNS, network services, and search indexes", "待接入": "Coming later",
        "磁盘空间": "Disk space", "空间越大，叶片越大。": "More space, larger leaves.", "选择一个文件夹开始只读分析。结果里的叶片面积按每个目录或文件的大小分配。": "Choose a folder for a read-only scan. Leaf area reflects each file or folder's size.",
        "选择文件夹": "Choose folder", "无法读取此文件夹": "Could not read this folder", "正在计算叶片面积…": "Calculating leaf area…", "从一个文件夹开始": "Start with a folder",
        "只分析你选择的目录，点击目录叶片可以继续深入。": "Only your selected folder is analyzed. Choose a folder leaf to explore it.", "所选文件夹": "Selected folder",
        "%d 片叶子": "%d leaves", "按空间从大到小": "Largest first", "总计 %@": "Total %@", "在访达中显示 %@": "Show %@ in Finder",
        "文件夹": "Folder", "文件": "File", "已用": "Used", "磁盘已用 %@，总容量 %@": "%@ used of %@",
        "设备状态": "Device status", "一圈一圈，记录运行状态。": "Each ring records system activity.", "设备年轮以实时 CPU 活动呈现。电池功率、温度、风扇与外接设备单独采样。": "Rings visualize live CPU activity. Battery power, temperature, fans, and accessories are sampled separately.",
        "实时电量": "Live charge", "输入": "Input", "系统": "System", "充入电池": "Into battery",
        "CPU、GPU、SSD 与电池的温度采样": "Temperature samples for CPU, GPU, SSD, and battery",
        "处理器温度": "Processor temperature", "图形处理器温度": "Graphics temperature", "存储温度": "Storage temperature",
        "无外接配件": "No accessories", "以上均为只读采样。风扇控制与交还方式见下方卡片。": "All readings are read-only. Fan control and hand-back live in the card below.",
        "外设电量": "Peripheral batteries", "每 10 分钟刷新": "Refreshes every 10 minutes", "刷新外设电量": "Refresh peripheral batteries",
        "正在读取外设电量…": "Reading peripheral batteries…", "未发现可读取电量的外设": "No readable peripheral batteries found",
        "电量协议待确认": "Battery protocol not confirmed",
        "未收到电量数据": "No battery data received",
        "鼠标": "Mouse", "键盘": "Keyboard",
        "重命名外设": "Rename peripheral", "外设名称": "Peripheral name", "识别名称：%@": "Detected name: %@",
        "添加外设图片": "Add peripheral image", "更换外设图片": "Change peripheral image", "选择外设图片": "Choose a peripheral image", "外设图片": "Peripheral image", "产品图片": "Product image",
        "请输入 1–40 个字符的名称。": "Enter a name with 1–40 characters.", "恢复默认": "Restore default",
        "支持系统上报电量、Logitech HID++、ATK / VXE、Endgame Gear、VAXEE、Nordic 和 DARKRIM 设备。": "Supports system-reported battery levels, Logitech HID++, ATK / VXE, Endgame Gear, VAXEE, Nordic, and DARKRIM devices.",
        "放电中": "Discharging", "充电中": "Charging", "充电异常": "Charging error",
        "过去一年的运行记录": "The past year at a glance", "运行记录": "Run history",
        "每一格是一天；颜色越深，当天的清理与维护动作越多。": "One square per day. A deeper shade means more cleanup and maintenance that day.",
        "每天": "Daily", "每周": "Weekly", "共 %d 次操作 · %d 天有记录": "%d actions · %d active days",
        "%@，每一格是一天。": "%@, one square per day.",
        "%@，每一列是一周。": "%@, one column per week.",
        "%@，颜色表示截至当天的累计。": "%@, shade shows the running total.",
        "%@ · 当周 %d 次": "%@ · %d that week", "%@ · 累计 %d 次": "%@ · %d cumulative",
        "共 %d 次": "%d actions", "%d 天有记录": "%d active days",
        "少": "Less", "多": "More", "%@ · %d 次操作": "%@ · %d actions",
        "还没有活动记录。完成一次清理或优化，这一格就会亮起。": "No activity yet. Finishing a cleanup or maintenance run lights a square.",
        "活动热力图，暂无记录": "Activity heatmap, no entries yet",
        "活动热力图，共 %d 次操作，%d 天有记录": "Activity heatmap, %d actions across %d days",
        "电池电量": "Charge", "充电暂停": "Pause charging", "暂停充电": "Pause charging",
        "由适配器继续为系统供电，电池不再充入。": "Run from the adapter so the battery no longer takes charge.",
        "未检测到电池。": "No battery detected.",
        "接入电源适配器后才能暂停充电。": "Connect the power adapter before pausing charging.",
        "电池已充满，没有可暂停的充电。": "The battery is full, so there is no charging to pause.",
        "暂停后由适配器继续为系统供电。": "The adapter keeps powering the system while charging is paused.",
        "暂停充电需要特权充电控制模块。Leaf 目前只显示充电状态，不写入硬件。": "Pausing needs a privileged charge-control helper. Leaf only reports charging state and never writes to hardware.",
        "打开系统电池设置": "Open Battery settings", "返回概览": "Back to overview",
        "充电与功率": "Charging and power", "查看充电与功率设置": "Open charging and power settings",
        "充电头档案": "Charger profile", "本次接电": "Plugged in", "累计输入": "Energy in", "平均功率": "Average",
        "刚刚接入": "Just now", "%d 小时 %d 分": "%d hr %d min",
        "%d W USB-C 电源适配器": "%d W USB-C power adapter", "未知 USB-C 电源适配器": "Unknown USB-C power adapter",
        "未连接电源适配器。接上后这里会显示识别到的充电头。": "No power adapter connected. The detected charger appears here once you plug one in.",
        "识别信息来自系统电源协商结果；第三方充电头通常只上报厂商与产品编号，可手动命名并配图。": "Identification comes from the system power negotiation. Third-party chargers often report only a vendor and product id, so you can name them and add your own image.",
        "编辑充电头名称与图片": "Edit charger name and image", "编辑充电头": "Edit charger",
        "显示名称": "Display name", "例如 桌面 100 W 充电头": "e.g. Desk 100 W charger", "型号": "Model",
        "例如 A2518": "e.g. A2518", "协议": "Protocols", "例如 PD · PPS": "e.g. PD · PPS",
        "选择图片": "Choose image", "清除图片": "Remove image", "恢复自动识别": "Reset to automatic", "保存": "Save",
        "无法读取这张图片。": "That image could not be read.", "已清除自定义图片。": "The custom image was removed.",
        "名称、型号与图片只保存在本机，用于这台 Mac 上识别这个充电头。": "Name, model and image stay on this Mac and only describe this charger.",
        "功率分配": "Power split",
        "按 CPU 负载估算分流": "Split estimated from CPU load",
        "暂无功率流动": "No power flow",
        "功率分配：输入 %@，系统 %@，充入电池 %@": "Power split: input %@, system %@, into battery %@",
        "电池，电量 %@，健康 %@，循环 %@": "Battery, charge %@, health %@, cycles %@",
        "正在充电": "Charging", "正在放电": "Discharging", "已充满": "Fully charged", "已接电源，未充电": "Plugged in, not charging",
        "外接电源下放电": "Discharging while plugged in", "未检测到电池": "No battery detected",
        "电池健康": "Health", "循环次数": "Cycles", "电池温度": "Battery temperature",
        "约 %d 小时 %d 分钟": "About %d hr %d min", "约 %d 分钟": "About %d min",
        "菜单栏电池": "Menu bar battery", "电量": "Charge", "功率": "Power", "电量与功率": "Charge and power",
        "在菜单栏图标旁显示电量、功率，或两者。": "Show charge, power, or both beside the menu bar icon.",
        "电压": "Voltage",
        "总体使用率": "Overall usage", "共 %@": "Total %@", "上传 %@/s": "Upload %@/s", "硬件传感器": "Hardware sensors", "温度、风扇、GPU 与外接配件电量": "Temperature, fans, GPU, and accessory battery",
        "每 4 秒刷新": "Refreshes every 4 seconds", "CPU 温度": "CPU temperature", "GPU 温度": "GPU temperature", "SSD 温度": "SSD temperature", "风扇转速": "Fan speed", "外接电量": "Accessory battery",
        "CPU 与 GPU": "CPU and GPU", "CPU 负载 %@": "CPU load %@", "GPU 负载 %@": "GPU load %@",
        "CPU 温度 %.0f°C": "CPU temperature %.0f°C", "GPU 温度 %.0f°C": "GPU temperature %.0f°C",
        "未公开": "Not provided", "未检测到": "Not detected", "温度与外接电量只读。风扇转速由下方档位直接写入。": "Temperature and accessory battery are read-only. Fan speed is written by the control below.",
        "活动进程": "Active processes", "%d 个进程": "%d processes", "名称": "Name", "内存": "Memory", "PID": "PID", "状态": "Status",
        "显示器": "Displays", "当前显示器": "Current display", "%d 个显示器": "%d displays", "外接显示器 %d": "External display %d", "共 %d 个模式": "%d modes", "再显示 %d 个模式": "Show %d more modes", "收起模式": "Show fewer modes", "展开或收起可用显示模式": "Expand or collapse available display modes", "没有检测到可读取的显示器。": "No readable displays were found.", "macOS 暂时没有提供可切换的显示模式。": "macOS is not currently providing any switchable display modes.", "macOS 无法切换到此显示模式。": "macOS could not switch to this display mode.",
        "已启用 HiDPI。": "HiDPI is enabled.", "已关闭 HiDPI。": "HiDPI is off.", "显示模式已切换。": "Display mode changed.",
        "清晰度与空间，由你选择。": "Choose the balance between clarity and space.", "读取 macOS 提供的显示器分辨率与 HiDPI 模式；切换前会再次确认。": "Read resolutions and HiDPI modes provided by macOS. Leaf confirms before switching.", "管理 macOS 提供的外接显示器分辨率与 HiDPI 模式；切换前会再次确认。": "Manage external display resolutions and HiDPI modes provided by macOS. Leaf confirms before switching.", "刷新显示器": "Refresh displays", "没有可用的显示器": "No displays available", "连接显示器后，Leaf 会读取 macOS 提供的可用模式。": "Connect a display and Leaf will read the available modes from macOS.", "连接外接显示器": "Connect an external display", "分辨率与 HiDPI 管理仅针对外接显示器。连接后点击“刷新显示器”读取可用模式。": "Resolution and HiDPI controls are for external displays. Connect one, then choose Refresh Displays to load its modes.", "正在读取显示器…": "Reading displays…", "只读取当前模式和可用分辨率。": "Reading the current mode and available resolutions.", "切换显示模式？": "Change display mode?", "切换模式": "Change mode", "屏幕会短暂刷新；如果文字大小不合适，可再选一个模式。": "The screen may briefly refresh. Choose another mode if the text size does not feel right.", "启用 HiDPI？": "Enable HiDPI?", "关闭 HiDPI？": "Turn off HiDPI?", "确认切换": "Confirm change", "HiDPI 切换会改变当前显示模式，屏幕可能短暂闪烁。": "Changing HiDPI changes the current display mode and may briefly flicker the screen.",
        "当前分辨率没有成对的 HiDPI / LoDPI 模式，请选择其他分辨率。": "This resolution has no matching HiDPI/LoDPI pair. Choose another resolution.", "主显示器": "Main display", "设为主显示器": "Set as main display", "已切换主显示器。": "Main display changed.", "macOS 无法切换主显示器。": "macOS could not change the main display.", "退出 Leaf": "Quit Leaf", "仅菜单栏运行": "Run in menu bar only", "隐藏 Dock 图标和主窗口；可从菜单栏面板打开主窗口。": "Hide the Dock icon and main window. Open the main window from the menu bar panel.", "打开主窗口": "Open main window", "内建显示器": "Built-in display", "外接显示器": "External display", "未知分辨率": "Unknown resolution", "在同一分辨率下切换 Retina 与标准渲染。": "Switch between Retina and standard rendering at the same resolution.", "当前分辨率没有成对的 HiDPI / LoDPI 模式，可在下方选择其他模式。": "This resolution has no matching HiDPI/LoDPI pair. Choose another mode below.", "未启用": "Off", "关闭 HiDPI": "Turn off HiDPI", "启用 HiDPI": "Enable HiDPI", "切换当前分辨率的 HiDPI 渲染": "Switch HiDPI rendering at the current resolution", "需要有 HiDPI 与 LoDPI 两种当前分辨率模式": "This resolution needs both HiDPI and LoDPI modes",
        "可用显示模式": "Available display modes", "模式由 macOS 提供；同一尺寸仅显示一个推荐刷新率。": "Modes are provided by macOS. One suggested refresh rate is shown per size.", "模式范围": "Mode range", "所有模式": "All modes", "没有读取到模式": "No modes were read", "macOS 没有公开可切换的显示模式；你仍可在系统设置中调整显示器。": "macOS did not expose switchable modes. You can still adjust the display in System Settings.", "没有 HiDPI 模式": "No HiDPI modes", "此显示器当前没有公开 HiDPI 分辨率。": "This display does not currently expose HiDPI resolutions.", "当前": "Current", "原生": "Native", "Retina 渲染": "Retina rendering", "标准渲染": "Standard rendering", "重新读取": "Read again",
        "设备年轮状态图": "Device activity rings", "风扇控制": "Fan control",
        "交给系统": "System", "轻声": "Quiet", "均衡": "Balanced", "强劲": "Strong",
        "自定义": "Custom", "触发温度": "Trigger temperature", "目标转速": "Target speed",
        "应用修改": "Apply changes", "启用规则": "Enable rule", "定时关闭分钟数": "Auto-off minutes",
        "设置触发温度与目标转速，降温后自动交还系统。": "Set a trigger temperature and target RPM. Cooling returns control to the system.",
        "自定义温度或转速无效，请检查输入。": "Check the custom temperature and RPM values.",
        "未能确认风扇已交还系统，请重试交给系统。": "System fan control could not be confirmed. Try System again.",
        "设置温度与转速后，点击启用规则。": "Set the temperature and RPM, then enable the rule.",
        "正在启用温度规则…": "Starting the temperature rule…",
        "当前 %@ · 等待达到触发温度": "%@ · Waiting for the trigger temperature",
        "当前 %@ · 已触发 %@ RPM": "%@ · Running at %@ RPM",
        "高温保护 · 已交还系统散热": "Heat protection · System cooling active",
        "温度读取不可用 · 已交还系统": "Temperature unavailable · System control active",
        "温度规则未能启用，请重试。": "The temperature rule could not start. Try again.",
        "请输入 35–90°C 的温度和 1–16383 RPM 的转速。": "Enter 35–90°C and 1–16383 RPM.",
        "使用 CPU / GPU 较高温度；降温 3°C 后交还系统，95°C 起由系统接管散热。": "Uses the higher CPU/GPU temperature. Returns to system control after cooling by 3°C or reaching 95°C.",
        "风扇 %d：%d–%d RPM": "Fan %d: %d–%d RPM",
        "目标转速会分别限制在每个风扇上报的范围内。到时或退出时交还系统。": "Targets are clamped to each fan's reported range. The timer or quitting returns control to the system.",
        "填 0 表示持续监控温度，直到交给系统或退出 Leaf。": "Enter 0 to monitor until you select System or quit Leaf.",
        "15 分钟": "15 minutes", "30 分钟": "30 minutes", "1 小时": "1 hour", "不自动恢复": "Don't restore",
        "倒计时交还": "Hand back after", "剩余": "Left",
        "已取消授权，风扇仍由系统管理。": "Authorization was cancelled. The system still controls the fans.",
        "到时或退出时交还系统。": "Control returns when the timer ends or Leaf quits.",
        "按每个风扇的最高转速取比例，并限制在它报告的最低与最高转速之间。退出时交还系统。": "Each target is a share of that fan's maximum and stays inside its reported range. Leaf hands control back on quit.",
        "无法连接风扇控制器。": "Could not connect to the fan controller.",
        "没有读到可控制的风扇。": "No controllable fans were found.",
        "这台 Mac 没有风扇模式键，无法手动调速。": "This Mac has no fan mode key, so manual control is unavailable.",
        "解锁风扇超时，已交还系统管理。": "Unlocking the fan timed out. Control was returned to the system.",
        "转速写入失败，已交还系统管理。": "The speed write failed. Control was returned to the system.",
        "运行从容": "Steady", "有些忙碌": "Busy", "负荷偏高": "Under load",
        "开机 %d 天": "Up %d days", "开机 %d 小时": "Up %d hours", "%d 核": "%d cores",
        "可用空间": "Free space", "已用 %@": "Used %@", "上传": "Upload", "高占用进程": "Busy processes",
        "活动记录": "Activity log", "像代码提交一样，回看每次整理和优化。记录保存在本机。": "Review each cleanup and maintenance action like a commit history. Records stay on this Mac.",
        "%d 次": "%d runs", "%@ 已移入废纸篓": "%@ moved to the Trash", "系统维护操作记录": "System maintenance actions", "%d 条": "%d entries", "最多保留最近 500 条": "Keeps the latest 500 entries",
        "还没有活动记录": "No activity yet", "完成清理或优化后，操作摘要会出现在这条时间线上。": "Cleanup and maintenance summaries will appear here.", "已完成": "Completed", "需检查": "Needs review",
        "设置": "Settings", "选择界面语言与偏好。后续可以在同一语言表中添加更多语言。": "Choose the interface language and preferences. More languages can be added to the same catalog.",
        "应用语言": "App language", "跟随系统，或选择简体中文或 English": "Follow the system, or choose Simplified Chinese or English", "跟随系统": "Follow System", "外观": "Appearance", "应用外观": "App appearance", "林间晨曦": "Forest Dawn", "月夜松林": "Moonlit Pines", "绿野仙踪": "Emerald Grove", "深色时": "When dark", "快捷工具": "Quick tools", "第 %d 列": "Column %d", "颜色检查": "Color check", "当前设备不支持这些显示开关。": "These display switches are not supported on this device.",
        "显示 AI 清理入口": "Show AI Care", "在主导航与叶片索引中显示已支持的 AI 工具维护": "Show supported AI tool care in navigation and the leaf index",
        "菜单栏显示实时指标": "Show live menu bar metrics", "允许从菜单栏快速查看 CPU、内存、磁盘和网络": "Quickly view CPU, memory, disk, and network from the menu bar", "状态卡片内容": "Status cards", "选择在菜单栏面板中显示的信息。": "Choose what to show in the menu bar panel.", "处理器与显卡": "Processor and graphics", "网络速度": "Network speed", "在菜单栏面板中以圆环显示外接鼠标与键盘的电量。": "Show mouse and keyboard battery levels as rings in the menu bar panel.", "状态卡片已隐藏，可在设置中重新选择显示内容。": "All status cards are hidden. Choose items to show in Settings.",
        "保护系统路径": "Protect system paths", "扫描目录不会自动处理系统位置；清理始终需要你确认": "System locations are excluded, and cleanup always requires your confirmation",
        "权限状态": "Permission status", "磁盘访问、辅助功能与硬件 helper 状态会按功能单独检查。": "Disk access, Accessibility, and hardware helper status are checked per feature.", "按需申请": "Requested when needed",
        "CPU 使用率": "CPU usage", "已用内存": "Memory used", "网络下载": "Network download", "电池": "Battery", "清理缓存": "Clean caches", "分析磁盘": "Analyze disk",
        "开发工具": "Developer tools", "用户日志": "User logs", "通讯工具": "Communication apps", "系统缓存": "System cache", "App 缓存与日志": "App caches and logs", "AI 工具": "AI tools",
        "读取了 %d 个目录；项目默认均未选中。": "Read %d folders. Nothing is selected yet.", "没有找到可审阅的缓存项目。": "No cache items are available to review.",
        "扫描未完成：%@": "Scan did not finish: %@", "已将 %d 项移入废纸篓，可从废纸篓恢复。": "Moved %d items to the Trash. You can restore them from there.",
        "已移入废纸篓 %d 项；%d 项失败：%@": "Moved %d items to the Trash. %d failed: %@", "缓存项目已移入废纸篓；操作可从废纸篓恢复。": "Cache items moved to the Trash. You can restore them from there.",
        "%@，%@": "%@, %@", "%d 项": "%d items", "优化": "Optimize", "全部活动": "All activity", "整理所选缓存": "Move selected caches to the Trash",
        "%d 项缓存对应的应用正在运行，请退出后重新扫描。": "Apps related to %d cache items are running. Quit them and scan again.", "另有 %d 项因应用正在运行而跳过。": "%d additional items were skipped because their apps are running.",
        "正在检查…": "Checking…",         "种子萌芽示意图": "Seed sprouting illustration", "网络 ↓": "Network ↓",
        "跟随系统，或从列表中选择语言": "Follow the system, or choose a language from the list",
        "GPU": "GPU", "HiDPI": "HiDPI", "SSD": "SSD",
        "停止手动调速，把风扇交还给 macOS。": "Stop manual speed control and return the fans to macOS.",
        "分辨率与 HiDPI 模式": "Resolution and HiDPI modes",
        "分钟": "minutes",
        "在 Finder 中显示": "Show in Finder",
        "填 0 表示一直保持当前档位，直到你改回交给系统或退出 Leaf。": "Enter 0 to keep the current level until you choose System or quit Leaf.",
        "失败": "Failed",
        "定时关闭": "Auto off",
        "已选 %d 项 · %@": "%d selected · %@",
        "手动调速开始后，经过这些分钟就交还给系统。填 0 表示不自动关闭。": "After manual control starts, return the fans to the system after this many minutes. Enter 0 to disable auto-off.",
        "扫描本机微信文件目录，列出已下载的附件和缓存。不会读取聊天文字、数据库或云端文件。": "Scan local WeChat folders and list downloaded attachments and caches. Chat text, databases, and cloud files are not read.",
        "按每个风扇的最高转速取比例，并限制在它报告的最低与最高转速之间。到时或退出时交还系统。": "Each target is a share of that fan's maximum and stays inside its reported range. Control returns when the timer ends or Leaf quits.",
        "推荐": "Recommended",
        "没有发现微信附件。可添加实际附件目录，或检查微信是否已下载文件。": "No WeChat attachments found. Add an attachment folder, or check whether WeChat has downloaded files.",
        "目标约为最高转速的 50%，在安静和散热之间取中。": "Targets about 50% of maximum speed, between quiet and cooling.",
        "目标约为最高转速的 80%，散热更强，风扇声音也更大。": "Targets about 80% of maximum speed for stronger cooling and more fan noise.",
        "目标约为这台机器每个风扇最高转速的 35%，声音更小。": "Targets about 35% of each fan's maximum speed, so the fans stay quieter.",
        "累计总量": "Running total",
        "请先完全退出微信，再扫描已下载附件。微信运行时不能扫描。": "Quit WeChat completely before scanning downloaded attachments. Scanning is unavailable while WeChat is running.",
        "重新检查": "Check again",
        "权限蓝点与实时活动（macOS 27.3+）": "Protection Override Indicator & Live Activities (macOS 27.3+)",
        "菜单栏权限指示器": "Menu Bar Protection Indicator",
        "隐藏 macOS 27.3+ 菜单栏实时活动指示器与蓝点": "Hide the macOS 27.3+ menu bar Live Activity indicator and blue dot",
        "此功能仅适用于 macOS 27.3 及以上版本，用于隐藏系统与软件保护覆盖的实时活动和菜单栏蓝色权限图标。": "Available on macOS 27.3 and later to hide System & App Protection Override Live Activities and the fallback blue menu bar icon.",
        "暂未检测到使用系统保护覆盖权限的应用。": "No Protection Override apps detected yet.",
        "恢复实时活动与菜单栏默认设置？": "Restore default Live Activity and menu bar settings?",
        "恢复默认设置": "Restore Defaults",
        "将关闭两项隐藏开关，并把修改前备份的系统实时活动和控制中心菜单栏设置恢复原样。": "This turns off both hiding switches and restores the original Live Activity and Control Center menu bar settings saved before Leaf changed them.",
        "菜单栏指示器：需要「完全磁盘访问」权限": "Menu bar indicator: Full Disk Access required",
        "菜单栏指示器：未启用隐藏": "Menu bar indicator: hiding is turned off",
        "菜单栏指示器：仍可见，正在尝试移除…": "Menu bar indicator: still visible, removing…",
        "菜单栏指示器：正在应用控制中心设置…": "Menu bar indicator: applying Control Center settings…",
        "菜单栏指示器：规则已应用（授予辅助功能可自动校验）": "Menu bar indicator: allowlist applied (grant Accessibility to auto-verify)",
        "菜单栏指示器：已隐藏": "Menu bar indicator: hidden",
        "实时活动：当前系统不支持此接口": "Live Activities: private API unavailable on this macOS version",
        "实时活动：暂未检测到高权限应用": "Live Activities: no Protection Override apps detected yet",
        "实时活动：已隐藏全部 %d 个应用": "Live Activities: hidden for all %d apps",
        "实时活动：已隐藏 %d / %d 个应用": "Live Activities: hidden for %d of %d apps",
        "隐藏菜单栏的实时活动指示器": "Hide Menu Bar Live Activity Indicator",
        "更新控制中心允许列表以隐藏 AXVisualSupportAgent 图标，无需关闭 SIP，登录与唤醒后自动校验。": "Updates Control Center's allowlist to hide the AXVisualSupportAgent icon without disabling SIP, and re-verifies on login and wake.",
        "隐藏蓝点": "Hide Blue Dot",
        "隐藏系统与软件保护覆盖的实时活动提示，并通过系统日志监听自动处理新启动的应用。": "Hides System & App Protection Override Live Activities and watches the unified log to hide newly launched apps automatically.",
        "需要先授予「完全磁盘访问」权限，才能读写控制中心允许列表与实时活动配置。": "Grant Full Disk Access first so Leaf can update Control Center's allowlist and Live Activity settings.",
        "推荐授予「辅助功能」权限，以便自动检测并在图标重新出现时即时移除。": "Grant Accessibility (recommended) so Leaf can detect and remove the icon automatically if it reappears.",
        "请求授权": "Request Access",
        "已隐藏": "Hidden",
        "显示中": "Visible",
        "已检测到的高权限应用": "Detected Protection Override Apps",
        "立即重新应用": "Reapply Now",
        "需要授予「完全磁盘访问」权限，才能更新系统菜单栏允许列表。": "Grant Full Disk Access to update macOS's Menu Bar allowlist.",
        "无法恢复菜单栏设置，请检查「完全磁盘访问」权限。": "Could not restore menu bar settings. Check Full Disk Access.",
        "已恢复系统的实时活动与菜单栏默认设置。": "Restored default Live Activity and menu bar settings.",
        "部分设置未能恢复，请检查「完全磁盘访问」权限后重试。": "Some settings could not be restored. Check Full Disk Access and try again.",
        "无法创建合盖常亮状态文件。": "Could not create clamshell keep-awake state file.",
        "已取消管理员授权。": "Administrator authorization was canceled.",
        "未能开启合盖常亮，请确认管理员授权是否通过。": "Could not enable clamshell keep-awake. Check administrator authorization.",
        "系统休眠仍处于禁用状态，可点击「恢复系统休眠」。": "System sleep is still disabled. Click Restore System Sleep to re-enable it.",
        "未能恢复系统休眠设置。": "Could not restore system sleep settings.",
        "真合盖不休眠已开启（点击停止或退出 Leaf 自动恢复休眠）。": "Clamshell sleep disabled (restores automatically on Stop or quitting Leaf).",
        "检测到系统休眠当前已被禁用，可一键恢复。": "System sleep is currently disabled and can be restored with one click.",
        "通过 pmset 禁用合盖休眠，避免合盖导致 Codex 等 AI 工具中断。": "Disables lid-closed sleep via pmset so background AI tools keep running when closed.",
        "恢复系统休眠": "Restore Sleep",
        "EDR 增亮": "EDR Boost",
        "原生亮度": "Native Brightness",
        "DDC 硬件": "DDC Hardware",
        "软件调暗": "Software Dimming",
        "亮度与色彩控制": "Brightness & Color Controls",
        "亮度调节、XDR 超高亮度、外接屏 DDC 硬件控制、夜览与画面微调": "Brightness, XDR Extra Brightness, external DDC hardware controls, Night Shift, and image tuning",
        "亮度与外接屏控制": "Brightness & External Monitor",
        "亮度与音量控制": "Brightness & Volume",
        "系统音量": "System Volume",
        "静音": "Mute",
        "取消静音": "Unmute",
        "已静音": "Muted",
        "显示亮度": "Display Brightness",
        "100% 标准上限": "100% SDR Max",
        "超高亮度（Extra Brightness）": "Extra Brightness (EDR)",
        "突破 100% SDR 上限，调用 XDR / HDR 亮度余量；功耗更高。": "Push past 100% SDR using XDR/HDR headroom. Draws more power.",
        "显示器音量（DDC）": "Monitor Volume (DDC)",
        "输入源切换（DDC）": "Input Source (DDC)",
        "正在读取显示器端口…": "Reading monitor inputs…",
        "扫描显示器支持的端口": "Scan Supported Inputs",
        "选择输入源": "Select Input",
        "已发送输入源切换指令：%@": "Sent input switch command: %@",
        "显示器未响应输入源切换指令。": "Monitor did not respond to the input switch command.",
        "色彩与显示开关": "Color & Display Toggles",
        "系统夜览、原彩、深色模式与单屏色彩调节": "System Night Shift, True Tone, Dark Mode, and per-display color controls",
        "夜览": "Night Shift",
        "原彩": "True Tone",
        "深色模式": "Dark Mode",
        "隐藏刘海区域": "Hide Notch Area",
        "已隐藏刘海": "Notch Hidden",
        "高动态范围（HDR）": "High Dynamic Range (HDR)",
        "色彩模式": "Color Mode",
        "全范围": "Full Range",
        "有限范围": "Limited Range",
        "对比度": "Contrast",
        "伽马（Gamma）": "Gamma",
        "增益": "Gain",
        "色温（冷 ↔ 暖）": "Color Temperature (Cool ↔ Warm)",
        "反转颜色": "Invert Colors",
        "重置画面": "Reset Image",
        "画面微调（Gamma / 对比度 / 色温）": "Image Adjustment (Gamma / Contrast / Temp)",
        "已调整": "Adjusted",
        "状态栏模块": "Status bar modules",
        "选择在菜单栏显示的监控数据。每个模块是独立的状态栏项，点击任意一项都会打开 Leaf 面板。": "Choose the live data shown in the menu bar. Each module is a separate menu bar item; click any item to open Leaf.",
        "使用率": "Usage",
        "温度": "Temperature",
        "SoC 功耗": "SoC power",
        "整机功耗": "System power",
        "下载": "Download",
        "点击打开 Leaf": "Click to open Leaf",
        "传感器": "Sensors",
        "网络": "Network",
        "选择合并到同一个状态栏图标里显示的监控数据；勾选越多，图标越紧凑地横向展开，点击图标打开 Leaf 面板。": "Choose the live data shown together in one compact menu bar item. More selections add columns without adding height; click the item to open Leaf.",
        "选择合并到同一个状态栏图标里显示的监控数据；多个分类各占一组，自动排成最多两行，点击图标打开 Leaf 面板。": "Choose the live data shown in one compact menu bar item. Each category stays grouped, laid out across at most two rows; click the item to open Leaf.",
        "未选择指标": "No metrics selected",
        "下载速度": "Download speed",
        "上传速度": "Upload speed",
        "监控图标样式": "Metrics item style",
        "列分隔": "Column separator",
        "点击编辑标签": "Click to edit label",
        "该分类已全部放入网格": "All items in this category are placed",
        "1 分钟负载": "Load 1m",
        "5 分钟负载": "Load 5m",
        "15 分钟负载": "Load 15m",
        "CPU 最高进程": "Top CPU process",
        "HiDPI 状态": "HiDPI state",
        "交换空间": "Swap",
        "充电头输入": "Charger input",
        "充电头额定": "Charger rating",
        "充电状态": "Charging state",
        "内存总量": "Total memory",
        "内存最高进程": "Top memory process",
        "分辨率": "Resolution",
        "剩余时间": "Time left",
        "压缩内存": "Compressed memory",
        "可用内存": "Available memory",
        "外设": "Accessories",
        "已接电源": "On power",
        "已用空间": "Used space",
        "无电池": "No battery",
        "显示": "Display",
        "状态栏网格": "Menu bar grid",
        "电池功率": "Battery power",
        "磁盘写入": "Disk write",
        "磁盘读取": "Disk read",
        "系统负载功耗": "System load power",
        "累计上传": "Total sent",
        "累计下载": "Total received",
        "缓存内存": "Cached memory",
        "运行时间": "Uptime",
        "进程数": "Processes",
        "音量": "Volume",
        "风扇 1 转速": "Fan 1 speed",
        "风扇 2 转速": "Fan 2 speed",
        "删除列": "Delete column",
        "状态栏图标按两行对齐网格显示；标签、数值都是独立格子，可在下方网格中拖动组合。": "The menu bar item is a two-row aligned grid. Labels and values are independent cells; drag them in the grid below to combine them.",
        "拖动格子左侧的把手放到任意位置；从「可添加的数据」拖入空位或已占用的格子。": "Drag the handle on the left of a cell to any slot; drag items from Available data into empty or occupied slots.",
        "拖放到此": "Drop here",
        "拖动": "Drag",
        "移除": "Remove",
        "可添加的数据": "Available data",
        "添加一列": "Add column",
        "拖到空位添加标签": "Drag into a slot to add a label",
        "选择要拼进同一个状态栏图标的监控数据；每一项都可单独排序、指定行和标签，点击图标打开 Leaf 面板。": "Choose which metrics to assemble into the single menu bar item. Every item can be reordered, placed on a row, and given its own label; click the item to open Leaf.",
        "文字大小": "Text size",
        "小": "Small",
        "中": "Medium",
        "大": "Large",
        "单行排列": "Single row",
        "分类分隔": "Category separator",
        "留白": "Spacing",
        "竖线": "Divider",
        "圆点": "Dot",
        "预览": "Preview",
        "监控分类与顺序": "Categories and order",
        "数据项与顺序": "Items and order",
        "所有监控数据都可以单独启用、排序并指定所在行；标签可自由编辑。": "Every metric is an independent item: enable it, reorder it, choose its row, and edit its label freely.",
        "标签": "Label",
        "可选前缀": "Optional prefix",
        "上移": "Move up",
        "下移": "Move down",
        "配置 %@": "Configure %@",
        "位置": "Position",
        "自动": "Auto",
        "第一行": "Row 1",
        "第二行": "Row 2",
        "按住 ⌘ 可拖动菜单栏图标调整它在菜单栏中的位置。": "Hold ⌘ and drag the menu bar item to change its position in the menu bar.",
        "显示 Leaf 叶子图标": "Show Leaf icon",
        "在监控图标旁显示 Leaf 叶子图标；两者都关闭时仍会保留叶子图标入口。": "Show the Leaf icon beside the metrics item; if both are hidden, the leaf icon stays as the only entry."
    ]

    private static let traditionalPhrases: [String: String] = [
        "高风险": "高風險",
        "可整理 %d 项，跳过 %d 项只读数据。": "可整理 %d 項，略過 %d 項唯讀資料。",
        "可勾选，清理时跳过占用中或状态不明的缓存。": "可勾選，清理時會略過使用中或狀態不明的快取。",
        "发现新版本": "發現新版本",
        "暂无可用更新": "暫無可用更新",
        "检查更新失败": "檢查更新失敗",
        "正在检查更新…": "正在檢查更新…",
        "自动检查 Leaf 更新": "自動檢查 Leaf 更新",
        "每天检查一次，安装前询问。": "每天檢查一次，安裝前詢問。",
        "检查 Leaf 更新…": "檢查 Leaf 更新…",
        "渲染模式": "算繪模式", "显示缩放": "顯示縮放", "物理像素": "像素", "%d × %d px": "%d × %d px",
        "所选附件正在使用、已变化或无法确认状态，已保留。请稍后重新扫描。": "所選附件正在使用、已變更或無法確認狀態，已保留。請稍後重新掃描。",
        "微信运行中也可扫描；清理时会跳过正在使用或已经变化的附件。": "微信執行中也可掃描；清理時會略過正在使用或已變更的附件。",
        "已下载的应用更新缓存，可重新下载": "已下載的應用程式更新快取，可重新下載",
        "无需退出所有应用；使用中的缓存会跳过，其他项目可以正常清理。": "無需結束所有應用程式；使用中的快取會略過，其他項目可正常清理。",
        "可选：退出相关应用后审阅更多缓存": "可選：結束相關應用程式後檢視更多快取",
        "使用中的缓存已跳过": "使用中的快取已略過",
        "不影响清理其他项目": "不影響清理其他項目",
        "扫描结果": "掃描結果",
        "共 %d 项 · 已选 %d 项（%@）": "共 %d 項 · 已選 %d 項（%@）",
        "已默认勾选可重建缓存，可自行调整。": "已預設勾選可重建的快取，可自行調整。",
        "暂无可推荐的未占用缓存，可逐项审阅后选择。": "暫無可推薦的未佔用快取，可逐項檢視後選取。",
        "清理所选缓存": "清理所選快取",
        "清理已停止": "清理已停止",
        "清理部分完成": "清理部分完成",
        "清理完成": "清理完成",
        "已整理 %@ 缓存": "已整理 %@ 快取",
        "已移入废纸篓 %d 项 · 未处理 %d 项": "已移到垃圾桶 %d 項 · 未處理 %d 項",
        "可从废纸篓恢复；清空废纸篓后才会释放磁盘空间。": "可從垃圾桶還原；清空垃圾桶後才會釋放磁碟空間。",
        "打开废纸篓": "開啟垃圾桶",
        "沙盒缓存": "沙盒快取",
        "缓存清理": "快取清理",
        "微信专清": "微信專清",
        "只整理微信已下载到本机的附件。": "只整理微信已下載到這台 Mac 的附件。",
        "扫描微信附件": "掃描微信附件",
        "添加附件文件夹…": "加入附件資料夾…",
        "取消扫描": "取消掃描",
        "扫描只读取文件信息，附件默认未勾选；不读取聊天内容或数据库。": "掃描只讀取檔案資訊，附件預設未選取；不讀取聊天內容或資料庫。",
        "仅整理已下载附件": "整理已下載附件",
        "扫描常见微信数据目录，或手动添加附件文件夹。不会读取聊天文字、数据库或云端文件。": "掃描常見的微信資料夾，或手動加入附件資料夾。不讀取聊天文字、資料庫或雲端檔案。",
        "请只选择微信附件目录。扫描只读取文件名和文件元数据。": "請只選擇微信附件目錄。掃描只讀取檔名與檔案中繼資料。",
        "选择微信附件文件夹": "選擇微信附件資料夾",
        "添加文件夹": "加入資料夾",
        "扫描位置已添加。": "已加入掃描位置。",
        "这个扫描位置已添加。": "此掃描位置已加入。",
        "移除扫描位置": "移除掃描位置",
        "扫描了 %d 个位置": "掃描了 %d 個位置",
        "手动添加": "手動加入",
        "全部附件": "所有附件",
        "当前筛选": "目前篩選",
        "已选附件": "已選附件",
        "全部类型": "所有類型",
        "全部账号": "所有帳號",
        "全部月份": "所有月份",
        "全部来源": "所有來源",
        "聊天附件": "聊天附件",
        "缓存与缩略图": "快取與縮圖",
        "按文件名或路径筛选": "依檔名或路徑篩選",
        "不限大小": "不限大小",
        "至少 %@": "至少 %@",
        "不限时间": "不限日期",
        "%d 天以前": "%d 天前",
        "选择筛选结果": "選取篩選結果",
        "清空选择": "清除選取",
        "更多筛选": "更多篩選",
        "重置筛选": "重設篩選",
        "将所选微信附件移入废纸篓？": "將所選微信附件移到垃圾桶？",
        "所选附件移入废纸篓后，可能无法在微信中再次打开。聊天数据库不会被修改。": "附件移到垃圾桶後，微信可能無法再次開啟。聊天資料庫不會變更。",
        "请先退出微信再清理": "請先結束微信再清理",
        "微信正在运行，请先退出微信后再清理附件。": "微信正在執行，請先結束微信再清理附件。",
        "请先退出微信": "請先結束微信",
        "请先完全退出微信，再扫描已下载附件。": "請先完全結束微信，再掃描已下載的附件。",
        "请先完全退出微信，再扫描附件。微信运行时不能扫描。": "請先完全結束微信，再掃描附件。微信執行時無法掃描。",
        "需要完全磁盘访问": "需要完整磁碟存取權限",
        "macOS 仍拒绝 Leaf 读取微信附件目录。若“完全磁盘访问”中 Leaf 已开启，请选中旧 Leaf 条目点“−”移除，再点“+”添加当前的 /Applications/Leaf.app 并开启。然后完全退出并重新打开 Leaf，再重新扫描。": "macOS 仍拒絕 Leaf 讀取微信附件資料夾。若「完整磁碟存取」中 Leaf 已開啟，請選取舊的 Leaf 項目並按「−」移除，再按「+」加入目前的 /Applications/Leaf.app 並啟用。接著完全結束並重新開啟 Leaf，再重新掃描。",
        "打开完全磁盘访问设置": "開啟完整磁碟存取設定",
        "好": "好",
        "没有发现微信附件": "沒有找到微信附件",
        "可添加实际附件目录，或检查微信是否已下载文件。": "可加入實際附件目錄，或確認微信是否已下載檔案。",
        "没有匹配的附件": "沒有符合條件的附件",
        "更改筛选条件后再查看。": "變更篩選條件後再查看。",
        "有 %d 个位置未能读取": "有 %d 個位置無法讀取",
        "另有 %d 个位置未能读取": "另有 %d 個位置無法讀取",
        "已检查 %d 项，发现 %d 个附件（%@）": "已檢查 %d 項，找到 %d 個附件（%@）",
        "已检查 %d 项，发现 %d 个附件": "已檢查 %d 項，找到 %d 個附件",
        "扫描达到安全上限，可添加更具体的附件目录后继续。": "掃描已達安全上限，可加入更明確的附件目錄繼續。",
        "扫描已取消，原有结果仍保留。": "已取消掃描，保留原有結果。",
        "正在停止扫描…": "正在停止掃描…",
        "缓存": "快取",
        "选择 %@": "選取 %@",
        "已移入废纸篓 %d 项（%@）；%d 项未处理，可从废纸篓恢复。": "已將 %d 項（%@）移到垃圾桶；%d 項未處理，可從垃圾桶還原。",
        "所选附件已变化或无法访问，请重新扫描后再试。": "所選附件已變更或無法存取，請重新掃描後再試。",
        "微信附件整理": "微信附件整理",
        "移入废纸篓 %d 个已下载附件": "將 %d 個已下載附件移到垃圾桶",
        "图片": "圖片", "视频": "影片", "音频": "音訊", "文档": "文件", "压缩包": "壓縮檔", "其他附件": "其他附件",
        "设置常亮与屏幕清洁工具。": "設定常亮與螢幕清潔工具。",
        "显示与屏幕工具": "顯示與螢幕工具",
        "管理外接显示器分辨率，并检查屏幕与保持任务运行。": "管理外接顯示器解析度，並檢查螢幕與保持任務執行。",
        "屏幕工具": "螢幕工具",
        "屏幕常亮、合盖任务保持、坏点刷新与颜色检查": "螢幕常亮、合蓋任務保持、壞點刷新與顏色檢查",
        "屏幕常亮": "螢幕常亮",
        "返回扫描入口": "返回掃描入口",
        "返回位置选择": "返回位置選擇",
        "保持到": "保持到",
        "保持常亮中，直到手动停止": "保持常亮中，直到手動停止",
        "临时阻止显示器与系统进入睡眠。": "暫時阻止顯示器與系統進入睡眠。",
        "开启常亮": "開啟常亮",
        "调整时长": "調整時長",
        "一直保持": "一直保持",
        "停止常亮": "停止常亮",
        "坏点刷新": "壞點刷新",
        "屏幕刷新": "螢幕刷新",
        "缓慢循环纯色，尝试唤醒卡住的像素；无法修复物理坏点。": "緩慢循環純色，嘗試喚醒卡住的像素；無法修復實體壞點。",
        "缓慢循环纯色，尝试唤醒卡住的像素": "緩慢循環純色，嘗試喚醒卡住的像素",
        "开始刷新": "開始刷新",
        "停止刷新": "停止刷新",
        "屏幕检查": "螢幕檢查",
        "逐屏显示纯色，检查坏点、色斑和亮度不均。": "逐個顯示器顯示純色，檢查壞點、色斑與亮度不均。",
        "开始检查": "開始檢查",
        "退出检查": "退出檢查",
        "屏幕颜色检查": "螢幕顏色檢查",
        "点击屏幕或使用左右方向键切换颜色": "點擊螢幕或使用左右方向鍵切換顏色",
        "退出 · Esc": "退出 · Esc",
        "白色": "白色", "黑色": "黑色", "红色": "紅色", "绿色": "綠色", "蓝色": "藍色", "灰色": "灰色", "粉色": "粉紅色", "黄色": "黃色",
        "正在运行": "正在執行",
        "合盖常亮": "合蓋常亮",
        "避免合盖锁屏导致 Codex 等 AI 工具停止任务。": "避免合蓋鎖定導致 Codex 等 AI 工具停止任務。",
        "任务常亮已开启，直到手动停止。": "任務常亮已開啟，直到手動停止。",
        "开启合盖常亮": "開啟合蓋常亮",
        "停止合盖常亮": "停止合蓋常亮",
        "屏幕清洁": "螢幕清潔",
        "屏幕已锁定，按 Esc 退出。": "螢幕已鎖定，按 Esc 離開。",
        "暂时锁定屏幕输入，方便擦拭屏幕。": "暫時鎖定螢幕輸入，方便擦拭螢幕。",
        "开始清洁": "開始清潔",
        "退出清洁": "退出清潔",
        "Mac 巡检工坊": "Mac 巡檢工坊", "仅在本机处理": "僅在這台 Mac 上處理", "刷新状态": "重新整理狀態",
        "功能总览": "功能總覽", "缓存、日志与残留": "快取、紀錄與殘留", "会话、缓存与工作目录": "工作階段、快取與工作目錄",
        "更新、卸载与应用残留": "更新、解除安裝與應用程式殘留", "常用系统维护任务": "常用系統維護", "目录占用与大文件": "目錄占用與大型檔案",
        "CPU、内存与进程": "CPU、記憶體與程序", "清理和优化记录": "清理與最佳化紀錄", "界面与扫描偏好": "介面與掃描偏好",
        "叶片索引": "葉片索引", "每片叶子通向一项工具。选择它，开始检查这台 Mac。": "每片葉子通向一項工具。選擇它，開始檢查這台 Mac。",
        "本机运行": "在這台 Mac 上執行", "巡检工作台": "巡檢工作台", "扫描、整理和维护都由你决定。每项操作会先说明范围与影响。": "掃描、整理和維護都由你決定。每項操作會先說明範圍與影響。",
        "只读扫描": "唯讀掃描", "可撤销清理": "可還原的清理", "CPU": "CPU", "磁盘": "磁碟", "内存": "記憶體",
        "实时总体使用率": "即時整體使用率", "活动、连线与压缩页估算": "活動、連線與壓縮記憶體估計", "当前启动卷": "目前的啟動卷宗",
        "清理": "清理", "先审阅缓存，再决定哪些叶片可以移入废纸篓。": "先檢視快取，再決定哪些葉子可以移到垃圾桶。",
        "%d 项 · %@": "%d 項 · %@", "正在读取…": "正在讀取…", "扫描常用缓存": "掃描常用快取",
        "扫描用户缓存、开发工具缓存和用户日志；不扫描系统目录": "掃描使用者快取、開發工具快取和使用者紀錄；不掃描系統目錄。",
        "正在计算叶片大小…": "正在計算葉子大小…", "扫描后按类别检查": "掃描後按類別檢查",
        "扫描只读取文件信息。项目不会自动勾选；推荐项仅包含可重新生成的开发缓存。": "掃描只讀取檔案資訊。項目不會自動勾選；建議項目只包含可重新產生的開發快取。",
        "没有发现缓存项目": "沒有發現快取項目", "所选扫描范围当前没有可显示的内容。": "所選掃描範圍目前沒有可顯示的內容。",
        "已选 %d 项": "已選 %d 項", "约 %@": "約 %@", "全选": "全選", "全不选": "全不選",
        "推荐：30 天未修改": "建議：30 天未修改", "整理叶片": "移到垃圾桶", "将所选缓存移入废纸篓？": "將所選快取移到垃圾桶？",
        "移入废纸篓": "移到垃圾桶", "取消": "取消", "所选项目可从废纸篓恢复。请先关闭可能正在使用这些缓存的应用。": "所選項目可從垃圾桶還原。請先關閉可能正在使用這些快取的應用程式。",
        "选择分类": "選擇分類", "点开查看每片叶子的来源与大小": "展開查看每片葉子的來源與大小", "修改于 %@": "修改於 %@",
        "文件正在使用，暂不清理": "檔案正在使用，暫不清理",
        "对应应用正在运行，暂不清理": "對應應用程式正在執行，暫不清理", "取消选择": "取消選擇", "选择": "選擇",
        "正在整理叶片": "正在整理葉子", "所选项目正移入废纸篓；完成后可从那里恢复。": "所選項目正在移到垃圾桶；完成後可從那裡還原。",
        "AI 工具维护": "AI 工具維護", "收拢缓存叶片，\n保留正在生长的会话。": "收攏快取葉子，\n保留正在使用的工作階段。",
        "检查已识别的缓存与旧会话，文件内容不会被读取。": "檢視已識別的快取與舊工作階段，不會讀取檔案內容。", "已识别数据": "已識別資料",
        "只枚举已知的 AI 会话、worktree 与应用缓存目录；不读取对话内容。会话与工作目录始终保留。": "只列出已知的 AI 工作階段、worktree 與應用程式快取目錄；不讀取對話內容。工作階段與工作目錄一律保留。",
        "扫描 AI 工具数据": "掃描 AI 工具資料", "会话与 worktree 只读，不会提供删除操作": "工作階段與 worktree 唯讀，不提供刪除。",
        "整理所选缓存": "整理所選快取", "%d 项": "%d 項",
        "扫描已识别的 AI 工具": "掃描已識別的 AI 工具", "只读取已知目录名、项目数量与文件大小，不会打开对话内容。": "只讀取已知目錄名稱、項目數量與檔案大小，不會開啟對話內容。",
        "应用数据": "應用程式資料", "包含会话、设置或数据库，仅供查看。": "包含工作階段、設定或資料庫，僅供檢視。",
        "没有发现已识别的数据": "沒有發現已識別的資料", "当前用户目录中没有匹配项。": "目前的使用者目錄中沒有相符項目。",
        "将所选 AI 缓存移入废纸篓？": "將所選 AI 快取移到垃圾桶？", "会话、worktree 和可视化数据始终保留；只处理明确标记为缓存的项目。": "工作階段、worktree 和視覺化資料一律保留；只處理明確標成快取的項目。",
        "应用管理": "應用程式管理", "把应用叶片归拢好，\n卸载时看清每一处残留。": "把應用程式葉子歸攏好，\n解除安裝時看清每一處殘留。",
        "应用包与相关用户数据分开审阅。Homebrew 更新可先检查，再逐项运行。": "應用程式套件與相關使用者資料分開檢視。可先檢查 Homebrew 更新，再逐項執行。",
        "读取已安装应用": "讀取已安裝的應用程式", "正在检查…": "正在檢查…", "检查 Homebrew 更新": "檢查 Homebrew 更新", "%d 个应用": "%d 個應用程式",
        "可更新应用": "可更新的應用程式", "只运行经 Homebrew 管理的 cask": "只執行由 Homebrew 管理的 cask", "正在更新…": "正在更新…", "更新": "更新",
        "先读取应用列表": "先讀取應用程式清單", "只枚举 /Applications 与个人 Applications 目录，不会改动应用。": "只列出 /Applications 與個人 Applications 目錄，不會改動應用程式。",
        "搜索应用名称或 Bundle ID": "搜尋應用程式名稱或 Bundle ID", "版本未知": "版本未知", "整理残留": "檢視殘留", "卸载": "解除安裝",
        "将应用移入废纸篓？": "將應用程式移到垃圾桶？", "%@ 的应用包会移入废纸篓。相关数据需要单独检查。": "%@ 的應用程式套件會移到垃圾桶。相關資料需要另外檢查。",
        "%@ 的相关叶片": "%@ 的相關葉子", "检查应用支持、缓存和偏好文件": "檢查應用程式支援、快取和偏好設定",
        "正在读取常见用户数据位置…": "正在讀取常見的使用者資料位置…", "容器和支持文件可能包含用户文稿，请逐项核对。": "容器和支援檔案可能包含使用者文件，請逐項核對。",
        "整理所选叶片": "整理所選葉子", "将所选应用数据移入废纸篓？": "將所選應用程式資料移到垃圾桶？",
        "系统优化": "系統最佳化", "让小小的调整，\n慢慢长成稳定。": "小小的調整，\n慢慢長成穩定。",
        "可用任务会先检查条件和权限。每项结果都会写进本机活动记录。": "可用工作會先檢查條件和權限。每項結果都會寫進這台 Mac 的活動紀錄。",
        "可执行维护": "可執行的維護", "目前接入的任务可以直接运行": "目前已接入的工作可以直接執行", "刷新快速预览缓存": "重新整理快速預覽快取",
        "调用 macOS Quick Look 刷新命令，不删除个人文件。": "呼叫 macOS Quick Look 重新整理指令，不刪除個人檔案。", "正在生长…": "正在進行…", "运行": "執行",
        "待接入的维护项": "尚未接入的維護項目", "需要系统授权与逐项验证": "需要系統授權並逐項驗證",
        "系统数据库维护": "系統資料庫維護", "通知、邮件与 Spotlight 索引": "通知、郵件與 Spotlight 索引", "登录项整理": "登入項目整理",
        "检查已卸载应用留下的后台启动项": "檢查已解除安裝的應用程式留下的背景啟動項目", "网络与搜索修复": "網路與搜尋修復",
        "诊断 DNS、网络服务与搜索索引": "診斷 DNS、網路服務與搜尋索引", "待接入": "尚未接入",
        "种子萌芽示意图": "種子萌芽示意",
        "磁盘空间": "磁碟空間", "空间越大，叶片越大。": "空間越大，葉子越大。", "选择一个文件夹开始只读分析。结果里的叶片面积按每个目录或文件的大小分配。": "選擇一個檔案夾開始唯讀分析。葉子面積按每個目錄或檔案的大小分配。",
        "选择文件夹": "選擇檔案夾", "无法读取此文件夹": "無法讀取此檔案夾", "正在计算叶片面积…": "正在計算葉子面積…", "从一个文件夹开始": "從一個檔案夾開始",
        "只分析你选择的目录，点击目录叶片可以继续深入。": "只分析你選擇的目錄，點選目錄葉子可以繼續深入。", "所选文件夹": "所選檔案夾",
        "%d 片叶子": "%d 片葉子", "按空间从大到小": "按空間由大到小", "总计 %@": "總計 %@", "在访达中显示 %@": "在 Finder 中顯示 %@",
        "文件夹": "檔案夾", "文件": "檔案", "已用": "已使用", "磁盘已用 %@，总容量 %@": "磁碟已使用 %@，總容量 %@",
        "设备状态": "裝置狀態", "一圈一圈，记录运行状态。": "一圈一圈，記錄執行狀態。", "设备年轮以实时 CPU 活动呈现。电池功率、温度、风扇与外接设备单独采样。": "裝置年輪以即時 CPU 活動呈現。電池功率、溫度、風扇與外接裝置分開取樣。",
        "实时电量": "即時電量", "输入": "輸入", "系统": "系統", "充入电池": "充入電池",
        "CPU、GPU、SSD 与电池的温度采样": "CPU、GPU、SSD 與電池的溫度取樣",
        "处理器温度": "處理器溫度", "图形处理器温度": "圖形處理器溫度", "存储温度": "儲存溫度",
        "无外接配件": "無外接配件", "以上均为只读采样。风扇控制与交还方式见下方卡片。": "以上皆為唯讀取樣。風扇控制與交還方式見下方卡片。",
        "外设电量": "外接裝置電量", "每 10 分钟刷新": "每 10 分鐘重新整理", "刷新外设电量": "重新整理外接裝置電量",
        "正在读取外设电量…": "正在讀取外接裝置電量…", "未发现可读取电量的外设": "找不到可讀取電量的外接裝置",
        "电量协议待确认": "電量協定尚待確認",
        "未收到电量数据": "尚未收到電量資料",
        "鼠标": "滑鼠", "键盘": "鍵盤",
        "重命名外设": "重新命名外接裝置", "外设名称": "外接裝置名稱", "识别名称：%@": "識別名稱：%@",
        "添加外设图片": "加入外接裝置圖片", "更换外设图片": "更換外接裝置圖片", "选择外设图片": "選擇外接裝置圖片", "外设图片": "外接裝置圖片", "产品图片": "產品圖片",
        "请输入 1–40 个字符的名称。": "請輸入 1–40 個字元的名稱。", "恢复默认": "回復預設",
        "支持系统上报电量、Logitech HID++、ATK / VXE、Endgame Gear、VAXEE、Nordic 和 DARKRIM 设备。": "支援系統回報電量、Logitech HID++、ATK / VXE、Endgame Gear、VAXEE、Nordic 和 DARKRIM 裝置。",
        "放电中": "放電中", "充电中": "充電中", "充电异常": "充電異常",
        "过去一年的运行记录": "過去一年的執行紀錄", "运行记录": "執行紀錄",
        "每一格是一天；颜色越深，当天的清理与维护动作越多。": "每一格是一天；顏色越深，當天的清理與維護動作越多。",
        "每天": "每天", "每周": "每週", "共 %d 次操作 · %d 天有记录": "共 %d 次操作 · %d 天有紀錄",
        "%@，每一格是一天。": "%@，每一格是一天。",
        "%@，每一列是一周。": "%@，每一列是一週。",
        "%@，颜色表示截至当天的累计。": "%@，顏色表示截至當天的累計。",
        "%@ · 当周 %d 次": "%@ · 當週 %d 次", "%@ · 累计 %d 次": "%@ · 累計 %d 次",
        "共 %d 次": "共 %d 次", "%d 天有记录": "%d 天有紀錄",
        "少": "少", "多": "多", "%@ · %d 次操作": "%@ · %d 次操作",
        "还没有活动记录。完成一次清理或优化，这一格就会亮起。": "還沒有活動紀錄。完成一次清理或最佳化，這一格就會亮起。",
        "活动热力图，暂无记录": "活動熱力圖，暫無紀錄",
        "活动热力图，共 %d 次操作，%d 天有记录": "活動熱力圖，共 %d 次操作，%d 天有紀錄",
        "电池电量": "電池電量", "充电暂停": "充電暫停", "暂停充电": "暫停充電",
        "由适配器继续为系统供电，电池不再充入。": "由轉接器繼續為系統供電，電池不再充入。",
        "未检测到电池。": "未偵測到電池。",
        "接入电源适配器后才能暂停充电。": "接上電源轉接器後才能暫停充電。",
        "电池已充满，没有可暂停的充电。": "電池已充滿，沒有可暫停的充電。",
        "暂停后由适配器继续为系统供电。": "暫停後由轉接器繼續為系統供電。",
        "暂停充电需要特权充电控制模块。Leaf 目前只显示充电状态，不写入硬件。": "暫停充電需要特權充電控制模組。Leaf 目前只顯示充電狀態，不寫入硬體。",
        "打开系统电池设置": "開啟系統電池設定", "返回概览": "返回概覽",
        "充电与功率": "充電與功率", "查看充电与功率设置": "開啟充電與功率設定",
        "充电头档案": "充電頭檔案", "本次接电": "本次接電", "累计输入": "累計輸入", "平均功率": "平均功率",
        "刚刚接入": "剛剛接入", "%d 分钟": "%d 分鐘", "%d 小时 %d 分": "%d 小時 %d 分",
        "%d W USB-C 电源适配器": "%d W USB-C 電源轉接器", "未知 USB-C 电源适配器": "未知 USB-C 電源轉接器",
        "未连接电源适配器。接上后这里会显示识别到的充电头。": "未連接電源轉接器。接上後這裡會顯示辨識到的充電頭。",
        "识别信息来自系统电源协商结果；第三方充电头通常只上报厂商与产品编号，可手动命名并配图。": "辨識資訊來自系統電源協商結果；第三方充電頭通常只回報廠商與產品編號，可手動命名並設定圖片。",
        "编辑充电头名称与图片": "編輯充電頭名稱與圖片", "编辑充电头": "編輯充電頭",
        "显示名称": "顯示名稱", "例如 桌面 100 W 充电头": "例如 桌面 100 W 充電頭", "型号": "型號",
        "例如 A2518": "例如 A2518", "协议": "協定", "例如 PD · PPS": "例如 PD · PPS",
        "选择图片": "選擇圖片", "清除图片": "清除圖片", "恢复自动识别": "恢復自動辨識", "保存": "儲存",
        "无法读取这张图片。": "無法讀取這張圖片。", "已清除自定义图片。": "已清除自訂圖片。",
        "名称、型号与图片只保存在本机，用于这台 Mac 上识别这个充电头。": "名稱、型號與圖片只保存在這台 Mac，用來辨識這個充電頭。",
        "功率分配": "功率分配",
        "按 CPU 负载估算分流": "依 CPU 負載估算分流",
        "暂无功率流动": "暫無功率流動",
        "功率分配：输入 %@，系统 %@，充入电池 %@": "功率分配：輸入 %@，系統 %@，充入電池 %@",
        "电池，电量 %@，健康 %@，循环 %@": "電池，電量 %@，健康 %@，循環 %@",
        "正在充电": "正在充電", "正在放电": "正在放電", "已充满": "已充滿", "已接电源，未充电": "已接電源，未充電",
        "外接电源下放电": "外接電源下放電", "未检测到电池": "未偵測到電池",
        "电池健康": "電池健康", "循环次数": "循環次數", "电池温度": "電池溫度",
        "约 %d 小时 %d 分钟": "約 %d 小時 %d 分鐘", "约 %d 分钟": "約 %d 分鐘",
        "菜单栏电池": "選單列電池", "电量": "電量", "功率": "功率", "电量与功率": "電量與功率",
        "在菜单栏图标旁显示电量、功率，或两者。": "在選單列圖示旁顯示電量、功率，或兩者。",
        "电压": "電壓",
        "总体使用率": "整體使用率", "共 %@": "共 %@", "网络 ↓": "網路 ↓", "上传 %@/s": "上傳 %@/s", "硬件传感器": "硬體感測器", "温度、风扇、GPU 与外接配件电量": "溫度、風扇、GPU 與外接配件電量",
        "每 4 秒刷新": "每 4 秒重新整理", "CPU 温度": "CPU 溫度", "GPU 温度": "GPU 溫度", "SSD 温度": "SSD 溫度", "风扇转速": "風扇轉速", "外接电量": "外接電量",
        "CPU 与 GPU": "CPU 與 GPU", "CPU 负载 %@": "CPU 負載 %@", "GPU 负载 %@": "GPU 負載 %@",
        "CPU 温度 %.0f°C": "CPU 溫度 %.0f°C", "GPU 温度 %.0f°C": "GPU 溫度 %.0f°C",
        "未公开": "未提供", "未检测到": "未偵測到", "温度与外接电量只读。风扇转速由下方档位直接写入。": "溫度與外接電量只讀。風扇轉速由下方檔位直接寫入。",
        "活动进程": "活動程序", "%d 个进程": "%d 個程序", "名称": "名稱", "PID": "PID", "状态": "狀態",
        "显示器": "顯示器", "当前显示器": "目前顯示器", "%d 个显示器": "%d 個顯示器", "外接显示器 %d": "外接顯示器 %d", "共 %d 个模式": "共 %d 個模式", "再显示 %d 个模式": "再顯示 %d 個模式", "收起模式": "收起模式", "展开或收起可用显示模式": "展開或收起可用顯示模式", "没有检测到可读取的显示器。": "找不到可讀取的顯示器。", "macOS 暂时没有提供可切换的显示模式。": "macOS 暫時沒有提供可切換的顯示模式。", "macOS 无法切换到此显示模式。": "macOS 無法切換到此顯示模式。",
        "已启用 HiDPI。": "已啟用 HiDPI。", "已关闭 HiDPI。": "已關閉 HiDPI。", "显示模式已切换。": "顯示模式已切換。",
        "清晰度与空间，由你选择。": "清晰度與空間，由你選擇。", "读取 macOS 提供的显示器分辨率与 HiDPI 模式；切换前会再次确认。": "讀取 macOS 提供的顯示器解析度與 HiDPI 模式；切換前會再次確認。", "管理 macOS 提供的外接显示器分辨率与 HiDPI 模式；切换前会再次确认。": "管理 macOS 提供的外接顯示器解析度與 HiDPI 模式；切換前會再次確認。", "刷新显示器": "重新整理顯示器", "没有可用的显示器": "沒有可用的顯示器", "连接显示器后，Leaf 会读取 macOS 提供的可用模式。": "連接顯示器後，Leaf 會讀取 macOS 提供的可用模式。", "连接外接显示器": "連接外接顯示器", "分辨率与 HiDPI 管理仅针对外接显示器。连接后点击“刷新显示器”读取可用模式。": "解析度與 HiDPI 管理僅適用於外接顯示器。連接後點擊「重新整理顯示器」讀取可用模式。", "正在读取显示器…": "正在讀取顯示器…", "只读取当前模式和可用分辨率。": "只讀取目前模式與可用解析度。", "切换显示模式？": "切換顯示模式？", "切换模式": "切換模式", "屏幕会短暂刷新；如果文字大小不合适，可再选一个模式。": "螢幕會短暫重新整理；若文字大小不合適，可再選一個模式。", "启用 HiDPI？": "啟用 HiDPI？", "关闭 HiDPI？": "關閉 HiDPI？", "确认切换": "確認切換", "HiDPI 切换会改变当前显示模式，屏幕可能短暂闪烁。": "HiDPI 切換會改變目前顯示模式，螢幕可能短暫閃爍。",
        "当前分辨率没有成对的 HiDPI / LoDPI 模式，请选择其他分辨率。": "目前解析度沒有成對的 HiDPI / LoDPI 模式，請選擇其他解析度。", "主显示器": "主顯示器", "设为主显示器": "設為主顯示器", "已切换主显示器。": "已切換主顯示器。", "macOS 无法切换主显示器。": "macOS 無法切換主顯示器。", "退出 Leaf": "結束 Leaf", "仅菜单栏运行": "僅選單列執行", "隐藏 Dock 图标和主窗口；可从菜单栏面板打开主窗口。": "隱藏 Dock 圖示和主視窗；可從選單列面板開啟主視窗。", "打开主窗口": "開啟主視窗", "内建显示器": "內建顯示器", "外接显示器": "外接顯示器", "未知分辨率": "未知解析度", "在同一分辨率下切换 Retina 与标准渲染。": "在相同解析度下切換 Retina 與標準算繪。", "当前分辨率没有成对的 HiDPI / LoDPI 模式，可在下方选择其他模式。": "目前解析度沒有成對的 HiDPI / LoDPI 模式，可在下方選擇其他模式。", "已启用": "已啟用", "未启用": "未啟用", "关闭 HiDPI": "關閉 HiDPI", "启用 HiDPI": "啟用 HiDPI", "切换当前分辨率的 HiDPI 渲染": "切換目前解析度的 HiDPI 算繪", "需要有 HiDPI 与 LoDPI 两种当前分辨率模式": "目前解析度需要同時提供 HiDPI 與 LoDPI 模式",
        "可用显示模式": "可用顯示模式", "模式由 macOS 提供；同一尺寸仅显示一个推荐刷新率。": "模式由 macOS 提供；同一尺寸只顯示一個建議更新率。", "模式范围": "模式範圍", "所有模式": "所有模式", "没有读取到模式": "沒有讀取到模式", "macOS 没有公开可切换的显示模式；你仍可在系统设置中调整显示器。": "macOS 沒有提供可切換的顯示模式；你仍可在系統設定中調整顯示器。", "没有 HiDPI 模式": "沒有 HiDPI 模式", "此显示器当前没有公开 HiDPI 分辨率。": "此顯示器目前沒有提供 HiDPI 解析度。", "当前": "目前", "原生": "原生", "Retina 渲染": "Retina 算繪", "标准渲染": "標準算繪", "重新读取": "重新讀取",
        "设备年轮状态图": "裝置年輪狀態圖", "风扇控制": "風扇控制",
        "交给系统": "交給系統", "轻声": "輕聲", "均衡": "均衡", "强劲": "強勁",
        "自定义": "自訂", "触发温度": "觸發溫度", "目标转速": "目標轉速",
        "应用修改": "套用修改", "启用规则": "啟用規則", "定时关闭分钟数": "定時關閉分鐘數",
        "设置触发温度与目标转速，降温后自动交还系统。": "設定觸發溫度與目標轉速，降溫後自動交還系統。",
        "自定义温度或转速无效，请检查输入。": "自訂溫度或轉速無效，請檢查輸入。",
        "未能确认风扇已交还系统，请重试交给系统。": "未能確認風扇已交還系統，請重試交給系統。",
        "设置温度与转速后，点击启用规则。": "設定溫度與轉速後，點擊啟用規則。",
        "正在启用温度规则…": "正在啟用溫度規則…",
        "当前 %@ · 等待达到触发温度": "目前 %@ · 等待達到觸發溫度",
        "当前 %@ · 已触发 %@ RPM": "目前 %@ · 已觸發 %@ RPM",
        "高温保护 · 已交还系统散热": "高溫保護 · 已交還系統散熱",
        "温度读取不可用 · 已交还系统": "溫度讀取不可用 · 已交還系統",
        "温度规则未能启用，请重试。": "溫度規則未能啟用，請重試。",
        "请输入 35–90°C 的温度和 1–16383 RPM 的转速。": "請輸入 35–90°C 的溫度與 1–16383 RPM 的轉速。",
        "使用 CPU / GPU 较高温度；降温 3°C 后交还系统，95°C 起由系统接管散热。": "使用 CPU / GPU 較高溫度；降溫 3°C 後交還系統，95°C 起由系統接管散熱。",
        "风扇 %d：%d–%d RPM": "風扇 %d：%d–%d RPM",
        "目标转速会分别限制在每个风扇上报的范围内。到时或退出时交还系统。": "目標轉速會分別限制在每個風扇回報的範圍內。到時或結束時交還系統。",
        "填 0 表示持续监控温度，直到交给系统或退出 Leaf。": "填 0 表示持續監控溫度，直到交給系統或結束 Leaf。",
        "15 分钟": "15 分鐘", "30 分钟": "30 分鐘", "1 小时": "1 小時", "不自动恢复": "不自動恢復",
        "倒计时交还": "倒計時交還", "剩余": "剩餘",
        "已取消授权，风扇仍由系统管理。": "已取消授權，風扇仍由系統管理。",
        "到时或退出时交还系统。": "到時或結束時交還系統。",
        "按每个风扇的最高转速取比例，并限制在它报告的最低与最高转速之间。退出时交还系统。": "按每個風扇的最高轉速取比例，並限制在它回報的最低與最高轉速之間。結束時交還系統。",
        "无法连接风扇控制器。": "無法連接風扇控制器。",
        "没有读到可控制的风扇。": "沒有讀到可控制的風扇。",
        "这台 Mac 没有风扇模式键，无法手动调速。": "這台 Mac 沒有風扇模式鍵，無法手動調速。",
        "解锁风扇超时，已交还系统管理。": "解鎖風扇逾時，已交還系統管理。",
        "转速写入失败，已交还系统管理。": "轉速寫入失敗，已交還系統管理。",
        "运行从容": "運行從容", "有些忙碌": "有些忙碌", "负荷偏高": "負荷偏高",
        "开机 %d 天": "開機 %d 天", "开机 %d 小时": "開機 %d 小時", "%d 核": "%d 核",
        "可用空间": "可用空間", "已用 %@": "已使用 %@", "上传": "上傳", "高占用进程": "高占用程序",
        "活动记录": "活動紀錄", "像代码提交一样，回看每次整理和优化。记录保存在本机。": "像程式碼提交一樣，回看每次整理和最佳化。紀錄保存在這台 Mac。",
        "%d 次": "%d 次", "%@ 已移入废纸篓": "%@ 已移到垃圾桶", "系统维护操作记录": "系統維護操作紀錄", "%d 条": "%d 筆", "最多保留最近 500 条": "最多保留最近 500 筆",
        "还没有活动记录": "還沒有活動紀錄", "完成清理或优化后，操作摘要会出现在这条时间线上。": "完成清理或最佳化後，操作摘要會出現在這條時間線上。", "已完成": "已完成", "需检查": "需檢查",
        "设置": "設定", "选择界面语言与偏好。后续可以在同一语言表中添加更多语言。": "選擇介面語言與偏好。之後可以在同一份語言表加入更多語言。",
        "应用语言": "應用程式語言", "跟随系统，或选择简体中文、繁體中文、English": "跟隨系統，或選擇简体中文、繁體中文、English", "跟随系统": "跟隨系統", "外观": "外觀", "应用外观": "應用程式外觀", "林间晨曦": "林間晨曦", "月夜松林": "月夜松林", "绿野仙踪": "綠野仙蹤", "深色时": "深色時", "快捷工具": "快捷工具", "第 %d 列": "第 %d 欄", "颜色检查": "顏色檢查", "当前设备不支持这些显示开关。": "目前裝置不支援這些顯示開關。",
        "显示 AI 清理入口": "顯示 AI 清理入口", "在主导航与叶片索引中显示已支持的 AI 工具维护": "在主導覽與葉片索引中顯示已支援的 AI 工具維護",
        "关于 Leaf": "關於 Leaf", "显示应用名称与版本": "顯示應用程式名稱與版本",
        "关闭": "關閉", "最小化": "最小化", "缩放": "縮放",
        "叶片主题的 Mac 维护工具。": "葉片主題的 Mac 維護工具。",
        "菜单栏显示实时指标": "選單列顯示即時指標", "允许从菜单栏快速查看 CPU、内存、磁盘和网络": "允許從選單列快速查看 CPU、記憶體、磁碟和網路", "状态卡片内容": "狀態卡片內容", "选择在菜单栏面板中显示的信息。": "選擇要在選單列面板顯示的資訊。", "处理器与显卡": "處理器與顯示卡", "网络速度": "網路速度", "在菜单栏面板中以圆环显示外接鼠标与键盘的电量。": "在選單列面板以圓環顯示外接滑鼠與鍵盤的電量。", "状态卡片已隐藏，可在设置中重新选择显示内容。": "狀態卡片已隱藏，可在設定中重新選擇顯示內容。",
        "保护系统路径": "保護系統路徑", "扫描目录不会自动处理系统位置；清理始终需要你确认": "掃描目錄不會自動處理系統位置；清理一律需要你確認",
        "权限状态": "權限狀態", "磁盘访问、辅助功能与硬件 helper 状态会按功能单独检查。": "磁碟存取、輔助使用與硬體 helper 狀態會按功能分別檢查。", "按需申请": "需要時才申請",
        "CPU 使用率": "CPU 使用率", "已用内存": "已用記憶體", "网络下载": "網路下載", "电池": "電池", "清理缓存": "清理快取", "分析磁盘": "分析磁碟",
        "开发工具": "開發工具", "用户日志": "使用者紀錄", "通讯工具": "通訊工具", "系统缓存": "系統快取", "App 缓存与日志": "App 快取與紀錄", "AI 工具": "AI 工具",
        "读取了 %d 个目录；项目默认均未选中。": "讀取了 %d 個目錄；項目預設都未選取。", "没有找到可审阅的缓存项目。": "沒有找到可檢視的快取項目。",
        "扫描未完成：%@": "掃描未完成：%@", "已将 %d 项移入废纸篓，可从废纸篓恢复。": "已將 %d 項移到垃圾桶，可從垃圾桶還原。",
        "已移入废纸篓 %d 项；%d 项失败：%@": "已移到垃圾桶 %d 項；%d 項失敗：%@", "缓存项目已移入废纸篓；操作可从废纸篓恢复。": "快取項目已移到垃圾桶；可從垃圾桶還原。",
        "优化": "最佳化",
        "跟随系统，或从列表中选择语言": "跟隨系統，或從清單中選擇語言",
        "GPU": "GPU", "HiDPI": "HiDPI", "SSD": "SSD",
        "停止手动调速，把风扇交还给 macOS。": "停止手動調速，把風扇交還給 macOS。",
        "分辨率与 HiDPI 模式": "解析度與 HiDPI 模式",
        "分钟": "分鐘",
        "在 Finder 中显示": "在 Finder 中顯示",
        "填 0 表示一直保持当前档位，直到你改回交给系统或退出 Leaf。": "填 0 表示一直保持目前檔位，直到你改回交給系統或結束 Leaf。",
        "失败": "失敗",
        "定时关闭": "定時關閉",
        "已选 %d 项 · %@": "已選 %d 項 · %@",
        "手动调速开始后，经过这些分钟就交还给系统。填 0 表示不自动关闭。": "手動調速開始後，經過這些分鐘就交還給系統。填 0 表示不自動關閉。",
        "扫描本机微信文件目录，列出已下载的附件和缓存。不会读取聊天文字、数据库或云端文件。": "掃描這台 Mac 的微信檔案目錄，列出已下載的附件和快取。不讀取聊天文字、資料庫或雲端檔案。",
        "按每个风扇的最高转速取比例，并限制在它报告的最低与最高转速之间。到时或退出时交还系统。": "按每個風扇的最高轉速取比例，並限制在它回報的最低與最高轉速之間。到時或結束時交還系統。",
        "推荐": "建議",
        "没有发现微信附件。可添加实际附件目录，或检查微信是否已下载文件。": "沒有找到微信附件。可加入實際附件目錄，或確認微信是否已下載檔案。",
        "目标约为最高转速的 50%，在安静和散热之间取中。": "目標約為最高轉速的 50%，在安靜與散熱之間取中。",
        "目标约为最高转速的 80%，散热更强，风扇声音也更大。": "目標約為最高轉速的 80%，散熱更強，風扇聲音也更大。",
        "目标约为这台机器每个风扇最高转速的 35%，声音更小。": "目標約為這台 Mac 每個風扇最高轉速的 35%，聲音更小。",
        "累计总量": "累計總量",
        "请先完全退出微信，再扫描已下载附件。微信运行时不能扫描。": "請先完全結束微信，再掃描已下載的附件。微信執行時無法掃描。",
        "重新检查": "重新檢查",
        "权限蓝点与实时活动（macOS 27.3+）": "權限藍點與即時動態（macOS 27.3+）",
        "菜单栏权限指示器": "選單列權限指示器",
        "隐藏 macOS 27.3+ 菜单栏实时活动指示器与蓝点": "隱藏 macOS 27.3+ 選單列即時動態指示器與藍點",
        "此功能仅适用于 macOS 27.3 及以上版本，用于隐藏系统与软件保护覆盖的实时活动和菜单栏蓝色权限图标。": "此功能僅適用於 macOS 27.3 及以上版本，用於隱藏系統與軟體保護覆蓋的即時動態和選單列藍色權限圖示。",
        "暂未检测到使用系统保护覆盖权限的应用。": "暫未偵測到使用系統保護覆蓋權限的應用程式。",
        "恢复实时活动与菜单栏默认设置？": "回復即時動態與選單列預設設定？",
        "恢复默认设置": "回復預設設定",
        "将关闭两项隐藏开关，并把修改前备份的系统实时活动和控制中心菜单栏设置恢复原样。": "將關閉兩項隱藏開關，並將修改前備份的系統即時動態與控制中心選單列設定回復原樣。",
        "菜单栏指示器：需要「完全磁盘访问」权限": "選單列指示器：需要「完全取用磁碟」權限",
        "菜单栏指示器：未启用隐藏": "選單列指示器：未啟用隱藏",
        "菜单栏指示器：仍可见，正在尝试移除…": "選單列指示器：仍可見，正在嘗試移除…",
        "菜单栏指示器：正在应用控制中心设置…": "選單列指示器：正在套用控制中心設定…",
        "菜单栏指示器：规则已应用（授予辅助功能可自动校验）": "選單列指示器：規則已套用（授予輔助使用可自動校驗）",
        "菜单栏指示器：已隐藏": "選單列指示器：已隱藏",
        "实时活动：当前系统不支持此接口": "即時動態：目前系統不支援此介面",
        "实时活动：暂未检测到高权限应用": "即時動態：暫未偵測到高權限應用程式",
        "实时活动：已隐藏全部 %d 个应用": "即時動態：已隱藏全部 %d 個應用程式",
        "实时活动：已隐藏 %d / %d 个应用": "即時動態：已隱藏 %d / %d 個應用程式",
        "隐藏菜单栏的实时活动指示器": "隱藏選單列的即時動態指示器",
        "更新控制中心允许列表以隐藏 AXVisualSupportAgent 图标，无需关闭 SIP，登录与唤醒后自动校验。": "更新控制中心允許列表以隱藏 AXVisualSupportAgent 圖示，無需關閉 SIP，登入與喚醒後自動校驗。",
        "隐藏蓝点": "隱藏藍點",
        "隐藏系统与软件保护覆盖的实时活动提示，并通过系统日志监听自动处理新启动的应用。": "隱藏系統與軟體保護覆蓋的即時動態提示，並透過系統日誌監聽自動處理新啟動的應用程式。",
        "需要先授予「完全磁盘访问」权限，才能读写控制中心允许列表与实时活动配置。": "需要先授予「完全取用磁碟」權限，才能讀寫控制中心允許列表與即時動態設定。",
        "推荐授予「辅助功能」权限，以便自动检测并在图标重新出现时即时移除。": "建議授予「輔助使用」權限，以便自動偵測並在圖示重新出現時即時移除。",
        "请求授权": "請求授權",
        "已隐藏": "已隱藏",
        "显示中": "顯示中",
        "已检测到的高权限应用": "已偵測到的高權限應用程式",
        "立即重新应用": "立即重新套用",
        "需要授予「完全磁盘访问」权限，才能更新系统菜单栏允许列表。": "需要授予「完全取用磁碟」權限，才能更新系統選單列允許列表。",
        "无法恢复菜单栏设置，请检查「完全磁盘访问」权限。": "無法回復選單列設定，請檢查「完全取用磁碟」權限。",
        "已恢复系统的实时活动与菜单栏默认设置。": "已回復系統的即時動態與選單列預設設定。",
        "部分设置未能恢复，请检查「完全磁盘访问」权限后重试。": "部分設定未能回復，請檢查「完全取用磁碟」權限後重試。",
        "无法创建合盖常亮状态文件。": "無法建立闔蓋常亮狀態檔案。",
        "已取消管理员授权。": "已取消管理員授權。",
        "未能开启合盖常亮，请确认管理员授权是否通过。": "未能開啟闔蓋常亮，請確認管理員授權是否通過。",
        "系统休眠仍处于禁用状态，可点击「恢复系统休眠」。": "系統休眠仍處於停用狀態，可點擊「回復系統休眠」。",
        "未能恢复系统休眠设置。": "未能回復系統休眠設定。",
        "真合盖不休眠已开启（点击停止或退出 Leaf 自动恢复休眠）。": "真闔蓋不休眠已開啟（點擊停止或結束 Leaf 自動回復休眠）。",
        "检测到系统休眠当前已被禁用，可一键恢复。": "偵測到系統休眠目前已停用，可一鍵回復。",
        "通过 pmset 禁用合盖休眠，避免合盖导致 Codex 等 AI 工具中断。": "透過 pmset 停用闔蓋休眠，避免闔蓋導致 Codex 等 AI 工具中斷。",
        "恢复系统休眠": "回復系統休眠",
        "EDR 增亮": "EDR 增亮",
        "原生亮度": "原生亮度",
        "DDC 硬件": "DDC 硬體",
        "软件调暗": "軟體調暗",
        "亮度与色彩控制": "亮度與色彩控制",
        "亮度调节、XDR 超高亮度、外接屏 DDC 硬件控制、夜览与画面微调": "亮度調節、XDR 超高亮度、外接螢幕 DDC 硬體控制、夜覽與畫面微調",
        "亮度与外接屏控制": "亮度與外接螢幕控制",
        "亮度与音量控制": "亮度與音量控制",
        "系统音量": "系統音量",
        "静音": "靜音",
        "取消静音": "取消靜音",
        "已静音": "已靜音",
        "显示亮度": "顯示亮度",
        "100% 标准上限": "100% 標準上限",
        "超高亮度（Extra Brightness）": "超高亮度（Extra Brightness）",
        "突破 100% SDR 上限，调用 XDR / HDR 亮度余量；功耗更高。": "突破 100% SDR 上限，呼叫 XDR / HDR 亮度餘量；功耗較高。",
        "显示器音量（DDC）": "顯示器音量（DDC）",
        "输入源切换（DDC）": "輸入源切換（DDC）",
        "正在读取显示器端口…": "正在讀取顯示器連接埠…",
        "扫描显示器支持的端口": "掃描顯示器支援的連接埠",
        "选择输入源": "選擇輸入源",
        "已发送输入源切换指令：%@": "已發送輸入源切換指令：%@",
        "显示器未响应输入源切换指令。": "顯示器未回應輸入源切換指令。",
        "色彩与显示开关": "色彩與顯示開關",
        "系统夜览、原彩、深色模式与单屏色彩调节": "系統夜覽、原彩、深色模式與單螢幕色彩調節",
        "夜览": "夜覽",
        "原彩": "原彩",
        "深色模式": "深色模式",
        "隐藏刘海区域": "隱藏瀏海區域",
        "已隐藏刘海": "已隱藏瀏海",
        "高动态范围（HDR）": "高動態範圍（HDR）",
        "色彩模式": "色彩模式",
        "全范围": "全範圍",
        "有限范围": "有限範圍",
        "对比度": "對比度",
        "伽马（Gamma）": "伽瑪（Gamma）",
        "增益": "增益",
        "色温（冷 ↔ 暖）": "色溫（冷 ↔ 暖）",
        "反转颜色": "反轉顏色",
        "重置画面": "重設畫面",
        "画面微调（Gamma / 对比度 / 色温）": "畫面微調（Gamma / 對比度 / 色溫）",
        "已调整": "已調整",
        "状态栏模块": "狀態欄模組",
        "选择在菜单栏显示的监控数据。每个模块是独立的状态栏项，点击任意一项都会打开 Leaf 面板。": "選擇在選單列顯示的監控資料。每個模組是獨立的選單列項目，點選任一項目都會開啟 Leaf 面板。",
        "使用率": "使用率",
        "温度": "溫度",
        "SoC 功耗": "SoC 功耗",
        "整机功耗": "整機功耗",
        "下载": "下載",
        "点击打开 Leaf": "點選開啟 Leaf",
        "传感器": "感測器",
        "网络": "網路",
        "选择合并到同一个状态栏图标里显示的监控数据；勾选越多，图标越紧凑地横向展开，点击图标打开 Leaf 面板。": "選擇合併到同一個狀態欄圖示裡顯示的監控資料；勾選越多，圖示越緊湊地橫向展開，點選圖示開啟 Leaf 面板。",
        "选择合并到同一个状态栏图标里显示的监控数据；多个分类各占一组，自动排成最多两行，点击图标打开 Leaf 面板。": "選擇合併到同一個狀態欄圖示裡顯示的監控資料；多個分類各自成組，自動排成最多兩行，點選圖示開啟 Leaf 面板。",
        "未选择指标": "未選擇指標",
        "下载速度": "下載速度",
        "上传速度": "上傳速度",
        "监控图标样式": "監控圖示樣式",
        "列分隔": "欄分隔",
        "点击编辑标签": "點選編輯標籤",
        "完成": "完成",
        "该分类已全部放入网格": "此分類已全部放入網格",
        "1 分钟负载": "1 分鐘負載",
        "5 分钟负载": "5 分鐘負載",
        "15 分钟负载": "15 分鐘負載",
        "CPU 最高进程": "CPU 最高程序",
        "HiDPI 状态": "HiDPI 狀態",
        "交换空间": "交換空間",
        "充电头输入": "充電頭輸入",
        "充电头额定": "充電頭額定",
        "充电状态": "充電狀態",
        "内存总量": "記憶體總量",
        "内存最高进程": "記憶體最高程序",
        "分辨率": "解析度",
        "剩余时间": "剩餘時間",
        "压缩内存": "壓縮記憶體",
        "可用内存": "可用記憶體",
        "外设": "外接裝置",
        "已接电源": "已接電源",
        "已用空间": "已用空間",
        "无电池": "無電池",
        "显示": "顯示",
        "状态栏网格": "狀態欄網格",
        "电池功率": "電池功率",
        "磁盘写入": "磁碟寫入",
        "磁盘读取": "磁碟讀取",
        "系统负载功耗": "系統負載功耗",
        "累计上传": "累計上傳",
        "累计下载": "累計下載",
        "缓存内存": "快取記憶體",
        "运行时间": "執行時間",
        "进程数": "程序數",
        "音量": "音量",
        "风扇 1 转速": "風扇 1 轉速",
        "风扇 2 转速": "風扇 2 轉速",
        "删除列": "刪除欄",
        "状态栏图标按两行对齐网格显示；标签、数值都是独立格子，可在下方网格中拖动组合。": "狀態欄圖示以兩行對齊網格顯示；標籤、數值都是獨立格子，可在下方網格中拖動組合。",
        "拖动格子左侧的把手放到任意位置；从「可添加的数据」拖入空位或已占用的格子。": "拖動格子左側的把手放到任意位置；從「可新增的資料」拖入空位或已占用的格子。",
        "拖放到此": "拖放到此",
        "拖动": "拖動",
        "移除": "移除",
        "可添加的数据": "可新增的資料",
        "添加一列": "新增一列",
        "拖到空位添加标签": "拖到空位新增標籤",
        "选择要拼进同一个状态栏图标的监控数据；每一项都可单独排序、指定行和标签，点击图标打开 Leaf 面板。": "選擇要拼進同一個狀態欄圖示的監控資料；每一項都可單獨排序、指定行和標籤，點選圖示開啟 Leaf 面板。",
        "文字大小": "文字大小",
        "小": "小",
        "中": "中",
        "大": "大",
        "单行排列": "單行排列",
        "分类分隔": "分類分隔",
        "留白": "留白",
        "竖线": "豎線",
        "圆点": "圓點",
        "预览": "預覽",
        "监控分类与顺序": "監控分類與順序",
        "数据项与顺序": "資料項與順序",
        "所有监控数据都可以单独启用、排序并指定所在行；标签可自由编辑。": "所有監控資料都可以單獨啟用、排序並指定所在行；標籤可自由編輯。",
        "标签": "標籤",
        "可选前缀": "可選前綴",
        "上移": "上移",
        "下移": "下移",
        "配置 %@": "設定 %@",
        "位置": "位置",
        "自动": "自動",
        "第一行": "第一行",
        "第二行": "第二行",
        "按住 ⌘ 可拖动菜单栏图标调整它在菜单栏中的位置。": "按住 ⌘ 可拖動選單列圖示調整它在選單列中的位置。",
        "显示 Leaf 叶子图标": "顯示 Leaf 葉子圖標",
        "在监控图标旁显示 Leaf 叶子图标；两者都关闭时仍会保留叶子图标入口。": "在監控圖示旁顯示 Leaf 葉子圖示；兩者都關閉時仍會保留葉子圖示入口。"
    ]
}

@MainActor
func tr(_ source: String) -> String {
    AppLocalization.text(source)
}

private extension L10n {
    static let tables: [String: [Plain: String]] = [
        "zh-Hans": hans,
        "zh-Hant": hant,
        "en": english,
        "de": german,
        "fr": french,
        "ja": japanese,
        "ko": korean
    ]

    static let hans: [Plain: String] = [
        .tagline: "Mac 巡检工坊",
        .localOnly: "仅在本机处理",
        .refreshStatus: "刷新状态",
        .languageMenu: "语言",
        .languageSystem: "跟随系统",
        .languageSimplified: "简体中文",
        .languageTraditional: "繁體中文",
        .languageEnglish: "English",
        .languageGerman: "Deutsch",
        .languageFrench: "Français",
        .languageJapanese: "日本語",
        .languageKorean: "한국어",
        .sectionHome: "首页",
        .sectionClean: "清理",
        .sectionAI: "AI 清理",
        .sectionSoftware: "软件",
        .sectionOptimize: "优化",
        .sectionAnalyze: "分析",
        .sectionDisplay: "显示",
        .sectionStatus: "状态",
        .sectionHistory: "活动记录",
        .sectionSettings: "设置",
        .subtitleHome: "功能总览",
        .subtitleClean: "缓存、日志与残留",
        .subtitleAI: "会话、缓存与工作目录",
        .subtitleSoftware: "更新、卸载与应用残留",
        .subtitleOptimize: "常用系统维护任务",
        .subtitleAnalyze: "目录占用与大文件",
        .subtitleDisplay: "分辨率与 HiDPI 缩放",
        .subtitleStatus: "CPU、内存与进程",
        .subtitleHistory: "清理和优化记录",
        .subtitleSettings: "界面与扫描偏好",
        .activityCleanup: "清理",
        .activityOptimization: "优化",
        .chooseFolderTitle: "选择要分析的文件夹",
        .chooseFolderMessage: "仅扫描你选中的目录，结果会在本机处理。",
        .chooseFolderPrompt: "分析此文件夹",
        .cleanNone: "没有找到可审阅的缓存项目。",
        .cleanFound: "读取了 %d 个目录；项目默认均未选中。",
        .scanFailed: "扫描未完成：%@",
        .aiNone: "没有找到已识别的 AI 工具数据目录。",
        .aiFound: "找到 %d 个位置；会话和工作目录只读，应用缓存可勾选移入废纸篓。",
        .aiTrashTitle: "AI 工具数据移入废纸篓",
        .aiTrashDetailSuccess: "已移入废纸篓，可从废纸篓恢复。",
        .aiTrashDetailPartial: "部分项目移动失败，详细信息请检查访问权限与应用状态。",
        .aiTrashSummary: "已移入废纸篓 %d 项，失败 %d 项。",
        .cacheTrashSummary: "已将 %d 项移入废纸篓，可从废纸篓恢复。",
        .cacheTrashPartial: "已移入废纸篓 %d 项；%d 项失败：%@",
        .cacheTrashTitle: "移入废纸篓",
        .cacheTrashDetail: "缓存项目已移入废纸篓；操作可从废纸篓恢复。",
        .quickLookTitle: "刷新 Quick Look 缓存",
        .quickLookSuccess: "系统命令已完成。%@",
        .quickLookFailure: "任务失败：%@",
        .residueNone: "没有在常见用户数据位置找到同 Bundle ID 的残留。",
        .residueFound: "找到 %d 个候选位置；共享数据和容器需要仔细审阅。",
        .residueTitle: "清理应用残留：%@",
        .residueDetailSuccess: "所选用户数据已移入废纸篓。",
        .residueDetailPartial: "部分残留移动失败，未成功的项目仍保留原处。",
        .uninstallTitle: "卸载应用：%@",
        .uninstallDetail: "应用包已移入废纸篓；相关用户数据需单独审阅。",
        .uninstallMessage: "已将 %@ 移入废纸篓。相关数据仍需单独检查。",
        .uninstallFailedMessage: "无法卸载 %@：%@",
        .uninstallFailedTitle: "卸载应用失败：%@",
        .homebrewMissing: "没有找到 Homebrew。",
        .versionUnknown: "未知",
        .homebrewNone: "Homebrew 未发现可更新的 cask。",
        .homebrewFound: "找到 %d 个 Homebrew cask 更新。",
        .homebrewReadFailed: "无法读取 Homebrew 更新结果：%@",
        .updateTitle: "更新应用：%@",
        .updateFailedTitle: "更新失败：%@",
        .updateDetailSuccess: "Homebrew cask 更新完成。",
        .updateDetailFailure: "Homebrew 未能更新；%@",
        .updateMessageSuccess: "%@ 已更新。",
        .updateMessageFailure: "更新失败：%@",
        .processFallback: "进程 %d",
        .categoryDeveloper: "开发工具",
        .categoryLogs: "用户日志",
        .categoryCommunication: "通讯工具",
        .categorySystemCache: "系统缓存",
        .aiSession: "会话",
        .aiWorktree: "工作目录",
        .aiVisualization: "可视化文件",
        .aiAppCache: "应用缓存",
        .riskSession: "高风险 · 会话与历史",
        .riskWorktree: "高风险 · 可能有未提交改动",
        .riskVisualization: "需审阅 · 本地生成内容",
        .riskClaude: "高风险 · 对话与项目历史",
        .riskAppCache: "缓存 · 应用关闭后可重新生成",
        .sourceAppStore: "Mac App Store",
        .sourceHomebrew: "Homebrew",
        .sourceSparkle: "Sparkle 更新器",
        .sourceUnknown: "来源未确认",
        .residueSupport: "应用支持数据，可能包含用户文件",
        .residueCache: "应用缓存，可重新生成",
        .residuePreferences: "应用偏好设置",
        .residueState: "窗口与会话状态",
        .residueLogs: "应用日志",
        .residueContainer: "沙盒容器，可能包含文稿或共享数据",
        .residueLoginItem: "登录/后台启动项，移除会改变开机行为",
        .displayManagementSubtitle: "管理内建与外接显示器的分辨率，并检查屏幕与保持任务运行。",
        .displayNoDisplay: "没有检测到显示器",
        .displayNoDisplayDetail: "Leaf 会读取当前连接的内建与外接显示器，并显示 macOS 提供的分辨率。",
        .displayResolutionLabel: "分辨率",
        .displayRefreshRate: "刷新率",
        .displayVariableRefresh: "可变",
        .displaySliderHint: "拖动滑块预览分辨率，松开后确认切换。",
        .displaySliderContext: "滑块优先保留当前渲染方式；所有尺寸都来自 macOS。"
    ]
}

private extension L10n {
    static let hant: [Plain: String] = [
        .tagline: "Mac 巡檢工坊",
        .localOnly: "僅在這台 Mac 上處理",
        .refreshStatus: "重新整理狀態",
        .languageMenu: "語言",
        .languageSystem: "跟隨系統",
        .languageSimplified: "简体中文",
        .languageTraditional: "繁體中文",
        .languageEnglish: "English",
        .languageGerman: "Deutsch",
        .languageFrench: "Français",
        .languageJapanese: "日本語",
        .languageKorean: "한국어",
        .sectionHome: "首頁",
        .sectionClean: "清理",
        .sectionAI: "AI 清理",
        .sectionSoftware: "軟體",
        .sectionOptimize: "最佳化",
        .sectionAnalyze: "分析",
        .sectionDisplay: "顯示",
        .sectionStatus: "狀態",
        .sectionHistory: "活動紀錄",
        .sectionSettings: "設定",
        .subtitleHome: "功能總覽",
        .subtitleClean: "快取、紀錄與殘留",
        .subtitleAI: "工作階段、快取與工作目錄",
        .subtitleSoftware: "更新、解除安裝與應用程式殘留",
        .subtitleOptimize: "常用系統維護",
        .subtitleAnalyze: "目錄占用與大型檔案",
        .subtitleDisplay: "解析度與 HiDPI 縮放",
        .subtitleStatus: "CPU、記憶體與程序",
        .subtitleHistory: "清理與最佳化紀錄",
        .subtitleSettings: "介面與掃描偏好",
        .activityCleanup: "清理",
        .activityOptimization: "最佳化",
        .chooseFolderTitle: "選擇要分析的檔案夾",
        .chooseFolderMessage: "只掃描你選取的目錄，結果留在這台 Mac。",
        .chooseFolderPrompt: "分析此檔案夾",
        .cleanNone: "沒有找到可檢視的快取項目。",
        .cleanFound: "讀取了 %d 個目錄；項目預設都未選取。",
        .scanFailed: "掃描未完成：%@",
        .aiNone: "沒有找到已識別的 AI 工具資料目錄。",
        .aiFound: "找到 %d 個位置；工作階段與工作目錄唯讀，應用程式快取可勾選移到垃圾桶。",
        .aiTrashTitle: "將 AI 工具資料移到垃圾桶",
        .aiTrashDetailSuccess: "已移到垃圾桶，可從垃圾桶還原。",
        .aiTrashDetailPartial: "部分項目移動失敗，請檢查存取權限與應用程式狀態。",
        .aiTrashSummary: "已移到垃圾桶 %d 項，失敗 %d 項。",
        .cacheTrashSummary: "已將 %d 項移到垃圾桶，可從垃圾桶還原。",
        .cacheTrashPartial: "已移到垃圾桶 %d 項；%d 項失敗：%@",
        .cacheTrashTitle: "移到垃圾桶",
        .cacheTrashDetail: "快取項目已移到垃圾桶；可從垃圾桶還原。",
        .quickLookTitle: "重新整理 Quick Look 快取",
        .quickLookSuccess: "系統指令已完成。%@",
        .quickLookFailure: "工作失敗：%@",
        .residueNone: "在常見的使用者資料位置找不到相同 Bundle ID 的殘留。",
        .residueFound: "找到 %d 個候選位置；共享資料與容器需要仔細檢視。",
        .residueTitle: "清理應用程式殘留：%@",
        .residueDetailSuccess: "選取的使用者資料已移到垃圾桶。",
        .residueDetailPartial: "部分殘留移動失敗，未成功的項目仍留在原處。",
        .uninstallTitle: "解除安裝：%@",
        .uninstallDetail: "應用程式套件已移到垃圾桶；相關使用者資料需另外檢視。",
        .uninstallMessage: "已將 %@ 移到垃圾桶。相關資料仍需另外檢查。",
        .uninstallFailedMessage: "無法解除安裝 %@：%@",
        .uninstallFailedTitle: "解除安裝失敗：%@",
        .homebrewMissing: "找不到 Homebrew。",
        .versionUnknown: "未知",
        .homebrewNone: "Homebrew 沒有可更新的 cask。",
        .homebrewFound: "找到 %d 個 Homebrew cask 更新。",
        .homebrewReadFailed: "無法讀取 Homebrew 更新結果：%@",
        .updateTitle: "更新應用程式：%@",
        .updateFailedTitle: "更新失敗：%@",
        .updateDetailSuccess: "Homebrew cask 更新完成。",
        .updateDetailFailure: "Homebrew 未能更新；%@",
        .updateMessageSuccess: "%@ 已更新。",
        .updateMessageFailure: "更新失敗：%@",
        .processFallback: "程序 %d",
        .categoryDeveloper: "開發工具",
        .categoryLogs: "使用者紀錄",
        .categoryCommunication: "通訊工具",
        .categorySystemCache: "系統快取",
        .aiSession: "工作階段",
        .aiWorktree: "工作目錄",
        .aiVisualization: "視覺化檔案",
        .aiAppCache: "應用程式快取",
        .riskSession: "高風險 · 工作階段與歷史",
        .riskWorktree: "高風險 · 可能有未提交的變更",
        .riskVisualization: "需檢視 · 本機產生的內容",
        .riskClaude: "高風險 · 對話與專案歷史",
        .riskAppCache: "快取 · 關閉應用程式後可重新產生",
        .sourceAppStore: "Mac App Store",
        .sourceHomebrew: "Homebrew",
        .sourceSparkle: "Sparkle 更新器",
        .sourceUnknown: "來源未確認",
        .residueSupport: "應用程式支援資料，可能包含使用者檔案",
        .residueCache: "應用程式快取，可重新產生",
        .residuePreferences: "應用程式偏好設定",
        .residueState: "視窗與工作階段狀態",
        .residueLogs: "應用程式紀錄",
        .residueContainer: "沙盒容器，可能包含文件或共享資料",
        .residueLoginItem: "登入或背景啟動項目，移除會改變開機行為",
        .displayManagementSubtitle: "管理內建與外接顯示器的解析度，並檢查螢幕與保持任務執行。",
        .displayNoDisplay: "沒有偵測到顯示器",
        .displayNoDisplayDetail: "Leaf 會讀取目前連接的內建與外接顯示器，並顯示 macOS 提供的解析度。",
        .displayResolutionLabel: "解析度",
        .displayRefreshRate: "更新率",
        .displayVariableRefresh: "可變",
        .displaySliderHint: "拖曳滑桿預覽解析度，放開後確認切換。",
        .displaySliderContext: "滑桿會優先保留目前的算繪方式；所有尺寸皆由 macOS 提供。"
    ]

    static let english: [Plain: String] = [
        .tagline: "Mac maintenance workshop",
        .localOnly: "Stays on this Mac",
        .refreshStatus: "Refresh status",
        .languageMenu: "Language",
        .languageSystem: "Follow System",
        .languageSimplified: "简体中文",
        .languageTraditional: "繁體中文",
        .languageEnglish: "English",
        .languageGerman: "Deutsch",
        .languageFrench: "Français",
        .languageJapanese: "日本語",
        .languageKorean: "한국어",
        .sectionHome: "Home",
        .sectionClean: "Clean",
        .sectionAI: "AI Care",
        .sectionSoftware: "Apps",
        .sectionOptimize: "Optimize",
        .sectionAnalyze: "Analyze",
        .sectionDisplay: "Display",
        .sectionStatus: "Status",
        .sectionHistory: "Activity",
        .sectionSettings: "Settings",
        .subtitleHome: "Feature overview",
        .subtitleClean: "Caches, logs, and leftovers",
        .subtitleAI: "Sessions, caches, and worktrees",
        .subtitleSoftware: "Updates, uninstall, and leftovers",
        .subtitleOptimize: "Routine maintenance",
        .subtitleAnalyze: "Folder size and large files",
        .subtitleDisplay: "Resolution and HiDPI scaling",
        .subtitleStatus: "CPU, memory, and processes",
        .subtitleHistory: "Cleanup and optimization log",
        .subtitleSettings: "Interface and scan preferences",
        .activityCleanup: "Cleanup",
        .activityOptimization: "Optimization",
        .chooseFolderTitle: "Choose a folder to analyze",
        .chooseFolderMessage: "Only the folder you select is scanned. Results stay on this Mac.",
        .chooseFolderPrompt: "Analyze This Folder",
        .cleanNone: "No cache items are available to review.",
        .cleanFound: "Read %d folders. Nothing is selected yet.",
        .scanFailed: "Scan did not finish: %@",
        .aiNone: "No recognized AI tool data folders were found.",
        .aiFound: "Found %d locations. Sessions and worktrees are read-only; app caches can be selected and moved to the Trash.",
        .aiTrashTitle: "Move AI tool data to the Trash",
        .aiTrashDetailSuccess: "Moved to the Trash. You can restore them from there.",
        .aiTrashDetailPartial: "Some items could not be moved. Check permissions and whether the app is in use.",
        .aiTrashSummary: "Moved %d items to the Trash. %d failed.",
        .cacheTrashSummary: "Moved %d items to the Trash. You can restore them from there.",
        .cacheTrashPartial: "Moved %d items to the Trash. %d failed: %@",
        .cacheTrashTitle: "Move to Trash",
        .cacheTrashDetail: "Cache items were moved to the Trash and can be restored.",
        .quickLookTitle: "Refresh Quick Look cache",
        .quickLookSuccess: "The system command finished. %@",
        .quickLookFailure: "The task failed: %@",
        .residueNone: "No leftovers with this bundle ID were found in common user-data locations.",
        .residueFound: "Found %d candidate locations. Review shared data and containers carefully.",
        .residueTitle: "Clean leftovers: %@",
        .residueDetailSuccess: "The selected user data was moved to the Trash.",
        .residueDetailPartial: "Some leftovers could not be moved and remain in place.",
        .uninstallTitle: "Uninstall %@",
        .uninstallDetail: "The app bundle was moved to the Trash. Related user data needs a separate review.",
        .uninstallMessage: "Moved %@ to the Trash. Related data still needs a separate check.",
        .uninstallFailedMessage: "Could not uninstall %@: %@",
        .uninstallFailedTitle: "Uninstall failed: %@",
        .homebrewMissing: "Homebrew was not found.",
        .versionUnknown: "Unknown",
        .homebrewNone: "Homebrew found no cask updates.",
        .homebrewFound: "Found %d Homebrew cask updates.",
        .homebrewReadFailed: "Could not read Homebrew update results: %@",
        .updateTitle: "Update %@",
        .updateFailedTitle: "Update failed: %@",
        .updateDetailSuccess: "The Homebrew cask update finished.",
        .updateDetailFailure: "Homebrew could not update; %@",
        .updateMessageSuccess: "%@ was updated.",
        .updateMessageFailure: "Update failed: %@",
        .processFallback: "Process %d",
        .categoryDeveloper: "Developer tools",
        .categoryLogs: "User logs",
        .categoryCommunication: "Communication",
        .categorySystemCache: "System cache",
        .aiSession: "Sessions",
        .aiWorktree: "Worktrees",
        .aiVisualization: "Visualizations",
        .aiAppCache: "App cache",
        .riskSession: "High risk · sessions and history",
        .riskWorktree: "High risk · may contain uncommitted work",
        .riskVisualization: "Review · locally generated files",
        .riskClaude: "High risk · chats and project history",
        .riskAppCache: "Cache · can be recreated after the app quits",
        .sourceAppStore: "Mac App Store",
        .sourceHomebrew: "Homebrew",
        .sourceSparkle: "Sparkle updater",
        .sourceUnknown: "Source not confirmed",
        .residueSupport: "Application Support data, which may include user files",
        .residueCache: "App cache, which can be recreated",
        .residuePreferences: "App preferences",
        .residueState: "Window and session state",
        .residueLogs: "App logs",
        .residueContainer: "Sandbox container, which may include documents or shared data",
        .residueLoginItem: "Login or background item. Removing it changes startup behavior",
        .displayManagementSubtitle: "Manage built-in and external display resolutions, plus screen tools and keep-awake controls.",
        .displayNoDisplay: "No display detected",
        .displayNoDisplayDetail: "Leaf reads connected built-in and external displays and lists the resolutions macOS provides.",
        .displayResolutionLabel: "Resolution",
        .displayRefreshRate: "Refresh rate",
        .displayVariableRefresh: "Variable",
        .displaySliderHint: "Drag to preview a resolution, then release to confirm the change.",
        .displaySliderContext: "The slider prefers the current rendering style. macOS supplies all listed sizes."
    ]
}
