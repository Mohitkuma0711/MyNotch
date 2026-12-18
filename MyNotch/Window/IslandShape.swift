import SwiftUI

/// The island outline: concave "shoulders" that flow out of the top bezel,
/// a straight body, and soft continuous bottom corners. Both radii animate.
struct IslandShape: Shape {
    var shoulder: CGFloat
    var corner: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(shoulder, corner) }
        set {
            shoulder = newValue.first
            corner = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let s = max(0, min(shoulder, rect.width / 4, rect.height / 2))
        let c = max(0, min(corner, rect.height - s, (rect.width - 2 * s) / 2))
        // Bezier handle factor for a smooth, slightly squircle-like curve.
        let k: CGFloat = 0.62

        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Left shoulder (concave).
        p.addCurve(
            to: CGPoint(x: rect.minX + s, y: rect.minY + s),
            control1: CGPoint(x: rect.minX + s * k, y: rect.minY),
            control2: CGPoint(x: rect.minX + s, y: rect.minY + s * (1 - k))
        )
        p.addLine(to: CGPoint(x: rect.minX + s, y: rect.maxY - c))
        // Bottom-left corner (convex).
        p.addCurve(
            to: CGPoint(x: rect.minX + s + c, y: rect.maxY),
            control1: CGPoint(x: rect.minX + s, y: rect.maxY - c * (1 - k)),
            control2: CGPoint(x: rect.minX + s + c * (1 - k), y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.maxX - s - c, y: rect.maxY))
        // Bottom-right corner.
        p.addCurve(
            to: CGPoint(x: rect.maxX - s, y: rect.maxY - c),
            control1: CGPoint(x: rect.maxX - s - c * (1 - k), y: rect.maxY),
            control2: CGPoint(x: rect.maxX - s, y: rect.maxY - c * (1 - k))
        )
        p.addLine(to: CGPoint(x: rect.maxX - s, y: rect.minY + s))
        // Right shoulder.
        p.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control1: CGPoint(x: rect.maxX - s, y: rect.minY + s * (1 - k)),
            control2: CGPoint(x: rect.maxX - s * k, y: rect.minY)
        )
        p.closeSubpath()
        return p
    }
}
