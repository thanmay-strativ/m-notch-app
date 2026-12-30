import SwiftUI

/// Where every part of a cat is, in head radii. The origin is on the floor under the body, y grows down, and the cat
/// faces right. Nothing ever jumps to a pose: each part is on its own spring, so the head arrives after the body and
/// the tail after both.
struct CatPose {
    var body = CGPoint(x: -0.26, y: -0.68)
    var bodySize = CGSize(width: 0.8, height: 0.48)
    var lean: CGFloat = -0.05
    var head = CGPoint(x: 0.46, y: -1.44)
    var frontNear = CGPoint(x: 0.2, y: 0), frontFar = CGPoint(x: 0.36, y: 0)
    var backNear = CGPoint(x: -0.76, y: 0), backFar = CGPoint(x: -0.6, y: 0)
    /// The folded hind leg of a sitting or lying cat.
    var haunch: CGFloat = 0
    /// How much of the legs shows. A loaf tucks them in.
    var legs: CGFloat = 1
    var tailStart: CGFloat = 3.8
    var tailCurl: CGFloat = 1.6

    static let standing = CatPose()
    static let sitting = CatPose(body: CGPoint(x: -0.1, y: -0.62), bodySize: CGSize(width: 0.62, height: 0.66), lean: -0.14,
                                 head: CGPoint(x: 0.06, y: -1.6), frontNear: CGPoint(x: 0.14, y: 0), frontFar: CGPoint(x: 0.38, y: 0),
                                 backNear: CGPoint(x: -0.1, y: 0), backFar: CGPoint(x: -0.2, y: 0), haunch: 1, tailStart: 2.9, tailCurl: 1.5)
    static let typing = CatPose(body: CGPoint(x: -0.2, y: -0.62), bodySize: CGSize(width: 0.62, height: 0.64), lean: 0.02,
                                head: CGPoint(x: 0.08, y: -1.52), frontNear: CGPoint(x: 0.62, y: -0.2), frontFar: CGPoint(x: 0.82, y: -0.2),
                                backNear: CGPoint(x: -0.1, y: 0), backFar: CGPoint(x: -0.2, y: 0), haunch: 1, tailStart: 2.9, tailCurl: 1.5)
    static let loafing = CatPose(body: CGPoint(x: -0.2, y: -0.45), bodySize: CGSize(width: 0.94, height: 0.47), lean: 0,
                                 head: CGPoint(x: 0.36, y: -0.88), frontNear: CGPoint(x: 0.3, y: 0), frontFar: CGPoint(x: 0.5, y: 0),
                                 backNear: CGPoint(x: -0.4, y: 0), backFar: CGPoint(x: -0.3, y: 0), haunch: 0.7, legs: 0, tailStart: 1.3, tailCurl: -1.7)
    static let stretching = CatPose(body: CGPoint(x: -0.3, y: -0.66), bodySize: CGSize(width: 0.95, height: 0.42), lean: 0.4,
                                    head: CGPoint(x: 0.62, y: -0.9), frontNear: CGPoint(x: 0.95, y: 0), frontFar: CGPoint(x: 1.12, y: 0),
                                    backNear: CGPoint(x: -0.82, y: 0), backFar: CGPoint(x: -0.66, y: 0), tailStart: 4.3, tailCurl: 1)
    static let crouching = CatPose(body: CGPoint(x: -0.28, y: -0.5), bodySize: CGSize(width: 0.86, height: 0.46), lean: 0.1,
                                   head: CGPoint(x: 0.42, y: -1.06), frontNear: CGPoint(x: 0.22, y: 0), frontFar: CGPoint(x: 0.4, y: 0),
                                   backNear: CGPoint(x: -0.66, y: 0), backFar: CGPoint(x: -0.52, y: 0), haunch: 0.6, tailStart: 3.6, tailCurl: 0.8)
    /// Startled: back up, toes together.
    static let arched = CatPose(body: CGPoint(x: -0.24, y: -0.86), bodySize: CGSize(width: 0.66, height: 0.5), lean: 0,
                                head: CGPoint(x: 0.36, y: -1.36), frontNear: CGPoint(x: 0.08, y: 0), frontFar: CGPoint(x: 0.2, y: 0),
                                backNear: CGPoint(x: -0.52, y: 0), backFar: CGPoint(x: -0.4, y: 0), tailStart: 4.4, tailCurl: 0.3)

