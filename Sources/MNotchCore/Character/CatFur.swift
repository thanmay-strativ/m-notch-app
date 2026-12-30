import QuartzCore
import SwiftUI

/// One short hair, placed once and then moved with the head or body it grows on.
private struct Hair {
    let height: CGFloat     // -1 bottom, 1 top
    let across: CGFloat     // longitude on the head, -1 to 1 on the body
    let length: CGFloat
    let isLight: Bool

    /// Evenly spread but not in rows: a golden-ratio sequence needs no random numbers, so fur never flickers.
    static func coat(count: Int, width: CGFloat) -> [Hair] {
        (0..<count).map { index in
            let step = CGFloat(index) + 0.5
            let spread = (step * 0.618034).truncatingRemainder(dividingBy: 1)
            let jitter = (step * 0.7548777).truncatingRemainder(dividingBy: 1)
            return Hair(height: 0.95 - 1.85 * step / CGFloat(count), across: (spread * 2 - 1) * width,
                        length: 0.7 + jitter * 0.6, isLight: index % 3 != 0)
        }
    }
}

private let headCoat = Hair.coat(count: 150, width: 1.35)
private let bodyCoat = Hair.coat(count: 90, width: 0.95)

/// Texture, light and shadow of the cats.
extension BotEngine {
    /// Hairs on the head's surface: they fan out from the forehead and turn with the head. Already clipped to it.
    func drawHeadFur(_ context: GraphicsContext, radius: CGFloat) {
        guard radius > 14 else { return }
        let head = MochiH(R: radius, yaw: yaw, pitch: pitch)
        var light = Path(), dark = Path()
        for hair in headCoat {
            let root = mProj(head, mSurf(hair.height, hair.across))
            guard root.z > 0.12 else { continue }
            let tip = mProj(head, mSurf(max(-0.98, hair.height - 0.13 * hair.length), hair.across * 1.07))
            if hair.isLight {
                light.move(to: CGPoint(x: root.x, y: root.y))
                light.addLine(to: CGPoint(x: tip.x, y: tip.y))
            } else {
                dark.move(to: CGPoint(x: root.x, y: root.y))
                dark.addLine(to: CGPoint(x: tip.x, y: tip.y))
            }
        }
        strokeFur(context, light: light, dark: dark, radius: radius)
    }

    /// Hairs along the body, combed toward the tail. `context` is centered on the body and clipped to it.
    func drawBodyFur(_ context: GraphicsContext, width: CGFloat, height: CGFloat, radius: CGFloat) {
        guard radius > 14 else { return }
        var light = Path(), dark = Path()
        for hair in bodyCoat {
            let root = CGPoint(x: hair.across * width, y: -hair.height * height)
            let tip = CGPoint(x: root.x - radius * 0.12 * hair.length, y: root.y + radius * 0.05)
            if hair.isLight { light.move(to: root); light.addLine(to: tip) } else { dark.move(to: root); dark.addLine(to: tip) }
        }
        strokeFur(context, light: light, dark: dark, radius: radius)
    }

    private func strokeFur(_ context: GraphicsContext, light: Path, dark: Path, radius: CGFloat) {
        let style = StrokeStyle(lineWidth: max(0.4, radius * 0.02), lineCap: .round)
        context.stroke(light, with: .color(.white.opacity(0.16)), style: style)
        context.stroke(dark, with: .color(.black.opacity(0.1)), style: style)
    }

    /// An outline made of soft locks of fur instead of a smooth line. `outline` gives the point at an angle and how far
    /// the lock there sticks out, as a share of `reach`. Locks hang down a little and stir, so the coat looks soft.
    func fluffyPath(locks: Int, reach: CGFloat, sway: CGFloat, outline: (CGFloat) -> (point: CGPoint, length: CGFloat)) -> Path {
        let time = CGFloat(CACurrentMediaTime())
        let turn = 2 * CGFloat.pi / CGFloat(locks)
        var path = Path()
        path.move(to: outline(-.pi / 2).point)
        // Down one side and back up the other in one line, with the locks on both sides pointing down.
        for side: CGFloat in [1, -1] {
            for step in 0..<(locks / 2) {
                let lock = side > 0 ? step : locks / 2 - 1 - step
                let start = -CGFloat.pi / 2 + side * CGFloat(lock) * turn
                let from = outline(start), middle = outline(start + side * turn * 0.62), to = outline(start + side * turn)
                let jitter = 0.75 + 0.5 * (CGFloat(lock) * 0.618034 + (side > 0 ? 0 : 0.3)).truncatingRemainder(dividingBy: 1)
                let stir = 1 + sway * 0.12 * sin(time * 1.9 + CGFloat(lock) * 0.9)
                let size = to.length * reach * jitter * stir
                let distance = max(0.001, hypot(middle.point.x, middle.point.y))
                let out = CGPoint(x: middle.point.x / distance, y: middle.point.y / distance)
                let tip = CGPoint(x: to.point.x + out.x * size, y: to.point.y + out.y * size + size * 0.35)
                let bulge = CGPoint(x: middle.point.x + out.x * size * 0.95, y: middle.point.y + out.y * size * 0.95)
                if side > 0 {
                    path.addQuadCurve(to: tip, control: bulge)
                    path.addLine(to: to.point)
                } else {
                    path.addLine(to: tip)
                    path.addQuadCurve(to: from.point, control: bulge)
                }
            }
        }
        path.closeSubpath()
        return path
    }

