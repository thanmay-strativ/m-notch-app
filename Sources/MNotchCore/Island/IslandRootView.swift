// Structure and animation values ported from coucou (https://github.com/Louis-CFM/coucou), MIT License,
// Copyright (c) 2026 Louis Raillé. See LICENSES/coucou-MIT.txt.

import SwiftUI

/// Fills the transparent 720 x 560 panel; the island hangs from the top center.
struct IslandRootView: View {
    let model: IslandModel
    let store: SessionStore
    let preferences: Preferences
    let status: AppStatus
    let actions: IslandActions

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            IslandContainer(model: model, store: store, preferences: preferences, status: status, actions: actions)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// The shape, the character and its glow all move with the same spring. Springs keep their speed when they are
/// interrupted, so opening again halfway through a close never jerks.
@MainActor
enum IslandAnimation {
    static var isCalm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static var open: Animation { isCalm ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.78) }
    static var close: Animation { isCalm ? .easeOut(duration: 0.15) : .spring(response: 0.36, dampingFraction: 0.94) }
    /// Up behind the top edge, before the island drops down on another screen.
    static let tuckTime: TimeInterval = 0.17
    static var tuck: Animation { isCalm ? .easeOut(duration: tuckTime) : .timingCurve(0.5, 0, 0.75, 0.6, duration: tuckTime) }
    /// A new page arrives while the old one leaves, a touch later.
    static let contentIn = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.28).delay(0.04)
    static let contentOut = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.14)
    static let tab = Animation.spring(response: 0.3, dampingFraction: 0.82)

    static func shape(isOpening: Bool) -> Animation { isOpening ? open : close }

    /// Everything inside the open island. It is gone before the shape gets small, so no text is squeezed on the way out.
    static var content: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .scale(scale: isCalm ? 1 : 0.97, anchor: .top)).animation(contentIn),
                    removal: .opacity.animation(contentOut))
    }
    static let calendarSwitch = Animation.spring(response: 0.38, dampingFraction: 0.86)
}

struct IslandContainer: View {
    let model: IslandModel
    let store: SessionStore
    let preferences: Preferences
    let status: AppStatus
    let actions: IslandActions

    @State private var islandWidth: CGFloat = IslandScreenGeometry.fallbackNotchWidth
    @State private var islandHeight: CGFloat = 32
    @State private var cornerRadius: CGFloat = IslandLayout.compactCorner
    @State private var bounceOffset: CGFloat = 0

    /// Layers shown since the island opened. The others are not built at all, which keeps opening fast.
    @State private var visitedLayers: Set<Layer> = []

    private enum Layer: Hashable { case list, request, diff, settings, calendar, music, tools }

    private var openDiff: (FileDiff, Session)? { IslandLayout.openDiff(model: model, store: store) }

    private var activeLayer: Layer {
        if model.showingSettings { return .settings }
        if IslandLayout.shownRequest(model: model, store: store) != nil { return .request }
        switch model.page {
        case .calendar: return .calendar
        case .music where model.nowPlaying != nil: return .music
        case .tools: return .tools
        case .sessions, .music: break
        }
        return openDiff == nil ? .list : .diff
    }

