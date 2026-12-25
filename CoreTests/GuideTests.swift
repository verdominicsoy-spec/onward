import XCTest
@testable import Core

final class GuideTests: XCTestCase {
    func load(_ n: String) throws -> [Trip] {
        try Transitous.trips(from: Data(contentsOf: Bundle.module.url(forResource: "Fixtures/\(n)", withExtension: "json")!))
    }

    /// Replays a trip second by second. `blind` says when GPS is gone, `late` makes every ride run behind.
    func replay(_ trip: Trip, late: TimeInterval = 0, blind: (Leg) -> Bool = { _ in false }) -> (log: [(Date, String)], guide: Guide, needs: [Need]) {
        var now = trip.start, g = Guide(trip: trip, now: now), needs: [Need] = []
        var log = g.begin(now: now).map { (now, $0.text) }
        let firstRide = trip.legs.firstIndex { $0.mode != .walk } ?? 0
        for (n, leg) in trip.legs.enumerated() {
            let ride = leg.mode != .walk, shift = n >= firstRide ? late : 0
            let stops = [leg.from] + leg.between + [leg.to]
            var marks = [0.0]
            for s in leg.between { marks.append(max(marks.last!, leg.path.locate(s.coord, from: marks.last!).along)) }
            marks.append(leg.path.length)
            let end = max(leg.end.addingTimeInterval(shift + (ride ? 25 : 0)), now)
            while now < end && !g.finished {
                let t = now.addingTimeInterval(-shift)
                var d = 0.0, speed = 0.0
                if t > leg.start {
                    let i = stops.firstIndex { $0.time > t } ?? stops.count - 1
                    let a = stops[max(0, i - 1)].time, b = stops[i].time, span = max(1, b.timeIntervalSince(a))
                    let f = min(1, t.timeIntervalSince(a) / span)
                    d = marks[max(0, i - 1)] + f * (marks[i] - marks[max(0, i - 1)])
                    speed = f < 1 ? (marks[i] - marks[max(0, i - 1)]) / span : 0
                }
                let fix = blind(leg) ? nil : Fix(coord: leg.path.point(at: d), accuracy: 10, speed: speed, time: now)
                let r = g.tick(now: now, fix: fix)
                log += r.cues.map { (now, $0.text) }
                if let n = r.need { needs.append(n) }
                now += 1
            }
        }
        for _ in 0..<60 where !g.finished { _ = { log += g.tick(now: now, fix: blind(trip.legs.last!) ? nil : Fix(coord: trip.legs.last!.to.coord, accuracy: 10, speed: 0, time: now)).cues.map { (now, $0.text) } }(); now += 1 }
        return (log, g, needs)
    }

    func show(_ t: String, _ log: [(Date, String)]) { print("\n### \(t)"); for (d, s) in log { print(Say.clock(d), s) } }

    func testReadsRealReplies() throws {
        for f in ["manchester-sheffield", "london"] {
            let trips = try load(f)
            XCTAssertGreaterThan(trips.count, 3)
            for l in trips.flatMap(\.legs) { XCTAssertLessThan(l.path.points[0].distance(to: l.from.coord), 400, l.from.name) }
        }
    }

    func testEveryRealTripGetsYouThere() throws {
        for f in ["manchester-sheffield", "london"] {
            for (n, trip) in try load(f).enumerated() {
                for late in [0.0, 420] {
                    let r = replay(trip, late: late)
                    if n == 0 { show("\(f) late \(Int(late))s", r.log) }
                    XCTAssertTrue(r.guide.finished, "\(f) \(n) late \(late) stuck on leg \(r.guide.index)")
                    XCTAssertEqual(r.needs, [], "\(f) \(n)")
                    for ride in trip.rides {
                        let name = Say.place(ride.to.name)
                        XCTAssertTrue(r.log.contains { $0.1.contains("Your stop is next, \(name)") }, "\(f) \(n) late \(late) no warning for \(name)")
                    }
                }
            }
        }
    }

