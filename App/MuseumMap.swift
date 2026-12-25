import MapKit
import SwiftUI

/// The museum style's map: warm paper, quiet blue water and green parks. SwiftUI's Map can't recolor itself, so this is the UIKit one.
/// The color goes inside the map, because a real iPhone can skip a blend mode between the map and a view above it.
struct MuseumMap: UIViewRepresentable {
    var trip: Trip?
    /// Legs before this one are behind you.
    var index: Int
    var destination: Place?
    var insets: EdgeInsets
    var dock: TripMap.Dock?
    /// What to show. Nothing means wherever you are.
    var target: MKMapRect?
    /// Raised to make it look at the target again.
    var aim: Int
    /// Raised when the card changes size, which matters less than what you did to the map.
    var settle: Int
    @Environment(\.colorScheme) private var scheme

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(), c = context.coordinator
        let look = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = look
        map.delegate = c
        map.showsUserLocation = true
        map.showsCompass = false
        map.isPitchEnabled = false
        map.insetsLayoutMarginsFromSafeArea = false

        let here = MKUserTrackingButton(mapView: map), north = MKCompassButton(mapView: map)
        // The button resets its own corners, so round the view around it.
        let round = UIView(); round.backgroundColor = UIColor(Look.card); round.layer.cornerRadius = 22; round.clipsToBounds = true
        here.backgroundColor = .clear; here.translatesAutoresizingMaskIntoConstraints = false; round.addSubview(here)
        let stack = UIStackView(arrangedSubviews: [north, round])
        stack.axis = .vertical; stack.spacing = 10; stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        map.addSubview(stack)
        c.stack = stack
        c.side = stack.trailingAnchor.constraint(equalTo: map.trailingAnchor)
        c.foot = stack.bottomAnchor.constraint(equalTo: map.bottomAnchor)
        NSLayoutConstraint.activate([
            round.widthAnchor.constraint(equalToConstant: 44), round.heightAnchor.constraint(equalToConstant: 44),
            here.centerXAnchor.constraint(equalTo: round.centerXAnchor), here.centerYAnchor.constraint(equalTo: round.centerYAnchor),
            here.widthAnchor.constraint(equalTo: round.widthAnchor), here.heightAnchor.constraint(equalTo: round.heightAnchor),
            c.side!, c.foot!,
        ])
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let c = context.coordinator
        c.target = target
        c.stack?.isHidden = dock == nil
        if let dock { c.side?.constant = -dock.right; c.foot?.constant = -dock.bottom; c.stack?.axis = dock.across ? .horizontal : .vertical }
        let margins = UIEdgeInsets(top: 0, left: 8, bottom: insets.bottom, right: insets.trailing)
        if map.layoutMargins != margins { map.layoutMargins = margins }