    private var targetSize: CGSize { IslandLayout.currentSize(model: model, store: store) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            IslandShape(width: islandWidth, height: islandHeight, cornerRadius: cornerRadius)
                .fill(Color.black)
                .opacity(model.mode == .hidden && !model.hasNotch ? 0 : 1)

            // Laid out once at full size and uncovered by the growing shape: text never wraps anew on the way. The clip
            // stays outside the condition, so content that fades out is cut by the shrinking shape too.
            ZStack(alignment: .topLeading) {
                if model.mode == .expanded {
                    ZStack(alignment: .topLeading) {
                        expandedContentView
                            .frame(height: IslandLayout.openHeight(model: model, store: store), alignment: .topLeading)
                        IslandHeader(model: model, store: store, preferences: preferences, status: status, actions: actions)
                            .frame(height: IslandLayout.headerHeight(notchHeight: model.notchHeight))
                    }
                    .frame(width: IslandLayout.expandedWidth)
                    .transition(IslandAnimation.content)
                }
            }
            .frame(width: islandWidth, height: islandHeight, alignment: .top)
            .clipShape(IslandShape(width: islandWidth, height: islandHeight, cornerRadius: cornerRadius))

            Group {
                if model.mode == .compact {
                    CompactStatusView(store: store, model: model)
                        .position(x: islandWidth - IslandLayout.compactEarWidth / 2, y: islandHeight / 2)
                        .transition(.opacity)
                }
            }
            .animation(model.mode == .compact ? IslandAnimation.contentIn : IslandAnimation.contentOut, value: model.mode == .compact)

            if preferences.showCharacter {
                BotPlacementView(model: model, preferences: preferences, islandSize: CGSize(width: islandWidth, height: islandHeight))
            }
        }
        .frame(width: islandWidth, height: islandHeight, alignment: .topLeading)
        .offset(y: bounceOffset - (model.isTucked && !IslandAnimation.isCalm ? islandHeight + 12 : 0))
        .opacity(model.isTucked && IslandAnimation.isCalm ? 0 : 1)
        .onChange(of: model.mode) { oldMode, newMode in
            let target = targetSize
            if newMode != .expanded { visitedLayers = [] }
            withAnimation(IslandAnimation.shape(isOpening: newMode > oldMode)) {
                islandWidth = target.width
                islandHeight = target.height
                cornerRadius = newMode == .expanded ? IslandLayout.expandedCorner : IslandLayout.compactCorner
            }
        }
        .onChange(of: targetSize) { _, newSize in
            guard model.mode == .expanded else { return }
            withAnimation(IslandAnimation.open) {
                islandWidth = newSize.width
                islandHeight = newSize.height
            }
        }
        .onChange(of: CGSize(width: model.notchWidth, height: model.notchHeight)) { _, _ in
            let target = targetSize
            islandWidth = target.width
            islandHeight = target.height
        }
        .onChange(of: model.bounceCount) { _, _ in bounce() }
        .onChange(of: activeLayer) { oldLayer, _ in visitedLayers.insert(oldLayer) }
        .onAppear {
            let target = targetSize
            islandWidth = target.width
            islandHeight = target.height
            cornerRadius = model.mode == .expanded ? IslandLayout.expandedCorner : IslandLayout.compactCorner
        }
    }

    @ViewBuilder private var expandedContentView: some View {
        let top = IslandLayout.contentTop(notchHeight: model.notchHeight)
        ZStack(alignment: .topLeading) {
            layer(.list) { SessionListView(store: store, preferences: preferences, model: model, actions: actions) }
            layer(.request) { requestCard }
            layer(.diff) {
                if let open = openDiff { DiffView(diff: open.0, session: open.1, actions: actions) }
            }
            layer(.settings) { QuickSettingsView(preferences: preferences, status: status) }
            if preferences.showCalendar {
                layer(.calendar) { CalendarView(model: model, status: status, actions: actions) }
            }
            if preferences.showNowPlaying {
                layer(.music) { NowPlayingView(model: model, actions: actions) }
            }
            layer(.tools) { ToolsView(model: model, preferences: preferences, actions: actions) }
        }
        .padding(.top, top)
        .padding(.leading, preferences.showCharacter ? IslandLayout.contentLeading : 16)
        .padding(.trailing, 14)
        .padding(.bottom, 12)
    }

    /// Every layer takes exactly the island's content size. With only a maximum, a hidden layer taller than the
    /// island (quick settings) would grow the stack, and the shown card would center itself below the visible area.
    private func layer<Content: View>(_ kind: Layer, @ViewBuilder content: () -> Content) -> some View {
        let isActive = activeLayer == kind
        return ZStack(alignment: .topLeading) {
            if isActive || visitedLayers.contains(kind) {
                content()
                    .opacity(isActive ? 1 : 0)
                    .scaleEffect(isActive ? 1 : 0.97)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(isActive)
            .animation(isActive ? IslandAnimation.contentIn : IslandAnimation.contentOut, value: activeLayer)
    }

    @ViewBuilder private var requestCard: some View {
        if let request = IslandLayout.focusedRequest(model: model, store: store) {
            let session = store.session(for: request)
            let position = (store.pending.firstIndex { $0.id == request.id } ?? 0) + 1
            let counter = store.pending.count > 1 ? "\(position) of \(store.pending.count)" : nil
            Group {
                switch request.kind {
                case .permission:
                    ApprovalCardView(request: request, session: session, counter: counter, actions: actions)
                case .plan(let plan):
                    PlanCardView(request: request, plan: plan, session: session, counter: counter, actions: actions)
                case .question(let question):
                    QuestionCardView(request: request, question: question, session: session, counter: counter,
                                     model: model, actions: actions)
                }
            }
            .id(request.id)
            .transition(.opacity)
        }
    }

    private func bounce() {
        withAnimation(.easeOut(duration: 0.12)) { bounceOffset = 7 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.45)) { bounceOffset = 0 }
        }
    }
}

/// Right ear of the compact island: the time of a running screen recording, a terminal command result for a minute
/// after it ends, otherwise how many requests wait for you (nothing when none do).
struct CompactStatusView: View {
    static let commandFreshness: TimeInterval = 60
    let store: SessionStore
    let model: IslandModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            if let startedAt = model.recorder.startedAt {
                HStack(spacing: 4) {
                    Circle().fill(Palette.danger).frame(width: 7, height: 7)
                    Text(startedAt, style: .timer).font(.system(size: 10.5, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundColor(Palette.text)
                        .fixedSize()
                }
            } else if let command = store.finishedCommand,
               context.date.timeIntervalSince(command.finishedAt) < Self.commandFreshness {
                earLabel(icon: command.succeeded ? "checkmark" : "xmark", text: command.durationText,
                         color: command.succeeded ? Palette.done : Palette.danger)
            } else if !store.pending.isEmpty {
                Text(verbatim: "\(store.pending.count)")
                    .font(.system(size: 10, weight: .bold)).foregroundColor(Palette.needsYou)
            }
        }
    }

