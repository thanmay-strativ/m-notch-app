import AppKit
import Observation
import QuartzCore
import SwiftUI

/// What a cat is doing with its whole body.
enum CatAct: CaseIterable {
    case sit, walk, wash, butterfly, nap, stretch, type, wave, wonder, startled, cheer, crouch, spell
}

/// One whole living cat. The island, a walk along the menu bar and Settings all show it through `CatCanvas`; the
/// island and the walk share the same puppet, so the cat that leaves the notch is the cat that lived in it.
@MainActor
final class CatPuppet: ObservableObject {
    let engine = BotEngine()
    private(set) var act = CatAct.sit
    private(set) var facing: CGFloat = 1
    var facingTarget: CGFloat = 1
    /// Where the cat is along the floor, in points.
    var position: CGFloat = 0
    private(set) var motes: [CatMote] = []

    private var pose = CatPose.sitting
    private var poseVelocity = CatPose.still
    private var facingVelocity: CGFloat = 0
    /// Which way the body points once any turn is done. `facing` follows it, through a hop when the cat stands still.
    private var committedFacing: CGFloat = 1
    private var turnAge: CGFloat = -1
    private static let sharpestFur: CGFloat = 70
    private static let turnHop: CGFloat = 0.15
    private static let turnFlip: CGFloat = 0.2
    private var gait: CGFloat = 0
    /// In head radii, so a cat that grows or shrinks keeps its step.
    private var walked: CGFloat = 0
    private var lastPosition: CGFloat = 0
    private var speed: CGFloat = 0
    /// Height above the floor in head radii, for hops.
    private(set) var lift: CGFloat = 0
    private var liftVelocity: CGFloat = 0
    /// A pendulum that starts and stops of the body push around. The bell hangs on it and the tail trails with it.
    private var swing: CGFloat = 0
    private var swingVelocity: CGFloat = 0
    /// Where the near front paw goes while it is off the floor, and how far it has come: 0 on the floor, 1 there.
    private var raisedPaw: SIMD3<Double>?
    private var pawReach: CGFloat = 0
    private var pawSpeed: CGFloat = 0
    private var butterfly: CGPoint?
    private var typing: CGFloat = 0
    private var actTime: TimeInterval = 0
    private var nextWhim: TimeInterval = .random(in: 3...6)
    private var restedFor: TimeInterval = 0
    private var gaze = CGPoint.zero
    private var gazeTarget = CGPoint.zero
    private var nextGlance: TimeInterval = 0
    private var pointer = CGPoint.zero
    private var pointerMovedAt: TimeInterval = -10
    private var lastMote: TimeInterval = 0
    private var jumpsSeen = 0
    /// The light around the cat, from Settings.
    var magicStyle = CatMagic.auto {
        didSet { if magicStyle != oldValue { change(to: magicStyle == .auto ? .next(after: style) : magicStyle) } }
    }
    /// What `magicStyle` stands for right now: with `auto` a new one every minute or so, never the same twice in a row.
    private(set) var style = CatMagic.next(after: .off)
    private var styleSince: TimeInterval = 0
    private var nextStyleAt: TimeInterval = .random(in: 50...100)
    private static let styleFade: TimeInterval = 1.2
    /// What the last clicks set off, the oldest first.
    private(set) var spells: [(spell: CatSpell, start: TimeInterval)] = []
    private var lastSpell: CatSpell?
    private var clicks: [TimeInterval] = []
    /// Magic in the air, 1 right after a spell, a poof or a landing, fading away. Comets circle the cat while it lasts.
    private var magic: CGFloat = 0
    private var stage = 0
    private var touchedAt: TimeInterval = -10
    private var lastLandings = [0, 0, 0, 0]
    private var lastAmbient: TimeInterval = 0
    private var colorIndex = 0
    private var reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var isMagical: Bool { style != .off && !reducesMotion }
    private var lastMotionCheck: TimeInterval = 0
    private var isPetted = false
    private var clock: TimeInterval = 0
    private var lastFrame = CACurrentMediaTime()
    /// On a walk `CatWalk` picks the acts. At home the agent's state and the cat's own whims do.
    var isGuided = false
    private var radius: CGFloat = 20
    private var lastPicture: CatPicture?
    /// Fur the GPU is still drawing, and where it goes.
    private var render: (job: CatRender, area: CGRect, moment: Moment, paw: SIMD4<Float>?)?

    /// Everything the fur was drawn from. It travels with the fur, and the face, paws and laptop are drawn from the same
    /// moment, so they fit even when the cat has already moved on.
    private struct Moment {
        var pose: CatPose
        var walked: CGFloat, gait: CGFloat, facing: CGFloat, lift: CGFloat, typing: CGFloat, pawReach: CGFloat
        var raisedPaw: SIMD3<Double>?
        var butterfly: CGPoint?
        var face: BotEngine.Face
    }

