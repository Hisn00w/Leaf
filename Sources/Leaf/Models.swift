import Foundation
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case clean = "清理"
    case ai = "AI 清理"
    case software = "软件"
    case optimize = "优化"
    case analyze = "分析"
    case display = "显示"
    case status = "状态"
    case history = "活动记录"
    case settings = "设置"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .clean: "leaf"
        case .ai: "brain.head.profile"
        case .software: "square.stack.3d.up"
        case .optimize: "wrench.and.screwdriver"
        case .analyze: "chart.treemap"
        case .display: "display"
        case .status: "waveform.path.ecg"
        case .history: "point.3.connected.trianglepath.dotted"
        case .settings: "slider.horizontal.3"
        }
    }

    @MainActor var title: String {
        switch self {
        case .clean: LanguageStore.shared.text(.sectionClean)
        case .ai: LanguageStore.shared.text(.sectionAI)
        case .software: LanguageStore.shared.text(.sectionSoftware)
        case .optimize: LanguageStore.shared.text(.sectionOptimize)
        case .analyze: LanguageStore.shared.text(.sectionAnalyze)
        case .display: LanguageStore.shared.text(.sectionDisplay)
        case .status: LanguageStore.shared.text(.sectionStatus)
        case .history: LanguageStore.shared.text(.sectionHistory)
        case .settings: LanguageStore.shared.text(.sectionSettings)
        }
    }

    @MainActor var subtitle: String {
        switch self {
        case .clean: LanguageStore.shared.text(.subtitleClean)
        case .ai: LanguageStore.shared.text(.subtitleAI)
        case .software: LanguageStore.shared.text(.subtitleSoftware)
        case .optimize: LanguageStore.shared.text(.subtitleOptimize)
        case .analyze: LanguageStore.shared.text(.subtitleAnalyze)
        case .display: LanguageStore.shared.text(.subtitleDisplay)
        case .status: LanguageStore.shared.text(.subtitleStatus)
        case .history: LanguageStore.shared.text(.subtitleHistory)
        case .settings: LanguageStore.shared.text(.subtitleSettings)
        }
    }
}

struct DiskEntry: Identifiable, Hashable {
    let id: URL
    let url: URL
    let size: Int64
    let isDirectory: Bool
    var isSymbolicLink: Bool = false
    var unreadableItemCount: Int = 0
    var isCalculating: Bool = false

    var name: String { url.lastPathComponent }
}

struct AppRecord: Identifiable {
    let id: String
    let name: String
    let url: URL
    let version: String?
    let updateSource: String
}

struct AppResidue: Identifiable, Hashable {
    let url: URL
    let size: Int64
    let warning: String
    let removable: Bool

    var id: URL { url }
}

struct HomebrewUpdate: Identifiable, Hashable {
    let token: String
    let name: String
    let installedVersion: String
    let currentVersion: String

    var id: String { token }
}

enum CPUReadout {
    /// One decimal is enough for a live list, but a plain `%.1f` turns any
    /// genuinely small value into "0.0" and makes the whole column look dead.
    static func percentText(_ value: Double) -> String {
        guard value.isFinite, value >= 0 else { return "—" }
        if value < 0.05 { return "<0.1" }
        return String(format: "%.1f", value)
    }
}

struct ProcessRecord: Identifiable, Hashable, Sendable {
    let id: Int32
    let name: String
    let cpuPercent: Double
    let memoryBytes: Int64
    var identity: ProcessIdentity? = nil
    var stableID: String {
        guard let identity else { return String(id) }
        return "\(id):\(identity.startSeconds):\(identity.startMicroseconds):\(identity.uid):\(identity.realUID):\(identity.savedUID)"
    }
}

struct CleanCandidate: Identifiable, Hashable {
    let url: URL
    let category: String
    let size: Int64
    let modifiedAt: Date?
    var isInUse: Bool
    var review: CacheTreeReview? = nil
    var scanIssue: String? = nil

