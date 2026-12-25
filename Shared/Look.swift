import SwiftUI

enum Look {
    /// The only accent, kept for things you can tap and the route you're on. Pick it in Settings, Customize.
    @MainActor static var accent: Color { Theme.shared.shown.color }
    @MainActor static var museum: Bool { Theme.shared.style == .museum }
    /// Classic is always dark. Museum follows the phone unless you've picked one.
    @MainActor static var scheme: ColorScheme? { museum ? Theme.shared.mode.scheme : .dark }

    // Museum prints ink on paper by day and chalk on ink by night, so nothing may assume white text.
    @MainActor static var ink: Color { museum ? pair(0x141413, 0xF0EDE4) : .white }
    @MainActor static var ground: Color { museum ? pair(0xF0EEE6, 0x141413) : .black }
    @MainActor static var card: Color { museum ? pair(0xFAF9F5, 0x1F1E1D) : Color(white: 0.11) }
    /// Laid over Apple's map in this order to print the museum's. By night Apple tints everything blue, streets too.
    /// Water has the least green and red, so raising the green turns it from violet to slate, then more red and less blue bring only the streets back to gray.
    /// The last one calms every color, so clay stays the loudest.
    @MainActor static var mapSheets: [(blend: CGBlendMode, color: Color)] {
        let calm = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex(0x5D5C58).opacity(0.45)) : UIColor(hex(0xA2A19B).opacity(0.22)) })
        return [(.lighten, pair(0x000000, 0x002800)), (.plusLighter, pair(0x000000, 0x110000)), (.multiply, pair(0xF2F0E8, 0xF8F4AE)), (.color, calm)]
    }
    /// Clay is too pale for small words on paper, so they get a darker one.
    @MainActor static var accentText: Color { museum ? pair(0x994021, 0xE8937A) : accent }
    @MainActor static var warn: Color { museum ? pair(0x94400D, 0xF0A860) : .orange }
    @MainActor static var stop: Color { museum ? pair(0x9E211C, 0xFF9C96) : hex(0xFF9C96) }
    @MainActor static var heavy: Font.Weight { museum ? .medium : .bold }
    @MainActor static var pill: AnyShape { museum ? AnyShape(CutPaper()) : AnyShape(Capsule()) }
    /// Home, Work and the routes to pick from.
    @MainActor static var tile: AnyShape { museum ? AnyShape(CutPaper(corner: 16)) : AnyShape(RoundedRectangle(cornerRadius: 16, style: .continuous)) }
    /// For the button in the card's bottom right corner, which is as round as the screen's.
    @MainActor static var cornerPill: AnyShape { museum ? AnyShape(CutPaper(nested: true)) : AnyShape(Capsule()) }
}

