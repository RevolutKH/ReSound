import SwiftUI

/// Decide cosa mostrare: caricamento, login oppure l'app.
struct RootView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            switch session.state {
            case .checking:
                SplashView()
            case .loggedOut:
                LoginView()
                    .transition(.opacity)
            case .loggedIn:
                MainTabView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: session.state)
        .onChange(of: scenePhase) { _, phase in
            // App in secondo piano o chiusa: si salva subito il punto del podcast.
            if phase == .active {
                // Se nel frattempo hai ascoltato da un altro dispositivo, riprendi da lì.
                if session.state == .loggedIn { Task { await session.player.restoreFromServer() } }
            } else {
                session.player.savePodcastPosition()
                session.player.saveQueueOnLeaving()
            }
        }
    }
}

struct SplashView: View {
    var body: some View {
        ZStack {
            Theme.backgroundGradient.ignoresSafeArea()
            LogoMark(size: 64)
        }
    }
}
