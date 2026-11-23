import SwiftUI

/// Position the brand, tab strip and utilities independently. A wide tab strip
/// cannot push the brand or utility buttons outside a narrow window.
enum LeafNavigationLayout {
    static func frames(in bounds: CGRect) -> [CGRect] {
        let compact = bounds.width < LeafWindowLayout.compactNavigationBreakpoint
        let gutter: CGFloat = compact ? 16 : 30
        let brand: CGFloat = compact ? 72 : 130
        let tools: CGFloat = compact ? 84 : 130
        let width = max(0, min(500, bounds.width - 2 * gutter - brand - tools - 24))
        let left = bounds.minX + gutter + brand + 12
        let right = bounds.maxX - gutter - tools - 12
        let tabsX = max(left, min(bounds.midX - width / 2, right - width))
        return [
            CGRect(x: bounds.minX + gutter, y: bounds.minY + 28, width: brand, height: 44),
            CGRect(x: tabsX, y: bounds.minY + 28, width: width, height: 44),
            CGRect(x: bounds.maxX - gutter - tools, y: bounds.minY + 28, width: tools, height: 44)
        ]
    }

}
