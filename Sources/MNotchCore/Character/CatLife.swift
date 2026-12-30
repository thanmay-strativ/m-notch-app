import QuartzCore
import SwiftUI

/// Colors of one cat on top of its body gradient. Nil parts take the body color, so Neko follows the chosen color.
struct CatCoat {
    enum Pattern { case plain, tabby, tuxedo, points, calico }

    var pattern: Pattern = .plain
    var marking: Color?
    var secondMarking: Color?
    var muzzle: Color?
    var leftEar: Color?
    var rightEar: Color?
    var sock: Color?
    var tail: Color?
    var tailTip: Color?
    var collar: Color?

    static let neko = CatCoat(collar: Color(hex: "#4C6FE0"))
    static let mikan = CatCoat(pattern: .tabby, marking: Color(hex: "#D9681C"), muzzle: Color(hex: "#FFF0DA"),
                               sock: Color(hex: "#FFF0DA"), tailTip: Color(hex: "#FFF0DA"), collar: Color(hex: "#2FA39A"))
    static let sumi = CatCoat(pattern: .tuxedo, muzzle: Color(hex: "#F4F2F7"), sock: Color(hex: "#F4F2F7"),
                              tailTip: Color(hex: "#F4F2F7"), collar: Color(hex: "#E5484D"))
    static let miso = CatCoat(pattern: .points, marking: Color(hex: "#7A5140"), leftEar: Color(hex: "#7A5140"),
                              rightEar: Color(hex: "#7A5140"), sock: Color(hex: "#7A5140"), tail: Color(hex: "#7A5140"),
                              collar: Color(hex: "#3E7BD6"))
    static let hana = CatCoat(pattern: .calico, marking: Color(hex: "#F09A4B"), secondMarking: Color(hex: "#57505E"),
                              leftEar: Color(hex: "#F09A4B"), rightEar: Color(hex: "#57505E"), tailTip: Color(hex: "#57505E"),
                              collar: Color(hex: "#E8638B"))
}

/// How a cat holds its tail. Angles are radians: 0 points right, negative turns up.
struct CatTail {
    var start: CGFloat = -0.25
    var curl: CGFloat = -1.5
    /// Extra bend near the tip: a question mark while a question waits.
    var hook: CGFloat = 0
    var sway: CGFloat = 0.45
    var speed: CGFloat = 2.1
    /// 1 is a normal tail, more is a startled, puffed one.
    var puff: CGFloat = 1

    func moved(toward target: CatTail, by amount: CGFloat) -> CatTail {
        CatTail(start: lerp(start, target.start, amount), curl: lerp(curl, target.curl, amount),
                hook: lerp(hook, target.hook, amount), sway: lerp(sway, target.sway, amount),
                speed: lerp(speed, target.speed, amount), puff: lerp(puff, target.puff, amount))
    }
}

/// Little things a cat does by itself while nothing is going on. Never the same one twice in a row.
enum CatTrick: CaseIterable {
    case slowBlink, curious, yawn, wash, blep, wiggle, meow
}

/// Everything about a cat that moves by itself, on top of what every character does.
struct CatLife {
    var jaw: CGFloat = 0        // 0 closed, 1 a full yawn
    var tongue: CGFloat = 0     // 0 hidden, 1 a blep
    var paw: CGFloat = 0        // 0 down, 1 at the cheek
    var typing: CGFloat = 0     // paws on the keys while the agent works
    var earsBack: CGFloat = 0   // -1 perked, 1 flat
    var flickSide: CGFloat = 1
    var flickStart: Double = 0
    var nextFlick: Double = 0
    var nextTrick: Double = CACurrentMediaTime() + .random(in: 3...7)
    var lastTrick: CatTrick?
    var tail = CatTail()
    var tailPhase: CGFloat = 0
    /// Set by `CatPuppet`: the full body draws its own tail and paws, and the puppet decides what the cat does.
    var hasBody = false
    /// Goes up by one for every jump the engine asks the body for.
    var jumps = 0
}

extension BotEngine {
    /// Puts on a design and its colors: a cat's own coat, or the color chosen in Settings.
    func wear(_ newDesign: CharacterDesign, color: Preferences.CharacterColor) {
        design = newDesign
        let gradient = newDesign.ownCoat ?? color.gradientHex
        bodyTop = Color(hex: gradient.top)
        bodyBottom = Color(hex: gradient.bottom)
    }