private func hex(_ v: Int) -> Color { Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
/// Light, then dark.
private func pair(_ light: Int, _ dark: Int) -> Color { Color(uiColor: UIColor { UIColor(hex($0.userInterfaceStyle == .dark ? dark : light)) }) }

enum Appearance: String, CaseIterable, Identifiable {
    case automatic, light, dark
    var id: Self { self }
    var scheme: ColorScheme? { self == .automatic ? nil : self == .light ? .light : .dark }
}

enum Style: String, CaseIterable, Identifiable { case classic, museum; var id: Self { self } }

/// A rounded box cut with scissors: no corner quite matches another.
struct CutPaper: Shape {
    var nested = false
    /// The usual corner, for sheets too big to go by their height.
    var corner: CGFloat?
    func path(in r: CGRect) -> SwiftUI.Path {
        let d = min(r.height * 0.05, 3), c = corner ?? min(r.height, r.width) * 0.3
        let p = [CGPoint(x: r.minX + d, y: r.minY), CGPoint(x: r.maxX, y: r.minY + d), CGPoint(x: r.maxX - d, y: r.maxY), CGPoint(x: r.minX, y: r.maxY - d * 0.6)]
        let radius = [c, c * 0.7, nested ? min(r.height * 0.55, 28) : c * 1.15, c * 0.8]
        var path = SwiftUI.Path()
        path.move(to: CGPoint(x: r.midX, y: r.minY + d / 2))
        for i in [1, 2, 3, 0] { path.addArc(tangent1End: p[i], tangent2End: p[(i + 1) % 4], radius: radius[i]) }
        path.closeSubpath()
        return path
    }
}

/// A card whose top edge is the horizon. Its bottom corners stay square, for the card to round like the screen's. Horizon draws the same curve when it's inset by `side` and as tall as `rise`.
struct Hill: Shape {
    static let side: CGFloat = 34, rise: CGFloat = 24
    var rise: CGFloat
    var animatableData: CGFloat { get { rise } set { rise = newValue } }
    func path(in r: CGRect) -> SwiftUI.Path {
        let s = Self.side, top = r.minY + rise
        // Where the ends of the curve would meet the sides if they ran on straight, so the corners join without a kink.
        let shoulder = top + s * 4 * rise / max(1, r.width - 2 * s)
        var p = SwiftUI.Path()
        p.move(to: .init(x: r.minX + s, y: top))
        p.addQuadCurve(to: .init(x: r.maxX - s, y: top), control: .init(x: r.midX, y: r.minY - rise))
        p.addArc(tangent1End: .init(x: r.maxX, y: shoulder), tangent2End: .init(x: r.maxX, y: r.maxY), radius: s * 0.9)
        p.addLine(to: .init(x: r.maxX, y: r.maxY))
        p.addLine(to: .init(x: r.minX, y: r.maxY))
        p.addArc(tangent1End: .init(x: r.minX, y: shoulder), tangent2End: .init(x: r.minX + s, y: top), radius: s * 0.9)
        p.closeSubpath()
        return p
    }
}

/// Progress as a walk over the horizon.
struct Horizon: View, Animatable {
    var value: Double
    /// Lets the dot follow the curve between two values instead of cutting across it.
    nonisolated var animatableData: Double { get { value } set { value = newValue } }
    private struct Arc: Shape { func path(in r: CGRect) -> SwiftUI.Path { SwiftUI.Path { $0.move(to: .init(x: r.minX, y: r.maxY)); $0.addQuadCurve(to: .init(x: r.maxX, y: r.maxY), control: .init(x: r.midX, y: r.minY - r.height)) } } }
    var body: some View {
        let t = min(1, max(0, value))
        GeometryReader { g in
            Arc().stroke(Look.ink.opacity(0.2), lineWidth: 2)
            Arc().trim(from: 0, to: t).stroke(Look.accent, style: .init(lineWidth: 4, lineCap: .round))
                // Light in Classic, ink in the museum.
                .shadow(color: Look.accent.opacity(Look.museum ? 0 : 0.8), radius: 6)
            Circle().fill(Look.accent.opacity(0.22)).frame(width: 26, height: 26)
                .position(x: g.size.width * t, y: g.size.height * (1 - 4 * t * (1 - t)))
            // The same curve, solved for where you are on it.
            Circle().fill(Look.accent).frame(width: 14, height: 14)
                .position(x: g.size.width * t, y: g.size.height * (1 - 4 * t * (1 - t)))
        }
        .accessibilityHidden(true)
    }
}

enum Accent: String, Codable, Hashable, CaseIterable, Identifiable {
    case white, yuzu, orchid, pomelo, celadon
    /// Belongs to the museum style, so it isn't offered on its own.
    case clay
    static let choices = allCases.filter { $0 != .clay }
    var id: Self { self }
    var color: Color {
        switch self {
        case .white: .white
        case .yuzu: Color(red: 0xE4 / 255, green: 0xE3 / 255, blue: 0x6A / 255)
        case .orchid: Color(red: 0xE7 / 255, green: 0xA6 / 255, blue: 0xE9 / 255)
        case .pomelo: Color(red: 0xFF / 255, green: 0xAE / 255, blue: 0x9D / 255)
        case .celadon: Color(red: 0xAC / 255, green: 0xE1 / 255, blue: 0xAF / 255)
        case .clay: Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)
        }
    }
}

/// What you've customized. Widgets can't read this, so the lock screen gets its accent with the trip and the home screen widget stays white.
@MainActor @Observable
final class Theme {
    static let shared = Theme()
    var style = UserDefaults.standard.string(forKey: "style").flatMap(Style.init) ?? .classic {
        didSet { UserDefaults.standard.set(style.rawValue, forKey: "style") }
    }
    var mode = UserDefaults.standard.string(forKey: "mode").flatMap(Appearance.init) ?? .automatic {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "mode") }
    }
    /// The accent on screen, which the museum style sets for itself.
    var shown: Accent { style == .museum ? .clay : accent }
    var accent = UserDefaults.standard.string(forKey: "accent").flatMap(Accent.init) ?? .white {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: "accent") }
    }
}

/// How far through the current step you are.
struct StepBar: View {
    var value: Double
    var color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule().fill(LinearGradient(colors: [color.opacity(0.55), color], startPoint: .leading, endPoint: .trailing)).shadow(color: color.opacity(0.6), radius: 5).frame(width: max(6, g.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Counts down by itself, so it stays right even when the app can't run.
struct Countdown: View {
    var until: Date
    var body: some View {
        if until > .now {
            Text(timerInterval: Date.now...until, countsDown: true, showsHours: true).monospacedDigit()
        } else {
            Text("Now")
        }
    }
}
