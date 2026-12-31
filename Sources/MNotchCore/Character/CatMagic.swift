import SwiftUI

/// The light around a cat, chosen in Settings. Everything here is a plain function of time, so nothing has to be
/// stored or updated between frames. Positions are in head radii from the point between the paws, y grows up.
enum CatMagic: String, CaseIterable, Sendable {
    case auto, fireflies, stardust, moonlight, aurora, blossom, bubbles, off

    /// The ones with something to draw. `auto` moves through them.
    static let styles: [CatMagic] = [.fireflies, .stardust, .moonlight, .aurora, .blossom, .bubbles]

    static func next(after last: CatMagic) -> CatMagic { styles.filter { $0 != last }.randomElement() ?? .fireflies }

    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    var detail: String {
        switch self {
        case .auto: return "A new surprise every minute or so"
        case .fireflies: return "Golden lights drift around the cat"
        case .stardust: return "A ring of pastel dust circles it"
        case .moonlight: return "A little moon and slow silver lights"
        case .aurora: return "Northern lights wave behind it"
        case .blossom: return "Cherry petals drift down"
        case .bubbles: return "Soap bubbles rise and pop"
        case .off: return "No lights"
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "shuffle"
        case .fireflies: return "sun.max.fill"
        case .stardust: return "sparkles"
        case .moonlight: return "moon.stars.fill"
        case .aurora: return "water.waves"
        case .blossom: return "camera.macro"
        case .bubbles: return "bubbles.and.sparkles.fill"
        case .off: return "circle.slash"
        }
    }

    var colors: [Color] {
        switch self {
        case .fireflies: return Self.gold
        case .stardust, .auto: return Self.pastel
        case .moonlight: return Self.silver
        case .aurora: return Self.northern
        case .blossom: return Self.petals
        case .bubbles: return Self.soap
        case .off: return Self.plain
        }
    }

    // Stored, because reading a hex text on every frame would cost more than drawing the light.
    private static let gold = ["#FFB627", "#FFD25E", "#FF9A3D"].map { Color(hex: $0) }
    private static let pastel = ["#FF9ECF", "#8FD0FF", "#C3A2FF", "#8FF0D2"].map { Color(hex: $0) }
    private static let silver = ["#8FB4FF", "#B9CCFF", "#9FE3FF"].map { Color(hex: $0) }
    private static let northern = ["#3DE8A8", "#35C9F0", "#A06BFF"].map { Color(hex: $0) }
    private static let petals = ["#FF9DBE", "#FFC4D8", "#FF7FA8"].map { Color(hex: $0) }
    private static let soap = ["#7FC8FF", "#D79BFF", "#7FF0E0"].map { Color(hex: $0) }
    private static let plain = [Color.white]
    private static let moon = Color(hex: "#FFF1C4")

    /// One soft light: a colored glow with a bright middle, so it shows on a light menu bar as well as a dark one.
    static func drawLight(_ context: GraphicsContext, at center: CGPoint, size: CGFloat, color: Color, opacity: CGFloat) {
        guard opacity > 0.02 else { return }
        let glow = max(1.6, size * 2.6), core = max(0.5, size * 0.55)
        var light = context
        light.opacity = context.opacity * Double(min(1, opacity))
        light.fill(Path(ellipseIn: CGRect(x: center.x - glow, y: center.y - glow, width: glow * 2, height: glow * 2)),
                   with: .radialGradient(Gradient(stops: [.init(color: color, location: 0), .init(color: color.opacity(0.4), location: 0.38),
                                                          .init(color: color.opacity(0), location: 1)]), center: center, startRadius: 0, endRadius: glow))
        light.fill(Path(ellipseIn: CGRect(x: center.x - core, y: center.y - core, width: core * 2, height: core * 2)), with: .color(.white))
    }

