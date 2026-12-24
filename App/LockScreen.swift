import ActivityKit
import UserNotifications

/// Keeps the Live Activity and the backup alerts in step with the trip.
@MainActor
final class LockScreen {
    private var activity: Activity<TripAttributes>?
    private var shown: String?
    private var planned: [String: Date] = [:]

    func start(_ s: Status, to: String) async {
        for old in Activity<TripAttributes>.activities { await old.end(nil, dismissalPolicy: .immediate) }
        activity = try? Activity.request(attributes: TripAttributes(destination: to), content: content(s))
        shown = key(s)
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    func update(_ s: Status, urgent: String? = nil) {
        // It counts down by itself, so only send real changes.
        guard let activity, urgent != nil || key(s) != shown else { return }
        shown = key(s)
        let c = content(s), alert = urgent.map { AlertConfiguration(title: "Onward", body: "\($0)", sound: .default) }
        Task { await activity.update(c, alertConfiguration: alert) }
    }

    func end(_ s: Status?) {
        plan([])
        guard let activity else { return }
        self.activity = nil
        let c = s.map(content)
        Task { await activity.end(c, dismissalPolicy: s == nil ? .immediate : .after(.now + 120)) }
    }

    /// Hands the next alerts to iOS, in case it pauses the app deep underground.
    func plan(_ list: [(id: String, at: Date, text: String)]) {
        let center = UNUserNotificationCenter.current(), ids = Set(list.map(\.id))
        let gone = planned.keys.filter { !ids.contains($0) }
        if !gone.isEmpty { center.removePendingNotificationRequests(withIdentifiers: gone); gone.forEach { planned[$0] = nil } }
        for b in list where abs((planned[b.id] ?? .distantPast).timeIntervalSince(b.at)) > 10 {
            planned[b.id] = b.at
            let n = UNMutableNotificationContent()
            n.title = "Onward"; n.body = b.text; n.sound = .default; n.interruptionLevel = .active
            center.add(UNNotificationRequest(identifier: b.id, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, b.at.timeIntervalSinceNow), repeats: false)))
        }
    }

    private func content(_ s: Status) -> ActivityContent<Status> { .init(state: s, staleDate: s.until.addingTimeInterval(900)) }
    private func key(_ s: Status) -> String {
        "\(s.title)|\(s.detail)|\(s.guessing)|\(Int(s.until.timeIntervalSince1970 / 30))|\(Int(s.progress * 20))"
    }
}
