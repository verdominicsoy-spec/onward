import SwiftUI
import WidgetKit

@main
struct OnwardWidgets: WidgetBundle {
    var body: some Widget {
        TripLiveActivity()
        QuickTripWidget()
    }
}

// MARK: Lock screen and Dynamic Island

struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripAttributes.self) { c in
            LockScreen(status: c.state, destination: c.attributes.destination)
                .activityBackgroundTint(.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            let s = c.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: s.symbol).font(.title2.weight(.semibold)).foregroundStyle(Look.accent).padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Countdown(until: s.until).font(.title3.weight(.semibold)).multilineTextAlignment(.trailing).frame(maxWidth: 80).padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(s.title).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                        Text(s.detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .multilineTextAlignment(.center)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 14) { StepBar(value: s.progress); StepButton(status: s) }.padding(.horizontal, 6).padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: s.symbol).foregroundStyle(Look.accent)
            } compactTrailing: {
                Text(s.short).font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).frame(maxWidth: 64)
            } minimal: {
                if let n = s.stopsLeft, s.phase == .riding { Text("\(n)").font(.caption.weight(.bold)).foregroundStyle(Look.accent) }
                else { Image(systemName: s.symbol).foregroundStyle(Look.accent) }
            }
            .keylineTint(Look.accent)
        }
    }
}

private struct LockScreen: View {
    var status: Status
    var destination: String
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: status.symbol).font(.title.weight(.semibold)).foregroundStyle(Look.accent).frame(width: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.title).font(.headline).lineLimit(2)
                    Text(status.detail).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
                Spacer(minLength: 8)
                if status.phase != .done {
                    Countdown(until: status.until).font(.title2.weight(.semibold)).multilineTextAlignment(.trailing).frame(maxWidth: 92, alignment: .trailing)
                }
            }
            HStack(spacing: 14) { StepBar(value: status.progress); StepButton(status: status) }
            Text(status.guessing ? "No GPS, going by the timetable" : "\(destination) at \(status.arrival.formatted(date: .omitted, time: .shortened))")
                .font(.footnote).foregroundStyle(status.guessing ? Look.warn : .white.opacity(0.75)).lineLimit(1)
        }
        .padding(16)
        .foregroundStyle(.white)
    }
}

private struct StepButton: View {
    var status: Status
    var body: some View {
        if let b = status.button {
            Button(intent: NextStepIntent()) { Text(b).font(.footnote.weight(.semibold)).foregroundStyle(.black).padding(.horizontal, 12).padding(.vertical, 6) }
                .buttonStyle(.plain).background(Look.accent, in: .capsule)
        }
    }
}

// MARK: Home screen

struct QuickTripWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "quick", provider: Still()) { _ in QuickTrip().containerBackground(.black.gradient, for: .widget) }
            .configurationDisplayName("Quick trip")
            .description("Start a trip home or to work.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct Still: TimelineProvider {
    struct Entry: TimelineEntry { let date = Date() }
    func placeholder(in: Context) -> Entry { Entry() }
    func getSnapshot(in: Context, completion: @escaping (Entry) -> Void) { completion(Entry()) }
    func getTimeline(in: Context, completion: @escaping (Timeline<Entry>) -> Void) { completion(Timeline(entries: [Entry()], policy: .never)) }
}

private struct QuickTrip: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .systemSmall {
            tile("Home", "house.fill").widgetURL(URL(string: "onward://home"))
        } else {
            HStack(spacing: 12) {
                Link(destination: URL(string: "onward://home")!) { tile("Home", "house.fill") }
                Link(destination: URL(string: "onward://work")!) { tile("Work", "briefcase.fill") }
            }
        }
    }
    private func tile(_ name: String, _ symbol: String) -> some View {
        VStack(alignment: .leading) {
            Image(systemName: symbol).font(.title2.weight(.semibold)).foregroundStyle(Look.accent)
            Spacer()
            Text(name).font(.headline).foregroundStyle(.white)
            Text("Leave now").font(.footnote).foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
