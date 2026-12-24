import Foundation

/// Works out turns from the shape of a walk, for when Apple's walking directions aren't available.
/// The transit service labels nearly every step "continue", so its own labels can't be used.
enum Turns {
    struct Piece { var along: Double; var street: String; var stairs: Bool }

    static func find(path: Path, pieces: [Piece]) -> [Move] {
        guard path.length > 25 else { return [] }
        let reach = 14.0
        func heading(_ a: Double, _ b: Double) -> Double {
            let v = path.point(at: a).offset(to: path.point(at: b))
            return atan2(v.x, v.y) * 180 / .pi
        }
        // How sharply the path bends at every few metres.
        var bends: [(along: Double, angle: Double)] = []
        var d = reach
        while d < path.length - reach {
            var a = heading(d, d + reach) - heading(d - reach, d)
            while a > 180 { a -= 360 }
            while a < -180 { a += 360 }
            bends.append((d, a))
            d += 3
        }
        var moves: [Move] = [], i = 0
        while i < bends.count {
            guard abs(bends[i].angle) > 40 else { i += 1; continue }
            var j = i
            while j + 1 < bends.count, abs(bends[j + 1].angle) > 40, bends[j + 1].angle.sign == bends[i].angle.sign { j += 1 }
            let peak = bends[i...j].max { abs($0.angle) < abs($1.angle) }!
            moves.append(turn(peak.along, peak.angle, pieces))
            i = j + 1
        }
        // One call per flight, not one per step.
        var lastStairs = -100.0
        for p in pieces where p.stairs {
            if p.along - lastStairs > 60 { moves.append(Move(along: p.along, text: "Take the stairs", symbol: "figure.stairs")) }
            lastStairs = p.along
        }
        moves.sort { $0.along < $1.along }
        // A quick left-right wiggle is a crossing or a kink, not two instructions.
        var out: [Move] = []
        for m in moves {
            let named = { (x: Move) in x.text.contains("onto") || x.symbol == "figure.stairs" }
            // Turns with no street name need more room between them, or it never stops talking.
            if let last = out.last, m.along - last.along < (named(m) && named(last) ? 20 : 45) {
                if named(m) && !named(last) { out[out.count - 1] = m }
            } else { out.append(m) }
        }
        return out
    }

    private static func turn(_ along: Double, _ angle: Double, _ pieces: [Piece]) -> Move {
        let side = angle > 0 ? "right" : "left"
        // Whichever named street the path settles on just after the corner, if it wasn't already on it.
        let before = pieces.last { $0.along < along - 8 && !$0.street.isEmpty }?.street
        let after = pieces.first { $0.along >= along - 8 && $0.along <= along + 30 && !$0.street.isEmpty }?.street
        let onto = after != nil && after != before ? " onto \(after!)" : ""
        return Move(along: along, text: "Turn \(side)\(onto)", symbol: "arrow.turn.up.\(side)")
    }
}
