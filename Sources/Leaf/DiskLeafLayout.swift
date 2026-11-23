import CoreGraphics
import Foundation

/// Every leaf uses the same silhouette and aspect ratio. A shared linear scale
/// applied to sqrt(bytes) preserves area ratios, including the combined tail.
enum DiskLeafLayout {
    struct Circle {
        var center: CGPoint
        var radius: CGFloat
    }

    static func circles(weights: [Double], in bounds: CGRect) -> [Circle] {
        guard !weights.isEmpty, bounds.width > 0, bounds.height > 0 else { return [] }
        let maximum = weights.max() ?? 0
        guard maximum > 0 else { return [] }
        let radii = weights.map { CGFloat(sqrt(max(0, $0) / maximum)) }
        let aspect = bounds.width / bounds.height
        var placed: [Circle] = []
        var extent = CGRect.zero
        // The catalog is sorted by size, and capped at 24 leaves plus a tail.
        // Place tangent circles, choosing the most compact viewport-shaped bound.
        for radius in radii {
            guard radius > 0 else { placed.append(.init(center: .zero, radius: 0)); continue }
            if placed.isEmpty {
                placed.append(.init(center: .zero, radius: radius))
                extent = CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)
                continue
            }
            var best: (CGPoint, CGRect, CGFloat)?
            for anchor in placed where anchor.radius > 0 {
                for step in 0..<48 {
                    let angle = CGFloat(step) * .pi / 24
                    let distance = (anchor.radius + radius) * 1.035
                    let point = CGPoint(x: anchor.center.x + cos(angle) * distance, y: anchor.center.y + sin(angle) * distance)
                    guard placed.allSatisfy({ other in
                        hypot(point.x - other.center.x, point.y - other.center.y) >= (radius + other.radius) * 1.025
                    }) else { continue }
                    let frame = extent.union(CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
                    let fit = max(frame.width / aspect, frame.height)
                    let score = fit * fit + frame.width * frame.height * 0.08 + hypot(point.x, point.y) * 0.001
                    if best == nil || score < best!.2 { best = (point, frame, score) }
                }
            }
            let fallback = CGPoint(x: extent.maxX + radius * 1.04, y: 0)
            let choice = best ?? (fallback, extent.union(CGRect(x: fallback.x - radius, y: -radius, width: radius * 2, height: radius * 2)), 0)
            placed.append(.init(center: choice.0, radius: radius)); extent = choice.1
        }
        let scale = min(bounds.width / extent.width, bounds.height / extent.height)
        return placed.map {
            Circle(center: CGPoint(x: bounds.midX + ($0.center.x - extent.midX) * scale,
                                   y: bounds.midY + ($0.center.y - extent.midY) * scale), radius: $0.radius * scale)
        }
    }
}

struct DiskLeafGroup: Identifiable {
    let entries: [DiskEntry]
    var id: String { entries.count == 1 ? entries[0].url.path : "combined-small-items" }
    var bytes: Double { entries.reduce(0) { $0 + Double(max(0, $1.size)) } }
    var entry: DiskEntry? { entries.count == 1 ? entries.first : nil }

    static func make(_ entries: [DiskEntry]) -> [DiskLeafGroup] {
        let sorted = entries.filter { $0.size > 0 }.sorted {
            $0.size == $1.size ? $0.url.path < $1.url.path : $0.size > $1.size
        }
        let total = sorted.reduce(0.0) { $0 + Double($1.size) }
        var groups: [DiskLeafGroup] = []
        var tail: [DiskEntry] = []
        for entry in sorted {
            if groups.count < 24 && Double(entry.size) / total >= 0.006 {
                groups.append(.init(entries: [entry]))
            } else { tail.append(entry) }
        }
        if !tail.isEmpty { groups.append(.init(entries: tail)) }
        return groups
    }
}
