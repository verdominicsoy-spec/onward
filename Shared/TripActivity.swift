import ActivityKit
import AppIntents
import Foundation

struct TripAttributes: ActivityAttributes {
    typealias ContentState = Status
    var destination: String
}

extension Notification.Name { static let nextStep = Notification.Name("onward.nextStep") }

/// The button on the lock screen. Live Activity intents run inside the app, so it can just post a message.
struct NextStepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Next step"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        await MainActor.run { NotificationCenter.default.post(name: .nextStep, object: nil) }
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
