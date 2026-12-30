import Observation
import QuartzCore
import SwiftUI

/// What a cat is doing with its whole body.
enum CatAct: CaseIterable {
    case sit, walk, wash, butterfly, nap, stretch, type, wave, wonder, startled, cheer, crouch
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
    private var lastStep = 0
    private var jumpsSeen = 0
    private var isPetted = false
    private var clock: TimeInterval = 0
    private var lastFrame = CACurrentMediaTime()
    /// On a walk `CatWalk` picks the acts. At home the agent's state and the cat's own whims do.
    var isGuided = false
    private var radius: CGFloat = 20

    init() { engine.cat.hasBody = true }

    func setState(_ state: BotState) {
        engine.setState(state, force: true)
        if !isGuided { settle() }
    }

    func begin(_ next: CatAct) {
        guard next != act else { return }
        act = next
        actTime = 0
        restedFor = 0
        switch next {
        case .stretch: engine.play(.yawn)
        case .startled: hop(3.4)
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

    /// `look` is where the pointer is from the cat, -1 to 1 each way.
    func update(radius: CGFloat, look: CGPoint) {
        let now = CACurrentMediaTime()
        let passed = min(0.05, max(0.001, now - lastFrame))
        lastFrame = now
        clock += passed
        actTime += passed
        self.radius = radius
        if !isGuided { chooseAct(passed: passed) }
        if engine.cat.jumps != jumpsSeen {
            jumpsSeen = engine.cat.jumps
            hop(4.2)
            burst(.glitter, count: 7, height: 1.4, width: 1, push: 2.2)
        }
        move(CGFloat(passed))
        watch(look: look)
        perform(now: now, passed: CGFloat(passed))
        for index in motes.indices { motes[index].move(passed) }
        motes.removeAll { $0.age >= $0.life }
        engine.update(dt: passed)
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
            case 5: hop(2.4)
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
        facingVelocity += (75 * (facingTarget - facing) - 15 * facingVelocity) * passed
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
        }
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
        // Alive even when it does nothing: breathing, and a slow shift of weight.
        let breath = sin(slow * (act == .nap ? 1.5 : 2.3))
        target.bodySize.height *= 1 + breath * (act == .nap ? 0.05 : 0.022)
        target.body.y -= breath * 0.012
        target.head.y -= breath * 0.022
        target.head.x += sin(slow * 0.73) * 0.03
        target.lean += sin(slow * 0.51) * 0.018
        var paw: CGPoint?
        var eyes = gaze
        butterfly = nil

        switch act {
        case .walk:
            eyes = CGPoint(x: facing * 0.62 + gaze.x * 0.2, y: gaze.y * 0.4)
        case .wash:
            // Lick, lick, then over the cheek and the ear.
            let stroke = (time / 1.7).truncatingRemainder(dividingBy: 1)
            let rub = stroke < 0.4 ? 0 : sin((stroke - 0.4) / 0.6 * .pi)
            let lick = stroke < 0.4 ? sin(stroke / 0.4 * .pi * 4) * 0.05 : 0
            paw = CGPoint(x: 0.42 + 0.36 * rub, y: -1.12 - 0.72 * rub + lick)
            target.head.y += 0.07 - 0.05 * rub + lick
            target.head.x += 0.05 * rub
            eyes = CGPoint(x: facing * 0.3, y: -0.35 + 0.3 * rub)
            engine.cat.tongue = stroke < 0.4 ? 1 : 0
            engine.eyeOverride = .closed
            engine.eyeOverrideUntil = now + 0.08
        case .butterfly:
            let leave = max(0, time - 6)
            let flight = CGPoint(x: 1.5 + 0.35 * sin(time * 1.3) + 0.12 * sin(time * 5.1) + leave * 3,
                                 y: -1.75 + 0.42 * sin(time * 2.1 + 0.6) + 0.1 * sin(time * 6.3) - leave * 1.6)
            butterfly = flight
            eyes = CGPoint(x: facing * min(1, flight.x * 0.6), y: (-flight.y - 1.5) * 0.9)
            target.head.x += (flight.x - 1.4) * 0.1
            target.lean += (flight.x - 1.4) * 0.06
            let swipe = sin(time * 2.6)
            if swipe > 0.1 && leave == 0 { paw = CGPoint(x: 0.6 + 0.62 * swipe, y: -0.7 - 0.7 * swipe) }
        case .type:
            target.frontNear.y -= max(0, sin(slow * 15)) * 0.16
            target.frontFar.y -= max(0, sin(slow * 15 + 2.6)) * 0.16
            target.head.y += sin(slow * 7.5) * 0.012
            eyes = clock - pointerMovedAt < 1.2 ? gaze : CGPoint(x: facing * 0.42, y: -0.32)
        case .wave:
            paw = CGPoint(x: 1.12 + 0.12 * sin(time * 8.5), y: -1.42 + 0.06 * cos(time * 8.5))
            target.lean -= 0.05
            target.head.x -= 0.12
            if time.truncatingRemainder(dividingBy: 1.7) < passed { hop(1.9) }
        case .wonder:
            target.head.x += sin(time * 1.4) * 0.09
        case .cheer:
            if time.truncatingRemainder(dividingBy: 0.75) < passed && time < 3 {
                hop(3.3)
                burst(.glitter, count: 4, height: 1.6, width: 1, push: 2)
            }
        case .crouch:
            target.body.x += sin(time * 24) * 0.05
        case .nap:
            eyes = .zero
            engine.eyeOverride = .closed
            engine.eyeOverrideUntil = now + 0.08
            if clock - lastMote > 1.5 {
                lastMote = clock
                engine.emit(.z, count: 1)
            }
        case .sit, .stretch, .startled: break
        }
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
        if gait > 0.3 {
            let step = Int(walked / radius / CatPose.strideCycle * 2)
            if step != lastStep {
                lastStep = step
                burst(.dust, count: 1, height: 0, width: 0.3, push: 0.4)
            }
        }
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
        case .sit, .wash, .butterfly, .wave, .wonder: return .sitting
        case .type: return .typing
        case .walk, .cheer: return .standing
        case .nap: return .loafing
        case .crouch: return .crouching
        case .startled: return time < 1.6 ? .arched : .crouching
        case .stretch: return time < 1.9 ? .stretching : .standing
        }
    }

