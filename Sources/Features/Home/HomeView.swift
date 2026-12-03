import SwiftUI

struct HomeView: View {
    /// Il tasto PODCAST porta alla scheda Podcast.
    var openPodcasts: () -> Void = {}
    /// La Home è la scheda visibile? Se no, il pannello LED si ferma (non consuma).
    var isVisible: Bool = true

    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player
    @Environment(PodcastStore.self) private var podcasts
    @Environment(SlowRoom.self) private var slow
    /// La leva della sala d'ascolto è scoperta (i MIX sono scorsi via)?
    @State private var leverShown = false

    @State private var recent: [Album] = []
    @State private var newest: [Album] = []
    @State private var frequent: [Album] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showAccount = false
    @State private var loadingMix: Mix?
    /// Hai scorso giù? Sotto l'ora compare il fondo pieno. Cambia solo quando passi la soglia,
    /// così scorrere non ricalcola tutta la pagina a ogni movimento del dito.
    @State private var scrolledDown = false

    enum Mix { case mostPlayed, radio, rediscover, moment }

    /// Mattina, pomeriggio, sera o notte: cambia il mix in cima e l'ordine del resto.
    private var moment: DayMoment { DayMoment.now() }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ledHeader

                    if let errorMessage {
                        ErrorBanner(message: errorMessage) {
                            Task { await load() }
                        }
                        .padding(.horizontal, 20)
                    }

                    SlowMixZone(revealed: $leverShown, leverKey: slow.isOpen, onEnter: { splitY in
                        // La Home si apre in due ante attorno alla leva e sotto c'è la sala.
                        Doors.open(splitAt: splitY)
                        slow.enter(player: player, leverY: splitY)
                    }) {
                        mixGrid
                    }

