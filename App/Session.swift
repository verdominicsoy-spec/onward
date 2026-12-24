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
    private(set) var searching = false
    private(set) var starting = false
    private(set) var problem: String?
    private(set) var savedAt: Date?
    private(set) var guide: Guide?
    private(set) var status: Status?
    private(set) var lastSaid = ""
    /// Bumped when the map should reframe.
    private(set) var frame = 0

    @ObservationIgnored private let locator = Locator()
    @ObservationIgnored private let speaker = Speaker()
    @ObservationIgnored private let lock = LockScreen()
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var search: Task<Void, Never>?
    @ObservationIgnored private var fixing = false
    @ObservationIgnored private var lastSaved = Date.distantPast

    var screen: Screen { guide != nil ? .guiding : destination != nil ? .choices : .home }
    var choice: Choice? { choices.first { $0.id == chosen } }
    var trip: Trip? { guide?.trip ?? choice?.trip }

    init() {
        locator.onFix = { [weak self] in self?.tick() }
        locator.onDenied = { [weak self] in self?.problem = "Onward needs your location. Turn it on in Settings, Apps, Onward." }
        locator.start()
        NotificationCenter.default.addObserver(forName: .nextStep, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.skip() }
        }
        // Pick up where you left off if iOS closed the app mid trip.
        if let a = memory.active, a.guide.trip.end.timeIntervalSinceNow > -3600 {
            destination = a.to
            run(a.guide, to: a.to, greet: false)
        } else { memory.active = nil }
    }

    func active(_ on: Bool) {
        if on { locator.start(); if guide != nil { locator.navigate(true); tick() } }
        else if guide == nil { locator.rest() }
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
        return Transitous(userAgent: "Onward/\(News.version)" + (who.isEmpty ? "" : " (\(who))"))
    }

    func plan() {
        guard let to = destination else { return }
        search?.cancel()
        memory.save()
        searching = true; problem = nil; savedAt = nil
        search = Task {
            // The first fix can take a moment after opening.
            for _ in 0..<20 where locator.fix == nil { try? await Task.sleep(for: .milliseconds(500)) }
            guard !Task.isCancelled else { return }
            guard let here = locator.fix?.coord else { problem = "Can't find where you are yet. Try again outside."; searching = false; return }
            do {
                async let foot = walkTrip(from: here, to: to.coord)
                let trips = try await service.plan(from: here, to: to.coord, at: leave ?? .now, arriveBy: arriveBy, mix: memory.mix) + (await foot)
                guard !Task.isCancelled else { return }
                show(Ranking.rank(trips, leaving: arriveBy ? trips.map(\.start).max() ?? .now : leave ?? .now))
                if trips.isEmpty { problem = "No way there with that mix. Turn something else on or allow a longer walk." }
                else { memory.lastSearch = .init(to: to, trips: trips, made: .now); memory.save() }
            } catch {
                guard !Task.isCancelled else { return }
                if let old = memory.lastSearch, old.to.id == to.id, case let left = old.trips.filter({ $0.start > .now }), !left.isEmpty {
                    show(Ranking.rank(left, leaving: .now)); savedAt = old.made
                } else {
                    show([])
                    problem = error as? TransitError == .busy ? "The route service is busy. Try again in a minute." : "No signal. Planning a new trip needs mobile data."
                }
            }
            searching = false
        }
    }

    /// Walking all the way, when that's sane. It ignores the walk limit if walking is all you allowed.
    private func walkTrip(from: Coord, to: Coord) async -> [Trip] {
        guard from.distance(to: to) < 8000, let w = await Walker.fetch(from: from, to: to) else { return [] }
        guard w.duration < Double(memory.mix.maxWalk) * 60 * 1.5 || !memory.mix.ridesAnything else { return [] }
        let start = arriveBy ? (leave ?? .now).addingTimeInterval(-w.duration) : leave ?? .now
        return [.onFoot(from: from, to: to, path: w.path, moves: w.moves, duration: w.duration, start: start)]
    }

    private func show(_ c: [Choice]) { choices = c; chosen = c.first?.id; frame += 1 }

    // MARK: Going

    func go() {
        guard let trip = choice?.trip, let to = destination, !starting else { return }
        starting = true
        Task {
            // Fetch every walk now, while there's signal. After this the trip runs entirely on the phone.
            let ready = await Walker.improve(trip)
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
        Task { await lock.start(s, to: to.name) }
        clock?.cancel()
        clock = Task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); tick() } }
        keep(force: true)
    }

    private func tick() {
        guard var g = guide else { return }
        let was = g.index, out = g.tick(now: .now, fix: locator.fix)
        settle(g, cues: out.cues, moved: g.index != was)
        if let n = out.need { fix(n) }
    }

    func skip() {
        guard var g = guide else { return }
        let was = g.index, cues = g.skip(now: .now)
        speaker.hush()
        settle(g, cues: cues, moved: g.index != was)
    }

    private func settle(_ g: Guide, cues: [Cue], moved: Bool) {
        guide = g
        let s = g.status(now: .now)
        if s != status { status = s }
        say(cues)
        lock.update(s, urgent: UIApplication.shared.applicationState == .active ? nil : cues.first { $0.urgent }?.text)
        lock.plan(g.backups(now: .now))
        if moved { frame += 1 }
        if g.finished { finish(s) } else { keep(force: moved) }
    }

    private func say(_ cues: [Cue]) {
        for c in cues {
            lastSaid = c.text
            if !memory.muted { speaker.say(c.text) }
        }
        if cues.contains(where: \.urgent) { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    }

    func repeatLast() { speaker.hush(); speaker.say(lastSaid) }
    func toggleMute() { memory.muted.toggle(); if memory.muted { speaker.hush() }; memory.save() }

    private func keep(force: Bool) {
        guard force || lastSaved.timeIntervalSinceNow < -20, let guide, let destination else { return }
        lastSaved = .now
        memory.active = .init(guide: guide, to: destination)
        memory.save()
    }

    private func finish(_ s: Status?) {
        clock?.cancel(); clock = nil
        locator.navigate(false)
        lock.end(s)
        memory.active = nil
        guide = nil; status = nil
        back()
        memory.save()
    }

    func stop() { speaker.hush(); finish(nil) }

    // MARK: When it goes wrong

    func newRoute() { fix(.newTrip) }

    private func fix(_ need: Need) {
        guard !fixing, let here = locator.fix?.coord, let to = destination else { return }
        fixing = true
        Task {
            defer { fixing = false }
            switch need {
            case .newWalk:
                guard let goal = guide?.leg.to.coord else { return }
                let index = guide?.index
                let w = await Walker.fetch(from: here, to: goal)
                guard var g = guide, g.index == index else { return }
                if let w {
                    g.replaceWalk(path: w.path, moves: w.moves, duration: w.duration, now: .now)
                    guide = g; frame += 1
                    say([Cue(text: w.moves.first.map { "New route. \($0.text)." } ?? "New route. Keep going.")])
                } else {
                    g.replaceWalk(path: Path([here, goal]), moves: [], duration: here.distance(to: goal) / 1.2, now: .now)
                    guide = g; frame += 1
                    say([Cue(text: "No signal for a new route. \(Rescue.point(from: here, to: goal))")])
                }
            case .newTrip:
                if let trips = try? await service.plan(from: here, to: to.coord, mix: memory.mix) + walkTrip(from: here, to: to.coord), let best = Ranking.rank(trips, leaving: .now).first {
                    memory.lastSearch = .init(to: to, trips: trips, made: .now)
                    let ready = await Walker.improve(best.trip)
                    guard guide != nil else { return }
                    say([Cue(text: "New route. You'll get there at \(Say.clock(ready.end)).")])
                    run(Guide(trip: ready, now: .now), to: to, greet: true)
                } else if guide != nil, let t = Rescue.find(in: memory.lastSearch?.trips ?? [], near: here, after: .now) {
                    say([Cue(text: "No signal, so here's the next one I saved.")])
                    run(Guide(trip: t, now: .now), to: to, greet: true)
                } else if guide != nil {
                    say([Cue(text: "Couldn't get a new route and nothing I saved fits. I'll need signal, so tap New route when you have some.")])
                }
            }
        }
    }
}
