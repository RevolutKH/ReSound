import SwiftUI

struct AlbumDetailView: View {
    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player

    let album: Album

    @State private var fullAlbum: Album?
    @State private var errorMessage: String?
    @State private var tint: Color = Theme.purple

    private var shown: Album { fullAlbum ?? album }
    private var songs: [Song] { fullAlbum?.song ?? [] }
    private var hasManyDiscs: Bool { Set(songs.compactMap(\.discNumber)).count > 1 }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                header
                actionButtons

                if let errorMessage {
                    ErrorBanner(message: errorMessage) {
                        Task { await load() }
                    }
                    .padding(.horizontal, 20)
                }

                trackList
            }
            .padding(.bottom, 40)
        }
        .deckClearance()
        .background(background)
        .navigationBarTitleDisplayMode(.inline)
        .task { if fullAlbum == nil { await load() } }
    }

    // MARK: - Parti della pagina

    private var header: some View {
        VStack(spacing: 14) {
            ArtworkImage(coverArt: album.coverArt, size: 600, cornerRadius: 16) { image in
                if let color = ArtworkColors.backgroundColor(from: image) {
                    withAnimation(.easeInOut(duration: 0.6)) { tint = color }
                }
            }
            .frame(width: 250, height: 250)
            .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
            .padding(.top, 12)

            VStack(spacing: 6) {
                Text(shown.name)
                    .font(.doto(23, black: true))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                if let artist = shown.artist {
                    if let artistId = shown.artistId {
                        NavigationLink(value: Artist(id: artistId, name: artist)) {
                            Text(artist)
                                .font(.doto(20, black: true))
                                .foregroundStyle(Theme.accent)
                        }
                    } else {
                        Text(artist)
                            .font(.doto(20, black: true))
                            .foregroundStyle(Theme.accent)
                    }
                }

                Text(subtitle)
                    .font(.doto(13))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 24)
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let genre = shown.genre, !genre.isEmpty { parts.append(genre) }
        if let year = shown.year, year > 0 { parts.append(String(year)) }
        if let count = shown.songCount { parts.append(count == 1 ? "1 brano" : "\(count) brani") }
        if let length = Format.longDuration(shown.duration) { parts.append(length) }
        return parts.joined(separator: " · ")
    }

    private var actionButtons: some View {
        let starred = session.isStarred(id: album.id, initial: shown.starred)
        return HStack(spacing: 14) {
            PillButton(title: "Riproduci", icon: "play.fill", filled: true) {
                player.play(songs)
                player.showFullPlayer = true
            }
            PillButton(title: "Casuale", icon: "shuffle", filled: false) {
                player.play(songs, shuffled: true)
                player.showFullPlayer = true
            }
            HardKey(accessibilityLabel: starred ? "Rimuovi dai preferiti" : "Aggiungi ai preferiti",
                    action: { session.toggleStar(album: shown) }) {
                VStack(spacing: 5) {
                    Image(systemName: "heart.fill").font(.system(size: 16, weight: .bold))
                    LED(on: starred)
                }
            }
        }
        .padding(.horizontal, 20)
        .disabled(songs.isEmpty)
        .opacity(songs.isEmpty ? 0.5 : 1)
    }

    private var trackList: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                if hasManyDiscs, let disc = song.discNumber,
                   index == 0 || songs[index - 1].discNumber != disc {
                    Text("Disco \(disc)")
                        .font(.doto(13, black: true))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 6)
                }

                Button {
                    player.play(songs, startAt: index)
                } label: {
                    TrackRow(song: song,
                             number: song.track ?? index + 1,
                             showArtist: song.artist != shown.artist)
                }
                .buttonStyle(.plain)
                .contextMenu { SongMenuItems(song: song) }

                if index < songs.count - 1 {
                    Divider()
                        .overlay(Theme.stroke)
                        .padding(.leading, 56)
                }
            }
        }
    }

    private var background: some View {
        ZStack(alignment: .top) {
            Theme.background
            LinearGradient(colors: [tint.opacity(0.9), Theme.background],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 520)
        }
        .ignoresSafeArea()
    }

    private func load() async {
        guard let client = session.client else { return }
        errorMessage = nil
        do {
            let loaded = try await client.album(id: album.id)
            withAnimation(.easeOut(duration: 0.25)) { fullAlbum = loaded }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct TrackRow: View {
    @Environment(PlayerController.self) private var player

    let song: Song
    let number: Int
    var showArtist = false

    private var isCurrent: Bool { player.currentSong?.id == song.id }

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if isCurrent {
                    NowPlayingIndicator()
                } else {
                    Text("\(number)")
                        .font(.doto(15))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .frame(width: 26, alignment: .trailing)

            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.doto(16))
                    .foregroundStyle(isCurrent ? Theme.accent : .white)
                    .lineLimit(1)
                if showArtist, let artist = song.artist {
                    Text(artist)
                        .font(.doto(12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Text(Format.time(song.duration))
                .font(.doto(15))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// Tasto largo (pagine album, artista, playlist): stesso stile dei tasti fisici.
struct PillButton: View {
    let title: String
    let icon: String
    var filled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title.uppercased())
                .font(.doto(15, black: true))
        }
        .buttonStyle(HardKeyStyle(kind: filled ? .hot(.standard) : .dark,
                                  haptic: filled ? .heavy : .click,
                                  cornerRadius: 16))
        .frame(height: 56)
        .frame(maxWidth: .infinity)
    }
}
