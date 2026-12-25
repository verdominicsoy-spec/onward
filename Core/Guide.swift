import Foundation

struct Fix: Sendable {
    var coord: Coord
    var accuracy: Double
    /// Metres a second. Negative when unknown.
    var speed: Double
    var time: Date
}

struct Cue: Hashable, Sendable {
    var text: String
    /// Worth a buzz as well as a voice.
    var urgent = false
}

enum Need: Hashable, Sendable {
    /// Wandered off the walk. Needs a new walk to the same place.
    case newWalk
    /// Missed the stop. Needs a whole new trip.
    case newTrip
}

/// Everything the screen, the lock screen and the Dynamic Island show.
struct Status: Codable, Hashable, Sendable {
    enum Phase: String, Codable, Sendable { case walking, waiting, riding, done }
    var phase: Phase
    var title: String
    var detail: String
    var symbol: String
    /// Shortest useful text, for the Dynamic Island.
    var short: String
    var stopsLeft: Int?
    /// When the current step ends.
    var until: Date
    var arrival: Date
    var progress: Double
    /// No GPS, so this comes from the timetable.
    var guessing: Bool
    /// The lock screen's map of this leg, once it's drawn.
    var map: MapSpot?
}

/// A picture of the leg, and where you are on it from 0 to 1.
struct MapSpot: Codable, Hashable, Sendable {
    var file: String
    var x: Double
    var y: Double
    /// Whether it shows the whole step or just around you. Nil when there's only one view.
    var whole: Bool?
}

/// Follows a trip and decides what to say. Holds no clocks, radios or speakers, so every trip can be replayed in a test.
struct Guide: Codable, Sendable {
    private(set) var trip: Trip
    private(set) var index = 0
    private(set) var boarded = false
    private(set) var finished = false
    /// How late things are running, worked out from where you are.
    private(set) var delay: TimeInterval = 0
    /// Metres along the current leg.
    private(set) var along = 0.0

    private var legStarted: Date
    private var said = Set<String>()
    private var lastGood: Date?
    private var strayed = 0
    private var overshot = 0
    private var stopMarks: [Double] = []
    /// The last spot GPS vouched for, while the timetable is guessing past it. Optional so trips saved by older versions still open.
    private var sure: Double?

    /// Where you were before each tap on the button. Optional so trips saved by older versions still open.
    private struct Step: Codable { var index: Int, boarded: Bool, delay: TimeInterval, along: Double, said: Set<String> }
    private var past: [Step]?
    var canUndo: Bool { !finished && past?.isEmpty == false }

    var leg: Leg { trip.legs[index] }
    var next: Leg? { index + 1 < trip.legs.count ? trip.legs[index + 1] : nil }

    init(trip: Trip, now: Date) {
        self.trip = trip
        legStarted = now
        measureStops()
    }

    // MARK: Running

    mutating func begin(now: Date) -> [Cue] {
        guard !finished else { return [] }
        return [enter(now: now, prefix: "")]
    }

    mutating func tick(now: Date, fix: Fix?) -> (cues: [Cue], need: Need?) {
        guard !finished else { return ([], nil) }
        let good = fix.flatMap { $0.accuracy <= 65 && now.timeIntervalSince($0.time) < 15 ? $0 : nil }
        if good != nil { lastGood = now }
        let was = (index, boarded)
        // Only a tap can be a mistake, so there's nothing to undo once the trip has moved on by itself.
        defer { if was != (index, boarded) { past = nil } }
        return leg.mode == .walk ? walk(now, good) : boarded ? ride(now, good) : wait(now, good)
    }

    /// The "I'm there", "I'm on it" and "I'm off" button, for when the app hasn't noticed by itself.
    mutating func skip(now: Date) -> [Cue] {
        guard !finished else { return [] }
        past = (past ?? []) + [Step(index: index, boarded: boarded, delay: delay, along: along, said: said)]
        if leg.mode != .walk && !boarded { return [getOn(now)] }
        return advance(now, prefix: "")
    }

    /// Takes back the last tap on the button.
    mutating func undo(now: Date) -> [Cue] {
        guard canUndo, let p = past?.popLast() else { return [] }
        index = p.index; boarded = p.boarded; delay = p.delay; along = p.along; said = p.said
        strayed = 0; overshot = 0; sure = nil; legStarted = now
        // Without GPS the timetable would move you straight on again. This gives it a moment.
        lastGood = now
        measureStops()
        return [Cue(text: "OK, back a step. \(status(now: now).title).")]
    }

