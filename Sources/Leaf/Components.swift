import SwiftUI

struct ForestHero: View {
    let eyebrow: String
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 22).fill(ForestPalette.forest)
            ForestHeroLandscape().clipShape(RoundedRectangle(cornerRadius: 22))
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: symbol).leafFont(.callout, weight: .semibold)
                    Text(eyebrow).leafFont(.caption, weight: .semibold)
                }
                .foregroundStyle(Color.white.opacity(0.82))
                Text(title)
                    .leafFont(.pageTitle, weight: .semibold, design: .rounded)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .leafFont(.footnote)
                    .foregroundStyle(Color.white.opacity(0.76))
                    .lineSpacing(3)
                    .frame(maxWidth: 480, alignment: .leading)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 22)
        }
        .frame(height: 180)
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

private struct ForestHeroLandscape: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            for layer in 0..<3 {
                let level = CGFloat(layer)
                var hill = Path()
                hill.move(to: CGPoint(x: w * 0.42, y: h * (0.8 - level * 0.08)))
                hill.addCurve(to: CGPoint(x: w, y: h * (0.6 + level * 0.1)), control1: CGPoint(x: w * 0.58, y: h * (0.36 + level * 0.16)), control2: CGPoint(x: w * 0.78, y: h * (0.95 - level * 0.09)))
                hill.addLine(to: CGPoint(x: w, y: h))
                hill.addLine(to: CGPoint(x: w * 0.42, y: h))
                hill.closeSubpath()
                let colors = [Color(red: 0.2, green: 0.3, blue: 0.22), Color(red: 0.31, green: 0.42, blue: 0.29), Color(red: 0.55, green: 0.59, blue: 0.37)]
                context.fill(hill, with: .color(colors[layer].opacity(0.82)))
            }

            var roots = Path()
            roots.move(to: CGPoint(x: w * 0.88, y: h * 0.52))
            roots.addCurve(to: CGPoint(x: w * 0.52, y: h * 0.95), control1: CGPoint(x: w * 0.78, y: h * 0.64), control2: CGPoint(x: w * 0.66, y: h * 0.77))
            roots.move(to: CGPoint(x: w * 0.8, y: h * 0.62))
            roots.addCurve(to: CGPoint(x: w * 0.66, y: h), control1: CGPoint(x: w * 0.86, y: h * 0.77), control2: CGPoint(x: w * 0.72, y: h * 0.83))
            roots.move(to: CGPoint(x: w * 0.74, y: h * 0.7))
            roots.addCurve(to: CGPoint(x: w * 0.9, y: h * 0.98), control1: CGPoint(x: w * 0.74, y: h * 0.79), control2: CGPoint(x: w * 0.87, y: h * 0.82))
            context.stroke(roots, with: .color(Color(red: 0.84, green: 0.72, blue: 0.49).opacity(0.48)), lineWidth: 1.4)

            for index in 0..<12 {
                let x = w * (0.56 + CGFloat(index) * 0.037)
                let y = h * (0.38 + CGFloat(index % 4) * 0.09)
                var leaf = Path()
                leaf.move(to: CGPoint(x: x, y: y + 5))
                leaf.addQuadCurve(to: CGPoint(x: x + 11, y: y), control: CGPoint(x: x + 7, y: y - 8))
                leaf.addQuadCurve(to: CGPoint(x: x, y: y + 5), control: CGPoint(x: x + 3, y: y + 9))
                context.fill(leaf, with: .color(Color(red: 0.75, green: 0.7, blue: 0.45).opacity(0.8)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The surface shared by the status cards and the navigation bar.
///
/// macOS 26 draws the system's Liquid Glass; earlier systems keep the frosted
/// card fill so the layout does not shift between releases. Glass only looks
/// like glass when there is something behind it, which is why the window
/// background carries soft light pools for it to refract.
struct GlassCardSurface: ViewModifier {
    var cornerRadius: CGFloat = 14
    var tint: Color?

    func body(content: Content) -> some View {
        content.leafCard(cornerRadius: cornerRadius, tint: tint, tintOpacity: tint == nil ? 0.34 : 0.22)
    }
}

/// Content-layer card surface. Standard materials carry the depth and adapt
/// to light/dark, Reduce Transparency and Increase Contrast; the palette tint
/// only keeps the forest/moonlit identity. Liquid Glass is never used here.
struct LeafCardSurface: ViewModifier {
    var cornerRadius: CGFloat = 14
    var tint: Color?
    var tintOpacity: CGFloat = 0.30
    var showsBorder = true

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background((tint ?? ForestPalette.card).opacity(tint == nil ? 0.34 : tintOpacity), in: shape)
            .background(.regularMaterial, in: shape)
            .overlay {
                if showsBorder {
                    shape.strokeBorder(ForestPalette.border, lineWidth: 1)
                }
            }
    }
}

extension View {
    func leafCard(cornerRadius: CGFloat = 14,
                  tint: Color? = nil,
                  tintOpacity: CGFloat = 0.30,
                  showsBorder: Bool = true) -> some View {
        modifier(LeafCardSurface(cornerRadius: cornerRadius, tint: tint, tintOpacity: tintOpacity, showsBorder: showsBorder))
    }

    /// Functional-layer control surface: Liquid Glass on macOS 26+, with the
    /// palette fallback kept for earlier systems so layout does not shift.
    @ViewBuilder
    func leafControlSurface<S: InsettableShape>(_ shape: S,
                                                fallback: Color = ForestPalette.fog,
                                                showsBorder: Bool = true) -> some View {
        if #available(macOS 26.0, *) {
            self
                .background { Color.clear.glassEffect(.regular.interactive(), in: shape) }
                .overlay {
                    if showsBorder {
                        shape.strokeBorder(ForestPalette.border.opacity(0.6), lineWidth: 0.5)
                    }
                }
        } else {
            self
                .background(fallback, in: shape)
                .overlay {
                    if showsBorder {
                        shape.strokeBorder(ForestPalette.border, lineWidth: 1)
                    }
                }
        }
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let detail: String
    let symbol: String
    let tint: Color
    var secondaryMetric: String? = nil
    var secondaryTint: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: symbol)
                    .leafFont(.body, weight: .medium)
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                Spacer()
                Text(title.uppercased())
                    .leafFont(.micro, weight: .semibold)
                    .tracking(0.6)
                    .foregroundStyle(ForestPalette.secondaryInk)
            }
            Text(value)
                .leafFont(.heading, weight: .semibold, design: .rounded)
                .foregroundStyle(ForestPalette.ink)
                .lineLimit(1).minimumScaleFactor(0.75)
            HStack(spacing: 8) {
                Text(detail)
                    .leafFont(.caption)
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let secondaryMetric {
                    HStack(spacing: 4) {
                        Image(systemName: "square.stack.3d.up")
                            .leafFont(.micro, weight: .semibold)
                        Text(secondaryMetric)
                            .leafFont(.caption, weight: .semibold, design: .rounded)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(secondaryTint ?? tint)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(GlassCardSurface(cornerRadius: 16, tint: tint))
    }
}

struct FeatureTile: View {
    let title: String
    let detail: String
    let symbol: String
    let trailing: String

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol)
                .leafFont(.title3, weight: .medium)
                .foregroundStyle(ForestPalette.forest)
                .frame(width: 30, height: 30)
                .background(ForestPalette.forest.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(title).leafFont(.callout, weight: .semibold).foregroundStyle(ForestPalette.ink)
                    Spacer(minLength: 4)
                    Text(trailing).leafFont(.micro, weight: .medium).foregroundStyle(ForestPalette.secondaryInk)
                }
                Text(detail).leafFont(.caption).foregroundStyle(ForestPalette.secondaryInk).lineLimit(2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .leafCard(cornerRadius: 14)
    }
}

struct FeatureRow: View {
    let title: String
    let detail: String
    let symbol: String
    let trailing: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).leafFont(.title3).foregroundStyle(ForestPalette.forest).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).leafFont(.callout, weight: .semibold).foregroundStyle(ForestPalette.ink)
                Text(detail).leafFont(.caption).foregroundStyle(ForestPalette.secondaryInk).lineLimit(2)
            }
            Spacer(minLength: 12)
            Text(trailing).leafFont(.caption, weight: .medium).foregroundStyle(ForestPalette.secondaryInk)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .leafCard(cornerRadius: 13)
    }
}

