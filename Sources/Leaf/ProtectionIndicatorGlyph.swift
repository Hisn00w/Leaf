import SwiftUI

/// Vector rendition of the macOS 27.3+ System & App Protection Override indicator:
/// three stacked isometric layers with matched outer width and a pointer arrow
/// cleanly cut out on the lower right, on a transparent background.
struct ProtectionIndicatorGlyph: View {
    var isWhite: Bool = false

    static let indicatorBlue = Color(red: 0.08, green: 0.56, blue: 1.0)
    static let indicatorBlueLight = Color(red: 0.22, green: 0.68, blue: 1.0)

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let origin = CGPoint(
                x: (size.width - side) / 2,
                y: (size.height - side) / 2
            )
            let shading: GraphicsContext.Shading = isWhite
                ? .color(.white)
                : .linearGradient(
                    Gradient(colors: [Self.indicatorBlueLight, Self.indicatorBlue]),
                    startPoint: CGPoint(x: origin.x + side * 0.5, y: origin.y + side * 0.08),
                    endPoint: CGPoint(x: origin.x + side * 0.5, y: origin.y + side * 0.92)
                )

            let targetHalfW: CGFloat = 0.39
            let slope: CGFloat = 0.50
            let strokeRatio: CGFloat = 0.098
            let chevronHalfW = targetHalfW - strokeRatio / 2
            let chevronDrop = chevronHalfW * slope

            let topLayer = Self.equalWidthDiamondPath(
                in: origin,
                side: side,
                centerY: 0.275,
                targetHalfW: targetHalfW,
                slope: slope,
                cornerRadiusRatio: 0.052
            )
            let middleLayer = Self.chevronPath(
                in: origin,
                side: side,
                yOffset: 0.445,
                halfW: chevronHalfW,
                drop: chevronDrop
            )
            let bottomLayer = Self.chevronPath(
                in: origin,
                side: side,
                yOffset: 0.605,
                halfW: chevronHalfW,
                drop: chevronDrop
            )
            let cursor = Self.cursorPath(in: origin, side: side)
            let layerStroke = StrokeStyle(lineWidth: side * strokeRatio, lineCap: .round, lineJoin: .round)
            let cutoutStroke = StrokeStyle(lineWidth: side * 0.115, lineCap: .round, lineJoin: .round)

            context.drawLayer { layer in
                layer.fill(topLayer, with: shading)
                layer.stroke(middleLayer, with: shading, style: layerStroke)
                layer.stroke(bottomLayer, with: shading, style: layerStroke)

                layer.blendMode = .destinationOut
                layer.fill(cursor, with: .color(.black))
                layer.stroke(cursor, with: .color(.black), style: cutoutStroke)
            }

            context.fill(cursor, with: shading)
        }
        .aspectRatio(1, contentMode: .fit)
        .shadow(
            color: isWhite ? Color.black.opacity(0.28) : .clear,
            radius: isWhite ? 2.2 : 0,
            x: 0,
            y: isWhite ? 0.8 : 0
        )
        .animation(.easeInOut(duration: 0.2), value: isWhite)
        .accessibilityHidden(true)
    }

    private static func point(_ x: CGFloat, _ y: CGFloat, in origin: CGPoint, side: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + x * side, y: origin.y + y * side)
    }

    /// Computes vertices so the rounded left/right arcs land at the exact same
    /// horizontal bounds as the rounded chevron caps below.
    private static func equalWidthDiamondPath(
        in origin: CGPoint,
        side: CGFloat,
        centerY: CGFloat,
        targetHalfW: CGFloat,
        slope: CGFloat,
        cornerRadiusRatio: CGFloat
    ) -> Path {
        let sinHalfAngle = slope / hypot(1, slope)
        let horizontalPullback = cornerRadiusRatio * (1 / sinHalfAngle - 1)
        let vertexHalfW = targetHalfW + horizontalPullback
        let vertexHalfH = vertexHalfW * slope
        let vertices = [
            point(0.50, centerY - vertexHalfH, in: origin, side: side),
            point(0.50 + vertexHalfW, centerY, in: origin, side: side),
            point(0.50, centerY + vertexHalfH, in: origin, side: side),
            point(0.50 - vertexHalfW, centerY, in: origin, side: side)
        ]
        return roundedPolygon(vertices: vertices, radius: side * cornerRadiusRatio)
    }

    private static func chevronPath(
        in origin: CGPoint,
        side: CGFloat,
        yOffset: CGFloat,
        halfW: CGFloat,
        drop: CGFloat
    ) -> Path {
        var path = Path()
        let left = point(0.50 - halfW, yOffset, in: origin, side: side)
        let center = point(0.50, yOffset + drop, in: origin, side: side)
        let right = point(0.50 + halfW, yOffset, in: origin, side: side)
        path.move(to: left)
        path.addLine(to: center)
        path.addLine(to: right)
        return path
    }

    private static func cursorPath(in origin: CGPoint, side: CGFloat) -> Path {
        let vertices = [
            point(0.525, 0.415, in: origin, side: side),
            point(0.825, 0.67, in: origin, side: side),
            point(0.695, 0.695, in: origin, side: side),
            point(0.765, 0.86, in: origin, side: side),
            point(0.695, 0.895, in: origin, side: side),
            point(0.625, 0.73, in: origin, side: side),
            point(0.525, 0.815, in: origin, side: side)
        ]
        return roundedPolygon(vertices: vertices, radius: side * 0.022)
    }

    private static func roundedPolygon(vertices: [CGPoint], radius: CGFloat) -> Path {
        var path = Path()
        guard vertices.count >= 3 else { return path }
        let count = vertices.count
        let start = CGPoint(
            x: (vertices[count - 1].x + vertices[0].x) / 2,
            y: (vertices[count - 1].y + vertices[0].y) / 2
        )
        path.move(to: start)
        for index in 0..<count {
            let current = vertices[index]
            let next = vertices[(index + 1) % count]
            path.addArc(tangent1End: current, tangent2End: next, radius: radius)
        }
        path.closeSubpath()
        return path
    }
}

struct ProtectionIndicatorBadge: View {
    var size: CGFloat = 42
    var isWhite: Bool = false

    var body: some View {
        ProtectionIndicatorGlyph(isWhite: isWhite)
            .frame(width: size * 0.78, height: size * 0.78)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