    mutating func replaceWalk(path: Path, moves: [Move], duration: TimeInterval?, now: Date) {
        guard !finished, leg.mode == .walk, path.points.count > 1 else { return }
        trip.legs[index].path = path
        trip.legs[index].moves = moves
        if let duration { trip.legs[index].from.time = now; trip.legs[index].to.time = now.addingTimeInterval(duration) }
        along = 0; strayed = 0
        said = said.filter { !$0.hasPrefix("move") && $0 != "strayed" }
    }

    /// The ride you're waiting for or walking to.
    var ahead: Int? {
        let i = leg.mode == .walk ? index + 1 : index
        return !finished && !boarded && i < trip.legs.count && trip.legs[i].mode != .walk ? i : nil
    }

    /// Time left on this walk, from where you are, or from the clock when that isn't known.
    func walkLeft(_ now: Date) -> TimeInterval {
        if blind(now) { return max(0, legStarted.addingTimeInterval(leg.duration).timeIntervalSince(now)) }
        return leg.path.length > 0 ? max(0, leg.path.length - along) / leg.path.length * leg.duration : 0
    }

    /// Seconds between reaching the stop and your ride leaving. Negative means you'd miss it.
    func spare(_ now: Date) -> TimeInterval? {
        guard leg.mode == .walk, let i = ahead else { return nil }
        return trip.legs[i].start.timeIntervalSince(now) - walkLeft(now)
    }

    /// The next train that won't wait, if the ride before it now gets in too late for it.
    var missing: Leg? {
        let first = leg.mode == .walk || !boarded ? (ahead ?? index) : index
        guard !finished, first + 1 < trip.legs.count, let j = trip.legs.indices.dropFirst(first + 1).first(where: { trip.legs[$0].mode == .train && !trip.legs[$0].staysOn }) else { return nil }
        return trip.legs[j - 1].end.addingTimeInterval(boarded ? delay : 0).timeIntervalSince(trip.legs[j].start) > 60 ? trip.legs[j] : nil
    }

    /// Swaps the timetable for live times. The first one you can reach becomes yours, and what follows moves with it, up to a train that won't wait.
    mutating func retime(_ live: [Date], now: Date) {
        guard let i = ahead, !trip.legs[i].staysOn else { return }
        let ready = leg.mode == .walk ? now.addingTimeInterval(walkLeft(now)) : now.addingTimeInterval(-20)
        guard let go = live.first(where: { $0 >= ready }) else { return }
        let by = go.timeIntervalSince(trip.legs[i].start)
        guard abs(by) > 20 else { return }
        for j in i..<trip.legs.count {
            if j > i, trip.legs[j].mode == .train { break }
            trip.legs[j].from.time += by; trip.legs[j].to.time += by
            for k in trip.legs[j].between.indices { trip.legs[j].between[k].time += by }
        }
    }

    private func blind(_ now: Date, after s: TimeInterval = 25) -> Bool {
        now.timeIntervalSince(lastGood ?? legStarted) > s
    }

    private mutating func once(_ key: String) -> Bool { said.insert(key).inserted }

    // MARK: Walking

    private mutating func walk(_ now: Date, _ fix: Fix?) -> ([Cue], Need?) {
        guard let fix else {
            // Underground between platforms. Move on when the walk should be over, so the next train still gets announced.
            if blind(now), index > 0 || now.timeIntervalSince(legStarted) > 120, next != nil,
               now.timeIntervalSince(legStarted) >= max(leg.duration, 45) { return (advance(now, prefix: ""), nil) }
            return ([], nil)
        }
        let start = leg.from.coord.distance(to: fix.coord)
        if index > 0, fix.speed > 7, start > 400 {
            overshot += 1
            if overshot >= 3, once("overshot") {
                return ([Cue(text: "Looks like you're still moving. You may have gone past \(Say.place(leg.from.name)). Get off at the next stop, I'm finding a new way.", urgent: true)], .newTrip)
            }
            return ([], nil)
        }
        overshot = 0
        let spot = leg.path.locate(fix.coord, from: max(0, along - 30), to: along + 250)
        let away = leg.path.locate(fix.coord).away
        if away > 40 + fix.accuracy {
            // Too fast for walking means you're still on the bus, which is handled above.
            if fix.speed < 4 { strayed += 1 }
            if strayed >= 4, once("strayed") { return ([Cue(text: "You're off the route. Finding a new way.")], .newWalk) }
        } else {
            strayed = 0
            along = max(along, spot.along)
        }
        if leg.to.coord.distance(to: fix.coord) < max(25, min(fix.accuracy, 45)) || (away < 25 && leg.path.length - along < 15) {
            return (advance(now, prefix: ""), nil)
        }
        // The Tube and buses come round again, but this one won't.
        if let late = spare(now), late < -60, let ride = next, ride.mode == .train, now.timeIntervalSince(legStarted) > 90, once("tight") {
            return ([Cue(text: "You're about \(Say.minutes(-late)) behind for the \(Say.service(ride)) at \(Say.clock(ride.start)). Speed up, or tap New route.")], nil)
        }
        // A turn right after another is said along with it, so there's time to take it in.
        var due: [(offset: Int, element: Move)] = []
        for m in leg.moves.enumerated() where m.element.along - along > -15 && !said.contains("move\(m.offset)") {
            if m.element.along - along < 25 || due.last.map({ m.element.along - $0.element.along < 15 }) == true { due.append(m) }
        }
        if !due.isEmpty {
            for (n, _) in due { said.insert("move\(n)") }
            return ([Cue(text: due.enumerated().map { $0 == 0 ? $1.element.text : "Then \($1.element.text.lowercasedFirst)" }.joined(separator: ". ") + ".")], nil)
        }
        return ([], nil)
    }

