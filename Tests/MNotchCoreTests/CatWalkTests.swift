import CoreGraphics
import Foundation
import Metal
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
            let before = CatPose.standing.walking(distance: distance, amount: 1).backNear
            let after = CatPose.standing.walking(distance: distance + step, amount: 1).backNear
            #expect(after.y == 0 && abs(after.x + step - before.x) < 0.0001)
        }
    }

    @Test func aCatFitsTheMenuBar() {
        for notchHeight: CGFloat in [24, 32, 38] {
            let cat = IslandLayout.catPlacement(mode: .compact, islandSize: .zero, notchHeight: notchHeight)
            // A sitting cat is about 3.3 head radii tall, ears included.
            #expect(cat.feet.y < notchHeight && cat.radius * 3.3 <= cat.feet.y + 1)
        }
    }

    @MainActor @Test func aCatStandingStillTurnsWithAHop() {
        let puppet = CatPuppet()
        puppet.isGuided = true
        puppet.begin(.walk)
        for _ in 0..<60 { puppet.update(radius: 10, look: .zero, advancing: 1.0 / 60) }
        puppet.facingTarget = -1
        var highestHop: CGFloat = 0
        for _ in 0..<60 {
            puppet.update(radius: 10, look: .zero, advancing: 1.0 / 60)
            highestHop = max(highestHop, puppet.lift)
        }
        #expect(highestHop > 0.3)
        #expect(abs(puppet.facing + 1) < 0.02 && puppet.lift == 0)
    }

    @MainActor @Test func theFeetStayOnTheFloorWhileTheCatWalksSmoothly() {
        let puppet = CatPuppet()
        puppet.isGuided = true
        puppet.begin(.walk)
        var lastShift: CGFloat?
        for frame in 0..<240 {
            puppet.position += 1.6 * 10 / 60
            puppet.update(radius: 10, look: .zero, advancing: 1.0 / 60)
            let shift = puppet.debugHeadHeight
            if frame > 90, let lastShift { #expect(abs(shift - lastShift) < 0.06, "head jumped \(shift - lastShift) at frame \(frame)") }
            lastShift = shift
        }
    }

    @MainActor @Test func aWalkingCatDropsStardustWhereItsPawsLand() {
        let puppet = CatPuppet()
        puppet.isGuided = true
        puppet.begin(.walk)
        var mostAtOnce = 0
        for _ in 0..<240 {
            puppet.position += 1.6 * 10 / 60
            puppet.update(radius: 10, look: .zero, advancing: 1.0 / 60)
            mostAtOnce = max(mostAtOnce, puppet.motes.filter { $0.kind == .glitter }.count)
        }
        #expect(mostAtOnce >= 2 && mostAtOnce < 12)
    }

    @MainActor @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) func theRendererDrawsAFurryCatThatStandsOnTheFloor() throws {
        let renderer = try #require(CatRenderer.shared, "the shader did not compile")
        let puppet = CatPuppet()
        puppet.engine.wear(.mikan, color: .pearl)
        let frame = puppet.engine.catFrame(pose: .standing, facing: 1, raisedPaw: nil, swing: 0, sway: 0, detail: 1)
        #expect(frame.packed.count == 55)
        let picture = try #require(renderer.image(of: frame, width: 124, height: 80, floor: CGPoint(x: 62, y: 74), pixelsPerRadius: 20, isArm: false, patience: 5))
        let bytes = try #require(picture.dataProvider?.data as Data?)
        func coverage(_ column: Int, _ row: Int) -> UInt8 { bytes[(row * 124 + column) * 4 + 3] }
        #expect(coverage(78, 38) > 250, "the head is solid")
        #expect(coverage(2, 78) == 0 && coverage(120, 4) == 0, "the corners are empty")
        let lowestRow = (0..<80).last { row in (0..<124).contains { coverage($0, row) > 128 } }
        #expect(try abs(#require(lowestRow) - 74) <= 3, "the paws touch the floor")
    }

    @MainActor @Test func aRestingCatNeedsFewerFramesUntilItMoves() {
        let puppet = CatPuppet()
        puppet.isGuided = true
        func pass(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { puppet.update(radius: 10, look: .zero, advancing: 1.0 / 60) } }
        puppet.engine.nextBlink = .infinity
        pass(2)
        #expect(puppet.restingFrameRate == 15)
        puppet.hop(3)
        #expect(puppet.restingFrameRate == nil, "a hop is drawn with every frame")
        puppet.engine.tweens = [:]
        puppet.begin(.walk)
        pass(2)
        #expect(puppet.restingFrameRate == nil, "so is a walk")
    }
}