    func testWarningComesBeforeGettingOffEvenWhenLate() throws {
        let trip = try load("manchester-sheffield")[0]
        let r = replay(trip, late: 420), train = trip.rides.last!
        let warn = r.log.first { $0.1.contains("Your stop is next, Sheffield") }!.0
        let real = train.end.addingTimeInterval(420)
        XCTAssertGreaterThan(real.timeIntervalSince(warn), 60)
        XCTAssertLessThan(real.timeIntervalSince(warn), 240)
    }

    func testUndergroundWithNoSignal() throws {
        let trip = try load("london").first { $0.rides.contains { $0.mode == .tube } && $0.rides.count > 1 }!
        let r = replay(trip, blind: { $0.start >= trip.rides[0].start && $0 != trip.legs.last })
        show("tube with no GPS", r.log)
        XCTAssertTrue(r.guide.finished)
        XCTAssertTrue(r.log.contains { $0.1.contains("This should be") })
    }

    func testWanderingOffAsksForANewWalk() throws {
        let trip = try load("london")[0]
        var g = Guide(trip: trip, now: trip.start), needs: [Need] = []
        var c = trip.legs[0].from.coord
        for s in 0..<90 {
            c.lon += 0.000022; let now = trip.start.addingTimeInterval(Double(s))
            if let n = g.tick(now: now, fix: Fix(coord: c, accuracy: 8, speed: 1.4, time: now)).need { needs.append(n) }
        }
        XCTAssertEqual(needs, [.newWalk])
    }

    func testMissingYourStopAsksForANewTrip() throws {
        let trip = try load("manchester-sheffield")[0]
        var g = Guide(trip: trip, now: trip.start), now = trip.start
        while g.leg.mode == .walk { _ = g.skip(now: now) }
        _ = g.skip(now: now); _ = g.skip(now: now) // on the bus, then marked as off
        XCTAssertEqual(g.leg.mode, .walk)
        var c = g.leg.from.coord, needs: [Need] = []
        for _ in 0..<80 { c.lat += 0.00009; now += 1; if let n = g.tick(now: now, fix: Fix(coord: c, accuracy: 10, speed: 10, time: now)).need { needs.append(n) } }
        XCTAssertEqual(needs, [.newTrip])
    }

    func testSimpleBeatsAFiddlyTripThatSavesAMinute() throws {
        let trips = try load("manchester-sheffield")
        let c = Ranking.rank(trips, leaving: trips[0].start)
        XCTAssertEqual(c[0].badge, .simple)
        XCTAssertEqual(c[0].trip.changes, trips.map(\.changes).min())
    }

    func testNoSignalFallsBackToALaterSavedTrip() throws {
        let trips = try load("manchester-sheffield"), missed = trips[0].rides.last!
        let r = Rescue.find(in: trips, near: missed.from.coord, after: missed.start.addingTimeInterval(60))
        XCTAssertNotNil(r)
        XCTAssertGreaterThan(r!.rides[0].start, missed.start)
        XCTAssertEqual(r!.end, trips.first { $0.legs.last == r!.legs.last }!.end)
        XCTAssertNil(Rescue.find(in: trips, near: Coord(lat: 50, lon: 0), after: missed.start))
    }

