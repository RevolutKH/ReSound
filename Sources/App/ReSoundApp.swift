import SwiftUI

@main
struct ReSoundApp: App {
    @State private var session = AppSession()

    init() {
        AppearanceSetup.apply()
        _ = NetworkMonitor.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(session.player)
                .environment(session.radioPresets)
                .environment(session.podcastStore)
                .font(.doto(15))
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .task {
                    await session.restore()
                }
        }
    }
}
