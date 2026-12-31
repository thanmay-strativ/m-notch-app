import SwiftUI

/// What a click does: one of these at random, never the same twice in a row. A third quick click casts them all.
/// Like `CatMagic`, everything drawn here is a plain function of the spell's age, in head radii, y up from the floor.
/// It fades out before the edge of `CatCanvas`, so nothing is ever cut off.
enum CatSpell: CaseIterable {
    case firework, butterflies, levitate, vanish, hearts, starfall

    var length: CGFloat {
        switch self {
        case .firework: return 1.9
        case .butterflies: return 2.4
        case .levitate: return 2.2
        case .vanish: return 1.3
        case .hearts: return 2
        case .starfall: return 1.8
        }
    }

    static func next(after last: CatSpell?) -> CatSpell { allCases.filter { $0 != last }.randomElement() ?? .firework }

    /// How much of the cat shows: it melts into light and comes back in a flash.
    func presence(age: CGFloat) -> CGFloat {
        guard self == .vanish else { return 1 }
        return age < 0.6 ? max(0, 1 - age / 0.22) : min(1, (age - 0.6) / 0.16)
    }

    /// How high the cat floats, or nil when it stands on its own paws.
    func float(age: CGFloat) -> CGFloat? {
        guard self == .levitate, age < 1.6 else { return nil }
        return 0.5 * smooth(age / 0.5) + 0.06 * sin(age * 6)
    }

    @MainActor func draw(_ context: GraphicsContext, radius: CGFloat, age: CGFloat, colors: [Color], isFront: Bool) {
        let fade = min(1, (length - age) / 0.35)
        guard age >= 0, fade > 0 else { return }
        var layer = context
        layer.opacity = context.opacity * Double(fade)
        func spot(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * radius, y: -y * radius) }
        func color(_ index: Int) -> Color { colors[index % colors.count] }
        func light(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ index: Int, _ opacity: CGFloat) {
            CatMagic.drawLight(layer, at: spot(x, y), size: size * radius, color: color(index), opacity: opacity)
        }
        /// A streak that thins out toward its tail.
        func streak(from tail: CGPoint, to head: CGPoint, width: CGFloat, _ index: Int, _ opacity: CGFloat) {
            var line = Path()
            line.move(to: tail)
            line.addLine(to: head)
            layer.stroke(line, with: .linearGradient(Gradient(colors: [color(index).opacity(0), color(index).opacity(Double(opacity))]), startPoint: tail, endPoint: head),
                         style: StrokeStyle(lineWidth: max(0.8, width * radius), lineCap: .round))
        }

