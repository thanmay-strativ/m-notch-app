import AppKit
import simd
import SwiftUI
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
            mostAtOnce = max(mostAtOnce, puppet.motes.filter { $0.kind == .light }.count)
        }
        #expect(mostAtOnce >= 2 && mostAtOnce < 12)
    }

    @MainActor @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) func theRendererDrawsAFurryCatThatStandsOnTheFloor() throws {
        let renderer = try #require(CatRenderer.shared, "the shader did not compile")
        let puppet = CatPuppet()
        puppet.engine.wear(.mikan, color: .pearl)
        let frame = puppet.engine.catFrame(pose: .standing, facing: 1, raisedPaw: nil, swing: 0, sway: 0, detail: 1)
        #expect(frame.packed.count == 52)
        let job = try #require(renderer.start(frame, width: 124, height: 80, floor: CGPoint(x: 62, y: 74), pixelsPerRadius: 20))
        #expect(job.isReady(patience: 5) && job.isReady(patience: 0), "ready stays ready")
        let picture = try #require(job.picture)
        let bytes = try #require(picture.dataProvider?.data as Data?)
        func coverage(_ column: Int, _ row: Int) -> UInt8 { bytes[(row * 124 + column) * 4 + 3] }
        #expect(coverage(78, 38) > 250, "the head is solid")
        #expect(coverage(2, 78) == 0 && coverage(120, 4) == 0, "the corners are empty")
        let lowestRow = (0..<80).last { row in (0..<124).contains { coverage($0, row) > 128 } }
        #expect(try abs(#require(lowestRow) - 74) <= 3, "the paws touch the floor")
    }

    /// The cat moves on while its fur is drawn. What shows must be the moment of the fur, and the cat must not lose its new one.
    @MainActor @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) func theFaceIsDrawnFromTheMomentOfItsFur() {
        let puppet = CatPuppet()
        puppet.isGuided = true
        func show(_ draw: @escaping (GraphicsContext) -> Void) {
            _ = ImageRenderer(content: Canvas { context, _ in draw(context) }.frame(width: 120, height: 100)).cgImage
        }
        show { puppet.draw($0, radius: 20) }
        let drawn = puppet.debugShownHeadHeight
        puppet.begin(.nap)
        for _ in 0..<60 { puppet.update(radius: 20, look: .zero, advancing: 1.0 / 60) }
        let now = puppet.debugHeadHeight
        #expect(drawn != nil && abs((drawn ?? 0) - now) > 0.3, "the head sank for the nap")
        show { puppet.paint($0, radius: 20, hasReflection: false) }
        #expect(puppet.debugShownHeadHeight == drawn && puppet.debugHeadHeight == now)
    }

    @MainActor @Test func aRaisedPawStartsOnTheFloorAndItsLegNeverStretches() {
        let engine = BotEngine()
        func leg(_ reach: CGFloat) -> [SIMD3<Float>] {
            Array(engine.catFrame(pose: .sitting, facing: 1, raisedPaw: SIMD3(1.9, -1.7, 0.7), swing: 0, sway: 0, detail: 1, pawReach: reach).legs[6..<9].map { SIMD3($0.x, $0.y, $0.z) })
        }
        var before = leg(0)
        #expect(simd_distance(leg(0.001)[2], before[2]) < 0.01 && simd_distance(leg(0.001)[1], before[1]) < 0.01)
        for step in 1...50 {
            let now = leg(CGFloat(step) / 50)
            #expect(simd_distance(now[2], before[2]) < 0.08, "no jump at \(step)")
            #expect(simd_distance(now[2], now[0]) < 1.06, "no stretching at \(step)")
            before = now
        }
    }

    /// The strip under the paws belongs to the wallpaper while the small cat walks.
    @MainActor @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) func aSmallCatOnTheDesktopLeavesTheWallpaperClean() throws {
        let puppet = CatPuppet()
        puppet.isGuided = true
        puppet.magicStyle = .aurora
        puppet.begin(.walk)
        for _ in 0..<60 { puppet.update(radius: 10, look: .zero, advancing: 1.0 / 60) }
        func touched(isOnDesktop: Bool) throws -> Int {
            let renderer = ImageRenderer(content: Canvas { context, _ in
                var floor = context
                floor.translateBy(x: 30, y: 43)
                puppet.draw(floor, radius: 10, hasReflection: true, isOnDesktop: isOnDesktop)
            }.frame(width: 60, height: 50))
            let image = try #require(renderer.cgImage)
            let space = CGColorSpaceCreateDeviceRGB()
            let pixels = try #require(CGContext(data: nil, width: 60, height: 50, bitsPerComponent: 8, bytesPerRow: 240, space: space,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            pixels.draw(image, in: CGRect(x: 0, y: 0, width: 60, height: 50))
            let bytes = try #require(pixels.data).assumingMemoryBound(to: UInt8.self)
            return (45..<50).reduce(0) { count, row in count + (0..<60).filter { bytes[row * 240 + $0 * 4 + 3] > 8 }.count }
        }
        #expect(try touched(isOnDesktop: false) > 20)
        #expect(try touched(isOnDesktop: true) == 0)
    }

    @MainActor @Test func autoMagicChangesByItselfAndNeverRepeats() {
        let puppet = CatPuppet()
        puppet.isGuided = true
        var seen = [puppet.style]
        for _ in 0..<(600 * 4) {
            puppet.update(radius: 10, look: .zero, advancing: 0.25)
            if puppet.style != seen.last { seen.append(puppet.style) }
        }
        #expect((6...12).contains(seen.count), "a new one every 50 to 100 seconds, got \(seen.count) in 10 minutes")
        #expect(!seen.contains(.off) && !seen.contains(.auto))
        puppet.magicStyle = .bubbles
        for _ in 0..<800 { puppet.update(radius: 10, look: .zero, advancing: 0.25) }
        #expect(puppet.style == .bubbles, "a style you pick stays")
    }

    @MainActor @Test(.disabled(if: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)) func clicksCastSpellsAndThreeQuickOnesCastTheFinale() {
        let puppet = CatPuppet()
        puppet.isGuided = true
        func pass(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { puppet.update(radius: 10, look: .zero, advancing: 1.0 / 60) } }
        var last: CatSpell?
        for _ in 0..<12 {
            puppet.click()
            #expect(puppet.spells.count == 1 && puppet.spells[0].spell != last)
            last = puppet.spells.first?.spell
            pass(3)
            #expect(puppet.spells.isEmpty && puppet.lift == 0, "\(String(describing: last)) ends and the cat stands again")
        }
        puppet.click(); puppet.click()
        #expect(puppet.spells.count == 2)
        puppet.click()
        #expect(puppet.spells.count == 3)
    }

    @MainActor @Test func aRestingCatNeedsFewerFramesUntilItMoves() {
        let puppet = CatPuppet()
        puppet.isGuided = true
        func pass(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { puppet.update(radius: 10, look: .zero, advancing: 1.0 / 60) } }
        puppet.engine.nextBlink = .infinity
        pass(2)
        #expect(puppet.restingFrameRate == 30)
        puppet.hop(3)
        #expect(puppet.restingFrameRate == nil, "a hop is drawn with every frame")
        puppet.engine.tweens = [:]
        puppet.begin(.walk)
        pass(2)
        #expect(puppet.restingFrameRate == nil, "so is a walk")
    }
}
