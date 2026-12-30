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

/// Texture, light and shadow of the cats.
extension BotEngine {
    /// Hairs on the head's surface: they fan out from the forehead and turn with the head. Already clipped to it.
    /// Only where the cat is big enough on screen for a hair to be more than a smudge.
    func drawHeadFur(_ context: GraphicsContext, radius: CGFloat) {
        guard cat.detail > 0.6 else { return }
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

    private func strokeFur(_ context: GraphicsContext, light: Path, dark: Path, radius: CGFloat) {
        let style = StrokeStyle(lineWidth: max(0.4, radius * 0.02), lineCap: .round)
        context.stroke(light, with: .color(cat.shades.light.opacity(0.3)), style: style)
        context.stroke(dark, with: .color(cat.shades.shadow.opacity(0.2)), style: style)
    }

    /// Light from above: a bright rim along the top edge and a soft shade along the bottom.
    func drawRimLight(_ context: GraphicsContext, shape: Path, radius: CGFloat, height: CGFloat) {
        drawRimLight(context, shape: shape, radius: radius, top: -height, bottom: height)
    }

    func drawRimLight(_ context: GraphicsContext, shape: Path, radius: CGFloat, top: CGFloat, bottom: CGFloat) {
        context.stroke(shape, with: .linearGradient(Gradient(stops: [.init(color: cat.shades.light.opacity(0.7), location: 0), .init(color: .clear, location: 0.38),
                                                                     .init(color: .clear, location: 0.7), .init(color: cat.shades.shadow.opacity(0.4), location: 1)]),
                                                    startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)),
                       lineWidth: max(radius * 0.1, 1.4 / cat.pixelScale))
    }

    /// Wet, glassy cat eyes: light pools at the bottom of the iris, the pupil widens with interest, and a window
    /// and a small lamp reflect in it.
    func drawCatEye(_ context: GraphicsContext, iris: (dark: Color, light: Color), width: CGFloat, height: CGFloat, ink: Color) {
        let ball = CGRect(x: -width * 0.43, y: -height * 0.42, width: width * 0.86, height: height * 0.87)
        let shape = Path(roundedRect: ball, cornerRadius: min(ball.width, ball.height) / 2)
        context.fill(shape, with: .linearGradient(Gradient(colors: [iris.dark, iris.light]),
                                                  startPoint: CGPoint(x: 0, y: ball.minY), endPoint: CGPoint(x: 0, y: ball.maxY)))
        var inside = context
        inside.clip(to: shape)
        inside.fill(Path(ellipseIn: CGRect(x: -width * 0.36, y: height * 0.08, width: width * 0.72, height: height * 0.5)),
                    with: .radialGradient(Gradient(colors: [.white.opacity(0.5), .clear]), center: CGPoint(x: 0, y: height * 0.36),
                                          startRadius: 0, endRadius: width * 0.36))
        let pupil = width * min(0.32, 0.25 + max(0, es - 1) * 0.5)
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
                      with: .radialGradient(Gradient(colors: [cat.shades.contour.opacity(Double(opacity * strength)), .clear]), center: .zero, startRadius: 0, endRadius: reach))
        }
        ellipse((pose.chest.x + pose.hip.x) / 2 + 0.1, (pose.chest.x - pose.hip.x) / 2 + 1.05, 0.26, 0.4)
        guard pose.legs > 0.3 else { return }
        for foot in [pose.frontNear, pose.frontFar, pose.backNear, pose.backFar] {
            ellipse(foot.x + 0.06, 0.3, 0.09, 0.5 * max(0, 1 + foot.y * 4))
        }
    }
}