                    if isLoading && recent.isEmpty && newest.isEmpty && frequent.isEmpty {
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity, minHeight: 120)
                    }

                    ForEach(shelfOrder, id: \.self) { shelf in
                        switch shelf {
                        case .recent: AlbumShelf(title: "Ascoltati di recente", albums: recent)
                        case .newest: AlbumShelf(title: "Aggiunti di recente", albums: newest)
                        case .frequent: AlbumShelf(title: "I più ascoltati", albums: frequent)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .deckClearance()
            .scrollIndicators(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) {
                // Sotto l'ora: trasparente sul pannello LED, fondo pieno quando scorri giù.
                Color.clear
                    .frame(height: 0)
                    .background(Theme.background.opacity(scrolledDown ? 1 : 0)
                        .ignoresSafeArea(edges: .top))
                    .animation(.easeOut(duration: 0.2), value: scrolledDown)
                    .allowsHitTesting(false)
            }
            .toolbar(.hidden, for: .navigationBar)
            .musicDestinations()
            .sheet(isPresented: $showAccount) {
                SettingsView()
                    .presentationDragIndicator(.visible)
            }
            .refreshable { await load() }
            .onChange(of: slow.isOpen) { _, open in
                guard !open else { return }
                // Si torna alla Home normale: i MIX al loro posto, la leva nascosta e pronta.
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) { leverShown = false }
            }
            .task {
                if recent.isEmpty && newest.isEmpty && frequent.isEmpty {
                    await load()
                }
            }
        }
    }

    // MARK: - Pannello LED in alto: ora, saluto grande, riprendi

    private var ledHeader: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                TimelineView(.everyMinute) { context in
                    // L'orologio usa i due punti del logo: LED verde e arancio.
                    let parts = Self.clock(context.date).split(separator: ":")
                    HStack(spacing: 4) {
                        Text(parts.first.map(String.init) ?? "")
                        VStack(spacing: 2.5) {
                            RoundedRectangle(cornerRadius: 1).fill(Theme.ledGreen).frame(width: 3.5, height: 3.5)
                                .shadow(color: Theme.ledGreen, radius: 2)
                            RoundedRectangle(cornerRadius: 1).fill(Theme.accent).frame(width: 3.5, height: 3.5)
                                .shadow(color: Theme.accent, radius: 2)
                        }
                        Text(parts.count > 1 ? String(parts[1]) : "")
                    }
                    .font(.doto(13, black: true))
                    .tracking(2)
                    .foregroundStyle(Theme.ink.opacity(0.85))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.clock(context.date))
                }
                Spacer()
                HardKey(size: 48, accessibilityLabel: "Impostazioni e profili", action: { showAccount = true }) {
                    Text(String((session.client?.credentials.username ?? "?").prefix(1)).uppercased())
                        .font(.doto(19, black: true))
                }
            }

            Text(session.greeting ?? " ")
                .font(.doto(42, black: true))
                .foregroundStyle(Theme.ink)
                .shadow(color: .white.opacity(0.45), radius: 12)
                .shadow(color: .black.opacity(0.4), radius: 0, y: 2)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.easeOut(duration: 0.3), value: session.greeting)
                .accessibilityAddTraits(.isHeader)

            if let song = player.currentSong {
                Button {
                    player.showFullPlayer = true
                } label: {
                    HStack(spacing: 12) {
                        ArtworkImage(song: song, size: 160, cornerRadius: 12)
                            .frame(width: 56, height: 56)
                            .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.5)).offset(y: 4))
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                LED(on: player.isPlaying, color: Theme.ledRed, size: 6)
                                Text(player.isPlaying ? "IN ASCOLTO" : "RIPRENDI DA")
                                    .font(.doto(10, black: true))
                                    .tracking(1.5)
                                    .foregroundStyle(Theme.ink.opacity(0.8))
                            }
                            Text([song.title, song.artist].compactMap { $0 }.joined(separator: " · "))
                                .font(.doto(16, black: true))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
        .background(alignment: .top) {
            // Lo stesso pannello a LED del player, con i colori dell'ultimo brano; sfuma nel fondo.
            LiveBackground(palette: player.palette, bpm: player.effectiveBPM,
                           isPlaying: player.isPlaying && isVisible && !player.showFullPlayer && !showAccount,
                           energy: { player.currentEnergy() })
                .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                             .init(color: .black, location: 0.6),
                                             .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .padding(.bottom, -40)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.frame(in: .scrollView).minY < -60
        } action: { value in
            scrolledDown = value
        }
    }

    private static func clock(_ date: Date) -> String {
        let days = ["DOM", "LUN", "MAR", "MER", "GIO", "VEN", "SAB"]
        let calendar = Calendar(identifier: .gregorian)
        let weekday = days[calendar.component(.weekday, from: date) - 1]
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return "\(weekday) \(formatter.string(from: date))"
    }

    // MARK: - Mix: quattro tasti uguali con il loro LED

    private var mixGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("MIX · \(moment.label)")
                .font(.doto(13, black: true))
                .tracking(2)
                .foregroundStyle(Theme.textSecondary)
            // In cima, largo: il mix pensato per questo momento della giornata.
            MixKey(title: moment.mixTitle, subtitle: moment.mixSubtitle, systemImage: moment.mixIcon,
                   led: Theme.accent, isLoading: loadingMix == .moment) { play(.moment) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(keyOrder, id: \.self) { key in
                    mixKey(key)
                }
            }
        }
    }

    private enum MixSlot: Hashable { case mostPlayed, radio, rediscover, podcast }
    private enum Shelf: Hashable { case recent, newest, frequent }

    /// Mattina: prima i podcast e la radio; pomeriggio la radio; sera e notte i ricordi.
    private var keyOrder: [MixSlot] {
        switch moment {
        case .morning: return [.podcast, .radio, .mostPlayed, .rediscover]
        case .afternoon: return [.radio, .mostPlayed, .rediscover, .podcast]
        case .evening: return [.rediscover, .mostPlayed, .radio, .podcast]
        case .night: return [.rediscover, .radio, .mostPlayed, .podcast]
        }
    }

    /// Mattina: le novità; sera: i tuoi classici.
    private var shelfOrder: [Shelf] {
        switch moment {
        case .morning: return [.newest, .recent, .frequent]
        case .afternoon: return [.recent, .newest, .frequent]
        case .evening, .night: return [.frequent, .recent, .newest]
        }
    }

    @ViewBuilder
    private func mixKey(_ slot: MixSlot) -> some View {
        switch slot {
        case .mostPlayed:
            MixKey(title: "PIÙ ASCOLTATI", subtitle: "50 brani · ogni giorno", systemImage: "chart.line.uptrend.xyaxis",
                   led: Theme.accent, isLoading: loadingMix == .mostPlayed) { play(.mostPlayed) }
        case .radio:
            MixKey(title: "RADIO INFINITA", subtitle: radioSubtitle, systemImage: "infinity",
                   led: Theme.ledRed, isLoading: loadingMix == .radio) { play(.radio) }
        case .rediscover:
            MixKey(title: "RISCOPRI", subtitle: "artisti che non senti da un po'", systemImage: "arrow.counterclockwise",
                   led: nil, isLoading: loadingMix == .rediscover) { play(.rediscover) }
        case .podcast:
            MixKey(title: "PODCAST", subtitle: podcastSubtitle, systemImage: "mic",
                   led: podcasts.newForPlayback.isEmpty ? nil : Theme.accent, isLoading: false) {
                // Fa partire le nuove puntate, dalla meno recente; se non ce ne sono, apre la scheda.
                let songs = podcasts.newForPlaybackSongs
                if songs.isEmpty {
                    openPodcasts()
                } else {
                    player.play(songs)
                    player.showFullPlayer = true
                }
            }
        }
    }

    private var radioSubtitle: String {
        if let artist = player.currentSong?.artist, !(player.currentSong?.isPodcast ?? false) { return "da \(artist)" }
        return "da chi ascolti di più"
    }

    private var podcastSubtitle: String {
        let count = podcasts.newForPlayback.count
        if podcasts.podcasts.isEmpty { return "aggiungine uno" }
        return count == 0 ? "tutto ascoltato" : (count == 1 ? "riproduci 1 puntata" : "riproduci \(count) puntate")
    }

    private func play(_ mix: Mix) {
        guard loadingMix == nil, let client = session.client else { return }
        loadingMix = mix
        Task {
            defer { loadingMix = nil }
            do {
                let songs: [Song]
                switch mix {
                case .mostPlayed: songs = try await Mixes.mostPlayed(client: client)
                case .radio: songs = try await Mixes.radio(client: client, seedArtistId: player.currentSong?.artistId)
                case .rediscover: songs = try await Mixes.rediscover(client: client)
                case .moment:
                    switch moment {
                    case .morning: songs = try await Mixes.wakeUp(client: client)
                    case .afternoon: songs = try await Mixes.discoveries(client: client)
                    case .evening: songs = try await Mixes.calm(client: client, night: false)
                    case .night: songs = try await Mixes.calm(client: client, night: true)
                    }
                }
                guard !songs.isEmpty else { return }
                player.play(songs)
                player.showFullPlayer = true
            } catch {
                Haptics.play(.error)
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Dati

    private func load(retry: Bool = true) async {
        guard let client = session.client else { return }
        isLoading = true
        errorMessage = nil
        do {
            async let r = client.albumList(type: "recent")
            async let n = client.albumList(type: "newest")
            async let f = client.albumList(type: "frequent")
            let (recentAlbums, newestAlbums, frequentAlbums) = try await (r, n, f)
            withAnimation(.easeOut(duration: 0.3)) {
                recent = recentAlbums
                newest = newestAlbums
                frequent = frequentAlbums
            }
            pickGreetingIfNeeded()
        } catch {
            if session.greeting == nil {
                session.greeting = Greetings.pick(frequentArtists: [], forgottenArtists: [], genres: [])
            }
            // Un intoppo di rete (es. mentre scarica i brani in anticipo): si riprova da soli una volta.
            if retry {
                isLoading = false
                try? await Task.sleep(for: .seconds(4))
                await load(retry: false)
                return
            }
            // L'avviso compare solo se la Home è vuota: se ci sono già album, non serve allarmare.
            if recent.isEmpty && newest.isEmpty && frequent.isEmpty {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }

    private func pickGreetingIfNeeded() {
        guard session.greeting == nil else { return }
        let frequentArtists = Array(Set(frequent.compactMap(\.artist)))
        let recentArtists = Set(recent.compactMap(\.artist))
        let forgotten = Array(Set(newest.compactMap(\.artist) + frequentArtists).subtracting(recentArtists))
        let genres = Array(Set((frequent + recent).compactMap(\.genre).filter { !$0.isEmpty }))
        session.greeting = Greetings.pick(frequentArtists: frequentArtists, forgottenArtists: forgotten, genres: genres)
    }
}

/// Tasto "mix": tutti della stessa misura, icona e LED in alto, nome in basso.
struct MixKey: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let led: Color?
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Image(systemName: systemImage)
                        .font(.system(size: 18, weight: .bold))
                    Spacer()
                    LED(on: led != nil, color: led ?? Theme.accent, size: 7)
                }
                Spacer(minLength: 6)
                Text(title)
                    .font(.doto(14, black: true))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.doto(10))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay {
                if isLoading { ProgressView().tint(.white) }
            }
        }
        .buttonStyle(HardKeyStyle(kind: .dark, haptic: .medium, cornerRadius: 18))
        .frame(height: 82)
        .accessibilityLabel("\(title), \(subtitle)")
    }
}

