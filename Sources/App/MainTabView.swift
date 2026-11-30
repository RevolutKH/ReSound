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

/// Struttura principale: schede di iOS con la loro barra nascosta,
/// e al suo posto il nostro modulo (mini-player + 5 tasti).
struct MainTabView: View {
    @Environment(PlayerController.self) private var player
    @State private var tab: AppTab = .home
    @State private var deckHeight: CGFloat = 90

    var body: some View {
        @Bindable var player = player

        TabView(selection: $tab) {
            ForEach(AppTab.allCases, id: \.self) { item in
                screen(for: item)
                    // Lascia spazio in fondo: l'ultima riga non finisce sotto il modulo.
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        Color.clear.frame(height: deckHeight + 16)
                    }
                    .toolbar(.hidden, for: .tabBar)
                    .tag(item)
            }
        }
        .overlay(alignment: .bottom) {
            BottomDeck(tab: $tab)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    deckHeight = height
                }
                .background(alignment: .bottom) {
                    // Il contenuto che scorre sfuma dietro al modulo, anche ai lati.
                    LinearGradient(colors: [Theme.background.opacity(0), Theme.background],
                                   startPoint: .top, endPoint: .center)
                        .padding(.top, -30)
                        .ignoresSafeArea(edges: .bottom)
                        .allowsHitTesting(false)
                }
        }
        .fullScreenCover(isPresented: $player.showFullPlayer) {
            NowPlayingView()
                .presentationBackground(.clear)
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
