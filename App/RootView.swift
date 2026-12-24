import SwiftUI

/// The map with one floating panel. Half folded, the Duo gives each its own side of the hinge.
struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var phase
    var body: some View {
        ArrangementView {
            PanelHolder()
        } secondary: {
            TripMap()
        }
        .arrangementViewStyle(.overlay)
        .background(.black)
        .onChange(of: phase) { _, now in session.active(now == .active) }
    }
}

/// Bottom of the screen when closed, down the side when open.
private struct PanelHolder: View {
    @Environment(Session.self) private var session
    @Environment(\.horizontalSizeClass) private var width
    var body: some View {
        let open = width == .regular
        VStack(spacing: 0) {
            if !open { Spacer(minLength: 60) }
            Panel()
                .frame(maxWidth: open ? 360 : 520)
            if open { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: open ? .topLeading : .bottom)
        .padding(12)
        .animation(.spring(duration: 0.45, bounce: 0.18), value: session.screen)
    }
}

private struct Panel: View {
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        Group {
            switch session.screen {
            case .home: HomePanel()
            case .choices: ChoicesPanel()
            case .guiding: GuidePanel()
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .transition(.blurReplace)
        .background { if solid { shape.fill(Color(white: 0.11)) } }
        .glassEffect(solid ? .identity : .regular.tint(.black.opacity(0.45)), in: shape)
        .clipShape(shape)
    }
}
