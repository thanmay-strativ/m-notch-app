import AppKit
import SwiftUI

extension Color {
    /// This color moved toward `other`: 0 is this one, 1 is `other`.
    func mixed(with other: Color, _ amount: CGFloat) -> Color {
        let first = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let second = NSColor(other).usingColorSpace(.sRGB) ?? .black
        return Color(nsColor: first.blended(withFraction: amount, of: second) ?? first)
    }

    /// Linear light values, the ones a shader mixes and lights correctly.
    var linear: SIMD4<Float> {
        let color = NSColor(self).usingColorSpace(.sRGB) ?? .black
        func value(_ component: CGFloat) -> Float { Float(pow(component, 2.2)) }
        return SIMD4(value(color.redComponent), value(color.greenComponent), value(color.blueComponent), 1)
    }
}

/// The shades a cat is lit and shaded with. Shadows lean purple and lights lean cream, never black and white,
/// so the fur stays warm and the picture stays clean at any size.
struct CatShades {
    var contour = Color.black
    var shadow = Color.black
    var light = Color.white

    init() {}

    init(top: Color, bottom: Color) {
        contour = bottom.mixed(with: Color(hex: "#2A1830"), 0.6)
        shadow = bottom.mixed(with: Color(hex: "#4B2A66"), 0.3)
        light = top.mixed(with: Color(hex: "#FFF3DC"), 0.45)
    }
}
