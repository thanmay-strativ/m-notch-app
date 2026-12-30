import AppKit
import SwiftUI

extension Color {
    /// This color moved toward `other`: 0 is this one, 1 is `other`.
    func mixed(with other: Color, _ amount: CGFloat) -> Color {
        let first = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let second = NSColor(other).usingColorSpace(.sRGB) ?? .black
        return Color(nsColor: first.blended(withFraction: amount, of: second) ?? first)
    }

    /// Linear light values, the ones a shader mixes and lights correctly.
    var linear: SIMD4<Float> {
        let color = NSColor(self).usingColorSpace(.sRGB) ?? .black
        func value(_ component: CGFloat) -> Float { Float(pow(component, 2.2)) }
        return SIMD4(value(color.redComponent), value(color.greenComponent), value(color.blueComponent), 1)
    }
}

/// The shades a cat is lit and shaded with. Shadows lean purple and lights lean cream, never black and white,
/// so the fur stays warm and the picture stays clean at any size.
struct CatShades {
    var contour = Color.black
    var shadow = Color.black
    var light = Color.white

    init() {}

    init(top: Color, bottom: Color) {
        contour = bottom.mixed(with: Color(hex: "#2A1830"), 0.6)
        shadow = bottom.mixed(with: Color(hex: "#4B2A66"), 0.3)
        light = top.mixed(with: Color(hex: "#FFF3DC"), 0.45)
    }
}

/// Outlines for the cats: a closed shape through points, and soft puffs of fur along an edge.
enum CatShape {
    static func path(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }

    /// The outline with soft rounded bumps along it, like a cloud or a puff of fur. `length` is how far apart the
    /// bumps are and `bump` how tall each one is at that point.
    static func scalloped(_ points: [CGPoint], length: CGFloat, bump: (CGPoint) -> CGFloat) -> Path {
        guard points.count > 3 else { return path(points) }
        var perimeter: CGFloat = 0
        for index in points.indices { perimeter += distance(points[index], points[(index + 1) % points.count]) }
        let count = max(8, Int(perimeter / length))
        let even = resampled(points, count: count, perimeter: perimeter)
        let center = CGPoint(x: even.map(\.x).reduce(0, +) / CGFloat(count), y: even.map(\.y).reduce(0, +) / CGFloat(count))
        var result = Path()
        result.move(to: even[0])
        for index in even.indices {
            let from = even[index], to = even[(index + 1) % count]
            let middle = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            let chord = max(0.001, distance(from, to))
            var normal = CGPoint(x: (to.y - from.y) / chord, y: -(to.x - from.x) / chord)
            if normal.x * (middle.x - center.x) + normal.y * (middle.y - center.y) < 0 { normal = CGPoint(x: -normal.x, y: -normal.y) }
            // A quadratic curve reaches half of its control point's offset, so the bump is twice as far out.
            let reach = bump(middle) * 2
            result.addQuadCurve(to: to, control: CGPoint(x: middle.x + normal.x * reach, y: middle.y + normal.y * reach))
        }
        result.closeSubpath()
        return result
    }

    private static func distance(_ first: CGPoint, _ second: CGPoint) -> CGFloat { hypot(second.x - first.x, second.y - first.y) }

    private static func resampled(_ points: [CGPoint], count: Int, perimeter: CGFloat) -> [CGPoint] {
        var result: [CGPoint] = []
        let spacing = perimeter / CGFloat(count)
        var segment = 0
        var segmentStart: CGFloat = 0
        for index in 0..<count {
            let target = spacing * CGFloat(index)
            while true {
                let from = points[segment % points.count], to = points[(segment + 1) % points.count]
                let size = distance(from, to)
                if target <= segmentStart + size || segment > points.count * 2 {
                    let share = size > 0 ? (target - segmentStart) / size : 0
                    result.append(CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share))
                    break
                }
                segmentStart += size
                segment += 1
            }
        }
        return result
    }
}
