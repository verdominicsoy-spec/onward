import SwiftUI

struct GuidePanel: View {
    @Environment(Session.self) private var session
    @Environment(\.horizontalSizeClass) private var width
    @State private var all = false

    var body: some View {
        if let s = session.status, let g = session.guide {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: s.symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(Look.accent).frame(width: 42)
                        .contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.title).font(.title2.bold()).lineLimit(3).minimumScaleFactor(0.8)
                        Text(s.detail).font(.body).foregroundStyle(.white.opacity(0.8))
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect).onTapGesture { session.repeatLast() }
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint("Says the last direction again")

                StepBar(value: s.progress)

                HStack {
                    figure(s.phase == .waiting ? "Leaves in" : s.phase == .riding ? "Get off in" : "Walk left") { Countdown(until: s.until) }
                    Spacer()
                    figure("Arrive") { Text(Say.clock(s.arrival)).monospacedDigit() }
                }
                if s.guessing { Notice(text: "No GPS, going by the timetable") }

                HStack(spacing: 10) {
                    if let b = s.button { MainButton(title: b) { session.skip() } }
                    round(session.memory.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", session.memory.muted ? "Turn voice on" : "Turn voice off") { session.toggleMute() }
                    Menu {
                        Button("New route", systemImage: "arrow.triangle.branch") { session.newRoute() }
                        Button("End trip", systemImage: "xmark", role: .destructive) { session.stop() }
                    } label: { roundBody("ellipsis") }.accessibilityLabel("More")
                }

                if width == .regular || all { Steps(guide: g) }
                if width != .regular {
                    Button(all ? "Hide steps" : "All steps") { withAnimation(.spring(duration: 0.4, bounce: 0.15)) { all.toggle() } }
                        .font(.subheadline).frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func figure(_ name: String, @ViewBuilder _ v: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.footnote).foregroundStyle(.white.opacity(0.75))
            v().font(.title3.weight(.semibold))
        }
    }
    private func round(_ symbol: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { roundBody(symbol) }.buttonStyle(Press()).accessibilityLabel(label)
    }
    private func roundBody(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(.white).frame(width: 50, height: 50).background(.white.opacity(0.14), in: .circle)
    }
}

private struct Steps: View {
    var guide: Guide
    var body: some View {
        ScrollViewReader { reader in
            Rows(max: 280) {
                    ForEach(Array(guide.trip.legs.enumerated()), id: \.offset) { i, l in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: i < guide.index ? "checkmark" : l.mode.symbol).frame(width: 26).foregroundStyle(i == guide.index ? Look.accent : .white.opacity(0.75))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.mode == .walk ? "Walk to \(Say.place(l.to.name))" : Say.board(l)).font(.subheadline.weight(.semibold))
                                Text(l.mode == .walk ? Say.minutes(l.duration) : "\(Say.clock(l.start)) from \(Say.place(l.from.name)), \(Say.stops(l.stopCount)), off at \(Say.place(l.to.name)) \(Say.clock(l.end))")
                                    .font(.footnote).foregroundStyle(.white.opacity(0.75))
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
