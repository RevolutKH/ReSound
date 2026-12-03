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
    @Environment(AppSession.self) private var session
    @State private var tab: AppTab = .home
    @State private var deckHeight: CGFloat = 90
    /// Sala d'ascolto «Slow»: zona a parte, sopra a tutto.
    @State private var slow = SlowRoom()
    @AppStorage(AppSettings.Keys.tilt) private var tiltSetting = true
    @Environment(\.scenePhase) private var scenePhase
    /// Lega la copertina del mini-player al player a schermo intero (zoom).
    @Namespace private var playerZoom

    var body: some View {
        ZStack {
            TabView(selection: $tab) {
                ForEach(AppTab.allCases, id: \.self) { item in
                    screen(for: item)
                        // Ogni lista lascia in fondo lo spazio del modulo (vedi deckClearance).
                        .environment(\.deckInset, deckHeight + 20)
                        .toolbar(.hidden, for: .tabBar)
                        .tag(item)
                }
            }
            .overlay(alignment: .bottom) {
                BottomDeck(tab: $tab)
                    .environment(\.playerZoomNamespace, playerZoom)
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
            // Sotto la sala l'app resta ferma e invisibile: niente lavoro inutile.
            .environment(\.roomCovers, slow.isOpen)
            .opacity(slow.isOpen ? 0 : 1)

            if slow.isOpen {
                SlowRoomView()
                    .zIndex(10)
            }
        }
        .environment(slow)
        .onChange(of: slow.isOpen) { _, open in
            if !open { tab = .home }
        }
        .fullScreenCover(isPresented: Binding(get: { player.showFullPlayer && !slow.isOpen },
                                              set: { player.showFullPlayer = $0 })) {
            NowPlayingView()
                .presentationBackground(.clear)
                .playerZoomDestination(playerZoom)
        }
        .onChange(of: session.podcastToOpen) { _, podcast in
            if podcast != nil { tab = .podcast }
        }
        // Riflessi al movimento: il giroscopio lavora solo con l'app aperta e l'opzione attiva.
        .onAppear { TiltSensor.shared.update(enabled: tiltSetting && scenePhase == .active) }
        .onChange(of: tiltSetting) { _, on in TiltSensor.shared.update(enabled: on && scenePhase == .active) }
        .onChange(of: scenePhase) { _, phase in TiltSensor.shared.update(enabled: tiltSetting && phase == .active) }
    }

    @ViewBuilder
    private func screen(for item: AppTab) -> some View {
        switch item {
        case .library: LibraryView()
        case .radio: RadioView()
        case .home: HomeView(openPodcasts: { tab = .podcast }, isVisible: tab == .home)
        case .podcast: PodcastsView()
        case .search: SearchView()
        }
    }
}

