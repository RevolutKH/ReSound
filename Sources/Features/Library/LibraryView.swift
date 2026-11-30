import SwiftUI

enum LibrarySection: Hashable {
    case artists, albums, songs, playlists, favorites
}

struct LibraryView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    link("Artisti", icon: "music.mic", section: .artists)
                    link("Album", icon: "square.stack", section: .albums)
                    link("Brani", icon: "music.note", section: .songs)
                    link("Playlist", icon: "music.note.list", section: .playlists)
                    link("Preferiti", icon: "heart", section: .favorites)
                }
                .listRowBackground(Color.white.opacity(0.06))
            }
            .deckClearance()
            .darkListStyle()
            .navigationTitle("Libreria")
            .navigationDestination(for: LibrarySection.self) { section in
                switch section {
                case .artists: ArtistsView()
                case .albums: AlbumsView()
                case .songs: SongsView()
                case .playlists: PlaylistsView()
                case .favorites: FavoritesView()
                }
            }
            .musicDestinations()
        }
    }

    private func link(_ title: String, icon: String, section: LibrarySection) -> some View {
        NavigationLink(value: section) {
            Label {
                Text(title)
                    .font(.doto(20, black: true))
                    .foregroundStyle(Theme.ink)
            } icon: {
                Image(systemName: icon)
                    .foregroundStyle(Theme.accent)
            }
            .padding(.vertical, 6)
        }
    }
}

// MARK: - Artisti

struct ArtistsView: View {
    @Environment(AppSession.self) private var session

    @State private var indexes: [ArtistIndex] = []
    @State private var query = ""
    @State private var errorMessage: String?
    @State private var isLoading = true

    private var filtered: [ArtistIndex] {
        guard !query.isEmpty else { return indexes }
        return indexes.compactMap { index in
            let matches = (index.artist ?? []).filter { $0.name.localizedCaseInsensitiveContains(query) }
            return matches.isEmpty ? nil : ArtistIndex(name: index.name, artist: matches)
        }
    }

    var body: some View {
        List {
            if let errorMessage {
                ErrorBanner(message: errorMessage) { Task { await load() } }
                    .listRowBackground(Color.clear)
            }
            ForEach(filtered, id: \.name) { index in
                Section(index.name) {
                    ForEach(index.artist ?? []) { artist in
                        NavigationLink(value: artist) {
                            ArtistRow(artist: artist)
                        }
                        .listRowBackground(Color.clear)
                    }
                }
            }
        }
        .deckClearance()
        .listStyle(.plain)
        .darkListStyle()
        .overlay { if isLoading && indexes.isEmpty { ProgressView().tint(.white) } }
        .navigationTitle("Artisti")
        .searchable(text: $query, prompt: "Cerca artista")
        .task { if indexes.isEmpty { await load() } }
        .refreshable { await load() }
    }

