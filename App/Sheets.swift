import SwiftUI

struct NewsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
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
                    Section { LabeledContent("Works until", value: d.formatted(date: .abbreviated, time: .shortened)) } footer: {
                        Text("Your Mac renews this at home when it installs the app again.")
                    }
                }
            }
            .navigationTitle("What’s new")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct SettingsSheet: View {
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        @Bindable var session = session
        NavigationStack {
            Form {
                Section { Toggle("Voice", isOn: Binding { !session.memory.muted } set: { _ in session.toggleMute() }) } footer: {
                    Text("For a nicer voice, download a Premium English (UK) one in Settings, Accessibility, Read & Speak, Voices.")
                }
                Section {
                    TextField("Email or website", text: $session.memory.contact).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Contact for Transitous") } footer: {
                    Text("Transitous is the free service that finds your trains and buses. Its volunteers ask for a way to reach you if the app causes trouble. This is sent with each search.")
                }
                Section("Data") {
                    Link("Transit data sources", destination: URL(string: "https://transitous.org/sources/")!)
                    Link("© OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                }
            }
            .navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { session.memory.save(); dismiss() } } }
        }
    }
}
