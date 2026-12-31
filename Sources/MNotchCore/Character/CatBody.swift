import QuartzCore
import simd
import SwiftUI

/// Where every part of a cat is, in head radii. The origin is on the floor under the cat, y grows down, and the cat
/// faces right. The body is a bean made of a chest and a hip circle, so it bends when the two move apart. Nothing ever
/// jumps to a pose: each part is on its own spring, so the head arrives after the body and the tail after both.
struct CatPose {
    var chest = CGPoint(x: 0.4, y: -0.86)
    var chestRadius: CGFloat = 0.53
    var hip = CGPoint(x: -0.76, y: -0.86)
    var hipRadius: CGFloat = 0.59
    var head = CGPoint(x: 0.78, y: -1.74)
    var frontNear = CGPoint(x: 0.62, y: 0), frontFar = CGPoint(x: 0.92, y: 0)
    var backNear = CGPoint(x: -0.92, y: 0), backFar = CGPoint(x: -0.6, y: 0)
    /// The folded hind leg of a sitting or lying cat.
    var haunch: CGFloat = 0
    /// How much of the legs shows. A loaf tucks them in.
    var legs: CGFloat = 1
    var tailStart: CGFloat = 3.55
    var tailCurl: CGFloat = 1.15

    static let standing = CatPose()
    static let sitting = CatPose(chest: CGPoint(x: 0.18, y: -1.0), chestRadius: 0.55, hip: CGPoint(x: -0.26, y: -0.67), hipRadius: 0.69,
                                 head: CGPoint(x: 0.36, y: -1.88), frontNear: CGPoint(x: 0.6, y: 0), frontFar: CGPoint(x: 0.88, y: 0),
                                 backNear: CGPoint(x: 0.24, y: 0), backFar: CGPoint(x: 0.44, y: 0), haunch: 1, tailStart: 3.4, tailCurl: 1.5)
    static let typing = CatPose(chest: CGPoint(x: 0.22, y: -0.98), chestRadius: 0.55, hip: CGPoint(x: -0.26, y: -0.67), hipRadius: 0.69,
                                head: CGPoint(x: 0.46, y: -1.82), frontNear: CGPoint(x: 1.16, y: -0.18), frontFar: CGPoint(x: 1.44, y: -0.18),
                                backNear: CGPoint(x: 0.24, y: 0), backFar: CGPoint(x: 0.44, y: 0), haunch: 1, tailStart: 3.4, tailCurl: 1.5)
    static let loafing = CatPose(chest: CGPoint(x: 0.3, y: -0.52), chestRadius: 0.5, hip: CGPoint(x: -0.62, y: -0.55), hipRadius: 0.55,
                                 head: CGPoint(x: 0.72, y: -1.0), frontNear: CGPoint(x: 0.6, y: 0), frontFar: CGPoint(x: 0.9, y: 0),
                                 backNear: CGPoint(x: -0.6, y: 0), backFar: CGPoint(x: -0.4, y: 0), haunch: 0.7, legs: 0, tailStart: 3.2, tailCurl: 1.5)
    static let stretching = CatPose(chest: CGPoint(x: 0.66, y: -0.6), chestRadius: 0.47, hip: CGPoint(x: -0.84, y: -1.0), hipRadius: 0.52,
                                    head: CGPoint(x: 1.08, y: -1.06), frontNear: CGPoint(x: 1.4, y: 0), frontFar: CGPoint(x: 1.7, y: 0),
                                    backNear: CGPoint(x: -0.94, y: 0), backFar: CGPoint(x: -0.62, y: 0), tailStart: 4.3, tailCurl: 1)
    static let crouching = CatPose(chest: CGPoint(x: 0.52, y: -0.68), chestRadius: 0.5, hip: CGPoint(x: -0.82, y: -0.7), hipRadius: 0.54,
                                   head: CGPoint(x: 0.88, y: -1.5), tailStart: 3.7, tailCurl: 0.8)
    /// Startled: back up, toes together.
    static let arched = CatPose(chest: CGPoint(x: 0.34, y: -1.04), chestRadius: 0.48, hip: CGPoint(x: -0.56, y: -1.06), hipRadius: 0.51,
                                head: CGPoint(x: 0.76, y: -1.68), frontNear: CGPoint(x: 0.3, y: 0), frontFar: CGPoint(x: 0.56, y: 0),
                                backNear: CGPoint(x: -0.6, y: 0), backFar: CGPoint(x: -0.34, y: 0), tailStart: 4.4, tailCurl: 0.3)

