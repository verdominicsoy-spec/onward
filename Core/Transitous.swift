import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct Place: Codable, Hashable, Sendable, Identifiable {
    var name: String
    var detail: String
    var coord: Coord
    var id: String { "\(name)|\(coord.lat)|\(coord.lon)" }
}

/// What the person allows. Walking is always allowed because you have to reach the stop somehow.
struct Mix: Codable, Hashable, Sendable {
    var trains = true
    var buses = true
    var trams = true
    var maxWalk = 20
    var ridesAnything: Bool { trains || buses || trams }
}

enum TransitError: Error { case busy, offline, unreadable }

/// Free, volunteer-run transit routing. https://transitous.org
struct Transitous: Sendable {
    var userAgent: String
    private let base = "https://api.transitous.org/api"

    func planURL(from: Coord, to: Coord, at: Date, arriveBy: Bool, mix: Mix) -> URL {
        var c = URLComponents(string: base + "/v5/plan")!
        var modes: [String] = []
        if mix.trains { modes += ["RAIL", "SUBWAY", "SUBURBAN"] }
        // Bus companies leave Christmas Day in their timetables, Coventry's included, and then don't run. Long-distance coaches do.
        if mix.buses { modes += Ranking.christmas(at) ? ["COACH"] : ["BUS", "COACH"] }
        if mix.trams { modes += ["TRAM", "FERRY"] }
        let q = [
            "fromPlace": "\(from.lat),\(from.lon)", "toPlace": "\(to.lat),\(to.lon)",
            "time": ISO8601DateFormatter().string(from: at), "arriveBy": "\(arriveBy)",
            "detailedTransfers": "true",
            "transitModes": modes.joined(separator: ","),
            "maxPreTransitTime": "\(mix.maxWalk * 60)", "maxPostTransitTime": "\(mix.maxWalk * 60)",
        ]
        c.queryItems = q.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }

    func plan(from: Coord, to: Coord, at: Date = Date(), arriveBy: Bool = false, mix: Mix = Mix()) async throws -> [Trip] {
        // It never returns walk-only trips, so the app gets those from Apple.
        guard mix.ridesAnything else { return [] }
        return try Self.trips(from: await get(planURL(from: from, to: to, at: at, arriveBy: arriveBy, mix: mix)))
    }

    private func get(_ url: URL) async throws -> Data {
        var r = URLRequest(url: url, timeoutInterval: 25)
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        // It drops the odd search, so ask once more before blaming your signal.
        let asked = Date()
        var got = try? await URLSession.shared.data(for: r)
        // After a long wait it really is your signal.
        if got == nil, Date().timeIntervalSince(asked) < 8 { try await Task.sleep(nanoseconds: 1_500_000_000); got = try? await URLSession.shared.data(for: r) }
        guard let (data, res) = got else { throw TransitError.offline }
        guard (res as? HTTPURLResponse)?.statusCode == 200 else { throw TransitError.busy }
        return data
    }

    // MARK: Reading the reply

    static func trips(from data: Data) throws -> [Trip] {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let reply = try? dec.decode(Reply.self, from: data) else { throw TransitError.unreadable }
        let names = Set(reply.itineraries.flatMap(\.legs).flatMap { [$0.from.name, $0.to.name, $0.headsign ?? ""] + ($0.intermediateStops ?? []).map(\.name) })
        return reply.itineraries.filter { !$0.legs.contains { $0.cancelled == true && $0.mode != "WALK" } }.map { trip($0, names) }
    }

    /// West Midlands buses cut where they're going to 19 letters, such as "Pool Meadow Bus Sta". Finish it from the other names, or drop the half word.
    static func whole(_ sign: String, _ company: String?, _ names: Set<String>) -> String {
        guard company == "West Midlands Bus", sign.count == 19 else { return sign }
        if let full = names.filter({ $0.count > 19 && $0.hasPrefix(sign) }).min(by: { ($0.count, $0) < ($1.count, $1) }) { return full }
        return sign.split(separator: " ").dropLast().joined(separator: " ")
    }

