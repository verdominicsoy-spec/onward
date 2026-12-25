import Foundation

/// Everything kept on the phone, so a trip works with no signal at all.
struct Memory: Codable {
    var home: Place?
    var work: Place?
    var recents: [Place] = []
    var mix = Mix()
    var muted = false
    /// Transitous asks apps to say how to reach whoever runs them. Only sent if you fill it in.
    var contact = ""
    var lastSearch: Search?
    var active: Active?
    // Anything added after version 0.1 must be optional, or older saves can't be read and everything is lost.
    var saved: [Place]?
    var reminder: Reminder?
    var voice: String?
    /// The lock screen map shows the whole step, not just around you.
    var wholeMap: Bool?

    struct Search: Codable { var to: Place; var trips: [Trip]; var made: Date }
    struct Reminder: Codable { var to: Place; var at: Date }
    struct Active: Codable { var guide: Guide; var to: Place }

    private static let file = URL.applicationSupportDirectory.appending(path: "memory.json")

    static func load() -> Memory {
        guard let d = try? Data(contentsOf: file) else { return Memory() }
        if let m = try? JSONDecoder().decode(Memory.self, from: d) { return m }
        // The next save would write over places that couldn't be read, so keep a copy.
        try? d.write(to: file.deletingLastPathComponent().appending(path: "memory-unread.json"))
        return Memory()
    }

    func save() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        // Must stay writable while the phone is locked in your pocket.
        try? JSONEncoder().encode(self).write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
