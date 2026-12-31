import AppKit
import Observation
import QuartzCore
import SwiftUI

/// Redraws the cat once per frame. Where it stands is separate, so SwiftUI moves a small canvas instead of redrawing a wide one.
@MainActor
@Observable
final class CatStrollScene {
    private(set) var frame = 0
    /// Between the paws, from the window's top left corner.
    @ObservationIgnored var feet = CGPoint(x: 0, y: 24)
    @ObservationIgnored var radius: CGFloat = 10

    func redraw() { frame += 1 }
}

struct CatStrollView: View {
    let scene: CatStrollScene
    let puppet: CatPuppet

    var body: some View {
        let frame = scene.frame
        let (feet, radius) = (scene.feet, scene.radius)
        let size = CatCanvas.size(radius: radius)
        // Whole points move the canvas and the rest moves the drawing: a slow walk in half-pixel jumps would shiver.
        let corner = CGPoint(x: (feet.x - size.width / 2).rounded(.down), y: (feet.y - size.height * CatCanvas.floor).rounded(.down))
        Canvas { context, _ in
            _ = frame // Captured on purpose: SwiftUI redraws a canvas only when something in its closure changed.
            var floor = context
            floor.translateBy(x: feet.x - corner.x, y: feet.y - corner.y)
            puppet.draw(floor, radius: radius, hasReflection: true, isOnDesktop: true)
        }
        .frame(width: size.width.rounded(.up) + 1, height: size.height.rounded(.up) + 1)
        .offset(x: corner.x, y: corner.y)
        // The canvas is taller than the strip. Without the zero minimums this frame would grow with it and be centered.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension IslandPanel {
    /// A see-through window for a cat outside the island. It never takes a click.
    static func forCat(_ scene: CatStrollScene, puppet: CatPuppet, levelOverMenuBar: Int, behavior: NSWindow.CollectionBehavior) -> IslandPanel {
        let panel = IslandPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 48),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + levelOverMenuBar)
        panel.collectionBehavior = behavior
        let hosting = NSHostingView(rootView: CatStrollView(scene: scene, puppet: puppet))
        hosting.sizingOptions = []
        panel.contentView = hosting
        return panel
    }
}

/// Now and then takes the cat out of the notch for a stroll along the menu bar, and only there. The window never takes
/// a click; resting the pointer on the cat pets it. Anything that needs the island brings it home at once.
@MainActor
final class CatStrollController: NSObject {
    static let firstPause: ClosedRange<TimeInterval> = 45...100
    static let pause: ClosedRange<TimeInterval> = 180...420
    static let distance: ClosedRange<CGFloat> = 130...340
    /// Petting holds the walk this long at most, so a parked pointer does not keep the cat out.
    static let longestPetting: TimeInterval = 10

    private let model: IslandModel
    private let preferences: Preferences
    private let scene = CatStrollScene()
    private let panel: IslandPanel
    private var walk: CatWalk?
    private var side: CGFloat = -1
    private var screen: NSScreen?
    private var link: CADisplayLink?
    private var lastTick: TimeInterval = 0
    private var pettedFor: TimeInterval = 0
    /// A walk asked for by hand while walks are off must not end at once.
    private var isPlanned = false
    private var isRunningHome = false
    private var restingFrameRate: Double?
    private var nextStroll = Date().addingTimeInterval(.random(in: CatStrollController.firstPause))

    private var puppet: CatPuppet { model.cat }

    init(model: IslandModel, preferences: Preferences) {
        self.model = model
        self.preferences = preferences
        // Over the island, so the cat is seen walking out of it. Without `fullScreenAuxiliary` it stays out of full-screen apps.
        panel = .forCat(scene, puppet: model.cat, levelOverMenuBar: 4, behavior: [.canJoinAllSpaces, .stationary, .ignoresCycle])
        super.init()
    }