    func testVagueTurnsGetAName() {
        func say(_ t: String, _ street: String?, _ sight: String?) -> String? { Vague(t)?.name(t, street: street, sight: sight) }
        XCTAssertEqual(say("Take a right onto the sidewalk", "Oxford Street", "Greggs"), "Take a right onto the sidewalk on Oxford Street")
        XCTAssertEqual(say("Take a left onto the path", "Hales Street", "Whittle Arch"), "Take a left onto the path by Whittle Arch")
        XCTAssertEqual(say("Take a right", "Hales Street", nil), "Take a right near Hales Street")
        XCTAssertEqual(say("At the roundabout, take a left", nil, nil), "At the roundabout, take a left")
        XCTAssertEqual(Vague("Take a right onto the path")?.name("Take a right onto the path", street: nil, sight: nil, on: Vague.street(in: "Take a slight left turn onto Albany Road")), "Take a right onto the path off Albany Road")
        XCTAssertNil(Vague.street(in: "Take a right onto the path"))
        XCTAssertEqual(Vague.street("Friars House", address: "Friars House, Manor House Drive"), "Manor House Drive")
        XCTAssertNil(Vague.street("Central Flats", address: nil))
        XCTAssertEqual(Vague.street("Oxford Street", address: "360 Oxford Street"), "Oxford Street")
        for named in ["Take a left onto Warwick Road", "Take a right onto Turn", "Walk down the stairs on the right", "Cross Eaton Road and continue straight", "Start on Praed Street"] { XCTAssertNil(Vague(named), named) }
        XCTAssertEqual(Vague.sight("Pool Meadow Bus Station (Stand C)"), "Pool Meadow Bus Station")
        XCTAssertNil(Vague.sight("Coventry Stop"))
    }

    func testTwoCloseTurnsAreBothSaid() {
        let a = Coord(lat: 53.4794, lon: -2.2453), b = Coord(lat: 53.4794, lon: -2.2407), p = Path([a, b])
        let t = Trip.onFoot(from: a, to: b, path: p, moves: [Move(along: 150, text: "Take a right", symbol: ""), Move(along: 162, text: "Take a left", symbol: "")], duration: 300, start: Date())
        let said = replay(t).log.map(\.1)
        XCTAssertEqual(said.dropFirst().first, "Take a right. Then take a left.", "\(said)")
        XCTAssertEqual(said.count, 3, "\(said)")
    }

    func testWalkingAllTheWay() {
        let a = Coord(lat: 53.4794, lon: -2.2453), corner = Coord(lat: 53.4794, lon: -2.2407), b = Coord(lat: 53.4763, lon: -2.2407)
        let p = Path([a, corner, b])
        let t = Trip.onFoot(from: a, to: b, path: p, moves: Turns.find(path: p, pieces: []), duration: 500, start: Date())
        let r = replay(t)
        XCTAssertTrue(r.guide.finished)
        XCTAssertTrue(r.log.contains { $0.1 == "Turn right." }, "\(r.log)")
        XCTAssertEqual(r.log.last?.1, "You've arrived.")
    }

    func testATripSurvivesTheAppClosing() throws {
        let trip = try load("london")[0]
        var g = Guide(trip: trip, now: trip.start); _ = g.skip(now: trip.start)
        let back = try JSONDecoder().decode(Guide.self, from: JSONEncoder().encode(g))
        XCTAssertEqual(back.index, 1); XCTAssertEqual(back.trip, trip)
    }