    /// A soft bib over the collar's lower edge and chest.
    func drawChestRuff(_ context: GraphicsContext, at neck: CGPoint, radius: CGFloat) {
        var ruff = context
        ruff.translateBy(x: neck.x, y: neck.y + radius * 0.14)
        let shape = fluffyPath(locks: 16, reach: radius, sway: 1) { angle in
            (CGPoint(x: cos(angle) * radius * 0.36, y: sin(angle) * radius * 0.24), 0.05 + 0.13 * max(0, sin(angle)))
        }
        let color = design.coat.muzzle ?? bodyTop
        ruff.fill(shape, with: .color(color))
        ruff.fill(shape, with: .linearGradient(Gradient(colors: [.black.opacity(0.2), .clear]), startPoint: CGPoint(x: 0, y: -radius * 0.2), endPoint: CGPoint(x: 0, y: radius * 0.16)))
    }

    /// Light from above: a bright rim along the top edge and a soft shade under the chin.
    func drawRimLight(_ context: GraphicsContext, shape: Path, radius: CGFloat, height: CGFloat) {
        context.stroke(shape, with: .linearGradient(Gradient(stops: [.init(color: .white.opacity(0.42), location: 0), .init(color: .clear, location: 0.38),
                                                                     .init(color: .clear, location: 0.7), .init(color: .black.opacity(0.22), location: 1)]),
                                                    startPoint: CGPoint(x: 0, y: -height), endPoint: CGPoint(x: 0, y: height)),
                       lineWidth: radius * 0.11)
    }

    /// Wet, glassy cat eyes: light pools at the bottom of the iris, the pupil widens with interest, and a window
    /// and a small lamp reflect in it.
    func drawCatEye(_ context: GraphicsContext, iris: (dark: Color, light: Color), width: CGFloat, height: CGFloat, ink: Color) {
        let ball = CGRect(x: -width * 0.39, y: -height * 0.38, width: width * 0.78, height: height * 0.8)
        let shape = Path(roundedRect: ball, cornerRadius: min(ball.width, ball.height) / 2)
        context.fill(shape, with: .linearGradient(Gradient(colors: [iris.dark, iris.light]),
                                                  startPoint: CGPoint(x: 0, y: ball.minY), endPoint: CGPoint(x: 0, y: ball.maxY)))
        var inside = context
        inside.clip(to: shape)
        inside.fill(Path(ellipseIn: CGRect(x: -width * 0.36, y: height * 0.08, width: width * 0.72, height: height * 0.5)),
                    with: .radialGradient(Gradient(colors: [.white.opacity(0.5), .clear]), center: CGPoint(x: 0, y: height * 0.36),
                                          startRadius: 0, endRadius: width * 0.36))
        let pupil = width * min(0.27, 0.2 + max(0, es - 1) * 0.5)
        inside.fill(Path(ellipseIn: CGRect(x: -pupil, y: height * 0.02 - pupil * 1.2, width: pupil * 2, height: pupil * 2.4)), with: .color(ink))
        inside.fill(Path(ellipseIn: CGRect(x: -width * 0.4, y: -height * 0.52, width: width * 0.8, height: height * 0.32)), with: .color(.black.opacity(0.3)))
        var window = context
        window.rotate(by: .radians(-0.2))
        let glint = CGRect(x: -width * 0.3, y: -height * 0.34, width: width * 0.27, height: height * 0.3)
        window.fill(Path(roundedRect: glint, cornerRadius: glint.width * 0.42), with: .color(.white.opacity(0.96)))
        context.fill(Path(ellipseIn: CGRect(x: width * 0.1, y: height * 0.14, width: width * 0.15, height: width * 0.15)), with: .color(.white.opacity(0.85)))
    }

