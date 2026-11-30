import SwiftUI

// MARK: - Destinazioni di navigazione comuni

extension View {
    /// Da applicare alla radice di ogni NavigationStack.
    func musicDestinations() -> some View {
        self
            .navigationDestination(for: Album.self) { AlbumDetailView(album: $0) }
            .navigationDestination(for: Artist.self) { ArtistDetailView(artist: $0) }
            .navigationDestination(for: Playlist.self) { PlaylistDetailView(playlist: $0) }
    }

    /// Sfondo scuro standard per gli elenchi.
    func darkListStyle() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
    }
}

// MARK: - Riga brano

/// Riga di un brano con copertina, usata in ricerca, playlist, preferiti.
struct SongRow: View {
    @Environment(PlayerController.self) private var player

    let song: Song
    var showArtwork = true

    private var isCurrent: Bool { player.currentSong?.id == song.id }

    var body: some View {
        HStack(spacing: 12) {
            if showArtwork {
                ArtworkImage(song: song, size: 120, cornerRadius: 6)
                    .frame(width: 46, height: 46)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.doto(16))
                    .foregroundStyle(isCurrent ? Theme.accent : .white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.doto(12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if isCurrent {
                NowPlayingIndicator()
            } else {
                Text(Format.time(song.duration))
                    .font(.doto(12))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .contentShape(Rectangle())
        .contextMenu { SongMenuItems(song: song) }
    }

    private var subtitle: String {
        [song.artist, song.album].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Voci del menu che appare tenendo premuto un brano.
struct SongMenuItems: View {
    @Environment(PlayerController.self) private var player
    @Environment(AppSession.self) private var session

    let song: Song

    var body: some View {
        Button {
            player.playNext(song)
        } label: {
            Label("Riproduci dopo", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Button {
            player.addToQueue(song)
        } label: {
            Label("Aggiungi alla coda", systemImage: "text.line.last.and.arrowtriangle.forward")
        }
        if !song.isPodcast {
            let starred = session.isStarred(id: song.id, initial: song.starred)
            Button {
                session.toggleStar(song: song)
            } label: {
                Label(starred ? "Rimuovi dai preferiti" : "Aggiungi ai preferiti",
                      systemImage: starred ? "heart.slash" : "heart")
            }
        }
    }
}

/// Piccola onda animata accanto al brano in ascolto.
struct NowPlayingIndicator: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        Image(systemName: "waveform")
            .font(.doto(15, black: true))
            .foregroundStyle(Theme.accent)
            .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
            .frame(width: 26)
    }
}

// MARK: - Card e righe

/// Album per le griglie (larghezza flessibile).
struct AlbumGridCard: View {
    let album: Album

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkImage(coverArt: album.coverArt, size: 400, cornerRadius: 10)
                .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
            Text(album.name)
                .font(.doto(15, black: true))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(album.artist ?? "")
                .font(.doto(12))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
    }
}

struct ArtistRow: View {
    let artist: Artist

    var body: some View {
        HStack(spacing: 14) {
            ArtworkImage(coverArt: artist.coverArt, size: 120, cornerRadius: 23)
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(artist.name)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let count = artist.albumCount {
                    Text(count == 1 ? "1 album" : "\(count) album")
                        .font(.doto(12))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }
}

/// Griglia a due colonne di album, con caricamento progressivo facoltativo.
struct AlbumGrid: View {
    let albums: [Album]
    var onReachEnd: (() -> Void)? = nil

    private let columns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 22) {
            ForEach(albums) { album in
                NavigationLink(value: album) {
                    AlbumGridCard(album: album)
                }
                .buttonStyle(PressableStyle())
                .onAppear {
                    if album.id == albums.last?.id { onReachEnd?() }
                }
            }
        }
        .padding(.horizontal, 20)
    }
}

/// Messaggio per elenchi vuoti.
struct EmptyStateView: View {
    let icon: String
    let text: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(Theme.textTertiary)
            Text(text)
                .font(.doto(15))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }
}
