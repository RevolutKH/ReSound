import Foundation
import UIKit

// MARK: - Logo delle radio

/// Trova il logo migliore di una stazione.
/// 1) quello del catalogo; 2) se manca o è minuscolo, quello del sito della radio
///    (icona per iPhone, icona del sito, immagine di anteprima); 3) favicon classica.
/// L'indirizzo trovato si ricorda, così la ricerca si fa una volta sola.
actor RadioLogoFinder {
    static let shared = RadioLogoFinder()

    private static let storeKey = "radio.logos"
    private var found: [String: String]
    private var misses: Set<String> = []
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        // Alcuni siti rispondono solo ai browser veri.
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        ]
        return URLSession(configuration: config)
    }()

    init() {
        found = UserDefaults.standard.dictionary(forKey: Self.storeKey) as? [String: String] ?? [:]
    }

    func image(for station: RadioStation) async -> UIImage? {
        if let task = inFlight[station.id] { return await task.value }
        let task = Task { await self.search(station) }
        inFlight[station.id] = task
        let image = await task.value
        inFlight[station.id] = nil
        return image
    }

    private func search(_ station: RadioStation) async -> UIImage? {
        if let saved = found[station.id], let url = URL(string: saved),
           let image = await load(url) {
            return image
        }
        guard !misses.contains(station.id) else { return nil }

        var best: (image: UIImage, url: URL, pixels: CGFloat)?
        func consider(_ url: URL) async -> Bool {
            guard let image = await load(url) else { return false }
            let pixels = min(image.size.width, image.size.height) * image.scale
            if best == nil || pixels > best!.pixels { best = (image, url, pixels) }
            return pixels >= 96
        }

        if let logo = station.logoURL, await consider(logo) {
            return remember(station, best!)
        }
        for candidate in await homepageCandidates(station.homepage) {
            if await consider(candidate) { return remember(station, best!) }
        }
        if let best { return remember(station, best) }
        misses.insert(station.id)
        return nil
    }

    private func remember(_ station: RadioStation, _ choice: (image: UIImage, url: URL, pixels: CGFloat)) -> UIImage {
        found[station.id] = choice.url.absoluteString
        UserDefaults.standard.set(found, forKey: Self.storeKey)
        return choice.image
    }

    private func load(_ url: URL) async -> UIImage? {
        await ArtworkCache.shared.image(key: "radio-" + url.absoluteString, url: url)
    }

    /// Legge la pagina del sito e raccoglie le immagini che di solito sono il logo.
    private func homepageCandidates(_ homepage: URL?) async -> [URL] {
        guard let homepage, let scheme = homepage.scheme, scheme.hasPrefix("http"),
              let host = homepage.host else { return [] }
        let root = URL(string: "\(scheme)://\(host)")!
        var touchIcons: [(URL, Int)] = []
        var icons: [(URL, Int)] = []
        var preview: URL?

        if let (data, _) = try? await session.data(from: homepage) {
            let html = String(decoding: data.prefix(400_000), as: UTF8.self)
            for tag in Self.matches(#"<link\b[^>]*>"#, in: html) {
                guard let rel = Self.attribute("rel", in: tag)?.lowercased(),
                      let href = Self.attribute("href", in: tag),
                      let url = URL(string: href, relativeTo: homepage)?.absoluteURL else { continue }
                let size = Self.attribute("sizes", in: tag)
                    .flatMap { Int($0.lowercased().split(separator: "x").first ?? "") } ?? 0
                if rel.contains("apple-touch-icon") {
                    touchIcons.append((url, size == 0 ? 180 : size))
                } else if rel.contains("icon") {
                    icons.append((url, size))
                }
            }
            for tag in Self.matches(#"<meta\b[^>]*>"#, in: html) {
                let property = (Self.attribute("property", in: tag) ?? Self.attribute("name", in: tag))?.lowercased()
                if property == "og:image", let content = Self.attribute("content", in: tag),
                   let url = URL(string: content, relativeTo: homepage)?.absoluteURL {
                    preview = url
                    break
                }
            }
        }

        var list = touchIcons.sorted { $0.1 > $1.1 }.map(\.0)
        list += icons.sorted { $0.1 > $1.1 }.map(\.0)
        list.append(root.appendingPathComponent("apple-touch-icon.png"))
        if let preview { list.append(preview) }
        list.append(root.appendingPathComponent("favicon.ico"))
        var seen = Set<URL>()
        return list.filter { seen.insert($0).inserted }
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "\\b\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return nil }
        for group in 1...3 {
            if let range = Range(match.range(at: group), in: tag) {
                return String(tag[range]).replacingOccurrences(of: "&amp;", with: "&")
            }
        }
        return nil
    }
}

// MARK: - Cosa sta passando la radio

