import AppKit
import SwiftUI

enum LeafWindowLayout {
    static let defaultSize = CGSize(width: 1100, height: 660)
    static let minimumSize = CGSize(width: 680, height: 520)
    static let compactNavigationBreakpoint: CGFloat = 980
}

struct RootView: View {
    @EnvironmentObject private var navigation: AppNavigationState
    @ObservedObject private var language = LanguageStore.shared

    var body: some View {
        LeafWindowSurface { size in
            ZStack(alignment: .topLeading) {
                ScrollViewReader { scroll in
                    ScrollView {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            VStack(alignment: .leading, spacing: 24) {
                                switch navigation.selectedSection {
                                case .clean: CleanPage()
                                case .ai: CleanPage()
                                case .software: SoftwarePage()
                                case .optimize: OptimizePage()
                                case .analyze: AnalyzePage()
                                case .display: DisplayPage()
                                case .status: StatusPage()
                                case .history: HistoryPage()
                                case .settings: SettingsPage()
                                }
                            }
                            .padding(.horizontal, 30)
                            .padding(.top, 24)
                            .padding(.bottom, 30)
                            .frame(maxWidth: 1160, alignment: .leading)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .scrollIndicators(.hidden)
                    .overlay(alignment: .topLeading) {
                        CacheCleanupCompletionScroll {
                            scroll.scrollTo(CacheCleanupSummaryCard.scrollAnchor, anchor: .top)
                        }
                    }
                    .frame(width: size.width, height: max(0, size.height - 84), alignment: .topLeading)
                    .id(navigation.selectedSection)
                    .clipped()
                }
                .frame(width: size.width, height: max(0, size.height - 84), alignment: .topLeading)
                .offset(y: 84)
                FeatureNavigationBar(selection: $navigation.selectedSection)
                    .frame(width: size.width, height: 84, alignment: .topLeading)
                    .id(size.width)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .environment(\.locale, Locale(identifier: language.code))
        .focusEffectDisabled()
    }

}

/// The foreground owns the window bounds. In particular, decorative glass and
/// offset gradients must never participate in a sibling stack's alignment or
/// ideal-size calculation when a page changes its intrinsic size.
struct LeafWindowSurface<Content: View>: View {
    @ViewBuilder var content: (CGSize) -> Content

    var body: some View {
        GeometryReader { geometry in
            content(geometry.size)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                .background { LeafWindowBackground() }
        }
    }
}

struct LeafWindowBackground: View {
    var body: some View {
        ForestPalette.window
            .overlay {
                ZStack {
                    RadialGradient(
                        colors: [ForestPalette.windowAuraMoss.opacity(0.28), .clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: 270
                    )
                    .frame(width: 540, height: 540)
                    .offset(x: -260, y: -200)
                    RadialGradient(
                        colors: [ForestPalette.windowAuraGold.opacity(0.22), .clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: 230
                    )
                    .frame(width: 460, height: 460)
                    .offset(x: 300, y: 60)
                    RadialGradient(
                        colors: [ForestPalette.windowAuraForest.opacity(0.16), .clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: 300
                    )
                    .frame(width: 600, height: 600)
                    .offset(x: -40, y: 360)
                    LinearGradient(
                        colors: [ForestPalette.windowAuraForest.opacity(0.06), .clear, ForestPalette.windowAuraMoss.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .ignoresSafeArea()
    }
}

private struct FeatureNavigationBar: View {
    @Binding var selection: AppSection
    @ObservedObject private var language = LanguageStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingAbout = false
    @State private var hoveredSection: AppSection?
    @FocusState private var focusedSection: AppSection?

    private let primarySections: [AppSection] = [.clean, .software, .optimize, .analyze, .display, .status]
    private let itemShape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        let selectedSection = selection
        GeometryReader { proxy in
            let frames = LeafNavigationLayout.frames(in: CGRect(origin: .zero, size: proxy.size))
            ZStack(alignment: .topLeading) {
                brand
                    .frame(width: frames[0].width, height: frames[0].height, alignment: .leading)
                    .position(x: frames[0].midX, y: frames[0].midY)
                tabs(selectedSection)
                    .frame(width: frames[1].width, height: frames[1].height)
                    .position(x: frames[1].midX, y: frames[1].midY)
                utilities
                    .frame(width: frames[2].width, height: frames[2].height, alignment: .trailing)
                    .position(x: frames[2].midX, y: frames[2].midY)
            }
            .frame(width: proxy.size.width, height: 84, alignment: .topLeading)
        }
        .frame(height: 84)
    }

    private var brand: some View {
                Button { showingAbout = true } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "leaf.fill")
                            .leafFont(.heading, weight: .medium)
                            .foregroundStyle(ForestPalette.forest)
                            .accessibilityHidden(true)
                        Text("Leaf").leafFont(.title2, weight: .semibold, design: .rounded)
                            .foregroundStyle(ForestPalette.ink)
                    }
                    .frame(height: 38).contentShape(Rectangle())
                }
                .buttonStyle(NavigationPressStyle())
                .focusEffectDisabled()
                .accessibilityLabel(tr("关于 Leaf"))
                .help(tr("关于 Leaf"))
                .popover(isPresented: $showingAbout, arrowEdge: .bottom) { AboutLeafPanel() }

    }

    private func tabs(_ selectedSection: AppSection) -> some View {
                HStack(spacing: 2) {
                    ForEach(primarySections) { section in
                        let selected = selectedSection == section || (section == .clean && selectedSection == .ai)
                        Button { select(section) } label: {
                            Text(section == .analyze ? tr("磁盘") : section.title)
                                .leafFont(.body, weight: .medium)
                                .foregroundStyle(selected ? selectedTabInk : ForestPalette.ink.opacity(0.76))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, 8)
                                .frame(minWidth: 40, maxWidth: .infinity, minHeight: 36)
                                .background {
                                    if selected {
                                        if #available(macOS 26.0, *) {
                                            Color.clear.glassEffect(.regular.interactive(), in: itemShape)
                                        } else {
                                            itemShape.fill(ForestPalette.forest)
                                        }
                                    } else if hoveredSection == section {
                                        itemShape.fill(Color.primary.opacity(0.08))
                                    }
                                }
                                .contentShape(itemShape)
                        }
                        .buttonStyle(NavigationPressStyle())
                        .focused($focusedSection, equals: section)
                        .overlay { itemShape.strokeBorder(focusedSection == section ? ForestPalette.ink : .clear, lineWidth: 2) }
                        .onHover { inside in
                            if inside {
                                if hoveredSection != section { hoveredSection = section }
                            } else if hoveredSection == section {
                                hoveredSection = nil
                            }
                        }
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(4)
                .modifier(NavigationGlassSurface())
                .accessibilityElement(children: .contain)

    }

    private var utilities: some View {
                HStack(spacing: 6) {
                    utilityButton(.history, symbol: "clock.arrow.circlepath")
                    utilityButton(.settings, symbol: "gearshape")
                }
    }

    private func utilityButton(_ section: AppSection, symbol: String) -> some View {
        let selected = selection == section
        return Button { select(section) } label: {
            Image(systemName: symbol).leafFont(.title3, weight: .medium)
                .foregroundStyle(selected ? ForestPalette.forest : ForestPalette.ink.opacity(0.7))
                .frame(width: 36, height: 36)
                .background {
                    if selected {
                        if #available(macOS 26.0, *) {
                            Color.clear.glassEffect(.regular.interactive(), in: itemShape)
                        } else {
                            itemShape.fill(ForestPalette.forest.opacity(0.14))
                        }
                    } else if hoveredSection == section {
                        itemShape.fill(Color.primary.opacity(0.08))
                    }
                }
                .contentShape(itemShape)
        }
        .buttonStyle(NavigationPressStyle())
        .focused($focusedSection, equals: section)
        .overlay { itemShape.strokeBorder(focusedSection == section ? ForestPalette.ink : .clear, lineWidth: 2) }
        .onHover { inside in
            if inside {
                if hoveredSection != section { hoveredSection = section }
            } else if hoveredSection == section {
                hoveredSection = nil
            }
        }
        .help(section.title)
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func select(_ section: AppSection) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { selection = section }
    }
}

/// Selected tab text stays primary on glass so it works in both light and dark
/// appearances; earlier systems keep white text over the solid accent pill.
private var selectedTabInk: Color {
    if #available(macOS 26.0, *) {
        return ForestPalette.ink
    }
    return .white
}

private struct NavigationPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.65 : 1)
    }
}

/// One glass surface for the five main destinations. The brand and utility
/// actions sit directly on the shared window background.
private struct NavigationGlassSurface: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                .overlay(shape.strokeBorder(ForestPalette.border.opacity(0.5), lineWidth: 0.5))
        } else {
            content
                .background(ForestPalette.card.opacity(0.85), in: shape)
                .overlay(shape.strokeBorder(ForestPalette.border, lineWidth: 0.5))
        }
    }
}