    // MARK: Waiting at the stop

    private mutating func wait(_ now: Date, _ fix: Fix?) -> ([Cue], Need?) {
        let left = leg.start.timeIntervalSince(now)
        if let fix {
            let spot = leg.path.locate(fix.coord)
            let gone = leg.from.coord.distance(to: fix.coord)
            if spot.away < 120, spot.along > 150, gone > 150, fix.speed > 2.6 {
                along = spot.along
                return ([getOn(now)], nil)
            }
            if left < -240, gone < 150, once("late") {
                return ([Cue(text: "The \(Say.service(leg)) should have gone by now. It's either late or you missed it. If you missed it, tap New route.")], nil)
            }
        } else if blind(now), left < -20 {
            let cue = getOn(now)
            said.insert("guessed"); sure = 0
            return ([cue], nil)
        }
        if left < 125, left > 30, now.timeIntervalSince(legStarted) > 60, once("soon") {
            let where_ = leg.platform.map { ", \($0)" } ?? ""
            return ([Cue(text: "Your \(leg.mode.noun) is due in \(Say.minutes(left))\(where_).")], nil)
        }
        return ([], nil)
    }

    private mutating func getOn(_ now: Date) -> Cue {
        boarded = true
        delay = now.timeIntervalSince(leg.start) - scheduled(at: along)
        // A timetabled train never leaves early. Anything else can be an earlier one than planned.
        if leg.mode == .train { delay = max(delay, -60) }
        said.insert("on")
        return Cue(text: "You're on the \(Say.service(leg)). Stay on for \(Say.stops(leg.stopCount)), about \(Say.minutes(arrival.timeIntervalSince(now))). Get off at \(Say.place(leg.to.name)).")
    }

    // MARK: Riding

    /// When you should reach your stop, allowing for the delay so far.
    var arrival: Date { leg.end.addingTimeInterval(delay) }

    private mutating func ride(_ now: Date, _ fix: Fix?) -> ([Cue], Need?) {
        var cues: [Cue] = []
        if let fix {
            // Boarding was only a guess, and here you are still at the stop.
            if said.contains("guessed"), leg.from.coord.distance(to: fix.coord) < 100, fix.speed < 2.6 {
                boarded = false; along = 0; delay = 0; sure = nil
                // Just the once, or a train waiting at the platform would go back and forth.
                said = ["soon", "late"]
                return ([Cue(text: "GPS is back, and you're still at \(Say.place(leg.from.name)). Look out for the \(Say.service(leg)).")], nil)
            }
            // The timetable may have run ahead of a late bus, so go back to where GPS last had you.
            if let s = sure {
                let real = leg.path.locate(fix.coord, from: max(0, s - 200))
                if real.away < 250 {
                    if real.along < along - 200 { said.remove("next"); said.remove("two") }
                    along = real.along; sure = nil
                }
            }
            said.remove("guessed")
            let spot = leg.path.locate(fix.coord, from: max(0, along - 200), to: along + 6000)
            if spot.away < 250 {
                along = max(along, spot.along)
                delay = now.timeIntervalSince(leg.start) - scheduled(at: along)
            }
            let gap = leg.to.coord.distance(to: fix.coord)
            let near = leg.mode.onRails ? 200.0 : 60.0
            if gap < near, fix.speed < 2.5 { return (advance(now, prefix: "Get off here. "), nil) }
            if leg.path.length - along < 20 { return (advance(now, prefix: "Get off here. "), nil) }
        } else {
            if blind(now), once("blind"), leg.mode != .tube {
                cues.append(Cue(text: "I've lost GPS, so I'm going by the timetable for now."))
            }
            if blind(now) {
                sure = sure ?? along
                along = max(along, position(at: now.addingTimeInterval(-delay)))
                if now >= arrival { return (advance(now, prefix: "This should be \(Say.place(leg.to.name)). Check the sign, then get off. "), nil) }
            }
        }
        let left = stopsLeft, eta = arrival.timeIntervalSince(now), name = Say.place(leg.to.name)
        if left == 1, eta < 180, once("next") {
            said.insert("two")
            let bell = leg.mode == .bus ? "Press the bell and get ready." : "Get ready to get off."
            cues.append(Cue(text: "Your stop is next, \(name). \(bell)", urgent: true))
        } else if left == 2, leg.stopCount > 3, eta < 420, once("two") {
            cues.append(Cue(text: "2 stops to go. You're getting off at \(name)."))
        }
        return (cues, nil)
    }

