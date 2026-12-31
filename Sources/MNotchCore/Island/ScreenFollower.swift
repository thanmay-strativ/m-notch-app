import Foundation

/// When the island may follow the pointer to another screen: once the pointer has stayed there for a moment, and not in
/// the middle of the closing animation. A pointer that only brushes past a screen moves nothing.
struct ScreenFollower {
    static let dwell: TimeInterval = 0.12
    /// How long the island takes to look closed.
    static let closing: TimeInterval = 0.34

    private var awaySince: Date?
    private var closedAt = Date.distantPast

    mutating func startedClosing(at now: Date) { closedAt = now.addingTimeInterval(Self.closing) }

    mutating func shouldMove(isPointerAway: Bool, isOpen: Bool, now: Date) -> Bool {
        guard isPointerAway else {
            awaySince = nil
            return false
        }
        let since = awaySince ?? now
        awaySince = since
        return !isOpen && now >= closedAt && now.timeIntervalSince(since) >= Self.dwell
    }
}
