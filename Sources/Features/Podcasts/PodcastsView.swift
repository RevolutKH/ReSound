import SwiftUI

/// Scheda Podcast: i podcast che segui e gli ultimi episodi usciti.
struct PodcastsView: View {
    @Environment(PodcastStore.self) private var store
    @State private var showSearch = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if store.podcasts.isEmpty {
                        emptyState
                    } else {
                        subscriptions
                        latestSection
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 12)
            }
            .deckClearance()
            .scrollIndicators(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .statusBarShield()
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await store.refreshAll(force: true) }
            .task { await store.refreshAll() }
            .navigationDestination(for: Podcast.self) { PodcastDetailView(podcast: $0) }
            .sheet(isPresented: $showSearch) { PodcastSearchView() }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("PODCAST")
                    .font(.doto(26, black: true))
                Text(store.refreshing.isEmpty ? "IN STREAMING" : "AGGIORNO…")
                    .font(.doto(10, black: true))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            HardKey(haptic: .click, size: 44, accessibilityLabel: "Aggiungi un podcast",
                    action: { showSearch = true }) {
                Text("+").font(.doto(24, black: true))
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            LED(on: false, size: 10)
            Text("NESSUN PODCAST")
                .font(.doto(16, black: true))
            Text("Tocca + per cercarne uno o incollare l'indirizzo del suo feed RSS.")
                .font(.doto(13))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(30)
        .recessed(cornerRadius: 22)
    }

    private var subscriptions: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("SEGUITI")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(store.podcasts) { podcast in
                        NavigationLink(value: podcast) {
                            VStack(alignment: .leading, spacing: 6) {
                                RemoteSquareImage(url: podcast.artworkURL, cornerRadius: 14)
                                    .frame(width: 104, height: 104)
                                Text(podcast.title)
                                    .font(.doto(11, black: true))
                                    .lineLimit(2)
                                    .frame(width: 104, alignment: .leading)
                            }
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private var latestSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("ULTIMI EPISODI")
            VStack(spacing: 0) {
                ForEach(store.latest) { episode in
                    EpisodeRow(episode: episode, podcast: store.podcast(for: episode), showArtwork: true)
                }
            }
            .padding(.vertical, 4)
            .recessed(cornerRadius: 18)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.doto(13, black: true))
            .foregroundStyle(Theme.textSecondary)
    }
}

// MARK: - Pagina del podcast

struct PodcastDetailView: View {
    let podcast: Podcast
    @Environment(PodcastStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemove = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 14) {
                    RemoteSquareImage(url: podcast.artworkURL, cornerRadius: 18)
                        .frame(width: 120, height: 120)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(podcast.title)
                            .font(.doto(19, black: true))
                            .lineLimit(3)
                        if let author = podcast.author {
                            Text(author)
                                .font(.doto(12))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(2)
                        }
                        if store.refreshing.contains(podcast.id) {
                            Text("AGGIORNO…")
                                .font(.doto(10, black: true))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                }
                if let summary = podcast.summary {
                    Text(summary)
                        .font(.doto(12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(4)
                }

                let list = store.episodes(of: podcast)
                Text("\(list.count) EPISODI")
                    .font(.doto(13, black: true))
                    .foregroundStyle(Theme.textSecondary)
                LazyVStack(spacing: 0) {
                    ForEach(list) { episode in
                        EpisodeRow(episode: episode, podcast: podcast, showArtwork: false)
                    }
                }
                .padding(.vertical, 4)
                .recessed(cornerRadius: 18)
            }
            .padding(20)
        }
        .deckClearance()
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(podcast.title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh(podcast) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) { confirmRemove = true } label: {
                        Label("Smetti di seguire", systemImage: "minus.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Smettere di seguire \(podcast.title)?", isPresented: $confirmRemove,
                            titleVisibility: .visible) {
            Button("Smetti di seguire", role: .destructive) {
                store.unsubscribe(podcast)
                dismiss()
            }
        }
    }
}

// MARK: - Riga episodio

/// Tocca per ascoltare. Due tasti: riproduci dopo, in fondo alla coda.
/// LED: arancione = in coda (vince sul verde), verde = ascoltato, spento = nuovo.
struct EpisodeRow: View {
    let episode: PodcastEpisode
    let podcast: Podcast?
    var showArtwork: Bool

    @Environment(PlayerController.self) private var player

    private var song: Song { Song(episode: episode, podcast: podcast) }
    private var progress: PodcastProgress { PodcastProgress.shared }

    private var isQueued: Bool {
        player.queue.contains { $0.id == episode.songId }
    }
    private var isCurrent: Bool { player.currentSong?.id == episode.songId }
    private var isListened: Bool { progress.isListened(episode.songId) }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                player.playNow(song)
            } label: {
                HStack(spacing: 10) {
                    LED(on: isQueued || isListened,
                        color: isQueued ? Theme.accent : Theme.ledGreen, size: 7)
                    if showArtwork {
                        RemoteSquareImage(url: episode.artworkURL ?? podcast?.artworkURL, cornerRadius: 8)
                            .frame(width: 44, height: 44)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(episode.title)
                            .font(.doto(13, black: true))
                            .foregroundStyle(isCurrent ? Theme.accent : (isListened ? Theme.textSecondary : Theme.ink))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(details)
                            .font(.doto(10, black: true))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HardKey(haptic: .click, size: 38, accessibilityLabel: "Riproduci dopo",
                    action: { player.playNext(song) }) {
                PixelIcon(rects: PixelArt.queueTop, size: 18)
            }
            HardKey(haptic: .click, size: 38, accessibilityLabel: "In fondo alla coda",
                    action: { player.addToQueue(song) }) {
                PixelIcon(rects: PixelArt.queueBottom, size: 18)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .contextMenu {
            Button {
                progress.setListened(episode.songId, !isListened)
            } label: {
                Label(isListened ? "Segna come da ascoltare" : "Segna come ascoltato",
                      systemImage: isListened ? "circle" : "checkmark.circle")
            }
        }
    }

    /// "12 NOV · 45 MIN" oppure "12 NOV · MANCANO 20 MIN" se l'hai iniziato.
    private var details: String {
        var parts: [String] = []
        if showArtwork, let podcast { parts.append(podcast.title.uppercased()) }
        if let date = episode.date {
            parts.append(Self.dateFormatter.string(from: date).uppercased())
        }
        let position = progress.position(episode.songId)
        if let duration = episode.duration, duration > 0 {
            if position > 15, !isListened {
                parts.append("MANCANO \(max(Int((Double(duration) - position) / 60), 1)) MIN")
            } else {
                parts.append("\(max(duration / 60, 1)) MIN")
            }
        }
        return parts.joined(separator: " · ")
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.dateFormat = "d MMM yy"
        return formatter
    }()
}

// MARK: - Immagine quadrata da indirizzo web

struct RemoteSquareImage: View {
    let url: URL?
    var cornerRadius: CGFloat = 12
    @State private var image: UIImage?

    var body: some View {
        // Il riquadro prende la misura data da fuori; l'immagine (anche rettangolare) lo riempie senza uscire.
        Color.clear
            .overlay {
                ZStack {
                    LinearGradient(colors: [Theme.chassisTop, Theme.chassisBottom], startPoint: .top, endPoint: .bottom)
                    DeckIconView(icon: .podcast, color: Theme.textTertiary)
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(Rectangle())
        .task(id: url) {
            image = nil
            guard let url else { return }
            let loaded = await ArtworkCache.shared.image(key: "pod-" + url.absoluteString, url: url)
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
        }
    }
}