/// Dust, glitter, hearts and loose fur around a cat, in points along the floor and above it, so it stays put while the cat walks on.
struct CatMote {
    enum Kind { case dust, glitter, fluff, heart, ring, wisp }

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
        let drag = CGFloat(pow(kind == .glitter ? 0.2 : kind == .wisp ? 0.5 : 0.06, passed))
        velocity.dx *= drag
        let gravity: CGFloat = switch kind {
        case .dust: 3
        case .fluff: -6
        case .heart: 14
        case .glitter: -16
        case .ring: 0
        case .wisp: -9
        }
        velocity.dy = velocity.dy * drag + gravity * time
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
            let reach = max(1.6, size * (1 - progress * 0.5)) * (0.7 + 0.3 * abs(sin(CGFloat(age) * 9 + spin)))
            mote.fill(Path(ellipseIn: CGRect(x: -reach * 1.5, y: -reach * 1.5, width: reach * 3, height: reach * 3)),
                      with: .radialGradient(Gradient(colors: [color.opacity(0.55), .clear]), center: .zero, startRadius: 0, endRadius: reach * 1.5))
            var star = Path()
            star.move(to: CGPoint(x: 0, y: -reach))
            for corner in 1...4 {
                let angle = -.pi / 2 + CGFloat(corner) * .pi / 2
                star.addQuadCurve(to: CGPoint(x: cos(angle) * reach, y: sin(angle) * reach), control: .zero)
            }
            // Tinted with a deeper edge and a bright core, so it shows on a light menu bar as well as on a dark one.
            mote.stroke(star, with: .color(color.mixed(with: Color(hex: "#6A3FC0"), 0.55)), style: StrokeStyle(lineWidth: max(0.5, reach * 0.14), lineJoin: .round))
            mote.fill(star, with: .color(color.mixed(with: .white, 0.25)))
            mote.fill(star.applying(CGAffineTransform(scaleX: 0.45, y: 0.45)), with: .color(.white))
        case .heart:
            mote.rotate(by: .radians(sin(CGFloat(age) * 5 + spin) * 0.3))
            mote.fill(heartShape(size: size * (0.7 + 0.3 * min(1, progress * 5))), with: .color(color))
        case .ring:
            // A magic circle on the floor: it opens fast, then glows and fades, with little runes turning round it.
            let reach = size * (0.3 + 0.7 * (1 - pow(1 - min(1, progress * 2.2), 3)))
            let flat = reach * 0.3
            mote.fill(Path(ellipseIn: CGRect(x: -reach, y: -flat, width: reach * 2, height: flat * 2)),
                      with: .radialGradient(Gradient(colors: [.clear, color.opacity(0.4)]), center: .zero, startRadius: reach * 0.2, endRadius: reach))
            mote.stroke(Path(ellipseIn: CGRect(x: -reach, y: -flat, width: reach * 2, height: flat * 2)), with: .color(color), lineWidth: max(0.8, size * 0.03))
            for index in 0..<8 {
                let angle = spin + CGFloat(index) * .pi / 4 + CGFloat(age) * 1.6
                let dot = max(0.7, size * 0.028)
                mote.fill(Path(ellipseIn: CGRect(x: cos(angle) * reach * 0.78 - dot, y: sin(angle) * flat * 0.78 - dot, width: dot * 2, height: dot * 2)),
                          with: .color(.white))
            }
        case .wisp:
            let reach = size * (1 - progress * 0.4)
            mote.translateBy(x: sin(CGFloat(age) * 2.4 + spin) * size * 0.8, y: 0)
            mote.fill(Path(ellipseIn: CGRect(x: -reach * 2, y: -reach * 2, width: reach * 4, height: reach * 4)),
                      with: .radialGradient(Gradient(colors: [color.opacity(0.7), .clear]), center: .zero, startRadius: 0, endRadius: reach * 2))
            mote.fill(Path(ellipseIn: CGRect(x: -reach * 0.4, y: -reach * 0.4, width: reach * 0.8, height: reach * 0.8)), with: .color(.white))
        case .fluff:
            mote.rotate(by: .radians(spin + sin(CGFloat(age) * 3) * 0.8))
            var tuft = Path()
            tuft.move(to: CGPoint(x: -size, y: 0))
            tuft.addQuadCurve(to: CGPoint(x: size, y: 0), control: CGPoint(x: 0, y: -size))
            mote.stroke(tuft, with: .color(color), style: StrokeStyle(lineWidth: size * 0.5, lineCap: .round))
        }
    }
}
