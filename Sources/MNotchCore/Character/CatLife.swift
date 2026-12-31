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

/// Little things a cat does with its face.
enum CatTrick {
    case slowBlink, curious, yawn, blep, meow
}

/// Everything about a cat that moves by itself.
struct CatLife {
    var jaw: CGFloat = 0        // 0 closed, 1 a full yawn
    var tongue: CGFloat = 0     // 0 hidden, 1 a blep
    var earsBack: CGFloat = 0   // -1 perked, 1 flat
    var flickSide: CGFloat = 1
    var flickStart: Double = 0
    var nextFlick: Double = 0
    var lastTrick: CatTrick?
    var tail = CatTail()
    var tailPhase: CGFloat = 0
    /// Goes up by one for every jump the engine asks the body for.
    var jumps = 0
    var magicColor = Color.white
    var shades = CatShades()
    /// The coat for `CatFurShader`, in its order. Alpha 0 means the part has no color of its own.
    var furColors: [SIMD4<Float>] = []
    var shadesKey = ""
    /// 0 for a cat only a few pixels tall, 1 for a big one: how much fine detail is worth drawing.
    var detail: CGFloat = 1
    var pixelScale: CGFloat = 2
}

extension BotEngine {
    /// Puts on a design and its colors: a cat's own coat, or the color chosen in Settings.
    func wear(_ newDesign: CharacterDesign, color: Preferences.CharacterColor) {
        let gradient = newDesign.ownCoat ?? color.gradientHex
        let key = "\(newDesign.rawValue)\(gradient.top)\(gradient.bottom)"
        guard key != cat.shadesKey else { return }
        cat.shadesKey = key
        design = newDesign
        bodyTop = Color(hex: gradient.top)
        bodyBottom = Color(hex: gradient.bottom)
        cat.shades = CatShades(top: bodyTop, bottom: bodyBottom)
        let coat = design.coat
        cat.furColors = [bodyTop, bodyBottom, coat.marking, coat.secondMarking, coat.muzzle, coat.leftEar, coat.rightEar, coat.sock,
                         coat.tail, coat.tailTip, coat.collar].map { $0?.linear ?? .zero }
    }

    // MARK: - Life

    func updateCat(now: Double, dt: Double) {
        let ease = CGFloat(1 - pow(0.02, dt))
        cat.tail = cat.tail.moved(toward: tailMood, by: ease)
        cat.tailPhase += cat.tail.speed * CGFloat(dt)
        cat.earsBack += (earMood - cat.earsBack) * ease
        if now > cat.nextFlick { flickEar(now: now) }
    }

    private var tailMood: CatTail {
        switch state {
        case .question: return CatTail(start: -0.7, curl: -0.9, hook: 2.6, sway: 0.15, speed: 2)
        case .approval: return CatTail(start: -0.9, curl: -0.8, hook: 0.5, sway: 0.3, speed: 7)
        case .error: return CatTail(start: -0.9, curl: -0.5, sway: 0.12, speed: 16, puff: 1.7)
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
        case .error: return 1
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
        case .blep:
            anim("tongue", keys: [
                TweenKey(target: 1, duration: 160, ease: Ease.back),
                TweenKey(target: 1, duration: 2600, ease: Ease.lin),
                TweenKey(target: 0, duration: 140, ease: Ease.inOut),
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

    // MARK: - Head shape

    /// Round on top, widest at the cheeks: a kitten's head.
    func catHeadPath(rx: CGFloat, ry: CGFloat) -> Path {
        var path = Path()
        path.addLines((0..<64).map { step in
            let angle = CGFloat(step) / 64 * .pi * 2
            let height = signedPower(sin(angle), 1 / 1.1)
            let cheek = 1 + 0.075 * exp(-pow((height - 0.34) / 0.3, 2)) - 0.035 * max(0, -height)
            return CGPoint(x: rx * signedPower(cos(angle), 1 / 1.1) * cheek, y: ry * height)
        })
        path.closeSubpath()
        return path
    }

    // MARK: - Ears

    /// The ear on the side the cat looks at turns a little toward it, like a real one, and now and then one flicks.
    func catEarLean(side: CGFloat, head: MochiH) -> CGFloat {
        let flickAge = CGFloat(CACurrentMediaTime() - cat.flickStart)
        let flick = flickAge < 0.34 ? sin(flickAge / 0.34 * .pi * 2) * 0.32 * (1 - flickAge / 0.34) : 0
        return side * (0.3 + cat.earsBack * 0.5) - head.physDx * 0.3 + yaw * 0.12 + (side == cat.flickSide ? flick : 0)
    }

    // MARK: - Tail

    /// The joints of the tail and the direction of each link. A swish travels to the tip.
    func tailSpine(from base: CGPoint, length: CGFloat, segments: Int, drag: CGFloat, floor: CGFloat) -> (points: [CGPoint], angles: [CGFloat]) {
        let tail = cat.tail
        var points = [base]
        var angles: [CGFloat] = []
        for segment in 0..<segments {
            let along = CGFloat(segment) / CGFloat(segments - 1)
            let angle = tail.start + tail.curl * along + tail.hook * max(0, along - 0.55) / 0.45
                + (tail.sway * sin(cat.tailPhase - along * 2.6) + drag) * along
            angles.append(angle)
            let last = points[points.count - 1]
            points.append(CGPoint(x: last.x + cos(angle) * length / CGFloat(segments), y: min(floor, last.y + sin(angle) * length / CGFloat(segments))))
        }
        return (points, angles)
    }

    /// An open mouth for a meow or a yawn. Returns false when the mouth is closed and the usual smile should draw.
    func drawCatJaw(_ context: GraphicsContext, radius: CGFloat) -> Bool {
        guard cat.jaw > 0.04 else { return false }
        let width = radius * (0.13 + 0.1 * cat.jaw)
        let height = radius * 0.27 * cat.jaw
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
