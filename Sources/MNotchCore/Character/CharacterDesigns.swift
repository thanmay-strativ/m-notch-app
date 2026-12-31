import QuartzCore
import SwiftUI

/// The five cats. They share one body and one face; fur, eyes and head shape tell them apart.
enum CharacterDesign: String, CaseIterable, Sendable {
    case mikan, sumi, miso, hana, neko

    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    var tagline: String {
        switch self {
        case .mikan: return "ginger tabby"
        case .sumi: return "tuxedo cat"
        case .miso: return "siamese kitten"
        case .hana: return "calico cat"
        case .neko: return "wears your color"
        }
    }

    /// Fur gradient of a cat with its own coat. Neko wears the color chosen in Settings.
    var ownCoat: (top: String, bottom: String)? {
        switch self {
        case .mikan: return ("#FFC684", "#EE8A34")
        case .sumi: return ("#7C809C", "#3C3F55")
        case .miso: return ("#FFF4E0", "#E6CDA6")
        case .hana: return ("#FFFBF4", "#E9DDD2")
        case .neko: return nil
        }
    }

    var coat: CatCoat {
        switch self {
        case .mikan: return .mikan
        case .sumi: return .sumi
        case .miso: return .miso
        case .hana: return .hana
        case .neko: return .neko
        }
    }

    /// Each cat's own head, on top of the shared width and height.
    var headScale: (width: CGFloat, height: CGFloat) {
        switch self {
        case .mikan: return (1.03, 1)
        case .sumi: return (1, 0.98)
        case .miso: return (0.98, 1.02)
        case .hana: return (1.04, 1)
        case .neko: return (1.02, 0.99)
        }
    }

    /// Iris colors, dark at the top and light at the bottom.
    var iris: (dark: Color, light: Color) {
        switch self {
        case .mikan: return (Color(hex: "#2C6B34"), Color(hex: "#A9DB62"))
        case .sumi: return (Color(hex: "#B07A08"), Color(hex: "#FFDE4D"))
        case .miso: return (Color(hex: "#1F5FB0"), Color(hex: "#86D0FF"))
        case .hana: return (Color(hex: "#0F6E6A"), Color(hex: "#6FE0CB"))
        case .neko: return (Color(hex: "#99560A"), Color(hex: "#F4B740"))
        }
    }
}

enum DesignPalette {
    static let nose = Color(hex: "#FF8FAB")
    static let ink = Color(cgColor: MochiConst.ink)
}

/// The live face, drawn over the fur. It sits on the same 3D head as the ears and hats, so they turn as one.
extension BotEngine {
    /// Face, outfit, badge and little particles, in order.
    func render(context: GraphicsContext, size: CGSize) {
        drawOutfitBehind(context: context, size: size)
        drawFace(context: context, size: size)
        drawOutfitFront(context: context, size: size)
        drawExtras(context: context, size: size)
    }

    var showsEars: Bool { !(outfitPresence > 0.3 && outfit.hidesHeadPart) }

    private enum MouthMood { case calm, happy, surprised }

    private var mouthMood: MouthMood {
        switch state {
        case .approval, .question, .error: return .surprised
        case .finished: return .happy
        default: return .calm
        }
    }

    /// Eye size for this frame, a bit larger in the small island so the eyes stay readable.
    func eyeSizeScale(radius: CGFloat) -> CGFloat { radius < 14 ? 2.86 : 2.6 }

    /// Where a point on the face lands, using the same math as the eyes. `lift` is negative below the eyes.
    func faceSpot(lift: CGFloat, rx: CGFloat, ry: CGFloat) -> (point: CGPoint, squash: CGFloat, isVisible: Bool) {
        let facePitch = MochiConst.eyeP + pitch + lift
        let pitchCos = cos(facePitch)
        return (CGPoint(x: sin(yaw) * pitchCos * rx, y: -sin(facePitch) * ry), max(0.2, cos(yaw)), cos(yaw) * pitchCos > 0.15)
    }