/// Riga orizzontale di album con titolo.
struct AlbumShelf: View {
    let title: String
    let albums: [Album]

    var body: some View {
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.doto(18, black: true))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 20)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(albums) { album in
                            NavigationLink(value: album) {
                                AlbumCard(album: album)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }
}

struct AlbumCard: View {
    let album: Album
    var width: CGFloat = 140

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkImage(coverArt: album.coverArt, size: 300, cornerRadius: 14)
                .frame(width: width, height: width)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.black.opacity(0.5))
                        .offset(y: 5)
                )

            Text(album.name)
                .font(.doto(13, black: true))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .padding(.top, 4)

            Text(album.artist ?? "")
                .font(.doto(12))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
    }
}

/// Effetto "pressione" quando tocchi una copertina.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(y: configuration.isPressed ? 3 : 0)
            .animation(.spring(duration: 0.18), value: configuration.isPressed)
    }
}

struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            LED(on: true, color: Color(hex: 0xFF5C5C), size: 7)
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                if let retry {
                    Button("RIPROVA", action: retry)
                        .font(.doto(13, black: true))
                }
            }
            Spacer(minLength: 0)
        }
        .font(.doto(13))
        .foregroundStyle(Color(hex: 0xFFB4B4))
        .padding(14)
        .recessed(cornerRadius: 14)
    }
}
