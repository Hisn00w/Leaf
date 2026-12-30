import SwiftUI

/// One typography scale for the whole app. Every text surface picks one of
/// these levels instead of a one-off point size, so hierarchy stays consistent
/// across pages. The levels match macOS system text sizes where possible;
/// `.micro` is the smallest level reserved for dense status-panel metadata.
enum LeafTextStyle {
    case micro
    case caption
    case footnote
    case callout
    case body
    case title3
    case title2
    case heading
    case pageTitle
    case display
    case hero

    var pointSize: CGFloat {
        switch self {
        case .micro: 9
        case .caption: 10
        case .footnote: 11
        case .callout: 12
        case .body: 13
        case .title3: 15
        case .title2: 17
        case .heading: 20
        case .pageTitle: 24
        case .display: 28
        case .hero: 36
        }
    }

    /// Reference style used so the size follows the system text size setting.
    var relativeTextStyle: Font.TextStyle {
        switch self {
        case .micro, .caption: .caption2
        case .footnote: .footnote
        case .callout: .callout
        case .body: .body
        case .title3: .title3
        case .title2, .heading: .title2
        case .pageTitle: .title
        case .display, .hero: .largeTitle
        }
    }
}

extension Font {
    static func leaf(_ style: LeafTextStyle,
                     weight: Font.Weight = .regular,
                     design: Font.Design = .default) -> Font {
        .system(size: style.pointSize, weight: weight, design: design)
    }
}

/// Applies a scale level while scaling with the user's system text size.
struct LeafFontModifier: ViewModifier {
    let style: LeafTextStyle
    let weight: Font.Weight
    let design: Font.Design
    @ScaledMetric private var scaledSize: CGFloat

    init(style: LeafTextStyle, weight: Font.Weight = .regular, design: Font.Design = .default) {
        self.style = style
        self.weight = weight
        self.design = design
        _scaledSize = ScaledMetric(wrappedValue: style.pointSize, relativeTo: style.relativeTextStyle)
    }

    func body(content: Content) -> some View {
        content.font(.system(size: scaledSize, weight: weight, design: design))
    }
}

extension View {
    func leafFont(_ style: LeafTextStyle,
                  weight: Font.Weight = .regular,
                  design: Font.Design = .default) -> some View {
        modifier(LeafFontModifier(style: style, weight: weight, design: design))
    }
}