    /// Stiffness and damping per part. Lower damping lets a part overshoot a little and settle.
    private static let springs: [(path: WritableKeyPath<CatPose, CGFloat> & Sendable, stiffness: CGFloat, damping: CGFloat)] = [
        (\.chest.x, 110, 16), (\.chest.y, 120, 15), (\.chestRadius, 90, 14), (\.hip.x, 110, 16), (\.hip.y, 120, 15), (\.hipRadius, 90, 14),
        (\.head.x, 70, 11.5), (\.head.y, 76, 10.5),
        (\.frontNear.x, 170, 22), (\.frontNear.y, 220, 25), (\.frontFar.x, 150, 21), (\.frontFar.y, 220, 25),
        (\.backNear.x, 150, 21), (\.backNear.y, 220, 25), (\.backFar.x, 135, 20), (\.backFar.y, 220, 25),
        (\.haunch, 70, 15), (\.legs, 70, 15), (\.tailStart, 30, 7.5), (\.tailCurl, 26, 6.5),
    ]

    static var still: CatPose {
        var pose = CatPose()
        for spring in springs { pose[keyPath: spring.path] = 0 }
        return pose
    }

    mutating func spring(toward target: CatPose, velocity: inout CatPose, passed: CGFloat) {
        for spring in Self.springs {
            let force = spring.stiffness * (target[keyPath: spring.path] - self[keyPath: spring.path]) - spring.damping * velocity[keyPath: spring.path]
            velocity[keyPath: spring.path] += force * passed
            self[keyPath: spring.path] += velocity[keyPath: spring.path] * passed
        }
    }

    /// Head radii walked in one cycle of the four legs, and the share of it each foot spends on the floor.
    static let strideCycle: CGFloat = 1.9
    static let grounded: CGFloat = 0.6
    static let lift: CGFloat = 0.36

    /// A kitten's slow toddle: one paw after the other (hind, front, other hind, other front). A foot on the floor
    /// moves back exactly as fast as the body moves on, so it never slides. The chest and the hips bob against each
    /// other like a see-saw, the head nods a beat after the chest and the tail wags once per step.
    func walking(distance: CGFloat, amount: CGFloat) -> CatPose {
        guard amount > 0.001 else { return self }
        let cycle = distance / Self.strideCycle
        let travel = Self.strideCycle * Self.grounded / 2
        func step(_ foot: CGPoint, _ offset: CGFloat) -> CGPoint {
            var phase = (cycle + offset).truncatingRemainder(dividingBy: 1)
            if phase < 0 { phase += 1 }
            if phase < Self.grounded {
                return CGPoint(x: foot.x + travel * (1 - 2 * phase / Self.grounded) * amount, y: foot.y)
            }
            let swing = (phase - Self.grounded) / (1 - Self.grounded)
            // Up and back fast, forward through the air, down softly.
            return CGPoint(x: foot.x + travel * (2 * Ease.inOut(swing) - 1) * amount,
                           y: foot.y - sin(pow(swing, 0.8) * .pi) * Self.lift * amount)
        }
        let beat = cycle * 4 * .pi
        var pose = self
        pose.backNear = step(backNear, 0)
        pose.frontNear = step(frontNear, 0.75)
        pose.backFar = step(backFar, 0.5)
        pose.frontFar = step(frontFar, 0.25)
        pose.chest.y += -cos(beat) * 0.05 * amount
        pose.hip.y += cos(beat) * 0.05 * amount
        pose.head.y += -cos(beat - 0.9) * 0.075 * amount
        pose.head.x += sin(cycle * 2 * .pi) * 0.035 * amount
        return pose
    }
}

