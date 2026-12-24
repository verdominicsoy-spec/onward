import Foundation

struct Coord: Codable, Hashable, Sendable {
    var lat: Double
    var lon: Double

    /// Metres to another point. Flat-earth maths is well within a metre at city scale.
    func distance(to o: Coord) -> Double {
        let (x, y) = offset(to: o)
        return (x * x + y * y).squareRoot()
    }

    func offset(to o: Coord) -> (x: Double, y: Double) {
        let k = 111_195.0
        return ((o.lon - lon) * k * cos((lat + o.lat) / 2 * .pi / 180), (o.lat - lat) * k)
    }
}

/// A line on the map that knows how far along it each point is.
struct Path: Codable, Hashable, Sendable {
    var points: [Coord]
    private(set) var marks: [Double]
    var length: Double { marks.last ?? 0 }

    init(_ points: [Coord]) {
        self.points = points
        var m: [Double] = [], total = 0.0
        for i in points.indices {
            if i > 0 { total += points[i - 1].distance(to: points[i]) }
            m.append(total)
        }
        marks = m
    }

    /// Nearest place on the line, looking only between two distances along it so loops don't confuse it.
    func locate(_ c: Coord, from: Double = 0, to: Double = .infinity) -> (along: Double, away: Double) {
        guard points.count > 1 else { return (0, points.first?.distance(to: c) ?? .infinity) }
        var best = (along: from, away: Double.infinity)
        for i in 1..<points.count where marks[i] >= from && marks[i - 1] <= to {
            let a = points[i - 1], ab = a.offset(to: points[i]), ap = a.offset(to: c)
            let len2 = ab.x * ab.x + ab.y * ab.y
            let t = len2 == 0 ? 0 : min(1, max(0, (ap.x * ab.x + ap.y * ab.y) / len2))
            let dx = ap.x - t * ab.x, dy = ap.y - t * ab.y
            let away = (dx * dx + dy * dy).squareRoot()
            if away < best.away { best = (marks[i - 1] + t * (marks[i] - marks[i - 1]), away) }
        }
        return best
    }

    /// A smooth curve through every point, for lines whose points are too far apart to look round.
    var curved: Path {
        guard points.count > 2 else { return self }
        var out = [points[0]]
        for i in 1..<points.count {
            let a = points[i - 1], b = points[i], size = a.distance(to: b)
            guard size > 0 else { continue }
            let before = i > 1 ? points[i - 2] : a, after = i + 1 < points.count ? points[i + 1] : b
            // Slopes are scaled to this gap, so a short hop beside a long one doesn't loop.
            func slope(_ p: Coord, _ q: Coord) -> (lat: Double, lon: Double) {
                let d = p.distance(to: q)
                return d == 0 ? (0, 0) : ((q.lat - p.lat) / d * size, (q.lon - p.lon) / d * size)
            }
            let start = slope(before, b), end = slope(a, after)
            let steps = min(24, max(1, Int(size / 20)))
            for k in 1...steps {
                let t = Double(k) / Double(steps), t2 = t * t, t3 = t2 * t
                let h0 = 2 * t3 - 3 * t2 + 1, h1 = t3 - 2 * t2 + t, h2 = 3 * t2 - 2 * t3, h3 = t3 - t2
                out.append(k == steps ? b : Coord(lat: h0 * a.lat + h1 * start.lat + h2 * b.lat + h3 * end.lat, lon: h0 * a.lon + h1 * start.lon + h2 * b.lon + h3 * end.lon))
            }
        }
        return Path(out)
    }

    /// Cut wherever it has bent 8 degrees. The map drops points inside a long line, which turns curves into corners, but never the ends.
    var pieces: [[Coord]] {
        guard points.count > 2 else { return [points] }
        var out: [[Coord]] = [], piece = [points[0]], first: Double?
        for i in 1..<points.count {
            let d = points[i - 1].offset(to: points[i])
            if d.x != 0 || d.y != 0 {
                let way = atan2(d.x, d.y)
                if let f = first, abs(remainder(way - f, 2 * .pi)) > 8 * .pi / 180 {
                    out.append(piece); piece = [points[i - 1]]; first = way
                } else if first == nil { first = way }
            }
            piece.append(points[i])
        }
        return out + [piece]
    }

    func point(at along: Double) -> Coord {
        guard let first = points.first else { return Coord(lat: 0, lon: 0) }
        guard let i = marks.firstIndex(where: { $0 >= along }), i > 0 else { return along <= 0 ? first : points.last! }
        let span = marks[i] - marks[i - 1], t = span == 0 ? 0 : (along - marks[i - 1]) / span
        let a = points[i - 1], b = points[i]
        return Coord(lat: a.lat + t * (b.lat - a.lat), lon: a.lon + t * (b.lon - a.lon))
    }

    static func decode(_ s: String, precision: Int) -> [Coord] {
        let scale = pow(10.0, Double(precision))
        var out: [Coord] = [], lat = 0, lon = 0
        var bytes = Array(s.utf8)[...]
        func next() -> Int? {
            var result = 0, shift = 0
            while let b = bytes.popFirst() {
                let v = Int(b) - 63
                result |= (v & 31) << shift
                shift += 5
                if v < 32 { return result & 1 == 1 ? ~(result >> 1) : result >> 1 }
            }
            return nil
        }
        while let a = next(), let b = next() {
            lat += a; lon += b
            out.append(Coord(lat: Double(lat) / scale, lon: Double(lon) / scale))
        }
        return out
    }
}
