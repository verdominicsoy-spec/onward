import SwiftUI

@main
struct OnwardApp: App {
    @State private var session = Session()
    var body: some Scene {
        WindowGroup {
            RootView()
                .overlay { Opening() }
                .environment(session)
                .preferredColorScheme(Look.scheme)
                .fontDesign(Look.museum ? .serif : nil)
                .tint(Look.accent)
                .onOpenURL { url in
                    if url.host() == "home" { session.goTo(session.memory.home, orAsk: .home) }
                    if url.host() == "work" { session.goTo(session.memory.work, orAsk: .work) }
                }
        }
    }
}

/// Picks up from the launch screen, which can only be a still image, while the map loads behind it.
/// Same size, curve and starting dot as LaunchHorizon in Assets, so change them together. The icon is this with the dot 37% along.
private struct Opening: View {
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var still
    /// One number for the whole move, or the dot and the line drift apart.
    @State private var go = 0.0
    @State private var done = false
    var body: some View {
        ZStack {
            if !done {
                Color("LaunchGround")
                GeometryReader { g in
                    let curve = Curve(card: session.card.offsetBy(dx: -g.frame(in: .global).minX, dy: -g.frame(in: .global).minY), go: go)
                    curve.stroke(Color(red: 0.89, green: 0.855, blue: 0.8), style: .init(lineWidth: 2.5, lineCap: .round))
                    // Mid trip, the dot stops where the card's own dot is.
                    Circle().fill(Accent.clay.color).frame(width: 18, height: 18).modifier(OnCurve(curve: curve, size: g.size, end: session.status?.progress ?? 1))
                }
            }
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
        .task {
            if !still { withAnimation(.easeInOut(duration: 1.2)) { go = 1 } }
            try? await Task.sleep(for: .seconds(still ? 0.6 : 1.35))
            withAnimation(.easeOut(duration: 0.4)) { done = true }
        }
    }

    /// Starts as the launch picture in the middle of the screen and lands on the card's top edge.
    private struct Curve: Shape {
        var card: CGRect, go: Double
        nonisolated var animatableData: Double { get { go } set { go = newValue } }
        func points(_ size: CGSize) -> (CGPoint, CGPoint, CGPoint) {
            let x = size.width / 2, y = size.height / 2 + 20, rise = Hill.rise, s = max(0, go - 0.25) / 0.75, on = card.width > 100 ? s * s * (3 - 2 * s) : 0
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * on }
            let foot = mix(y, card.minY + rise)
            return (CGPoint(x: mix(x - 140, card.minX + Hill.side), y: foot), CGPoint(x: mix(x, card.midX), y: mix(y - 80, card.minY - rise)), CGPoint(x: mix(x + 140, card.maxX - Hill.side), y: foot))
        }
        func path(in r: CGRect) -> SwiftUI.Path {
            let (a, c, b) = points(r.size)
            return SwiftUI.Path { $0.move(to: a); $0.addQuadCurve(to: b, control: c) }
        }
    }

    private struct OnCurve: ViewModifier, Animatable {
        var curve: Curve, size: CGSize, end: Double
        nonisolated var animatableData: Double { get { curve.go } set { curve.go = newValue } }
        func body(content: Content) -> some View {
            let (a, c, b) = curve.points(size), t = curve.go * end, u = 1 - t
            content.position(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
        }
    }
}
