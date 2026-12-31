import AppKit
import Testing
@testable import MNotchCore

@MainActor
struct ClipboardHistoryTests {
    private let pasteboard = NSPasteboard.withUniqueName()

    private func copyElsewhere(_ text: String, type: NSPasteboard.PasteboardType? = nil) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        if let type { pasteboard.setString("", forType: type) }
    }

    @Test func keepsTheNewestTextFirstAndNoTwins() {
        copyElsewhere("copied before it was turned on")
        let history = ClipboardHistory(pasteboard: pasteboard)
        history.isEnabled = true
        for text in ["one", "two", "one", "  \n "] {
            copyElsewhere(text)
            history.check()
        }
        #expect(history.clips.map(\.text) == ["one", "two"])
        history.copy(history.clips[1])
        #expect(pasteboard.string(forType: .string) == "two" && history.clips.map(\.text) == ["two", "one"])
        history.isEnabled = false
        #expect(history.clips.isEmpty)
    }

    @Test(arguments: ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"])
    func neverKeepsWhatAPasswordManagerCopies(type: String) {
        let history = ClipboardHistory(pasteboard: pasteboard)
        history.isEnabled = true
        copyElsewhere("hunter2", type: .init(type))
        history.check()
        #expect(history.clips.isEmpty)
    }

    @Test func forgetsTheOldestPastTheLimit() {
        let history = ClipboardHistory(pasteboard: pasteboard)
        history.isEnabled = true
        for number in 0..<ClipboardHistory.limit + 5 {
            copyElsewhere("text \(number)")
            history.check()
        }
        #expect(history.clips.count == ClipboardHistory.limit && history.clips.last?.text == "text 5")
    }
}

@MainActor
struct KeyLockLinkTests {
    @Test func followsWhatKeyLockSaysAndIgnoresNonsense() {
        let link = KeyLockLink()
        #expect(!link.isLocked)
        link.receive("locked")
        #expect(link.isLocked && link.isInstalled)
        link.receive("open sesame")
        #expect(link.state == .locked)
        link.receive("authenticating")
        #expect(link.isLocked)
        link.receive("unlocked")
        #expect(!link.isLocked)
    }
}

struct ScreenRecorderTests {
    @Test func savesWhereTheScreenshotToolbarSaves() {
        let temporary = NSTemporaryDirectory()
        let desktop = ("~/Desktop" as NSString).expandingTildeInPath
        #expect(ScreenRecorder.folder(settings: ["location-screenrecording": temporary, "location": "/"]).path == URL(fileURLWithPath: temporary).path)
        #expect(ScreenRecorder.folder(settings: ["location": temporary]).path == URL(fileURLWithPath: temporary).path)
        #expect(ScreenRecorder.folder(settings: ["location": "/no/such/folder"]).path == desktop)
        #expect(ScreenRecorder.folder(settings: [:]).path == desktop)
    }

    @Test func fileNamesHaveNoSlashesOrColons() {
        let name = ScreenRecorder.fileName(at: Date(timeIntervalSince1970: 1_798_700_000))
        #expect(name.hasPrefix("Screen Recording 2026-12-3") && name.hasSuffix(".mov") && !name.contains(":") && !name.contains("/"))
    }
}

struct CatRoamTests {
    /// Ten minutes at 60 frames a second, on both of the usual screen sizes.
    @Test(arguments: [CGSize(width: 1920, height: 1080), CGSize(width: 1470, height: 956), CGSize(width: 1080, height: 1920)])
    func seesTheWholeScreenAndNeverLeavesIt(screen: CGSize) {
        var roam = CatRoam(screen: screen)
        var visited: [CGPoint] = []
        for _ in 0..<60 * 600 {
            let before = roam
            roam.step(1.0 / 60)
            visited.append(roam.feet)
            let step = hypot(roam.feet.x - before.feet.x, roam.feet.y - before.feet.y)
            #expect(step <= CatRoam.dashSpeed * before.radius / 60 + 0.51)
            #expect(step == 0 || before.act == .walk)
            if step > 1 { #expect((roam.feet.x - before.feet.x) * roam.facing > 0) }
        }
        #expect(visited.allSatisfy { roam.width.contains($0.x) && $0.y > screen.height * 0.26 && $0.y < screen.height * 0.97 })
        let columns = visited.map(\.x), rows = visited.map(\.y)
        #expect(columns.max()! - columns.min()! > screen.width * 0.5)
        #expect(rows.max()! - rows.min()! > screen.height * 0.3)
        // The head of the farthest cat still fits under the top edge.
        #expect(roam.depth.lowerBound > roam.radius(at: roam.depth.lowerBound) * 3.4)
    }
}

struct ToolsLayoutTests {
    @Test func theToolsTabGrowsWithTheClipboardUpToItsLimit() {
        func height(_ clips: Int) -> CGFloat { IslandLayout.expandedHeight(for: .tools(clips: clips), notchHeight: 32) }
        #expect(height(0) == height(1))
        #expect(height(3) == height(1) + 2 * IslandLayout.clipHeight)
        #expect(height(50) == height(IslandLayout.maxClipsShown) && height(50) < IslandLayout.maxExpandedHeight)
    }
}

struct ScreenFollowerTests {
    private let start = Date(timeIntervalSince1970: 0)
    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }
    private func moves(_ follower: inout ScreenFollower, away: Bool, open: Bool, at seconds: TimeInterval) -> Bool {
        follower.shouldMove(isPointerAway: away, isOpen: open, now: at(seconds))
    }

    @Test func waitsForTheClosingAnimationBeforeItMoves() {
        var follower = ScreenFollower()
        #expect(moves(&follower, away: true, open: true, at: 0) == false)
        #expect(moves(&follower, away: true, open: true, at: 5) == false)
        follower.startedClosing(at: at(5))
        #expect(moves(&follower, away: true, open: false, at: 5.1) == false)
        #expect(moves(&follower, away: true, open: false, at: 5.4) == true)
    }

    @Test func aPointerThatOnlyBrushesPastMovesNothing() {
        var follower = ScreenFollower()
        #expect(moves(&follower, away: true, open: false, at: 0) == false)
        #expect(moves(&follower, away: false, open: false, at: 0.1) == false)
        #expect(moves(&follower, away: true, open: false, at: 0.2) == false)
        #expect(moves(&follower, away: true, open: false, at: 0.35) == true)
    }
}