    private func load() async {
        guard let client = session.client else { return }
        errorMessage = nil
        do {
            indexes = try await client.artists()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct ArtistDetailView: View {
    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player

    let artist: Artist

    @State private var full: Artist?
    @State private var errorMessage: String?
    @State private var isStartingPlayback = false

    private var shown: Artist { full ?? artist }

    private var albums: [Album] {
        (full?.album ?? []).sorted { ($0.year ?? 0) > ($1.year ?? 0) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 14) {
                    ArtworkImage(coverArt: shown.coverArt ?? albums.first?.coverArt, size: 500, cornerRadius: 90)
                        .frame(width: 180, height: 180)
                        .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
                        .padding(.top, 12)

                    Text(shown.name)
                        .font(.doto(28, black: true))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)

                    if !albums.isEmpty {
                        Text(albums.count == 1 ? "1 album" : "\(albums.count) album")
                            .font(.doto(13))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                HStack(spacing: 14) {
                    PillButton(title: "Casuale", icon: "shuffle", filled: true) {
                        Task { await playAll(shuffled: true) }
                    }
                    let starred = session.isStarred(id: artist.id, initial: shown.starred)
                    Button {
                        session.toggleStar(artist: shown)
                    } label: {
                        Image(systemName: starred ? "heart.fill" : "heart")
                            .font(.doto(20, black: true))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 50, height: 50)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.white.opacity(0.1)))
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(.horizontal, 20)
                .disabled(albums.isEmpty || isStartingPlayback)
                .opacity(albums.isEmpty ? 0.5 : 1)
                .overlay { if isStartingPlayback { ProgressView().tint(.white) } }

                if let errorMessage {
                    ErrorBanner(message: errorMessage) { Task { await load() } }
                        .padding(.horizontal, 20)
                }

                AlbumGrid(albums: albums)
            }
            .padding(.bottom, 30)
        }
        .deckClearance()
        .background(Theme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task { if full == nil { await load() } }
    }

    private func load() async {
        guard let client = session.client else { return }
        errorMessage = nil
        do {
            let loaded = try await client.artist(id: artist.id)
            withAnimation(.easeOut(duration: 0.25)) { full = loaded }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Carica i brani di tutti gli album dell'artista e li riproduce.
    private func playAll(shuffled: Bool) async {
        guard let client = session.client else { return }
        isStartingPlayback = true
        defer { isStartingPlayback = false }
        let ids = albums.map(\.id)
        let songs: [Song] = await withTaskGroup(of: (Int, [Song]).self) { group in
            for (position, id) in ids.enumerated() {
                group.addTask {
                    let album = try? await client.album(id: id)
                    return (position, album?.song ?? [])
                }
            }
            var results: [(Int, [Song])] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.flatMap { $0.1 }
        }
        guard !songs.isEmpty else { return }
        player.play(songs, shuffled: shuffled)
        player.showFullPlayer = true
    }
}

// MARK: - Album

struct AlbumsView: View {
    @Environment(AppSession.self) private var session

    @State private var albums: [Album] = []
    @State private var sort = "alphabeticalByName"
    @State private var canLoadMore = true
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let pageSize = 60
    private struct SortOption: Hashable {
        let type: String
        let title: String
    }

    private let sorts: [SortOption] = [
        SortOption(type: "alphabeticalByName", title: "Titolo"),
        SortOption(type: "alphabeticalByArtist", title: "Artista"),
        SortOption(type: "newest", title: "Aggiunti di recente"),
        SortOption(type: "recent", title: "Ascoltati di recente"),
        SortOption(type: "frequent", title: "Più ascoltati"),
        SortOption(type: "random", title: "Casuale")
    ]

    var body: some View {
        ScrollView {
            if let errorMessage {
                ErrorBanner(message: errorMessage) { Task { await loadMore() } }
                    .padding(20)
            }
            AlbumGrid(albums: albums) {
                Task { await loadMore() }
            }
            .padding(.top, 8)
            if isLoading {
                ProgressView().tint(.white).padding(30)
            }
        }
        .deckClearance()
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Album")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Ordina", selection: $sort) {
                        ForEach(sorts, id: \.type) { option in
                            Text(option.title).tag(option.type)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
            }
        }
        .task(id: sort) { await reload() }
    }

    private func reload() async {
        albums = []
        canLoadMore = true
        await loadMore()
    }

    private func loadMore() async {
        guard let client = session.client, canLoadMore, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        do {
            let page = try await client.albumList(type: sort, size: pageSize, offset: albums.count)
            albums += page.filter { new in !albums.contains(where: { $0.id == new.id }) }
            canLoadMore = page.count == pageSize && sort != "random"
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Brani

struct SongsView: View {
    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player

    @State private var songs: [Song] = []
    @State private var canLoadMore = true
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let pageSize = 100

    var body: some View {
        List {
            if let errorMessage {
                ErrorBanner(message: errorMessage) { Task { await loadMore() } }
                    .listRowBackground(Color.clear)
            }
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                Button {
                    player.play(songs, startAt: index)
                } label: {
                    SongRow(song: song)
                }
                .listRowBackground(Color.clear)
                .onAppear {
                    if index == songs.count - 1 { Task { await loadMore() } }
                }
            }
            if isLoading {
                ProgressView().tint(.white)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }
        }
        .deckClearance()
        .listStyle(.plain)
        .darkListStyle()
        .navigationTitle("Brani")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await playRandom() }
                } label: {
                    Image(systemName: "shuffle")
                }
            }
        }
        .task { if songs.isEmpty { await loadMore() } }
    }

    private func loadMore() async {
        guard let client = session.client, canLoadMore, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        do {
            let result = try await client.search("", artistCount: 0, albumCount: 0,
                                                 songCount: pageSize, songOffset: songs.count)
            let page = result.song ?? []
            songs += page
            canLoadMore = page.count == pageSize
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func playRandom() async {
        guard let client = session.client,
              let random = try? await client.randomSongs(size: 100),
              !random.isEmpty else { return }
        player.play(random)
        player.showFullPlayer = true
    }
}

// MARK: - Playlist

struct PlaylistsView: View {
    @Environment(AppSession.self) private var session

    @State private var playlists: [Playlist] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let errorMessage {
                ErrorBanner(message: errorMessage) { Task { await load() } }
                    .listRowBackground(Color.clear)
            }
            if !isLoading && playlists.isEmpty && errorMessage == nil {
                EmptyStateView(icon: "music.note.list", text: "Nessuna playlist su Navidrome")
                    .listRowBackground(Color.clear)
            }
            ForEach(playlists) { playlist in
                NavigationLink(value: playlist) {
                    HStack(spacing: 14) {
                        ArtworkImage(coverArt: playlist.coverArt, size: 160, cornerRadius: 8)
                            .frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(playlist.name)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(playlistSubtitle(playlist))
                                .font(.doto(12))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                .listRowBackground(Color.clear)
            }
        }
        .deckClearance()
        .listStyle(.plain)
        .darkListStyle()
        .overlay { if isLoading && playlists.isEmpty { ProgressView().tint(.white) } }
        .navigationTitle("Playlist")
        .task { if playlists.isEmpty { await load() } }
        .refreshable { await load() }
    }

    private func playlistSubtitle(_ playlist: Playlist) -> String {
        var parts: [String] = []
        if let count = playlist.songCount { parts.append(count == 1 ? "1 brano" : "\(count) brani") }
        if let length = Format.longDuration(playlist.duration) { parts.append(length) }
        return parts.joined(separator: " · ")
    }

    private func load() async {
        guard let client = session.client else { return }
        errorMessage = nil
        do {
            playlists = try await client.playlists()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct PlaylistDetailView: View {
    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player

    let playlist: Playlist

    @State private var full: Playlist?
    @State private var errorMessage: String?
    @State private var tint: Color = Theme.purple

    private var songs: [Song] { full?.entry ?? [] }

    var body: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    ArtworkImage(coverArt: playlist.coverArt, size: 600, cornerRadius: 16) { image in
                        if let color = ArtworkColors.backgroundColor(from: image) {
                            withAnimation(.easeInOut(duration: 0.6)) { tint = color }
                        }
                    }
                    .frame(width: 220, height: 220)
                    .shadow(color: .black.opacity(0.5), radius: 20, y: 10)

                    Text(playlist.name)
                        .font(.doto(23, black: true))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)

                    if let comment = (full ?? playlist).comment, !comment.isEmpty {
                        Text(comment)
                            .font(.doto(13))
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }

                    HStack(spacing: 14) {
                        PillButton(title: "Riproduci", icon: "play.fill", filled: true) {
                            player.play(songs)
                            player.showFullPlayer = true
                        }
                        PillButton(title: "Casuale", icon: "shuffle", filled: false) {
                            player.play(songs, shuffled: true)
                            player.showFullPlayer = true
                        }
                    }
                    .disabled(songs.isEmpty)
                    .opacity(songs.isEmpty ? 0.5 : 1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            if let errorMessage {
                ErrorBanner(message: errorMessage) { Task { await load() } }
                    .listRowBackground(Color.clear)
            }

            ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                Button {
                    player.play(songs, startAt: index)
                } label: {
                    SongRow(song: song)
                }
                .listRowBackground(Color.clear)
            }
        }
        .deckClearance()
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(
            ZStack(alignment: .top) {
                Theme.background
                LinearGradient(colors: [tint.opacity(0.9), Theme.background],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 480)
            }
            .ignoresSafeArea()
        )
        .navigationBarTitleDisplayMode(.inline)
        .task { if full == nil { await load() } }
    }

    private func load() async {
        guard let client = session.client else { return }
        errorMessage = nil
        do {
            full = try await client.playlist(id: playlist.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Preferiti

struct FavoritesView: View {
    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player

    enum Kind: String, CaseIterable { case songs = "Brani", albums = "Album", artists = "Artisti" }

    @State private var kind: Kind = .songs
    @State private var result: SearchResult = .empty
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("Tipo", selection: $kind) {
                    ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)

                if let errorMessage {
                    ErrorBanner(message: errorMessage) { Task { await load() } }
                        .padding(.horizontal, 20)
                }

                if isLoading {
                    ProgressView().tint(.white).padding(40)
                } else {
                    content
                }
            }
            .padding(.vertical, 8)
        }
        .deckClearance()
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Preferiti")
        .task { await load() }
        .refreshable { await load() }
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .songs:
            let songs = result.song ?? []
            if songs.isEmpty {
                EmptyStateView(icon: "heart", text: "Nessun brano preferito")
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        Button {
                            player.play(songs, startAt: index)
                        } label: {
                            SongRow(song: song)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        case .albums:
            let albums = result.album ?? []
            if albums.isEmpty {
                EmptyStateView(icon: "heart", text: "Nessun album preferito")
            } else {
                AlbumGrid(albums: albums)
            }
        case .artists:
            let artists = result.artist ?? []
            if artists.isEmpty {
                EmptyStateView(icon: "heart", text: "Nessun artista preferito")
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(artists) { artist in
                        NavigationLink(value: artist) {
                            ArtistRow(artist: artist)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func load() async {
        guard let client = session.client else { return }
        errorMessage = nil
        do {
            result = try await client.starred()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