    /// Called on every island poll: starts a walk when it is time, ends one when the island is needed.
    func check(isIslandFree: Bool, screen: NSScreen?) {
        let canWalk = isIslandFree && preferences.showCharacter
        if walk != nil {
            // The island follows the mouse to another screen: the cat cannot walk there.
            if screen != self.screen { comeHome(isInstant: true) } else if !canWalk || (isPlanned && !preferences.catStrolls) { comeHome() }
        } else if Date() >= nextStroll && canWalk && preferences.catStrolls && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            start(on: screen)
            isPlanned = walk != nil
        }
    }

    func start(on screen: NSScreen?) {
        guard walk == nil, let screen else { return }
        self.screen = screen
        let frame = screen.frame
        let placement = IslandLayout.catPlacement(mode: .compact, islandSize: .zero, notchHeight: model.notchHeight)
        // Out of the left ear of the small island, or either side of the notch when nothing shows.
        side = model.mode == .compact || Bool.random() ? -1 : 1
        let room = frame.width / 2 - model.notchWidth / 2 - 60
        guard room > Self.distance.lowerBound else { return }
        let edge = frame.width / 2 + side * (model.notchWidth / 2 + (model.mode == .compact ? IslandLayout.compactEarWidth : 0))
        let end = edge + side * .random(in: Self.distance.lowerBound...min(Self.distance.upperBound, room - 30))
        let position = home
        walk = CatWalk(from: position, to: end, acts: CatWalk.randomActs())
        pettedFor = 0
        isPlanned = false
        isRunningHome = false
        restingFrameRate = nil
        puppet.isGuided = true
        puppet.engine.setOutfit(Outfit.resolved(selection: preferences.outfit, date: Date(), calendar: .current), animated: false)
        puppet.engine.setState(.idle)
        if isHomeOffScreen { puppet.fallIn() }
        scene.radius = placement.radius
        scene.feet.y = placement.feet.y
        let height = (placement.feet.y + placement.radius * 0.7).rounded(.up)
        panel.setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: true)
        lastTick = CACurrentMediaTime()
        advance(0.001)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        model.isCatOut = true
        puppet.poof()
        let link = panel.contentView?.displayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Runs home. The island shows the cat only once it is there, so there are never two. When it cannot run
    /// (another character, the character is hidden, the screen is gone) it is simply home.
    func comeHome(isInstant: Bool = false) {
        guard walk != nil else { return }
        if isInstant || !preferences.showCharacter {
            finish()
            panel.orderOut(nil)
        } else {
            isRunningHome = true
        }
    }

    private func fadeOut() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.walk == nil else { return }
                self.panel.orderOut(nil)
            }
        }
    }

    private func finish() {
        link?.invalidate()
        link = nil
        walk = nil
        puppet.isGuided = false
        puppet.pet(false)
        puppet.setState(model.botState)
        puppet.poof()
        model.isCatOut = false
        nextStroll = Date().addingTimeInterval(.random(in: Self.pause))
    }

    /// Without a notch and with the island hidden there is nothing to come out of: the cat hops down from above the screen.
    private var isHomeOffScreen: Bool { model.mode == .hidden && !model.hasNotch }

    /// From the left edge of the screen: the cat's place in the small island, or just inside the notch.
    private var home: CGFloat {
        let middle = (screen?.frame.width ?? 0) / 2
        if model.mode == .compact {
            let size = IslandLayout.size(mode: .compact, notchWidth: model.notchWidth, notchHeight: model.notchHeight, expandedHeight: 0)
            return middle - size.width / 2 + IslandLayout.catPlacement(mode: .compact, islandSize: size, notchHeight: model.notchHeight).feet.x
        }
        if model.mode == .expanded {
            let size = CGSize(width: IslandLayout.expandedWidth, height: IslandLayout.minExpandedHeight)
            return middle - size.width / 2 + IslandLayout.catPlacement(mode: .expanded, islandSize: size, notchHeight: model.notchHeight).feet.x
        }
        return isHomeOffScreen ? middle : middle + side * (model.notchWidth / 2 - scene.radius * 2.2)
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let passed = min(0.15, max(0.001, now - lastTick))
        lastTick = now
        advance(passed)
    }

    private func advance(_ passed: TimeInterval) {
        guard var walk else { return }
        let isPetted = isPointerOnCat && pettedFor < Self.longestPetting
        if isRunningHome {
            walk.run(passed, home: home, radius: scene.radius)
        } else if isPetted {
            pettedFor += passed
        } else {
            walk.step(passed, home: home, radius: scene.radius)
        }
        self.walk = walk
        puppet.engine.wear(preferences.character, color: preferences.characterColor)
        puppet.magicStyle = preferences.catMagic
        guard !walk.isDone else {
            let endsInTheOpen = isHomeOffScreen
            finish()
            if endsInTheOpen { fadeOut() } else { panel.orderOut(nil) }
            return
        }
        puppet.begin(isPetted && !isRunningHome && walk.act == .walk ? .sit : walk.act)
        puppet.pet(isPetted && !isRunningHome)
        puppet.facingTarget = walk.facing
        puppet.position = walk.position
        puppet.update(radius: scene.radius, look: lookAtPointer(from: walk.position))
        scene.feet.x = walk.position
        scene.redraw()
        // Napping and sitting need fewer frames.
        if puppet.restingFrameRate != restingFrameRate {
            restingFrameRate = puppet.restingFrameRate
            let frameRate = Float(restingFrameRate ?? 60)
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, frameRate), maximum: frameRate, preferred: frameRate)
        }
    }

    private var isPointerOnCat: Bool {
        guard panel.isVisible else { return false }
        let mouse = NSEvent.mouseLocation
        let radius = scene.radius
        return abs(mouse.x - panel.frame.minX - scene.feet.x) < radius * 1.5 && mouse.y > panel.frame.maxY - scene.feet.y
    }

    private func lookAtPointer(from position: CGFloat) -> CGPoint {
        let mouse = NSEvent.mouseLocation
        return CGPoint(x: tanh((mouse.x - panel.frame.minX - position) / 260), y: tanh((mouse.y - panel.frame.midY) / 200))
    }
}