    /// Stiffness and damping per part. Lower damping lets a part overshoot a little and settle.
    private static let springs: [(path: WritableKeyPath<CatPose, CGFloat> & Sendable, stiffness: CGFloat, damping: CGFloat)] = [
        (\.body.x, 85, 13), (\.body.y, 100, 13), (\.bodySize.width, 90, 14), (\.bodySize.height, 90, 12), (\.lean, 80, 12),
        (\.head.x, 62, 10.5), (\.head.y, 68, 9.5),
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
    static let strideCycle: CGFloat = 1.15
    static let grounded: CGFloat = 0.66

    /// A kitten's slow walk: one paw after the other (hind, front, other hind, other front). A foot on the floor moves
    /// back exactly as fast as the body moves on, so it never slides. The body sways and the head nods a beat later.
    func stepping(distance: CGFloat, amount: CGFloat) -> CatPose {
        guard amount > 0.001 else { return self }
        let cycle = distance / Self.strideCycle
        func step(_ foot: CGPoint, _ offset: CGFloat) -> CGPoint {
            let phase = (cycle + offset).truncatingRemainder(dividingBy: 1)
            let stride = Self.strideCycle * Self.grounded
            if phase < Self.grounded {
                return CGPoint(x: foot.x + stride * (0.5 - phase / Self.grounded) * amount, y: foot.y)
            }
            let swing = (phase - Self.grounded) / (1 - Self.grounded)
            // Up fast, then set down softly.
            return CGPoint(x: foot.x + stride * (Ease.inOut(swing) - 0.5) * amount, y: foot.y - sin(pow(swing, 0.8) * .pi) * 0.24 * amount)
        }
        let turn = cycle * 2 * .pi
        var pose = self
        pose.backNear = step(backNear, 0)
        pose.frontNear = step(frontNear, 0.75)
        pose.backFar = step(backFar, 0.5)
        pose.frontFar = step(frontFar, 0.25)
        pose.body.y += sin(turn * 2) * 0.03 * amount
        pose.body.x += sin(turn * 2 + 0.8) * 0.018 * amount
        pose.lean += sin(turn) * 0.045 * amount
        pose.head.y += sin(turn * 2 - 0.9) * 0.045 * amount
        pose.head.x += sin(turn * 2 - 0.4) * 0.03 * amount
        return pose
    }
}

extension BotEngine {
    /// Draws the whole cat: tail, legs and body behind the usual head. `context` has its origin on the floor.
    /// `facing` runs from -1 (left) to 1 (right) and passes through 0 in a turn. `raisedPaw` is where the near front
    /// paw is, in head radii, while it washes, waves or bats at a butterfly. `swing` leans the bell and the tail.
    func drawFullCat(_ context: GraphicsContext, pose: CatPose, radius: CGFloat, facing: CGFloat, raisedPaw: CGPoint?, swing: CGFloat) {
        var side = context
        side.scaleBy(x: (facing < 0 ? -1 : 1) * max(0.42, abs(facing)) * sx, y: sy)
        func place(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * radius, y: point.y * radius) }
        func onBody(_ horizontal: CGFloat, _ vertical: CGFloat) -> CGPoint {
            let offset = CGPoint(x: horizontal * pose.bodySize.width, y: vertical * pose.bodySize.height)
            return place(CGPoint(x: pose.body.x + offset.x * cos(pose.lean) - offset.y * sin(pose.lean),
                                 y: pose.body.y + offset.x * sin(pose.lean) + offset.y * cos(pose.lean)))
        }
        cat.tail.start = pose.tailStart
        cat.tail.curl = pose.tailCurl
        // A loaf wraps its tail around the front; otherwise it is behind everything.
        let isTailInFront = pose.legs < 0.4
        func tail() { drawTail(side, from: onBody(-0.84, isTailInFront ? 0.4 : 0.05), length: radius * 1.75, width: radius * 0.27, drag: swing * 0.8, floor: -radius * 0.12) }
        if !isTailInFront { tail() }