struct SectionHeading: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            Text(title).leafFont(.title3, weight: .semibold, design: .rounded).foregroundStyle(ForestPalette.ink)
            Spacer()
            Text(detail).leafFont(.caption).foregroundStyle(ForestPalette.secondaryInk)
        }
    }
}

struct EmptyStateCard: View {
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: symbol).leafFont(.pageTitle, weight: .regular).foregroundStyle(ForestPalette.forest)
            Text(title).leafFont(.body, weight: .semibold).foregroundStyle(ForestPalette.ink)
            Text(detail).leafFont(.caption).foregroundStyle(ForestPalette.secondaryInk).multilineTextAlignment(.center).frame(maxWidth: 400)
        }
        .frame(maxWidth: .infinity).padding(28)
        .leafCard(cornerRadius: 16)
    }
}

struct LeafChoice<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    var help: String = ""
}

struct LeafSelect<ID: Hashable>: View {
    let label: String
    @Binding var selection: ID
    let choices: [LeafChoice<ID>]
    @State private var open = false

    private var currentTitle: String {
        choices.first { $0.id == selection }?.title ?? ""
    }

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 8) {
                Text(currentTitle).lineLimit(1)
                Image(systemName: "chevron.down")
                    .leafFont(.micro, weight: .bold)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .leafFont(.footnote, weight: .medium)
            .foregroundStyle(ForestPalette.ink)
            .padding(.horizontal, 12)
            .frame(minWidth: 132, minHeight: 30)
            .leafControlSurface(RoundedRectangle(cornerRadius: 9, style: .continuous), fallback: ForestPalette.fog.opacity(0.92))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(currentTitle)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(choices) { choice in
                    let selected = choice.id == selection
                    Button {
                        selection = choice.id
                        open = false
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark")
                                .leafFont(.caption, weight: .bold)
                                .foregroundStyle(selected ? ForestPalette.forest : .clear)
                                .frame(width: 12)
                            Text(choice.title)
                                .leafFont(.callout, weight: selected ? .semibold : .regular)
                                .foregroundStyle(ForestPalette.ink)
                            Spacer(minLength: 16)
                        }
                        .padding(.horizontal, 8)
                        .frame(minWidth: 168, minHeight: 30)
                        .background(selected ? Color.primary.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
            .presentationCompactAdaptation(.popover)
        }
    }
}

