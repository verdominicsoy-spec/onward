import MapKit
import SwiftUI

@MainActor @Observable
final class Session {
    enum Slot { case home, work }
    enum Screen { case home, choices, guiding }

    var memory = Memory.load()
    let finder = Finder()

    var query = "" { didSet { finder.type(query, near: locator.last?.coordinate) } }
    /// Set while you're choosing an address for Home or Work.
    var filling: Slot?
    private(set) var destination: Place?
    private(set) var choices: [Choice] = []
    var chosen: Choice.ID?
    var leave: Date?
    var arriveBy = false
    /// The notes sheet is open. Kept here so moving on a step can't close it.
    var noting = false
    private(set) var searching = false
    private(set) var starting = false
    private(set) var problem: String?
    private(set) var savedAt: Date?
    /// Why there's hardly anything to ride, when there isn't.
    private(set) var quiet: String?
    private(set) var guide: Guide?
    private(set) var status: Status?
    private(set) var lastSaid = ""
    /// Looking for a new route.
    private(set) var fixing = false
    /// How that went, for a few seconds.
    private(set) var note: String?
    /// Live times for the ride you're heading to, and when they were asked for.
    private(set) var coming: [Date] = []
    @ObservationIgnored private var asked = Date.distantPast
    @ObservationIgnored private var askedFor: Leg?
    /// London lines with problems right now.
    private(set) var bad: [String: String] = [:]
    /// Where you've just got to, for a moment.
    private(set) var arrived: String?
    /// The keyboard is up for a search.
    var typing = false
    /// Bumped when the map should reframe.
    private(set) var frame = 0
    /// Where the card sits on screen, so the map can keep the route clear of it.
    var card = CGRect.zero

    @ObservationIgnored let locator = Locator()
    @ObservationIgnored private let speaker = Speaker()
    @ObservationIgnored private let lock = LockScreen()
    @ObservationIgnored private let maps = LegMaps()
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var search: Task<Void, Never>?
    @ObservationIgnored private var noted: Task<Void, Never>?
    @ObservationIgnored private var lastSaved = Date.distantPast
    @ObservationIgnored private let banner = Banner()
    @ObservationIgnored private var refresher: Task<Void, Never>?
    @ObservationIgnored private var planned = Date.distantPast

    var screen: Screen { guide != nil ? .guiding : destination != nil ? .choices : .home }
    var choice: Choice? { choices.first { $0.id == chosen } }
    var trip: Trip? { guide?.trip ?? choice?.trip }

