// Ported from coucou (https://github.com/Louis-CFM/coucou), MIT License,
// Copyright (c) 2026 Louis Raillé. See LICENSES/coucou-MIT.txt.

import SwiftUI

/// TimelineView drives a Canvas that asks BotEngine for the next frame. Paused while the island is hidden, and
/// capped below the display rate: a 120 Hz screen would redraw the tiny character four times as often for nothing.
struct BotCanvasView: View {
    let model: IslandModel
    let preferences: Preferences
    var particleOverhang: CGFloat = 0
    @StateObject private var engine = BotEngine()

    static func frameInterval(for mode: IslandStateMachine.State) -> TimeInterval { mode == .expanded ? 1.0 / 60 : 1.0 / 30 }

    var body: some View {
        TimelineView(.animation(minimumInterval: Self.frameInterval(for: model.mode), paused: model.mode == .hidden)) { timeline in
            Canvas { context, size in
                let now = timeline.date.timeIntervalSinceReferenceDate
                engine.lookX = model.look.x
                engine.lookY = model.look.y
                engine.tgEs = model.botHovered ? 1.08 : 1
                engine.particleOverhang = particleOverhang
                engine.wear(preferences.character, color: preferences.characterColor)
                engine.setOutfit(Outfit.resolved(selection: preferences.outfit, date: timeline.date, calendar: .current))
                engine.update(dt: min(0.05, now - engine.lastTime))
                engine.render(context: context, size: size)
            }
        }
        .onChange(of: model.botState) { _, newState in engine.setState(newState) }
        .onChange(of: model.pokeCount) { _, _ in engine.reactToClick() }
        .onChange(of: model.emoteCount) { _, _ in engine.triggerEmote(model.lastEmote) }
        .onAppear {
            engine.setState(model.botState, force: true)
            engine.onDizzy = { [engine] in
                engine.setState(.dizzy)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.3) {
                    MainActor.assumeIsolated { engine.setState(model.botState) }
                }
            }
        }
    }
}
