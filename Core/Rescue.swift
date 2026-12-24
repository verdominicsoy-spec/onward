import Foundation

/// What to do when something goes wrong and there's no signal.
enum Rescue {
    /// The soonest saved trip that leaves from a stop you can still reach on foot.
    static func find(in trips: [Trip], near here: Coord, after now: Date) -> Trip? {
        trips.compactMap { t -> Trip? in
            guard let i = t.legs.firstIndex(where: {
                $0.mode != .walk && !$0.staysOn
                    && $0.start.timeIntervalSince(now) > 30 + $0.from.coord.distance(to: here)
                    && $0.from.coord.distance(to: here) < 500
            }) else { return nil }
            var legs = Array(t.legs[i...]), first = legs[0].from
            let away = first.coord.distance(to: here)
            if away > 40 {
                first.time = now.addingTimeInterval(away)
                let start = Stop(name: "Start", coord: here, time: now, platform: nil)
                legs.insert(Leg(mode: .walk, from: start, to: first, line: "", headsign: "", company: "", between: [],
                                path: Path([here, first.coord]), moves: [], staysOn: false), at: 0)
            }
            return Trip(legs: legs)
        }.min { $0.end < $1.end }
    }

    /// "Head north east for 300 metres", for when there's no signal to fetch a proper walk.
    static func point(from: Coord, to: Coord) -> String {
        let v = from.offset(to: to), names = ["north", "north east", "east", "south east", "south", "south west", "west", "north west"]
        let deg = (atan2(v.x, v.y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return "Head \(names[Int((deg / 45).rounded()) % 8]) for about \(Say.metres(from.distance(to: to)))."
    }
}
