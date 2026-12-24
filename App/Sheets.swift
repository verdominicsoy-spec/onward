import SwiftUI

private struct NewsList: View {
    var body: some View {
        List {
            ForEach(News.log) { e in
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Version \(e.version)").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                        Text(e.name).font(.headline)
                    }
                    ForEach(e.points, id: \.self) { Text($0).font(.body) }
                }
            }
            if let d = News.expires {
                Section { LabeledContent("Works until", value: d.formatted(.dateTime.day().month().hour().minute().locale(Say.locale))) } footer: {
                    Text("Your Mac renews this at home when it installs the app again.")
                }
            }
        }
        .navigationTitle("What’s new")
    }
}

struct SettingsSheet: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        @Bindable var session = session
        @Bindable var theme = Theme.shared
        NavigationStack {
            Form {
                Section {
                    Picker("Style", selection: $theme.style) { ForEach(Style.allCases) { Text($0.rawValue.capitalizedFirst).tag($0) } }.pickerStyle(.segmented)
                    if Look.museum { Picker("Appearance", selection: $theme.mode) { ForEach(Appearance.allCases) { Text($0.rawValue.capitalizedFirst).tag($0) } } }
                } header: { Text("Customize") } footer: {
                    Text(Look.museum ? "Paper, ink and clay, like an exhibition poster." : "Dark glass over the map, with an accent you choose.")
                }
                if !Look.museum { Section {
                    Picker("Accent color", selection: $theme.accent) {
                        ForEach(Accent.choices) { a in
                            Label { Text(a.rawValue.capitalizedFirst) } icon: { Image(systemName: "circle.fill").foregroundStyle(a.color) }.tag(a)
                        }
                    }
                    .pickerStyle(.inline).labelsHidden()
                } header: { Text("Accent") } footer: {
                    Text("Colors your route, buttons and icons. The lock screen picks it up on your next trip.")
                } }
                Section { Toggle("Voice", isOn: Binding { !session.memory.muted } set: { _ in session.toggleMute() }).tint(.green) } footer: {
                    Text("For a nicer voice, download a Premium English (UK) one in Settings, Accessibility, Read & Speak, Voices.")
                }
                Section {
                    TextField("Email or website", text: $session.memory.contact).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Contact for Transitous") } footer: {
                    Text("Transitous is the free service that finds your trains and buses. Its volunteers ask for a way to reach you if the app causes trouble. This is sent with each search.")
                }
                Section("About") {
                    NavigationLink { NewsList() } label: { LabeledContent("What’s new", value: "Version \(News.version)") }
                }
                Section("Data") {
                    Link("Transit data sources", destination: URL(string: "https://transitous.org/sources/")!)
                    Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                }
            }
            .scrollContentBackground(Look.museum ? .hidden : .automatic)
            .background(Look.museum ? Look.ground : .clear)
            .navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { session.memory.save(); dismiss() } } }
        }
        // An open sheet keeps its old light or dark unless it's told too.
        .preferredColorScheme(Look.scheme)
    }
}

extension Say {
    /// Your own region's dates, always with a 12-hour clock.
    static var locale: Locale {
        var c = Locale.Components(locale: .current)
        c.hourCycle = .oneToTwelve
        return Locale(components: c)
    }
}