    private func earLabel(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold))
            Text(verbatim: text).font(.system(size: 10.5, weight: .semibold, design: .rounded))
        }
        .foregroundColor(color)
        .lineLimit(1)
        .fixedSize()
    }
}

/// The character, its glow, and where it sits for each mode.
struct BotPlacementView: View {
    let model: IslandModel
    let preferences: Preferences
    let islandSize: CGSize

    var body: some View {
        let placement = IslandLayout.botPlacement(mode: model.mode, islandSize: islandSize,
                                                  notchHeight: model.notchHeight, hasNotch: model.hasNotch)
        let moving = IslandAnimation.shape(isOpening: model.mode == .expanded)
        ZStack {
            if model.mode == .expanded && preferences.showGlow {
                Circle()
                    .fill(RadialGradient(gradient: Gradient(stops: [.init(color: glowColor, location: 0), .init(color: .clear, location: 0.62)]),
                                         center: .center, startRadius: 0, endRadius: placement.diameter * 1.1))
                    .frame(width: placement.diameter * 2.2, height: placement.diameter * 2.2)
                    .opacity(model.botState == .idle ? 0.15 : 0.65)
                    .position(placement.center)
                    .animation(.easeInOut(duration: 0.4), value: model.botState)
                    .transition(IslandAnimation.content)
            }
            let cat = IslandLayout.catPlacement(mode: model.mode, islandSize: islandSize, notchHeight: model.notchHeight)
            let size = CatCanvas.size(radius: cat.radius)
            CatIslandView(model: model, preferences: preferences, puppet: model.cat)
                .frame(width: size.width, height: size.height)
                .opacity(model.isCatOut ? 0 : placement.opacity)
                .position(x: cat.feet.x, y: cat.feet.y + size.height * (0.5 - CatCanvas.floor))
                .animation(moving, value: placement)
        }
        .allowsHitTesting(false)
    }

    private var glowColor: Color {
        switch model.botState {
        case .working: return Palette.working
        case .thinking: return Palette.thinking
        case .approval, .question: return Palette.needsYou
        case .error: return Palette.danger
        case .finished: return Palette.done
        default: return .white
        }
    }
}

extension IslandLayout {
    @MainActor
    static func openDiff(model: IslandModel, store: SessionStore) -> (FileDiff, Session)? {
        guard let target = model.openDiff, let session = store.sessions[target.sessionId],
              let diff = session.diffs.first(where: { $0.id == target.diffId }) else { return nil }
        return (diff, session)
    }

    @MainActor
    static func focusedRequest(model: IslandModel, store: SessionStore) -> PendingRequest? {
        store.pending.first { $0.id == model.focusedRequestId } ?? store.pending.first
    }

    @MainActor
    static func shownRequest(model: IslandModel, store: SessionStore) -> PendingRequest? {
        model.requestsHidden ? nil : focusedRequest(model: model, store: store)
    }

    @MainActor
    static func expandedContent(model: IslandModel, store: SessionStore) -> ExpandedContent {
        if model.showingSettings { return .settings }
        if let request = shownRequest(model: model, store: store) {
            switch request.kind {
            case .permission:
                return .permission(commandLines: wrappedLineCount(request.summary), hasRisk: request.risk != nil)
            case .question(let question): return .question(estimatedHeight: question.estimatedHeight)
            case .plan: return .plan
            }
        }
        if model.page == .calendar {
            let agenda = DayAgenda(day: model.calendarDay, events: model.weekEvents, now: Date())
            return .calendar(timedEvents: agenda.timed.count, hasAllDay: !agenda.allDay.isEmpty,
                             hasNowLine: agenda.nowLineIndex != nil)
        }
        if model.page == .music && model.nowPlaying != nil { return .music }
        if model.page == .tools { return .tools(clips: model.clipboard.clips.count) }
        let banners = (model.nextMeeting == nil ? 0 : 1) + (store.finishedCommand == nil ? 0 : 1) + (model.nowPlaying == nil ? 0 : 1)
        return openDiff(model: model, store: store) == nil
            ? .list(rows: store.sessions.count, rowHeight: model.rowHeight, banners: banners) : .diff
    }

    @MainActor
    static func currentSize(model: IslandModel, store: SessionStore) -> CGSize {
        size(mode: model.mode, notchWidth: model.notchWidth, notchHeight: model.notchHeight, expandedHeight: openHeight(model: model, store: store))
    }

    @MainActor
    static func openHeight(model: IslandModel, store: SessionStore) -> CGFloat {
        expandedHeight(for: expandedContent(model: model, store: store), notchHeight: model.notchHeight)
    }
}
