import SwiftUI

struct SearchView: View {
    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player

    @State private var query = ""
    @State private var result: SearchResult = .empty
    @State private var isSearching = false
    @State private var errorMessage: String?

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let errorMessage {
                        ErrorBanner(message: errorMessage)
                            .padding(.horizontal, 20)
                    }

                    if trimmed.isEmpty {
                        EmptyStateView(icon: "magnifyingglass",
                                       text: "Cerca tra artisti, album e brani")
                    } else if isSearching && isEmptyResult {
                        ProgressView().tint(.white)
                            .frame(maxWidth: .infinity)
                            .padding(40)
                    } else if isEmptyResult {
                        EmptyStateView(icon: "questionmark.circle",
                                       text: "Nessun risultato per \"\(trimmed)\"")
                    } else {
                        artistsSection
                        AlbumShelf(title: "Album", albums: result.album ?? [])
                        songsSection
                    }
                }
                .padding(.vertical, 12)
            }
            .deckClearance()
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Cerca")
            .searchable(text: $query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Artisti, album, brani")
            .autocorrectionDisabled()
            .task(id: trimmed) { await search() }
            .musicDestinations()
        }
    }

    private var isEmptyResult: Bool {
        (result.artist ?? []).isEmpty && (result.album ?? []).isEmpty && (result.song ?? []).isEmpty
    }

    @ViewBuilder
    private var artistsSection: some View {
        let artists = result.artist ?? []
        if !artists.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Artisti")
                    .font(.doto(20, black: true))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(artists) { artist in
                            NavigationLink(value: artist) {
                                VStack(spacing: 8) {
                                    ArtworkImage(coverArt: artist.coverArt, size: 300, cornerRadius: 50)
                                        .frame(width: 100, height: 100)
                                    Text(artist.name)
                                        .font(.doto(12, black: true))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(width: 104)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    @ViewBuilder
    private var songsSection: some View {
        let songs = result.song ?? []
        if !songs.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Brani")
                    .font(.doto(20, black: true))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                    Button {
                        player.play(songs, startAt: index)
                    } label: {
                        SongRow(song: song)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func search() async {
        let text = trimmed
        guard !text.isEmpty else {
            result = .empty
            errorMessage = nil
            return
        }
        // Aspetta che finisci di scrivere
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled, let client = session.client else { return }

        isSearching = true
        errorMessage = nil
        do {
            let found = try await client.search(text)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { result = found }
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
        isSearching = false
    }
}