private struct AboutLeafPanel: View {
    private var versionLine: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
            Text("Leaf")
                .leafFont(.heading, weight: .semibold, design: .rounded)
                .foregroundStyle(ForestPalette.ink)
            Text(tr("关于 Leaf"))
                .leafFont(.footnote, weight: .medium)
                .foregroundStyle(ForestPalette.forest)
            Text(versionLine)
                .leafFont(.callout, design: .rounded)
                .foregroundStyle(ForestPalette.secondaryInk)
                .monospacedDigit()
            Text(tr("叶片主题的 Mac 维护工具。"))
                .leafFont(.callout)
                .foregroundStyle(ForestPalette.secondaryInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Link(destination: URL(string: "https://github.com/Hisn00w/Leaf")!) {
                Label("github.com/Hisn00w/Leaf", systemImage: "arrow.up.right.square")
                    .leafFont(.footnote, weight: .medium)
                    .foregroundStyle(ForestPalette.forest)
            }
            .accessibilityLabel("Leaf GitHub repository")
            Text("© 2026 Leaf")
                .leafFont(.footnote)
                .foregroundStyle(ForestPalette.secondaryInk)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(width: 280)
        .accessibilityElement(children: .contain)
    }
}

/// Observe completion locally so telemetry updates don't rebuild the root view.
private struct CacheCleanupCompletionScroll: View {
    @EnvironmentObject private var model: LeafModel
    @EnvironmentObject private var navigation: AppNavigationState
    let revealSummary: () -> Void

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .allowsHitTesting(false).accessibilityHidden(true)
            .onChange(of: model.cacheCleanupSummary != nil && !model.isScanningCaches && !model.isCleaningCaches) { _, ready in
                if ready && navigation.selectedSection == .clean { revealSummary() }
            }
    }
}