    /// Whether you, or the place you're going, may be on a station platform. The search can't find the way from there to the street, so it only offers trains.
    static func stuck(_ trips: [Trip], from: Coord, to: Coord, at: Date) -> (from: Bool, to: Bool) {
        guard let soonest = trips.map(\.start).min(), soonest.timeIntervalSince(at) < 3600 else { return (true, true) }
        return (trips.contains { t in t.rides.first.map { $0.mode == .train && $0.from.coord.distance(to: from) < 150 } ?? false },
                trips.contains { t in t.rides.last.map { $0.mode == .train && $0.to.coord.distance(to: to) < 150 } ?? false })
    }

    private static func trip(_ i: Reply.Itinerary, _ names: Set<String>) -> Trip {
        let last = i.legs.count - 1
        return Trip(legs: i.legs.enumerated().map { n, l in
            let mode = Mode(motis: l.mode)
            let pts = Path.decode(l.legGeometry.points, precision: Int(l.legGeometry.precision ?? 6))
            let path = Path(pts.count > 1 ? pts : [Coord(lat: l.from.lat, lon: l.from.lon), Coord(lat: l.to.lat, lon: l.to.lon)])
            var pieces: [Turns.Piece] = [], along = 0.0
            for s in l.steps ?? [] {
                pieces.append(.init(along: along, street: s.streetName ?? "", stairs: s.relativeDirection == "STAIRS"))
                along += s.distance
            }
            func stop(_ p: Reply.Spot, _ t: Date, _ name: String? = nil) -> Stop {
                Stop(name: name ?? p.name, coord: Coord(lat: p.lat, lon: p.lon), time: t, platform: p.track, code: p.stopId)
            }
            return Leg(
                mode: mode,
                from: stop(l.from, l.startTime, n == 0 && l.from.name == "START" ? "Start" : nil),
                to: stop(l.to, l.endTime, n == last && l.to.name == "END" ? "your destination" : nil),
                line: l.routeShortName ?? "", // The Circle line ends where it starts, and "towards" the stop you're at is no help.
                headsign: l.headsign.flatMap { Say.place($0) == Say.place(l.from.name) ? nil : whole($0, l.agencyName, names) } ?? "",
                company: (l.agencyName ?? "").replacingOccurrences(of: " (TfL)", with: ""),
                between: (l.intermediateStops ?? []).map { stop($0, $0.arrival ?? $0.departure ?? l.startTime) },
                path: path, moves: mode == .walk && !inside(i.legs, n) ? Turns.find(path: path, pieces: pieces) : [],
                staysOn: l.interlineWithPreviousLeg ?? false)
        })
    }

    /// A short walk between two trains is a station corridor.
    private static func inside(_ legs: [Reply.RawLeg], _ n: Int) -> Bool {
        guard n > 0, n + 1 < legs.count else { return false }
        let p = legs[n].legGeometry
        return Mode(motis: legs[n - 1].mode).onRails && Mode(motis: legs[n + 1].mode).onRails
            && Path(Path.decode(p.points, precision: Int(p.precision ?? 6))).length < 450
    }

    private struct Reply: Decodable {
        var itineraries: [Itinerary]
        struct Itinerary: Decodable { var legs: [RawLeg] }
        struct RawLeg: Decodable {
            var mode: String, from: Spot, to: Spot, startTime: Date, endTime: Date
            var routeShortName: String?, headsign: String?, agencyName: String?
            var intermediateStops: [Spot]?, legGeometry: Line, steps: [Step]?
            var interlineWithPreviousLeg: Bool?, cancelled: Bool?
        }
        struct Spot: Decodable { var name: String, lat: Double, lon: Double, track: String?, stopId: String?, arrival: Date?, departure: Date? }
        struct Line: Decodable { var points: String, precision: Double? }
        struct Step: Decodable { var relativeDirection: String, distance: Double, streetName: String? }
    }
}
