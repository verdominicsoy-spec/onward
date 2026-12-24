import AppIntents
import SwiftUI

/// Things to change later, jotted down on the road. Kept in their own file so nothing else can take them down with it.
@MainActor @Observable
final class Notes {
    static let shared = Notes()
    struct Note: Codable, Identifiable {
        var id = UUID()
        var text: String
        var at = Date()
        var doing: String
        var done = false
    }
    private(set) var list: [Note] = []
    /// What the app was showing, so a short note still makes sense days later.
    @ObservationIgnored var doing: () -> String = { "" }
    private static let file = URL.applicationSupportDirectory.appending(path: "notes.json")

    private init() {
        guard let data = try? Data(contentsOf: Self.file) else { return }
        if let l = try? JSONDecoder().decode([Note].self, from: data) { list = l }
        // Never write over notes that couldn't be read.
        else { try? data.write(to: Self.file.deletingLastPathComponent().appending(path: "notes-\(Int(Date().timeIntervalSince1970)).json")) }
    }

    func add(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        list.insert(Note(text: t, doing: doing()), at: 0)
        save()
    }

    func tick(_ n: Note) { if let i = list.firstIndex(where: { $0.id == n.id }) { list[i].done.toggle(); save() } }
    func remove(_ n: Note) { list.removeAll { $0.id == n.id }; save() }

    var text: String {
        list.filter { !$0.done }.map { "- \($0.text) (\(Self.when($0.at)), \($0.doing))" }.joined(separator: "\n")
    }

    static func when(_ d: Date) -> String { d.formatted(.dateTime.day().month().hour().minute().locale(Say.locale)) }

    private func save() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        // Siri can add one while the phone is locked.
        try? JSONEncoder().encode(list).write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// The pencil in the corner of every card.
struct NoteButton: View {
    @Environment(Session.self) private var session
    var size: CGFloat = 34
    var body: some View {
        Button { session.noting = true } label: {
            Image(systemName: "square.and.pencil").font(size > 40 ? .body : .subheadline.weight(.semibold)).foregroundStyle(Look.ink.opacity(0.8))
                .frame(width: size, height: size).background(Look.ink.opacity(0.12), in: .circle)
                // Easy to hit while walking, whatever size it looks.
                .padding(max(0, (44 - size) / 2)).contentShape(.circle).padding(-max(0, (44 - size) / 2))
        }
        .buttonStyle(Press()).accessibilityLabel("Write a note for later")
    }
}

struct NotesSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// Survives the app being closed halfway through a sentence.
    @AppStorage("noteDraft") private var draft = ""
    @FocusState private var typing: Bool
    private var notes: Notes { .shared }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("What should change?", text: $draft, axis: .vertical).lineLimit(2...6).focused($typing)
                    Button("Save note") { add() }.fontWeight(.semibold).disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } footer: {
                    Text(notes.list.isEmpty ? "Horizon adds the time and what you were doing. You can also say \"Add a note in Horizon\" to Siri, or put that on the Action button." : "")
                }
                if !notes.list.isEmpty {
                    Section("For later") {
                        ForEach(notes.list) { n in
                            Button { withAnimation(.smooth) { notes.tick(n) } } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Image(systemName: n.done ? "checkmark.circle.fill" : "circle").foregroundStyle(n.done ? Look.accent : Look.ink.opacity(0.5)).contentTransition(.symbolEffect(.replace))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(n.text).strikethrough(n.done).foregroundStyle(Look.ink.opacity(n.done ? 0.55 : 1))
                                        Text([Notes.when(n.at), n.doing].filter { !$0.isEmpty }.joined(separator: ", ")).font(.footnote).foregroundStyle(Look.ink.opacity(0.7))
                                    }
                                }
                            }
                            .accessibilityHint(n.done ? "Marks it as not done" : "Marks it as done")
                            .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { withAnimation { notes.remove(n) } }.tint(.red) }
                        }
                    }
                }
            }
            .scrollContentBackground(Look.museum ? .hidden : .automatic)
            .background(Look.museum ? Look.ground : .clear)
            .navigationTitle("Notes for later")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { if !notes.text.isEmpty { ShareLink(item: notes.text) } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sensoryFeedback(.success, trigger: notes.list.count) { $1 > $0 }
        .onAppear { typing = true }
        // Closing it keeps what you wrote, even if you didn't tap Save.
        .onDisappear { add() }
        .preferredColorScheme(Look.scheme)
    }

    private func add() { withAnimation(.smooth) { notes.add(draft) }; draft = "" }
}

struct AddNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a note"
    static let description = IntentDescription("Saves something to change in Horizon later.")
    @Parameter(title: "Note", requestValueDialog: "What should change?") var text: String
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await Notes.shared.add(text)
        return .result(dialog: "Saved for later.")
    }
}

struct HorizonShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddNoteIntent(), phrases: ["Add a note in \(.applicationName)", "Take a note in \(.applicationName)"], shortTitle: "Add a note", systemImageName: "square.and.pencil")
    }
}