/// Lays out equal-width columns and forces every column to the tallest
/// column's height. A plain `HStack` lets each card keep its own content
/// height, which leaves the shorter column visibly stunted beside its
/// neighbour.
struct EqualHeightColumns: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let count = subviews.count
        guard count > 0 else { return .zero }
        let width = proposal.width ?? 0
        let columnWidth = max(0, (width - spacing * CGFloat(count - 1)) / CGFloat(count))
        let tallest = subviews
            .map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height }
            .max() ?? 0
        return CGSize(width: width, height: tallest)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let count = subviews.count
        guard count > 0 else { return }
        let columnWidth = max(0, (bounds.width - spacing * CGFloat(count - 1)) / CGFloat(count))
        for (index, subview) in subviews.enumerated() {
            let origin = CGPoint(
                x: bounds.minX + CGFloat(index) * (columnWidth + spacing),
                y: bounds.minY
            )
            subview.place(
                at: origin,
                anchor: .topLeading,
                proposal: ProposedViewSize(width: columnWidth, height: bounds.height)
            )
        }
    }
}

struct LeafSegments<ID: Hashable>: View {
    @Binding var selection: ID
    let choices: [LeafChoice<ID>]
    var isEnabled = true

    var body: some View {
        HStack(spacing: 4) {
            ForEach(choices) { choice in
                let selected = choice.id == selection
                Button { selection = choice.id } label: {
                    Text(choice.title)
                        .leafFont(.footnote, weight: selected ? .semibold : .medium)
                        .foregroundStyle(selected ? ForestPalette.ink : ForestPalette.ink.opacity(0.78))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.primary.opacity(0.14))
                            }
                        }
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
                .help(choice.help)
            }
        }
        .padding(3)
        .leafControlSurface(RoundedRectangle(cornerRadius: 16, style: .continuous), fallback: ForestPalette.fog.opacity(0.8))
        .opacity(isEnabled ? 1 : 0.55)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .leafFont(.footnote, weight: .semibold)
            .foregroundStyle(.white)
            .padding(.horizontal, 17).frame(height: 36)
            .contentShape(Capsule())
        if #available(macOS 26.0, *) {
            label
                // A colored primary action keeps its brand tint under the glass;
                // glassEffect's own tint is too faint in dark appearances.
                .background(ForestPalette.forest.opacity(0.78), in: Capsule())
                .glassEffect(.regular.interactive(), in: Capsule())
                .opacity(configuration.isPressed ? 0.82 : 1)
        } else {
            label
                .background(ForestPalette.forest.opacity(configuration.isPressed ? 0.82 : 1), in: Capsule())
        }
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .leafFont(.caption, weight: .medium)
            .foregroundStyle(ForestPalette.ink)
            .padding(.horizontal, 12).frame(height: 28)
            .contentShape(Capsule())
        if #available(macOS 26.0, *) {
            label
                .glassEffect(.regular.interactive(), in: Capsule())
                .opacity(configuration.isPressed ? 0.82 : 1)
        } else {
            label
                .background(ForestPalette.fog.opacity(configuration.isPressed ? 0.55 : 1), in: Capsule())
                .overlay(Capsule().stroke(ForestPalette.border, lineWidth: 1))
        }
    }
}