    var stopsLeft: Int { max(1, stopMarks.filter { $0 > along + 30 }.count) }

    /// Seconds into the ride that the timetable puts you at this point on the line.
    private func scheduled(at d: Double) -> TimeInterval { convert(d, from: \.mark, to: \.time) }
    private func position(at t: Date) -> Double { convert(t.timeIntervalSince(leg.start), from: \.time, to: \.mark) }

    private struct Knot { var mark: Double; var time: Double }
    private var knots: [Knot] {
        let times = (leg.between + [leg.to]).map { $0.time.timeIntervalSince(leg.start) }
        return [Knot(mark: 0, time: 0)] + zip(stopMarks, times).map { Knot(mark: $0, time: $1) }
    }
    private func convert(_ v: Double, from a: KeyPath<Knot, Double>, to b: KeyPath<Knot, Double>) -> Double {
        let k = knots
        guard let i = k.firstIndex(where: { $0[keyPath: a] > v }) else { return k.last![keyPath: b] }
        guard i > 0 else { return k[0][keyPath: b] }
        let span = k[i][keyPath: a] - k[i - 1][keyPath: a]
        return k[i - 1][keyPath: b] + (v - k[i - 1][keyPath: a]) / span * (k[i][keyPath: b] - k[i - 1][keyPath: b])
    }

    private mutating func measureStops() {
        stopMarks = []
        guard leg.mode != .walk else { return }
        var last = 0.0
        for s in leg.between { last = max(last, leg.path.locate(s.coord, from: last).along); stopMarks.append(last) }
        stopMarks.append(leg.path.length)
    }

    // MARK: Moving between legs

    private mutating func advance(_ now: Date, prefix: String) -> [Cue] {
        guard index + 1 < trip.legs.count else {
            finished = true
            return [Cue(text: prefix + "You've arrived.", urgent: true)]
        }
        index += 1
        along = 0; delay = 0; strayed = 0; overshot = 0; sure = nil
        said = []; boarded = false; legStarted = now
        measureStops()
        return [enter(now: now, prefix: prefix)]
    }

    private mutating func enter(now: Date, prefix: String) -> Cue {
        if leg.mode == .walk {
            let goal = next == nil ? "your destination" : Say.place(leg.to.name)
            if leg.path.length < 40 { return Cue(text: prefix + "\(goal.capitalizedFirst) is right here.", urgent: !prefix.isEmpty) }
            var s = "Walk \(Say.minutes(leg.duration)) to \(goal)."
            if changingInside, let next { s += " Follow the signs for \(sign(next))." }
            if let m = leg.moves.first {
                if m.along < 40 { said.insert("move0"); s += " \(m.text)." }
                else { s += " Go \(Say.metres(m.along)), then \(m.text.lowercasedFirst)." }
            }
            return Cue(text: prefix + s, urgent: !prefix.isEmpty)
        }
        if leg.staysOn {
            boarded = true
            return Cue(text: "Stay on. This becomes the \(Say.service(leg)). Get off at \(Say.place(leg.to.name)).", urgent: true)
        }
        let left = leg.start.timeIntervalSince(now)
        if left < 125 { said.insert("soon") }
        if left < -60 { said.insert("late") }
        let when = left > 45 ? "It's at \(Say.clock(leg.start)), in \(Say.minutes(left))." : left > -60 ? "It's due now." : "It was due at \(Say.clock(leg.start)), so look out for it."
        return Cue(text: prefix + "\(Say.board(leg)). \(when) Ride \(Say.stops(leg.stopCount)).", urgent: !prefix.isEmpty)
    }