    /// Sizes and speeds in head radii, so it looks the same on every cat.
    private func burst(_ kind: CatMote.Kind, count: Int, height: CGFloat, width: CGFloat, push: CGFloat) {
        for _ in 0..<count {
            let side = CGFloat.random(in: -1...1)
            let size: CGFloat = switch kind {
            case .dust: .random(in: 0.16...0.3)
            case .glitter: .random(in: 0.13...0.24)
            case .fluff: .random(in: 0.07...0.12)
            case .heart: .random(in: 0.22...0.34)
            }
            let color: Color = switch kind {
            case .dust: Color(hex: "#D9D3CC")
            case .glitter: CatMote.glitterColors.randomElement() ?? .white
            case .fluff: engine.bodyTop
            case .heart: Color(hex: "#FF5C7F")
            }
            motes.append(CatMote(kind: kind, position: CGPoint(x: position + side * width * radius, y: (height + .random(in: 0...0.2)) * radius),
                                 velocity: CGVector(dx: side * push * radius, dy: .random(in: 0.1...0.5) * push * radius),
                                 life: .random(in: 0.6...1.1), size: size * radius, spin: .random(in: 0...6), color: color))
        }
    }

    // MARK: - Drawing

    /// Draws with the origin between the paws, on the floor.
    func draw(_ context: GraphicsContext, radius: CGFloat, hasReflection: Bool = true) {
        let shown = pose.stepping(distance: walked / radius, amount: gait)
        engine.drawFloorShadow(context, pose: shown, radius: radius, facing: facing, strength: max(0.15, 1 - lift * 0.6))
        if hasReflection { drawReflection(context, pose: shown, radius: radius) }
        engine.drawLaptop(context, radius: radius, facing: facing, amount: typing, light: Color(hex: "#7CC7FF"))
        for mote in motes { mote.draw(context, at: CGPoint(x: mote.position.x - position, y: -mote.position.y)) }
        var lit = context
        lit.addFilter(.shadow(color: .black.opacity(0.32), radius: radius * 0.12, y: radius * 0.06))
        lit.drawLayer { layer in drawCat(layer, pose: shown, radius: radius) }
        if let butterfly {
            engine.drawButterfly(context, at: CGPoint(x: butterfly.x * radius * facing, y: butterfly.y * radius), size: radius * 0.27, time: CGFloat(clock))
        }
    }

    private func drawCat(_ context: GraphicsContext, pose: CatPose, radius: CGFloat) {
        var cat = context
        cat.translateBy(x: 0, y: -lift * radius)
        engine.drawFullCat(cat, pose: pose, radius: radius, facing: facing, raisedPaw: raisedPaw, swing: swing)
    }

    /// The cat upside down in a polished floor, gone within a third of its head.
    private func drawReflection(_ context: GraphicsContext, pose: CatPose, radius: CGFloat) {
        let particles = engine.particles
        engine.particles = []
        defer { engine.particles = particles }
        let depth = radius * 0.62
        let area = CGRect(x: -radius * 3, y: 0, width: radius * 6, height: depth)
        var mirror = context
        mirror.clip(to: Path(area))
        mirror.opacity = 0.34
        mirror.drawLayer { layer in
            var flipped = layer
            flipped.scaleBy(x: 1, y: -1)
            drawCat(flipped, pose: pose, radius: radius)
            layer.blendMode = .destinationIn
            layer.fill(Path(area), with: .linearGradient(Gradient(colors: [.black, .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: depth)))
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
    static func draw(_ puppet: CatPuppet, in context: GraphicsContext, size: CGSize, shift: CGFloat = 0, hasReflection: Bool = true) {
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

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: model.mode == .hidden || model.isCatOut)) { timeline in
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
