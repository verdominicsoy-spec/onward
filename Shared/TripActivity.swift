import ActivityKit
import AppIntents
import Foundation

struct TripAttributes: ActivityAttributes {
    typealias ContentState = Status
    var destination: String
    var accent: Accent?
}

extension Notification.Name {
    static let nextStep = Notification.Name("onward.nextStep")
    static let mapZoom = Notification.Name("onward.mapZoom")
}

/// The button on the lock screen. Live Activity intents run inside the app, so it can just post a message.
struct NextStepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Next step"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        await MainActor.run { NotificationCenter.default.post(name: .nextStep, object: nil) }
        return .result()
    }
}

/// Switches the lock screen map between around you and the whole step.
struct MapZoomIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Zoom the map"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        await MainActor.run { NotificationCenter.default.post(name: .mapZoom, object: nil) }
        return .result()
    }
}

extension Status {
    var button: String? {
        switch phase {
        case .walking: "I'm there"
        case .waiting: "I'm on it"
        case .riding: "I'm off"
        case .done: nil
        }
    }
}

extension MapSpot {
    /// 160 is as tall as iOS lets a Live Activity get.
    static let size = CGSize(width: 408, height: 160)
    /// The app draws the maps and the widget shows them, so they live in a folder both can open.
    static var folder: URL? {
        let app = (Bundle.main.bundleIdentifier ?? "").replacing(".widgets", with: "")
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.\(app)")?.appending(path: "Maps")
    }
    var url: URL? { Self.folder?.appending(path: file) }
}
