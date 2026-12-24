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
            LockScreen(status: c.state, destination: c.attributes.destination, accent: (c.attributes.accent ?? .white).color)
                // Clay means the museum style, which is all the lock screen gets to know about it.
                .fontDesign(c.attributes.accent == .clay ? .serif : nil)
                .activityBackgroundTint(c.attributes.accent == .clay ? Color(red: 0.12, green: 0.12, blue: 0.11).opacity(0.85) : .black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            let s = c.state, accent = (c.attributes.accent ?? .white).color
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: s.symbol).font(.title2.weight(.semibold)).foregroundStyle(accent).padding(.leading, 6)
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
                    HStack(spacing: 14) { StepBar(value: s.progress, color: accent); StepButton(status: s, accent: accent) }.padding(.horizontal, 6).padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: s.symbol).foregroundStyle(accent)
            } compactTrailing: {
                Text(s.short).font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).frame(maxWidth: 64)
            } minimal: {
                if let n = s.stopsLeft, s.phase == .riding { Text("\(n)").font(.caption.weight(.bold)).foregroundStyle(accent) }
                else { Image(systemName: s.symbol).foregroundStyle(accent) }
            }
            .keylineTint(accent)
        }
    }
}

private struct LockScreen: View {
    var status: Status
    var destination: String
    var accent: Color
    var body: some View {
        Group {
            if let spot = status.map, let image = spot.url.flatMap({ UIImage(contentsOfFile: $0.path) }) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 10) { symbol.font(.title2.weight(.semibold)); words }
                        Spacer(minLength: 0)
                        HStack(spacing: 10) { countdown(.leading); Spacer(minLength: 0); StepButton(status: status, accent: accent) }
                        foot
                    }
                    LegMap(image: image, spot: spot, accent: accent)
                }
                .frame(height: MapSpot.size.height)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 14) {
                        symbol.font(.title.weight(.semibold)).frame(width: 38)
                        words.layoutPriority(1)
                        Spacer(minLength: 8)
                        countdown(.trailing)
                    }
                    HStack(spacing: 14) { StepBar(value: status.progress, color: accent); StepButton(status: status, accent: accent) }
                    foot
                }
            }
        }
        .padding(16)
        .foregroundStyle(.white)
    }

    private var symbol: some View { Image(systemName: status.symbol).foregroundStyle(accent) }
    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(status.title).font(.headline).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
            // Beside the map, only the first part fits: "In 10 metres", without "towards Marble Arch".
            ViewThatFits(in: .horizontal) { Text(status.detail); Text(status.detail.components(separatedBy: ", ")[0]) }
                .font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
        }
    }
    @ViewBuilder private func countdown(_ side: TextAlignment) -> some View {
        if status.phase != .done {
            Countdown(until: status.until).font(.title2.weight(.semibold)).multilineTextAlignment(side).frame(maxWidth: 92, alignment: side == .leading ? .leading : .trailing)
        }
    }
    private var foot: some View {
        Text(status.guessing ? "No GPS, going by the timetable" : "\(destination) at \(Say.clock(status.arrival))")
            .font(.footnote).foregroundStyle(status.guessing ? Look.warn : .white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.8)
    }
}

private struct LegMap: View {
    var image: UIImage
    var spot: MapSpot
    var accent: Color
    var body: some View {
        Image(uiImage: image).resizable()
            .overlay {
                GeometryReader { g in
                    Circle().fill(accent).stroke(.white, lineWidth: 3).frame(width: 15, height: 15).shadow(radius: 2)
                        .position(x: g.size.width * spot.x, y: g.size.height * spot.y)
                }
            }
            .frame(width: MapSpot.size.width, height: MapSpot.size.height)
            .clipShape(.rect(cornerRadius: 14))
            .accessibilityLabel("Map of this part of the trip")
    }
}

private struct StepButton: View {
    var status: Status
    var accent: Color
    var body: some View {
        if let b = status.button {
            Button(intent: NextStepIntent()) { Text(b).font(.footnote.weight(.semibold)).lineLimit(1).fixedSize().foregroundStyle(.black).padding(.horizontal, 12).padding(.vertical, 6) }
                .buttonStyle(.plain).background(accent, in: .capsule)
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
            Image(systemName: symbol).font(.title2.weight(.semibold)).foregroundStyle(.white)
            Spacer()
            Text(name).font(.headline).foregroundStyle(.white)
            Text("Leave now").font(.footnote).foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
