import SwiftUI

@main
struct ReSoundApp: App {
    @State private var session = AppSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(session.player)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .task {
                    await session.restore()
                }
        }
    }
}
