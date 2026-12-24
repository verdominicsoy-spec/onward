import SwiftUI

@main
struct OnwardApp: App {
    @State private var session = Session()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .preferredColorScheme(.dark)
                .tint(Look.accent)
                .onOpenURL { url in
                    if url.host() == "home" { session.goTo(session.memory.home, orAsk: .home) }
                    if url.host() == "work" { session.goTo(session.memory.work, orAsk: .work) }
                }
        }
    }
}
