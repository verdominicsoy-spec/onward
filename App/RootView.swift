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
        .background(Look.ground)
        .sheet(isPresented: Bindable(session).noting) { NotesSheet() }
        .onChange(of: phase) { _, now in session.active(now == .active) }
    }
}

/// Bottom of the screen when closed, bottom right when open, where a right thumb reaches. Closed, it runs the full width and stops short of the Duo's status column.
private struct PanelHolder: View {
    @Environment(Session.self) private var session
    @Environment(\.horizontalSizeClass) private var width
    var body: some View {
        let open = width == .regular
        VStack(spacing: 0) {
            Spacer(minLength: open ? 0 : 194)
            Panel()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { session.card = $0 }
                .frame(maxWidth: open ? 360 : 520)
        }
        // A card too tall for the screen grows up, not off the bottom.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: open ? .bottomTrailing : .bottom)
        .padding(12)
        .ignoresSafeArea(.container, edges: open ? [] : [.horizontal, .bottom])
        .animation(.spring(duration: 0.45, bounce: 0.18), value: session.screen)
    }
}

private struct Panel: View {
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View {
        let rise: CGFloat = Look.museum ? 24 : 0
        let shape = Look.museum ? AnyShape(Hill(rise: rise)) : AnyShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        Group {
            switch session.screen {
            case .home: HomePanel()
            case .choices: ChoicesPanel()
            case .guiding: GuidePanel()
            }
        }
        // A card shares the screen with the map. Any bigger and its buttons fall off the bottom.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(18).padding(.top, rise == 0 ? 0 : session.screen == .guiding ? 22 : 14)
        .frame(maxWidth: .infinity)
        .transition(.blurReplace)
        .background { if solid || Look.museum { shape.fill(Look.card) } }
        .glassEffect(solid || Look.museum ? .identity : .regular.tint(.black.opacity(0.45)), in: shape)
        .clipShape(shape)
        // On the edge, so half the dot stands above the card.
        .overlay(alignment: .top) {
            if rise > 0, session.screen == .guiding, let s = session.status {
                Horizon(value: s.progress).frame(height: rise).padding(.horizontal, Hill.side)
                    .animation(.linear(duration: 1), value: s.progress).allowsHitTesting(false).transition(.opacity)
            }
        }
    }
}
