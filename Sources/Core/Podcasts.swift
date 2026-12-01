import Foundation
import Observation

// MARK: - Modelli

struct Podcast: Codable, Identifiable, Hashable {
    var id: String { feedURL.absoluteString }
    let feedURL: URL
    var title: String
    var author: String?
    var artworkURL: URL?
    var summary: String?
    // Dati in più dal feed (possono mancare)
    var website: URL?
    var language: String?
    var categories: [String]?
    var copyright: String?

    static func == (lhs: Podcast, rhs: Podcast) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct PodcastEpisode: Codable, Identifiable, Hashable {
    let id: String
    let feedURL: URL
    var title: String
    var date: Date?
    var duration: Int?
    var audioURL: URL
    var artworkURL: URL?
    // Dati in più dal feed (possono mancare)
    var summary: String?
    var link: URL?
    var season: Int?
    var number: Int?
    var explicit: Bool?

    /// Identificativo nella coda del lettore.
    var songId: String { "pod-" + id }

    static func == (lhs: PodcastEpisode, rhs: PodcastEpisode) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - Lettura del feed RSS

enum PodcastFeedError: LocalizedError {
    case notAFeed
    var errorDescription: String? { "Questo indirizzo non sembra un feed di podcast." }
}

/// Legge un feed RSS di podcast (titolo, autore, copertina, episodi con il loro audio).
final class PodcastFeedParser: NSObject, XMLParserDelegate {
    private(set) var podcast: Podcast?
    private(set) var episodes: [PodcastEpisode] = []

    private let feedURL: URL
    private var path: [String] = []
    private var text = ""
    private var inItem = false

    private var channelTitle = ""
    private var channelAuthor = ""
    private var channelImage: URL?
    private var channelSummary = ""
    private var channelLink = ""
    private var channelLanguage = ""
    private var channelCopyright = ""
    private var channelCategories: [String] = []

    private var itemTitle = ""
    private var itemGuid = ""
    private var itemDate = ""
    private var itemDuration = ""
    private var itemAudio: URL?
    private var itemImage: URL?
    private var itemDescription = ""
    private var itemSummary = ""
    private var itemContent = ""
    private var itemLink = ""
    private var itemSeason = ""
    private var itemNumber = ""
    private var itemExplicit = ""

    init(feedURL: URL) {
        self.feedURL = feedURL
    }

    static func parse(_ data: Data, feedURL: URL) throws -> (Podcast, [PodcastEpisode]) {
        let delegate = PodcastFeedParser(feedURL: feedURL)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        guard let podcast = delegate.podcast, !podcast.title.isEmpty else { throw PodcastFeedError.notAFeed }
        let sorted = delegate.episodes.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return (podcast, Array(sorted.prefix(300)))
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        let element = (qName ?? name).lowercased()
        path.append(element)
        text = ""
        switch element {
        case "item":
            inItem = true
            itemTitle = ""; itemGuid = ""; itemDate = ""; itemDuration = ""
            itemAudio = nil; itemImage = nil
            itemDescription = ""; itemSummary = ""; itemContent = ""; itemLink = ""
            itemSeason = ""; itemNumber = ""; itemExplicit = ""
        case "enclosure" where inItem:
            if let url = attributes["url"].flatMap(Self.url) { itemAudio = url }
        case "itunes:category" where !inItem:
            if let text = attributes["text"], !channelCategories.contains(text) { channelCategories.append(text) }
        case "itunes:image":
            if let url = attributes["href"].flatMap(Self.url) {
                if inItem { itemImage = url } else { channelImage = url }
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        let element = (qName ?? name).lowercased()
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = path.dropLast().last ?? ""
        if inItem {
            switch element {
            case "title" where parent == "item": itemTitle = value
            case "guid": itemGuid = value
            case "pubdate": itemDate = value
            case "itunes:duration": itemDuration = value
            case "description" where parent == "item": itemDescription = value
            case "itunes:summary": itemSummary = value
            case "content:encoded": itemContent = value
            case "link" where parent == "item": itemLink = value
            case "itunes:season": itemSeason = value
            case "itunes:episode": itemNumber = value
            case "itunes:explicit": itemExplicit = value.lowercased()
            case "item":
                inItem = false
                if let audio = itemAudio {
                    let id = itemGuid.isEmpty ? audio.absoluteString : itemGuid
                    // La descrizione più completa fra quelle che il feed offre.
                    let rich = [itemContent, itemDescription, itemSummary].max { $0.count < $1.count } ?? ""
                    let text = Self.plainText(rich)
                    episodes.append(PodcastEpisode(id: id, feedURL: feedURL,
                                                   title: itemTitle.isEmpty ? "Episodio" : itemTitle,
                                                   date: Self.date(itemDate),
                                                   duration: Self.seconds(itemDuration),
                                                   audioURL: audio, artworkURL: itemImage,
                                                   summary: text.isEmpty ? nil : String(text.prefix(8000)),
                                                   link: Self.url(itemLink),
                                                   season: Int(itemSeason),
                                                   number: Int(itemNumber),
                                                   explicit: itemExplicit.isEmpty ? nil : ["yes", "true", "explicit"].contains(itemExplicit)))
                }
            default: break
            }
        } else {
            switch element {
            case "title" where parent == "channel": channelTitle = value
            case "itunes:author" where parent == "channel": channelAuthor = value
            case "url" where parent == "image": if channelImage == nil { channelImage = Self.url(value) }
            case "link" where parent == "channel": if channelLink.isEmpty { channelLink = value }
            case "language" where parent == "channel": channelLanguage = value
            case "copyright" where parent == "channel": channelCopyright = value
            case "description" where parent == "channel", "itunes:summary" where parent == "channel":
                if channelSummary.isEmpty { channelSummary = Self.plainText(value) }
            case "channel":
                podcast = Podcast(feedURL: feedURL, title: channelTitle,
                                  author: channelAuthor.isEmpty ? nil : channelAuthor,
                                  artworkURL: channelImage,
                                  summary: channelSummary.isEmpty ? nil : channelSummary,
                                  website: Self.url(channelLink),
                                  language: channelLanguage.isEmpty ? nil : channelLanguage,
                                  categories: channelCategories.isEmpty ? nil : channelCategories,
                                  copyright: channelCopyright.isEmpty ? nil : channelCopyright)
            default: break
            }
        }
        path.removeLast()
        text = ""
    }

    private static func url(_ string: String) -> URL? {
        URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "%20"))
    }

    /// "1:02:33", "45:10" oppure "2710" → secondi.
    private static func seconds(_ string: String) -> Int? {
        let parts = string.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard !parts.isEmpty else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    private static let dateFormatters: [DateFormatter] = [
        "EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy HH:mm:ss Z",
        "dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm Z", "yyyy-MM-dd'T'HH:mm:ssZ"
    ].map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    private static func date(_ string: String) -> Date? {
        for formatter in dateFormatters {
            if let date = formatter.date(from: string) { return date }
        }
        return nil
    }

    static func plainText(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "</p>|</li>|</h[1-6]>", with: "\n\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<li[^>]*>", with: "• ", options: [.regularExpression, .caseInsensitive])
        // I link restano: "testo (indirizzo)".
        text = text.replacingOccurrences(of: #"<a[^>]*href=["']([^"']+)["'][^>]*>(.*?)</a>"#, with: "$2 ($1)",
                                         options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, char) in ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&nbsp;": " "] {
            text = text.replacingOccurrences(of: entity, with: char)
        }
        text = text.replacingOccurrences(of: "&#8217;", with: "’").replacingOccurrences(of: "&#8211;", with: "–")
        text = text.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Ricerca dei podcast

/// Ricerca per nome. Usa il catalogo pubblico di Apple solo per trovare l'indirizzo del feed RSS;
/// poi tutto (episodi, audio) arriva direttamente dal feed del podcast.
enum PodcastDirectory {
    struct Result: Identifiable, Hashable {
        var id: String { feedURL.absoluteString }
        let title: String
        let author: String?
        let feedURL: URL
        let artworkURL: URL?
    }

    private struct Response: Decodable {
        struct Item: Decodable {
            let collectionName: String?
            let artistName: String?
            let feedUrl: String?
            let artworkUrl600: String?
        }
        let results: [Item]
    }

    static func search(_ text: String) async throws -> [Result] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "media", value: "podcast"),
            URLQueryItem(name: "term", value: text),
            URLQueryItem(name: "country", value: "IT"),
            URLQueryItem(name: "limit", value: "40")
        ]
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        let response = try JSONDecoder().decode(Response.self, from: data)
        return response.results.compactMap { item in
            guard let feed = item.feedUrl.flatMap(URL.init(string:)), let title = item.collectionName else { return nil }
            return Result(title: title, author: item.artistName, feedURL: feed,
                          artworkURL: item.artworkUrl600.flatMap(URL.init(string:)))
        }
    }
}

