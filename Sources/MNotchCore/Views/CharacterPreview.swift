import SwiftUI

/// What a cat in Settings wears.
struct CatLook: Hashable {
    let design: CharacterDesign
    let color: Preferences.CharacterColor
    let outfit: Outfit
    let magic: CatMagic

    @MainActor
    func dress(_ puppet: CatPuppet, date: Date, animated: Bool) {
        puppet.engine.wear(design, color: color)
        puppet.magicStyle = magic
        puppet.engine.setOutfit(Outfit.resolved(selection: outfit, date: date, calendar: .current), animated: animated)
    }

    /// A cat with a hat is about 3.9 head radii tall, and 4.7 long from tail to nose.
    static func placement(in size: CGSize) -> (radius: CGFloat, origin: CGPoint) {
        let radius = min(size.height / 4.1, size.width / 4.7)
        return (radius, CGPoint(x: size.width / 2 + radius * 0.2, y: size.height - radius * 0.42))
    }
}

/// A live cat for settings, drawn like the one in the island. When `interactive`, its eyes follow the pointer over it
/// and a click casts a spell; otherwise it ignores the mouse, so a button around it gets the click.
struct CharacterPreview: View {
    let cat: CatLook
    let size: CGSize
    var interactive = false
    var framesPerSecond: Double = 60
    @StateObject private var puppet = CatPuppet()
    @State private var look = CGPoint.zero
    @State private var isOnScreen = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / framesPerSecond, paused: !isOnScreen)) { timeline in
            Canvas { context, size in
                let place = CatLook.placement(in: size)
                var floor = context
                floor.translateBy(x: place.origin.x, y: place.origin.y)
                puppet.play(floor, radius: place.radius, look: look, hasReflection: true) { cat.dress(puppet, date: timeline.date, animated: true) }
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onScrollVisibilityChange(threshold: 0.05) { isOnScreen = $0 }
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                look = CGPoint(x: tanh((location.x - size.width / 2) / (size.height * 0.6)), y: tanh((size.height * 0.5 - location.y) / (size.height * 0.6)))
            case .ended:
                look = .zero
            }
        }
        .onTapGesture { puppet.click() }
        .allowsHitTesting(interactive)
    }
}

/// A photo of a cat, taken once and kept, so a page full of cats scrolls like a page full of pictures.
struct CatPortrait: View {
    let cat: CatLook
    let size: CGSize
    @Environment(\.displayScale) private var displayScale
    @State private var picture: CGImage?

    var body: some View {
        ZStack {
            if let picture { Image(decorative: picture, scale: displayScale).transition(.opacity) }
        }
        .frame(width: size.width, height: size.height)
        .task(id: Shot(cat: cat, scale: displayScale)) {
            let shot = Shot(cat: cat, scale: displayScale)
            if let kept = Self.album[shot] { return picture = kept }
            let taken = await Self.take(shot, size: size)
            guard !Task.isCancelled, let taken else { return }
            Self.album[shot] = taken
            withAnimation(.easeOut(duration: 0.15)) { picture = taken }
        }
    }

    private struct Shot: Hashable {
        let cat: CatLook
        let scale: CGFloat
    }

    // ponytail: never emptied, about 100 KB a picture; every cat, color, outfit and magic together stay under 40 MB.
    private static var album: [Shot: CGImage] = [:]

    /// One photo at a time, with a pause for the page to draw in between.
    private static var isTaking = false

    private static func take(_ shot: Shot, size: CGSize) async -> CGImage? {
        while isTaking {
            try? await Task.sleep(for: .milliseconds(4))
            guard !Task.isCancelled else { return nil }
        }
        isTaking = true
        defer { isTaking = false }
        let puppet = CatPuppet()
        shot.cat.dress(puppet, date: Date(), animated: false)
        let place = CatLook.placement(in: size)
        await puppet.poseForPortrait(origin: place.origin, scale: shot.scale, radius: place.radius)
        guard !Task.isCancelled else { return nil }
        let renderer = ImageRenderer(content: Canvas { context, _ in
            var floor = context
            floor.translateBy(x: place.origin.x, y: place.origin.y)
            puppet.paint(floor, radius: place.radius, hasReflection: true)
        }.frame(width: size.width, height: size.height))
        renderer.scale = shot.scale
        return renderer.cgImage
    }
}