    /// Asks the real service. Run with LIVE=1 swift test --filter Live
    func testLiveSearches() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE"] == "1")
        let s = Transitous(userAgent: "Onward/test"), day = Date().addingTimeInterval(86400 * 12)
        let a = Coord(lat: 53.4794, lon: -2.2453), b = Coord(lat: 53.5769, lon: -2.4282)
        let any = try await s.plan(from: a, to: b, at: day)
        let bus = try await s.plan(from: a, to: b, at: day, mix: Mix(trains: false, buses: true, trams: false))
        let train = try await s.plan(from: a, to: b, at: day, mix: Mix(trains: true, buses: false, trams: false))
        let arrive = try await s.plan(from: a, to: b, at: day, arriveBy: true)
        for (n, t) in [("any", any), ("bus", bus), ("train", train), ("arrive", arrive)] {
            print("LIVE", n, t.count, t.first.map { "\(Say.minutes($0.duration)) " + $0.legs.map { $0.mode.rawValue + $0.line }.joined(separator: ">") } ?? "none")
            XCTAssertFalse(t.isEmpty, n)
        }
        XCTAssertTrue(bus.flatMap(\.rides).allSatisfy { $0.mode == .bus })
        XCTAssertTrue(train.flatMap(\.rides).allSatisfy { $0.mode.onRails })
        XCTAssertTrue(arrive.allSatisfy { $0.end <= day.addingTimeInterval(60) })
    }

    func testSpokenNames() {
        XCTAssertEqual(Say.place("Flat Street/FS3"), "Flat Street")
        XCTAssertEqual(Say.place("Paternoster Row/SS2"), "Paternoster Row")
        XCTAssertEqual(Say.place("Baker Street Underground Station"), "Baker Street")
        XCTAssertEqual(Say.minutes(3900), "1 hour 5 minutes")
    }

    func testClockIsTwelveHour() {
        let day = ISO8601DateFormatter().date(from: "2026-12-24T00:05:00Z")!
        XCTAssertEqual(Say.clock(day), "12:05 AM")
        XCTAssertEqual(Say.when(day, now: day.addingTimeInterval(-600)), "12:05 AM tomorrow")
        XCTAssertNil(Say.day(day.addingTimeInterval(23 * 3600), now: day))
        XCTAssertEqual(Say.clock(day.addingTimeInterval(12 * 3600)), "12:05 PM")
        XCTAssertEqual(Say.clock(day.addingTimeInterval(18.5 * 3600)), "6:35 PM")
    }

    func testUndoTakesBackMistakenTaps() throws {
        let trip = try load("manchester-sheffield")[0], now = trip.start
        var g = Guide(trip: trip, now: now)
        XCTAssertFalse(g.canUndo)
        while g.leg.mode == .walk { _ = g.skip(now: now) }
        let stop = g.index
        _ = g.skip(now: now); XCTAssertTrue(g.boarded)
        _ = g.skip(now: now); XCTAssertEqual(g.index, stop + 1)
        XCTAssertFalse(g.undo(now: now).isEmpty)
        XCTAssertEqual(g.index, stop); XCTAssertTrue(g.boarded)
        XCTAssertEqual(g.status(now: now).stopsLeft, g.leg.stopCount)
        _ = g.undo(now: now); XCTAssertFalse(g.boarded)
        while g.canUndo { _ = g.undo(now: now) }
        XCTAssertEqual(g.index, 0)
        XCTAssertTrue(g.undo(now: now).isEmpty)
    }

    func testUndoIsGoneOnceTheTripMovesOnByItself() throws {
        let trip = try load("manchester-sheffield")[0]
        var g = Guide(trip: trip, now: trip.start)
        while g.leg.mode == .walk { _ = g.skip(now: trip.start) }
        XCTAssertTrue(g.canUndo)
        // No GPS and past the departure, so it boards by the timetable.
        _ = g.tick(now: g.leg.start.addingTimeInterval(60), fix: nil)
        XCTAssertTrue(g.boarded); XCTAssertFalse(g.canUndo)
    }

    /// Trips saved by version 0.1 have no undo history. Failing to read one would wipe Home, Work and recents with it.
    func testReadsATripSavedByTheFirstVersion() throws {
        let trip = try load("london")[0]
        var g = Guide(trip: trip, now: trip.start); _ = g.skip(now: trip.start)
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(g)) as! [String: Any]
        XCTAssertNotNil(old.removeValue(forKey: "past"))
        let back = try JSONDecoder().decode(Guide.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(back.index, 1); XCTAssertFalse(back.canUndo)
    }

    func testBackupsAreInTheFuture() throws {
        let trip = try load("manchester-sheffield")[0]
        var g = Guide(trip: trip, now: trip.start)
        while g.leg.mode != .train { _ = g.skip(now: trip.start) }
        let t = g.leg.start; _ = g.skip(now: t)
        XCTAssertEqual(g.backups(now: t).map(\.id), ["next", "off"])
        XCTAssertTrue(g.backups(now: t).allSatisfy { $0.at > t })
    }

    func testRailsCurveThroughEveryPoint() {
        let stops = [Coord(lat: 51.50, lon: -0.10), Coord(lat: 51.51, lon: -0.09), Coord(lat: 51.51, lon: -0.07), Coord(lat: 51.49, lon: -0.06)]
        let line = Path(stops), curved = line.curved
        for s in stops { XCTAssertTrue(curved.points.contains(s)) }
        XCTAssertGreaterThan(curved.points.count, stops.count)
        XCTAssertLessThan(curved.length, line.length * 1.1, "It shouldn't loop or swing wide")
    }

    func testPiecesJoinUpAndCoverTheLine() {
        let line = Path([Coord(lat: 51.50, lon: -0.10), Coord(lat: 51.51, lon: -0.09), Coord(lat: 51.51, lon: -0.07), Coord(lat: 51.49, lon: -0.06)]).curved
        let pieces = line.pieces
        XCTAssertGreaterThan(pieces.count, 3)
        for (a, b) in zip(pieces, pieces.dropFirst()) { XCTAssertEqual(a.last, b.first) }
        XCTAssertEqual(pieces[0] + pieces.dropFirst().flatMap { $0.dropFirst() }, line.points)
    }

    func testPlatforms() throws {
        typealias A = Platforms.Arrival
        XCTAssertEqual(Platforms.station("gb-dft-bods-london_9400ZZLULNB1"), "940GZZLULNB")
        XCTAssertEqual(Platforms.station("gb-dft-bods-london_9400ZZLUHR41"), "940GZZLUHR4", "Terminal 4 keeps its own number")
        XCTAssertNil(Platforms.station("gb-national-rail_9100LNDNBDE4"))
        XCTAssertEqual(Platforms.read("Westbound Platform 26"), .init(platform: "26", heading: "westbound"))
        XCTAssertEqual(Platforms.read("B"), .init(platform: "B", heading: nil))
        let bridge = [A(platformName: "Southbound - Platform 2", direction: "inbound"), A(platformName: "Northbound - Platform 1", direction: "outbound")]
        XCTAssertEqual(Platforms.pick(bridge, "outbound"), .init(platform: "1", heading: "northbound"))
        XCTAssertNil(Platforms.pick(bridge, "sideways"))
        let euston = [A(platformName: "Southbound - Platform 2", direction: "inbound"), A(platformName: "Southbound - Platform 6", direction: "inbound")]
        XCTAssertEqual(Platforms.pick(euston, "inbound"), .init(platform: nil, heading: "southbound"), "Two platforms, so don't guess")

        var tube = try load("london").flatMap(\.legs).first { $0.mode == .tube }!
        XCTAssertNotNil(Platforms.station(tube.from.code))
        tube.from.platform = "1"; tube.from.heading = "northbound"
        XCTAssertTrue(Say.board(tube).hasSuffix("from platform 1, northbound"))
        tube.from.platform = nil
        XCTAssertTrue(Say.board(tube).hasSuffix("from the northbound platform"))
    }

    func testCoventry() throws {
        let trips = try load("coventry"), signs = trips.flatMap(\.rides).map(\.headsign)
        XCTAssertEqual(trips.count, 5)
        XCTAssertFalse(signs.contains { $0.count == 19 && $0 == "University Intercha" })
        XCTAssertEqual(Transitous.whole("Pool Meadow Bus Sta", "West Midlands Bus", ["Pool Meadow Bus Station", "Pool"]), "Pool Meadow Bus Station")
        XCTAssertEqual(Transitous.whole("Bishop Ullathorne S", "West Midlands Bus", []), "Bishop Ullathorne")
        XCTAssertEqual(Transitous.whole("Nineteen letters ok", "Stagecoach", []), "Nineteen letters ok")
        XCTAssertEqual(Say.service(trips[0].rides[0]), "West Midlands train")
        // On the platforms it only offers trains, so it has to look again from the street. From the cathedral it doesn't.
        let station = Coord(lat: 52.4007, lon: -1.5136), far = Coord(lat: 52.3793, lon: -1.5614), at = trips[0].start
        XCTAssertTrue(Transitous.stuck(Array(trips.prefix(2)), from: station, to: far, at: at).from)
        XCTAssertFalse(Transitous.stuck(Array(trips.prefix(2)), from: station, to: far, at: at).to)
        XCTAssertFalse(Transitous.stuck(Array(trips.suffix(3)), from: Coord(lat: 52.4084, lon: -1.5073), to: far, at: at).from)
        XCTAssertTrue(Transitous.stuck([], from: station, to: far, at: at).from)
        // Starting further back takes longer, and you're on the route from the first step.
        let trip = trips.last!, first = trip.legs[0], back = Coord(lat: first.path.points[0].lat + 0.0009, lon: first.path.points[0].lon)
        let longer = trip.stretched(from: back, to: nil)
        XCTAssertEqual(longer.start.timeIntervalSince(trip.start), -100, accuracy: 2)
        XCTAssertEqual(longer.legs[0].path.length - first.path.length, 100, accuracy: 2)
        XCTAssertEqual(longer.legs[0].end, first.end)
        XCTAssertEqual(longer.end, trip.end)
    }

    func testHidesPointlessTrips() throws {
        let t = Date(timeIntervalSince1970: 1_790_000_000)
        func walk(_ from: Double, _ to: Double) -> Trip { .onFoot(from: Coord(lat: 52, lon: -1), to: Coord(lat: 52.01, lon: -1), path: Path([Coord(lat: 52, lon: -1), Coord(lat: 52.01, lon: -1)]), moves: [], duration: to - from, start: t + from) }
        // Leaving first and arriving last loses. Leaving later and arriving later is a real choice.
        XCTAssertEqual(Ranking.rank([walk(0, 5000), walk(600, 1500), walk(1200, 2100)], leaving: t).map(\.trip.start), [t + 600, t + 1200])
    }

    func testLateBusWithNoGPSPutsYouBackAtTheStop() throws {
        let trip = try XCTUnwrap(load("coventry").first { $0.rides.contains { $0.mode == .bus } })
        let i = try XCTUnwrap(trip.legs.firstIndex { $0.mode == .bus }), bus = trip.legs[i]
        var now = bus.start.addingTimeInterval(-60), g = Guide(trip: trip, now: now)
        for _ in 0..<i * 2 where g.index < i { _ = g.skip(now: now) }
        XCTAssertFalse(g.boarded)
        // No GPS as it's due, so it guesses you got on.
        for _ in 0..<240 { now += 1; _ = g.tick(now: now, fix: nil) }
        XCTAssertTrue(g.boarded)
        // GPS comes back at the stop.
        func at(_ d: Double, _ speed: Double) -> Fix { Fix(coord: bus.path.point(at: d), accuracy: 10, speed: speed, time: now) }
        now += 1; let back = g.tick(now: now, fix: at(0, 0)).cues
        XCTAssertFalse(g.boarded); XCTAssertEqual(g.along, 0); XCTAssertTrue(back.first?.text.contains("still at") == true)
        // The bus turns up, then GPS drops until the timetable has you well past where you are.
        for d in stride(from: 0.0, through: 400, by: 8) { now += 1; _ = g.tick(now: now, fix: at(d, 8)) }
        XCTAssertTrue(g.boarded)
        for _ in 0..<150 { now += 1; _ = g.tick(now: now, fix: nil) }
        XCTAssertGreaterThan(g.along, 700)
        now += 1; _ = g.tick(now: now, fix: at(500, 8))
        XCTAssertEqual(g.along, 500, accuracy: 60)
    }

    func testAnEarlierBusMovesYourArrival() throws {
        let trip = try XCTUnwrap(load("coventry").first { $0.legs.count > 1 && $0.rides.last?.mode == .bus && $0.legs.last?.mode == .walk })
        let i = trip.legs.count - 2, bus = trip.legs[i]
        var now = bus.start.addingTimeInterval(-900), g = Guide(trip: trip, now: now)
        for _ in 0..<i * 2 where g.index < i { _ = g.skip(now: now) }
        for d in stride(from: 0.0, through: 400, by: 8) { now += 1; _ = g.tick(now: now, fix: Fix(coord: bus.path.point(at: d), accuracy: 10, speed: 8, time: now)) }
        XCTAssertTrue(g.boarded)
        XCTAssertLessThan(g.status(now: now).arrival, trip.end.addingTimeInterval(-600))
    }

    func testWalkingBeatsARideThatIsMostlyWalking() throws {
        let t = Date(timeIntervalSince1970: 1_790_000_000), a = Coord(lat: 52, lon: -1), b = Coord(lat: 52.01, lon: -1)
        func foot(_ m: Double) -> Trip { .onFoot(from: a, to: b, path: Path([a, b]), moves: [], duration: m * 60, start: t) }
        // 16 minutes' walk, 4 on a coach, 20 more on foot.
        var silly = foot(16), coach = silly.legs[0], rest = silly.legs[0]
        coach.mode = .bus; coach.from.time = t + 960; coach.to.time = t + 1200
        rest.from.time = t + 1200; rest.to.time = t + 2400
        silly.legs += [coach, rest]
        XCTAssertEqual(Ranking.sensible([silly], foot: foot(30), limit: 1350), [foot(30)])
        // A real ride stays, and a walk past your limit that it beats doesn't show.
        XCTAssertEqual(Ranking.sensible([silly], foot: foot(90), limit: 1350), [silly])
        XCTAssertEqual(Ranking.sensible([silly], foot: nil, limit: 1350), [silly])
    }

    func testSaysWhyThereIsNothingToRide() throws {
        let trips = try load("coventry"), first = try XCTUnwrap(trips.map(\.start).min())
        XCTAssertNil(Ranking.quiet(trips, leaving: first.addingTimeInterval(-600)))
        XCTAssertTrue(Ranking.quiet(trips, leaving: first.addingTimeInterval(-9000))?.hasPrefix("Nothing to ride until") == true)
        XCTAssertNil(Ranking.quiet([], leaving: first))
        let christmas = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-25T08:08:00Z"))
        func asks(_ at: Date) -> Bool { Transitous(userAgent: "").planURL(from: Coord(lat: 52.4, lon: -1.5), to: Coord(lat: 52.38, lon: -1.56), at: at, arriveBy: false, mix: Mix()).absoluteString.contains("BUS") }
        XCTAssertFalse(asks(christmas))
        XCTAssertTrue(asks(christmas.addingTimeInterval(86400)))
        XCTAssertTrue(Ranking.quiet([], leaving: christmas)?.contains("Christmas") == true)
        XCTAssertFalse(Ranking.quiet([], leaving: christmas.addingTimeInterval(86400))?.contains("Christmas") == true)
    }

    func testLiveTimes() throws {
        let t = Date(timeIntervalSince1970: 1_790_000_000)
        func due(_ id: String, _ s: Double, _ line: String = "northern") -> Platforms.Due { .init(lineId: line, vehicleId: id, expectedArrival: t + s) }
        let here = [due("1", 60), due("2", 120), due("000", 200), due("3", 300), due("4", 30, "victoria")], there = [due("1", 400), due("3", 700), due("2", 10), due("000", 500), due("4", 90, "victoria")]
        // Not the one going the other way, the unnamed one or another line's.
        XCTAssertEqual(Platforms.match(here, there, line: "northern", anywhere: false), [t + 60, t + 300])
        XCTAssertEqual(Platforms.match(here, [], line: "northern", anywhere: true).count, 4)
        XCTAssertEqual(Platforms.stop("gb-dft-bods-london_490000077H"), "490000077H")
        XCTAssertNil(Platforms.stop("gb_1800CSBS001"))

        let trip = try load("london").first { $0.legs[0].mode == .walk && $0.legs.count > 1 }!
        let now = trip.start
        var g = Guide(trip: trip, now: now)
        let ready = now + g.walkLeft(now), end = trip.legs[1].end
        g.retime([ready - 30, ready + 90], now: now)
        XCTAssertEqual(g.trip.legs[1].start, ready + 90)
        XCTAssertEqual(g.trip.legs[1].end.timeIntervalSince(end), g.trip.legs[1].start.timeIntervalSince(trip.legs[1].start), accuracy: 0.01)
        XCTAssertEqual(g.spare(now)!, 90, accuracy: 0.01)

        // Getting on a Tube before the planned one means getting off sooner too.
        let early = trip.legs[1].start - 540
        _ = g.skip(now: early)
        _ = g.skip(now: early)
        XCTAssertTrue(g.boarded)
        XCTAssertEqual(g.arrival.timeIntervalSince(early), trip.legs[1].duration, accuracy: 1)

        // A Tube an hour late can't make the train after it, but on time it can.
        for case let trip in try load("london") {
            guard let i = trip.legs.firstIndex(where: { $0.mode != .walk }), i < 2, trip.legs[i].mode != .train, trip.legs.dropFirst(i + 1).contains(where: { $0.mode == .train }) else { continue }
            var g = Guide(trip: trip, now: trip.start)
            XCTAssertNil(g.missing)
            g.retime([trip.legs[i].start + 3600], now: trip.start)
            XCTAssertNotNil(g.missing)
        }
    }

    /// Bad GPS, gaps, taps at random and the app being killed, over and over. Set HORIZON_TRIPS to a folder of saved replies to try more routes.
    func testNothingBreaksTheGuide() throws {
        struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; return (s ^ (s >> 29)) &* 0x9E3779B97F4A7C15 } }
        var trips = try load("manchester-sheffield") + load("london")
        if let dir = ProcessInfo.processInfo.environment["HORIZON_TRIPS"] {
            for f in try FileManager.default.contentsOfDirectory(atPath: dir) { trips += try Transitous.trips(from: Data(contentsOf: URL(fileURLWithPath: dir + "/" + f))) }
        }
        for (n, trip) in trips.enumerated() {
            for run in 0..<6 {
                var dice = Dice(s: UInt64(n * 100 + run + 1)), now = trip.start, g = Guide(trip: trip, now: now), gap = 0
                let taps = run >= 3, noise = [5.0, 25, 60][run % 3]
                _ = g.begin(now: now)
                let end = trip.end.addingTimeInterval(1800)
                while now < end, !g.finished {
                    let leg = trip.legs.last { $0.start <= now } ?? trip.legs[0]
                    let part = min(1, max(0, now.timeIntervalSince(leg.start) / max(1, leg.duration)))
                    let at = leg.path.point(at: leg.path.length * part)
                    if gap > 0 { gap -= 1 } else if Int.random(in: 0..<200, using: &dice) == 0 { gap = Int.random(in: 5...90, using: &dice) }
                    let off = { Double.random(in: -noise...noise, using: &dice) / 111_000 }
                    let fix = gap > 0 ? nil : Fix(coord: Coord(lat: at.lat + off(), lon: at.lon + off()), accuracy: noise, speed: part < 1 ? leg.path.length / max(1, leg.duration) : 0, time: now)
                    _ = g.tick(now: now, fix: fix)
                    if taps, Int.random(in: 0..<300, using: &dice) == 0 { _ = Bool.random(using: &dice) ? g.skip(now: now) : g.undo(now: now) }
                    if Int.random(in: 0..<400, using: &dice) == 0 { g = try JSONDecoder().decode(Guide.self, from: JSONEncoder().encode(g)) }
                    let s = g.status(now: now)
                    guard g.index < g.trip.legs.count, (0...1).contains(s.progress), s.arrival >= trip.start, !s.title.isEmpty else { return XCTFail("trip \(n) run \(run): \(s)") }
                    _ = g.backups(now: now)
                    now += 1
                }
                if !taps { XCTAssertTrue(g.finished, "trip \(n) run \(run) stuck on leg \(g.index) of \(trip.legs.count), \(g.leg.mode), noise \(noise)") }
            }
        }
    }
}
