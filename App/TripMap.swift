import MapKit
import SwiftUI

struct TripMap: View {
    @Environment(Session.self) private var session
    @Environment(\.horizontalSizeClass) private var width
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        Map(position: $camera) {
            UserAnnotation()
            if let trip = session.trip {
                ForEach(Array(trip.legs.enumerated()), id: \.offset) { i, leg in
                    let done = i < (session.guide?.index ?? 0)
                    if leg.mode == .walk {
                        MapPolyline(coordinates: leg.path.points.map(\.cl))
                            .stroke(.white.opacity(done ? 0.3 : 0.9), style: .init(lineWidth: 5, lineCap: .round, dash: [0.1, 9]))
                    } else {
                        MapPolyline(coordinates: leg.path.points.map(\.cl))
                            .stroke(Look.accent.opacity(done ? 0.3 : 1), style: .init(lineWidth: 6, lineCap: .round, lineJoin: .round))
                        Annotation(Say.place(leg.from.name), coordinate: leg.from.coord.cl) { StopDot() }
                        Annotation(Say.place(leg.to.name), coordinate: leg.to.coord.cl) { StopDot() }
                    }
                }
            }
            if let d = session.destination { Marker(d.name, coordinate: d.coord.cl).tint(Look.accent) }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .including([.publicTransport])))
        .mapControls { MapCompass(); MapUserLocationButton() }
        .safeAreaPadding(width == .regular ? .leading : .bottom, width == .regular ? 380 : 300)
        .onChange(of: session.frame) { reframe() }
        .onChange(of: session.chosen) { reframe() }
        .ignoresSafeArea()
    }

    private func reframe() {
        withAnimation(.spring(duration: 0.7, bounce: 0.1)) {
            if let g = session.guide, !g.finished {
                camera = g.leg.mode == .walk ? .userLocation(followsHeading: true, fallback: .rect(box(g.leg.path.points))) : .rect(box(g.leg.path.points))
            } else if let t = session.trip {
                camera = .rect(box(t.legs.flatMap(\.path.points)))
            } else {
                camera = .userLocation(fallback: .automatic)
            }
        }
    }

    private func box(_ c: [Coord]) -> MKMapRect {
        let r = c.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1.cl), size: .init(width: 1, height: 1))) }
        return r.insetBy(dx: -max(r.width * 0.12, 1500), dy: -max(r.height * 0.12, 1500))
    }
}

private struct StopDot: View {
    var body: some View { Circle().fill(.black).stroke(.white, lineWidth: 3).frame(width: 13, height: 13) }
}