    /// The lights that are always there. `isFront` picks the ones before or behind the cat. The wide
    /// glows of moon and aurora stay off the desktop.
    func drawLights(_ context: GraphicsContext, radius: CGFloat, time: CGFloat, isFront: Bool, isOnDesktop: Bool = false) {
        func light(_ x: CGFloat, _ y: CGFloat, size: CGFloat, color: Int, opacity: CGFloat) {
            Self.drawLight(context, at: CGPoint(x: x * radius, y: -y * radius), size: size * radius, color: colors[color % colors.count], opacity: opacity)
        }
        switch self {
        case .off, .auto: break
        case .fireflies:
            for index in 0..<6 where (index % 2 == 1) == isFront {
                let phase = CGFloat(index) * 2.4
                // The ones in front stay beside the cat, never over its face.
                let side: CGFloat = index % 4 == 1 ? 1 : -1
                let x = isFront ? side * (1.95 + 0.4 * sin(time * 0.53 + phase)) : 2.1 * sin(time * 0.31 + phase)
                let y = 1.7 + 1.15 * sin(time * 0.43 + phase * 1.7) + 0.12 * sin(time * 1.9 + phase)
                light(x, y, size: 0.105, color: index, opacity: 0.25 + 0.75 * pow(max(0, sin(time * 1.15 + phase)), 1.5))
            }
        case .stardust:
            for index in 0..<18 {
                let angle = time * 0.55 + CGFloat(index) * 2.399
                let depth = sin(angle)
                guard (depth > 0) == isFront else { continue }
                let reach = 1.9 + 0.35 * sin(CGFloat(index) * 1.7)
                let twinkle = 0.45 + 0.55 * abs(sin(time * 1.6 + CGFloat(index) * 1.3))
                light(cos(angle) * reach, 0.95 - depth * 0.42 + cos(angle) * 0.22, size: 0.04 + 0.025 * twinkle, color: index, opacity: twinkle)
            }
        case .moonlight:
            guard !isFront else {
                for index in 0..<4 {
                    let rise = (time * 0.11 + CGFloat(index) * 0.25).truncatingRemainder(dividingBy: 1)
                    let side: CGFloat = index.isMultiple(of: 2) ? 1 : -1
                    light(side * (1.75 + 0.2 * sin(time * 0.7 + CGFloat(index))), 0.2 + rise * 2.8, size: 0.05, color: index, opacity: sin(rise * .pi))
                }
                return
            }
            let center = CGPoint(x: -1.75 * radius, y: -(2.75 + 0.07 * sin(time * 0.8)) * radius), size = 0.3 * radius
            if !isOnDesktop { context.fill(Path(ellipseIn: CGRect(x: center.x - size * 3, y: center.y - size * 3, width: size * 6, height: size * 6)),
                         with: .radialGradient(Gradient(colors: [colors[0].opacity(0.45), colors[0].opacity(0)]), center: center, startRadius: 0, endRadius: size * 3)) }
            func disc(_ middle: CGPoint, _ reach: CGFloat) -> Path { Path(ellipseIn: CGRect(x: middle.x - reach, y: middle.y - reach, width: reach * 2, height: reach * 2)) }
            let crescent = disc(center, size).subtracting(disc(CGPoint(x: center.x + size * 0.5, y: center.y - size * 0.22), size * 0.86))
            context.fill(crescent, with: .color(Self.moon))
            context.stroke(crescent, with: .color(Color.orange.opacity(0.35)), lineWidth: max(0.4, size * 0.05))
        case .aurora:
            guard !isFront else {
                for index in 0..<5 {
                    let rise = (time * 0.13 + CGFloat(index) * 0.2).truncatingRemainder(dividingBy: 1)
                    light((index.isMultiple(of: 2) ? 1 : -1) * (1.7 + 0.5 * noise(index)), 0.3 + rise * 3, size: 0.05, color: index, opacity: sin(rise * .pi))
                }
                return
            }
            guard !isOnDesktop else { return }
            // Two curtains of soft upright rays. Every ray fades out at both ends, so nothing has an edge.
            for curtain in 0..<2 {
                let phase = CGFloat(curtain) * 2.3
                for ray in 0..<26 {
                    let x = -2.6 + 5.2 * CGFloat(ray) / 25
                    let foot = 1.75 + CGFloat(curtain) * 0.35 + 0.3 * sin(x * 1.5 + time * 0.7 + phase) + 0.1 * sin(x * 3.7 - time * 1.1)
                    let height = (1.15 + 0.3 * sin(x * 2.3 + time * 0.9 + phase)) * (1 - 0.25 * abs(x) / 2.6)
                    let glow = (0.26 + 0.12 * sin(x * 5 - time * 1.6 + phase)) * (1 - pow(abs(x) / 2.6, 2))
                    let (low, high) = (CGPoint(x: x * radius, y: -foot * radius), CGPoint(x: x * radius, y: -(foot + height) * radius))
                    var line = Path()
                    line.move(to: low)
                    line.addLine(to: high)
                    context.stroke(line, with: .linearGradient(Gradient(stops: [
                        .init(color: colors[curtain].opacity(0), location: 0), .init(color: colors[curtain].opacity(Double(glow)), location: 0.22),
                        .init(color: colors[curtain + 1].opacity(Double(glow * 0.6)), location: 0.6), .init(color: colors[2].opacity(0), location: 1),
                    ]), startPoint: low, endPoint: high), lineWidth: radius * 0.42)
                }
            }
        case .blossom:
            for index in 0..<10 where (index % 2 == 1) == isFront {
                let fall = (time * (0.13 + 0.05 * noise(index)) + noise(index + 7)).truncatingRemainder(dividingBy: 1)
                // Petals in front stay beside the face.
                let home = isFront ? (index % 4 == 1 ? 1.9 : -1.9) : -2.2 + 4.4 * noise(index + 3)
                var petal = context
                petal.translateBy(x: (home + 0.4 * sin(time * 1.1 + CGFloat(index) * 2)) * radius, y: -(3.5 - 3.4 * fall) * radius)
                petal.rotate(by: .radians(time * (0.7 + noise(index)) + CGFloat(index)))
                petal.scaleBy(x: 0.45 + 0.55 * abs(cos(time * 1.7 + CGFloat(index))), y: 1)
                petal.opacity = context.opacity * Double(min(1, sin(fall * .pi) * 2.5))
                let size = radius * (0.15 + 0.06 * noise(index + 5))
                let shape = Path { path in
                    path.move(to: CGPoint(x: 0, y: size))
                    path.addCurve(to: CGPoint(x: 0, y: -size * 0.7), control1: CGPoint(x: -size * 1.2, y: size * 0.3), control2: CGPoint(x: -size * 0.8, y: -size))
                    path.addCurve(to: CGPoint(x: 0, y: size), control1: CGPoint(x: size * 0.8, y: -size), control2: CGPoint(x: size * 1.2, y: size * 0.3))
                }
                petal.fill(shape, with: .linearGradient(Gradient(colors: [colors[1], colors[index % 2 * 2]]), startPoint: CGPoint(x: 0, y: -size), endPoint: CGPoint(x: 0, y: size)))
            }
        case .bubbles:
            for index in 0..<8 where (index % 2 == 1) == isFront {
                let rise = (time * (0.11 + 0.05 * noise(index)) + noise(index + 2)).truncatingRemainder(dividingBy: 1)
                let pop = smooth((rise - 0.93) / 0.07), size = radius * (0.13 + 0.15 * noise(index + 4)) * smooth(rise / 0.08) * (1 + pop * 0.5)
                let home = isFront ? (index % 4 == 1 ? 2.0 : -2.0) : -2.1 + 4.2 * noise(index + 6)
                var bubble = context
                bubble.translateBy(x: (home + 0.22 * sin(time * 1.3 + CGFloat(index) * 1.7)) * radius, y: -(0.2 + 3 * rise) * radius)
                bubble.opacity = context.opacity * Double(1 - pop)
                let ball = Path(ellipseIn: CGRect(x: -size, y: -size, width: size * 2, height: size * 2))
                bubble.fill(ball, with: .radialGradient(Gradient(colors: [colors[index % 3].opacity(0.05), colors[index % 3].opacity(0.45)]), center: .zero, startRadius: size * 0.4, endRadius: size))
                bubble.stroke(ball, with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: -size, y: -size), endPoint: CGPoint(x: size, y: size)), lineWidth: max(0.6, size * 0.09))
                bubble.fill(Path(ellipseIn: CGRect(x: -size * 0.6, y: -size * 0.65, width: size * 0.42, height: size * 0.32)), with: .color(.white.opacity(0.9)))
            }
        }
    }

    /// Two comets that spiral around the cat with long tails, passing behind it and before it. `strength` fades them.
    func drawComets(_ context: GraphicsContext, radius: CGFloat, time: CGFloat, strength: CGFloat, isFront: Bool) {
        guard self != .off, strength > 0.02 else { return }
        for comet in 0..<2 {
            func place(_ moment: CGFloat) -> (point: CGPoint, depth: CGFloat) {
                let angle = moment * 4.6 + CGFloat(comet) * .pi, depth = sin(angle)
                return (CGPoint(x: cos(angle) * 1.95 * radius, y: -(1.6 + 1.15 * sin(moment * 1.7 + CGFloat(comet) * 1.4) - depth * 0.35) * radius), depth)
            }
            let color = colors[comet % colors.count]
            let head = place(time)
            var from = head
            for step in 1...18 {
                let to = place(time - CGFloat(step) * 0.028)
                defer { from = to }
                guard (to.depth > 0) == isFront else { continue }
                let left = 1 - CGFloat(step) / 19
                var link = Path()
                link.move(to: from.point)
                link.addLine(to: to.point)
                context.stroke(link, with: .color(color.opacity(Double(strength * left * 0.4))), style: StrokeStyle(lineWidth: max(1, radius * 0.2 * left), lineCap: .butt))
                context.stroke(link, with: .color(.white.opacity(Double(strength * left * left * 0.9))), style: StrokeStyle(lineWidth: max(0.5, radius * 0.06 * left), lineCap: .butt))
            }
            if (head.depth > 0) == isFront { Self.drawLight(context, at: head.point, size: radius * 0.13, color: color, opacity: strength) }
        }
    }

    /// Ribbons of light that stream out behind a walking cat.
    func drawTrail(_ context: GraphicsContext, radius: CGFloat, time: CGFloat, facing: CGFloat, strength: CGFloat) {
        guard self != .off, strength > 0.05 else { return }
        for ribbon in 0..<3 {
            var path = Path()
            for step in 0...12 {
                let along = CGFloat(step) / 12
                let wave = sin(time * 4 - along * 5 + CGFloat(ribbon) * 1.3) * 0.2 * along
                let point = CGPoint(x: -facing * (0.7 + along * 2.1) * radius, y: -(0.75 + CGFloat(ribbon) * 0.32 + wave) * radius)
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            let color = colors[ribbon % colors.count]
            context.stroke(path, with: .linearGradient(Gradient(colors: [color.opacity(Double(strength * 0.75)), color.opacity(0)]),
                                                       startPoint: CGPoint(x: -facing * 0.8 * radius, y: 0), endPoint: CGPoint(x: -facing * 2.8 * radius, y: 0)),
                           style: StrokeStyle(lineWidth: max(0.8, radius * 0.06), lineCap: .round, lineJoin: .round))
        }
    }
}