        drawLeg(side, from: onBody(-0.5, 0.3), to: place(pose.backFar), radius: radius, isFar: true, shown: pose.legs)
        drawLeg(side, from: onBody(0.6, 0.3), to: place(pose.frontFar), radius: radius, isFar: true, shown: pose.legs)
        drawTorso(side, pose: pose, radius: radius)
        drawLeg(side, from: onBody(-0.6, 0.3), to: place(pose.backNear), radius: radius, isFar: false, shown: pose.legs * (1 - pose.haunch))
        if pose.haunch > 0.02 { drawHaunch(side, pose: pose, radius: radius) }
        if isTailInFront { tail() }
        if raisedPaw == nil {
            drawLeg(side, from: onBody(0.5, 0.35), to: place(pose.frontNear), radius: radius, isFar: false, shown: pose.legs)
        }

        let neck = CGPoint(x: pose.head.x * radius * facing, y: min(-0.4, pose.head.y * sy + 0.8) * radius)
        if pose.legs > 0.4 { drawChestRuff(context, at: neck, radius: radius) }
        drawCollar(context, at: neck, radius: radius)
        let canvas = CGSize(width: radius / 0.3, height: radius / 0.3)
        let center = bodyCenter(size: canvas)
        var headContext = context
        // A lying cat's chin rests on its bell.
        let isChinDown = pose.head.y * sy > -1.2
        if isChinDown { drawBell(context, at: neck, radius: radius, swing: swing) }
        headContext.translateBy(x: pose.head.x * radius * facing - center.x + ox * radius, y: pose.head.y * sy * radius - center.y + oy * radius)
        render(context: headContext, size: canvas)
        if !isChinDown { drawBell(context, at: neck, radius: radius, swing: swing) }

        if let raisedPaw {
            drawLeg(side, from: onBody(0.62, 0.1), to: place(raisedPaw), radius: radius, isFar: false, shown: 1)
            drawBeans(side, at: place(CGPoint(x: raisedPaw.x + 0.03, y: raisedPaw.y - 0.12)), radius: radius)
        }
    }

    private func drawCollar(_ context: GraphicsContext, at neck: CGPoint, radius: CGFloat) {
        guard let color = design.coat.collar else { return }
        var band = Path()
        band.move(to: CGPoint(x: neck.x - radius * 0.46, y: neck.y - radius * 0.06))
        band.addQuadCurve(to: CGPoint(x: neck.x + radius * 0.46, y: neck.y - radius * 0.06), control: CGPoint(x: neck.x, y: neck.y + radius * 0.3))
        context.stroke(band, with: .color(color), style: StrokeStyle(lineWidth: radius * 0.17, lineCap: .round))
    }

    private func drawBell(_ context: GraphicsContext, at neck: CGPoint, radius: CGFloat, swing: CGFloat) {
        guard design.coat.collar != nil else { return }
        var bell = context
        bell.translateBy(x: neck.x, y: neck.y + radius * 0.1)
        bell.rotate(by: .radians(swing * 1.4))
        let size = radius * 0.135
        let ball = Path(ellipseIn: CGRect(x: -size, y: 0, width: size * 2, height: size * 2))
        bell.fill(ball, with: .radialGradient(Gradient(colors: [Color(hex: "#FFF3B8"), Color(hex: "#F5BE3B"), Color(hex: "#B87A14")]),
                                              center: CGPoint(x: -size * 0.35, y: size * 0.6), startRadius: 0, endRadius: size * 1.9))
        bell.stroke(ball, with: .color(.black.opacity(0.25)), lineWidth: max(0.4, radius * 0.02))
        guard radius > 12 else { return }
        bell.fill(Path(roundedRect: CGRect(x: -size * 0.6, y: size * 1.1, width: size * 1.2, height: size * 0.18), cornerRadius: size * 0.09), with: .color(.black.opacity(0.5)))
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
        let hinge = CGPoint(x: radius * 1.12, y: -radius * 0.1)
        let glow = CGPoint(x: radius * 1.0, y: -radius * 0.5)
        laptop.fill(Path(ellipseIn: CGRect(x: glow.x - radius, y: glow.y - radius, width: radius * 2, height: radius * 2)),
                    with: .radialGradient(Gradient(colors: [light.opacity(0.42), .clear]), center: glow, startRadius: 0, endRadius: radius))
        var base = Path()
        base.move(to: CGPoint(x: radius * 0.52, y: hinge.y))
        base.addLine(to: hinge)
        var lid = Path()
        lid.move(to: hinge)
        lid.addLine(to: CGPoint(x: radius * 1.36, y: -radius * 0.74))
        for part in [base, lid] { laptop.stroke(part, with: .color(Color(hex: "#C7CCD8")), style: StrokeStyle(lineWidth: radius * 0.11, lineCap: .round)) }
        var screen = laptop
        screen.translateBy(x: -radius * 0.055, y: 0)
        screen.stroke(lid, with: .color(light), style: StrokeStyle(lineWidth: radius * 0.04, lineCap: .round))
    }