    /// Changing trains inside a station, where the signs beat any left or right I could give.
    private var changingInside: Bool {
        index > 0 && leg.mode == .walk && leg.moves.isEmpty && trip.legs[index - 1].mode.onRails && next?.mode.onRails == true
    }

    private func sign(_ leg: Leg) -> String {
        if let p = leg.platform { return leg.from.platform == nil ? "the \(p)" : p }
        return leg.mode == .tube ? "the \(Say.service(leg))" : "the trains"
    }

    // MARK: What to show

    func status(now: Date) -> Status {
        let last = trip.legs.last!
        let slip = leg.mode == .walk ? (next == nil ? now.addingTimeInterval(walkLeft(now)).timeIntervalSince(leg.end) : max(0, -(spare(now) ?? 0))) : boarded ? delay : max(0, now.timeIntervalSince(leg.start))
        // A late bus only makes you late if it eats the slack before the next one, which can't be known, so show the honest worst case.
        // An early one only gets you there early if there's nothing left to wait for.
        let free = trip.legs[(index + 1)...].allSatisfy { $0.mode == .walk }
        let arrive = last.end.addingTimeInterval(free ? slip : max(0, slip))
        let guess = blind(now) && leg.mode != .walk && boarded
        if finished {
            return Status(phase: .done, title: "You've arrived", detail: "", symbol: "checkmark", short: "Here", stopsLeft: nil, until: now, arrival: now, progress: 1, guessing: false)
        }
        if leg.mode == .walk {
            let m = leg.moves.first { $0.along > along - 5 }
            let remaining = max(0, leg.path.length - along)
            let goal = next == nil ? "your destination" : Say.place(leg.to.name)
            let gap = m.map { max(0, $0.along - along) } ?? remaining
            return Status(phase: .walking, title: m?.text ?? "Walk to \(goal)", detail: m == nil ? Say.metres(remaining) : "In \(Say.metres(gap)), towards \(goal)",
                          symbol: m?.symbol ?? "figure.walk", short: "\(Int((gap / 10).rounded()) * 10) m", stopsLeft: nil,
                          until: now.addingTimeInterval(walkLeft(now)), arrival: arrive, progress: leg.path.length > 0 ? along / leg.path.length : 0, guessing: false)
        }
        if !boarded {
            let plat = leg.platform?.capitalizedFirst
            let short = leg.from.platform.map { leg.mode == .bus ? "Stand \($0)" : "Platform \($0)" }
            return Status(phase: .waiting, title: Say.service(leg).capitalizedFirst + (leg.headsign.isEmpty ? "" : " to \(Say.place(leg.headsign))"),
                          detail: [plat, Say.place(leg.from.name)].compactMap { $0 }.joined(separator: ", "),
                          symbol: leg.mode.symbol, short: short ?? leg.line, stopsLeft: leg.stopCount, until: leg.start, arrival: arrive, progress: 0, guessing: false)
        }
        return Status(phase: .riding, title: stopsLeft == 1 ? "Next stop, \(Say.place(leg.to.name))" : "Get off at \(Say.place(leg.to.name))",
                      detail: stopsLeft == 1 ? "This one's yours" : "\(Say.stops(stopsLeft)) to go",
                      symbol: leg.mode.symbol, short: Say.stops(stopsLeft), stopsLeft: stopsLeft, until: arrival, arrival: arrive,
                      progress: leg.path.length > 0 ? min(1, along / leg.path.length) : 0, guessing: guess)
    }

    /// Alerts to hand to iOS in advance, in case it pauses the app deep underground. Each is cleared once spoken.
    func backups(now: Date) -> [(id: String, at: Date, text: String)] {
        guard !finished, boarded else { return [] }
        let name = Say.place(leg.to.name)
        let before = leg.between.last.map { $0.time.addingTimeInterval(delay) } ?? leg.start.addingTimeInterval(delay)
        let list = [("next", max(before, arrival.addingTimeInterval(-180)).addingTimeInterval(12), "Your stop is next, \(name)."),
                    ("off", arrival.addingTimeInterval(12), "This should be \(name). Check the sign, then get off.")]
        return list.filter { $0.1 > now.addingTimeInterval(2) && !said.contains($0.0) }.map { (id: $0.0, at: $0.1, text: $0.2) }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
