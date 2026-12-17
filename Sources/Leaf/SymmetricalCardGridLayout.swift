import SwiftUI

/// Responsive grid layout that only chooses balanced column counts (e.g., 4 -> 2 -> 1)
/// so even-sized groups of cards never collapse into awkward 3+1 orphan rows, and gives
/// every card in a row the exact same height.
struct SymmetricalCardGridLayout: Layout {
    let columnCounts: [Int]
    let minColumnWidth: CGFloat
    let spacing: CGFloat

    init(columnCounts: [Int] = [4, 2, 1], minColumnWidth: CGFloat = 230, spacing: CGFloat = 12) {
        self.columnCounts = columnCounts
        self.minColumnWidth = minColumnWidth
        self.spacing = spacing
    }

    static func resolveColumns(
        for width: CGFloat,
        columnCounts: [Int],
        minColumnWidth: CGFloat,
        spacing: CGFloat
    ) -> Int {
        guard width.isFinite, width > 0 else { return columnCounts.last ?? 1 }
        for count in columnCounts where count > 1 {
            let required = CGFloat(count) * minColumnWidth + CGFloat(count - 1) * spacing
            if width >= required {
                return count
            }
        }
        return max(1, columnCounts.last ?? 1)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let totalWidth = proposal.width ?? (CGFloat(columnCounts.first ?? 1) * minColumnWidth)
        let columns = Self.resolveColumns(
            for: totalWidth,
            columnCounts: columnCounts,
            minColumnWidth: minColumnWidth,
            spacing: spacing
        )
        let columnWidth = max(1, (totalWidth - CGFloat(columns - 1) * spacing) / CGFloat(columns))
        let rowHeights = measureRowHeights(subviews: subviews, columns: columns, columnWidth: columnWidth)
        let totalHeight = rowHeights.reduce(0, +) + CGFloat(max(0, rowHeights.count - 1)) * spacing
        return CGSize(width: totalWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let columns = Self.resolveColumns(
            for: bounds.width,
            columnCounts: columnCounts,
            minColumnWidth: minColumnWidth,
            spacing: spacing
        )
        let columnWidth = max(1, (bounds.width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
        let rowHeights = measureRowHeights(subviews: subviews, columns: columns, columnWidth: columnWidth)

        var y = bounds.minY
        for (rowIndex, rowHeight) in rowHeights.enumerated() {
            let start = rowIndex * columns
            let end = min(start + columns, subviews.count)
            for col in 0..<(end - start) {
                let x = bounds.minX + CGFloat(col) * (columnWidth + spacing)
                let sizeProposal = ProposedViewSize(width: columnWidth, height: rowHeight)
                subviews[start + col].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: sizeProposal
                )
            }
            y += rowHeight + spacing
        }
    }

    private func measureRowHeights(subviews: Subviews, columns: Int, columnWidth: CGFloat) -> [CGFloat] {
        var heights: [CGFloat] = []
        let rowCount = (subviews.count + columns - 1) / columns
        for row in 0..<rowCount {
            let start = row * columns
            let end = min(start + columns, subviews.count)
            var maxHeight: CGFloat = 0
            for index in start..<end {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: columnWidth, height: nil))
                maxHeight = max(maxHeight, size.height)
            }
            heights.append(maxHeight)
        }
        return heights
    }
}