    /// Soft shade under the body and a small dark one under each paw that is down.
    func drawFloorShadow(_ context: GraphicsContext, pose: CatPose, radius: CGFloat, facing: CGFloat, strength: CGFloat) {
        var floor = context
        floor.scaleBy(x: facing, y: 1)
        func ellipse(_ center: CGFloat, _ halfWidth: CGFloat, _ halfHeight: CGFloat, _ opacity: CGFloat) {
            var spot = floor
            spot.translateBy(x: center * radius, y: 0)
            spot.scaleBy(x: 1, y: halfHeight / halfWidth)
            let reach = halfWidth * radius
            spot.fill(Path(ellipseIn: CGRect(x: -reach, y: -reach, width: reach * 2, height: reach * 2)),
                      with: .radialGradient(Gradient(colors: [.black.opacity(Double(opacity * strength)), .clear]), center: .zero, startRadius: 0, endRadius: reach))
        }
        ellipse(pose.body.x + 0.25, pose.bodySize.width + 0.75, 0.24, 0.34)
        guard pose.legs > 0.3 else { return }
        for foot in [pose.frontNear, pose.frontFar, pose.backNear, pose.backFar] {
            ellipse(foot.x + 0.03, 0.32, 0.09, 0.45 * max(0, 1 + foot.y * 4))
        }
    }
}

/// Dust, glitter, hearts and loose fur around a cat, in points along the floor and above it, so it stays put while the cat walks on.
struct CatMote {
    enum Kind { case dust, glitter, fluff, heart }

    let kind: Kind
    var position: CGPoint
    var velocity: CGVector
    var age: TimeInterval = 0
    let life: TimeInterval
    let size: CGFloat
    let spin: CGFloat
    let color: Color

    static let glitterColors = ["#FFE08A", "#FFB8D2", "#A9E4FF", "#D5C2FF"].map { Color(hex: $0) }

    mutating func move(_ passed: TimeInterval) {
        let time = CGFloat(passed)
        age += passed
        position.x += velocity.dx * time
        position.y += velocity.dy * time
        let drag = CGFloat(pow(kind == .glitter ? 0.2 : 0.06, passed))
        velocity.dx *= drag
        velocity.dy = velocity.dy * drag + (kind == .dust ? 3 : kind == .fluff ? -6 : kind == .heart ? 14 : -16) * time
    }

    func draw(_ context: GraphicsContext, at point: CGPoint) {
        let progress = CGFloat(age / life)
        var mote = context
        mote.translateBy(x: point.x, y: point.y)
        mote.opacity = Double(min(1, progress * 8) * (1 - progress))
        switch kind {
        case .dust:
            let reach = size * (0.6 + progress)
            mote.fill(Path(ellipseIn: CGRect(x: -reach, y: -reach, width: reach * 2, height: reach * 2)),
                      with: .radialGradient(Gradient(colors: [color.opacity(0.75), color.opacity(0)]), center: .zero, startRadius: 0, endRadius: reach))
        case .glitter:
            let reach = size * (1 - progress * 0.5) * (0.7 + 0.3 * abs(sin(CGFloat(age) * 9 + spin)))
            mote.fill(Path(ellipseIn: CGRect(x: -reach * 1.5, y: -reach * 1.5, width: reach * 3, height: reach * 3)),
                      with: .radialGradient(Gradient(colors: [color.opacity(0.55), .clear]), center: .zero, startRadius: 0, endRadius: reach * 1.5))
            var star = Path()
            star.move(to: CGPoint(x: 0, y: -reach))
            for corner in 1...4 {
                let angle = -.pi / 2 + CGFloat(corner) * .pi / 2
                star.addQuadCurve(to: CGPoint(x: cos(angle) * reach, y: sin(angle) * reach), control: .zero)
            }
            mote.fill(star, with: .color(.white))
        case .heart:
            mote.rotate(by: .radians(sin(CGFloat(age) * 5 + spin) * 0.3))
            mote.fill(heartShape(size: size * (0.7 + 0.3 * min(1, progress * 5))), with: .color(color))
        case .fluff:
            mote.rotate(by: .radians(spin + sin(CGFloat(age) * 3) * 0.8))
            var tuft = Path()
            tuft.move(to: CGPoint(x: -size, y: 0))
            tuft.addQuadCurve(to: CGPoint(x: size, y: 0), control: CGPoint(x: 0, y: -size))
            mote.stroke(tuft, with: .color(color), style: StrokeStyle(lineWidth: size * 0.5, lineCap: .round))
        }
    }
}
