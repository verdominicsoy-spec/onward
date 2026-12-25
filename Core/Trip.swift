import Foundation

enum Mode: String, Codable, Sendable, CaseIterable {
    case walk, bus, train, tube, tram, ferry, other

    init(motis: String) {
        switch motis {
        case "WALK", "FOOT": self = .walk
        case "BUS", "COACH": self = .bus
        case "SUBWAY": self = .tube
        case "TRAM": self = .tram
        case "FERRY": self = .ferry
        case let m where m.contains("RAIL") || m == "LONG_DISTANCE" || m == "SUBURBAN": self = .train
        default: self = .other
        }
    }

    var noun: String {
        switch self {
        case .walk: "walk"
        case .bus: "bus"
        case .train, .tube: "train"
        case .tram: "tram"
        case .ferry: "ferry"
        case .other: "service"
        }
    }

    var symbol: String {
        switch self {
        case .walk: "figure.walk"
        case .bus: "bus.fill"
        case .train: "train.side.front.car"
        case .tube: "tram.fill.tunnel"
        case .tram: "tram.fill"
        case .ferry: "ferry.fill"
        case .other: "arrow.triangle.swap"
        }
    }

    var onRails: Bool { self == .train || self == .tube || self == .tram }
}

struct Stop: Codable, Hashable, Sendable {
    var name: String
    var coord: Coord
    var time: Date
    var platform: String?
    // Optional, so trips saved by older versions still open.
    var code: String?
    /// "northbound", on the Tube.
    var heading: String?
}

/// One thing to do on a walk, such as a turn.
struct Move: Codable, Hashable, Sendable {
    var along: Double
    var text: String
    var symbol: String
}

struct Leg: Codable, Hashable, Sendable {
    var mode: Mode
    var from: Stop
    var to: Stop
    var line: String
    var headsign: String
    var company: String
    /// Stops between getting on and getting off.
    var between: [Stop]
    var path: Path
    var moves: [Move]
    /// The same vehicle carries on under a new number.
    var staysOn: Bool

    var start: Date { from.time }
    var end: Date { to.time }
    var duration: TimeInterval { end.timeIntervalSince(start) }
    var stopCount: Int { between.count + 1 }
    /// "platform 1, northbound", "southbound platform" or "stand B".
    var platform: String? {
        if let p = from.platform { return (mode == .bus ? "stand " : "platform ") + p + (from.heading.map { ", \($0)" } ?? "") }
        return from.heading.map { "\($0) platform" }
    }
    /// Its name in TfL's list of troubled lines. A bus can share a number with nothing there, but trains elsewhere can share a name.
    func trouble(in bad: [String: String]) -> String? {
        guard mode == .tube || mode == .train || mode == .tram, Platforms.station(from.code) != nil || ["elizabeth", "london overground"].contains(Platforms.plain(company)) else { return nil }
        let name = Platforms.plain(line), hit = bad[name] ?? bad[Platforms.plain(company)]
        return hit.map { "\(name == "dlr" ? "DLR" : Say.service(self).capitalizedFirst): \($0)" }
    }
    /// National Rail's come from the timetable, and big stations often change them.
    var platformMayChange: Bool { mode == .train && Platforms.station(from.code) == nil }
    /// Track never turns sharply, but streets do, so only rails get curved.
    var drawn: Path { mode.onRails ? path.curved : path }
}

struct Trip: Codable, Hashable, Sendable, Identifiable {
    var legs: [Leg]
    var start: Date { legs.first?.start ?? .distantPast }
    var end: Date { legs.last?.end ?? .distantPast }
    var duration: TimeInterval { end.timeIntervalSince(start) }
    var rides: [Leg] { legs.filter { $0.mode != .walk } }
    var changes: Int { max(0, rides.filter { !$0.staysOn }.count - 1) }
    var walking: TimeInterval { legs.filter { $0.mode == .walk }.reduce(0) { $0 + $1.duration } }
    var id: String {
        "\(start.timeIntervalSince1970)-" + legs.map { "\($0.mode.rawValue)\($0.line)\($0.to.name)" }.joined(separator: "|")
    }

    /// Lower is better. A change has to save about 8 minutes to be worth it.
    var hassle: Double { duration / 60 + Double(changes) * 8 + walking / 60 * 0.3 }
}

