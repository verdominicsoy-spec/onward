import MapKit
import SwiftUI

struct TripMap: View {
    @Environment(Session.self) private var session
    @State private var frame = CGRect.zero
    @State private var nudge = 0.0
    @State private var aim = 0
    @State private var settle = 0
    @Namespace private var controls
    /// How much of the route has been drawn, as it runs out from where you are.
    @State private var shown = 1.0
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var camera: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)

    var body: some View {
        Group {
            if Look.museum {
                MuseumMap(trip: session.trip, index: session.guide?.index ?? 0, destination: session.destination, insets: clear, dock: dock, target: target, aim: aim, settle: settle)
            } else { classic }
        }
        // The card grows and shrinks all the time, so that alone never undoes your panning or turns the map back north.
        .task(id: session.card) {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, session.trip != nil else { return }
            settle += 1
            if !camera.positionedByUser, target != nil { reframe() }
        }
        // Folding resizes the map in steps, so wait for it to settle. It can also stop the map halfway back to you.
        .task(id: frame) {
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { await recenter() }
        }
        // So can the card changing size as a trip starts, and the map then calls that your own panning.
        .task(id: session.frame) {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, !Look.museum, session.trip != nil, target == nil else { return }
            await recenter()
        }
        .task(id: session.chosen) {
            guard !Look.museum, !still, session.chosen != nil, session.guide == nil else { shown = 1; return }
            // Newer results can cut in halfway, so carry on from there instead of blinking.
            let from = shown < 1 ? shown : 0
            for i in 0...24 {
                shown = from + (1 - from) * (1 - pow(1 - Double(i) / 24, 3))
                try? await Task.sleep(for: .milliseconds(30))
                if Task.isCancelled { return }
            }
        }
        .onChange(of: session.frame) { reframe() }
        .onChange(of: session.chosen) { reframe() }
        // The keyboard never moves the map. It measures the space it's in, not itself: its own size depends on the answer, and with a keyboard up that went round forever.
        .ignoresSafeArea()
        .background { Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }.ignoresSafeArea() }
    }

    private var classic: some View {
        Map(position: $camera, scope: controls) {
            UserAnnotation()
            if let trip = session.trip {
                ForEach(Array(trip.legs.enumerated()), id: \.offset) { i, leg in
                    // Each leg gets its turn, first to last.
                    let part = session.guide == nil ? min(1, max(0, shown * Double(trip.legs.count) - Double(i))) : 1
                    let done = i < (session.guide?.index ?? 0)
                    if leg.mode == .walk {
                        MapPolyline(coordinates: some(leg.path.points, part))
                            .stroke(Look.ink.opacity(done ? 0.3 : 0.9), style: .init(lineWidth: 5, lineCap: .round, dash: [0.1, 9]))
                    } else {
                        ForEach(Array(leg.drawn.pieces.enumerated()), id: \.offset) { _, piece in
                            if !done { MapPolyline(coordinates: some(piece, part)).stroke(Look.accent.opacity(0.22), style: .init(lineWidth: 16, lineCap: .round, lineJoin: .round)) }
                            // Faded pieces would show darker spots where round ends overlap.
                            MapPolyline(coordinates: some(piece, part))
                                .stroke(Look.accent.opacity(done ? 0.3 : 1), style: .init(lineWidth: 6, lineCap: done ? .butt : .round, lineJoin: .round))
                        }
                        Annotation(Say.place(leg.from.name), coordinate: leg.from.coord.cl) { StopDot() }
                        Annotation(Say.place(leg.to.name), coordinate: leg.to.coord.cl) { StopDot() }
                    }
                }
            }
            if let d = session.destination { Annotation(d.name, coordinate: d.coord.cl, anchor: .bottom) { Pin() } }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .including([.publicTransport])))
        // Placed by hand below. On their own they end up wherever the card leaves room.
        .mapControls {}
        .safeAreaPadding(clear)
        .overlay(alignment: .bottomTrailing) {
            if let dock {
                let row = dock.across ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
                row { MapCompass(scope: controls); MapUserLocationButton(scope: controls).buttonBorderShape(.circle) }
                    .padding(.trailing, dock.right).padding(.bottom, dock.bottom)
            }
        }
        .mapScope(controls)
        // After you've dragged the map, one tap on the location button locks it to you and your direction again, not just to you.
        .onChange(of: camera) { old, new in
            if !old.followsUserLocation, new.followsUserLocation, !new.followsUserHeading { camera = .userLocation(followsHeading: true, fallback: .automatic) }
        }
    }

    private func some(_ c: [Coord], _ part: Double) -> [CLLocationCoordinate2D] { c.prefix(part >= 1 ? c.count : Int(Double(c.count) * part)).map(\.cl) }

    /// Where the compass and location buttons go: under the Duo's clock column when it's closed, beside the card when it's open.
    struct Dock: Equatable { var right: Double, bottom: Double, across = false }
    private var dock: Dock? {
        let card = session.card
        guard card.width > 1, frame.width > 1 else { return nil }
        // Half folded, the card has the other half to itself.
        if !card.intersects(frame) { return Dock(right: 13, bottom: 13) }
        // Beside the card, level with its bottom.
        if card.width < frame.width * 0.6 { return Dock(right: frame.maxX - card.minX + 12, bottom: max(12, frame.maxY - card.maxY)) }
        // Above the card, if there's room left under the column, which ends about 230 points down. The card slopes away at the side, so follow it down.
        let top = card.minY + 16, room = top - frame.minY - 230
        return room < 52 ? nil : Dock(right: 26, bottom: frame.maxY - top + 8, across: room < 106)
    }

    /// Room for the card, wherever the fold puts it.
    private var clear: EdgeInsets {
        let over = frame.intersection(session.card)
        guard !over.isNull, over.width > 1, over.height > 1 else { return .init() }
        if over.width < frame.width * 0.6 { return .init(top: 0, leading: 0, bottom: 0, trailing: frame.maxX - over.minX + 8) }
        return .init(top: 0, leading: 0, bottom: frame.maxY - over.minY + 8, trailing: target == nil ? 0 : 72)
    }

    /// The route or leg to show. Nothing means wherever you are.
    private var target: MKMapRect? {
        if let g = session.guide, !g.finished { return g.leg.mode == .walk ? nil : box(g.leg.path.points) }
        return session.trip.map { box($0.legs.flatMap(\.path.points)) }
    }

    private func recenter() async {
        guard target == nil, let here = session.locator.last?.coordinate else { return session.trip == nil ? () : reframe() }
        // Asking for you again while it thinks it's already there does nothing, so go to the spot first.
        camera = .region(.init(center: here, latitudinalMeters: 1500, longitudinalMeters: 1500))
        try? await Task.sleep(for: .milliseconds(50))
        if !Task.isCancelled { reframe() }
    }

    private func reframe() {
        nudge = nudge == 0 ? 1 : 0
        aim += 1
        withAnimation(.spring(duration: 0.7, bounce: 0.1)) {
            camera = target.map { .rect($0) } ?? .userLocation(followsHeading: true, fallback: session.guide.map { .rect(box($0.leg.path.points)) } ?? .automatic)
        }
    }

    private func box(_ c: [Coord]) -> MKMapRect {
        let r = c.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1.cl), size: .init(width: 1, height: 1))) }
        // The map ignores a camera equal to its last one, even if it has been resized since. A 10 cm nudge makes it look again.
        return r.insetBy(dx: -max(r.width * 0.12, 1500) - nudge, dy: -max(r.height * 0.12, 1500))
    }
}

private struct StopDot: View {
    var body: some View { Circle().fill(.black).stroke(.white, lineWidth: 3).frame(width: 13, height: 13) }
}

private struct Pin: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var down = false
    var body: some View {
        Image(systemName: "mappin").font(.headline).foregroundStyle(.black).frame(width: 32, height: 32)
            .background(Look.accent, in: .circle).overlay { Circle().stroke(.black.opacity(0.5), lineWidth: 1) }
            .shadow(color: Look.accent.opacity(0.6), radius: 8)
            .scaleEffect(down || still ? 1 : 0.1, anchor: .bottom).offset(y: down || still ? 0 : -30)
            .onAppear { withAnimation(.spring(duration: 0.55, bounce: 0.45).delay(0.35)) { down = true } }
    }
}
