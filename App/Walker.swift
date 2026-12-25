import CoreLocation
import MapKit

/// Swaps the transit service's vague walks for Apple's, which know real turns and street names.
enum Walker {
    struct Walk: Sendable { var path: Path; var moves: [Move]; var duration: TimeInterval }

    static func fetch(from: Coord, to: Coord) async -> Walk? {
        let r = MKDirections.Request()
        r.source = MKMapItem(location: CLLocation(latitude: from.lat, longitude: from.lon), address: nil)
        r.destination = MKMapItem(location: CLLocation(latitude: to.lat, longitude: to.lon), address: nil)
        r.transportType = .walking
        guard let route = try? await MKDirections(request: r).calculate().routes.first else { return nil }
        let path = Path(route.polyline.coords)
        guard path.points.count > 1 else { return nil }
        var along = 0.0, moves: [Move] = []
        for s in route.steps {
            // A step is the stretch you walk before its turn, so the turn is where the step ends.
            if let c = s.polyline.coords.last { along = max(along, path.locate(c, from: along).along) }
            let text = s.instructions.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            // The app announces the arrival itself, and "Proceed to the route" says nothing.
            if !text.isEmpty, !text.lowercased().hasPrefix("proceed to"), !text.lowercased().contains("destination"), !text.lowercased().hasPrefix("arrive") {
                moves.append(Move(along: along, text: text, symbol: symbol(text)))
            }
        }
        return Walk(path: path, moves: moves, duration: route.expectedTravelTime)
    }

    /// Adds a street or a landmark to turns that don't say where. Whatever isn't found in 3 seconds is left as it was.
    static func named(_ w: Walk) async -> Walk {
        let finds = await withTaskGroup(of: (Int, (street: String?, sights: [String]))?.self) { group in
            // shortcut: Apple refuses more than about 50 lookups a minute, so only the first 15 vague turns of a walk get one. Raise it if long walks still sound vague.
            let on = w.moves.indices.map { $0 > 0 ? Vague.street(in: w.moves[$0 - 1].text) : nil }
            for (i, m) in w.moves.enumerated().filter({ Vague($1.text) != nil }).prefix(15) {
                let kind = Vague(m.text)!, corner = w.path.point(at: m.along)
                let end = i + 1 < w.moves.count ? w.moves[i + 1].along : w.path.length
                let after = w.path.point(at: m.along + min(25, (end - m.along) / 2))
                group.addTask {
                    if kind == .sidewalk, let s = await street(at: after) { return (i, (s, [])) }
                    let seen = await sights(near: corner)
                    return (i, (seen.isEmpty && on[i] == nil ? await street(at: corner) : nil, seen))
                }
            }
            group.addTask { try? await Task.sleep(for: .seconds(3)); return nil }
            var out: [Int: (street: String?, sights: [String])] = [:], left = min(15, w.moves.count { Vague($0.text) != nil })
            while left > 0, let next = await group.next(), let (i, f) = next { out[i] = f; left -= 1 }
            group.cancelAll()
            return out
        }
        let said = w.moves
        var w = w, used: Set<String> = []
        for (i, f) in finds.sorted(by: { $0.key < $1.key }) {
            // The same landmark for two turns in a row would only confuse.
            let sight = f.sights.first { !used.contains($0) } ?? f.sights.first
            if let sight { used.insert(sight) }
            w.moves[i].text = Vague(w.moves[i].text)!.name(w.moves[i].text, street: f.street, sight: sight, on: i > 0 ? Vague.street(in: said[i - 1].text) : nil)
        }
        return w
    }

    private static func street(at c: Coord) async -> String? {
        guard let p = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.lat, longitude: c.lon)).first else { return nil }
        return Vague.street(p.thoroughfare, address: p.name)
    }

    /// Things you'd spot from the corner, best first. Apple files plenty of offices and flats under schools, hotels and stores, so those are out. Big ones count from further away than shops.
    private static func sights(near c: Coord) async -> [String] {
        let big: Set<MKPointOfInterestCategory> = [.landmark, .castle, .fortress, .nationalMonument, .museum, .theater, .musicVenue, .movieTheater, .stadium, .library, .university, .hospital, .park, .publicTransport, .fireStation, .police]
        let small: Set<MKPointOfInterestCategory> = [.foodMarket, .cafe, .restaurant, .bakery, .pharmacy, .bank, .postOffice, .nightlife, .gasStation]
        let r = MKLocalPointsOfInterestRequest(center: c.cl, radius: 60)
        r.pointOfInterestFilter = MKPointOfInterestFilter(including: Array(big.union(small)))
        guard let found = try? await MKLocalSearch(request: r).start().mapItems else { return [] }
        let here = CLLocation(latitude: c.lat, longitude: c.lon)
        return found.compactMap { item -> (String, Double)? in
            guard let name = item.name.flatMap(Vague.sight), let kind = item.pointOfInterestCategory else { return nil }
            let far = item.location.distance(from: here) + (big.contains(kind) ? 0 : 20)
            return far < 45 ? (name, far) : nil
        }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// Out on the street, on the way from one place towards another. Far enough to have left a station.
    static func street(from: Coord, towards to: Coord) async -> Coord? {
        // Apple won't walk you to another city, so aim for a spot 600 metres along.
        let d = from.distance(to: to), t = d > 600 ? 600 / d : 1
        guard let w = await fetch(from: from, to: Coord(lat: from.lat + (to.lat - from.lat) * t, lon: from.lon + (to.lon - from.lon) * t)), w.path.length > 100 else { return nil }
        return w.path.point(at: 100)
    }

    /// Improves every outdoor walk in a trip. Anything that fails keeps what it had.
    static func improve(_ trip: Trip) async -> Trip {
        let found = await withTaskGroup(of: (Int, Walk?).self) { group in
            for (i, l) in trip.legs.enumerated() where l.mode == .walk && l.path.length > 60 && !between(trip, i) {
                group.addTask {
                    guard let w = await fetch(from: l.from.coord, to: l.to.coord) else { return (i, nil) }
                    return (i, await named(w))
                }
            }
            var out: [Int: Walk] = [:]
            for await (i, w) in group { out[i] = w }
            return out
        }
        var t = trip
        for (i, w) in found where w.path.length < trip.legs[i].path.length * 1.5 + 100 {
            t.legs[i].path = w.path
            t.legs[i].moves = w.moves
        }
        return t
    }

    /// Apple's walking routes go round the outside of a station, so leave corridors alone.
    private static func between(_ t: Trip, _ i: Int) -> Bool {
        i > 0 && i + 1 < t.legs.count && t.legs[i - 1].mode.onRails && t.legs[i + 1].mode.onRails && t.legs[i].path.length < 450
    }

    private static func symbol(_ text: String) -> String {
        // Whole words, or Brighton Road would be a right turn.
        let t = text.lowercased().split { !$0.isLetter }
        if t.contains("stairs") || t.contains("steps") { return "figure.stairs" }
        if t.contains("left") { return "arrow.turn.up.left" }
        if t.contains("right") { return "arrow.turn.up.right" }
        return "arrow.up"
    }
}

extension MKPolyline {
    var coords: [Coord] {
        var c = [CLLocationCoordinate2D](repeating: .init(), count: pointCount)
        getCoordinates(&c, range: NSRange(location: 0, length: pointCount))
        return c.map { Coord(lat: $0.latitude, lon: $0.longitude) }
    }
}

extension Coord { var cl: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) } }
