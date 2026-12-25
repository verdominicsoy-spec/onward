import SwiftUI

struct ChoicesPanel: View {
    @Environment(Session.self) private var session
    @Environment(\.horizontalSizeClass) private var width
    @State private var picking = false
    @Namespace private var ring

    var body: some View {
        @Bindable var session = session
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(session.destination?.name ?? "").font(.title2.weight(Look.heavy)).lineLimit(2)
                Spacer()
                NoteButton()
                Button { session.back() } label: { Image(systemName: "xmark").font(.subheadline.bold()).frame(width: 34, height: 34).background(Look.ink.opacity(0.14), in: .circle) }
                    .buttonStyle(Press()).accessibilityLabel("Close")
            }
            HStack(spacing: 8) {
                Button { picking = true } label: { chipBody(session.leave.map { "\(session.arriveBy ? "Arrive" : "Leave") \(Say.when($0))" } ?? "Leave now", "clock", on: session.leave != nil) }
                Menu {
                    Toggle("Trains", systemImage: "train.side.front.car", isOn: $session.memory.mix.trains)
                    Toggle("Buses", systemImage: "bus.fill", isOn: $session.memory.mix.buses)
                    Toggle("Trams", systemImage: "tram.fill", isOn: $session.memory.mix.trams)
                    Picker("Walk up to", systemImage: "figure.walk", selection: $session.memory.mix.maxWalk) { ForEach([5, 10, 15, 20, 30, 45], id: \.self) { Text("\($0) min").tag($0) } }
                        .pickerStyle(.menu)
                } label: { chipBody("Filters", "line.3.horizontal.decrease", on: session.memory.mix != Mix()) }
                .menuActionDismissBehavior(.disabled)
                Spacer(minLength: 0)
            }
            .onChange(of: session.memory.mix) { session.plan() }

            if let made = session.savedAt { Notice(text: "No signal. These were saved at \(Say.clock(made)).") }
            if let p = session.problem ?? session.quiet { Notice(text: p) }

            if session.searching && session.choices.isEmpty {
                Finding().frame(maxWidth: .infinity, minHeight: 120).transition(.blurReplace)
            } else {
                Rows(max: width == .regular ? 340 : session.reminder == nil ? 260 : 232, spacing: 8) {
                    ForEach(Array(session.choices.enumerated()), id: \.element.id) { i, c in ChoiceRow(choice: c, on: c.id == session.chosen, ring: ring, trouble: session.trouble(c.trip.legs)) { session.chosen = c.id }.settles(i) }
                }
                .opacity(session.searching ? 0.5 : 1)
            }
            if let c = session.choice {
                if let at = session.reminder { Label("Alert set for \(Say.when(at))", systemImage: "bell.fill").font(.footnote).foregroundStyle(Look.ink.opacity(0.8)) }
                HStack(spacing: 10) {
                    if session.reminder != nil || c.trip.start.timeIntervalSinceNow > 60 {
                        RoundButton(symbol: session.reminder != nil ? "bell.fill" : "bell", label: session.reminder != nil ? "Remove alert" : "Alert me when it's time to leave") { session.toggleReminder() }
                    }
                    MainButton(title: "Go", busy: session.starting) { session.go() }
                }
            }
            else if session.problem != nil { MainButton(title: "Try again") { session.plan() } }
        }
        .animation(.smooth(duration: 0.35), value: session.choices)
        .animation(.spring(duration: 0.4, bounce: 0.2), value: session.chosen)
        .animation(.smooth(duration: 0.35), value: session.searching)
        .animation(.smooth(duration: 0.35), value: session.reminder)
        .sensoryFeedback(.selection, trigger: session.chosen) { old, _ in old != nil }
        .sensoryFeedback(.success, trigger: session.reminder) { _, now in now != nil }
        .sheet(isPresented: $picking) { WhenSheet() }
    }

    private func chipBody(_ name: String, _ symbol: String, on: Bool) -> some View {
        Label(name, systemImage: symbol).font(.subheadline.weight(.medium)).lineLimit(1)
            .foregroundStyle(on ? Look.ink : Look.ink.opacity(0.6))
            .padding(.horizontal, 13).frame(minHeight: 38)
            .background(Look.ink.opacity(on ? 0.2 : 0.07), in: Look.pill)
    }
}

/// The dot walks its horizon while you wait.
private struct Finding: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var along = 0.0
    var body: some View {
        VStack(spacing: 14) {
            if !still {
                Horizon(value: along).frame(width: 106, height: 20).onAppear { withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { along = 1 } }
            } else { ProgressView() }
            Text("Finding ways there")
        }
    }
}