// MARK: - Abbonamenti ed episodi

@MainActor
@Observable
final class PodcastStore {
    private static let podcastsKey = "podcasts.subscriptions"
    private static let refreshKey = "podcasts.lastRefresh"

    private(set) var podcasts: [Podcast] = []
    private(set) var episodes: [String: [PodcastEpisode]] = [:]
    private(set) var refreshing: Set<String> = []

    private let episodesFile: URL = {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("podcast-episodes.json")
    }()

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.podcastsKey),
           let saved = try? JSONDecoder().decode([Podcast].self, from: data) {
            podcasts = saved
        }
        if let data = try? Data(contentsOf: episodesFile),
           let saved = try? JSONDecoder().decode([String: [PodcastEpisode]].self, from: data) {
            episodes = saved
        }
    }

    func podcast(for episode: PodcastEpisode) -> Podcast? {
        podcasts.first { $0.feedURL == episode.feedURL }
    }

    func episodes(of podcast: Podcast) -> [PodcastEpisode] {
        episodes[podcast.id] ?? []
    }

    /// "Riproduci nuovi": le puntate in corso e quelle nuove (le stesse che vedi nella scheda),
    /// dalla meno recente alla più recente.
    var newForPlayback: [PodcastEpisode] {
        var seen = Set<String>()
        return (inProgress + latest)
            .filter { seen.insert($0.id).inserted }
            .sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }

    /// Le stesse puntate pronte per la coda del lettore.
    var newForPlaybackSongs: [Song] {
        newForPlayback.map { Song(episode: $0, podcast: podcast(for: $0)) }
    }

    /// La puntata corrispondente a un "brano" in coda (per la schermata INFO).
    func episode(forSongId songId: String) -> PodcastEpisode? {
        for list in episodes.values {
            if let found = list.first(where: { $0.songId == songId }) { return found }
        }
        return nil
    }

    /// Il podcast di un feed.
    func podcast(feed: URL?) -> Podcast? {
        guard let feed else { return nil }
        return podcasts.first { $0.feedURL == feed }
    }

    /// Gli episodi più recenti di tutti i podcast seguiti.
    var latest: [PodcastEpisode] {
        let progress = PodcastProgress.shared
        return episodes.values.flatMap { $0.prefix(15) }
            .filter { !progress.isListened($0.songId) && !progress.isInProgress($0.songId) }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            .prefix(30)
            .map { $0 }
    }

    /// Episodi iniziati e non finiti, dal più recente ascolto.
    var inProgress: [PodcastEpisode] {
        let progress = PodcastProgress.shared
        return episodes.values.flatMap { $0 }
            .filter { progress.isInProgress($0.songId) }
            .sorted { (progress.lastPlayed[$0.songId] ?? 0) > (progress.lastPlayed[$1.songId] ?? 0) }
    }

    func isSubscribed(_ feedURL: URL) -> Bool {
        podcasts.contains { $0.feedURL == feedURL }
    }

    /// Segue un podcast: legge il feed e salva.
    @discardableResult
    func subscribe(feedURL: URL) async throws -> Podcast {
        let (podcast, list) = try await Self.fetch(feedURL)
        if let index = podcasts.firstIndex(of: podcast) {
            podcasts[index] = podcast
        } else {
            podcasts.append(podcast)
        }
        episodes[podcast.id] = list
        save()
        return podcast
    }

    func unsubscribe(_ podcast: Podcast) {
        podcasts.removeAll { $0 == podcast }
        episodes[podcast.id] = nil
        save()
    }

    func refresh(_ podcast: Podcast) async {
        refreshing.insert(podcast.id)
        defer { refreshing.remove(podcast.id) }
        guard let (updated, list) = try? await Self.fetch(podcast.feedURL) else { return }
        if let index = podcasts.firstIndex(of: podcast) { podcasts[index] = updated }
        episodes[podcast.id] = list
        save()
    }

    /// Aggiorna tutti i podcast (al massimo una volta ogni mezz'ora, se non è forzato).
    func refreshAll(force: Bool = false) async {
        let last = UserDefaults.standard.double(forKey: Self.refreshKey)
        let now = Date().timeIntervalSince1970
        guard force || now - last > 1800 else { return }
        UserDefaults.standard.set(now, forKey: Self.refreshKey)
        await withTaskGroup(of: Void.self) { group in
            for podcast in podcasts {
                group.addTask { await self.refresh(podcast) }
            }
        }
    }

    private static func fetch(_ feedURL: URL) async throws -> (Podcast, [PodcastEpisode]) {
        var request = URLRequest(url: feedURL)
        request.timeoutInterval = 20
        request.setValue("ReSound/1.0", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        return try await Task.detached(priority: .userInitiated) {
            try PodcastFeedParser.parse(data, feedURL: feedURL)
        }.value
    }

    private func save() {
        if let data = try? JSONEncoder().encode(podcasts) {
            UserDefaults.standard.set(data, forKey: Self.podcastsKey)
        }
        let snapshot = episodes
        let file = episodesFile
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: file, options: .atomic)
            }
        }
    }
}