/// One rendered cat, and where its picture goes around the point between its paws.
struct CatPicture {
    let body: CGImage
    /// In head radii around the point between the paws, so a cat that grows keeps its picture until the next one.
    let area: CGRect
}

extension BotEngine {
    /// The cat as the renderer sees it: the pose turned into round 3D parts. Canvas y grows down, there it grows up.
    func catFrame(pose: CatPose, facing: CGFloat, raisedPaw: SIMD3<Double>?, swing: CGFloat, sway: CGFloat, detail: CGFloat, pawReach: CGFloat = 1) -> CatFrame {
        var frame = CatFrame()
        func point(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ w: CGFloat = 0) -> SIMD4<Float> { CatFrame.point(x, y, z, w) }
        // Turned a little toward the viewer even in profile, and all the way through the front in a turn.
        let across = max(-1, min(1, facing)) * 0.93
        let toward = sqrt(1 - across * across)
        let hand: CGFloat = facing < 0 ? -1 : 1
        frame.facing = point(across, toward, -toward * hand, across * hand)
        // Hips and shoulders swing against each other from side to side.
        let chest = CGPoint(x: pose.chest.x * sx, y: -pose.chest.y * sy), hip = CGPoint(x: pose.hip.x * sx, y: -pose.hip.y * sy)
        frame.chest = point(chest.x, chest.y, -sway * 0.6, pose.chestRadius)
        frame.hip = point(hip.x, hip.y, sway, pose.hipRadius)
        let pattern: CGFloat = switch design.coat.pattern { case .plain: 0; case .tabby: 1; case .tuxedo: 2; case .points: 3; case .calico: 4 }
        frame.pose = point(pose.haunch, pose.legs, pattern)

        func leg(_ foot: CGPoint, from body: CGPoint, size: CGFloat, side: CGFloat, isBack: Bool) -> [SIMD4<Float>] {
            let foot = CGPoint(x: foot.x * sx, y: -foot.y * sy)
            let joint = CGPoint(x: body.x + max(-0.3, min(0.3, (foot.x - body.x) * 0.45)), y: body.y - size * 0.35)
            let bend = (isBack ? 0.09 : -0.05) + foot.y * (isBack ? 0.55 : 0.35)
            let knee = CGPoint(x: (joint.x + foot.x) / 2 + bend, y: max(0.18, (joint.y + foot.y) / 2 + 0.04 + foot.y * 0.2))
            return [point(joint.x, joint.y, side * 0.24, isBack ? 0.28 : 0.24), point(knee.x, knee.y, side * 0.25, isBack ? 0.2 : 0.18), point(foot.x, foot.y, side * 0.25)]
        }
        var frontNear = leg(pose.frontNear, from: chest, size: pose.chestRadius, side: 1, isBack: false)
        if let raisedPaw, pawReach > 0 {
            let arm = raisedLeg(standing: frontNear, toward: point(raisedPaw.x * sx, -raisedPaw.y * sy, raisedPaw.z), reach: Float(pawReach))
            for joint in 0..<3 { frontNear[joint] = SIMD4(arm[joint], frontNear[joint].w) }
            frame.size.z = Float(min(1, pawReach))
        }
        frame.legs = leg(pose.backNear, from: hip, size: pose.hipRadius, side: 1, isBack: true) + leg(pose.backFar, from: hip, size: pose.hipRadius, side: -1, isBack: true)
            + frontNear + leg(pose.frontFar, from: chest, size: pose.chestRadius, side: -1, isBack: false)

        cat.tail.start = pose.tailStart
        cat.tail.curl = pose.tailCurl
        let base = CGPoint(x: pose.hip.x - pose.hipRadius * 0.75, y: pose.hip.y - 0.12)
        let spine = tailSpine(from: base, length: 1.75, segments: 16, drag: swing * 0.8, floor: -0.14).points
        frame.tail = spine.enumerated().map { index, joint in
            let along = CGFloat(index) / 16
            return point(joint.x * sx, -joint.y * sy, sway * (1 - along) + sin(cat.tailPhase * 0.7 - along * 2) * 0.3 * along,
                         0.115 * (1 + 0.35 * sin(along * .pi)) * (1 + (cat.tail.puff - 1) * 0.8))
        }

        let size = headSize(radius: 1), width = size.rx * sx, height = size.ry * sy
        let headCenter = CGPoint(x: pose.head.x * facing + ox, y: -(pose.head.y * sy + oy))
        let depth = 0.14 + pose.head.x * toward * 0.6
        frame.head = point(headCenter.x, headCenter.y, depth, tilt)
        let head = MochiH(R: 1, yaw: yaw, pitch: pitch, physDx: physDx, physDy: physDy)
        frame.headShape = point(width, height, yaw, head.view + pitch * 0.4)
        let snout = MochiConst.eyeP + pitch - 0.5
        frame.muzzle = point(sin(yaw) * cos(snout) * width, sin(snout) * height, cos(yaw) * cos(snout) * 0.86, 0.235 + 0.01 * (1 - detail))
        let lean = [-1, 1].map { catEarLean(side: $0, head: head) }
        frame.ears = point(lean[0], lean[1], 1 - max(0, cat.earsBack) * 0.22 - physDy * 0.12, CGFloat(CACurrentMediaTime().truncatingRemainder(dividingBy: 1000)))
        frame.size.w = showsEars ? 1 : 0

        let neck = CGPoint(x: (pose.head.x - 0.06) * facing, y: max(0.34, headCenter.y - 0.88))
        frame.neck = point(neck.x, neck.y, depth + 0.04, 0.86)
        frame.bell = point(neck.x + (0.12 + swing * 0.35) * facing, neck.y - 0.24, depth + 0.94, 0.155)
        frame.colors = cat.furColors
        return frame
    }

