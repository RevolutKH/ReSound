import SwiftUI

struct AlbumDetailView: View {
    @Environment(AppSession.self) private var session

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
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                if let artist = shown.artist {
                    Text(artist)
                        .font(.title3)
                        .foregroundStyle(Theme.accent)
                }

                Text(subtitle)
                    .font(.footnote)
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

    /// I pulsanti diventeranno attivi quando aggiungiamo il player.
    private var actionButtons: some View {
        HStack(spacing: 14) {
            PillButton(title: "Riproduci", icon: "play.fill", filled: true) {}
            PillButton(title: "Casuale", icon: "shuffle", filled: false) {}
        }
        .padding(.horizontal, 20)
        .disabled(true)
        .opacity(0.5)
    }

    private var trackList: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                if hasManyDiscs, let disc = song.discNumber,
                   index == 0 || songs[index - 1].discNumber != disc {
                    Text("Disco \(disc)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 6)
                }

                TrackRow(song: song,
                         number: song.track ?? index + 1,
                         showArtist: song.artist != shown.artist)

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
    let song: Song
    let number: Int
    var showArtist = false

    var body: some View {
        HStack(spacing: 14) {
            Text("\(number)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 26, alignment: .trailing)

            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.body)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if showArtist, let artist = song.artist {
                    Text(artist)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Text(Format.time(song.duration))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

struct PillButton: View {
    let title: String
    let icon: String
    var filled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .foregroundStyle(filled ? .white : Theme.accent)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(filled ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.1)))
                )
        }
        .buttonStyle(PressableStyle())
    }
}
