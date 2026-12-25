import Foundation

/// What changed, newest first. Raise the number in Config/Version.xcconfig and add an entry here with every update.
enum News {
    struct Entry: Identifiable { var version: String, name: String, points: [String]; var id: String { version } }

    static let log = [
        Entry(version: "0.3.0", name: "All in", points: [
            "Classic has the curved card too, with your progress running along its edge in light",
            "Classic: glass edges, a glowing route that draws itself, and pins that drop in",
            "Museum: real paper grain, cut-paper cards, and pieces that settle into place",
            "The loading line glides down and becomes the top of the card",
            "A proper moment when you arrive",
            "No more buses on Christmas Day that aren't really running",
        ]),
        Entry(version: "0.2.9", name: "Right on time", points: [
            "Walking turns are called at the turn itself. They used to come one turn early",
            "Turns onto a sidewalk or path now say which street, or name something you can see",
            "Two turns close together are said in one go",
            "The map follows you and turns to face the way you're heading",
        ]),
        Entry(version: "0.2.8", name: "Bigger map", points: [
            "The lock screen map fills the whole card and follows you street by street",
            "Zoom out to see the whole step, or back in, without unlocking",
        ]),
        Entry(version: "0.2.7", name: "Quiet days", points: [
            "Says why when there's nothing to ride, like on Christmas Day",
            "Skips rides that are mostly walking, and shows the walk when nothing beats it",
            "Walking minutes match the total",
        ]),
        Entry(version: "0.2.6", name: "Late buses", points: [
            "If GPS drops while your bus is late, it notices you're still at the stop once GPS is back",
            "After a gap in GPS, the stop count goes back to where you really are",
            "Catch an earlier bus and your arrival time moves up too",
            "With weak signal, it tells you sooner instead of searching on",
            "More room on the start screen with large text",
        ]),
        Entry(version: "0.2.5", name: "Made to fit", points: [
            "Cards follow the curve of your screen, and tuck into the corner by your thumb when unfolded",
            "Searching from a station platform finds the buses outside too, not just trains",
            "Bus names around Coventry and Birmingham are shown in full",
            "Routes that leave sooner but get there later are gone",
            "Tries again by itself when a search gets dropped",
            "The Dynamic Island shows the countdown on one line",
            "The Classic map centres on you when a trip starts, not under the card",
            "More search results fit while you type with the phone folded",
        ]),
        Entry(version: "0.2.4", name: "Live times", points: [
            "Tube and London bus times are live now, and your trip moves to the next one you can catch",
            "See delays on London lines before you pick a route and on the way",
            "Horizon warns you when you're about to miss a train",
            "In the museum style the card's top edge is the horizon, and your dot walks along it",
            "Museum maps have blue water and green parks",
            "The compass and location button sit under the clock, folded or not",
            "All steps shows more steps when folded",
            "Getting on an earlier Tube or bus counts down to the right time",
        ]),
        Entry(version: "0.2.3", name: "Steady", points: [
            "Fixed a freeze when you wrote a note or typed with the classic style on",
            "Trips and alerts that aren't today say which day they are",
            "Trips with lots of changes no longer push the card off the screen",
            "The map finds you again after you fold or unfold",
            "Search tells you when it finds nothing",
            "Arrival time and buttons stay readable with very large text",
        ]),
        Entry(version: "0.2.2", name: "Right platform", points: [
            "See your platform when you pick a route, on the way there and in the steps",
            "Tube and DLR platforms too, live from TfL",
            "Spotted something to change? Tap the pencil on any card, or tell Siri \"Add a note in Horizon\"",
            "Smoother changes between steps, and a small tap you can feel",
        ]),
        Entry(version: "0.2.1", name: "Clear view", points: [
            "The museum style has its own map now, printed in one ink, light or dark",
            "The lock screen matches the museum style too",
            "New route shows when it's looking, and tells you on screen how it went",
            "Fixed the map turning solid peach in the museum style",
            "Uses a natural voice as soon as you download one, and lets you pick which in Settings",
        ]),
        Entry(version: "0.2", name: "Room to move", points: [
            "End route has its own button, and asks first",
            "Tapped too soon? Undo takes you back a step",
            "See how long until you need to leave, and get an alert when it's time",
            "Share when you'll arrive",
            "Save places you go often, and remove ones you don't",
            "The card and the map no longer cover each other's best bits",
            "12-hour times everywhere",
            "Make it yours in Settings: pick an accent, or switch to the paper and clay museum style, light or dark",
            "Onward is now called Horizon, with a new icon",
            "A map of each part of your trip on the lock screen",
            "Something nicer than a black screen while it opens",
            "Unfolded, the card sits by your right thumb",
        ]),
        Entry(version: "0.1", name: "First ride", points: [
            "Plan trips across the UK by train, bus, tram and on foot, in whatever mix you like",
            "One voice takes you the whole way, including when to get off",
            "Follow your trip on the lock screen and in the Dynamic Island",
            "Works without signal once a trip has started",
        ]),
    ]

    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? log[0].version }

    /// Apps signed with a free account stop opening after a week. Your Mac renews it before then.
    static var expires: Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let a = data.range(of: Data("<plist".utf8)), let b = data.range(of: Data("</plist>".utf8)),
              let plist = try? PropertyListSerialization.propertyList(from: data[a.lowerBound..<b.upperBound], format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }
}