    var pawColor: Color { design.coat.sock ?? bodyTop }

    // MARK: - Life

    func updateCat(now: Double, dt: Double) {
        guard design.isCat, !isMini else { return }
        let ease = CGFloat(1 - pow(0.02, dt))
        cat.tail = cat.tail.moved(toward: tailMood, by: ease)
        cat.tailPhase += cat.tail.speed * CGFloat(dt)
        cat.typing += ((state == .working && !cat.hasBody ? 1 : 0) - cat.typing) * ease
        cat.earsBack += (earMood - cat.earsBack) * ease
        if now > cat.nextFlick { flickEar(now: now) }
        if now > cat.nextTrick {
            cat.nextTrick = now + .random(in: 5...10)
            if state == .idle && !cat.hasBody && eyeOverride == nil {
                play(CatTrick.allCases.filter { $0 != cat.lastTrick }.randomElement() ?? .slowBlink)
            }
        }
    }

    private var tailMood: CatTail {
        switch state {
        case .question: return CatTail(start: -0.7, curl: -0.9, hook: 2.6, sway: 0.15, speed: 2)
        case .approval: return CatTail(start: -0.9, curl: -0.8, hook: 0.5, sway: 0.3, speed: 7)
        case .error, .dizzy: return CatTail(start: -0.9, curl: -0.5, sway: 0.12, speed: 16, puff: 1.7)
        case .finished: return CatTail(start: -1.1, curl: -0.5, hook: 0.9, sway: 0.2, speed: 9)
        case .sleeping: return CatTail(start: 0.2, curl: -0.6, sway: 0.12, speed: 0.9)
        case .working, .searching: return CatTail(sway: 0.5, speed: 3)
        case .idle, .thinking, .ratelimit: return CatTail()
        }
    }

    private var earMood: CGFloat {
        if cat.jaw > 0.4 { return 0.8 }
        switch state {
        case .approval, .question, .finished: return -0.7
        case .error, .dizzy: return 1
        case .sleeping, .ratelimit: return 0.45
        default: return 0
        }
    }

    private func flickEar(now: Double) {
        cat.flickSide = Bool.random() ? 1 : -1
        cat.flickStart = now
        cat.nextFlick = now + .random(in: 1.6...5)
    }