    /// Drawn after the eyes. The context is not clipped, so whiskers can reach past the edge of the head.
    func drawSnout(context: GraphicsContext, R radius: CGFloat, rx: CGFloat, ry: CGFloat) {
        let lineWidth = max(0.8, radius * 0.035)
        if radius > 12 { drawWhiskers(context, radius: radius, rx: rx, lineWidth: lineWidth) }
        let nose = faceSpot(lift: -0.4, rx: rx, ry: ry)
        if nose.isVisible { drawNose(context, at: nose.point, squash: nose.squash, radius: radius) }
        let mouth = faceSpot(lift: -0.5, rx: rx, ry: ry)
        guard mouth.isVisible else { return }
        var mouthContext = context
        mouthContext.translateBy(x: mouth.point.x, y: mouth.point.y)
        mouthContext.scaleBy(x: mouth.squash, y: 1)
        guard !drawCatJaw(mouthContext, radius: radius) else { return }
        drawMouth(mouthContext, radius: radius, lineWidth: lineWidth)
        drawTongue(mouthContext, radius: radius)
    }

    private func drawMouth(_ context: GraphicsContext, radius: CGFloat, lineWidth: CGFloat) {
        let ink = DesignPalette.ink
        switch mouthMood {
        case .surprised:
            context.fill(Path(ellipseIn: CGRect(x: -radius * 0.05, y: -radius * 0.06, width: radius * 0.1, height: radius * 0.12)),
                         with: .color(ink))
        case .happy:
            var grin = Path()
            grin.move(to: CGPoint(x: -radius * 0.1, y: 0))
            grin.addLine(to: CGPoint(x: radius * 0.1, y: 0))
            grin.addQuadCurve(to: CGPoint(x: -radius * 0.1, y: 0), control: CGPoint(x: 0, y: radius * 0.17))
            context.fill(grin, with: .color(ink))
        case .calm:
            var smile = Path()
            smile.move(to: CGPoint(x: -radius * 0.11, y: 0))
            smile.addQuadCurve(to: .zero, control: CGPoint(x: -radius * 0.055, y: radius * 0.08))
            smile.addQuadCurve(to: CGPoint(x: radius * 0.11, y: 0), control: CGPoint(x: radius * 0.055, y: radius * 0.08))
            context.stroke(smile, with: .color(ink), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }

    private func drawNose(_ context: GraphicsContext, at point: CGPoint, squash: CGFloat, radius: CGFloat) {
        let width = radius * 0.17 * squash
        let height = radius * 0.11
        var nose = Path()
        nose.move(to: CGPoint(x: point.x - width / 2, y: point.y - height / 2))
        nose.addLine(to: CGPoint(x: point.x + width / 2, y: point.y - height / 2))
        nose.addLine(to: CGPoint(x: point.x, y: point.y + height / 2))
        nose.closeSubpath()
        // The stroke in the same color rounds the corners.
        context.fill(nose, with: .color(DesignPalette.nose))
        context.stroke(nose, with: .color(DesignPalette.nose), style: StrokeStyle(lineWidth: radius * 0.03, lineJoin: .round))
        guard radius > 14 else { return }
        context.fill(Path(ellipseIn: CGRect(x: point.x - width * 0.28, y: point.y - height * 0.4, width: width * 0.32, height: height * 0.3)),
                     with: .color(.white.opacity(0.75)))
    }

    private func drawWhiskers(_ context: GraphicsContext, radius: CGFloat, rx: CGFloat, lineWidth: CGFloat) {
        let turn = sin(yaw) * rx * 0.8
        for side: CGFloat in [-1, 1] {
            for slant: CGFloat in [-1, 0, 1] {
                let start = CGPoint(x: side * rx * 0.66 + turn, y: radius * (0.52 + slant * 0.06))
                var whisker = Path()
                whisker.move(to: start)
                let end = CGPoint(x: start.x + side * radius * (0.56 - abs(slant) * 0.06), y: start.y + radius * (slant * 0.12 + 0.05))
                whisker.addQuadCurve(to: end, control: CGPoint(x: start.x + side * radius * 0.28, y: start.y + slant * radius * 0.08 - radius * 0.04))
                // Light over the fur and dark past it, so it shows on any background.
                context.stroke(whisker, with: .linearGradient(Gradient(colors: [.white.opacity(0.85), Color(hex: "#A99C96").opacity(0.9)]), startPoint: start, endPoint: end),
                               style: StrokeStyle(lineWidth: lineWidth * 0.45, lineCap: .round))
            }
        }
    }
}

func signedPower(_ value: CGFloat, _ exponent: CGFloat) -> CGFloat {
    value >= 0 ? pow(value, exponent) : -pow(-value, exponent)
}
