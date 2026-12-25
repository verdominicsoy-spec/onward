import SwiftUI

struct HomePanel: View {
    @Environment(Session.self) private var session
    @FocusState private var typing: Bool
    @State private var settings = false

    var body: some View {
        @Bindable var session = session
        VStack(alignment: .leading, spacing: 14) {
            if let slot = session.filling {
                HStack {
                    Text(slot == .home ? "Where's home?" : "Where's work?").font(.title2.weight(Look.heavy))
                    Spacer()
                    Button("Cancel") { session.filling = nil; session.query = "" }
                }
            }
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Look.ink.opacity(0.7))
                    TextField("Where to?", text: $session.query).focused($typing).submitLabel(.search).autocorrectionDisabled()
                    if !session.query.isEmpty {
                        Button { session.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .foregroundStyle(Look.ink.opacity(0.7)).accessibilityLabel("Clear")
                    }
                }
                .font(.body).padding(.horizontal, 14).frame(minHeight: 48)
                .background(Look.ink.opacity(0.12), in: .capsule)
                if session.query.isEmpty && session.filling == nil {
                    NoteButton(size: 48)
                    Button { settings = true } label: { Image(systemName: "gearshape.fill").frame(width: 48, height: 48).background(Look.ink.opacity(0.12), in: .circle) }
                        .foregroundStyle(Look.ink.opacity(0.8)).buttonStyle(Press()).accessibilityLabel("Settings")
                }
            }

            if let place = session.arrived { Arrived(place: place).transition(.blurReplace) }
            if let n = session.note { Label(n, systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(Look.accentText).transition(.blurReplace) }
            if let p = session.problem { Notice(text: p) }

            if !session.query.isEmpty {
                if let n = session.finder.nothing { Text(n).font(.subheadline).foregroundStyle(Look.ink.opacity(0.8)) }
                Rows {
                    ForEach(session.finder.results, id: \.self) { r in
                        Row(symbol: "mappin", title: r.title, detail: r.subtitle) { typing = false; session.pick(r) }
                    }
                }
            } else if session.filling == nil {
                HStack(spacing: 10) {
                    quick("Home", "house.fill", session.memory.home, .home).settles(0)
                    quick("Work", "briefcase.fill", session.memory.work, .work).settles(1)
                }
                if !session.saved.isEmpty || !session.recents.isEmpty {
                    Rows {
                        ForEach(Array(session.saved.enumerated()), id: \.element.id) { i, p in kept(p, "star.fill").settles(i + 2) }
                        ForEach(Array(session.recents.prefix(3).enumerated()), id: \.element.id) { i, p in kept(p, "clock").settles(i + 2 + session.saved.count) }
                    }
                }
            }
        }
        .animation(.smooth(duration: 0.35), value: session.note)
        .animation(.smooth(duration: 0.45), value: session.arrived)
        .animation(.smooth(duration: 0.35), value: session.query.isEmpty)
        .animation(.smooth(duration: 0.35), value: session.filling)
        .onChange(of: typing) { _, now in session.typing = now }
        .onChange(of: session.filling) { _, now in typing = now != nil }
        .sheet(isPresented: $settings) { SettingsSheet() }
    }

    private func kept(_ p: Place, _ symbol: String) -> some View {
        HStack(spacing: 0) {
            Row(symbol: symbol, title: p.name, detail: p.detail) { session.pick(p) }
            Menu {
                if symbol == "clock" { Button("Save place", systemImage: "star") { session.save(p) } }
                Button("Remove", systemImage: "trash", role: .destructive) { session.forget(p) }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Look.ink.opacity(0.7)).frame(width: 44, height: 50).contentShape(.rect) }
                .accessibilityLabel("Options for \(p.name)")
        }
    }

    private func quick(_ name: String, _ symbol: String, _ place: Place?, _ slot: Session.Slot) -> some View {
        Button { session.goTo(place, orAsk: slot) } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(Look.accent)
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.subheadline.weight(.semibold))
                    Text(place?.name ?? "Add").font(.footnote).foregroundStyle(Look.ink.opacity(0.75)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 7).frame(minHeight: 54).background(Look.ink.opacity(0.1), in: Look.tile).overlay { Rim(shape: Look.tile).opacity(0.6) }
        }
        .buttonStyle(Press())
        .contextMenu { if place != nil { Button("Change \(name)", systemImage: "pencil") { session.filling = slot } } }
    }
}

