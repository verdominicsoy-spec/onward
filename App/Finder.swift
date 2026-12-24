import MapKit

/// Search as you type, from Apple Maps.
@MainActor @Observable
final class Finder: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var results: [MKLocalSearchCompletion] = []
    /// Why there are no results, once a search has come back without any.
    private(set) var nothing: String?
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
        completer.region = Self.uk
    }

    private static let uk = MKCoordinateRegion(center: .init(latitude: 54.2, longitude: -2.8), span: .init(latitudeDelta: 11, longitudeDelta: 11))

    func type(_ s: String, near: CLLocationCoordinate2D?) {
        if let near { completer.region = .init(center: near, latitudinalMeters: 40_000, longitudinalMeters: 40_000) }
        if s.isEmpty { completer.cancel(); results = []; nothing = nil } else { completer.queryFragment = s }
    }

    func place(_ c: MKLocalSearchCompletion) async -> Place? {
        guard let item = try? await MKLocalSearch(request: .init(completion: c)).start().mapItems.first else { return nil }
        let at = item.location.coordinate
        return Place(name: c.title, detail: c.subtitle, coord: Coord(lat: at.latitude, lon: at.longitude))
    }

    nonisolated func completerDidUpdateResults(_ c: MKLocalSearchCompleter) { MainActor.assumeIsolated { results = Array(c.results.prefix(8)); nothing = results.isEmpty ? "No places found" : nil } }
    nonisolated func completer(_ c: MKLocalSearchCompleter, didFailWithError error: Error) {
        let signal = (error as? MKError)?.code != .placemarkNotFound
        MainActor.assumeIsolated { results = []; nothing = signal ? "Can't search right now. Check your signal." : "No places found" }
    }
}
