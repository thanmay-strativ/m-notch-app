import AppKit
import SwiftUI

/// The tools tab: frosted tiles to lock the Mac with KeyLock and to record the screen, and the last copied texts.
struct ToolsView: View {
    let model: IslandModel
    let preferences: Preferences
    let actions: IslandActions

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                if model.keyLock.isInstalled { KeyLockTile(keyLock: model.keyLock) }
                RecorderTile(recorder: model.recorder, toggle: actions.toggleRecording)
                ToolTile(icon: "camera.viewfinder", tint: Palette.thinking, title: "Capture…", detail: "Same as ⇧⌘5",
                         action: model.recorder.openToolbar)
                    .frame(width: 142)
            }
            ClipboardCard(clipboard: model.clipboard, isPrivate: model.keyLock.isLocked, preferences: preferences)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Frosted glass: a light film with a brighter upper edge.
struct GlassBackground: View {
    var tint = Color.white
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape.fill(LinearGradient(colors: [tint.opacity(0.13), tint.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom)))
    }
}

/// A whole tile is one button: what a click does, and one line about how things are.
struct ToolTile<Detail: View>: View {
    let icon: String
    let tint: Color
    var isOn = false
    let title: String
    @ViewBuilder let detail: () -> Detail
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundColor(isOn ? Palette.text : tint)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title).font(.system(size: 12.5, weight: .semibold)).foregroundColor(Palette.text)
                    detail().font(.system(size: 10.5)).foregroundColor(Palette.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: IslandLayout.toolTileHeight)
            .background(GlassBackground(tint: isOn ? tint : .white, cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .animation(IslandAnimation.tab, value: isOn)
    }
}

extension ToolTile where Detail == Text {
    init(icon: String, tint: Color, isOn: Bool = false, title: String, detail: String, action: @escaping () -> Void) {
        self.init(icon: icon, tint: tint, isOn: isOn, title: title, detail: { Text(verbatim: detail) }, action: action)
    }
}

struct KeyLockTile: View {
    let keyLock: KeyLockLink

    /// With clicks blocked this tile cannot be pressed while locked, so it says what does work.
    private var detail: String {
        if let problem = keyLock.problem { return problem }
        switch keyLock.state {
        case .unlocked: return "Keyboard and clicks"
        case .locked: return "Or press any key"
        case .authenticating: return "Waiting for Touch ID"
        }
    }

    var body: some View {
        ToolTile(icon: keyLock.isLocked ? "lock.fill" : "lock.open", tint: Palette.needsYou, isOn: keyLock.isLocked,
                 title: keyLock.isLocked ? "Unlock…" : "Lock Mac", detail: detail) {
            keyLock.isLocked ? keyLock.askToUnlock() : keyLock.lock()
        }
        .help(keyLock.problem ?? "KeyLock blocks the keyboard and clicks until you use Touch ID or your password")
    }
}

struct RecorderTile: View {
    let recorder: ScreenRecorder
    let toggle: () -> Void

    var body: some View {
        switch recorder.state {
        case .recording(let since):
            ToolTile(icon: "stop.fill", tint: Palette.danger, isOn: true, title: "Stop recording",
                     detail: { Text(since, style: .timer).monospacedDigit() }, action: toggle)
        case .saving:
            ToolTile(icon: "record.circle", tint: Palette.danger, title: "Saving…", detail: "Writing the movie", action: {})
        case .saved(let file):
            HStack(spacing: 6) {
                ToolTile(icon: "record.circle", tint: Palette.danger, title: "Record screen", detail: "Saved to \(file.deletingLastPathComponent().lastPathComponent)", action: toggle)
                SmallButton(icon: "folder", help: "Show \(file.lastPathComponent) in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            }
        case .failed(let reason):
            ToolTile(icon: "exclamationmark.triangle", tint: Palette.needsYou, title: "Record screen", detail: reason, action: toggle).help(reason)
        case .idle:
            ToolTile(icon: "record.circle", tint: Palette.danger, title: "Record screen", detail: "The screen you are on", action: toggle)
        }
    }
}

struct SmallButton: View {
    let icon: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundColor(Palette.text)
                .frame(width: 32, height: IslandLayout.toolTileHeight)
                .background(GlassBackground(cornerRadius: 12))
        }
        .buttonStyle(PressStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A click on a text puts it back on the clipboard.
struct ClipboardCard: View {
    let clipboard: ClipboardHistory
    let isPrivate: Bool
    let preferences: Preferences
    @State private var copiedId: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: "Clipboard").font(.system(size: 12, weight: .semibold)).foregroundColor(Palette.text)
                Spacer()
                if !preferences.clipboardHistory {
                    ChoiceChip(title: "Turn on", isOn: true) { preferences.clipboardHistory = true }
                } else if !clipboard.clips.isEmpty {
                    ChoiceChip(title: "Clear", isOn: false) { withAnimation(IslandAnimation.tab) { clipboard.clear() } }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: IslandLayout.clipboardHeaderHeight)
            if let note {
                Text(verbatim: note).font(.system(size: 11)).foregroundColor(Palette.secondary)
                    .padding(.horizontal, 12)
                    .frame(height: IslandLayout.clipHeight)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(clipboard.clips) { clip in
                            ClipRow(clip: clip, isCopied: copiedId == clip.id) { copy(clip) }
                                .transition(.opacity)
                        }
                    }
                }
                .frame(height: CGFloat(min(clipboard.clips.count, IslandLayout.maxClipsShown)) * IslandLayout.clipHeight)
            }
        }
        .padding(.bottom, 8)
        .background(GlassBackground(cornerRadius: 16))
    }

    private var note: String? {
        if !preferences.clipboardHistory { return "Keeps the last \(ClipboardHistory.limit) texts you copy, in memory only. Passwords are skipped." }
        if isPrivate { return "Hidden while the Mac is locked." }
        if clipboard.isRefused { return "macOS refuses it: allow m_notch under Privacy & Security, Paste from Other Apps." }
        return clipboard.clips.isEmpty ? "Copy a text and it shows here." : nil
    }

    private func copy(_ clip: ClipboardHistory.Clip) {
        withAnimation(IslandAnimation.tab) {
            clipboard.copy(clip)
            copiedId = clip.id
        }
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            if copiedId == clip.id { withAnimation(IslandAnimation.contentOut) { copiedId = nil } }
        }
    }
}

struct ClipRow: View {
    let clip: ClipboardHistory.Clip
    let isCopied: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(verbatim: clip.preview).font(.system(size: 11.5)).foregroundColor(Palette.text).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundColor(isCopied ? Palette.done : Palette.secondary)
                    .opacity(isHovered || isCopied ? 1 : 0)
            }
            .padding(.horizontal, 8)
            .frame(height: IslandLayout.clipHeight)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(isHovered ? 0.08 : 0)))
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .help("Copy again")
    }
}
