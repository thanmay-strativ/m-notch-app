import QuartzCore
import SwiftUI

/// Eyes and shadow of the cats.
extension BotEngine {
    /// Wet, glassy cat eyes: light pools at the bottom of the iris, the pupil widens with interest, and a window
    /// and a small lamp reflect in it.
    func drawCatEye(_ context: GraphicsContext, iris: (dark: Color, light: Color), width: CGFloat, height: CGFloat, ink: Color) {
        // A thin lid line below, a thicker one above, like lashes.
        let ball = CGRect(x: -width * 0.46, y: -height * 0.435, width: width * 0.92, height: height * 0.915)
        let shape = Path(roundedRect: ball, cornerRadius: min(ball.width, ball.height) / 2)
        context.fill(shape, with: .linearGradient(Gradient(colors: [iris.dark, iris.light]),
                                                  startPoint: CGPoint(x: 0, y: ball.minY), endPoint: CGPoint(x: 0, y: ball.maxY)))
        var inside = context
        inside.clip(to: shape)
        // The rim of an iris is darker, which makes the eye look round.
        inside.fill(shape, with: .radialGradient(Gradient(stops: [.init(color: .clear, location: 0.62), .init(color: iris.dark.opacity(0.75), location: 1)]),
                                                 center: CGPoint(x: 0, y: height * 0.02), startRadius: 0, endRadius: height * 0.5))
        inside.fill(Path(ellipseIn: CGRect(x: -width * 0.4, y: height * 0.04, width: width * 0.8, height: height * 0.5)),
                    with: .radialGradient(Gradient(colors: [.white.opacity(0.62), .clear]), center: CGPoint(x: 0, y: height * 0.34),
                                          startRadius: 0, endRadius: width * 0.4))
        // Fine rays from the pupil outward, once the eye is big enough on screen to show them.
        if width * cat.pixelScale > 16 {
            var rays = Path()
            for index in 0..<30 {
                let angle = CGFloat(index) / 30 * 2 * .pi, reach = 0.36 + 0.09 * sin(CGFloat(index) * 2.7)
                rays.move(to: CGPoint(x: cos(angle) * width * 0.24, y: sin(angle) * height * 0.26))
                rays.addLine(to: CGPoint(x: cos(angle) * width * reach, y: sin(angle) * height * reach))
            }
            inside.stroke(rays, with: .color(iris.light.mixed(with: .white, 0.35).opacity(0.5)), lineWidth: width * 0.014)
        }
        let pupil = width * min(0.32, 0.25 + max(0, es - 1) * 0.5)
        let pupilArea = CGRect(x: -pupil, y: height * 0.0 - pupil * 1.2, width: pupil * 2, height: pupil * 2.4)
        inside.fill(Path(ellipseIn: pupilArea), with: .linearGradient(Gradient(colors: [ink, ink, ink.mixed(with: iris.dark, 0.6)]),
                                                                      startPoint: CGPoint(x: 0, y: pupilArea.minY), endPoint: CGPoint(x: 0, y: pupilArea.maxY)))
        // The upper lid throws a soft shadow on the ball.
        inside.fill(Path(ball), with: .linearGradient(Gradient(colors: [.black.opacity(0.42), .clear]),
                                                      startPoint: CGPoint(x: 0, y: ball.minY), endPoint: CGPoint(x: 0, y: ball.minY + height * 0.34)))
        var window = context
        window.rotate(by: .radians(-0.2))
        let glint = CGRect(x: -width * 0.32, y: -height * 0.345, width: width * 0.32, height: height * 0.31)
        window.fill(Path(ellipseIn: glint), with: .color(.white.opacity(0.97)))
        context.fill(Path(ellipseIn: CGRect(x: width * 0.1, y: height * 0.12, width: width * 0.17, height: width * 0.17)), with: .color(.white.opacity(0.88)))
        context.fill(Path(ellipseIn: CGRect(x: width * 0.17, y: -height * 0.2, width: width * 0.08, height: width * 0.08)), with: .color(.white.opacity(0.7)))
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

/// Dust, lights and hearts around a cat, in points along the floor and above it, so it stays put while the cat walks on.
struct CatMote {
    enum Kind { case dust, light, heart }

    let kind: Kind
    var position: CGPoint
    var velocity: CGVector
    var age: TimeInterval = 0
    let life: TimeInterval
    let size: CGFloat
    let spin: CGFloat
    let color: Color

    mutating func move(_ passed: TimeInterval) {
        let time = CGFloat(passed)
        age += passed
        position.x += velocity.dx * time
        position.y += velocity.dy * time
        let drag = CGFloat(pow(kind == .light ? 0.25 : 0.06, passed))
        velocity.dx *= drag
        let gravity: CGFloat = switch kind {
        case .dust: 3
        case .heart: 14
        case .light: -9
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
        case .light:
            // Drifts from side to side and flickers, like a spark off a fire.
            mote.translateBy(x: sin(CGFloat(age) * 4 + spin) * size * 0.8, y: 0)
            CatMagic.drawLight(mote, at: .zero, size: size * (1 - progress * 0.6) * (0.75 + 0.25 * sin(CGFloat(age) * 13 + spin)), color: color, opacity: 1)
        case .heart:
            mote.rotate(by: .radians(sin(CGFloat(age) * 5 + spin) * 0.3))
            mote.fill(heartShape(size: size * (0.7 + 0.3 * min(1, progress * 5))), with: .color(color))
        }
    }
}