    init() {
        locator.onFix = { [weak self] in self?.tick() }
        locator.onDenied = { [weak self] in self?.problem = "Horizon needs your location. Turn it on in Settings, Apps, Horizon." }
        Notes.shared.doing = { [weak self] in
            let what = self?.status?.title ?? (self?.screen == .choices ? "choosing a route" : "start screen")
            return "\(what), \(Look.museum ? "Museum" : "Classic"), \(News.version)"
        }
        locator.start()
        UNUserNotificationCenter.current().delegate = banner
        NotificationCenter.default.addObserver(forName: .nextStep, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.skip() }
        }
        NotificationCenter.default.addObserver(forName: .mapZoom, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let g = self.guide else { return }
                self.memory.wholeMap = self.memory.wholeMap != true
                self.memory.save()
                self.settle(g, cues: [], moved: false)
            }
        }
        // Pick up where you left off if iOS closed the app mid trip.
        if let a = memory.active, a.guide.trip.end.timeIntervalSinceNow > -3600 {
            destination = a.to
            run(a.guide, to: a.to, greet: false)
        } else { memory.active = nil }
    }

    func active(_ on: Bool) {
        refresher?.cancel()
        if on {
            locator.start()
            if let g = guide { locator.navigate(true); tick(); maps.draw(g.trip, from: g.index) } else { openReminder() }
            refresher = Task { while !Task.isCancelled { refresh(); try? await Task.sleep(for: .seconds(15)) } }
        } else if guide == nil { locator.rest() }
    }

    // MARK: Choosing where

    func pick(_ c: MKLocalSearchCompletion) {
        Task {
            guard let p = await finder.place(c) else { problem = "Couldn't look that up. Check your signal and try again."; return }
            pick(p)
        }
    }

    func pick(_ p: Place) {
        query = ""
        if let slot = filling {
            if slot == .home { memory.home = p } else { memory.work = p }
            filling = nil
            memory.save()
            return
        }
        memory.recents = [p] + memory.recents.filter { $0.id != p.id }.prefix(5)
        memory.save()
        leave = nil; arriveBy = false
        destination = p
        plan()
    }

    var saved: [Place] { memory.saved ?? [] }
    var recents: [Place] { memory.recents.filter { r in !saved.contains { $0.id == r.id } } }
    func save(_ p: Place) { memory.saved = saved.filter { $0.id != p.id } + [p]; memory.save() }
    func forget(_ p: Place) {
        memory.saved = saved.filter { $0.id != p.id }
        memory.recents.removeAll { $0.id == p.id }
        memory.save()
    }

    func goTo(_ p: Place?, orAsk slot: Slot) {
        guard guide == nil else { return }
        if let p { pick(p) } else { back(); filling = slot }
    }

    func back() {
        search?.cancel()
        destination = nil; choices = []; chosen = nil; problem = nil; savedAt = nil; searching = false; filling = nil
        frame += 1
    }

    // MARK: Planning

    private var service: Transitous {
        let who = memory.contact.trimmingCharacters(in: .whitespaces)
        return Transitous(userAgent: "Horizon/\(News.version)" + (who.isEmpty ? "" : " (\(who))"))
    }

    /// Drops trips that have left. Every two minutes at most, because Transitous is run by volunteers.
    private func refresh() {
        guard screen == .choices, !searching, !starting, !arriveBy, planned.timeIntervalSinceNow < -120,
              choices.contains(where: { $0.trip.start.timeIntervalSinceNow < -30 }) else { return }
        plan(quietly: true)
    }

    /// `quietly` keeps what's on screen, and what you picked, until something newer arrives.
    func plan(quietly: Bool = false) {
        guard let to = destination else { return }
        search?.cancel()
        planned = .now
        if !quietly { memory.save(); searching = true; problem = nil; savedAt = nil; quiet = nil }
        search = Task {
            // The first fix can take a moment after opening.
            for _ in 0..<20 where locator.fix == nil { try? await Task.sleep(for: .milliseconds(500)) }
            guard !Task.isCancelled else { return }
            guard let here = locator.fix?.coord else { if quietly { return }; problem = "Can't find where you are yet. Try again outside."; searching = false; return }
            do {
                async let foot = walkTrip(from: here, to: to.coord)
                let rides = try await ways(from: here, to: to.coord, at: arriveBy ? leave ?? .now : max(leave ?? .now, .now), arriveBy: arriveBy)
                let trips = Ranking.sensible(rides, foot: await foot, limit: walkLimit, arriveBy: arriveBy)
                guard !Task.isCancelled else { return }
                if quietly && trips.isEmpty { return }
                show(quietly: quietly, Ranking.rank(trips, leaving: arriveBy ? trips.map(\.start).max() ?? .now : leave ?? .now))
                quiet = memory.mix.ridesAnything && !arriveBy ? Ranking.quiet(trips, leaving: max(leave ?? .now, .now)) : nil
                if trips.isEmpty { problem = quiet ?? "No way there with that mix. Turn something else on or allow a longer walk." }
                else { savedAt = nil; memory.lastSearch = .init(to: to, trips: trips, made: .now); memory.save() }
            } catch {
                guard !Task.isCancelled, !quietly else { return }
                if let old = memory.lastSearch, old.to.id == to.id, case let left = old.trips.filter({ $0.start > .now }), !left.isEmpty {
                    show(Ranking.rank(left, leaving: .now)); savedAt = old.made
                } else {
                    show([])
                    problem = error as? TransitError == .busy ? "The route service is busy. Try again in a minute." : "No signal. Planning a new trip needs mobile data."
                }
            }
            searching = false
            await addPlatforms()
        }
    }

    /// The routes are already on screen, so these just appear as they're found.
    private func addPlatforms() async {
        bad = await Platforms.shared.trouble()
        for c in choices {
            let t = await Platforms.shared.fill(c.trip)
            guard !Task.isCancelled else { return }
            if t != c.trip, let i = choices.firstIndex(where: { $0.id == t.id }) { choices[i].trip = t }
        }
        // Kept for when there's no signal, too.
        if savedAt == nil, let to = destination, memory.lastSearch?.to.id == to.id, !choices.isEmpty { memory.lastSearch?.trips = choices.map(\.trip); memory.save() }
    }

    /// Every way there by transit. From inside a station it looks again from the street outside.
    private func ways(from: Coord, to: Coord, at: Date = .now, arriveBy: Bool = false) async throws -> [Trip] {
        let found = try await service.plan(from: from, to: to, at: at, arriveBy: arriveBy, mix: memory.mix)
        let stuck = Transitous.stuck(found, from: from, to: to, at: arriveBy ? .distantFuture : at)
        guard memory.mix.ridesAnything, stuck.from || stuck.to else { return found }
        async let out = stuck.from ? Walker.street(from: from, towards: to) : nil
        async let off = stuck.to ? Walker.street(from: to, towards: from) : nil
        let (a, b) = await (out, off)
        guard a != nil || b != nil, let more = try? await service.plan(from: a ?? from, to: b ?? to, at: at, arriveBy: arriveBy, mix: memory.mix) else { return found }
        // The way out takes time too, so leave out any you'd have to have left for already.
        return found + more.map { $0.stretched(from: a == nil ? nil : from, to: b == nil ? nil : to) }.filter { arriveBy || $0.start >= at.addingTimeInterval(-20) }
    }

    private var walkLimit: TimeInterval { Double(memory.mix.maxWalk) * 60 * 1.5 }

    /// Walking all the way, when that's sane.
    private func walkTrip(from: Coord, to: Coord) async -> Trip? {
        guard from.distance(to: to) < 8000, let w = await Walker.fetch(from: from, to: to) else { return nil }
        let start = arriveBy ? (leave ?? .now).addingTimeInterval(-w.duration) : leave ?? .now
        return .onFoot(from: from, to: to, path: w.path, moves: w.moves, duration: w.duration, start: start)
    }

    private func show(quietly: Bool = false, _ c: [Choice]) {
        // Walks shift by a few seconds between searches, so match your pick by what it rides.
        let mine = quietly ? choice?.trip : nil
        choices = c
        chosen = (c.first { $0.id == mine?.id } ?? c.first { !$0.trip.rides.isEmpty && $0.trip.rides.map(\.start) == mine?.rides.map(\.start) } ?? c.first)?.id
        if !quietly { frame += 1 }
    }

    // MARK: Time to leave

    /// The alert set for this destination, if it hasn't gone off.
    var reminder: Date? { memory.reminder.flatMap { $0.to.id == destination?.id && $0.at > .now ? $0.at : nil } }

    func toggleReminder() {
        if reminder != nil { clearReminder(); return }
        guard let trip = choice?.trip, let to = destination else { return }
        let early = trip.start.addingTimeInterval(-300), at = early > .now ? early : trip.start
        let first = trip.rides.first.map { " to catch the \(Say.service($0)) at \(Say.clock($0.start))" } ?? ""
        problem = nil
        Task {
            if await lock.remind(at: at, text: "Leave by \(Say.clock(trip.start)) for \(to.name)\(first).") {
                memory.reminder = .init(to: to, at: at); memory.save()
            } else { problem = "Alerts are off. Turn them on in Settings, Apps, Horizon, Notifications." }
        }
    }

    private func clearReminder() {
        guard memory.reminder != nil else { return }
        memory.reminder = nil; memory.save()
        Task { _ = await lock.remind(at: nil) }
    }

    /// Opening the app after the alert takes you straight to that trip.
    private func openReminder() {
        guard let r = memory.reminder, r.at <= .now else { return }
        clearReminder()
        if destination == nil, r.at.timeIntervalSinceNow > -3600 { pick(r.to) }
    }

    // MARK: Going

    func go() {
        guard let trip = choice?.trip, let to = destination, !starting else { return }
        starting = true
        search?.cancel()
        clearReminder()
        Task {
            // Fetch every walk now, while there's signal. After this the trip runs entirely on the phone.
            let ready = await Platforms.shared.fill(Walker.improve(trip))
            starting = false
            run(Guide(trip: ready, now: .now), to: to, greet: true)
        }
    }

    private func run(_ g: Guide, to: Place, greet: Bool) {
        guide = g
        status = g.status(now: .now)
        locator.navigate(true)
        if greet, var g = guide { let cues = g.begin(now: .now); guide = g; say(cues) }
        frame += 1
        let s = status!
        maps.clear(); maps.draw(g.trip, from: g.index)
        Task { await lock.start(s, to: to.name) }
        clock?.cancel()
        clock = Task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); tick() } }
        keep(force: true)
    }

    private func tick() {
        guard var g = guide else { return }
        listen(g)
        let live = coming.filter { $0 > .now.addingTimeInterval(-20) }
        if !live.isEmpty { g.retime(live, now: .now) }
        let was = g.index, out = g.tick(now: .now, fix: locator.fix)
        settle(g, cues: out.cues, moved: g.index != was)
        if let n = out.need { fix(n) }
    }

    /// Asks for live times every half minute, while there's a ride ahead to ask about.
    private func listen(_ g: Guide) {
        let ride = g.ahead.map { g.trip.legs[$0] }
        if ride?.from.code != askedFor?.from.code || ride?.line != askedFor?.line { coming = []; asked = .distantPast; askedFor = ride }
        guard let ride, asked.timeIntervalSinceNow < -30 else { return }
        asked = .now
        Task {
            async let trouble = Platforms.shared.trouble()
            let times = ride.start.timeIntervalSinceNow < 2400 ? await Platforms.shared.coming(ride) : []
            bad = await trouble
            // Without signal the last answer still holds: those trains are on their way.
            if askedFor?.from.code == ride.from.code, askedFor?.line == ride.line, !times.isEmpty { coming = times }
        }
    }

    func skip() {
        guard var g = guide else { return }
        let was = g.index, cues = g.skip(now: .now)
        speaker.hush()
        settle(g, cues: cues, moved: g.index != was)
    }

    func undo() {
        guard var g = guide else { return }
        let was = g.index, cues = g.undo(now: .now)
        speaker.hush()
        settle(g, cues: cues, moved: g.index != was)
    }

    /// "Jubilee line: severe delays", for the rides still to come. Only true of right now, so not for trips later on.
    func trouble(_ legs: some Collection<Leg>) -> String? {
        guard let first = legs.first, first.start.timeIntervalSinceNow < 7200 else { return nil }
        var seen: [String] = []
        for t in legs.compactMap({ $0.trouble(in: bad) }) where !seen.contains(t) { seen.append(t) }
        return seen.isEmpty ? nil : seen.joined(separator: "\n")
    }

    /// What Share sends. Plain text, so it works with anyone.
    var shareText: String? {
        guard let status, let destination else { return nil }
        return "I'm on my way to \(destination.name). I should be there around \(Say.clock(status.arrival))."
    }

    private func settle(_ g: Guide, cues: [Cue], moved: Bool) {
        guide = g
        let s = g.status(now: .now)
        if s != status { status = s }
        say(cues)
        var shown = s
        if !g.finished { shown.map = maps.spot(g.index, s.progress, whole: memory.wholeMap == true) }
        lock.update(shown, urgent: UIApplication.shared.applicationState == .active ? nil : cues.first { $0.urgent }?.text)
        lock.plan(g.backups(now: .now))
        if moved { frame += 1 }
        if g.finished { finish(s) } else { keep(force: moved) }
    }

    private func say(_ cues: [Cue]) {
        for c in cues {
            lastSaid = c.text
            if !memory.muted { speaker.say(c.text, as: memory.voice) }
        }
        if cues.contains(where: \.urgent) { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    }

    func repeatLast() { speaker.hush(); speaker.say(lastSaid, as: memory.voice) }
    func pickVoice(_ id: String) { memory.voice = id; memory.save(); speaker.hush(); speaker.say("In 200 metres, turn left. Then take the train, and I'll tell you when to get off.", as: id) }
    func toggleMute() { memory.muted.toggle(); if memory.muted { speaker.hush() }; memory.save() }

    private func keep(force: Bool) {
        guard force || lastSaved.timeIntervalSinceNow < -20, let guide, let destination else { return }
        lastSaved = .now
        memory.active = .init(guide: guide, to: destination)
        memory.save()
    }

    private func finish(_ s: Status?) {
        clock?.cancel(); clock = nil
        noted?.cancel(); note = nil
        locator.navigate(false)
        lock.end(s)
        maps.clear()
        memory.active = nil
        guide = nil; status = nil; coming = []; askedFor = nil
        let there = destination?.name
        back()
        if s != nil, let there { 
            arrived = there
            Task { try? await Task.sleep(for: .seconds(12)); if arrived == there { arrived = nil } }
        }
        memory.save()
    }

    func stop() { speaker.hush(); finish(nil) }

    // MARK: When it goes wrong

    func newRoute() {
        if locator.fix == nil { tell(Cue(text: "Can't find where you are yet. Try again in a moment.")) } else { fix(.newTrip) }
    }

    /// Says it and shows it, so it isn't lost when the voice is off.
    private func tell(_ c: Cue) {
        say([c])
        jot(c.text)
    }

    private func jot(_ text: String) {
        note = text
        noted?.cancel()
        noted = Task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { note = nil } }
    }

    private func fix(_ need: Need) {
        guard !fixing, let here = locator.fix?.coord, let to = destination else { return }
        fixing = true
        Task {
            defer { fixing = false }
            switch need {
            case .newWalk:
                guard let goal = guide?.leg.to.coord else { return }
                let index = guide?.index
                var w = await Walker.fetch(from: here, to: goal)
                if let found = w { w = await Walker.named(found) }
                guard var g = guide, g.index == index else { return }
                if let w {
                    g.replaceWalk(path: w.path, moves: w.moves, duration: w.duration, now: .now)
                    guide = g; frame += 1; maps.forget(g.index); maps.draw(g.trip, from: g.index)
                    tell(Cue(text: w.moves.first.map { $0.along < 40 ? "New route. \($0.text)." : "New route. Go \(Say.metres($0.along)), then \($0.text.lowercasedFirst)." } ?? "New route. Keep going."))
                } else {
                    g.replaceWalk(path: Path([here, goal]), moves: [], duration: here.distance(to: goal) / 1.2, now: .now)
                    guide = g; frame += 1; maps.forget(g.index); maps.draw(g.trip, from: g.index)
                    tell(Cue(text: "No signal for a new route. \(Rescue.point(from: here, to: goal))"))
                }
            case .newTrip:
                if let rides = try? await ways(from: here, to: to.coord), case let trips = Ranking.sensible(rides, foot: await walkTrip(from: here, to: to.coord), limit: walkLimit), let best = Ranking.rank(trips, leaving: .now).first {
                    memory.lastSearch = .init(to: to, trips: trips, made: .now)
                    let ready = await Platforms.shared.fill(Walker.improve(best.trip))
                    var g = Guide(trip: ready, now: .now)
                    // Live times first, so the time it says is the time you see.
                    if let i = g.ahead { g.retime(await Platforms.shared.coming(ready.legs[i]), now: .now) }
                    guard guide != nil else { return }
                    tell(Cue(text: "New route. You'll get there at \(Say.clock(g.status(now: .now).arrival))."))
                    run(g, to: to, greet: true)
                } else if guide != nil, let t = Rescue.find(in: memory.lastSearch?.trips ?? [], near: here, after: .now) {
                    tell(Cue(text: "No signal, so here's the next one I saved."))
                    run(Guide(trip: t, now: .now), to: to, greet: true)
                } else if guide != nil {
                    tell(Cue(text: "Couldn't get a new route and nothing I saved fits. I'll need signal, so tap New route when you have some."))
                }
            }
        }
    }
}
