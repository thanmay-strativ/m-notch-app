import CoreGraphics
import Foundation

/// One walk along the menu bar: out of the notch, a stop on the way to look around, a longer stop at the far end, and
/// back home. Home may move while the cat is out (the small island closes), so it is asked for in every step.
struct CatWalk {
    enum Goal: Equatable { case spot(CGFloat), home }

    /// Head radii per second: a slow kitten toddle.
    static let topSpeed: CGFloat = 1.8
    static let turnTime: TimeInterval = 0.78
    /// Standing up after a sit, a wash or a nap before it sets off.
    static let riseTime: TimeInterval = 0.45

    private(set) var position: CGFloat
    private(set) var act = CatAct.walk
    /// 1 right, -1 left.
    private(set) var facing: CGFloat
    private(set) var isDone = false
    private var legs: [(goal: Goal, acts: [CatAct])]
    private var pending: [CatAct] = []
    private var remaining: TimeInterval = CatWalk.turnTime
    private var speed: CGFloat = 0

    init(from start: CGFloat, to end: CGFloat, acts: [CatAct]) {
        position = start
        facing = end >= start ? 1 : -1
        let middle = start + (end - start) * .random(in: 0.4...0.6)
        legs = [(.spot(middle), [.sit]), (.spot(end), acts), (.home, [])]
    }

    /// A wash or a butterfly or both, then a nap and a good stretch.
    static func randomActs() -> [CatAct] {
        ([[.wash], [.butterfly, .spell], [.butterfly, .wash], [.sit, .spell, .wash]].randomElement() ?? [.wash]) + [.nap, .stretch]
    }

    mutating func step(_ passed: TimeInterval, home: CGFloat, radius: CGFloat) {
        guard let leg = legs.first else { return isDone = true }
        if remaining > 0 {
            remaining -= passed
            speed = 0
            guard remaining <= 0 else { return }
            if pending.isEmpty {
                remaining = act == .walk ? 0 : Self.riseTime
                act = .walk
            } else {
                start(pending.removeFirst())
            }
            return
        }
        let destination: CGFloat = switch leg.goal {
        case .spot(let spot): spot
        case .home: home
        }
        let way = destination - position
        let newFacing: CGFloat = way >= 0 ? 1 : -1
        if newFacing != facing && abs(way) > 1 {
            facing = newFacing
            act = .walk
            remaining = Self.turnTime
            return
        }
        // Speeds up and slows down softly, and slows for a moment now and then, as kittens do.
        let wanted = Self.topSpeed * radius * max(0.14, min(1, abs(way) / (radius * 1.4))) * (0.86 + 0.14 * sin(position / radius * 0.55))
        speed += (wanted - speed) * min(1, CGFloat(passed) * 3.2)
        let distance = speed * CGFloat(passed)
        guard abs(way) <= max(distance, 0.3) else {
            position += facing * distance
            return
        }
        position = destination
        legs.removeFirst()
        guard !legs.isEmpty else { return isDone = true }
        pending = leg.acts
        if !pending.isEmpty { start(pending.removeFirst()) }
    }

    /// Drops everything and dashes home, in about a third of a second from anywhere.
    mutating func run(_ passed: TimeInterval, home: CGFloat, radius: CGFloat) {
        let way = home - position
        act = .walk
        facing = way >= 0 ? 1 : -1
        let distance = (abs(way) * 11 + radius * 4) * CGFloat(passed)
        position = abs(way) <= distance ? home : position + facing * distance
        isDone = position == home
    }

    private mutating func start(_ next: CatAct) {
        act = next
        remaining = CatPuppet.length(of: next)
    }
}
