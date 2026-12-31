import AppKit
import Observation
import os

/// Records one screen to a movie with macOS's own `screencapture`, so the notch can start it, time it and stop it.
@MainActor
@Observable
final class ScreenRecorder {
    enum State: Equatable {
        case idle
        case recording(since: Date)
        /// Stopped, and macOS is writing the end of the movie.
        case saving
        case saved(URL)
        case failed(String)
    }

    private(set) var state = State.idle
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private let logger = Logger(subsystem: "local.mnotch", category: "recorder")

    var isRecording: Bool { startedAt != nil }

    var startedAt: Date? {
        if case .recording(let since) = state { return since }
        return nil
    }

    func toggle(on screen: NSScreen?) { isRecording ? stop() : start(on: screen) }

    func start(on screen: NSScreen?) {
        guard process == nil else { return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            return fail("Allow m_notch under Screen Recording in System Settings, then open m_notch again.")
        }
        let folder = Self.folder(settings: UserDefaults.standard.persistentDomain(forName: "com.apple.screencapture") ?? [:])
        let file = folder.appendingPathComponent(Self.fileName(at: Date()))
        let recording = Process()
        recording.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        recording.arguments = ["-v", "-x", "-D", "\(Self.displayNumber(of: screen))", file.path]
        recording.standardInput = Pipe()
        recording.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ended(file: file, status: status) } }
        }
        do {
            try recording.run()
        } catch {
            return fail("Could not record to \(file.path): \(error.localizedDescription)")
        }
        process = recording
        state = .recording(since: Date())
    }

    /// `screencapture` finishes the movie properly when it is interrupted, like Control-C in Terminal.
    func stop() {
        guard let process, isRecording else { return }
        state = .saving
        process.interrupt()
    }

    func dismiss() { if !isRecording && state != .saving { state = .idle } }

    /// The same toolbar as Shift-Command-5.
    func openToolbar() {
        let toolbar = URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
        NSWorkspace.shared.openApplication(at: toolbar, configuration: NSWorkspace.OpenConfiguration()) { [logger] _, error in
            guard let error else { return }
            logger.error("Could not open \(toolbar.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func ended(file: URL, status: Int32) {
        process = nil
        if FileManager.default.fileExists(atPath: file.path) {
            state = .saved(file)
        } else {
            fail("No recording was saved to \(file.path) (screencapture ended with status \(status)).")
        }
    }

    private func fail(_ reason: String) {
        logger.error("\(reason, privacy: .public)")
        state = .failed(reason)
    }

    /// Where the Screenshot toolbar saves recordings, or the Desktop.
    nonisolated static func folder(settings: [String: Any]) -> URL {
        let chosen = (settings["location-screenrecording"] ?? settings["location"]) as? String
        let path = ((chosen ?? "~/Desktop") as NSString).expandingTildeInPath
        var isFolder: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
        return URL(fileURLWithPath: exists ? path : ("~/Desktop" as NSString).expandingTildeInPath)
    }

    nonisolated static func fileName(at date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Screen Recording \(format.string(from: date)).mov"
    }

    /// `screencapture` counts displays from 1, the main one first.
    private static func displayNumber(of screen: NSScreen?) -> Int {
        guard let screen, let index = NSScreen.screens.firstIndex(of: screen) else { return 1 }
        return index + 1
    }
}