    private var moment: Moment {
        get {
            Moment(pose: pose, walked: walked, gait: gait, facing: facing, lift: lift, typing: typing, pawReach: pawReach, raisedPaw: raisedPaw,
                   butterfly: butterfly, face: engine.face)
        }
        set {
            (pose, walked, gait, facing, lift) = (newValue.pose, newValue.walked, newValue.gait, newValue.facing, newValue.lift)
            (typing, pawReach, raisedPaw, butterfly, engine.face) = (newValue.typing, newValue.pawReach, newValue.raisedPaw, newValue.butterfly, newValue.face)
        }
    }
    private var shownMoment: Moment?
    /// Where the raised paw is in the picture on show, and how far it is up.
    private var shownPaw: SIMD4<Float>?

    /// For tests: the height of the head in the picture on show.
    var debugShownHeadHeight: CGFloat? { shownMoment?.pose.head.y }

    /// For tests: where the head is, in head radii.
    var debugHeadHeight: CGFloat { pose.walking(distance: walked, amount: gait).head.y }

    func setState(_ state: BotState) {
        engine.setState(state, force: true)
        if !isGuided { settle() }
    }

    func begin(_ next: CatAct) {
        guard next != act else { return }
        act = next
        actTime = 0
        restedFor = 0
        stage = 0
        switch next {
        case .stretch: engine.play(.yawn)
        case .startled: hop(4.6)
        case .nap: engine.play(.slowBlink)
        default: break
        }
    }

    /// `strength` is the take-off speed in head radii per second.
    func hop(_ strength: CGFloat) {
        guard lift < 0.02 else { return }
        liftVelocity = strength
        lift = 0.001
        engine.anim("sy", keys: [TweenKey(target: 1.1, duration: 110, ease: Ease.out), TweenKey(target: 1, duration: 220, ease: Ease.inOut)])
    }

    /// Drops in from above the screen, for screens without a notch to come out of.
    func fallIn() {
        lift = 3.6
        liftVelocity = 0
    }

    func pet(_ petted: Bool) {
        if petted && !isPetted { engine.anim("blush", keys: [TweenKey(target: 0.7, duration: 250, ease: Ease.out)]) }
        if !petted && isPetted { engine.anim("blush", keys: [TweenKey(target: 0, duration: 600, ease: Ease.inOut)]) }
        isPetted = petted
    }

    // MARK: - Magic

    private func change(to next: CatMagic) {
        style = next
        styleSince = clock
        nextStyleAt = clock + .random(in: 50...100)
        engine.cat.magicColor = style.colors[0]
    }

    /// How strong the lights around the cat are: they fade in and out when the style changes.
    private var styleStrength: Double {
        let fading = magicStyle == .auto ? min(clock - styleSince, nextStyleAt - clock) : clock - styleSince
        return max(0, min(1, fading / Self.styleFade))
    }

    /// A click: light where it was touched and a random spell. A third quick click casts a grand finale.
    func click() {
        engine.eyeOverride = .happy
        engine.eyeOverrideUntil = CACurrentMediaTime() + 1.1
        engine.squash()
        engine.anim("blush", keys: [TweenKey(target: 0.8, duration: 200, ease: Ease.out), TweenKey(target: 0, duration: 900, ease: Ease.inOut)])
        guard !reducesMotion else { return burst(.heart, count: 3, height: 1.7, width: 0.9, push: 1.4) }
        clicks = clicks.filter { clock - $0 < 1.7 } + [clock]
        if clicks.count >= 3 {
            clicks = []
            spells = [.firework, .hearts, .butterflies].map { ($0, clock) }
            hop(6)
        } else {
            let next = CatSpell.next(after: lastSpell)
            lastSpell = next
            // Two at once at most, so quick clicks stay light on the Mac.
            spells = spells.suffix(1) + [(next, clock)]
            if next == .firework || next == .starfall { hop(3.6) }
        }
        touchedAt = clock
    }

    // MARK: - Every frame

    /// Frames per second that are enough for a small cat that only breathes, or nil while it moves and needs them all.
    /// A blink, a trick, a hop, a turn, a raised paw or a pat all count as moving.
    var restingFrameRate: Double? {
        guard actTime > 1, engine.tweens.isEmpty, !isPetted, lift == 0, turnAge < 0, raisedPaw == nil, gait < 0.05, magic == 0, spells.isEmpty else { return nil }
        switch act {
        case .nap: return 20
        case .sit, .type: return 30
        default: return nil
        }
    }

    /// `look` is where the pointer is from the cat, -1 to 1 each way.
    func update(radius: CGFloat, look: CGPoint) {
        let now = CACurrentMediaTime()
        let passed = min(0.15, max(0.001, now - lastFrame))
        lastFrame = now
        // The springs need short steps, so a resting cat with few frames takes several per frame.
        let steps = (passed / 0.05).rounded(.up)
        for _ in 0..<Int(steps) { update(radius: radius, look: look, advancing: passed / steps) }
    }