    private func drawLeg(_ context: GraphicsContext, from hip: CGPoint, to foot: CGPoint, radius: CGFloat, isFar: Bool, shown: CGFloat) {
        guard shown > 0.02 else { return }
        var leg = context
        leg.opacity = Double(min(1, shown * 1.5))
        let ankle = CGPoint(x: foot.x, y: foot.y - radius * 0.14)
        let knee = CGPoint(x: (hip.x + ankle.x) / 2 + radius * 0.05, y: (hip.y + ankle.y) / 2)
        var path = Path()
        path.move(to: hip)
        path.addQuadCurve(to: ankle, control: knee)
        let style = StrokeStyle(lineWidth: radius * 0.27, lineCap: .round)
        leg.stroke(path, with: .color(design.coat.pattern == .points ? design.coat.marking ?? bodyBottom : bodyBottom), style: style)
        let paw = Path(ellipseIn: CGRect(x: foot.x - radius * 0.18, y: foot.y - radius * 0.25, width: radius * 0.42, height: radius * 0.26))
        leg.fill(paw, with: .color(pawColor))
        if isFar {
            leg.stroke(path, with: .color(.black.opacity(0.16)), style: style)
            leg.fill(paw, with: .color(.black.opacity(0.16)))
        } else {
            leg.stroke(paw, with: .color(.black.opacity(0.12)), lineWidth: max(0.5, radius * 0.03))
        }
    }

    private func drawTorso(_ context: GraphicsContext, pose: CatPose, radius: CGFloat) {
        var torso = context
        torso.translateBy(x: pose.body.x * radius, y: pose.body.y * radius)
        torso.rotate(by: .radians(pose.lean))
        let width = pose.bodySize.width * radius, height = pose.bodySize.height * radius
        let shape = fluffyPath(locks: 24, reach: radius, sway: 0.7) { angle in
            (CGPoint(x: width * signedPower(cos(angle), 0.8), y: height * signedPower(sin(angle), 0.8)), 0.08 - 0.04 * max(0, sin(angle)))
        }
        torso.fill(shape, with: .linearGradient(Gradient(colors: [bodyTop, bodyBottom]),
                                                startPoint: CGPoint(x: width * 0.3, y: -height), endPoint: CGPoint(x: -width * 0.3, y: height)))
        var fur = torso
        fur.clip(to: shape)
        let coat = design.coat
        switch coat.pattern {
        case .plain, .points: break
        case .tabby:
            for position: CGFloat in [-0.62, -0.25, 0.12] {
                var stripe = Path()
                stripe.move(to: CGPoint(x: position * width, y: -height))
                stripe.addQuadCurve(to: CGPoint(x: (position - 0.06) * width, y: height * 0.05), control: CGPoint(x: (position + 0.12) * width, y: -height * 0.4))
                fur.stroke(stripe, with: .color((coat.marking ?? bodyBottom).opacity(0.85)), style: StrokeStyle(lineWidth: radius * 0.13, lineCap: .round))
            }
        case .calico:
            fur.fill(Path(ellipseIn: CGRect(x: -width * 1.05, y: -height * 1.3, width: width * 0.95, height: height * 1.5)), with: .color(coat.secondMarking ?? bodyBottom))
            fur.fill(Path(ellipseIn: CGRect(x: -width * 0.08, y: -height * 1.35, width: width * 0.75, height: height * 1.3)), with: .color(coat.marking ?? bodyBottom))
        case .tuxedo: break
        }
        drawBodyFur(fur, width: width, height: height, radius: radius)
        if let chest = coat.muzzle {
            fur.fill(Path(ellipseIn: CGRect(x: width * 0.3, y: -height * 0.75, width: width * 0.95, height: height * 1.7)), with: .color(chest))
        }
        fur.fill(shape, with: .linearGradient(Gradient(stops: [.init(color: .clear, location: 0.55), .init(color: .black.opacity(0.14), location: 1)]),
                                              startPoint: CGPoint(x: 0, y: -height), endPoint: CGPoint(x: 0, y: height)))
        drawRimLight(fur, shape: shape, radius: radius, height: height)
        // The head's shadow on the shoulders.
        var shade = context
        shade.clip(to: shape.applying(CGAffineTransform(translationX: pose.body.x * radius, y: pose.body.y * radius).rotated(by: pose.lean)))
        let chin = CGPoint(x: pose.head.x * radius, y: pose.head.y * radius + radius * 0.45)
        shade.fill(Path(ellipseIn: CGRect(x: chin.x - radius * 1.3, y: chin.y - radius * 1.3, width: radius * 2.6, height: radius * 2.6)),
                   with: .radialGradient(Gradient(stops: [.init(color: .black.opacity(0.32), location: 0.3), .init(color: .clear, location: 1)]),
                                         center: chin, startRadius: 0, endRadius: radius * 0.95))
    }