        let drawn = Drawn(trip: trip, index: index, destination: destination?.id, dark: scheme == .dark)
        if c.drawn != drawn { c.drawn = drawn; draw(on: map, c) }
        if c.aim != aim { c.aim = aim; c.settle = settle; c.look(map, animated: c.framed) }
        else if c.settle != settle { c.settle = settle; if target != nil, !c.moved { c.look(map, animated: true) } }
    }

    struct Drawn: Equatable { var trip: Trip?; var index: Int; var destination: String?; var dark: Bool }

    private func draw(on map: MKMapView, _ c: Coordinator) {
        let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        func ink(_ color: Color, _ alpha: Double = 1) -> UIColor { UIColor(color).resolvedColor(with: traits).withAlphaComponent(alpha) }
        map.removeOverlays(map.overlays.filter { o in !c.paper.contains { $0.overlay === o } })
        map.removeAnnotations(map.annotations.filter { $0 is Stop })
        map.tintColor = ink(Look.accent)
        c.style = c.style.filter { s in c.paper.contains { $0 === s.value } }

        func add(_ o: MKOverlay, _ r: MKOverlayRenderer) { c.style[ObjectIdentifier(o)] = r; map.addOverlay(o, level: .aboveLabels) }
        if c.paper.isEmpty {
            let w = MKMapRect.world, corners = [MKMapPoint(x: w.minX, y: w.minY), .init(x: w.maxX, y: w.minY), .init(x: w.maxX, y: w.maxY), .init(x: w.minX, y: w.maxY)]
            for blend in Look.mapSheets.map(\.blend) {
                let sheet = MKPolygon(points: corners, count: 4), r = MKPolygonRenderer(polygon: sheet)
                r.blendMode = blend
                c.paper.append(r); c.style[ObjectIdentifier(sheet)] = r
                map.addOverlay(sheet, level: .aboveLabels)
            }
        }
        // Repainting the paper also clears the old route, which MapKit otherwise leaves behind until the map moves.
        for (r, sheet) in zip(c.paper, Look.mapSheets) { r.fillColor = UIColor(sheet.color).resolvedColor(with: traits); r.setNeedsDisplay() }

        var stops: [Stop] = []
        for (i, leg) in (trip?.legs ?? []).enumerated() {
            let fade = i < index ? 0.3 : 1
            if leg.mode == .walk {
                let p = leg.path.points.map(\.cl), line = MKPolyline(coordinates: p, count: p.count), r = MKPolylineRenderer(polyline: line)
                r.strokeColor = ink(Look.ink, 0.9 * fade); r.lineWidth = 5; r.lineCap = .round; r.lineDashPattern = [0.1, 9]
                add(line, r)
            } else {
                let line = MKMultiPolyline(leg.drawn.pieces.map { let p = $0.map(\.cl); return MKPolyline(coordinates: p, count: p.count) })
                let r = MKMultiPolylineRenderer(multiPolyline: line)
                r.strokeColor = ink(Look.accent, fade); r.lineWidth = 6; r.lineJoin = .round; r.lineCap = fade == 1 ? .round : .butt
                add(line, r)
                for s in [leg.from, leg.to] where !stops.contains(where: { $0.name == Say.place(s.name) }) { stops.append(Stop(Say.place(s.name), s.coord.cl, end: false, rank: i >= index && !(trip!.legs[index..<i].contains { $0.mode != .walk }) ? 900 : Float(700 - min(i, 100)))) }
            }
        }
        if let d = destination {
            // The last stop is often next door, and two names would print over each other.
            stops = stops.map { d.coord.distance(to: Coord(lat: $0.coordinate.latitude, lon: $0.coordinate.longitude)) < 600 ? Stop("", $0.coordinate, end: false, rank: 1) : $0 }
            stops.append(Stop(d.name, d.coord.cl, end: true, rank: 1000))
        }
        for s in stops { s.image = s.picture(scheme, scale: map.traitCollection.displayScale) }
        map.addAnnotations(stops)
    }

    @MainActor
    final class Stop: NSObject, MKAnnotation {
        let name: String, end: Bool
        /// Where names would overlap, the higher one stays and the other waits until you zoom in.
        let rank: Float
        nonisolated let coordinate: CLLocationCoordinate2D
        var image: UIImage?
        init(_ name: String, _ at: CLLocationCoordinate2D, end: Bool, rank: Float) { self.name = name; coordinate = at; self.end = end; self.rank = rank }

        /// The dot sits at the top of the picture and its name hangs below.
        static let dot = 14.0, pin = 24.0
        var size: Double { end ? Self.pin : Self.dot }
        func picture(_ scheme: ColorScheme, scale: CGFloat) -> UIImage? {
            let r = ImageRenderer(content: VStack(spacing: 2) {
                Circle().fill(end ? Look.accent : Look.card).strokeBorder(Look.ink, lineWidth: 2.5).frame(width: size, height: size)
                if !name.isEmpty {
                    Text(name).font(.system(size: 13, weight: .semibold, design: .serif)).foregroundStyle(Look.ink).lineLimit(2).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6).padding(.vertical, 2).background(Look.card.opacity(0.85), in: CutPaper())
                }
            }.environment(\.colorScheme, scheme))
            r.scale = scale; r.proposedSize = .init(width: 142, height: nil)
            return r.uiImage
        }
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        var style: [ObjectIdentifier: MKOverlayRenderer] = [:]
        var paper: [MKPolygonRenderer] = []
        var drawn: Drawn?
        var aim: Int?
        var target: MKMapRect?
        var side: NSLayoutConstraint?, foot: NSLayoutConstraint?
        weak var stack: UIStackView?
        var settle = 0
        /// You dragged the map somewhere yourself.
        private(set) var moved = false
        /// False until it has shown something, so the first look doesn't fly in from space.
        private(set) var framed = false

        func look(_ map: MKMapView, animated: Bool) {
            moved = false
            // Turned to face the way you're going, it already follows you.
            if target == nil, map.userTrackingMode == .followWithHeading { return }
            if let target {
                map.setUserTrackingMode(.none, animated: false)
                // On top of the layout margins, which already keep clear of the card.
                map.setVisibleMapRect(target, edgePadding: .init(top: 24, left: 16, bottom: 24, right: 16), animated: animated)
                framed = true
            } else if let me = map.userLocation.location?.coordinate {
                map.setRegion(.init(center: me, latitudinalMeters: 1000, longitudinalMeters: 1000), animated: false)
                map.setUserTrackingMode(.followWithHeading, animated: animated)
                framed = true
            }
        }

        private var mode = MKUserTrackingMode.none
        /// After you've dragged the map, one tap on the location button locks it to you and your direction again, not just to you.
        func mapView(_ map: MKMapView, didChange new: MKUserTrackingMode, animated: Bool) {
            let old = mode
            mode = new
            if old == .none, new == .follow { map.setUserTrackingMode(.followWithHeading, animated: animated) }
        }

        func mapView(_ map: MKMapView, regionWillChangeAnimated animated: Bool) {
            if map.subviews.first?.gestureRecognizers?.contains(where: { $0.state == .began || $0.state == .ended }) == true { moved = true }
        }
        /// MapKit sometimes stops moving with a strip at the edge still unpainted, so go over what's on screen once it's still.
        private var touchUp: Task<Void, Never>?
        func mapView(_ map: MKMapView, regionDidChangeAnimated animated: Bool) {
            touchUp?.cancel()
            touchUp = Task { [weak self, weak map] in
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled, let self, let map else { return }
                for r in paper { r.setNeedsDisplay(map.visibleMapRect) }
            }
        }
        /// Your own dot goes over the names of stops.
        func mapView(_ map: MKMapView, didAdd views: [MKAnnotationView]) { 
            for v in views where v.annotation is MKUserLocation { v.zPriority = .max }
            // Pinned to the map one after another, like labels in an exhibition.
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            for (i, v) in views.filter({ $0.annotation is Stop }).enumerated() {
                v.transform = CGAffineTransform(scaleX: 0.2, y: 0.2).rotated(by: -0.25); v.alpha = 0
                UIView.animate(withDuration: 0.55, delay: 0.15 + Double(min(i, 6)) * 0.07, usingSpringWithDamping: 0.6, initialSpringVelocity: 0, options: .allowUserInteraction) { v.transform = .identity; v.alpha = 1 }
            }
        }
        func mapView(_ map: MKMapView, didUpdate u: MKUserLocation) { if !framed { look(map, animated: false) } }
        func mapView(_ map: MKMapView, rendererFor o: MKOverlay) -> MKOverlayRenderer { style[ObjectIdentifier(o)] ?? MKOverlayRenderer(overlay: o) }
        func mapView(_ map: MKMapView, viewFor a: MKAnnotation) -> MKAnnotationView? {
            guard let s = a as? Stop else { return nil }
            let v = map.dequeueReusableAnnotationView(withIdentifier: "stop") ?? MKAnnotationView(annotation: s, reuseIdentifier: "stop")
            v.annotation = s; v.image = s.image; v.displayPriority = .init(rawValue: s.rank); v.collisionMode = .rectangle
            v.centerOffset = CGPoint(x: 0, y: ((s.image?.size.height ?? CGFloat(s.size)) - CGFloat(s.size)) / 2)
            v.isAccessibilityElement = true; v.accessibilityLabel = s.name.isEmpty ? "Last stop" : s.name
            return v
        }
    }
}
