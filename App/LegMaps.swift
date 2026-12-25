import MapKit
import SwiftUI

/// Pictures of each leg for the lock screen, which can't run a real map.
/// Drawn when the trip starts, because iOS won't draw maps while the app is in the background.
@MainActor
final class LegMaps {
    /// A picture's name, and where you'd be on it at even steps along its stretch of the leg.
    private struct Shot { var file: String, spots: [CGPoint] }
    /// Shot 0 is the whole leg. The rest are close-ups, in order, each covering an equal share of it.
    private var made: [Int: [Int: Shot]] = [:]
    private var parts: [Int: Int] = [:]
    private var job: Task<Void, Never>?
    private static let steps = 40

    /// Draws whatever is missing from this leg on. Whole legs first, so every step has a map even if you lock the phone right away.
    func draw(_ trip: Trip, from index: Int) {
        job?.cancel()
        job = Task {
            let legs = trip.legs.indices.filter { $0 >= index && trip.legs[$0].path.points.count > 1 }
            for i in legs { parts[i] = Self.closeUps(trip.legs[i]) }
            for (i, n) in legs.map({ ($0, 0) }) + legs.flatMap({ i in (0..<parts[i]!).map { (i, $0 + 1) } }) where made[i]?[n] == nil {
                guard !Task.isCancelled else { return }
                let count = Double(parts[i]!), share = n == 0 ? 0...1 : Double(n - 1) / count...Double(n) / count
                if let s = await picture(trip.legs[i], share), !Task.isCancelled { made[i, default: [:]][n] = s }
            }
        }
    }

    func spot(_ index: Int, _ progress: Double, whole: Bool) -> MapSpot? {
        guard let shots = made[index] else { return nil }
        let at = min(1, max(0, progress)) * Double(parts[index] ?? 0), n = min(Int(at), (parts[index] ?? 0) - 1)
        if n >= 0, let near = shots[n + 1], !whole || shots[0] == nil { return Self.spot(near, at - Double(n), shots[0] == nil ? nil : false) }
        return shots[0].map { Self.spot($0, progress, n >= 0 && shots[n + 1] != nil ? true : nil) }
    }

    private static func spot(_ s: Shot, _ along: Double, _ whole: Bool?) -> MapSpot {
        let p = s.spots[Int((min(1, max(0, along)) * Double(steps)).rounded())]
        return MapSpot(file: s.file, x: p.x, y: p.y, whole: whole)
    }

    func forget(_ index: Int) { made[index] = nil }

    /// Metres to a point on a close-up: streets on foot, a neighbourhood on a ride.
    private static func close(_ leg: Leg) -> Double { leg.mode == .walk ? 1.6 : 8 }
    /// None for a leg short enough to be a close-up already. At most 12, so long trips don't take ages to draw.
    private static func closeUps(_ leg: Leg) -> Int {
        let n = Int((leg.drawn.length / (close(leg) * 90)).rounded(.up))
        return n < 2 ? 0 : min(12, n)
    }

    /// They show where you've been, so they go when the trip does.
    func clear() {
        job?.cancel(); made = [:]; parts = [:]
        guard let folder = MapSpot.folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    private func picture(_ leg: Leg, _ share: ClosedRange<Double>) async -> Shot? {
        guard let folder = MapSpot.folder else { return nil }
        let path = leg.drawn, size = MapSpot.size, points = path.points.map(\.cl)
        let stretch = (0...Self.steps).map { path.point(at: path.length * (share.lowerBound + (share.upperBound - share.lowerBound) * Double($0) / Double(Self.steps))).cl }
        let around = stretch.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1), size: .init(width: 1, height: 1))) }
        // The words cover the left side, so the stretch goes in the clear part on the right.
        let scale = max(around.width / 105, around.height / 100, Self.close(leg) * MKMapPointsPerMeterAtLatitude(stretch[0].latitude))
        let o = MKMapSnapshotter.Options()
        o.mapRect = MKMapRect(x: around.midX - size.width * 0.79 * scale, y: around.midY - size.height * 0.45 * scale, width: size.width * scale, height: size.height * scale)
        o.size = size
        o.traitCollection = UITraitCollection { $0.userInterfaceStyle = .dark; $0.displayScale = 3 }
        let look = MKStandardMapConfiguration(emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        o.preferredConfiguration = look
        guard let shot = try? await MKMapSnapshotter(options: o).start(), !Task.isCancelled else { return nil }
        let line = UIBezierPath()
        for (i, p) in points.enumerated() { let at = shot.point(for: p); if i == 0 { line.move(to: at) } else { line.addLine(to: at) } }
        line.lineWidth = 5; line.lineCapStyle = .round; line.lineJoinStyle = .round
        if leg.mode == .walk { line.setLineDash([0.1, 9], count: 2, phase: 0) }
        let end = shot.point(for: points.last!)
        let image = UIGraphicsImageRenderer(size: size, format: UIGraphicsImageRendererFormat(for: o.traitCollection)).jpegData(withCompressionQuality: 0.85) { _ in
            shot.image.draw(at: .zero)
            if Look.museum {
                for sheet in Look.mapSheets {
                    UIColor(sheet.color).resolvedColor(with: o.traitCollection).setFill()
                    UIRectFillUsingBlendMode(CGRect(origin: .zero, size: size), sheet.blend)
                }
            }
            UIColor(Theme.shared.shown.color).setStroke(); line.stroke()
            let stop = UIBezierPath(arcCenter: end, radius: 4.5, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
            UIColor.black.setFill(); stop.fill(); UIColor.white.setStroke(); stop.lineWidth = 2; stop.stroke()
        }
        let name = UUID().uuidString + ".jpg"
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // The lock screen reads this while the phone is locked.
            try image.write(to: folder.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { return nil }
        return Shot(file: name, spots: stretch.map { let p = shot.point(for: $0); return CGPoint(x: p.x / size.width, y: p.y / size.height) })
    }
}
