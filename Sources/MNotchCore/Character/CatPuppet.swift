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
    /// Where the cat is along the floor and how far it has walked, in points.
    var position: CGFloat = 0
    private(set) var motes: [CatMote] = []

    private var pose = CatPose.sitting
    private var poseVelocity = CatPose.still
    private var facingVelocity: CGFloat = 0
    /// Which way the body points once any turn is done. `facing` follows it, through a hop when the cat stands still.
    private var committedFacing: CGFloat = 1
    private var turnAge: CGFloat = -1
    private static let turnHop: CGFloat = 0.15
    private static let turnFlip: CGFloat = 0.2
    private var gait: CGFloat = 0
    private var walked: CGFloat = 0
    private var lastPosition: CGFloat = 0
    private var speed: CGFloat = 0
    /// Height above the floor in head radii, for hops.
    private(set) var lift: CGFloat = 0
    private var liftVelocity: CGFloat = 0
    /// A pendulum that starts and stops of the body push around. The bell hangs on it and the tail trails with it.
    private var swing: CGFloat = 0
    private var swingVelocity: CGFloat = 0
    private var raisedPaw: CGPoint?
    private var pawReach: CGFloat = 0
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
    /// Magic in the air, 1 right after a spell, a poof or a landing, fading away. It makes the glow behind the cat brighter.
    private var magic: CGFloat = 0
    private var stage = 0
    private var lastLandings = [0, 0, 0, 0]
    private var lastAmbient: TimeInterval = 0
    private var colorIndex = 0
    /// Sparkles stay off when the Mac is set to reduce motion.
    private var isMagical = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var lastMotionCheck: TimeInterval = 0
    private var isPetted = false
    private var clock: TimeInterval = 0
    private var lastFrame = CACurrentMediaTime()
    /// On a walk `CatWalk` picks the acts. At home the agent's state and the cat's own whims do.
    var isGuided = false
    private var radius: CGFloat = 20
    private var lastPictures: CatPictures?

    init() { engine.cat.hasBody = CatRenderer.shared != nil }

    /// For tests: where the head is, in head radii.
    var debugHeadHeight: CGFloat { pose.walking(distance: walked / radius, amount: gait).head.y }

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

    // MARK: - Every frame

    /// Frames per second that are enough for a small cat that only breathes, or nil while it moves and needs them all.
    /// A blink, a trick, a hop, a turn, a raised paw or a pat all count as moving.
    var restingFrameRate: Double? {
        guard actTime > 1, engine.tweens.isEmpty, !isPetted, lift == 0, turnAge < 0, raisedPaw == nil, gait < 0.05, magic == 0 else { return nil }
        switch act {
        case .nap: return 10
        case .sit, .type: return 15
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
            isMagical = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
        if !isGuided { chooseAct(passed: passed) }
        if engine.cat.jumps != jumpsSeen {
            jumpsSeen = engine.cat.jumps
            hop(4.8)
            burst(.glitter, count: 7, height: 1.4, width: 1, push: 2.2)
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
        case .idle, .thinking, .dizzy: return .sit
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
        walked += abs(position - lastPosition)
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
            if impact > 0.5 { castRing(); burst(.glitter, count: 4, height: 0.3, width: 0.8, push: 1.8); magic = max(magic, 0.6) }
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
            burst(.glitter, count: 7, height: 0.9, width: 0.9, push: 1.8)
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
        var paw: CGPoint?
        var eyes = gaze
        butterfly = nil

        switch act {
        case .walk:
            eyes = CGPoint(x: facing * 0.62 + gaze.x * 0.2, y: gaze.y * 0.4)
            if isCrouchingToTurn { eyes = CGPoint(x: facingTarget * 0.9, y: 0) }
        case .wash:
            // Lick, lick, then over the cheek and the ear.
            let stroke = (time / 1.7).truncatingRemainder(dividingBy: 1)
            let rub = stroke < 0.4 ? 0 : sin((stroke - 0.4) / 0.6 * .pi)
            let lick = stroke < 0.4 ? sin(stroke / 0.4 * .pi * 4) * 0.05 : 0
            paw = CGPoint(x: target.head.x + 0.5 + 0.3 * rub, y: target.head.y + 0.6 - 0.62 * rub + lick)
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
            if swipe > 0.1 && leave == 0 { paw = CGPoint(x: target.head.x + 0.6 + 0.62 * swipe, y: target.head.y + 0.75 - 0.7 * swipe) }
        case .type:
            target.frontNear.y -= max(0, sin(slow * 15)) * 0.16
            target.frontFar.y -= max(0, sin(slow * 15 + 2.6)) * 0.16
            target.head.y += sin(slow * 7.5) * 0.012
            eyes = clock - pointerMovedAt < 1.2 ? gaze : CGPoint(x: facing * 0.42, y: -0.32)
        case .wave:
            paw = CGPoint(x: target.head.x + 1.08 + 0.12 * sin(time * 8.5), y: target.head.y + 0.25 + 0.06 * cos(time * 8.5))
            target.head.x -= 0.12
            if time.truncatingRemainder(dividingBy: 1.7) < passed { hop(2.8) }
        case .wonder:
            target.head.x += sin(time * 1.4) * 0.09
        case .cheer:
            if time.truncatingRemainder(dividingBy: 0.75) < passed && time < 3 {
                hop(4.6)
                burst(.glitter, count: 4, height: 1.6, width: 1, push: 2)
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
            // Eyes shut, head up, a magic circle opens on the floor, stars spiral up, and a flash at the end.
            let casting = time > 0.3 && time < 2.4
            if casting {
                engine.eyeOverride = .closed
                engine.eyeOverrideUntil = now + 0.08
                target.head.y -= 0.12
                target.tailStart = 4.1
                if clock - lastMote > 0.05 {
                    lastMote = clock
                    let angle = time * 6
                    let rise = (time - 0.3) / 2.1
                    motes.append(CatMote(kind: .glitter, position: CGPoint(x: position + cos(angle) * 1.4 * radius * (1 - rise * 0.5), y: (0.15 + rise * 2.6) * radius),
                                         velocity: CGVector(dx: -sin(angle) * radius * 0.6, dy: radius * 0.5), life: 0.9, size: radius * 0.24, spin: angle,
                                         color: CatMote.glitterColors[colorIndex % 4]))
                    colorIndex += 1
                }
            }
            if stage == 0 && time > 0.3 {
                stage = 1
                castRing()
                magic = max(magic, 0.7)
            }
            if stage == 1 && time > 2.4 {
                stage = 2
                magic = 1
                burst(.glitter, count: 14, height: 1.5, width: 0.6, push: 3.4)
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
            motes.append(CatMote(kind: .glitter, position: CGPoint(x: position + butterfly.x * radius * facing, y: -butterfly.y * radius),
                                 velocity: .zero, life: 0.7, size: radius * 0.14, spin: 0, color: CatMote.glitterColors[Int(clock * 7) % 4]))
        }
    }

    /// The paw leaves the floor and goes back to it on a curve, never by popping.
    private func movePaw(to goal: CGPoint?, passed: CGFloat) {
        let follow = 1 - pow(0.00002, passed)
        let rest = CGPoint(x: pose.frontNear.x, y: pose.frontNear.y)
        let current = raisedPaw ?? rest
        let destination = goal ?? rest
        pawReach += ((goal == nil ? 0 : 1) - pawReach) * follow
        let next = CGPoint(x: lerp(current.x, destination.x, follow), y: lerp(current.y, destination.y, follow))
        raisedPaw = goal == nil && pawReach < 0.03 ? nil : next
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

    /// A magic circle opening on the floor under the cat.
    func castRing() {
        guard isMagical else { return }
        motes.append(CatMote(kind: .ring, position: CGPoint(x: position, y: 0), velocity: .zero, life: 1.2, size: radius * 2.3, spin: .random(in: 0...6),
                             color: CatMote.glitterColors[colorIndex % 4]))
        colorIndex += 1
    }

    /// A shower of stars and a circle: the cat leaves or comes home, or lands a big hop.
    func poof() {
        guard isMagical else { return }
        magic = 1
        castRing()
        burst(.glitter, count: 10, height: 1.2, width: 0.5, push: 2.6)
    }

    /// Stardust where a paw lands, twinkles now and then, and dream wisps while it naps.
    private func sparkle() {
        if gait > 0.6 {
            let shown = pose.walking(distance: walked / radius, amount: gait)
            let feet = [shown.backNear, shown.frontNear, shown.backFar, shown.frontFar]
            let cycle = walked / radius / CatPose.strideCycle
            for (index, offset) in [CGFloat(0), 0.75, 0.5, 0.25].enumerated() {
                let count = Int(floor(cycle + offset))
                guard count != lastLandings[index] else { continue }
                lastLandings[index] = count
                motes.append(CatMote(kind: .dust, position: CGPoint(x: position + (feet[index].x - 0.1) * radius * facing, y: radius * 0.06),
                                     velocity: CGVector(dx: -facing * radius * 0.7, dy: radius * 0.35), life: 0.7, size: radius * 0.26, spin: 0, color: Color(hex: "#D9D3CC")))
                guard index.isMultiple(of: 2) || Bool.random() else { continue }
                motes.append(CatMote(kind: .glitter, position: CGPoint(x: position + feet[index].x * radius * facing, y: radius * 0.08),
                                     velocity: CGVector(dx: -facing * radius * 0.5, dy: radius * 1.3), life: 0.85, size: radius * 0.2, spin: CGFloat(count),
                                     color: CatMote.glitterColors[colorIndex % 4]))
                colorIndex += 1
            }
        }
        guard gait < 0.3, clock - lastAmbient > 1.1 else { return }
        lastAmbient = clock + .random(in: 0...1.4)
        if act == .nap {
            motes.append(CatMote(kind: .wisp, position: CGPoint(x: position + radius * 0.9 * facing, y: radius * 1.3), velocity: CGVector(dx: 0, dy: radius * 0.45),
                                 life: 2.2, size: radius * 0.16, spin: .random(in: 0...6), color: CatMote.glitterColors[colorIndex % 4]))
            colorIndex += 1
        } else {
            // Beside the cat, never over its face.
            let side: CGFloat = Bool.random() ? 1 : -1
            motes.append(CatMote(kind: .glitter, position: CGPoint(x: position + side * .random(in: 1.5...2.2) * radius, y: .random(in: 0.8...3) * radius),
                                 velocity: CGVector(dx: 0, dy: radius * 0.3), life: 1.1, size: radius * 0.24, spin: 0, color: CatMote.glitterColors[colorIndex % 4]))
            colorIndex += 1
        }
    }

    /// Sizes and speeds in head radii, so it looks the same on every cat.
    private func burst(_ kind: CatMote.Kind, count: Int, height: CGFloat, width: CGFloat, push: CGFloat) {
        for _ in 0..<count {
            let side = CGFloat.random(in: -1...1)
            let size: CGFloat = switch kind {
            case .dust: .random(in: 0.16...0.3)
            case .glitter: .random(in: 0.2...0.32)
            case .fluff: .random(in: 0.07...0.12)
            case .heart: .random(in: 0.22...0.34)
            case .ring: 1.9
            case .wisp: .random(in: 0.14...0.22)
            }
            let color: Color = switch kind {
            case .dust: Color(hex: "#D9D3CC")
            case .glitter: CatMote.glitterColors.randomElement() ?? .white
            case .fluff: engine.bodyTop
            case .heart: Color(hex: "#FF5C7F")
            case .ring, .wisp: CatMote.glitterColors.randomElement() ?? .white
            }
            motes.append(CatMote(kind: kind, position: CGPoint(x: position + side * width * radius, y: (height + .random(in: 0...0.2)) * radius),
                                 velocity: CGVector(dx: side * push * radius, dy: .random(in: 0.1...0.5) * push * radius),
                                 life: .random(in: 0.6...1.1), size: size * radius, spin: .random(in: 0...6), color: color))
        }
    }

    // MARK: - Drawing

    /// Draws with the origin between the paws, on the floor.
    func draw(_ context: GraphicsContext, radius: CGFloat, hasReflection: Bool = false) {
        let pixelScale = context.environment.displayScale
        engine.cat.pixelScale = pixelScale
        // Fine fur is only worth drawing where a hair is wider than a pixel.
        engine.cat.detail = max(0, min(1, (radius * pixelScale - 12) / 16))
        let shown = pose.walking(distance: walked / radius, amount: gait)
        let pictures = takePictures(context, pose: shown, radius: radius)
        engine.drawFloorShadow(context, pose: shown, radius: radius, facing: facing, strength: max(0.15, 1 - lift * 0.6))
        drawAura(context, radius: radius)
        if hasReflection { drawReflection(context, pose: shown, radius: radius, pictures: pictures) }
        engine.drawLaptop(context, radius: radius, facing: facing, amount: typing, light: Color(hex: "#7CC7FF"))
        func drawMotes(_ kinds: [CatMote.Kind]) {
            for mote in motes where kinds.contains(mote.kind) { mote.draw(context, at: CGPoint(x: mote.position.x - position, y: -mote.position.y)) }
        }
        drawMotes([.ring, .dust, .wisp])
        drawCat(context, pose: shown, radius: radius, pictures: pictures)
        // Sparkles and hearts shine over the fur.
        drawMotes([.glitter, .fluff, .heart])
        if let butterfly {
            engine.drawButterfly(context, at: CGPoint(x: butterfly.x * radius * facing, y: butterfly.y * radius), size: radius * 0.27, time: CGFloat(clock))
        }
    }

    /// A soft glow behind the cat that swells when there is magic in the air.
    private func drawAura(_ context: GraphicsContext, radius: CGFloat) {
        guard isMagical else { return }
        let strength = 0.04 + 0.5 * magic
        let color = CatMote.glitterColors[(colorIndex + 1) % 4]
        let center = CGPoint(x: radius * 0.2 * facing, y: -radius * 1.5)
        context.fill(Path(ellipseIn: CGRect(x: center.x - radius * 2.2, y: center.y - radius * 2.1, width: radius * 4.4, height: radius * 4.2)),
                     with: .radialGradient(Gradient(colors: [color.opacity(Double(strength)), .clear]), center: center, startRadius: 0, endRadius: radius * 2.1))
    }

    /// Renders this frame's fur. The picture sits exactly on screen pixels and the cat moves inside it by parts of a
    /// pixel, so a slow walk stays sharp and even.
    private func takePictures(_ context: GraphicsContext, pose: CatPose, radius: CGFloat) -> CatPictures? {
        guard let renderer = CatRenderer.shared else { return nil }
        let scale = engine.cat.pixelScale
        let reach = CatRenderer.reach
        let onScreen = CGPoint(x: context.transform.tx * scale, y: (context.transform.ty - lift * radius) * scale)
        let corner = CGPoint(x: floor(onScreen.x - reach.side * radius * scale), y: floor(onScreen.y - reach.up * radius * scale))
        let paws = CGPoint(x: onScreen.x - corner.x, y: onScreen.y - corner.y)
        let width = Int(ceil(paws.x + reach.side * radius * scale)), height = Int(ceil(paws.y + reach.down * radius * scale))
        let sway = sin(walked / radius / CatPose.strideCycle * 2 * .pi) * 0.09 * gait
        let frame = engine.catFrame(pose: pose, facing: facing, raisedPaw: raisedPaw, swing: swing, sway: sway, detail: engine.cat.detail)
        func picture(isArm: Bool) -> CGImage? {
            renderer.image(of: frame, width: width, height: height, floor: paws, pixelsPerRadius: radius * scale, isArm: isArm,
                           patience: lastPictures == nil ? 1 : 0.012)
        }
        guard let body = picture(isArm: false) else { return lastPictures }
        let pictures = CatPictures(body: body, arm: raisedPaw == nil ? nil : picture(isArm: true) ?? lastPictures?.arm,
                                   area: CGRect(x: -paws.x / scale, y: -paws.y / scale, width: CGFloat(width) / scale, height: CGFloat(height) / scale))
        lastPictures = pictures
        return pictures
    }

    private func drawCat(_ context: GraphicsContext, pose: CatPose, radius: CGFloat, pictures: CatPictures?) {
        var cat = context
        cat.translateBy(x: 0, y: -lift * radius)
        engine.drawFullCat(cat, pose: pose, radius: radius, facing: facing, raisedPaw: raisedPaw, pictures: pictures)
    }

    /// The cat upside down in a polished floor, gone within a third of its head.
    private func drawReflection(_ context: GraphicsContext, pose: CatPose, radius: CGFloat, pictures: CatPictures?) {
        let particles = engine.particles
        engine.particles = []
        defer { engine.particles = particles }
        let depth = radius * 0.62
        let area = CGRect(x: -radius * 3, y: 0, width: radius * 6, height: depth)
        var mirror = context
        mirror.clip(to: Path(area))
        mirror.opacity = 0.42
        mirror.drawLayer { layer in
            var flipped = layer
            flipped.scaleBy(x: 1, y: -1)
            drawCat(flipped, pose: pose, radius: radius, pictures: pictures)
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

    @MainActor
    static func draw(_ puppet: CatPuppet, in context: GraphicsContext, size: CGSize, shift: CGFloat = 0, hasReflection: Bool = false) {
        var floor = context
        floor.translateBy(x: size.width / 2 + shift, y: size.height * Self.floor)
        puppet.draw(floor, radius: size.height / heightInRadii, hasReflection: hasReflection)
    }
}

/// The cat at home in the island.
struct CatIslandView: View {
    let model: IslandModel
    let preferences: Preferences
    let puppet: CatPuppet
    @State private var restingFrameRate: Double?

    var body: some View {
        // The small island is a few pixels wide: half the frames are enough there.
        let frameRate = (restingFrameRate ?? 30) * (model.mode == .compact ? 1 : 2)
        TimelineView(.animation(minimumInterval: 1 / frameRate, paused: model.mode == .hidden || model.isCatOut)) { timeline in
            Canvas { context, size in
                // On a walk the strip moves the puppet. A paused timeline still redraws when the pointer moves.
                guard !model.isCatOut else { return }
                puppet.engine.wear(preferences.character, color: preferences.characterColor)
                puppet.engine.tgEs = model.botHovered ? 1.08 : 1
                puppet.engine.setOutfit(Outfit.resolved(selection: preferences.outfit, date: timeline.date, calendar: .current))
                puppet.pet(model.botHovered)
                puppet.update(radius: size.height / CatCanvas.heightInRadii, look: model.look)
                // The small island ends right under the paws, so a reflection would land on the wallpaper.
                CatCanvas.draw(puppet, in: context, size: size, hasReflection: model.mode == .expanded)
                // State must not change while SwiftUI draws, so right after.
                if puppet.restingFrameRate != restingFrameRate { Task { restingFrameRate = puppet.restingFrameRate } }
            }
        }
        .onChange(of: model.botState) { _, newState in puppet.setState(newState) }
        .onChange(of: model.pokeCount) { _, _ in puppet.engine.reactToClick() }
        .onChange(of: model.emoteCount) { _, _ in puppet.engine.triggerEmote(model.lastEmote) }
        .onAppear {
            puppet.setState(model.botState)
            puppet.engine.onDizzy = { [puppet, model] in
                puppet.setState(.dizzy)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.3) {
                    MainActor.assumeIsolated { puppet.setState(model.botState) }
                }
            }
        }
    }
}
