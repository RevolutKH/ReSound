import SwiftUI

/// Struttura principale: schede in basso, mini-player sopra le schede,
/// player a schermo intero che si apre dal mini-player.
struct MainTabView: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        @Bindable var player = player

        TabView {
            HomeView()
                .withMiniPlayer()
                .tabItem { Label("Home", systemImage: "house.fill") }

            LibraryView()
                .withMiniPlayer()
                .tabItem { Label("Libreria", systemImage: "square.stack.fill") }

            SearchView()
                .withMiniPlayer()
                .tabItem { Label("Cerca", systemImage: "magnifyingglass") }
        }
        .sheet(isPresented: $player.showFullPlayer) {
            NowPlayingView()
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(32)
        }
    }
}

private struct MiniPlayerInset: ViewModifier {
    @Environment(PlayerController.self) private var player

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                MiniPlayerBar()
                    .animation(.spring(response: 0.4, dampingFraction: 0.85),
                               value: player.currentSong == nil)
            }
    }
}

extension View {
    func withMiniPlayer() -> some View {
        modifier(MiniPlayerInset())
    }
}