    var canClean: Bool { !isInUse && review != nil && scanIssue == nil }

    var id: URL { url }
    var name: String { url.lastPathComponent }
}

struct AIDataRecord: Identifiable, Hashable {
    let url: URL
    let tool: String
    let category: String
    let size: Int64
    let itemCount: Int
    let risk: String
    let canMoveToTrash: Bool
    var isHighRisk: Bool = false
    var sessionSnapshot: AISessionSnapshot? = nil
    var isInUse: Bool = false

    var id: URL { url }
}

enum ActivityKind: String, Codable {
    case cleanup = "清理"
    case optimization = "优化"

    @MainActor var localizedName: String {
        switch self {
        case .cleanup: LanguageStore.shared.text(.activityCleanup)
        case .optimization: LanguageStore.shared.text(.activityOptimization)
        }
    }
}

struct ActivityRecord: Identifiable, Codable {
    let id: UUID
    let date: Date
    let kind: ActivityKind
    let title: String
    let detail: String
    let itemCount: Int
    let bytes: Int64
    let succeeded: Bool

    init(date: Date = Date(), kind: ActivityKind, title: String, detail: String, itemCount: Int, bytes: Int64, succeeded: Bool) {
        self.id = UUID()
        self.date = date
        self.kind = kind
        self.title = title
        self.detail = detail
        self.itemCount = itemCount
        self.bytes = bytes
        self.succeeded = succeeded
    }
}

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark
    case graphite

    static let storageKey = "leaf.appearance"
    static let autoDarkStorageKey = "leaf.autoDarkTheme"
    /// Neutral graphite dark theme (月夜松林 / Moonlit Pines). Used when no appearance has been chosen yet.
    static let defaultMode: AppAppearanceMode = .graphite
    /// Themes that can back the dark half of "follow system".
    static let autoDarkOptions: [AppAppearanceMode] = [.graphite, .dark]

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark, .graphite: .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark, .graphite: NSAppearance(named: .darkAqua)
        }
    }

    static var stored: AppAppearanceMode {
        AppAppearanceMode(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .defaultMode
    }

    static var storedAutoDark: AppAppearanceMode {
        guard let raw = UserDefaults.standard.string(forKey: autoDarkStorageKey),
              let mode = AppAppearanceMode(rawValue: raw),
              autoDarkOptions.contains(mode) else { return .graphite }
        return mode
    }

    /// Single resolver for the outcome of the appearance setting.
    static func resolvedTheme(stored: AppAppearanceMode,
                              autoDark: AppAppearanceMode,
                              systemIsDark: Bool) -> AppAppearanceMode {
        guard stored == .system else { return stored }
        guard systemIsDark else { return .light }
        return autoDarkOptions.contains(autoDark) ? autoDark : .graphite
    }

    @MainActor
    func applyToApplication() {
        NSApp?.appearance = nsAppearance
    }
}

enum LeafPaletteVariant: Equatable {
    case light
    case forest
    case graphite
}

/// Resolves which surface palette the dynamic NSColor providers should return.
/// "dark" and "graphite" share the same AppKit appearance, so the palette is
/// picked from the stored setting rather than from the NSAppearance alone.
enum LeafThemeRuntime {
    /// Always read from the stored setting so the main window and the
    /// menu-bar popover resolve the same palette even when they are hosted
    /// separately and never share an environment.
    static var mode: AppAppearanceMode {
        AppAppearanceMode.stored
    }

    static var autoDarkTheme: AppAppearanceMode {
        AppAppearanceMode.storedAutoDark
    }

    static func variant(for appearance: NSAppearance) -> LeafPaletteVariant {
        let systemIsDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let resolved = AppAppearanceMode.resolvedTheme(stored: mode,
                                                       autoDark: autoDarkTheme,
                                                       systemIsDark: systemIsDark)
        switch resolved {
        case .light:
            return .light
        case .dark:
            return .forest
        case .graphite:
            return .graphite
        case .system:
            return systemIsDark ? .graphite : .light
        }
    }
}