    /// The near front leg on its way up: shoulder, elbow and paw. At reach 0 it is exactly the standing leg. Its two bones
    /// keep their length, so it bends at the elbow and never stretches: a paw sent too far away stops where the leg ends.
    func raisedLeg(standing: [SIMD4<Float>], toward goal: SIMD4<Float>, reach: Float) -> [SIMD3<Float>] {
        func place(_ joint: SIMD4<Float>) -> SIMD3<Float> { SIMD3(joint.x, joint.y, joint.z) }
        let bone: Float = 0.54
        let shoulder = place(standing[0]) + SIMD3(0.06, 0.12, 0.12) * reach
        var way = place(standing[2]) + (place(goal) - place(standing[2])) * reach - shoulder
        let longest = max(simd_length(place(standing[2]) - place(standing[0])), bone * 1.94)
        if simd_length(way) > longest { way = simd_normalize(way) * longest }
        let direction = simd_normalize(way), half = simd_length(way) / 2
        // The elbow hangs below the line from shoulder to paw.
        let down = SIMD3<Float>(0.25, -1, 0.15)
        let below = simd_normalize(down - direction * simd_dot(down, direction))
        let elbow = shoulder + way / 2 + below * (max(0, bone * bone - half * half)).squareRoot()
        return [shoulder, simd_mix(place(standing[1]), elbow, SIMD3(repeating: min(1, reach))), shoulder + way]
    }

    /// Draws the whole cat: the furry body and head, the toe beans of a raised paw, and the live face.
    /// `context` has its origin on the floor.
    func drawFullCat(_ context: GraphicsContext, pose: CatPose, radius: CGFloat, facing: CGFloat, paw: SIMD4<Float>?, picture: CatPicture?) {
        guard let picture else { return }
        let area = picture.area.applying(CGAffineTransform(scaleX: radius, y: radius))
        context.draw(Image(decorative: picture.body, scale: 1), in: area)
        let canvas = CGSize(width: radius / 0.3, height: radius / 0.3)
        let center = bodyCenter(size: canvas)
        var headContext = context
        headContext.translateBy(x: pose.head.x * radius * facing - center.x + ox * radius, y: pose.head.y * sy * radius - center.y + oy * radius)
        render(context: headContext, size: canvas)
        if let paw, paw.w > 0.5, radius * cat.pixelScale > 14 {
            var front = context
            front.opacity *= Double(paw.w * 2 - 1)
            drawBeans(front, at: CGPoint(x: CGFloat(paw.x) * radius, y: CGFloat(paw.y) * radius), radius: radius)
        }
    }