    func play(_ trick: CatTrick) {
        let now = CACurrentMediaTime()
        cat.lastTrick = trick
        switch trick {
        case .slowBlink:
            anim("open", keys: [
                TweenKey(target: 0.05, duration: 420, ease: Ease.inOut),
                TweenKey(target: 0.05, duration: 520, ease: Ease.lin),
                TweenKey(target: 1, duration: 560, ease: Ease.inOut),
            ]) { [weak self] in self?.emit(.heart, count: 1) }
        case .curious:
            let side: CGFloat = Bool.random() ? 0.24 : -0.24
            flickEar(now: now)
            anim("tilt", keys: [
                TweenKey(target: side, duration: 260, ease: Ease.back),
                TweenKey(target: side, duration: 1100, ease: Ease.lin),
                TweenKey(target: 0, duration: 320, ease: Ease.inOut),
            ])
            anim("es", keys: [
                TweenKey(target: 1.12, duration: 240, ease: Ease.out),
                TweenKey(target: 1.12, duration: 1100, ease: Ease.lin),
                TweenKey(target: 1, duration: 300, ease: Ease.inOut),
            ])
        case .yawn:
            eyeOverride = .closed
            eyeOverrideUntil = now + 1.75
            anim("jaw", keys: [
                TweenKey(target: 1, duration: 560, ease: Ease.inOut),
                TweenKey(target: 0.92, duration: 640, ease: Ease.inOut),
                TweenKey(target: 0, duration: 300, ease: Ease.inOut),
            ])
            anim("sy", keys: [
                TweenKey(target: 1.1, duration: 620, ease: Ease.inOut),
                TweenKey(target: 1.1, duration: 560, ease: Ease.lin),
                TweenKey(target: 0.94, duration: 200, ease: Ease.inOut),
                TweenKey(target: 1, duration: 240, ease: Ease.back),
            ])
        case .wash:
            eyeOverride = .closed
            eyeOverrideUntil = now + 2.5
            anim("paw", keys: [
                TweenKey(target: 1, duration: 300, ease: Ease.back),
                TweenKey(target: 1, duration: 2100, ease: Ease.lin),
                TweenKey(target: 0, duration: 260, ease: Ease.inOut),
            ]) { [weak self] in self?.emit(.spark, count: 3) }
            anim("tilt", keys: [
                TweenKey(target: 0.16, duration: 300, ease: Ease.out),
                TweenKey(target: 0.1, duration: 700, ease: Ease.inOut),
                TweenKey(target: 0.18, duration: 700, ease: Ease.inOut),
                TweenKey(target: 0.12, duration: 700, ease: Ease.inOut),
                TweenKey(target: 0, duration: 260, ease: Ease.inOut),
            ])
        case .blep:
            anim("tongue", keys: [
                TweenKey(target: 1, duration: 160, ease: Ease.back),
                TweenKey(target: 1, duration: 2600, ease: Ease.lin),
                TweenKey(target: 0, duration: 140, ease: Ease.inOut),
            ])
        case .wiggle:
            anim("es", keys: [
                TweenKey(target: 1.16, duration: 200, ease: Ease.out),
                TweenKey(target: 1.16, duration: 900, ease: Ease.lin),
                TweenKey(target: 1, duration: 300, ease: Ease.inOut),
            ])
            let sway = [0.06, -0.06, 0.06, -0.06, 0.06, -0.05].map { TweenKey(target: $0, duration: 120, ease: Ease.inOut) }
            anim("ox", keys: sway + [TweenKey(target: 0, duration: 90, ease: Ease.out)]) { [weak self] in self?.pounce() }
            anim("sy", keys: [
                TweenKey(target: 0.86, duration: 260, ease: Ease.out),
                TweenKey(target: 0.86, duration: 540, ease: Ease.lin),
                TweenKey(target: 1, duration: 100, ease: Ease.out),
            ])
        case .meow:
            anim("jaw", keys: [
                TweenKey(target: 0.6, duration: 130, ease: Ease.out),
                TweenKey(target: 0.5, duration: 260, ease: Ease.inOut),
                TweenKey(target: 0, duration: 150, ease: Ease.inOut),
            ])
            anim("oy", keys: [
                TweenKey(target: -0.07, duration: 130, ease: Ease.out),
                TweenKey(target: 0, duration: 320, ease: Ease.back),
            ])
        }
    }

    private func pounce() {
        anim("oy", keys: [
            TweenKey(target: -0.34, duration: 170, ease: Ease.out),
            TweenKey(target: 0, duration: 210, ease: Ease.inOut),
        ]) { [weak self] in self?.squash() }
    }

    // MARK: - Head shape and markings

    /// Round on top, widest at the cheeks: a kitten's head.
    func catHeadPath(rx: CGFloat, ry: CGFloat) -> Path {
        let exponent = 2 / design.bodyExponent
        return fluffyPath(locks: 28, reach: ry, sway: 1) { angle in
            let height = signedPower(sin(angle), exponent)
            let cheek = 1 + 0.075 * exp(-pow((height - 0.34) / 0.3, 2)) - 0.035 * max(0, -height)
            let point = CGPoint(x: rx * signedPower(cos(angle), exponent) * cheek, y: ry * height)
            // Short on the crown, a long ruff at the cheeks, medium under the chin.
            return (point, 0.05 + 0.13 * exp(-pow((height - 0.5) / 0.36, 2)) + 0.03 * max(0, height))
        }
    }

