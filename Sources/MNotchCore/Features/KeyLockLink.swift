import AppKit
import Observation
import os

/// Talks to KeyLock, the app that locks the keyboard and mouse clicks: shows its state, locks, and asks for its unlock
/// prompt. m_notch can never unlock by itself, KeyLock always wants Touch ID or the password.
@MainActor
@Observable
final class KeyLockLink: NSObject {
    enum LockState: String { case unlocked, locked, authenticating }

    static let bundleId = "com.mahadi.keylock"
    static let stateName = Notification.Name("com.mahadi.keylock.state")
    static let requestName = Notification.Name("com.mahadi.keylock.request")
    static let answerTime: TimeInterval = 3

    private(set) var state = LockState.unlocked
    private(set) var isInstalled = false
    /// Why the last press of Lock did nothing.
    private(set) var problem: String?
    /// Lock was pressed while KeyLock was closed: it locks once KeyLock says it is there.
    @ObservationIgnored private var locksOnceOpen = false
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private let logger = Logger(subsystem: "local.mnotch", category: "keylock")

    var isLocked: Bool { state != .unlocked }

    func start() {
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(stateReceived(_:)), name: Self.stateName, object: nil,
                                                            suspensionBehavior: .deliverImmediately)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appClosed(_:)),
                                                          name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        refresh()
    }

    /// Looks for KeyLock and asks it for its state.
    func refresh() {
        let found = appURL != nil
        if isInstalled != found { isInstalled = found }
        send("state")
    }

    func lock() {
        guard let appURL else { return fail("KeyLock is not installed.") }
        problem = nil
        asked += 1
        if NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleId).isEmpty {
            locksOnceOpen = true
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.openApplication(at: appURL, configuration: configuration)
        } else {
            send("lock")
        }
        let question = asked
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.answerTime) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.asked == question else { return }
                self.fail("KeyLock did not answer. Update KeyLock, then try again.")
            }
        }
    }

    /// Shows KeyLock's Touch ID prompt. The keyboard stays locked until that succeeds.
    func askToUnlock() { send("unlock") }

    func receive(_ name: String) {
        guard let newState = LockState(rawValue: name) else {
            logger.warning("KeyLock sent an unknown state: \(name, privacy: .public)")
            return
        }
        asked += 1
        if state != newState { state = newState }
        if problem != nil { problem = nil }
        if !isInstalled { isInstalled = true }
        guard locksOnceOpen else { return }
        locksOnceOpen = false
        if newState == .unlocked { send("lock") }
    }

    private var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleId) }

    private func fail(_ reason: String) {
        logger.error("Could not lock with \(Self.bundleId, privacy: .public): \(reason, privacy: .public)")
        locksOnceOpen = false
        problem = reason
    }

    private func send(_ request: String) {
        DistributedNotificationCenter.default().postNotificationName(Self.requestName, object: request, userInfo: nil, deliverImmediately: true)
    }

    @objc private func stateReceived(_ notification: Notification) {
        if let name = notification.object as? String { receive(name) }
    }

    /// Nothing is locked once KeyLock is gone, even if it crashed and could not say so.
    @objc private func appClosed(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app?.bundleIdentifier == Self.bundleId { state = .unlocked }
    }
}
