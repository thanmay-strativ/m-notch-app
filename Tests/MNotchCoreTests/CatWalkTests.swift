import CoreGraphics
import Testing
@testable import MNotchCore

struct CatWalkTests {
    /// Runs a whole walk at 60 frames a second. Home moves at 20 s, as when the small island closes.
    private func stroll(from start: CGFloat, to end: CGFloat, homeLater: CGFloat) -> [CatWalk] {
        var walk = CatWalk(from: start, to: end, acts: [.wash, .nap])
        var frames = [walk]
        while !walk.isDone && frames.count < 60 * 180 {
            walk.step(1.0 / 60, home: frames.count < 1200 ? start : homeLater, radius: 10)
            frames.append(walk)
        }
        return frames
    }

    @Test(arguments: [(500, 240, 560), (900, 1200, 850)] as [(CGFloat, CGFloat, CGFloat)])
    func walksOutAndBackToWhereHomeIsNow(start: CGFloat, end: CGFloat, homeLater: CGFloat) {
        let frames = stroll(from: start, to: end, homeLater: homeLater)
        #expect(frames.last?.isDone == true && frames.last?.position == homeLater)
        #expect(frames.contains { $0.act == .nap && $0.position == end })
        #expect(frames[30].facing == (end > start ? 1 : -1))
        #expect(frames.last?.facing == (homeLater > end ? 1 : -1))
    }

    @Test func runsHomeAtOnceWhenNeeded() {
        var walk = CatWalk(from: 500, to: 160, acts: [.nap])
        while walk.position > 200 { walk.step(1.0 / 60, home: 500, radius: 10) }
        var frames = 0
        while !walk.isDone && frames < 60 {
            walk.run(1.0 / 60, home: 500, radius: 10)
            frames += 1
        }
        #expect(walk.position == 500 && frames < 36)
    }

    @Test func staysSlowAndNeverJumps() {
        let frames = stroll(from: 500, to: 240, homeLater: 560)
        for (before, after) in zip(frames, frames.dropFirst()) {
            #expect(abs(after.position - before.position) <= CatWalk.topSpeed * 10 / 60 + 0.31)
        }
    }

    @Test func aFootOnTheFloorDoesNotSlide() {
        let step: CGFloat = 0.01
        for distance in stride(from: CGFloat(0.02), to: CatPose.strideCycle * (CatPose.grounded - 0.05), by: 0.05) {
            let before = CatPose.standing.stepping(distance: distance, amount: 1).backNear
            let after = CatPose.standing.stepping(distance: distance + step, amount: 1).backNear
            #expect(after.y == 0 && abs(after.x + step - before.x) < 0.0001)
        }
    }

    @Test func aCatFitsTheMenuBar() {
        for notchHeight: CGFloat in [24, 32, 38] {
            let cat = IslandLayout.catPlacement(mode: .compact, islandSize: .zero, notchHeight: notchHeight)
            // A sitting cat is three head radii tall, ears included.
            #expect(cat.feet.y < notchHeight && cat.radius * 3 <= cat.feet.y)
        }
    }
}