// MARK: - Ascoltati, punto in cui eri rimasto, salti

@MainActor
@Observable
final class PodcastProgress {
    static let shared = PodcastProgress()

    private enum Keys {
        static let listened = "podcasts.listened"
        static let positions = "podcasts.positions"
        static let durations = "podcasts.durations"
        static let lastPlayed = "podcasts.lastPlayed"
        static let skipStart = "podcasts.skipStart"
        static let skipEnd = "podcasts.skipEnd"
    }

    private(set) var listened: Set<String>
    private(set) var positions: [String: Double]
    private(set) var durations: [String: Double]
    /// Quando hai ascoltato l'ultima volta ogni episodio iniziato (per l'ordine di "IN CORSO").
    private(set) var lastPlayed: [String: Double]
    /// Secondi da saltare all'inizio e alla fine, per ogni podcast (chiave: indirizzo del feed).
    private(set) var skipStart: [String: Int]
    private(set) var skipEnd: [String: Int]

    private init() {
        let defaults = UserDefaults.standard
        listened = Set(defaults.stringArray(forKey: Keys.listened) ?? [])
        positions = defaults.dictionary(forKey: Keys.positions) as? [String: Double] ?? [:]
        durations = defaults.dictionary(forKey: Keys.durations) as? [String: Double] ?? [:]
        lastPlayed = defaults.dictionary(forKey: Keys.lastPlayed) as? [String: Double] ?? [:]
        skipStart = defaults.dictionary(forKey: Keys.skipStart) as? [String: Int] ?? [:]
        skipEnd = defaults.dictionary(forKey: Keys.skipEnd) as? [String: Int] ?? [:]
    }

