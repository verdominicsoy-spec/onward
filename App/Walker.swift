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
            if let c = s.polyline.coords.first { along = max(along, path.locate(c, from: along).along) }
            let text = s.instructions.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            // The app announces the arrival itself, and "Proceed to the route" says nothing.
            if !text.isEmpty, !text.lowercased().hasPrefix("proceed to"), !text.lowercased().contains("destination"), !text.lowercased().hasPrefix("arrive") {
                moves.append(Move(along: along, text: text, symbol: symbol(text)))
            }
        }
        return Walk(path: path, moves: moves, duration: route.expectedTravelTime)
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
                group.addTask { (i, await fetch(from: l.from.coord, to: l.to.coord)) }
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
        let t = text.lowercased()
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
