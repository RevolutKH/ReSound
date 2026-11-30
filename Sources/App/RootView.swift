import SwiftUI

/// Decide cosa mostrare: caricamento, login oppure l'app.
struct RootView: View {
    @Environment(AppSession.self) private var session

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
