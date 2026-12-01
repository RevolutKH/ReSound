import SwiftUI

/// Scheda Podcast: i podcast che segui e gli ultimi episodi usciti.
struct PodcastsView: View {
    @Environment(PodcastStore.self) private var store
    @Environment(PlayerController.self) private var player
    @Environment(AppSession.self) private var session
    @State private var showSearch = false
    @State private var path: [Podcast] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if store.podcasts.isEmpty {
                        emptyState
                    } else {
                        if !store.inProgress.isEmpty { inProgressSection }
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
            .task(id: session.podcastToOpen?.id) {
                // Aperto dal player: si va diretti alla pagina di quel podcast.
                guard let podcast = session.podcastToOpen else { return }
                path = [podcast]
                session.podcastToOpen = nil
            }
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

    private var inProgressSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("IN CORSO")
            VStack(spacing: 0) {
                ForEach(store.inProgress.prefix(5)) { episode in
                    EpisodeRow(episode: episode, podcast: store.podcast(for: episode), showArtwork: true)
                }
            }
            .padding(.vertical, 4)
            .recessed(cornerRadius: 18)
        }
    }

    private var latestSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle("NUOVI EPISODI")
                Spacer()
                if !store.newForPlayback.isEmpty {
                    // Tutte le puntate nuove (e quelle a metà), dalla meno recente alla più recente.
                    Button {
                        player.play(store.newForPlaybackSongs)
                        player.showFullPlayer = true
                    } label: {
                        HStack(spacing: 6) {
                            GlyphView(glyph: .play, size: 11)
                            Text("TUTTI").font(.doto(11, black: true))
                        }
                        .padding(.horizontal, 12)
                    }
                    .buttonStyle(HardKeyStyle(kind: .hot(.standard), haptic: .heavy, cornerRadius: 12))
                    .frame(height: 36)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Riproduci tutte le nuove puntate, dalla meno recente")
                }
            }
            let list = store.latest
            if list.isEmpty {
                Text("Hai ascoltato tutto. Le nuove puntate compariranno qui.")
                    .font(.doto(12))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .recessed(cornerRadius: 18)
            } else {
                VStack(spacing: 0) {
                    ForEach(list) { episode in
                        EpisodeRow(episode: episode, podcast: store.podcast(for: episode), showArtwork: true)
                    }
                }
                .padding(.vertical, 4)
                .recessed(cornerRadius: 18)
            }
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
    @State private var confirmAllListened = false
    @AppStorage("podcasts.showListened") private var showListened = false

    private var progress: PodcastProgress { PodcastProgress.shared }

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

                SkipPanel(feed: podcast.feedURL)

                let all = store.episodes(of: podcast)
                let listenedCount = all.filter { progress.isListened($0.songId) }.count
                let list = showListened ? all : all.filter { !progress.isListened($0.songId) }
                HStack {
                    Text("\(all.count - listenedCount) DA ASCOLTARE")
                        .font(.doto(13, black: true))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    // Mostra / nascondi gli episodi già ascoltati.
                    Button {
                        showListened.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            LED(on: showListened, color: Theme.ledGreen, size: 6)
                            Text("ASCOLTATI \(listenedCount)")
                                .font(.doto(10, black: true))
                        }
                        .padding(.horizontal, 12)
                    }
                    .buttonStyle(HardKeyStyle(kind: .dark, haptic: .click, cornerRadius: 12, latched: showListened))
                    .frame(height: 36)
                    .fixedSize(horizontal: true, vertical: false)
                }
                if list.isEmpty {
                    Text("Tutto ascoltato. Tocca ASCOLTATI per rivederli.")
                        .font(.doto(12))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .recessed(cornerRadius: 18)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(list) { episode in
                            EpisodeRow(episode: episode, podcast: podcast, showArtwork: false,
                                       markOlder: { markOlder(than: episode, in: all) })
                        }
                    }
                    .padding(.vertical, 4)
                    .recessed(cornerRadius: 18)
                }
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
                    Button { confirmAllListened = true } label: {
                        Label("Segna tutti come ascoltati", systemImage: "checkmark.circle")
                    }
                    Button {
                        progress.setListened(store.episodes(of: podcast).map(\.songId), false)
                    } label: {
                        Label("Segna tutti come da ascoltare", systemImage: "circle")
                    }
                    Divider()
                    Button(role: .destructive) { confirmRemove = true } label: {
                        Label("Smetti di seguire", systemImage: "minus.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("Segnare come ascoltati tutti gli episodi?", isPresented: $confirmAllListened,
                            titleVisibility: .visible) {
            Button("Segna tutti") {
                progress.setListened(store.episodes(of: podcast).map(\.songId), true)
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

    /// Segna come ascoltati questo episodio e tutti quelli usciti prima.
    private func markOlder(than episode: PodcastEpisode, in all: [PodcastEpisode]) {
        guard let index = all.firstIndex(of: episode) else { return }
        progress.setListened(all[index...].map(\.songId), true)
        Haptics.play(.medium)
    }
}

// MARK: - Salta inizio e fine

/// Per ogni podcast: quanti secondi saltare all'inizio (sigle, pubblicità iniziali)
/// e alla fine (titoli di coda). Passi da 5 secondi.
struct SkipPanel: View {
    let feed: URL
    private var progress: PodcastProgress { PodcastProgress.shared }

    var body: some View {
        VStack(spacing: 10) {
            row(title: "SALTA INIZIO", value: progress.skipStart(for: feed)) { progress.setSkip(start: $0, for: feed) }
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            row(title: "SALTA FINALE", value: progress.skipEnd(for: feed)) { progress.setSkip(end: $0, for: feed) }
        }
        .padding(14)
        .recessed(cornerRadius: 18)
    }

    private func row(title: String, value: Int, set: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 12) {
            LED(on: value > 0, color: Theme.accent, size: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.doto(11, black: true))
                    .foregroundStyle(Theme.textSecondary)
                Text(value > 0 ? Format.time(value) : "SPENTO")
                    .font(.doto(18, black: true))
                    .foregroundStyle(value > 0 ? Theme.accent : Theme.textTertiary)
            }
            Spacer()
            HardKey(haptic: .tick, size: 40, accessibilityLabel: "\(title) meno 5 secondi",
                    action: { set(value - 5) }) {
                Text("−5").font(.doto(13, black: true))
            }
            .disabled(value == 0)
            HardKey(haptic: .tick, size: 40, accessibilityLabel: "\(title) più 5 secondi",
                    action: { set(value + 5) }) {
                Text("+5").font(.doto(13, black: true))
            }
        }
    }
}