    func update(radius: CGFloat, look: CGPoint, advancing passed: TimeInterval) {
        let now = CACurrentMediaTime()
        clock += passed
        actTime += passed
        self.radius = radius
        magic = max(0, magic - CGFloat(passed) * 1.3)
        if clock - lastMotionCheck > 4 {
            lastMotionCheck = clock
            reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
        if magicStyle == .auto && clock > nextStyleAt { change(to: .next(after: style)) }
        spells.removeAll { clock - $0.start > Double($0.spell.length) }
        if !isGuided { chooseAct(passed: passed) }
        if engine.cat.jumps != jumpsSeen {
            jumpsSeen = engine.cat.jumps
            hop(4.8)
            burst(.light, count: 7, height: 1.4, width: 1, push: 2.2)
        }
        move(CGFloat(passed))
        watch(look: look)
        perform(now: now, passed: CGFloat(passed))
        for index in motes.indices { motes[index].move(passed) }
        motes.removeAll { $0.age >= $0.life }
        engine.update(dt: passed)
        // The tail wags once per step, so it keeps time with the feet.
        if gait > 0.05 { engine.cat.tail.speed = lerp(engine.cat.tail.speed, 2 * .pi * abs(speed) / CatPose.strideCycle, min(1, gait * 2)) }
    }

    /// The act that fits what the agent does. Whims come back to it.
    private var homeAct: CatAct {
        switch engine.state {
        case .working, .searching: return .type
        case .approval: return .wave
        case .question: return .wonder
        case .error: return .startled
        case .finished: return .cheer
        case .sleeping, .ratelimit: return .nap
        case .idle, .thinking: return .sit
        }
    }

    private func settle() {
        begin(homeAct)
        nextWhim = .random(in: 4...8)
    }

    private func chooseAct(passed: TimeInterval) {
        facingTarget = 1
        let isAtRest = act == homeAct
        if isAtRest {
            restedFor += passed
            let mayPlay = engine.state == .idle || engine.state == .working || engine.state == .thinking
            guard mayPlay, restedFor > nextWhim else { return }
            restedFor = 0
            nextWhim = engine.state == .idle ? .random(in: 3...7) : .random(in: 9...16)
            switch Int.random(in: 0..<10) {
            case 0, 1: begin(.wash)
            case 2 where engine.state == .idle: begin(.butterfly)
            case 3: begin(.stretch)
            case 4 where engine.state == .idle: begin(.nap)
            case 5: hop(3.4)
            case 6 where engine.state == .idle: begin(.spell)
            default: engine.play([.slowBlink, .curious, .blep, .meow].randomElement() ?? .slowBlink)
            }
        } else if actTime > Self.length(of: act) {
            settle()
        }
    }

    nonisolated static func length(of act: CatAct) -> TimeInterval {
        switch act {
        case .wash: return 5.2
        case .butterfly: return 7
        case .nap: return 11
        case .stretch: return 2.6
        case .crouch: return 0.8
        case .spell: return 3.4
        case .sit, .walk, .type, .wave, .wonder, .startled, .cheer: return 3
        }
    }

    private func move(_ passed: CGFloat) {
        let newSpeed = (position - lastPosition) / radius / passed
        walked += abs(position - lastPosition) / radius
        lastPosition = position
        let push = (newSpeed - speed) / passed
        speed = newSpeed
        swingVelocity += (-46 * swing - 3.6 * swingVelocity - max(-9, min(9, push * 0.35)) - facingVelocity * 0.5) * passed
        swing += swingVelocity * passed
        updateTurn(passed)
        let (stiffness, damping): (CGFloat, CGFloat) = turnAge >= 0 ? (220, 26) : (120, 21)
        facingVelocity += (stiffness * (committedFacing - facing) - damping * facingVelocity) * passed
        facing += facingVelocity * passed
        gait += (min(1, abs(newSpeed) / 0.9) - gait) * (1 - pow(0.002, passed))
        if let floating = spells.compactMap({ $0.spell.float(age: CGFloat(clock - $0.start)) }).last {
            // Magic holds the cat up. When it lets go, the cat falls and lands on its paws.
            lift += (max(0.001, floating) - lift) * (1 - pow(0.0001, passed))
            liftVelocity = 0
            return
        }
        guard lift > 0 else { return }
        liftVelocity -= 26 * passed
        lift += liftVelocity * passed
        if lift <= 0 {
            let impact = min(1, -liftVelocity / 9)
            lift = 0
            liftVelocity = 0
            engine.anim("sy", keys: [
                TweenKey(target: 1 - 0.2 * impact, duration: 80, ease: Ease.out),
                TweenKey(target: 1 + 0.07 * impact, duration: 150, ease: Ease.inOut), TweenKey(target: 1, duration: 200, ease: Ease.inOut),
            ])
            engine.anim("sx", keys: [
                TweenKey(target: 1 + 0.16 * impact, duration: 80, ease: Ease.out),
                TweenKey(target: 1 - 0.05 * impact, duration: 150, ease: Ease.inOut), TweenKey(target: 1, duration: 200, ease: Ease.inOut),
            ])
            poseVelocity.head.y += 2.6 * impact
            swingVelocity += .random(in: -2...2) * impact
            burst(.dust, count: Int(3 + impact * 5), height: 0, width: 0.6, push: 1.8)
            if impact > 0.5 { burst(.light, count: 4, height: 0.3, width: 0.8, push: 1.8); magic = max(magic, 0.5) }
        }
    }

    /// A cat standing still turns round with a little hop: it crouches, jumps, spins in the air and lands. One that is
    /// already moving just swings round.
    private func updateTurn(_ passed: CGFloat) {
        guard turnAge >= 0 else {
            guard facingTarget != committedFacing else { return }
            if abs(speed) > 0.5 || lift > 0.05 { committedFacing = facingTarget } else { turnAge = 0 }
            return
        }
        let before = turnAge
        turnAge += passed
        if before < Self.turnHop && turnAge >= Self.turnHop {
            hop(5.0)
            burst(.light, count: 7, height: 0.9, width: 0.9, push: 1.8)
        }
        if before < Self.turnFlip && turnAge >= Self.turnFlip { committedFacing = facingTarget }
        if turnAge > 0.42 && lift == 0 { turnAge = -1 }
    }

    /// Follows a pointer that moves. Otherwise the eyes wander: a glance, a rest, another glance.
    private func watch(look: CGPoint) {
        if hypot(look.x - pointer.x, look.y - pointer.y) > 0.004 { pointerMovedAt = clock }
        pointer = look
        if clock > nextGlance {
            nextGlance = clock + .random(in: 0.9...2.8)
            gazeTarget = Bool.random() ? CGPoint(x: 0.25 * facing, y: 0) : CGPoint(x: .random(in: -0.8...0.8), y: .random(in: -0.35...0.45))
        }
        gaze = clock - pointerMovedAt < 2.5 ? look : gazeTarget
    }

    private func perform(now: TimeInterval, passed: CGFloat) {
        let time = CGFloat(actTime)
        let slow = CGFloat(clock)
        var target = Self.pose(for: act, time: time)
        let isCrouchingToTurn = turnAge >= 0 && turnAge < Self.turnHop
        if isCrouchingToTurn { target = .crouching }
        // Alive even when it does nothing: breathing, and a slow shift of weight.
        let breath = sin(slow * (act == .nap ? 1.5 : 2.3))
        let breathing: CGFloat = act == .nap ? 0.05 : 0.03
        target.chestRadius *= 1 + breath * breathing
        target.hipRadius *= 1 + breath * breathing * 0.6
        target.head.y -= breath * 0.022
        target.head.x += sin(slow * 0.73) * 0.03
        target.chest.x += sin(slow * 0.51) * 0.015
        // Beside or in front of the chin, never inside the head: across, down, and toward you.
        var paw: SIMD3<Double>?
        var eyes = gaze
        butterfly = nil

        switch act {
        case .walk:
            eyes = CGPoint(x: facing * 0.62 + gaze.x * 0.2, y: gaze.y * 0.4)
            if isCrouchingToTurn { eyes = CGPoint(x: facingTarget * 0.9, y: 0) }
        case .wash:
            // Lick, lick, then over the cheek, below the eye.
            let stroke = (time / 1.7).truncatingRemainder(dividingBy: 1)
            let rub = stroke < 0.4 ? 0 : sin((stroke - 0.4) / 0.6 * .pi)
            let lick = stroke < 0.4 ? sin(stroke / 0.4 * .pi * 4) * 0.05 : 0
            paw = SIMD3(target.head.x + 0.45 + 0.6 * rub, target.head.y + 0.74 - 0.24 * rub + lick, 0.98)
            target.head.y += 0.07 - 0.05 * rub + lick
            target.head.x += 0.05 * rub
            eyes = CGPoint(x: facing * 0.3, y: -0.35 + 0.3 * rub)
            engine.cat.tongue = stroke < 0.4 ? 1 : 0
            engine.eyeOverride = .closed
            engine.eyeOverrideUntil = now + 0.08
        case .butterfly:
            let leave = max(0, time - 6)
            let flight = CGPoint(x: target.head.x + 1.5 + 0.35 * sin(time * 1.3) + 0.12 * sin(time * 5.1) + leave * 3,
                                 y: target.head.y - 0.1 + 0.42 * sin(time * 2.1 + 0.6) + 0.1 * sin(time * 6.3) - leave * 1.6)
            butterfly = flight
            eyes = CGPoint(x: facing * min(1, (flight.x - target.head.x) * 0.5), y: (flight.y - target.head.y) * 1.1)
            target.head.x += (flight.x - target.head.x - 1.5) * 0.1
            let swipe = sin(time * 2.6)
            if swipe > 0.1 && leave == 0 { paw = SIMD3(target.head.x + 0.95 + 0.25 * swipe, target.head.y + 1.0 - 0.45 * swipe, 0.6) }
        case .type:
            target.frontNear.y -= max(0, sin(slow * 15)) * 0.16
            target.frontFar.y -= max(0, sin(slow * 15 + 2.6)) * 0.16
            target.head.y += sin(slow * 7.5) * 0.012
            eyes = clock - pointerMovedAt < 1.2 ? gaze : CGPoint(x: facing * 0.42, y: -0.32)
        case .wave:
            // The head leans away to make room.
            paw = SIMD3(target.head.x + 1.1 + 0.08 * sin(time * 7.5), target.head.y + 0.72 - 0.3 * sin(time * 7.5), 0.55)
            target.head.x -= 0.2
            if time.truncatingRemainder(dividingBy: 1.7) < passed { hop(2.8) }
        case .wonder:
            target.head.x += sin(time * 1.4) * 0.09
        case .cheer:
            if time.truncatingRemainder(dividingBy: 0.75) < passed && time < 3 {
                hop(4.6)
                burst(.light, count: 4, height: 1.6, width: 1, push: 2)
            }
        case .crouch:
            target.hip.x += sin(time * 24) * 0.05
        case .nap:
            eyes = .zero
            engine.eyeOverride = .closed
            engine.eyeOverrideUntil = now + 0.08
            if clock - lastMote > 1.5 {
                lastMote = clock
                engine.emit(.z, count: 1)
            }
        case .spell:
            // Eyes shut, head up, comets of light circle the cat, and a shower of lights at the end.
            let casting = time > 0.3 && time < 2.4
            if casting {
                engine.eyeOverride = .closed
                engine.eyeOverrideUntil = now + 0.08
                target.head.y -= 0.12
                target.tailStart = 4.1
                magic = max(magic, min(1, (time - 0.3) * 2))
            }
            if stage == 0 && time > 2.4 {
                stage = 1
                magic = 1
                burst(.light, count: 14, height: 1.5, width: 0.6, push: 3.4)
                engine.emit(.heart, count: 2)
            }
        case .sit, .stretch, .startled: break
        }
        if isMagical { sparkle() }
        if act != .wash && engine.cat.tongue == 1 && engine.cat.lastTrick != .blep { engine.cat.tongue = 0 }
        if isPetted {
            engine.eyeOverride = .happy
            engine.eyeOverrideUntil = now + 0.1
            target.head.x += pointer.x * 0.16 + sin(slow * 48) * 0.008
            target.head.y += 0.06
            if clock - lastMote > 0.4 {
                lastMote = clock
                burst(.heart, count: 1, height: 1.5, width: 1.3, push: 0.8)
            }
        }
        movePaw(to: paw, passed: passed)
        typing += ((act == .type ? 1 : 0) - typing) * (1 - pow(0.01, passed))
        pose.spring(toward: target, velocity: &poseVelocity, passed: passed)
        (engine.lookX, engine.lookY) = (eyes.x, eyes.y)
        if let butterfly, clock - lastMote > 0.16 {
            lastMote = clock
            motes.append(CatMote(kind: .light, position: CGPoint(x: position + butterfly.x * radius * facing, y: -butterfly.y * radius),
                                 velocity: .zero, life: 0.7, size: radius * 0.06, spin: 0, color: nextColor()))
        }
    }

    /// The paw leaves the floor and goes back to it on a spring: it starts softly, slows down before it arrives and never pops.
    private func movePaw(to goal: SIMD3<Double>?, passed: CGFloat) {
        pawSpeed += (130 * ((goal == nil ? 0 : 1) - pawReach) - 21 * pawSpeed) * passed
        pawReach = max(0, pawReach + pawSpeed * passed)
        if let goal {
            let current = raisedPaw ?? goal, follow = 1 - exp(-14 * passed)
            raisedPaw = current + (goal - current) * follow
        } else if pawReach < 0.004 {
            (raisedPaw, pawReach, pawSpeed) = (nil, 0, 0)
        }
    }

    static func pose(for act: CatAct, time: CGFloat) -> CatPose {
        switch act {
        case .sit, .wash, .butterfly, .wave, .wonder, .spell: return .sitting
        case .type: return .typing
        case .walk, .cheer: return .standing
        case .nap: return .loafing
        case .crouch: return .crouching
        case .startled: return time < 1.6 ? .arched : .crouching
        case .stretch: return time < 1.9 ? .stretching : .standing
        }
    }

    /// A shower of lights and two comets: the cat leaves or comes home. `auto` takes the chance to change its style.
    func poof() {
        if magicStyle == .auto { change(to: .next(after: style)) }
        guard isMagical else { return }
        magic = 1
        burst(.light, count: 10, height: 1.2, width: 0.5, push: 2.6)
    }

    /// Dust and lights where a paw lands, and dreams that float up while it naps.
    private func sparkle() {
        if gait > 0.6 {
            let shown = pose.walking(distance: walked, amount: gait)
            let feet = [shown.backNear, shown.frontNear, shown.backFar, shown.frontFar]
            let cycle = walked / CatPose.strideCycle
            for (index, offset) in [CGFloat(0), 0.75, 0.5, 0.25].enumerated() {
                let count = Int(floor(cycle + offset))
                guard count != lastLandings[index] else { continue }
                lastLandings[index] = count
                motes.append(CatMote(kind: .dust, position: CGPoint(x: position + (feet[index].x - 0.1) * radius * facing, y: radius * 0.06),
                                     velocity: CGVector(dx: -facing * radius * 0.7, dy: radius * 0.35), life: 0.7, size: radius * 0.26, spin: 0, color: Color(hex: "#D9D3CC")))
                guard index.isMultiple(of: 2) || Bool.random() else { continue }
                motes.append(CatMote(kind: .light, position: CGPoint(x: position + feet[index].x * radius * facing, y: radius * 0.08),
                                     velocity: CGVector(dx: -facing * radius * 0.5, dy: radius * 1.3), life: 0.85, size: radius * 0.09, spin: CGFloat(count),
                                     color: nextColor()))
            }
        }
        guard act == .nap, clock - lastAmbient > 1.6 else { return }
        lastAmbient = clock
        motes.append(CatMote(kind: .light, position: CGPoint(x: position + radius * 0.9 * facing, y: radius * 1.5), velocity: CGVector(dx: 0, dy: radius * 0.5),
                             life: 2.2, size: radius * 0.1, spin: .random(in: 0...6), color: nextColor()))
    }

    private func nextColor() -> Color {
        colorIndex += 1
        return style.colors[colorIndex % style.colors.count]
    }

    /// Sizes and speeds in head radii, so it looks the same on every cat.
    private func burst(_ kind: CatMote.Kind, count: Int, height: CGFloat, width: CGFloat, push: CGFloat) {
        guard kind != .light || isMagical else { return }
        for _ in 0..<count {
            let side = CGFloat.random(in: -1...1)
            let size: CGFloat = switch kind {
            case .dust: .random(in: 0.16...0.3)
            case .light: .random(in: 0.07...0.13)
            case .heart: .random(in: 0.22...0.34)
            }
            let color: Color = switch kind {
            case .dust: Color(hex: "#D9D3CC")
            case .light: nextColor()
            case .heart: Color(hex: "#FF5C7F")
            }
            motes.append(CatMote(kind: kind, position: CGPoint(x: position + side * width * radius, y: (height + .random(in: 0...0.2)) * radius),
                                 velocity: CGVector(dx: side * push * radius, dy: .random(in: 0.1...0.5) * push * radius),
                                 life: .random(in: 0.6...1.1), size: size * radius, spin: .random(in: 0...6), color: color))
        }
    }

    // MARK: - Drawing

    /// One frame of a cat that lives in a view, without ever waiting for the GPU: shows the moment that was prepared
    /// one frame ago, then moves on and starts the fur of the next one. Fur, face and lights always belong to the same
    /// moment. When the GPU is late the cat holds still for a frame and nothing else in the app waits.
    /// `dress` sets what it wears.
    func play(_ context: GraphicsContext, radius: CGFloat, look: CGPoint, hasReflection: Bool, dress: () -> Void) {
        let origin = CGPoint(x: context.transform.tx, y: context.transform.ty), scale = context.environment.displayScale
        if lastPicture == nil && render == nil {
            dress()
            update(radius: radius, look: look)
            startFur(origin: origin, scale: scale, radius: radius)
        }
        collectFur(patience: lastPicture == nil ? 1 : 0)
        paint(context, radius: radius, hasReflection: hasReflection)
        guard render == nil else { return }
        dress()
        update(radius: radius, look: look)
        startFur(origin: origin, scale: scale, radius: radius)
    }

    /// Draws this very moment and waits for its fur. For the walks, where the window moves along with the cat, and for
    /// still pictures. The origin is between the paws, on the floor.
    func draw(_ context: GraphicsContext, radius: CGFloat, hasReflection: Bool = false, isOnDesktop: Bool = false) {
        let patience = lastPicture == nil ? 1 : 0.012
        collectFur(patience: patience)
        if render == nil {
            startFur(origin: CGPoint(x: context.transform.tx, y: context.transform.ty), scale: context.environment.displayScale, radius: radius)
            collectFur(patience: patience)
        }
        paint(context, radius: radius, hasReflection: hasReflection, isOnDesktop: isOnDesktop)
    }

    /// This moment, with the fur that is there. On the desktop there is no backdrop of its own behind the cat: pale glows
    /// there look like broken pixels on the wallpaper. Shadow, reflection and lights show only on a big cat: on a small one
    /// they are specks of a pixel or two.
    func paint(_ context: GraphicsContext, radius: CGFloat, hasReflection: Bool, isOnDesktop: Bool = false) {
        let ahead = moment
        if let shownMoment { moment = shownMoment }
        defer { moment = ahead }
        let shown = pose.walking(distance: walked, amount: gait)
        let picture = lastPicture
        let ground = isOnDesktop ? smooth((radius - 14) / 20) : 1
        if ground > 0 {
            var floor = context
            floor.opacity *= Double(ground)
            engine.drawFloorShadow(floor, pose: shown, radius: radius, facing: facing, strength: max(0.15, 1 - lift * 0.6))
            if !isOnDesktop { drawAura(context, radius: radius) }
            if hasReflection { drawReflection(floor, pose: shown, radius: radius, picture: picture) }
        }
        engine.drawLaptop(context, radius: radius, facing: facing, amount: typing, light: Color(hex: "#7CC7FF"))
        func drawMotes(_ kinds: [CatMote.Kind]) {
            for mote in motes where kinds.contains(mote.kind) { mote.draw(context, at: CGPoint(x: mote.position.x - position, y: -mote.position.y)) }
        }
        let time = CGFloat(clock)
        func drawLights(isFront: Bool) {
            guard isMagical, ground > 0 else { return }
            var lights = context
            lights.opacity *= styleStrength * Double(ground)
            style.drawLights(lights, radius: radius, time: time, isFront: isFront, isOnDesktop: isOnDesktop)
            guard !isOnDesktop else { return }
            if !isFront { style.drawTrail(context, radius: radius, time: time, facing: facing, strength: gait * 0.7) }
            style.drawComets(context, radius: radius, time: time, strength: magic, isFront: isFront)
        }
        func drawSpells(isFront: Bool) {
            for (spell, start) in spells { spell.draw(context, radius: radius, age: CGFloat(clock - start), colors: spellColors, isFront: isFront) }
        }
        drawLights(isFront: false)
        drawSpells(isFront: false)
        CatSpell.drawTouch(context, radius: radius, age: CGFloat(clock - touchedAt), colors: spellColors)
        if !isOnDesktop { drawMotes([.dust]) }
        drawCat(context, pose: shown, radius: radius, picture: picture)
        drawMotes(ground > 0 ? [.light, .heart] : [.heart])
        drawLights(isFront: true)
        drawSpells(isFront: true)
        if let butterfly {
            BotEngine.drawButterfly(context, at: CGPoint(x: butterfly.x * radius * facing, y: butterfly.y * radius), size: radius * 0.27, time: time, colors: spellColors)
        }
    }

    /// Clicks and butterflies keep their colors when the lights are off.
    private var spellColors: [Color] { (style == .off ? .stardust : style).colors }

    /// A soft glow behind the cat, and light on the floor, that swell when there is magic in the air.
    private func drawAura(_ context: GraphicsContext, radius: CGFloat) {
        guard isMagical else { return }
        let strength = 0.04 + 0.5 * magic
        let color = style.colors[0]
        let center = CGPoint(x: radius * 0.2 * facing, y: -radius * 1.5)
        context.fill(Path(ellipseIn: CGRect(x: center.x - radius * 2.2, y: center.y - radius * 2.1, width: radius * 4.4, height: radius * 4.2)),
                     with: .radialGradient(Gradient(colors: [color.opacity(Double(strength)), color.opacity(0)]), center: center, startRadius: 0, endRadius: radius * 2.1))
        var floor = context
        floor.scaleBy(x: 1, y: 0.22)
        floor.fill(Path(ellipseIn: CGRect(x: -radius * 2.4, y: -radius * 2.4, width: radius * 4.8, height: radius * 4.8)),
                   with: .radialGradient(Gradient(colors: [color.opacity(Double(0.6 * magic)), color.opacity(0)]), center: .zero, startRadius: 0, endRadius: radius * 2.4))
    }

    /// Starts this moment's fur. The picture sits exactly on screen pixels and the cat moves inside it by parts of a
    /// pixel, so a slow walk stays sharp and even. `origin` is where the floor between the paws is drawn.
    private func startFur(origin: CGPoint, scale pixelScale: CGFloat, radius: CGFloat) {
        guard let renderer = CatRenderer.shared else { return }
        engine.cat.pixelScale = pixelScale
        // Fine fur is only worth drawing where a hair is wider than a pixel.
        engine.cat.detail = max(0, min(1, (radius * pixelScale - 12) / 16))
        // Past this many pixels the fur of a big cat looks the same and only costs time.
        let scale = min(pixelScale, Self.sharpestFur / radius)
        let reach = CatRenderer.reach
        let onScreen = CGPoint(x: origin.x * scale, y: (origin.y - lift * radius) * scale)
        let corner = CGPoint(x: floor(onScreen.x - reach.side * radius * scale), y: floor(onScreen.y - reach.up * radius * scale))
        let paws = CGPoint(x: onScreen.x - corner.x, y: onScreen.y - corner.y)
        let pixels = radius * scale
        let width = Int(ceil(paws.x + reach.side * pixels)), height = Int(ceil(paws.y + reach.down * pixels))
        let sway = sin(walked / CatPose.strideCycle * 2 * .pi) * 0.09 * gait
        let frame = engine.catFrame(pose: pose.walking(distance: walked, amount: gait), facing: facing, raisedPaw: raisedPaw, swing: swing, sway: sway,
                                    detail: engine.cat.detail, pawReach: pawReach)
        guard let job = renderer.start(frame, width: width, height: height, floor: paws, pixelsPerRadius: pixels) else { return }
        render = (job, CGRect(x: -paws.x / pixels, y: -paws.y / pixels, width: CGFloat(width) / pixels, height: CGFloat(height) / pixels), moment, frame.raisedPaw)
    }

    /// Takes the fur from the GPU if it is done within `patience` seconds. Otherwise the last pictures stay.
    private func collectFur(patience: TimeInterval) {
        guard let (job, area, moment, paw) = render, job.isReady(patience: patience) else { return }
        render = nil
        guard let body = job.picture else { return }
        shownMoment = moment
        shownPaw = paw
        lastPicture = CatPicture(body: body, area: area)
    }

    /// Sits still and looks at you, a few seconds in, with its fur on the way. For the still pictures in Settings.
    func poseForPortrait(origin: CGPoint, scale: CGFloat, radius: CGFloat) async {
        isGuided = true
        nextGlance = .infinity
        for _ in 0..<60 { update(radius: radius, look: .zero, advancing: 0.05) }
        startFur(origin: origin, scale: scale, radius: radius)
        while let render, !render.job.isReady(patience: 0), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(3)) }
        collectFur(patience: 0)
    }

    private func drawCat(_ context: GraphicsContext, pose: CatPose, radius: CGFloat, picture: CatPicture?) {
        var cat = context
        cat.translateBy(x: 0, y: -lift * radius)
        cat.opacity *= Double(spells.map { $0.spell.presence(age: CGFloat(clock - $0.start)) }.min() ?? 1)
        engine.drawFullCat(cat, pose: pose, radius: radius, facing: facing, paw: shownPaw, picture: picture)
    }

    /// The cat upside down in a polished floor, gone within a third of its head.
    private func drawReflection(_ context: GraphicsContext, pose: CatPose, radius: CGFloat, picture: CatPicture?) {
        let particles = engine.particles
        engine.particles = []
        defer { engine.particles = particles }
        let depth = radius * 0.62
        let area = CGRect(x: -radius * 3, y: 0, width: radius * 6, height: depth)
        var mirror = context
        mirror.clip(to: Path(area))
        mirror.opacity *= 0.42
        mirror.drawLayer { layer in
            var flipped = layer
            flipped.scaleBy(x: 1, y: -1)
            drawCat(flipped, pose: pose, radius: radius, picture: picture)
            layer.blendMode = .destinationIn
            layer.fill(Path(area.insetBy(dx: -2, dy: -2)), with: .linearGradient(Gradient(colors: [.black, .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: depth)))
        }
    }
}