/// Chiede direttamente al server della radio il titolo in onda, quando lo stream non lo manda da solo.
/// Prova, nell'ordine: i metadati "ICY" (Shoutcast/Icecast), la pagina di stato Icecast,
/// e le pagine di Shoutcast. Il metodo che funziona si ricorda per quella radio.
actor RadioNowPlaying {
    static let shared = RadioNowPlaying()

    private enum Method {
        case icy
        case icecast(URL, path: String)
        case shoutcast2(URL)
        case shoutcast1(URL)
        case unsupported
    }

    private var methods: [URL: Method] = [:]

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = ["User-Agent": "ReSound/1.0"]
        return URLSession(configuration: config)
    }()

    /// true = per questa radio non c'è nessun modo di sapere il titolo.
    func isUnsupported(_ url: URL) -> Bool {
        if case .unsupported? = methods[url] { return true }
        return false
    }

    func title(for url: URL, stationName: String) async -> String? {
        let method: Method
        if let known = methods[url] {
            method = known
        } else {
            method = await detect(url)
            methods[url] = method
        }
        let raw: String?
        switch method {
        case .icy: raw = await icy(url).title
        case .icecast(let base, let path): raw = await icecast(base: base, path: path)
        case .shoutcast2(let base): raw = await shoutcast2(base)
        case .shoutcast1(let base): raw = await shoutcast1(base)
        case .unsupported: raw = nil
        }
        return Self.clean(raw, stationName: stationName)
    }

    private func detect(_ url: URL) async -> Method {
        let ext = url.pathExtension.lowercased()
        if ext == "m3u8" { return .unsupported } // flussi HLS: il titolo arriva già dentro lo stream
        if await icy(url).supported { return .icy }
        guard let scheme = url.scheme, let host = url.host else { return .unsupported }
        let port = url.port.map { ":\($0)" } ?? ""
        guard let base = URL(string: "\(scheme)://\(host)\(port)") else { return .unsupported }
        let path = url.path.isEmpty ? "/" : url.path
        if await icecast(base: base, path: path) != nil { return .icecast(base, path: path) }
        if await shoutcast2(base) != nil { return .shoutcast2(base) }
        if await shoutcast1(base) != nil { return .shoutcast1(base) }
        return .unsupported
    }

    /// Metadati ICY: ci si collega allo stream chiedendo i titoli, si legge il primo blocco e si chiude.
    private func icy(_ url: URL) async -> (supported: Bool, title: String?) {
        var request = URLRequest(url: url)
        request.setValue("1", forHTTPHeaderField: "Icy-MetaData")
        guard let (bytes, response) = try? await session.bytes(for: request),
              let http = response as? HTTPURLResponse,
              let interval = Int(http.value(forHTTPHeaderField: "icy-metaint") ?? ""),
              interval > 0, interval < 500_000 else { return (false, nil) }
        var skipped = 0
        var length: Int?
        var meta: [UInt8] = []
        do {
            for try await byte in bytes {
                if skipped < interval { skipped += 1; continue }
                if length == nil {
                    length = Int(byte) * 16
                    if length == 0 { return (true, nil) }
                    continue
                }
                meta.append(byte)
                if meta.count >= length! { break }
            }
        } catch {
            return (true, nil)
        }
        let text = String(data: Data(meta), encoding: .utf8)
            ?? String(data: Data(meta), encoding: .isoLatin1) ?? ""
        guard let start = text.range(of: "StreamTitle='") else { return (true, nil) }
        let rest = text[start.upperBound...]
        let end = rest.range(of: "';")?.lowerBound ?? rest.endIndex
        return (true, String(rest[..<end]))
    }

    /// Pagina di stato dei server Icecast.
    private func icecast(base: URL, path: String) async -> String? {
        guard let (data, response) = try? await session.data(from: base.appendingPathComponent("status-json.xsl")),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let stats = json["icestats"] as? [String: Any] else { return nil }
        let sources: [[String: Any]]
        if let list = stats["source"] as? [[String: Any]] {
            sources = list
        } else if let single = stats["source"] as? [String: Any] {
            sources = [single]
        } else {
            return nil
        }
        let source = sources.first { ($0["listenurl"] as? String).flatMap { URL(string: $0)?.path } == path }
            ?? (sources.count == 1 ? sources.first : nil)
        guard let source else { return nil }
        let title = (source["title"] as? String) ?? (source["yp_currently_playing"] as? String)
        if let artist = source["artist"] as? String, !artist.isEmpty, let title, !title.isEmpty {
            return "\(artist) - \(title)"
        }
        return title
    }

    /// Shoutcast versione 2: pagina con solo il titolo.
    private func shoutcast2(_ base: URL) async -> String? {
        guard let url = URL(string: base.absoluteString + "/currentsong?sid=1"),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              text.count < 300, !text.contains("<") else { return nil }
        return text
    }

    /// Shoutcast versione 1: "7.html", l'ultimo campo è il titolo.
    private func shoutcast1(_ base: URL) async -> String? {
        guard let (data, response) = try? await session.data(from: base.appendingPathComponent("7.html")),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              html.count < 2000 else { return nil }
        let text = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let fields = text.split(separator: ",", maxSplits: 6, omittingEmptySubsequences: false)
        guard fields.count == 7 else { return nil }
        return String(fields[6])
    }

    /// Scarta titoli vuoti o inutili (solo il nome della radio, trattini, "unknown").
    static func clean(_ raw: String?, stationName: String) -> String? {
        guard var title = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        // Alcune radio (es. gruppo Mediaset) mandano "ARTISTA^TITOLO^^^anno^^^codici^date…":
        // si tengono solo artista e titolo.
        if title.contains("^") {
            let parts = title.split(separator: "^", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            let artist = parts.first ?? ""
            let song = parts.count > 1 ? parts[1] : ""
            title = [artist, song].filter { !$0.isEmpty }.joined(separator: " - ")
        }
        // Date e orari tecnici in coda (es. 2026-11-30T20:22:54) non servono.
        title = title.replacingOccurrences(of: #"\s*\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}.*$"#,
                                           with: "", options: .regularExpression)
        title = title.trimmingCharacters(in: CharacterSet(charactersIn: " -|"))
        let lower = title.lowercased()
        if title.isEmpty || lower == stationName.lowercased() || lower.contains("unknown") || lower == "n/a" {
            return nil
        }
        return title
    }
}
