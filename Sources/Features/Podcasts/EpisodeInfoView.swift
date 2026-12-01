import SwiftUI

/// INFO della puntata in ascolto: tutto quello che c'è nel feed del podcast, senza ricerche.
struct EpisodeInfoView: View {
    let song: Song

    @Environment(PodcastStore.self) private var store
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var refreshed = false

    private var episode: PodcastEpisode? { store.episode(forSongId: song.id) }
    private var podcast: Podcast? { store.podcast(feed: song.podcastFeed) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    facts
                    if let summary = episode?.summary {
                        section("LA PUNTATA") {
                            Text(Self.linked(summary))
                                .font(.doto(14))
                                .foregroundStyle(Theme.ink.opacity(0.9))
                                .tint(Theme.accent)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else if !refreshed {
                        ProgressView().tint(.white).frame(maxWidth: .infinity).padding(20)
                    }
                    links
                    if let podcast { podcastSection(podcast) }
                }
                .padding(20)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("CHIUDI") { dismiss() }
                        .font(.doto(13, black: true))
                }
            }
            .task {
                // Puntate salvate con la versione vecchia: si rilegge il feed per avere i dati nuovi.
                if episode?.summary == nil, let podcast { await store.refresh(podcast) }
                refreshed = true
            }
        }
        .presentationBackground(Theme.background)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            RemoteSquareImage(url: song.artworkURL, cornerRadius: 14)
                .frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 6) {
                Text(song.title)
                    .font(.doto(17, black: true))
                    .lineLimit(4)
                Text(podcast?.title ?? song.album ?? "")
                    .font(.doto(12))
                    .foregroundStyle(Theme.textSecondary)
                if let author = podcast?.author {
                    Text(author)
                        .font(.doto(11))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
    }

    /// Riga di "etichette": data, durata, stagione/puntata, quanto ne hai ascoltato.
    private var facts: some View {
        let progress = PodcastProgress.shared
        var items: [(String, Color?)] = []
        if let date = episode?.date { items.append((Self.date.string(from: date).uppercased(), nil)) }
        if let duration = episode?.duration ?? song.duration, duration > 0 { items.append(("\(max(duration / 60, 1)) MIN", nil)) }
        if let number = episode?.number {
            items.append(((episode?.season.map { "S\($0) · " } ?? "") + "PUNTATA \(number)", nil))
        }
        if episode?.explicit == true { items.append(("ESPLICITO", nil)) }
        if progress.isListened(song.id) {
            items.append(("ASCOLTATO", Theme.ledGreen))
        } else if let fraction = progress.fraction(song.id, fallbackDuration: episode?.duration) {
            items.append(("ASCOLTATO AL \(Int(fraction * 100))%", Theme.accent))
        }
        return FlowRow(spacing: 8) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 6) {
                    if let color = items[i].1 { LED(on: true, color: color, size: 6) }
                    Text(items[i].0).font(.doto(11, black: true))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .recessed(cornerRadius: 10)
            }
        }
    }

    @ViewBuilder
    private var links: some View {
        let episodeLink = episode?.link
        let website = podcast?.website
        if episodeLink != nil || website != nil {
            HStack(spacing: 10) {
                if let episodeLink {
                    linkKey("PAGINA PUNTATA", url: episodeLink)
                }
                if let website, website != episodeLink {
                    linkKey("SITO PODCAST", url: website)
                }
            }
        }
    }

    private func linkKey(_ title: String, url: URL) -> some View {
        Button {
            openURL(url)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .bold))
                Text(title).font(.doto(12, black: true))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(HardKeyStyle(kind: .dark, haptic: .click, cornerRadius: 14))
        .frame(height: 48)
    }

    private func podcastSection(_ podcast: Podcast) -> some View {
        section("IL PODCAST") {
            VStack(alignment: .leading, spacing: 10) {
                if let summary = podcast.summary {
                    Text(Self.linked(summary))
                        .font(.doto(13))
                        .foregroundStyle(Theme.ink.opacity(0.85))
                        .tint(Theme.accent)
                        .textSelection(.enabled)
                }
                if let categories = podcast.categories, !categories.isEmpty {
                    infoLine("Categorie", categories.joined(separator: ", "))
                }
                if let language = podcast.language {
                    infoLine("Lingua", Locale(identifier: "it_IT").localizedString(forIdentifier: language)?.capitalized ?? language)
                }
                if let copyright = podcast.copyright { infoLine("Diritti", copyright) }
                infoLine("Puntate nel feed", "\(store.episodes(of: podcast).count)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func infoLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Theme.textTertiary)
            Spacer(minLength: 12)
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.doto(12))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.doto(13, black: true))
                .foregroundStyle(Theme.textSecondary)
            content()
                .padding(16)
                .recessed(cornerRadius: 18)
        }
    }

    private static let date: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.dateFormat = "d MMMM yyyy"
        return formatter
    }()

    /// Testo con gli indirizzi web toccabili.
    static func linked(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return result }
        let ns = text as NSString
        for match in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let url = match.url, let range = Range(match.range, in: text),
                  let attributed = Range(range, in: result) else { continue }
            result[attributed].link = url
            result[attributed].underlineStyle = .single
        }
        return result
    }
}

/// Etichette che vanno a capo quando non ci stanno in una riga.
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
