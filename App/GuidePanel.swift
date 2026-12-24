import SwiftUI

struct GuidePanel: View {
    @Environment(Session.self) private var session
    @Environment(\.horizontalSizeClass) private var width
    @State private var all = false
    @State private var ending = false

    var body: some View {
        if let s = session.status, let g = session.guide {
            let listing = all && width != .regular
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: s.symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(Look.accent).frame(width: 42)
                        .contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.title).font(.title2.weight(Look.heavy)).lineLimit(3).minimumScaleFactor(0.8).id(s.title).transition(.blurReplace)
                        Text(s.detail).font(.body).foregroundStyle(Look.ink.opacity(0.8))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect).onTapGesture { session.repeatLast() }
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint("Says the last direction again")
                .padding(.trailing, 40).overlay(alignment: .topTrailing) { NoteButton() }

                // Closed, the list of steps needs their room.
                // The museum's dot walks along the top edge of the card instead.
                if !listing && !Look.museum {
                    StepBar(value: s.progress, color: Look.accent)
                        // As long as the wait for the next update, so it glides.
                        .animation(.linear(duration: 1), value: s.progress)
                }

                HStack {
                    figure(s.phase == .waiting ? "Leaves in" : s.phase == .riding ? "Get off in" : "Walk left") { Countdown(until: s.until) }
                    Spacer(minLength: 8)
                    if s.phase != .riding, let l = g.leg.mode == .walk ? g.next : g.leg, let p = l.from.platform ?? l.from.heading?.capitalizedFirst {
                        figure(l.mode == .bus ? "Stand" : l.platformMayChange ? "Planned platform" : "Platform") { Text(p).contentTransition(.numericText()) }
                        Spacer(minLength: 8)
                    }
                    figure("Arrive") { Text(Say.clock(s.arrival)).monospacedDigit().contentTransition(.numericText()) }
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                if !listing {
                    if let c = connection(g) {
                        Label(c.text, systemImage: c.live ? "dot.radiowaves.up.forward" : "clock").font(.subheadline)
                            .foregroundStyle(c.late ? Look.warn : Look.ink.opacity(0.8)).contentTransition(.numericText()).fixedSize(horizontal: false, vertical: true)
                    }
                    // Only the one that matters most, or the card runs out of screen when it's closed.
                    if let n = session.note { Label(n, systemImage: "info.circle").font(.subheadline).foregroundStyle(Look.accentText) }
                    else if let m = g.missing { Notice(text: "You'd miss the \(Say.clock(m.start)) \(Say.service(m))") }
                    else if s.guessing { Notice(text: "No GPS, going by the timetable") }
                    else if let t = session.trouble(g.trip.legs[g.index...].prefix(2)) ?? session.trouble(g.trip.legs[g.index...]) { Notice(text: t) }

                    HStack(spacing: 10) {
                        RoundButton(symbol: session.memory.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: session.memory.muted ? "Turn voice on" : "Turn voice off") { session.toggleMute() }
                        if let t = session.shareText { ShareLink(item: t) { RoundButton.face("square.and.arrow.up") }.buttonStyle(Press()).accessibilityLabel("Share arrival time") }
                        if g.canUndo { RoundButton(symbol: "arrow.uturn.backward", label: "Undo last step") { session.undo() } }
                        if let b = s.button {
                            // Only for when GPS and the timetable miss it, so it's quieter than a main button.
                            Button { session.skip() } label: {
                                VStack(spacing: 1) {
                                    Text(b).font(.headline)
                                    ViewThatFits(in: .horizontal) { Text("Automatic. Tap if I missed it."); Text("Tap if I missed it.") }.font(.caption).foregroundStyle(Look.ink.opacity(0.75))
                                }
                                .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 10).padding(.vertical, 7).foregroundStyle(Look.ink)
                                .frame(maxWidth: .infinity, minHeight: 50).background(Look.ink.opacity(0.14), in: Look.pill)
                            }
                            .buttonStyle(Press())
                        }
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
                // End route sits farthest from a right thumb, so it's hard to hit by accident.
                HStack(spacing: 10) {
                    small("End route", red: true) { ending = true }
                    small(session.fixing ? "Looking…" : "New route") { session.newRoute() }.disabled(session.fixing)
                    if width != .regular { small(all ? "Hide steps" : "All steps", shape: all ? Look.pill : Look.cornerPill) { withAnimation(.spring(duration: 0.4, bounce: 0.15)) { all.toggle() } } }
                }
                // Three side by side can only grow so far before their names get cut off.
                .dynamicTypeSize(...DynamicTypeSize.xLarge)

                if width == .regular || all { Steps(guide: g, tall: width == .regular) }
            }
            .animation(.smooth(duration: 0.35), value: s.title)
            .animation(.smooth(duration: 0.35), value: s.arrival)
            .animation(.smooth(duration: 0.35), value: session.note)
            .animation(.smooth(duration: 0.35), value: session.fixing)
            .sensoryFeedback(.impact, trigger: g.index)
            .alert("End this route?", isPresented: $ending) {
                Button("End route", role: .destructive) { session.stop() }
                Button("Keep going", role: .cancel) {}
            } message: { Text("Directions stop and you go back to the start.") }
        }
    }

    /// What you're heading for and whether you'll make it, with the ones after it when TfL knows.
    private func connection(_ g: Guide) -> (text: String, live: Bool, late: Bool)? {
        guard let i = g.ahead else { return nil }
        let ride = g.trip.legs[i], after = session.coming.filter { $0.timeIntervalSince(ride.start) > 20 }.prefix(2).map(Say.clock)
        let live = !session.coming.isEmpty, then = after.isEmpty ? "" : ", then \(after.joined(separator: " and "))"
        guard let spare = g.spare(.now) else { return live ? ("Live from TfL\(then)", true, false) : nil }
        let name = "\(Say.service(ride).capitalizedFirst) at \(Say.clock(ride.start))"
        if live { return (name + then, true, false) }
        if spare < -60 { return ("\(name). You'd be \(Say.minutes(-spare)) late.", false, true) }
        return (name + (spare < 60 ? ". Don't hang about." : ", \(Say.minutes(spare)) to spare"), false, false)
    }

    private func small(_ title: String, red: Bool = false, shape: AnyShape? = nil, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 6)
                .foregroundStyle(red ? Look.stop : Look.ink).frame(maxWidth: .infinity, minHeight: 44)
                .background(red ? Look.stop.opacity(0.18) : Look.ink.opacity(0.14), in: shape ?? Look.pill)
        }
        .buttonStyle(Press())
    }

    private func figure(_ name: String, @ViewBuilder _ v: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.footnote).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(Look.ink.opacity(0.75))
            v().font(.title3.weight(.semibold))
        }
    }
}

private struct Steps: View {
    var guide: Guide
    var tall: Bool
    var body: some View {
        ScrollViewReader { reader in
            Rows(max: tall ? 420 : 200) {
                    ForEach(Array(guide.trip.legs.enumerated()), id: \.offset) { i, l in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: i < guide.index ? "checkmark" : l.mode.symbol).frame(width: 26).foregroundStyle(i == guide.index ? Look.accent : Look.ink.opacity(0.75))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.mode == .walk ? "Walk to \(Say.place(l.to.name))" : Say.board(l)).font(.subheadline.weight(.semibold))
                                Text(l.mode == .walk ? Say.minutes(l.duration) : "\(Say.clock(l.start)) from \(Say.place(l.from.name)), \(Say.stops(l.stopCount)), off at \(Say.place(l.to.name)) \(Say.clock(l.end))")
                                    .font(.footnote).foregroundStyle(Look.ink.opacity(0.75))
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 10).opacity(i < guide.index ? 0.55 : 1).id(i)
                    }
            }
            .onChange(of: guide.index, initial: true) { _, i in withAnimation { reader.scrollTo(i, anchor: .top) } }
        }
    }
}
