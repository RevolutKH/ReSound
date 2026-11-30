import SwiftUI

/// Aggiungi un podcast: cerca per nome oppure incolla l'indirizzo del feed RSS.
struct PodcastSearchView: View {
    @Environment(PodcastStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [PodcastDirectory.Result] = []
    @State private var isLoading = false
    @State private var adding: Set<String> = []
    @State private var errorMessage: String?

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Se hai incollato un indirizzo, si usa direttamente come feed.
    private var pastedFeed: URL? {
        guard trimmed.lowercased().hasPrefix("http"), let url = URL(string: trimmed) else { return nil }
        return url
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let errorMessage {
                        ErrorBanner(message: errorMessage)
                    }

                    if let feed = pastedFeed {
                        resultRow(title: "Aggiungi questo feed", author: feed.host, artwork: nil, feed: feed)
                            .recessed(cornerRadius: 18)
                    } else if trimmed.isEmpty {
                        Text("Scrivi il nome di un podcast, oppure incolla l'indirizzo del suo feed RSS.")
                            .font(.doto(13))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.vertical, 10)
                    } else if isLoading && results.isEmpty {
                        ProgressView().tint(.white).frame(maxWidth: .infinity).padding(30)
                    } else if results.isEmpty {
                        Text("Nessun podcast trovato.")
                            .font(.doto(13))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.vertical, 10)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(results) { result in
                                resultRow(title: result.title, author: result.author,
                                          artwork: result.artworkURL, feed: result.feedURL)
                            }
                        }
                        .padding(.vertical, 4)
                        .recessed(cornerRadius: 18)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Aggiungi podcast")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Nome o indirizzo RSS")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("CHIUDI") { dismiss() }
                        .font(.doto(13, black: true))
                }
            }
            .task(id: trimmed) {
                guard pastedFeed == nil, !trimmed.isEmpty else { results = []; return }
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                await search()
            }
        }
        .presentationBackground(Theme.background)
    }

    private func resultRow(title: String, author: String?, artwork: URL?, feed: URL) -> some View {
        let subscribed = store.isSubscribed(feed)
        let busy = adding.contains(feed.absoluteString)
        return HStack(spacing: 12) {
            RemoteSquareImage(url: artwork, cornerRadius: 10)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.doto(14, black: true))
                    .lineLimit(2)
                if let author {
                    Text(author)
                        .font(.doto(11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            HardKey(haptic: .click, size: 40,
                    accessibilityLabel: subscribed ? "Già seguito" : "Segui",
                    action: { Task { await add(feed) } }) {
                if busy {
                    ProgressView().controlSize(.small).tint(Theme.ink)
                } else {
                    VStack(spacing: 3) {
                        Text(subscribed ? "✓" : "+").font(.doto(18, black: true))
                        LED(on: subscribed, color: Theme.ledGreen, size: 4)
                    }
                }
            }
            .disabled(subscribed || busy)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func search() async {
        isLoading = true
        errorMessage = nil
        do {
            let found = try await PodcastDirectory.search(trimmed)
            if !Task.isCancelled { results = found }
        } catch {
            if !Task.isCancelled { errorMessage = "La ricerca non risponde. Controlla la connessione." }
        }
        isLoading = false
    }

    private func add(_ feed: URL) async {
        adding.insert(feed.absoluteString)
        errorMessage = nil
        do {
            try await store.subscribe(feedURL: feed)
            Haptics.play(.medium)
        } catch {
            errorMessage = "Non riesco a leggere questo podcast: \(error.localizedDescription)"
        }
        adding.remove(feed.absoluteString)
    }
}
