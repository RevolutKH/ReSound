import SwiftUI

/// Le cinque sezioni della barra in basso.
enum AppTab: Hashable, CaseIterable {
    case library, radio, home, podcast, search

    var title: String {
        switch self {
        case .library: return "LIBRERIA"
        case .radio: return "RADIO"
        case .home: return "HOME"
        case .podcast: return "PODCAST"
        case .search: return "CERCA"
        }
    }

    var accessibilityName: String {
        switch self {
        case .library: return "Libreria"
        case .radio: return "Radio"
        case .home: return "Home"
        case .podcast: return "Podcast"
        case .search: return "Cerca"
        }
    }

    var icon: DeckIcon {
        switch self {
        case .library: return .library
        case .radio: return .radio
        case .home: return .home
        case .podcast: return .podcast
        case .search: return .search
        }
    }
}

/// Struttura principale: le sezioni restano tutte "vive" (non perdono la posizione),
/// e in basso c'è un unico modulo con mini-player e tasti.
struct MainTabView: View {
    @Environment(PlayerController.self) private var player
    @State private var tab: AppTab = .home

    var body: some View {
        @Bindable var player = player

        ZStack {
            ForEach(AppTab.allCases, id: \.self) { item in
                screen(for: item)
                    .opacity(tab == item ? 1 : 0)
                    .allowsHitTesting(tab == item)
                    .accessibilityHidden(tab != item)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomDeck(tab: $tab)
        }
        .sheet(isPresented: $player.showFullPlayer) {
            NowPlayingView()
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(32)
        }
    }

    @ViewBuilder
    private func screen(for item: AppTab) -> some View {
        switch item {
        case .library: LibraryView()
        case .radio: ComingSoonView(title: "Radio", text: "LA SINTONIA ARRIVA CON LA FASE 2")
        case .home: HomeView()
        case .podcast: ComingSoonView(title: "Podcast", text: "I PODCAST ARRIVANO CON LA FASE 2")
        case .search: SearchView()
        }
    }
}

/// Segnaposto per le sezioni non ancora pronte.
struct ComingSoonView: View {
    let title: String
    let text: String

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                LED(on: true, size: 10)
                Text(text)
                    .font(.doto(16, black: true))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(30)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(title)
        }
    }
}
