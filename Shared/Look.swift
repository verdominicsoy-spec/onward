import SwiftUI

enum Look {
    /// Celadon. The only accent, kept for things you can tap and the route you're on.
    static let accent = Color(red: 0xAC / 255, green: 0xE1 / 255, blue: 0xAF / 255)
    static let warn = Color.orange
}

/// How far through the current step you are.
struct StepBar: View {
    var value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule().fill(Look.accent).frame(width: max(6, g.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Counts down by itself, so it stays right even when the app can't run.
struct Countdown: View {
    var until: Date
    var body: some View {
        if until > .now {
            Text(timerInterval: Date.now...until, countsDown: true, showsHours: true).monospacedDigit()
        } else {
            Text("Now")
        }
    }
}