enum ForestPalette {
    static let ink = Color.primary
    static let secondaryInk = Color.secondary
    static let forest = adaptive(light: (0.24, 0.34, 0.25), dark: (0.52, 0.70, 0.53))
    static let moss = adaptive(light: (0.48, 0.57, 0.39), dark: (0.68, 0.79, 0.51))
    static let leafGold = adaptive(light: (0.83, 0.70, 0.32), dark: (0.91, 0.79, 0.43))
    static let leafGoldShade = adaptive(light: (0.69, 0.53, 0.21), dark: (0.83, 0.67, 0.31))
    static let straw = adaptive(light: (0.72, 0.55, 0.28), dark: (0.86, 0.69, 0.39))
    static let clay = adaptive(light: (0.68, 0.39, 0.27), dark: (0.84, 0.55, 0.39))
    static let lowBattery = Color(red: 0.90, green: 0.20, blue: 0.24)
    // Light mode is a pale sage wash. Emerald Grove is the green-tinted forest
    // dark; Graphite is the neutral dark theme (月夜松林 / Moonlit Pines).
    static let window = surface(light: (0.925, 0.945, 0.905),
                                forest: (0.105, 0.17, 0.125),
                                graphite: (0.067, 0.067, 0.071))
    static let fog = surface(light: (0.87, 0.90, 0.855),
                             forest: (0.13, 0.205, 0.15),
                             graphite: (0.091, 0.091, 0.095))
    static let card = surface(light: (0.95, 0.975, 0.94),
                              forest: (0.18, 0.255, 0.195),
                              graphite: (0.117, 0.117, 0.121),
                              alpha: 0.90)
    /// Opaque, slightly lifted fill for menu-bar panel cards so they read
    /// against the tinted material window behind them.
    static let menuCard = surface(light: (1.0, 1.0, 1.0),
                                  forest: (0.205, 0.285, 0.22),
                                  graphite: (0.117, 0.117, 0.121))
    /// Soft background glows behind the window. Forest keeps its green/gold
    /// pools; Moonlit Pines swaps them for cool moonlight grays so the neutral
    /// dark theme does not pick up a green wash.
    static let windowAuraMoss = surface(light: (0.48, 0.57, 0.39),
                                        forest: (0.68, 0.79, 0.51),
                                        graphite: (0.40, 0.45, 0.53))
    static let windowAuraGold = surface(light: (0.83, 0.70, 0.32),
                                        forest: (0.91, 0.79, 0.43),
                                        graphite: (0.38, 0.42, 0.50))
    static let windowAuraForest = surface(light: (0.24, 0.34, 0.25),
                                          forest: (0.52, 0.70, 0.53),
                                          graphite: (0.32, 0.36, 0.43))
    static let border = Color.primary.opacity(0.09)
    static let sky = adaptive(light: (0.40, 0.60, 0.76), dark: (0.55, 0.73, 0.89))
    static let ember = adaptive(light: (0.80, 0.58, 0.34), dark: (0.91, 0.68, 0.42))

    private static func adaptive(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let components = isDark ? dark : light
            return NSColor(calibratedRed: components.0, green: components.1, blue: components.2, alpha: 1)
        })
    }

    private static func surface(light: (CGFloat, CGFloat, CGFloat),
                                forest: (CGFloat, CGFloat, CGFloat),
                                graphite: (CGFloat, CGFloat, CGFloat),
                                alpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let components: (CGFloat, CGFloat, CGFloat)
            switch LeafThemeRuntime.variant(for: appearance) {
            case .light: components = light
            case .forest: components = forest
            case .graphite: components = graphite
            }
            return NSColor(calibratedRed: components.0, green: components.1, blue: components.2, alpha: alpha)
        })
    }
}

func formattedBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func formattedMemory(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
}