    private func drawHaunch(_ context: GraphicsContext, pose: CatPose, radius: CGFloat) {
        var haunch = context
        haunch.opacity = Double(min(1, pose.haunch * 1.6))
        let center = CGPoint(x: (pose.body.x - pose.bodySize.width * 0.42) * radius, y: -radius * 0.38)
        let shape = fluffyPath(locks: 18, reach: radius, sway: 0.7) { angle in
            (CGPoint(x: cos(angle) * radius * 0.44, y: sin(angle) * radius * 0.39), 0.07)
        }.offsetBy(dx: center.x, dy: center.y - radius * 0.01)
        let paw = Path(ellipseIn: CGRect(x: center.x + radius * 0.02, y: -radius * 0.22, width: radius * 0.56, height: radius * 0.23))
        haunch.fill(paw, with: .color(pawColor))
        haunch.stroke(paw, with: .color(.black.opacity(0.12)), lineWidth: max(0.5, radius * 0.03))
        haunch.fill(shape, with: .color(design.coat.pattern == .calico ? design.coat.secondMarking ?? bodyBottom : bodyBottom))
        haunch.fill(shape, with: .linearGradient(Gradient(colors: [.white.opacity(0.16), .clear]),
                                                 startPoint: CGPoint(x: 0, y: center.y - radius * 0.4), endPoint: CGPoint(x: 0, y: center.y + radius * 0.2)))
    }

    /// The butterfly a sitting cat tries to catch. Position in the same space as `drawFullCat`.
    func drawButterfly(_ context: GraphicsContext, at center: CGPoint, size: CGFloat, time: CGFloat) {
        var insect = context
        insect.translateBy(x: center.x, y: center.y)
        insect.rotate(by: .radians(sin(time * 2.3) * 0.35))
        let flap = 0.35 + 0.65 * abs(sin(time * 13))
        for side: CGFloat in [-1, 1] {
            var wing = insect
            wing.scaleBy(x: side * flap, y: 1)
            wing.fill(Path(ellipseIn: CGRect(x: 0, y: -size, width: size, height: size * 1.05)), with: .color(Color(hex: "#8FD3FF")))
            wing.fill(Path(ellipseIn: CGRect(x: 0, y: -size * 0.1, width: size * 0.72, height: size * 0.75)), with: .color(Color(hex: "#C9A7FF")))
        }
        insect.fill(Path(roundedRect: CGRect(x: -size * 0.09, y: -size * 0.6, width: size * 0.18, height: size * 1.1), cornerRadius: size * 0.09),
                    with: .color(Color(hex: "#3D3550")))
    }
}