// MARK: Small shared pieces

struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration c: Configuration) -> some View {
        c.label.contentShape(.rect).scaleEffect(c.isPressed && !still ? 0.96 : 1).rotationEffect(.degrees(c.isPressed && !still && Look.museum ? -0.8 : 0)).brightness(c.isPressed ? 0.06 : 0)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: c.isPressed)
    }
}

struct MainButton: View {
    var title: String
    var busy = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Group { if busy { ProgressView().tint(.black) } else { Text(title) } }
                .font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity, minHeight: 50).background {
                    // Lit from above in Classic, a sheet of clay-colored paper in the museum.
                    Look.cornerPill.fill(Look.accent).overlay { if Look.museum { Grain().clipShape(Look.cornerPill) } else { Look.cornerPill.fill(LinearGradient(colors: [.white.opacity(0.35), .clear, .black.opacity(0.12)], startPoint: .top, endPoint: .bottom)) } }
                        .shadow(color: Look.museum ? .black.opacity(0.18) : Look.accent.opacity(0.35), radius: Look.museum ? 3 : 12, y: Look.museum ? 2 : 0)
                }
        }
        .buttonStyle(Press()).disabled(busy)
    }
}

struct RoundButton: View {
    var symbol: String, label: String
    var action: () -> Void
    var body: some View { Button(action: action) { Self.face(symbol) }.buttonStyle(Press()).accessibilityLabel(label) }
    static func face(_ symbol: String) -> some View {
        Image(systemName: symbol).contentTransition(.symbolEffect(.replace)).font(.body.weight(.semibold)).foregroundStyle(Look.ink).frame(width: 50, height: 50).background(Look.ink.opacity(0.14), in: .circle).overlay { Rim(shape: Circle()).opacity(0.6) }
    }
}

struct Notice: View {
    var text: String
    var font = Font.subheadline
    var body: some View { Label(text, systemImage: "exclamationmark.triangle.fill").font(font).foregroundStyle(Look.warn).fixedSize(horizontal: false, vertical: true) }
}

struct Rows<Content: View>: View {
    var max: CGFloat = 260
    var spacing: CGFloat = 0
    @ViewBuilder var content: Content
    var body: some View {
        Cap(max: max) {
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: spacing) { content }
                // Fades out at the bottom, so you can tell there's more.
                ScrollView { VStack(alignment: .leading, spacing: spacing) { content } }
                    .contentMargins(.bottom, 16, for: .scrollContent)
                    .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18) } }
            }
        }
    }
}

/// As tall as what's inside, up to a limit. A plain maxHeight would leave a gap under short lists.
private struct Cap: Layout {
    var max: CGFloat
    private func limit(_ p: ProposedViewSize) -> ProposedViewSize { .init(width: p.width, height: min(p.height ?? max, max)) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { subviews.first?.sizeThatFits(limit(proposal)) ?? .zero }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews.first?.place(at: b.origin, proposal: .init(b.size)) }
}

private struct Row: View {
    var symbol: String, title: String, detail: String
    var action: () -> Void
    @ScaledMetric private var icon = 22.0
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).foregroundStyle(Look.ink.opacity(0.7)).frame(width: icon)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body).lineLimit(1)
                    if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Look.ink.opacity(0.7)).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4).frame(minHeight: 50)
        }
        .buttonStyle(Press())
        .overlay(alignment: .bottom) { Rectangle().fill(Look.ink.opacity(0.12)).frame(height: 0.5).padding(.leading, icon + 14) }
    }
}