    func isListened(_ songId: String) -> Bool { listened.contains(songId) }

    func position(_ songId: String) -> Double { positions[songId] ?? 0 }

    /// Episodio iniziato e non finito?
    func isInProgress(_ songId: String) -> Bool {
        !listened.contains(songId) && position(songId) > 15
    }

    /// Quanto ne hai ascoltato (0…1), se si sa.
    func fraction(_ songId: String, fallbackDuration: Int?) -> Double? {
        let position = position(songId)
        guard position > 15 else { return nil }
        let total = durations[songId] ?? Double(fallbackDuration ?? 0)
        guard total > 0 else { return nil }
        return min(position / total, 1)
    }

    func setListened(_ songId: String, _ value: Bool) {
        setListened([songId], value)
    }

    /// Segna (o toglie) "ascoltato" su più episodi in un colpo solo.
    func setListened(_ songIds: [String], _ value: Bool) {
        for id in songIds {
            if value {
                listened.insert(id)
                positions[id] = nil
                lastPlayed[id] = nil
            } else {
                listened.remove(id)
            }
        }
        save()
    }

    /// Salva il punto raggiunto; quasi alla fine l'episodio diventa "ascoltato".
    func update(_ songId: String, time: Double, duration: Double) {
        guard duration > 0 else { return }
        if time >= duration - 60 || time / duration >= 0.95 {
            if !listened.contains(songId) { setListened(songId, true) }
            return
        }
        guard time > 15 else { return }
        positions[songId] = time
        durations[songId] = duration
        lastPlayed[songId] = Date().timeIntervalSince1970
        save()
    }

    func skipStart(for feed: URL?) -> Int { feed.map { skipStart[$0.absoluteString] ?? 0 } ?? 0 }
    func skipEnd(for feed: URL?) -> Int { feed.map { skipEnd[$0.absoluteString] ?? 0 } ?? 0 }

    func setSkip(start: Int? = nil, end: Int? = nil, for feed: URL) {
        if let start { skipStart[feed.absoluteString] = max(0, min(start, 600)) }
        if let end { skipEnd[feed.absoluteString] = max(0, min(end, 600)) }
        let defaults = UserDefaults.standard
        defaults.set(skipStart, forKey: Keys.skipStart)
        defaults.set(skipEnd, forKey: Keys.skipEnd)
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(Array(listened), forKey: Keys.listened)
        defaults.set(positions, forKey: Keys.positions)
        defaults.set(durations, forKey: Keys.durations)
        defaults.set(lastPlayed, forKey: Keys.lastPlayed)
    }
}
