import Foundation

/// Apple's walking directions often say "Take a right onto the sidewalk". This says which one.
enum Vague {
    case sidewalk, other

    /// Nil when the direction already names a street, or stairs or a bridge you can't miss.
    init?(_ text: String) {
        let t = text.lowercased()
        if t.hasSuffix("the sidewalk") || t.hasSuffix("the pavement") { self = .sidewalk; return }
        guard !t.hasSuffix("on the left"), !t.hasSuffix("on the right"),
              ["the path", "the road", "the walkway", "left", "right", "turn"].contains(where: { t.hasSuffix($0) }), !t.contains("onto") || t.contains("onto the ") else { return nil }
        self = .other
    }

    /// A sidewalk goes with its street. Anything else goes with something you can see, the street you're on, or the nearest one.
    func name(_ text: String, street: String?, sight: String?, on: String? = nil) -> String {
        if self == .sidewalk, let street { return "\(text) on \(street)" }
        if let sight { return "\(text) by \(sight)" }
        if self == .other, let on { return "\(text) off \(on)" }
        return street.map { "\(text) near \($0)" } ?? text
    }

    /// The street a direction puts you on: "Take a left onto Albany Road".
    static func street(in text: String) -> String? {
        guard Vague(text) == nil, let r = text.range(of: "onto ") ?? text.range(of: "Start on "), !text[r.upperBound...].hasPrefix("the ") else { return nil }
        return String(text[r.upperBound...])
    }

    /// Apple's address for a spot can have a building where the street should be: "Friars House", in "Friars House, Manor House Drive".
    static func street(_ found: String?, address: String?) -> String? {
        let parts = (address ?? "").components(separatedBy: ", ")
        guard let s = parts.count > 1 ? parts.last : found, let last = s.lowercased().split(separator: " ").last else { return nil }
        return ["house", "flats", "building", "hall", "block", "station", "centre", "center", "university", "park"].contains(last) || s.contains(where: \.isNumber) ? nil : s
    }

    /// Cuts "Whittle Arch - Coventry (North)" down to what you'd say out loud. Nil for names nobody could look for.
    static func sight(_ name: String) -> String? {
        let s = name.components(separatedBy: " - ")[0].components(separatedBy: " (")[0].trimmingCharacters(in: .whitespaces)
        let words = s.lowercased().split(separator: " ")
        return s.count < 3 || s.count > 30 || words.contains { ["stop", "stand", "rank"].contains($0) } ? nil : s
    }
}
