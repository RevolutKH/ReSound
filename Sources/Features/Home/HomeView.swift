import SwiftUI

struct HomeView: View {
    @Environment(AppSession.self) private var session

    @State private var recent: [Album] = []
    @State private var newest: [Album] = []
    @State private var frequent: [Album] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showAccount = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    if let errorMessage {
                        ErrorBanner(message: errorMessage) {
                            Task { await load() }
                        }
                        .padding(.horizontal, 20)
                    }

                    if isLoading && recent.isEmpty && newest.isEmpty && frequent.isEmpty {
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity, minHeight: 300)
                    }

                    AlbumShelf(title: "Ascoltati di recente", albums: recent)
                    AlbumShelf(title: "Aggiunti di recente", albums: newest)
                    AlbumShelf(title: "I più ascoltati", albums: frequent)
                }
                .padding(.vertical, 12)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(greeting)
            .navigationDestination(for: Album.self) { album in
                AlbumDetailView(album: album)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAccount = true
                    } label: {
                        Image(systemName: "person.crop.circle")
                            .font(.title3)
                    }
                }
            }
            .sheet(isPresented: $showAccount) {
                AccountSheet()
                    .presentationDetents([.medium])
            }
            .refreshable { await load() }
            .task {
                if recent.isEmpty && newest.isEmpty && frequent.isEmpty {
                    await load()
                }
            }
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<13: return "Buongiorno"
        case 13..<18: return "Buon pomeriggio"
        default: return "Buonasera"
        }
    }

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
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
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
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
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
    var width: CGFloat = 150

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkImage(coverArt: album.coverArt, size: 300, cornerRadius: 10)
                .frame(width: width, height: width)
                .shadow(color: .black.opacity(0.35), radius: 8, y: 4)

            Text(album.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Text(album.artist ?? "")
                .font(.caption)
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
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                if let retry {
                    Button("Riprova", action: retry)
                        .font(.footnote.weight(.semibold))
                }
            }
            Spacer(minLength: 0)
        }
        .font(.footnote)
        .foregroundStyle(Color(red: 1, green: 0.6, blue: 0.65))
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.red.opacity(0.12)))
    }
}

/// Info sul server e pulsante per uscire.
struct AccountSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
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