    /// Pink toe beans on a raised paw.
    private func drawBeans(_ context: GraphicsContext, at paw: CGPoint, radius: CGFloat) {
        func bean(_ across: CGFloat, _ up: CGFloat, _ size: CGFloat) {
            context.fill(Path(ellipseIn: CGRect(x: paw.x + (across - size) * radius, y: paw.y + (up - size) * radius, width: size * radius * 2, height: size * radius * 2)),
                         with: .color(DesignPalette.nose))
        }
        bean(0, 0.035, 0.065)
        for toe: CGFloat in [-0.1, 0, 0.1] { bean(toe, -0.07 + abs(toe) * 0.4, 0.034) }
    }

    /// The little laptop a working cat types on, seen from the side, with the screen's light on its fur.
    func drawLaptop(_ context: GraphicsContext, radius: CGFloat, facing: CGFloat, amount: CGFloat, light: Color) {
        guard amount > 0.02 else { return }
        var laptop = context
        laptop.scaleBy(x: facing < 0 ? -1 : 1, y: 1)
        laptop.opacity = Double(amount)
        laptop.translateBy(x: (1 - amount) * radius * 0.5, y: 0)
        let hinge = CGPoint(x: radius * 1.66, y: -radius * 0.1)
        let glow = CGPoint(x: radius * 1.55, y: -radius * 0.5)
        laptop.fill(Path(ellipseIn: CGRect(x: glow.x - radius, y: glow.y - radius, width: radius * 2, height: radius * 2)),
                    with: .radialGradient(Gradient(colors: [light.opacity(0.42), .clear]), center: glow, startRadius: 0, endRadius: radius))
        var base = Path()
        base.move(to: CGPoint(x: radius * 1.02, y: hinge.y))
        base.addLine(to: hinge)
        var lid = Path()
        lid.move(to: hinge)
        lid.addLine(to: CGPoint(x: radius * 1.9, y: -radius * 0.74))
        for part in [base, lid] { laptop.stroke(part, with: .color(Color(hex: "#C7CCD8")), style: StrokeStyle(lineWidth: radius * 0.11, lineCap: .round)) }
        var screen = laptop
        screen.translateBy(x: -radius * 0.055, y: 0)
        screen.stroke(lid, with: .color(light), style: StrokeStyle(lineWidth: radius * 0.04, lineCap: .round))
    }

    /// The butterfly a sitting cat tries to catch. Position in the same space as `drawFullCat`.
    static func drawButterfly(_ context: GraphicsContext, at center: CGPoint, size: CGFloat, time: CGFloat, colors: [Color]) {
        CatMagic.drawLight(context, at: center, size: size, color: colors[0], opacity: 0.6)
        var insect = context
        insect.translateBy(x: center.x, y: center.y)
        insect.rotate(by: .radians(sin(time * 2.3) * 0.35))
        let flap = 0.35 + 0.65 * abs(sin(time * 13))
        for side: CGFloat in [-1, 1] {
            var wing = insect
            wing.scaleBy(x: side * flap, y: 1)
            wing.fill(Path(ellipseIn: CGRect(x: 0, y: -size, width: size, height: size * 1.05)), with: .color(colors[0]))
            wing.fill(Path(ellipseIn: CGRect(x: 0, y: -size * 0.1, width: size * 0.72, height: size * 0.75)), with: .color(colors[1 % colors.count].mixed(with: .white, 0.35)))
        }
        insect.fill(Path(roundedRect: CGRect(x: -size * 0.09, y: -size * 0.6, width: size * 0.18, height: size * 1.1), cornerRadius: size * 0.09),
                    with: .color(Color(hex: "#3D3550")))
    }
}
