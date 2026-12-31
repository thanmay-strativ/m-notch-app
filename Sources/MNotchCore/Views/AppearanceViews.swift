import SwiftUI

/// Top of the Appearance page: the chosen cat, big and live, on a soft stage with everything it wears.
struct CatStage: View {
    let preferences: Preferences
    let walk: () -> Void

    private var outfitLine: String {
        let worn = Outfit.resolved(selection: preferences.outfit, date: Date(), calendar: .current)
        guard worn != .none else { return "No outfit" }
        return worn.displayName + (preferences.outfit == .auto ? " (seasonal)" : "")
    }

    var body: some View {
        CharacterPreview(cat: CatLook(design: preferences.character, color: preferences.characterColor, outfit: preferences.outfit, magic: preferences.catMagic),
                         size: CGSize(width: 330, height: 208), interactive: true)
            .help("Click the cat for some magic. Three quick clicks for a lot of it.")
            .frame(maxWidth: .infinity)
            .background(CatBackdrop(cornerRadius: 10))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: preferences.character.title).font(.system(size: 20, weight: .bold, design: .rounded))
                    Text(verbatim: preferences.character.tagline).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .modifier(Frosted(cornerRadius: 12))
                .padding(12)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(outfitLine, systemImage: "tshirt")
                    Label(preferences.catMagic == .off ? "No magic" : preferences.catMagic == .auto ? "Surprise magic" : preferences.catMagic.title, systemImage: preferences.catMagic.symbol)
                }
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .modifier(Frosted(cornerRadius: 12))
                .padding(12)
            }
            .overlay(alignment: .bottomTrailing) {
                Button(action: walk) {
                    Label("Take a walk", systemImage: "pawprint.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .modifier(Frosted(cornerRadius: 17))
                }
                .buttonStyle(PressStyle())
                .disabled(!preferences.showCharacter)
                .help("Watch it stroll along the menu bar now")
                .padding(12)
            }
    }
}

/// A frosted pane: blurred, a little lighter, with a bright edge.
struct Frosted: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8))
    }
}

/// A soft gradient mesh behind live cats: a pastel morning, or dusk in the dark settings window.
struct CatBackdrop: View {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    private static let points: [SIMD2<Float>] = [[0, 0], [0.5, 0], [1, 0], [0, 0.55], [0.6, 0.45], [1, 0.6], [0, 1], [0.45, 1], [1, 1]]
    private static let morning = ["#DDE9FF", "#EFE4FF", "#FFE3EC", "#E6F4FF", "#FFF6EC", "#FFE9DC", "#DFF5EC", "#F3EFFF", "#FFE6F1"].map { Color(hex: $0) }
    private static let dusk = ["#1D2340", "#2A2148", "#3A2142", "#182A42", "#2B2A4A", "#3D2A3C", "#14302F", "#231F3E", "#351E38"].map { Color(hex: $0) }

    var body: some View {
        MeshGradient(width: 3, height: 3, points: Self.points, colors: colorScheme == .dark ? Self.dusk : Self.morning)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Tiles that wrap to the width of the settings page.
struct ChoiceGrid<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88, maximum: 120), spacing: 10)], alignment: .leading, spacing: 12) {
            content()
        }
        .padding(.vertical, 4)
    }
}

/// One choice on the Appearance page: the cat as it would look, and a name. Every tile is a photo; the one
/// under the pointer comes alive, so a page full of cats costs next to nothing.
struct ChoiceTile: View {
    let title: String
    let detail: String?
    var help: String?
    var badge: String?
    let cat: CatLook
    let isOn: Bool
    let action: () -> Void
    @State private var isHovered = false
    @State private var isLive = false
    private static let size = CGSize(width: 88, height: 72)

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Group {
                    if isLive { CharacterPreview(cat: cat, size: Self.size, framesPerSecond: 30) } else { CatPortrait(cat: cat, size: Self.size) }
                }
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .topTrailing) {
                        if let badge { Image(systemName: badge).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).padding(7) }
                    }
                    .background(CatBackdrop(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(isOn ? Color.accentColor : Color.primary.opacity(isHovered ? 0.25 : 0.07), lineWidth: isOn ? 2 : 1))
                VStack(spacing: 0) {
                    Text(verbatim: title)
                        .font(.system(size: 11.5, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? .primary : .secondary)
                    if let detail { Text(verbatim: detail).font(.system(size: 10)).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        // Only a pointer that rests on a tile wakes its cat, not one that passes by while the page scrolls.
        .task(id: isHovered) {
            if isHovered { try? await Task.sleep(for: .milliseconds(180)) }
            if !Task.isCancelled { isLive = isHovered }
        }
        .help(help ?? title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A color choice for the settings window: a ring in the accent color marks the chosen one.
struct SettingsSwatch: View {
    let color: Preferences.CharacterColor
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(LinearGradient(colors: [Color(hex: color.gradientHex.top), Color(hex: color.gradientHex.bottom)],
                                     startPoint: .topTrailing, endPoint: .bottomLeading))
                .frame(width: 20, height: 20)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12)))
                .padding(3)
                .overlay(Circle().strokeBorder(isOn ? Color.accentColor : .clear, lineWidth: 2))
        }
        .buttonStyle(PressStyle())
        .help(color.title)
        .animation(.easeOut(duration: 0.15), value: isOn)
    }
}

/// A small colored capsule with a dot: "OK", "not installed", "listening on 127.0.0.1:47823".
struct StatusPill: View {
    enum Tone { case good, warning, bad, neutral }

    let text: String
    let tone: Tone

    private var color: Color {
        switch tone {
        case .good: return Palette.done
        case .warning: return Palette.needsYou
        case .bad: return .red
        case .neutral: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(verbatim: text).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.14)))
        .help(text)
    }
}
