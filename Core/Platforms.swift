import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Finds Tube and DLR platforms, which the timetable leaves out, in TfL's free live feed. It says nothing rather than guess.
actor Platforms {
    static let shared = Platforms()
    struct Side: Hashable, Sendable { var platform: String?; var heading: String? }
    /// A platform serves the same direction all day, so one answer lasts until the app closes.
    private var known: [URL: Side?] = [:]

    func fill(_ trip: Trip) async -> Trip {
        var t = trip
        for (i, l) in trip.legs.enumerated() where l.from.platform == nil && l.from.heading == nil {
            guard !Task.isCancelled, let from = Self.station(l.from.code), let to = Self.station(l.to.code), let line = Self.line(l),
                  let s = await side(line, from, to) else { continue }
            t.legs[i].from.platform = s.platform; t.legs[i].from.heading = s.heading
        }
        return t
    }

    private func side(_ line: String, _ from: String, _ to: String) async -> Side? {
        let base = "https://api.tfl.gov.uk"
        guard let ask = URL(string: "\(base)/StopPoint/\(from)/DirectionTo/\(to)?lineId=\(line)"), let trains = URL(string: "\(base)/Line/\(line)/Arrivals/\(from)") else { return nil }
        if let k = known[ask] { return k }
        guard let way = await get(String.self, ask), let list = await get([Arrival].self, trains), !list.isEmpty else { return nil }
        let s = Self.pick(list, way)
        known[ask] = .some(s)
        return s
    }

    private func get<T: Decodable>(_ type: T.Type, _ url: URL) async -> T? {
        guard let (d, r) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 5)), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let read = JSONDecoder(); read.dateDecodingStrategy = .iso8601
        return try? read.decode(type, from: d)
    }

    // MARK: Live times

    struct Due: Decodable { var lineId: String, vehicleId: String?, expectedArrival: Date }

    /// When the next Tube trains or London buses you could take on this leg are due. Empty when TfL can't say.
    func coming(_ leg: Leg) async -> [Date] {
        guard leg.mode == .tube || leg.mode == .bus, let from = Self.stop(leg.from.code), let to = Self.stop(leg.to.code), let line = Self.line(leg) else { return [] }
        let base = "https://api.tfl.gov.uk/StopPoint/"
        guard let a = URL(string: base + from + "/Arrivals"), let b = URL(string: base + to + "/Arrivals") else { return [] }
        async let here = get([Due].self, a), there = get([Due].self, b)
        return Self.match(await here ?? [], await there ?? [], line: line, anywhere: leg.mode == .bus)
    }

    /// Lines split, so a train only counts if TfL also expects that very train at your stop, later. A bus stop only serves one way.
    static func match(_ here: [Due], _ there: [Due], line: String, anywhere: Bool) -> [Date] {
        here.filter { h in
            h.lineId == line && (anywhere || there.contains { $0.lineId == line && $0.expectedArrival > h.expectedArrival && $0.vehicleId == h.vehicleId && !["", "000"].contains(h.vehicleId ?? "") })
        }.map(\.expectedArrival).sorted()
    }

    static func stop(_ code: String?) -> String? {
        station(code) ?? code?.split(separator: "_").last.flatMap { $0.hasPrefix("490") ? String($0) : nil }
    }

    // MARK: Line trouble

    struct Line: Decodable { var name: String, lineStatuses: [State]; struct State: Decodable { var statusSeverity: Int, statusSeverityDescription: String } }
    private var lines: (at: Date, bad: [String: String])?

    /// What's wrong on London's lines right now, such as "jubilee": "severe delays". Asked every two minutes at most.
    func trouble() async -> [String: String] {
        if let l = lines, l.at.timeIntervalSinceNow > -120 { return l.bad }
        guard let url = URL(string: "https://api.tfl.gov.uk/Line/Mode/tube,dlr,overground,elizabeth-line/Status"), let all = await get([Line].self, url) else { return lines.map { $0.at.timeIntervalSinceNow > -900 ? $0.bad : [:] } ?? [:] }
        let bad = Self.bad(all)
        lines = (.now, bad)
        return bad
    }

    static func bad(_ all: [Line]) -> [String: String] {
        // 10, 18 and 19 are TfL's numbers for nothing to worry about.
        Dictionary(all.compactMap { l in l.lineStatuses.first { ![10, 18, 19].contains($0.statusSeverity) }.map { (plain(l.name), $0.statusSeverityDescription.lowercased()) } }, uniquingKeysWith: { a, _ in a })
    }

    /// "Elizabeth line" and "Elizabeth" are the same line.
    static func plain(_ s: String) -> String { let l = s.lowercased(); return l.hasSuffix(" line") ? String(l.dropLast(5)) : l }

    struct Arrival: Decodable { var platformName: String?, direction: String? }

    /// Some stations use two platforms for one direction. Then only the direction is certain.
    static func pick(_ list: [Arrival], _ way: String) -> Side? {
        let sides = Set(list.filter { $0.direction == way }.compactMap { $0.platformName.map(read) })
        guard let one = sides.first else { return nil }
        let s = Side(platform: Set(sides.map(\.platform)).count == 1 ? one.platform : nil, heading: Set(sides.map(\.heading)).count == 1 ? one.heading : nil)
        return s.platform == nil && s.heading == nil ? nil : s
    }

    /// "Northbound - Platform 1", "Platform 9" or just "B".
    static func read(_ name: String) -> Side {
        let parts = name.components(separatedBy: "Platform")
        let word = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: " -")).lowercased()
        let number = (parts.count > 1 ? parts[1] : name).trimmingCharacters(in: .whitespaces)
        return Side(platform: (1...3).contains(number.count) ? number : nil, heading: word.hasSuffix("bound") ? word : nil)
    }

    /// "gb-dft-bods-london_9400ZZLULNB1" is platform 1 at the station TfL calls 940GZZLULNB.
    static func station(_ code: String?) -> String? {
        guard let id = code?.split(separator: "_").last, id.hasPrefix("9400ZZ"), id.count >= 11 else { return nil }
        return "940G" + id.dropFirst(4).prefix(7)
    }

    private static func line(_ l: Leg) -> String? {
        guard !l.line.isEmpty else { return nil }
        return l.line.lowercased().replacingOccurrences(of: " & ", with: "-").replacingOccurrences(of: " ", with: "-").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
    }
}
