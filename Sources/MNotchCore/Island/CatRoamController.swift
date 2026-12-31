import AppKit
import QuartzCore

/// While KeyLock has the Mac locked, the cat leaves the notch, grows, and has the whole screen to itself. On unlock it
/// shrinks back into the notch. The window lies under KeyLock's badge, takes no clicks, and hides while a prompt is up.
@MainActor
final class CatRoamController: NSObject {
    static let growTime: TimeInterval = 1
    static let shrinkTime: TimeInterval = 0.6
    static let showOffTime: TimeInterval = 20
    /// A big cat shows every breath, so it rests at more frames than the small one.
    static let restingFrameRate: Float = 30

    private let model: IslandModel
    private let preferences: Preferences
    private let scene = CatStrollScene()
    private let panel: IslandPanel
    private var roam: CatRoam?
    private var link: CADisplayLink?
    private var lastTick: TimeInterval = 0
    /// 0 small in the notch, 1 big on the screen.
    private var size: CGFloat = 0
    private var isGoingHome = false
    private var isResting = false
    private var pettedFor: TimeInterval = 0
    private var showOffUntil = Date.distantPast

    private var puppet: CatPuppet { model.cat }

    init(model: IslandModel, preferences: Preferences) {
        self.model = model
        self.preferences = preferences
        panel = .forCat(scene, puppet: model.cat, levelOverMenuBar: 0,
                        behavior: [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle])
        super.init()
    }

    var isOut: Bool { roam != nil }

    var isWanted: Bool {
        guard preferences.showCharacter && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
        return model.keyLock.isLocked && preferences.catRoamsWhenLocked || Date() < showOffUntil
    }

    /// Settings > Tools > Show it now: the big cat without locking anything.
    func showOff() { showOffUntil = Date().addingTimeInterval(Self.showOffTime) }

    /// Called on every island poll.
    func check(screen: NSScreen?) {
        if isWanted { start(on: screen) } else { comeHome() }
        let isPrompting = model.keyLock.state == .authenticating
        guard isOut, panel.alphaValue != (isPrompting ? 0 : 1) else { return }
        // Nothing may lie over Touch ID or the password.
        panel.animator().alphaValue = isPrompting ? 0 : 1
    }

    func comeHome(isInstant: Bool = false) {
        guard isOut else { return }
        isGoingHome = true
        if isInstant || !preferences.showCharacter { finish() }
    }

    private func start(on screen: NSScreen?) {
        guard roam == nil else { return isGoingHome = false }
        guard let screen else { return }
        roam = CatRoam(screen: screen.frame.size)
        size = 0
        isGoingHome = false
        isResting = false
        puppet.isGuided = true
        puppet.engine.setOutfit(Outfit.resolved(selection: preferences.outfit, date: Date(), calendar: .current), animated: false)
        puppet.engine.setState(.idle)
        panel.setFrame(screen.frame, display: true)
        lastTick = CACurrentMediaTime()
        advance(0.001)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        model.isCatOut = true
        let link = panel.contentView?.displayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
        self.link = link
    }

    private func finish() {
        link?.invalidate()
        link = nil
        roam = nil
        panel.orderOut(nil)
        puppet.isGuided = false
        puppet.pet(false)
        puppet.setState(model.botState)
        puppet.poof()
        model.isCatOut = false
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let passed = min(0.15, max(0.001, now - lastTick))
        lastTick = now
        advance(passed)
    }

    private func advance(_ passed: TimeInterval) {
        guard var roam else { return }
        let wasGrown = size == 1
        size = isGoingHome ? max(0, size - passed / Self.shrinkTime) : min(1, size + passed / Self.growTime)
        guard !isGoingHome || size > 0 else { return finish() }
        // A pointer that is simply parked there must not hold the cat for good.
        pettedFor = size == 1 && isPointerOnCat ? pettedFor + passed : 0
        let isPetted = pettedFor > 0 && pettedFor < CatStrollController.longestPetting
        if size == 1 && !isPetted { roam.step(passed) }
        self.roam = roam
        if size == 1 && !wasGrown { puppet.poof() }

        let progress = size * size * (3 - 2 * size)
        let home = IslandLayout.catPlacement(mode: .compact, islandSize: .zero, notchHeight: model.notchHeight)
        scene.radius = home.radius + (roam.radius - home.radius) * progress
        let middle = roam.screen.width / 2
        scene.feet = CGPoint(x: middle + (roam.feet.x - middle) * progress, y: home.feet.y + (roam.feet.y - home.feet.y) * progress)

        puppet.engine.wear(preferences.character, color: preferences.characterColor)
        puppet.magicStyle = preferences.catMagic
        puppet.begin(isPetted && roam.act == .walk ? .sit : roam.act)
        puppet.pet(isPetted)
        puppet.facingTarget = roam.facing
        puppet.position = scene.feet.x
        puppet.update(radius: scene.radius, look: lookAtPointer)
        scene.redraw()
        let rests = puppet.restingFrameRate != nil
        if rests != isResting {
            isResting = rests
            let frameRate = rests ? Self.restingFrameRate : 60
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: frameRate, preferred: frameRate)
        }
    }

    /// The pointer from the window's top left corner.
    private var pointer: CGPoint {
        let mouse = NSEvent.mouseLocation
        return CGPoint(x: mouse.x - panel.frame.minX, y: panel.frame.maxY - mouse.y)
    }

    private var isPointerOnCat: Bool {
        abs(pointer.x - scene.feet.x) < scene.radius * 1.4 && (scene.feet.y - scene.radius * 3.2...scene.feet.y).contains(pointer.y)
    }

    private var lookAtPointer: CGPoint {
        CGPoint(x: tanh((pointer.x - scene.feet.x) / 260), y: tanh((scene.feet.y - scene.radius * 2 - pointer.y) / 200))
    }
}
