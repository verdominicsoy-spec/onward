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

/// Bottom of the screen when closed, tucked into the bottom right corner when open, where a right thumb reaches. Either way it stops short of the Duo's clock column.
private struct PanelHolder: View {
    @Environment(Session.self) private var session
    @Environment(\.horizontalSizeClass) private var width
    var body: some View {
        let open = width == .regular
        // With the keyboard up there's hardly any room under the clock column, so go beside it.
        let beside = !open && session.typing && session.screen == .home
        VStack(spacing: 0) {
            // Clear of the clock column, which ends higher when it's open.
            Spacer(minLength: open ? 104 : beside ? 0 : 194)
            Panel()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { session.card = $0 }
                .frame(maxWidth: open ? 360 : 520)
                .padding(.trailing, beside ? 68 : 0)
        }
        // A card too tall for the screen grows up, not off the bottom.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: open ? .bottomTrailing : .bottom)
        .padding(12)
        .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
        .animation(.spring(duration: 0.45, bounce: 0.18), value: session.screen)
        .animation(.spring(duration: 0.4, bounce: 0.1), value: beside)
    }
}

private struct Panel: View {
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.horizontalSizeClass) private var width
    @State private var corners: RectangleCornerRadii?
    var body: some View {
        let rise = Hill.rise
        // The bottom corners run parallel to the screen's, which on the Duo are round outside and nearly square at the hinge.
        let round = { (r: CGFloat?, least: CGFloat) in max(r ?? 0, least) }
        let base = UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: round(corners?.bottomLeading, width == .regular ? Hill.side : 16),
                                          bottomTrailingRadius: round(corners?.bottomTrailing, Hill.side), topTrailingRadius: 0, style: .continuous)
        let shape = AnyShape(Hill(rise: rise).intersection(base))
        Group {
            switch session.screen {
            case .home: HomePanel()
            case .choices: ChoicesPanel()
            case .guiding: GuidePanel()
            }
        }
        // A card shares the screen with the map. Any bigger and its buttons fall off the bottom.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(18).padding(.top, session.screen == .guiding ? 22 : 14)
        .frame(maxWidth: .infinity)
        .transition(.blurReplace)
        .background { if solid || Look.museum { shape.fill(Look.card).overlay { if Look.museum { Grain() } } } }
        .glassEffect(solid || Look.museum ? .identity : .regular.tint(.black.opacity(0.45)), in: shape)
        .clipShape(shape)
        .overlay { Rim(shape: shape) }
        // Behind the card, so only its outline is redrawn, not everything on it.
        .background { shape.fill(Look.card).shadow(color: .black.opacity(Look.museum ? 0.3 : 0.45), radius: 16, y: 5).opacity(Look.museum ? 1 : 0) }
        .onGeometryChange(for: RectangleCornerRadii?.self) { $0.concentricCornerRadii } action: { corners = $0 }
        // On the edge, so half the dot stands above the card.
        .overlay(alignment: .top) {
            if session.screen == .guiding, let s = session.status {
                Horizon(value: s.progress).frame(height: rise).padding(.horizontal, Hill.side)
                    .animation(.linear(duration: 1), value: s.progress).allowsHitTesting(false).transition(.opacity)
            }
        }
    }
}
