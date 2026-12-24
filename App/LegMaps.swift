import MapKit
import SwiftUI

/// Pictures of each leg for the lock screen, which can't run a real map.
/// Drawn when the trip starts, because iOS won't draw maps while the app is in the background.
@MainActor
final class LegMaps {
    /// The picture's name, and where you'd be on it at even steps along the leg.
    private var made: [Int: (file: String, spots: [CGPoint])] = [:]
    private var job: Task<Void, Never>?
    private static let steps = 60

    /// Draws whatever is missing from this leg on.
    func draw(_ trip: Trip, from index: Int) {
        job?.cancel()
        job = Task {
            for i in trip.legs.indices where i >= index && made[i] == nil {
                guard !Task.isCancelled else { return }
                if let m = await picture(trip.legs[i]), !Task.isCancelled { made[i] = m }
            }
        }
    }

    func spot(_ index: Int, _ progress: Double) -> MapSpot? {
        made[index].map { let p = $0.spots[Int(min(1, max(0, progress)) * Double(Self.steps))]; return MapSpot(file: $0.file, x: p.x, y: p.y) }
    }

    func forget(_ index: Int) { made[index] = nil }

    /// They show where you've been, so they go when the trip does.
    func clear() {
        job?.cancel(); made = [:]
        guard let folder = MapSpot.folder else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    private func picture(_ leg: Leg) async -> (file: String, spots: [CGPoint])? {
        guard let folder = MapSpot.folder, leg.path.points.count > 1 else { return nil }
        let path = leg.drawn
        let size = MapSpot.size, points = path.points.map(\.cl)
        let around = points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1), size: .init(width: 1, height: 1))) }
        let pad = max(max(around.width, around.height) * 0.18, 700)
        let o = MKMapSnapshotter.Options()
        o.mapRect = around.insetBy(dx: -pad, dy: -pad)
        o.size = size
        o.traitCollection = UITraitCollection { $0.userInterfaceStyle = .dark; $0.displayScale = 3 }
        let look = MKStandardMapConfiguration(emphasisStyle: .muted)
        look.pointOfInterestFilter = .excludingAll
        o.preferredConfiguration = look
        guard let shot = try? await MKMapSnapshotter(options: o).start(), !Task.isCancelled else { return nil }
        let line = UIBezierPath()
        for (i, p) in points.enumerated() { let at = shot.point(for: p); if i == 0 { line.move(to: at) } else { line.addLine(to: at) } }
        line.lineWidth = 4; line.lineCapStyle = .round; line.lineJoinStyle = .round
        if leg.mode == .walk { line.setLineDash([0.1, 7], count: 2, phase: 0) }
        let end = shot.point(for: points.last!)
        let image = UIGraphicsImageRenderer(size: size, format: UIGraphicsImageRendererFormat(for: o.traitCollection)).pngData { _ in
            shot.image.draw(at: .zero)
            if Look.museum {
                for (color, blend) in [(Look.mapInk, CGBlendMode.color), (Look.mapPaper, .multiply)] {
                    UIColor(color).resolvedColor(with: o.traitCollection).setFill()
                    UIRectFillUsingBlendMode(CGRect(origin: .zero, size: size), blend)
                }
            }
            UIColor(Theme.shared.shown.color).setStroke(); line.stroke()
            let stop = UIBezierPath(arcCenter: end, radius: 4.5, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
            UIColor.black.setFill(); stop.fill(); UIColor.white.setStroke(); stop.lineWidth = 2; stop.stroke()
        }
        let name = UUID().uuidString + ".png"
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // The lock screen reads this while the phone is locked.
            try image.write(to: folder.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { return nil }
        let spots = (0...Self.steps).map { i in
            let p = shot.point(for: path.point(at: path.length * Double(i) / Double(Self.steps)).cl)
            return CGPoint(x: p.x / size.width, y: p.y / size.height)
        }
        return (name, spots)
    }
}