private struct ChoiceRow: View {
    var choice: Choice
    var on: Bool
    var ring: Namespace.ID
    var trouble: String?
    var action: () -> Void
    var body: some View {
        let t = choice.trip
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                TimelineView(.periodic(from: .now, by: 15)) { now in
                    let leave = leaveText(now.date)
                    if choice.badge != nil || leave != nil {
                        HStack {
                            if let b = choice.badge { Text(b.rawValue).foregroundStyle(Look.accentText) }
                            Spacer(minLength: 8)
                            if let leave { Text(leave).foregroundStyle(Look.ink.opacity(0.8)) }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(Say.minutes(t.duration)).font(.title3.weight(Look.heavy)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    Text("\(Say.clock(t.start)) to \(Say.clock(t.end))").font(.subheadline).monospacedDigit().foregroundStyle(Look.ink.opacity(0.8)).layoutPriority(1)
                }
                Chain(trip: t)
                // The first train is the one you have to find. Later ones are in the steps.
                if let l = t.rides.first, l.mode.onRails, let p = l.platform {
                    Label("\(Say.place(l.from.name)), \(p)", systemImage: "signpost.right.fill").font(.footnote).foregroundStyle(Look.ink.opacity(0.8)).lineLimit(1)
                        .transition(.blurReplace)
                }
                if let trouble { Notice(text: trouble, font: .footnote) }
            }
            .padding(14)
            .background(Look.ink.opacity(on ? 0.16 : 0.06), in: Look.tile)
            // One outline that slides to whichever you pick.
            .overlay { if on { Look.tile.stroke(Look.accent, lineWidth: 1.5).shadow(color: Look.accent.opacity(Look.museum ? 0 : 0.6), radius: 5).matchedGeometryEffect(id: "ring", in: ring) } }
        }
        .buttonStyle(Press())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Trips hours away only need the day, and only when it isn't today.
    private func leaveText(_ now: Date) -> String? {
        let left = choice.trip.start.timeIntervalSince(now)
        if left > 7200 { return Say.day(choice.trip.start, now: now).map { "Leave \($0)" } }
        return left > 60 ? "Leave in \(Say.minutes(left))" : "Leave now"
    }
}

/// Walk, 197, walk, EMR.
private struct Chain: View {
    var trip: Trip
    var body: some View {
        let legs = trip.legs.enumerated().filter { $0.element.mode != .walk || $0.element.duration >= 120 }
        ViewThatFits(in: .horizontal) {
            row(legs.map(\.element), full: true)
            row(legs.map(\.element), full: false)
            row(trip.rides, full: false)
            row(trip.rides, full: false, buses: false)
            // Something always has to fit, or the whole card grows off the screen.
            Text("\(trip.changes) changes")
        }
        .font(.footnote.weight(.medium)).foregroundStyle(Look.ink.opacity(0.85))
    }
    private func row(_ legs: [Leg], full: Bool, buses: Bool = true) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(legs.enumerated()), id: \.offset) { i, l in
                if i > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Look.ink.opacity(0.5)) }
                HStack(spacing: 4) {
                    Image(systemName: l.mode.symbol)
                    if l.mode == .walk { Text("\(max(1, Int((l.duration / 60).rounded())))") }
                    else if full || (buses && l.mode == .bus) { Text(l.mode == .train ? (l.company.isEmpty ? l.line : l.company) : l.line).lineLimit(1) }
                }
            }
        }
        .fixedSize()
    }
}

private struct WhenSheet: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var kind = 0
    @State private var date = Date()
    var body: some View {
        NavigationStack {
            Form {
                Picker("When", selection: $kind) { Text("Now").tag(0); Text("Leave at").tag(1); Text("Arrive by").tag(2) }.pickerStyle(.segmented)
                if kind > 0 { DatePicker("Time", selection: $date, in: Date()...) }
            }
            .scrollContentBackground(Look.museum ? .hidden : .automatic)
            .background(Look.museum ? Look.ground : .clear)
            .navigationTitle("When")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { session.leave = kind == 0 ? nil : date; session.arriveBy = kind == 2; dismiss(); session.plan() }
                }
            }
        }
        .environment(\.locale, Say.locale)
        .presentationDetents([.medium])
        .onAppear { if let l = session.leave { date = l; kind = session.arriveBy ? 2 : 1 } }
    }
}