    /// Fur markings and muzzle, on the head's surface so they turn with it. Already clipped to the head.
    func drawCatMarkings(_ context: GraphicsContext, radius: CGFloat, rx: CGFloat, ry: CGFloat) {
        let coat = design.coat
        let head = MochiH(R: radius, yaw: yaw, pitch: pitch)
        func spot(_ height: CGFloat, _ longitude: CGFloat) -> CGPoint? {
            let point = mProj(head, mSurf(height, longitude))
            return point.z > -0.1 ? CGPoint(x: point.x, y: point.y) : nil
        }
        func blob(_ height: CGFloat, _ longitude: CGFloat, _ width: CGFloat, _ tall: CGFloat, _ color: Color) {
            guard let center = spot(height, longitude) else { return }
            context.fill(Path(ellipseIn: CGRect(x: center.x - width * radius, y: center.y - tall * radius,
                                                width: width * radius * 2, height: tall * radius * 2)), with: .color(color))
        }
        switch coat.pattern {
        case .plain: break
        case .tabby:
            guard let marking = coat.marking else { break }
            for (longitude, reach) in [(-0.3, 0.7), (0, 0.6), (0.3, 0.7)] as [(CGFloat, CGFloat)] {
                guard let end = spot(reach, longitude) else { continue }
                stripe(context, from: CGPoint(x: end.x - (end.x - sin(yaw) * rx * 0.5) * 0.1, y: -ry), to: end, width: radius * 0.13, color: marking)
            }
            for side: CGFloat in [-1, 1] {
                for height: CGFloat in [0.02, -0.24] {
                    stripe(context, from: spot(height, side * 1.5), to: spot(height - 0.04, side * 1.02), width: radius * 0.11, color: marking)
                }
            }
        case .points:
            guard let marking = coat.marking, let center = spot(-0.12, 0) else { break }
            context.fill(Path(ellipseIn: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2)),
                         with: .radialGradient(Gradient(stops: [.init(color: marking.opacity(0.85), location: 0),
                                                                .init(color: marking.opacity(0.6), location: 0.4),
                                                                .init(color: .clear, location: 1)]),
                                               center: center, startRadius: 0, endRadius: radius * 0.86))
        case .calico:
            blob(0.78, -0.95, 0.62, 0.56, coat.marking ?? bodyTop)
            blob(0.8, 1.0, 0.56, 0.6, coat.secondMarking ?? bodyBottom)
        case .tuxedo:
            guard let muzzle = coat.muzzle, let brow = spot(0.62, 0) else { break }
            let chin = faceSpot(lift: -0.55, rx: rx, ry: ry).point
            var blaze = Path()
            blaze.move(to: brow)
            blaze.addQuadCurve(to: CGPoint(x: chin.x + radius * 0.4, y: chin.y), control: CGPoint(x: brow.x + radius * 0.04, y: chin.y - radius * 0.3))
            blaze.addLine(to: CGPoint(x: chin.x - radius * 0.4, y: chin.y))
            blaze.addQuadCurve(to: brow, control: CGPoint(x: brow.x - radius * 0.04, y: chin.y - radius * 0.3))
            context.fill(blaze, with: .color(muzzle))
        }
        drawMuzzle(context, color: coat.muzzle, radius: radius, rx: rx, ry: ry)
    }

    /// Two soft puffs under the nose and a chin.
    private func drawMuzzle(_ context: GraphicsContext, color: Color?, radius: CGFloat, rx: CGFloat, ry: CGFloat) {
        let spot = faceSpot(lift: -0.55, rx: rx, ry: ry)
        guard let color, spot.isVisible else { return }
        var puffs = Path()
        for side: CGFloat in [-1, 1] {
            puffs.addEllipse(in: CGRect(x: spot.point.x + side * radius * 0.17 * spot.squash - radius * 0.25, y: spot.point.y - radius * 0.19,
                                        width: radius * 0.5, height: radius * 0.38))
        }
        puffs.addEllipse(in: CGRect(x: spot.point.x - radius * 0.26, y: spot.point.y, width: radius * 0.52, height: radius * 0.34))
        context.fill(puffs, with: .color(color))
    }

    private func stripe(_ context: GraphicsContext, from start: CGPoint?, to end: CGPoint?, width: CGFloat, color: Color) {
        guard let start, let end else { return }
        var path = Path()
        path.move(to: start)
        path.addLine(to: end)
        context.stroke(path, with: .color(color.opacity(0.85)), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    // MARK: - Ears

    func drawCatEars(_ context: inout GraphicsContext, head: MochiH) {
        let radius = head.R
        let flickAge = CGFloat(CACurrentMediaTime() - cat.flickStart)
        let flick = flickAge < 0.34 ? sin(flickAge / 0.34 * .pi * 2) * 0.32 * (1 - flickAge / 0.34) : 0
        for side: CGFloat in [-1, 1] {
            let root = mProj(head, (side * 0.56, 0.78, 0.12))
            // The ear on the side the cat looks at turns a little toward it, like a real one.
            let lean = side * (0.3 + cat.earsBack * 0.5) - head.physDx * 0.3 + yaw * 0.12 + (side == cat.flickSide ? flick : 0)
            var ear = context
            ear.translateBy(x: root.x, y: root.y)
            ear.rotate(by: .radians(lean))
            ear.scaleBy(x: 1, y: 1 - max(0, cat.earsBack) * 0.22 - head.physDy * 0.12)
            let outer = catEarPath(radius: radius, scale: 1.14)
            if let color = side < 0 ? design.coat.leftEar : design.coat.rightEar {
                ear.fill(outer, with: .color(color))
            } else {
                ear.fill(outer, with: bodyShading(from: -radius * 0.42, radius: radius))
            }
            ear.stroke(outer, with: .color(.black.opacity(0.08)), lineWidth: 0.8)
            var inner = ear
            inner.translateBy(x: -side * radius * 0.015, y: radius * 0.06)
            inner.fill(catEarPath(radius: radius, scale: 0.66), with: .color(DesignPalette.innerEar.opacity(0.9)))
            guard radius > 12 else { continue }
            for strand: CGFloat in [-0.07, 0, 0.07] {
                var tuft = Path()
                tuft.move(to: CGPoint(x: -side * radius * 0.1 + strand * radius, y: radius * 0.14))
                tuft.addLine(to: CGPoint(x: side * radius * 0.02 + strand * radius * 1.3, y: -radius * 0.13))
                ear.stroke(tuft, with: .color((design.coat.muzzle ?? bodyTop).opacity(0.85)),
                           style: StrokeStyle(lineWidth: radius * 0.045, lineCap: .round))
            }
        }
    }

    // MARK: - Tail

    /// The tail behind the head in the island and in Settings.
    func drawHeadTail(_ context: GraphicsContext, head: MochiH) {
        let base = CGPoint(x: head.rx * 0.62 - sin(yaw) * head.rx * 0.3, y: head.ry * 0.62)
        drawTail(context, from: base, length: head.R * 1.65, width: head.R * 0.23, drag: -head.physDx * 0.5)
    }

    /// A chain of segments: each one follows the one before it a moment later, so a swish travels to the tip.
    func drawTail(_ context: GraphicsContext, from base: CGPoint, length: CGFloat, width: CGFloat, drag: CGFloat = 0, floor: CGFloat = .infinity) {
        let tail = cat.tail
        let coat = design.coat
        let segments = 18
        var point = base
        var shine = Path()
        for segment in 0..<segments {
            let along = CGFloat(segment) / CGFloat(segments - 1)
            let angle = tail.start + tail.curl * along + tail.hook * max(0, along - 0.55) / 0.45
                + (tail.sway * sin(cat.tailPhase - along * 2.6) + drag) * along
            let next = CGPoint(x: point.x + cos(angle) * length / CGFloat(segments), y: min(floor, point.y + sin(angle) * length / CGFloat(segments)))
            var piece = Path()
            piece.move(to: point)
            piece.addLine(to: next)
            let isRing = coat.pattern == .tabby && segment % 5 >= 3
            let isTip = along > 0.8
            let color = isTip ? coat.tailTip : isRing ? coat.marking : coat.tail
            let puff = 1 + (tail.puff - 1) * sin(min(1, along * 1.2) * .pi)
            // A fox-like brush: thin at the root, full in the second half, a soft point at the end.
            let thickness = width * puff * (0.8 + 0.62 * sin(pow(along, 1.25) * .pi * 0.86))
            let shading = GraphicsContext.Shading.color(color ?? coat.tail ?? bodyBottom)
            context.stroke(piece, with: shading, style: StrokeStyle(lineWidth: thickness, lineCap: .round))
            if segment % 2 == 0 || along == 1 {
                for side: CGFloat in along == 1 ? [-0.4, 0, 0.4] : [-1, 1] {
                    let out = CGPoint(x: -sin(angle) * side, y: cos(angle) * side)
                    let reach = thickness * (0.62 + 0.1 * sin(cat.tailPhase + along * 9 + side))
                    var lock = Path()
                    lock.move(to: CGPoint(x: point.x + out.x * thickness * 0.3 - cos(angle) * thickness * 0.35, y: point.y + out.y * thickness * 0.3 - sin(angle) * thickness * 0.35))
                    let tip = CGPoint(x: point.x + out.x * reach + cos(angle) * thickness * 0.85, y: min(floor + thickness * 0.4, point.y + out.y * reach + sin(angle) * thickness * 0.85))
                    lock.addQuadCurve(to: tip, control: CGPoint(x: point.x + out.x * thickness * 0.66, y: point.y + out.y * thickness * 0.66))
                    lock.addLine(to: CGPoint(x: next.x - out.x * thickness * 0.1, y: next.y - out.y * thickness * 0.1))
                    lock.closeSubpath()
                    context.fill(lock, with: shading)
                }
            }
            shine.move(to: CGPoint(x: point.x, y: point.y - width * 0.2))
            shine.addLine(to: CGPoint(x: next.x, y: next.y - width * 0.2))
            point = next
        }
        context.stroke(shine, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: width * 0.22, lineCap: .round))
    }

    // MARK: - Paws and mouth

    /// Paws over the lower edge of the head: tapping keys while the agent works, or washing a cheek.
    func drawCatPaws(_ context: GraphicsContext, radius: CGFloat, rx: CGFloat, ry: CGFloat) {
        guard !cat.hasBody else { return }
        let now = CGFloat(CACurrentMediaTime())
        if cat.typing > 0.02 {
            for side: CGFloat in [-1, 1] {
                let tap = max(0, sin(now * 11 + (side > 0 ? .pi : 0)))
                let center = CGPoint(x: side * radius * 0.42, y: ry * 0.98 + radius * (0.4 * (1 - cat.typing) - 0.2 * tap))
                drawPaw(context, at: center, size: radius * 0.24, opacity: cat.typing)
            }
        }
        if cat.paw > 0.02 {
            let rub = sin(now * 9)
            let center = CGPoint(x: rx * (0.62 + 0.08 * rub), y: ry * (1.25 - 0.95 * cat.paw + 0.16 * rub * cat.paw))
            drawPaw(context, at: center, size: radius * 0.27, opacity: min(1, cat.paw * 2))
        }
    }

    func drawPaw(_ context: GraphicsContext, at center: CGPoint, size: CGFloat, opacity: CGFloat = 1) {
        var paw = context
        paw.opacity = Double(opacity)
        let shape = Path(ellipseIn: CGRect(x: center.x - size, y: center.y - size * 0.84, width: size * 2, height: size * 1.68))
        paw.fill(shape, with: .color(pawColor))
        paw.stroke(shape, with: .color(.black.opacity(0.16)), lineWidth: max(0.6, size * 0.09))
        guard size > 4 else { return }
        for toe: CGFloat in [-0.32, 0.32] {
            var line = Path()
            line.move(to: CGPoint(x: center.x + toe * size, y: center.y + size * 0.2))
            line.addLine(to: CGPoint(x: center.x + toe * size, y: center.y + size * 0.62))
            paw.stroke(line, with: .color(.black.opacity(0.28)), style: StrokeStyle(lineWidth: max(0.6, size * 0.1), lineCap: .round))
        }
    }

    /// An open mouth for a meow or a yawn. Returns false when the mouth is closed and the usual smile should draw.
    func drawCatJaw(_ context: GraphicsContext, radius: CGFloat) -> Bool {
        guard cat.jaw > 0.04 else { return false }
        let width = radius * (0.13 + 0.1 * cat.jaw)
        let height = radius * 0.4 * cat.jaw
        let mouth = Path(roundedRect: CGRect(x: -width, y: -radius * 0.02, width: width * 2, height: height), cornerRadius: min(width, height / 2))
        context.fill(mouth, with: .color(Color(hex: "#7A2338")))
        var inside = context
        inside.clip(to: mouth)
        inside.fill(Path(ellipseIn: CGRect(x: -width * 0.75, y: height * 0.5, width: width * 1.5, height: height * 0.8)),
                    with: .color(DesignPalette.nose))
        guard cat.jaw > 0.35, radius > 12 else { return true }
        for side: CGFloat in [-1, 1] {
            var fang = Path()
            fang.move(to: CGPoint(x: side * width * 0.72, y: -radius * 0.02))
            fang.addLine(to: CGPoint(x: side * width * 0.34, y: -radius * 0.02))
            fang.addLine(to: CGPoint(x: side * width * 0.53, y: radius * 0.07))
            fang.closeSubpath()
            inside.fill(fang, with: .color(.white))
        }
        return true
    }

    func drawTongue(_ context: GraphicsContext, radius: CGFloat) {
        guard cat.tongue > 0.04 else { return }
        let width = radius * 0.12
        context.fill(Path(roundedRect: CGRect(x: -width / 2, y: radius * 0.03, width: width, height: radius * 0.14 * cat.tongue),
                          cornerRadius: width / 2), with: .color(DesignPalette.nose))
    }
}
