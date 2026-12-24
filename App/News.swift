import Foundation

/// What changed, newest first. Raise the number in Config/Version.xcconfig and add an entry here with every update.
enum News {
    struct Entry: Identifiable { var version: String, name: String, points: [String]; var id: String { version } }

    static let log = [
        Entry(version: "0.1", name: "First ride", points: [
            "Plan trips across the UK by train, bus, tram and on foot, in whatever mix you like",
            "One voice takes you the whole way, including when to get off",
            "Follow your trip on the lock screen and in the Dynamic Island",
            "Works without signal once a trip has started",
        ]),
    ]

    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? log[0].version }

    /// Apps signed with a free account stop opening after a week. Your Mac renews it before then.
    static var expires: Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let a = data.range(of: Data("<plist".utf8)), let b = data.range(of: Data("</plist>".utf8)),
              let plist = try? PropertyListSerialization.propertyList(from: data[a.lowerBound..<b.upperBound], format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }
}
