import Foundation

/// Turns data into words that sound right out loud.
enum Say {
    static func place(_ raw: String) -> String {
        var s = raw
        // Bus stop codes such as "Flat Street/FS3" mean nothing in your ear.
        if let slash = s.lastIndex(of: "/"), s[s.index(after: slash)...].contains(where: \.isNumber) { s = String(s[..<slash]) }
        for (a, b) in [(" Underground Station", ""), (" Rail Station", ""), (" DLR Station", "")] { s = s.replacingOccurrences(of: a, with: b) }
        return s.trimmingCharacters(in: .whitespaces)
    }

    static func minutes(_ t: TimeInterval) -> String {
        let m = max(1, Int((t / 60).rounded()))
        if m < 60 { return m == 1 ? "1 minute" : "\(m) minutes" }
        let h = m / 60, r = m % 60
        return (h == 1 ? "1 hour" : "\(h) hours") + (r == 0 ? "" : r == 1 ? " 1 minute" : " \(r) minutes")
    }

    static func stops(_ n: Int) -> String { n == 1 ? "1 stop" : "\(n) stops" }

    static func metres(_ d: Double) -> String {
        if d >= 950 { return String(format: "%.1f kilometres", d / 1000).replacingOccurrences(of: ".0 ", with: " ") }
        let step = d < 100 ? 10.0 : 50.0
        return "\(Int(max(step, (d / step).rounded() * step))) metres"
    }

    static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "Europe/London"); f.dateFormat = "h:mm a"
        return f.string(from: d)
    }

    /// "tomorrow" or "Saturday". Nothing for today.
    static func day(_ d: Date, now: Date = .now) -> String? {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/London")!
        guard let n = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: d)).day, n > 0 else { return nil }
        if n == 1 { return "tomorrow" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = c.timeZone; f.dateFormat = n < 7 ? "EEEE" : "MMM d"
        return f.string(from: d)
    }

    /// The time, and the day too when it isn't today.
    static func when(_ d: Date, now: Date = .now) -> String { clock(d) + (day(d, now: now).map { " \($0)" } ?? "") }

    /// "197 bus", "Jubilee line", "EMR train".
    static func service(_ leg: Leg) -> String {
        switch leg.mode {
        case .tube: return leg.line.isEmpty ? "tube" : "\(leg.line) line"
        case .train:
            let who = leg.company.isEmpty ? leg.line : leg.company
            // "West Midlands Trains train" says it twice.
            return who.isEmpty ? "train" : "\(who.hasSuffix(" Trains") ? String(who.dropLast(7)) : who) train"
        default: return leg.line.isEmpty ? leg.mode.noun : "\(leg.line) \(leg.mode.noun)"
        }
    }

    static func board(_ leg: Leg) -> String {
        var s = "Take the \(service(leg))"
        if !leg.headsign.isEmpty { s += " towards \(place(leg.headsign))" }
        if let p = leg.platform { s += ", from \(leg.from.platform == nil ? "the " : "")\(p)" }
        return s
    }
}
