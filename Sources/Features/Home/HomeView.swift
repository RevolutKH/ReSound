import SwiftUI

struct HomeView: View {
    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player

    @State private var recent: [Album] = []
    @State private var newest: [Album] = []
    @State private var frequent: [Album] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showAccount = false
    @State private var loadingMix: Mix?

    enum Mix { case mostPlayed, radio, favorites }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                        .padding(.horizontal, 20)

                    if let errorMessage {
                        ErrorBanner(message: errorMessage) {
                            Task { await load() }
                        }
                        .padding(.horizontal, 20)
                    }

                    mixSection
                        .padding(.horizontal, 20)

                    if isLoading && recent.isEmpty && newest.isEmpty && frequent.isEmpty {
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity, minHeight: 120)
                    }

                    AlbumShelf(title: "Ascoltati di recente", albums: recent)
                    AlbumShelf(title: "Aggiunti di recente", albums: newest)
                    AlbumShelf(title: "I più ascoltati", albums: frequent)
                }
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .musicDestinations()
            .sheet(isPresented: $showAccount) {
                AccountSheet()
                    .presentationDetents([.medium, .large])
            }
            .refreshable { await load() }
            .task {
                if recent.isEmpty && newest.isEmpty && frequent.isEmpty {
                    await load()
                }
            }
        }
    }

    // MARK: - Intestazione con saluto

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                TimelineView(.everyMinute) { context in
                    Text(Self.clock(context.date))
                        .font(.doto(13, black: true))
                        .tracking(2)
                        .foregroundStyle(Theme.textSecondary)
                }
                Text(session.greeting ?? " ")
                    .font(.doto(30, black: true))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .animation(.easeOut(duration: 0.3), value: session.greeting)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            HardKey(accessibilityLabel: "Account e profilo", action: { showAccount = true }) {
                Text(String((session.client?.credentials.username ?? "?").prefix(1)).uppercased())
                    .font(.doto(20, black: true))
            }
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

    // MARK: - Mix

    private var mixSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mix per te")
                .font(.doto(18, black: true))
                .foregroundStyle(Theme.ink)
            HStack(alignment: .top, spacing: 12) {
                MixTile(colors: KeyColors(top: Color(hex: 0xFF8A3D), bottom: Color(hex: 0xFF3D6E),
                                          edge: Color(hex: 0x7B1F45), glow: Color(hex: 0xFF3D6E)),
                        isLoading: loadingMix == .mostPlayed,
                        accessibilityLabel: "I tuoi più ascoltati") {
                    play(.mostPlayed)
                } content: {
                    Text("50").font(.doto(40, black: true)).opacity(0.85)
                    Spacer(minLength: 6)
                    Text("I tuoi più ascoltati").font(.doto(18, black: true))
                    Text("Aggiornato ogni giorno").font(.doto(11)).opacity(0.8)
                }
                .frame(height: 236)

                VStack(spacing: 12) {
                    MixTile(colors: nil, isLoading: loadingMix == .radio, accessibilityLabel: "Radio infinita") {
                        play(.radio)
                    } content: {
                        HStack(spacing: 6) {
                            LED(on: true, color: Color(hex: 0x5EEAD4), size: 6)
                            Text("LIVE").font(.doto(11, black: true)).foregroundStyle(Color(hex: 0x5EEAD4))
                        }
                        Spacer(minLength: 4)
                        Text("Radio infinita").font(.doto(16, black: true))
                    }
                    .frame(height: 112)

                    MixTile(colors: KeyColors(top: Color(hex: 0x3A86FF), bottom: Color(hex: 0x3C2A8C),
                                              edge: Color(hex: 0x1D1550), glow: Color(hex: 0x3A86FF), ink: Theme.ink),
                            isLoading: loadingMix == .favorites,
                            accessibilityLabel: "Dai tuoi artisti preferiti") {
                        play(.favorites)
                    } content: {
                        Text("ARTISTI").font(.doto(11, black: true)).opacity(0.85)
                        Spacer(minLength: 4)
                        Text("Dai tuoi artisti preferiti").font(.doto(16, black: true))
                    }
                    .frame(height: 112)
                }
            }
        }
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
                case .favorites: songs = try await Mixes.favorites(client: client)
                }
                guard !songs.isEmpty else { return }
                player.play(songs)
                player.showFullPlayer = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Dati

    private func load() async {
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
            errorMessage = error.localizedDescription
            if session.greeting == nil {
                session.greeting = Greetings.pick(frequentArtists: [], forgottenArtists: [], genres: [])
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

/// Riquadro "mix": è un tasto grande, si preme come gli altri.
struct MixTile<Content: View>: View {
    let colors: KeyColors?
    let isLoading: Bool
    let accessibilityLabel: String
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                content()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(16)
            .overlay {
                if isLoading { ProgressView().tint(colors == nil ? .white : .black) }
            }
        }
        .buttonStyle(HardKeyStyle(kind: colors.map { HardKeyStyle.Kind.hot($0) } ?? HardKeyStyle.Kind.dark, haptic: .medium, cornerRadius: 24))
        .accessibilityLabel(accessibilityLabel)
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

/// Info sul server e pulsante per uscire.
struct AccountSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var player = player
        NavigationStack {
            List {
                Section("Riproduzione") {
                    HStack {
                        Text("Crossfade")
                        Spacer()
                        Text(player.crossfadeSeconds == 0 ? "OFF" : "\(Int(player.crossfadeSeconds)) S")
                            .font(.doto(15, black: true))
                            .foregroundStyle(Theme.accent)
                    }
                    Slider(value: $player.crossfadeSeconds, in: 0...12, step: 1)
                        .tint(Theme.accent)
                        .accessibilityLabel("Durata del crossfade")
                        .accessibilityValue(player.crossfadeSeconds == 0 ? "spento" : "\(Int(player.crossfadeSeconds)) secondi")
                }
                Section("Server") {
                    LabeledContent("Tipo", value: serverName)
                    LabeledContent("Utente", value: session.client?.credentials.username ?? "-")
                    LabeledContent("Indirizzo", value: session.client?.credentials.url.absoluteString ?? "-")
                }
                Section {
                    Button("Esci", role: .destructive) {
                        dismiss()
                        session.logout()
                    }
                }
            }
            .font(.doto(15))
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var serverName: String {
        guard let info = session.serverInfo else { return "non raggiungibile" }
        let name = (info.type ?? "subsonic").capitalized
        if let version = info.serverVersion { return "\(name) \(version)" }
        return name
    }
}
