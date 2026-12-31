import CoreGraphics
import Foundation

/// A big cat with the whole screen for a floor, seen a little from above: high up is far away, so the cat is smaller there.
/// It never ends by itself.
struct CatRoam {
    /// Head radii per second: a relaxed walk, and a sudden run across the room.
    static let walkSpeed: CGFloat = 2.2
    static let dashSpeed: CGFloat = 5
    /// Steeper than this the paws would slide sideways.
    static let steepest: CGFloat = 0.5

    let screen: CGSize
    private(set) var feet: CGPoint
    private(set) var act = CatAct.sit
    /// 1 right, -1 left.
    private(set) var facing: CGFloat = 1
    private var acts: [CatAct] = []
    private var remaining: TimeInterval = CatPuppet.length(of: .sit)
    private var destination: CGPoint?
    private var topSpeed = CatRoam.walkSpeed
    private var speed: CGFloat = 0

    init(screen: CGSize) {
        self.screen = screen
        feet = CGPoint(x: screen.width * .random(in: 0.35...0.65), y: screen.height * 0.72)
    }

    /// Half a head, in points: a whole cat is about a quarter of the screen tall up close.
    var radius: CGFloat { radius(at: feet.y) }

    func radius(at floor: CGFloat) -> CGFloat {
        let nearness = (floor - depth.lowerBound) / (depth.upperBound - depth.lowerBound)
        return screen.height * (0.048 + 0.03 * nearness)
    }

    /// Where the paws may be, from the top.
    var depth: ClosedRange<CGFloat> { screen.height * 0.27...screen.height * 0.96 }

    var width: ClosedRange<CGFloat> {
        let margin = screen.height * 0.13
        return margin...screen.width - margin
    }

    mutating func step(_ passed: TimeInterval) {
        guard remaining <= 0 else {
            remaining -= passed
            speed = 0
            guard remaining <= 0 else { return }
            if !acts.isEmpty { return start(acts.removeFirst()) }
            if destination == nil { return setOff() }
            return
        }
        guard let destination else { return setOff() }
        let way = CGPoint(x: destination.x - feet.x, y: destination.y - feet.y)
        let distance = hypot(way.x, way.y)
        let wanted = topSpeed * radius * max(0.14, min(1, distance / (radius * 1.4)))
        speed += (wanted - speed) * min(1, CGFloat(passed) * 3.2)
        let stride = speed * CGFloat(passed)
        guard distance > max(stride, 0.5) else {
            feet = destination
            self.destination = nil
            acts = Self.plans.randomElement() ?? [.sit]
            return start(acts.removeFirst())
        }
        feet.x += way.x / distance * stride
        feet.y += way.y / distance * stride
    }

    private static let plans: [[CatAct]] = [
        [.sit], [.wash], [.butterfly], [.sit, .spell], [.stretch], [.cheer], [.wave], [.butterfly, .wash], [.nap, .stretch], [.crouch], [.crouch],
    ]

    /// Picks the next place and turns to it. After a crouch it runs.
    private mutating func setOff() {
        topSpeed = act == .crouch ? Self.dashSpeed : Self.walkSpeed
        let shortest = screen.width * 0.22
        let roomRight = width.upperBound - feet.x, roomLeft = feet.x - width.lowerBound
        let goesRight = roomLeft < shortest || (roomRight >= shortest && Bool.random())
        let across = CGFloat.random(in: shortest...max(shortest, goesRight ? roomRight : roomLeft))
        let slope = across * Self.steepest
        let nearest = max(depth.lowerBound, feet.y - slope), farthest = min(depth.upperBound, feet.y + slope)
        destination = CGPoint(x: feet.x + (goesRight ? across : -across), y: .random(in: nearest...farthest))
        let turnsRound = facing != (goesRight ? 1 : -1)
        facing = goesRight ? 1 : -1
        act = .walk
        remaining = turnsRound ? CatWalk.turnTime : CatWalk.riseTime
    }

    private mutating func start(_ next: CatAct) {
        act = next
        remaining = CatPuppet.length(of: next)
    }
}
