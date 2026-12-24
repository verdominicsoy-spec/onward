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
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var along = 0.0
    @State private var done = false
    var body: some View {
        ZStack {
            if !done {
                Color("LaunchGround")
                ZStack {
                    SwiftUI.Path { $0.move(to: .init(x: 10, y: 50)); $0.addQuadCurve(to: .init(x: 290, y: 50), control: .init(x: 150, y: -30)) }
                        .stroke(Color(red: 0.89, green: 0.855, blue: 0.8), style: .init(lineWidth: 3, lineCap: .round))
                    Circle().fill(Accent.clay.color).frame(width: 18, height: 18).modifier(OnCurve(t: along))
                }
                .frame(width: 300, height: 60)
            }
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
        .task {
            if !still { withAnimation(.easeInOut(duration: 1.1)) { along = 1 } }
            try? await Task.sleep(for: .seconds(still ? 0.6 : 1.1))
            withAnimation(.easeOut(duration: 0.35)) { done = true }
        }
    }

    private struct OnCurve: ViewModifier, Animatable {
        var t: Double
        nonisolated var animatableData: Double { get { t } set { t = newValue } }
        func body(content: Content) -> some View { content.position(x: 10 + 280 * t, y: 50 - 160 * t * (1 - t)) }
    }
}
