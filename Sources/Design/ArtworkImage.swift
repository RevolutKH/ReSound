import SwiftUI
import UIKit

/// Cache delle copertine: in memoria e su disco.
/// La chiave è "id copertina + dimensione", perché l'indirizzo cambia a ogni richiesta
/// (il salt dell'autenticazione è sempre diverso).
actor ArtworkCache {
    static let shared = ArtworkCache()

    private let memory = NSCache<NSString, UIImage>()
    private let folder: URL
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        folder = caches.appendingPathComponent("Artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        memory.countLimit = 300
        // Al massimo ~120 MB di copertine in memoria (iOS libera da solo le più vecchie).
        memory.totalCostLimit = 120 * 1024 * 1024
    }

    func cached(key: String) -> UIImage? {
        memory.object(forKey: key as NSString)
    }

    func image(key: String, url: URL) async -> UIImage? {
        if let image = memory.object(forKey: key as NSString) { return image }
        if let task = inFlight[key] { return await task.value }

        let file = folder.appendingPathComponent(Self.safeFileName(key))
        let task = Task<UIImage?, Never>.detached(priority: .userInitiated) {
            if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
                return Self.prepared(image)
            }
            guard
                let result = try? await URLSession.shared.data(from: url),
                (result.1 as? HTTPURLResponse)?.statusCode == 200,
                let image = UIImage(data: result.0)
            else { return nil }
            try? result.0.write(to: file, options: .atomic)
            return Self.prepared(image)
        }

        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil
        if let image {
            let cost = Int(image.size.width * image.scale * image.size.height * image.scale * 4)
            memory.setObject(image, forKey: key as NSString, cost: cost)
        }
        return image
    }

    /// Pronta da mostrare (decodificata fuori dal filo principale) e al massimo 1000 px di lato:
    /// le copertine enormi dei podcast pesavano in memoria e facevano scattare gli elenchi.
    private static func prepared(_ image: UIImage) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let longest = max(pixels.width, pixels.height)
        if longest > 1000 {
            let factor = 1000 / longest
            let target = CGSize(width: pixels.width * factor, height: pixels.height * factor)
            if let small = image.preparingThumbnail(of: target) { return small }
        }
        return image.preparingForDisplay() ?? image
    }

    private static func safeFileName(_ key: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return String(key.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
    }
}

/// Copertina quadrata con angoli arrotondati, caricata dal server con cache.
struct ArtworkImage: View {
    @Environment(AppSession.self) private var session

    let coverArt: String?
    var size: Int = 300
    /// Copertina presa da un indirizzo web (episodi dei podcast).
    var url: URL? = nil
    var cornerRadius: CGFloat = 12
    /// Facoltativo: riceve l'immagine appena caricata (serve per i colori).
    var onLoad: ((UIImage) -> Void)? = nil

    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                ZStack {
                    LinearGradient(colors: [Theme.purple.opacity(0.6), Theme.background],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(.white.opacity(0.25))

                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .transition(.opacity)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: coverArt ?? url?.absoluteString) { await load() }
    }

    private func load() async {
        if coverArt == nil, let url {
            if let loaded = await ArtworkCache.shared.image(key: "pod-" + url.absoluteString, url: url) {
                withAnimation(.easeOut(duration: 0.25)) { image = loaded }
                onLoad?(loaded)
            }
            return
        }
        guard let coverArt, let client = session.client else { image = nil; return }
        let key = "\(coverArt)-\(size)"
        if let cached = await ArtworkCache.shared.cached(key: key) {
            image = cached
            onLoad?(cached)
            return
        }
        guard let url = client.coverArtURL(id: coverArt, size: size) else { return }
        if let loaded = await ArtworkCache.shared.image(key: key, url: url) {
            withAnimation(.easeOut(duration: 0.25)) { image = loaded }
            onLoad?(loaded)
        }
    }
}

extension ArtworkImage {
    /// Copertina di un brano o di un episodio di podcast.
    init(song: Song, size: Int = 300, cornerRadius: CGFloat = 12) {
        self.init(coverArt: song.coverArt, size: size, url: song.artworkURL, cornerRadius: cornerRadius)
    }
}
