import SwiftUI

struct ChoicesPanel: View {
    @Environment(Session.self) private var session
    @State private var picking = false

    var body: some View {
        @Bindable var session = session
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.destination?.name ?? "").font(.title2.bold()).lineLimit(2)
                Spacer()
                Button { session.back() } label: { Image(systemName: "xmark").font(.subheadline.bold()).frame(width: 34, height: 34).background(.white.opacity(0.14), in: .circle) }
                    .buttonStyle(Press()).accessibilityLabel("Close")
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    chip("Trains", "train.side.front.car", $session.memory.mix.trains)
                    chip("Buses", "bus.fill", $session.memory.mix.buses)
                    chip("Trams", "tram.fill", $session.memory.mix.trams)
                    Menu {
                        Picker("Walk up to", selection: $session.memory.mix.maxWalk) { ForEach([5, 10, 15, 20, 30, 45], id: \.self) { Text("\($0) min").tag($0) } }
                    } label: { chipBody("\(session.memory.mix.maxWalk) min", "figure.walk", on: true) }
                    Button { picking = true } label: { chipBody(session.leave.map { "\(session.arriveBy ? "Arrive" : "Leave") \(Say.clock($0))" } ?? "Now", "clock", on: session.leave != nil) }
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: session.memory.mix) { session.plan() }

            if let made = session.savedAt { Notice(text: "No signal. These were saved at \(Say.clock(made)).") }
            if let p = session.problem { Notice(text: p) }

            if session.searching && session.choices.isEmpty {
                HStack(spacing: 10) { ProgressView(); Text("Finding ways there") }.frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Rows(max: 300, spacing: 8) {
                    ForEach(session.choices) { c in ChoiceRow(choice: c, on: c.id == session.chosen) { session.chosen = c.id } }
                }
                .opacity(session.searching ? 0.5 : 1)
            }
            if session.choice != nil { MainButton(title: "Go", busy: session.starting) { session.go() } }
            else if session.problem != nil { MainButton(title: "Try again") { session.plan() } }
        }
        .sheet(isPresented: $picking) { WhenSheet() }
    }

    private func chip(_ name: String, _ symbol: String, _ on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: { chipBody(name, symbol, on: on.wrappedValue) }
            .accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
    }

    private func chipBody(_ name: String, _ symbol: String, on: Bool) -> some View {
        Label(name, systemImage: symbol).font(.subheadline.weight(.medium)).lineLimit(1)
            .foregroundStyle(on ? .white : .white.opacity(0.6))
            .padding(.horizontal, 13).frame(minHeight: 38)
            .background(.white.opacity(on ? 0.2 : 0.07), in: .capsule)
    }
}

private struct ChoiceRow: View {
    var choice: Choice
    var on: Bool
    var action: () -> Void
    var body: some View {
        let t = choice.trip
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                if let b = choice.badge { Text(b.rawValue).font(.footnote.weight(.semibold)).foregroundStyle(Look.accent) }
                HStack(alignment: .firstTextBaseline) {
                    Text(Say.minutes(t.duration)).font(.title3.bold())
                    Spacer()
                    Text("\(Say.clock(t.start)) to \(Say.clock(t.end))").font(.subheadline).monospacedDigit().foregroundStyle(.white.opacity(0.8))
                }
                Chain(trip: t)
            }
            .padding(14)
            .background(.white.opacity(on ? 0.16 : 0.06), in: .rect(cornerRadius: 18, style: .continuous))
            .overlay { if on { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Look.accent, lineWidth: 1.5) } }
        }
        .buttonStyle(Press())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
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
            row(legs.map(\.element).filter { $0.mode != .walk }, full: false)
        }
        .font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.85))
    }
    private func row(_ legs: [Leg], full: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(legs.enumerated()), id: \.offset) { i, l in
                if i > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.white.opacity(0.5)) }
                HStack(spacing: 4) {
                    Image(systemName: l.mode.symbol)
                    if l.mode == .walk { Text("\(max(1, Int(l.duration / 60)))") }
                    else if full || l.mode == .bus { Text(l.mode == .train ? (l.company.isEmpty ? l.line : l.company) : l.line).lineLimit(1) }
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
            .navigationTitle("When")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { session.leave = kind == 0 ? nil : date; session.arriveBy = kind == 2; dismiss(); session.plan() }
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { if let l = session.leave { date = l; kind = session.arriveBy ? 2 : 1 } }
    }
}