// MARK: - Riga episodio

/// Tocca per ascoltare. Due tasti: riproduci dopo, in fondo alla coda.
/// LED: rosso = in ascolto adesso, arancione = in coda (vince sul verde), verde = ascoltato, spento = nuovo.
struct EpisodeRow: View {
    let episode: PodcastEpisode
    let podcast: Podcast?
    var showArtwork: Bool
    /// Facoltativo: segna come ascoltati questo e tutti i precedenti.
    var markOlder: (() -> Void)? = nil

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
                    LED(on: isCurrent && player.isPlaying || isQueued || isListened,
                        color: isCurrent && player.isPlaying ? Theme.ledRed : (isQueued ? Theme.accent : Theme.ledGreen),
                        size: 7)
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
                        if !isListened, let fraction = progress.fraction(episode.songId, fallbackDuration: episode.duration) {
                            EpisodeProgressBar(fraction: fraction, color: Theme.accent)
                                .padding(.top, 2)
                        }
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
            if let markOlder {
                Button {
                    markOlder()
                } label: {
                    Label("Segna come ascoltati questo e i precedenti", systemImage: "checkmark.circle.badge.questionmark")
                }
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

/// Barretta a segmenti: quanto hai già ascoltato dell'episodio.
struct EpisodeProgressBar: View {
    let fraction: Double
    let color: Color
    private let count = 20

    var body: some View {
        let lit = Int((fraction * Double(count)).rounded(.up))
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < lit ? color : Theme.ledOff)
                    .frame(width: 5, height: 3)
            }
        }
        .accessibilityLabel("Ascoltato al \(Int(fraction * 100)) per cento")
    }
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