extension Trip {
    /// The same trip with its first and last walks carried on to where you really start and stop, at a metre a second, as station stairs are slow.
    func stretched(from: Coord?, to: Coord?) -> Trip {
        var t = self
        if let from, var l = legs.first, l.mode == .walk, let edge = l.path.points.first {
            let d = from.distance(to: edge)
            l.path = Path([from] + l.path.points); l.from.coord = from; l.from.time -= d
            for i in l.moves.indices { l.moves[i].along += d }
            t.legs[0] = l
        }
        if let to, var l = t.legs.last, l.mode == .walk, let edge = l.path.points.last {
            l.path = Path(l.path.points + [to]); l.to.coord = to; l.to.time += edge.distance(to: to)
            t.legs[t.legs.count - 1] = l
        }
        return t
    }

    /// The whole way on foot.
    static func onFoot(from: Coord, to: Coord, path: Path, moves: [Move], duration: TimeInterval, start: Date) -> Trip {
        Trip(legs: [Leg(mode: .walk, from: Stop(name: "Start", coord: from, time: start, platform: nil),
                        to: Stop(name: "your destination", coord: to, time: start.addingTimeInterval(duration), platform: nil),
                        line: "", headsign: "", company: "", between: [], path: path, moves: moves, staysOn: false)])
    }
}

enum Badge: String, Sendable { case simple = "Simple and fast", fastest = "Arrives first", leastWalking = "Least walking" }

struct Choice: Identifiable, Hashable, Sendable {
    var trip: Trip
    var badge: Badge?
    var id: String { trip.id }
}

enum Ranking {
    /// The simple one first, then whatever beats it at something, then the rest by departure.
    /// Leaves out rides that are mostly walking and no quicker than going all the way on foot. The walk joins in when it's within your limit, or nothing beats it.
    static func sensible(_ rides: [Trip], foot: Trip?, limit: TimeInterval, arriveBy: Bool = false) -> [Trip] {
        guard let foot else { return rides }
        let good = rides.filter { $0.duration < foot.duration || $0.walking < foot.duration / 2 }
        let beaten = good.contains { arriveBy ? $0.start > foot.start : $0.end < foot.end }
        return foot.duration < limit || !beaten ? good + [foot] : good
    }

    static func christmas(_ at: Date) -> Bool {
        var uk = Calendar(identifier: .gregorian); uk.timeZone = TimeZone(identifier: "Europe/London")!
        let d = uk.dateComponents([.month, .day], from: at)
        return d.month == 12 && d.day == 25
    }

    /// Why there's little on offer: Christmas, or nothing to ride for two hours.
    static func quiet(_ trips: [Trip], leaving: Date) -> String? {
        if christmas(leaving) { return "It's Christmas Day, so hardly any trains or buses are running." }
        let first = trips.filter { !$0.rides.isEmpty }.map(\.start).min()
        if let first, first.timeIntervalSince(leaving) < 7200 { return nil }
        return first.map { "Nothing to ride until \(Say.when($0))." }
    }

    static func rank(_ trips: [Trip], leaving: Date) -> [Choice] {
        var seen = Set<String>()
        let all = trips.filter { !$0.legs.isEmpty && seen.insert($0.id).inserted }
        // Nobody wants to set off sooner to get there later, unless it saves a real walk.
        let unique = all.filter { t in
            !all.contains { o in o.start >= t.start && o.end <= t.end && o.duration < t.duration && o.hassle < t.hassle && t.walking > o.walking - 180 }
        }
        // Waiting at home counts too, or a quick trip in an hour would always win.
        func cost(_ t: Trip) -> Double { t.hassle + max(0, t.start.timeIntervalSince(leaving)) / 60 * 0.8 }
        guard let simple = unique.min(by: { cost($0) < cost($1) }) else { return [] }
        var out = [Choice(trip: simple, badge: .simple)]
        if let fast = unique.min(by: { $0.end < $1.end }), fast.end < simple.end.addingTimeInterval(-60) {
            out.append(Choice(trip: fast, badge: .fastest))
        }
        if let lazy = unique.min(by: { $0.walking < $1.walking }), lazy.walking < simple.walking - 180,
           !out.contains(where: { $0.id == lazy.id }) {
            out.append(Choice(trip: lazy, badge: .leastWalking))
        }
        let rest = unique.filter { t in !out.contains { $0.id == t.id } }.sorted { $0.start < $1.start }
        return out + rest.map { Choice(trip: $0, badge: nil) }
    }
}