struct Treemap: View {
    let entries: [DiskEntry]
    let onSelect: (DiskEntry) -> Void
    private let colors: [Color] = [ForestPalette.forest, ForestPalette.moss, ForestPalette.straw, ForestPalette.clay, Color(red: 0.52, green: 0.55, blue: 0.47)]

    var body: some View {
        GeometryReader { proxy in
            let visible = Array(entries.prefix(6))
            let firstRow = Array(visible.prefix(min(3, visible.count)))
            let secondRow = Array(visible.dropFirst(firstRow.count))
            let totalSize = max(visible.reduce(Int64(0)) { $0 + $1.size }, 1)
            let firstRowSize = firstRow.reduce(Int64(0)) { $0 + $1.size }
            let topHeight = secondRow.isEmpty ? proxy.size.height : min(max(proxy.size.height * CGFloat(firstRowSize) / CGFloat(totalSize), proxy.size.height * 0.25), proxy.size.height * 0.75 - 5)
            VStack(spacing: 5) {
                blockRow(firstRow, width: proxy.size.width, height: topHeight, colorOffset: 0)
                if !secondRow.isEmpty {
                    blockRow(secondRow, width: proxy.size.width, height: proxy.size.height - topHeight - 5, colorOffset: firstRow.count)
                }
            }
        }
        .padding(7)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(ForestPalette.border, lineWidth: 1))
    }

    @ViewBuilder
    private func blockRow(_ row: [DiskEntry], width: CGFloat, height: CGFloat, colorOffset: Int) -> some View {
        let rawTotal = row.reduce(Int64(0)) { $0 + $1.size }
        let rowTotal = max(rawTotal, 1)
        let gapTotal = CGFloat(max(row.count - 1, 0)) * 5
        let availableWidth = max(width - gapTotal, 0)
        HStack(spacing: 5) {
            ForEach(Array(row.enumerated()), id: \.element.id) { index, entry in
                let weight = rawTotal == 0 ? 1 / CGFloat(max(row.count, 1)) : CGFloat(entry.size) / CGFloat(rowTotal)
                TreemapBlock(entry: entry, color: colors[(index + colorOffset) % colors.count]) {
                    onSelect(entry)
                }
                .frame(width: availableWidth * weight, height: height)
            }
        }
    }
}

private struct TreemapBlock: View {
    let entry: DiskEntry
    let color: Color
    let onSelect: () -> Void

    var body: some View {
        Group {
            if entry.isDirectory {
                Button(action: onSelect, label: blockLabel)
                    .buttonStyle(.plain)
                    .accessibilityHint("进入此文件夹")
            } else {
                blockLabel()
            }
        }
    }

    private func blockLabel() -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: entry.isDirectory ? "folder.fill" : "doc.fill").leafFont(.body)
            Text(entry.name).leafFont(.caption, weight: .semibold).lineLimit(2)
            Text(formattedBytes(entry.size)).leafFont(.micro, design: .monospaced).lineLimit(1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(10)
        .background(color.opacity(0.93), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}