        switch self {
        case .firework:
            // One rocket climbs behind the cat, then three shells open and their sparks sink.
            guard !isFront else { return }
            if age < 0.32 {
                let height = 1 + 2.05 * smooth(age / 0.32)
                streak(from: spot(0, height - 0.9), to: spot(0, height), width: 0.09, 0, 1)
                light(0, height, 0.12, 0, 1)
            }
            let shells: [(x: CGFloat, y: CGFloat, at: CGFloat)] = [(0, 3.05, 0.3), (-1.75, 2.6, 0.55), (1.75, 2.75, 0.75)]
            for (shell, place) in shells.enumerated() {
                let since = age - place.at
                guard since > 0, since < 1.1 else { continue }
                let bloom = 1 - pow(1 - min(1, since / 1.1), 3), left = 1 - since / 1.1
                light(place.x, place.y, 0.3 * left, shell, left * left)
                for spark in 0..<16 {
                    let angle = CGFloat(spark) / 16 * 2 * .pi + CGFloat(shell), reach = 0.9 * (0.75 + 0.25 * noise(spark + shell * 20))
                    func at(_ amount: CGFloat, _ fall: CGFloat) -> CGPoint { spot(place.x + cos(angle) * reach * amount, place.y + sin(angle) * reach * amount - fall) }
                    streak(from: at(bloom * 0.62, since * since * 0.2), to: at(bloom, since * since * 0.45), width: 0.075, shell + spark % 2, min(1, left * 1.6))
                }
            }
        case .butterflies:
            for index in 0..<7 where (index % 2 == 0) == isFront {
                let since = age - CGFloat(index) * 0.07
                guard since > 0 else { continue }
                let angle = CGFloat(index) * 2.4 + since * 1.5, reach = 0.9 + 1.2 * smooth(since / 1.2)
                let size = (0.17 + 0.07 * noise(index)) * smooth(since / 0.25)
                BotEngine.drawButterfly(layer, at: spot(cos(angle) * reach, 1.3 + since * 0.75 + sin(angle * 1.4) * 0.5), size: size * radius,
                                        time: since + CGFloat(index), colors: [color(index), color(index + 1)])
            }
        case .levitate:
            // A glow from the floor, and rings that rise through it.
            let strength = smooth(age / 0.3) * (1 - smooth((age - 1.5) / 0.5))
            if !isFront {
                for (wide, tall, glow) in [(CGFloat(2.1), CGFloat(0.3), CGFloat(0.9)), (1.9, 1.75, 0.55)] {
                    var beam = layer
                    beam.translateBy(x: 0, y: -(tall > 1 ? tall : 0) * radius)
                    beam.scaleBy(x: wide, y: tall)
                    beam.fill(Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)),
                              with: .radialGradient(Gradient(colors: [color(0).opacity(Double(glow * strength)), color(0).opacity(0)]), center: .zero, startRadius: 0, endRadius: radius))
                }
            }
            for ring in 0..<3 {
                let rise = (age * 0.75 + CGFloat(ring) / 3).truncatingRemainder(dividingBy: 1)
                let half = Path { path in
                    path.addArc(center: .zero, radius: (1.25 + 0.45 * rise) * radius, startAngle: .degrees(isFront ? 0 : 180), endAngle: .degrees(isFront ? 180 : 360), clockwise: false)
                }
                var tilted = layer
                tilted.translateBy(x: 0, y: -rise * 3 * radius)
                tilted.scaleBy(x: 1, y: 0.26)
                tilted.stroke(half, with: .color(color(ring).opacity(Double(0.35 * strength * sin(rise * .pi)))), lineWidth: radius * 0.24)
                tilted.stroke(half, with: .color(.white.opacity(Double(0.9 * strength * sin(rise * .pi)))), lineWidth: radius * 0.06)
            }
        case .vanish:
            // The cat falls apart into lights that whirl inward, and a flash puts it back together.
            for index in 0..<26 where (index % 2 == 0) == isFront {
                let gather = smooth(age / 0.62), angle = CGFloat(index) * 2.399 + age * 7
                let reach = (0.35 + 1.7 * noise(index)) * (age < 0.62 ? sin(gather * .pi) * 0.9 + 0.1 * (1 - gather) : 1.2 * smooth((age - 0.62) / 0.5))
                light(cos(angle) * reach, 1.5 + sin(angle) * reach * 0.7 + (noise(index + 40) - 0.5) * 1.6 * (1 - gather), 0.09, index, min(1, age * 8) * (1 - smooth((age - 0.8) / 0.4)))
            }
            if isFront, age > 0.55 { light(0, 1.5, 0.9 * (1 - smooth((age - 0.55) / 0.4)), 0, 1 - smooth((age - 0.55) / 0.4)) }
        case .hearts:
            // Two strands of hearts wind up around the cat.
            for index in 0..<14 {
                let since = age - CGFloat(index / 2) * 0.13
                guard since > 0, since < 1.25 else { continue }
                let angle = since * 4.4 + (index % 2 == 0 ? 0 : .pi)
                guard (sin(angle) > 0) == isFront else { continue }
                let left = 1 - since / 1.25
                let center = spot(cos(angle) * (1.7 - 0.5 * since), 0.3 + since * 2.7)
                CatMagic.drawLight(layer, at: center, size: radius * 0.16, color: Self.heartGlow, opacity: left * 0.7)
                var heart = layer
                heart.translateBy(x: center.x, y: center.y)
                heart.rotate(by: .radians(cos(angle) * 0.35))
                heart.opacity *= Double(min(1, left * 3))
                heart.fill(heartShape(size: radius * (0.2 + 0.09 * noise(index)) * smooth(since / 0.15)), with: .color(index % 2 == 0 ? Self.heartRed : Self.heartPink))
            }
        case .starfall:
            for index in 0..<9 where (index % 3 == 0) == isFront {
                let flight = (age - CGFloat(index) * 0.11) / 0.55
                guard flight > 0, flight < 1 else { continue }
                let startX = -1.2 + 3.6 * noise(index), startY = 4.1 - 0.5 * noise(index + 9)
                func at(_ share: CGFloat) -> CGPoint { spot(startX - 1.7 * share, startY - 3.4 * share) }
                let shine = sin(flight * .pi)
                streak(from: at(max(0, flight - 0.35)), to: at(flight), width: 0.08, index, shine)
                CatMagic.drawLight(layer, at: at(flight), size: radius * 0.12, color: color(index), opacity: shine)
            }
        }
    }

    /// The answer to every click, at once: a wave of light on the floor and a puff of sparks where the cat was touched.
    static func drawTouch(_ context: GraphicsContext, radius: CGFloat, age: CGFloat, colors: [Color]) {
        let progress = age / 0.55
        guard progress >= 0, progress < 1 else { return }
        let spread = 1 - pow(1 - progress, 3), left = 1 - progress
        var floor = context
        floor.scaleBy(x: 1, y: 0.24)
        for (delay, width) in [(CGFloat(0), CGFloat(0.2)), (0.25, 0.1)] {
            let reach = max(0, spread - delay) * 2.7 * radius
            guard reach > 0 else { continue }
            floor.stroke(Path(ellipseIn: CGRect(x: -reach, y: -reach, width: reach * 2, height: reach * 2)), with: .color(colors[0].opacity(Double(left * 0.8))), lineWidth: width * radius * left * 2)
        }
        for index in 0..<12 {
            let angle = CGFloat(index) / 12 * 2 * .pi, reach = (0.9 + 1.2 * spread + 0.2 * noise(index)) * radius
            CatMagic.drawLight(context, at: CGPoint(x: cos(angle) * reach, y: -1.5 * radius + sin(angle) * reach * 0.85), size: radius * 0.08 * left, color: colors[index % colors.count], opacity: left)
        }
    }

    private static let heartRed = Color(hex: "#FF4D7D"), heartPink = Color(hex: "#FF9CC2"), heartGlow = Color(hex: "#FF7DA8")
}

/// 0 to 1 with a soft start and end.
func smooth(_ value: CGFloat) -> CGFloat {
    let share = max(0, min(1, value))
    return share * share * (3 - 2 * share)
}

/// A number from 0 to 1 that looks random and is always the same for the same index.
func noise(_ index: Int) -> CGFloat {
    let value = sin(CGFloat(index) * 127.1 + 11.7) * 43758.5453
    return value - floor(value)
}