/// A canvas sized to one cat. The head radius follows from the size, so SwiftUI can animate the cat between sizes.
enum CatCanvas {
    static let widthInRadii: CGFloat = 6
    static let heightInRadii: CGFloat = 5
    /// Share of the height above the floor.
    static let floor: CGFloat = 0.86

    static func size(radius: CGFloat) -> CGSize { CGSize(width: radius * widthInRadii, height: radius * heightInRadii) }
}

/// The cat at home in the island.
struct CatIslandView: View {
    let model: IslandModel
    let preferences: Preferences
    let puppet: CatPuppet
    @State private var restingFrameRate: Double?

    var body: some View {
        // Every frame while it moves or while you look at it in the open island, fewer for a small cat at rest.
        let frameRate = model.mode == .compact ? restingFrameRate ?? 60 : 60
        TimelineView(.animation(minimumInterval: 1 / frameRate, paused: model.mode == .hidden || model.isCatOut)) { timeline in
            Canvas { context, size in
                // On a walk the strip moves the puppet. A paused timeline still redraws when the pointer moves.
                guard !model.isCatOut else { return }
                var floor = context
                floor.translateBy(x: size.width / 2, y: size.height * CatCanvas.floor)
                // The small island ends right under the paws, so a reflection would land on the wallpaper.
                puppet.play(floor, radius: size.height / CatCanvas.heightInRadii, look: model.look, hasReflection: model.mode == .expanded) {
                    puppet.engine.wear(preferences.character, color: preferences.characterColor)
                    puppet.magicStyle = preferences.catMagic
                    puppet.engine.tgEs = model.botHovered ? 1.08 : 1
                    puppet.engine.setOutfit(Outfit.resolved(selection: preferences.outfit, date: timeline.date, calendar: .current))
                    puppet.pet(model.botHovered)
                }
                // State must not change while SwiftUI draws, so right after.
                if puppet.restingFrameRate != restingFrameRate { Task { restingFrameRate = puppet.restingFrameRate } }
            }
        }
        .onChange(of: model.botState) { _, newState in puppet.setState(newState) }
        .onChange(of: model.pokeCount) { _, _ in puppet.click() }
        .onChange(of: model.emoteCount) { _, _ in puppet.engine.triggerEmote(model.lastEmote) }
        .onAppear { puppet.setState(model.botState) }
    }
}
