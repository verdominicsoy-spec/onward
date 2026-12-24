import MapKit
import SwiftUI

struct TripMap: View {
    @Environment(Session.self) private var session
    @State private var frame = CGRect.zero
    @State private var nudge = 0.0
    @State private var aim = 0
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        Group {
            if Look.museum {
                MuseumMap(trip: session.trip, index: session.guide?.index ?? 0, destination: session.destination, insets: clear, target: target, aim: aim)
            } else { classic }
        }
        // Folding resizes the map and the card in steps, so wait for them to settle.
        .task(id: [frame, session.card]) {
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled, session.trip != nil { reframe() }
        }
        // A fold can stop the map halfway back to you. With no trip, only a fold re-aims it, so typing doesn't undo your panning.
        .task(id: frame) {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, session.trip == nil, let here = session.locator.last?.coordinate else { return }
            // Asking for you again while it thinks it's already there does nothing, so go to the spot first.
            camera = .region(.init(center: here, latitudinalMeters: 1500, longitudinalMeters: 1500))
            try? await Task.sleep(for: .milliseconds(50))
            if !Task.isCancelled, session.trip == nil { reframe() }
        }
        .onChange(of: session.frame) { reframe() }
        .onChange(of: session.chosen) { reframe() }
        // The keyboard never moves the map. It measures the space it's in, not itself: its own size depends on the answer, and with a keyboard up that went round forever.
        .ignoresSafeArea()
        .background { Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }.ignoresSafeArea() }
    }

    private var classic: some View {
        Map(position: $camera) {
            UserAnnotation()
            if let trip = session.trip {
                ForEach(Array(trip.legs.enumerated()), id: \.offset) { i, leg in
                    let done = i < (session.guide?.index ?? 0)
                    if leg.mode == .walk {
                        MapPolyline(coordinates: leg.path.points.map(\.cl))
                            .stroke(Look.ink.opacity(done ? 0.3 : 0.9), style: .init(lineWidth: 5, lineCap: .round, dash: [0.1, 9]))
                    } else {
                        ForEach(Array(leg.drawn.pieces.enumerated()), id: \.offset) { _, piece in
                            // Faded pieces would show darker spots where round ends overlap.
                            MapPolyline(coordinates: piece.map(\.cl))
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
        .mapControls { MapCompass(); MapUserLocationButton() }
        .safeAreaPadding(clear)
    }

    /// Room for the card, wherever the fold puts it.
    private var clear: EdgeInsets {
        let over = frame.intersection(session.card)
        guard !over.isNull, over.width > 1, over.height > 1 else { return .init() }
        if over.width < frame.width * 0.6 { return .init(top: 0, leading: 0, bottom: 0, trailing: frame.maxX - over.minX + 8) }
        return .init(top: 0, leading: 0, bottom: frame.maxY - over.minY + 8, trailing: 0)
    }

    /// The route or leg to show. Nothing means wherever you are.
    private var target: MKMapRect? {
        if let g = session.guide, !g.finished { return g.leg.mode == .walk ? nil : box(g.leg.path.points) }
        return session.trip.map { box($0.legs.flatMap(\.path.points)) }
    }

    private func reframe() {
        nudge = nudge == 0 ? 1 : 0
        aim += 1
        withAnimation(.spring(duration: 0.7, bounce: 0.1)) {
            camera = target.map { .rect($0) } ?? .userLocation(fallback: session.guide.map { .rect(box($0.leg.path.points)) } ?? .automatic)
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
    var body: some View {
        Image(systemName: "mappin").font(.headline).foregroundStyle(.black).frame(width: 32, height: 32)
            .background(Look.accent, in: .circle).overlay { Circle().stroke(.black.opacity(0.5), lineWidth: 1) }
    }
}
