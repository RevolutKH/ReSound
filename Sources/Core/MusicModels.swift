import Foundation

// MARK: - Modelli della musica

struct Album: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let artist: String?
    let artistId: String?
    let coverArt: String?
    let songCount: Int?
    let duration: Int?
    let year: Int?
    let genre: String?
    let playCount: Int?
    let starred: String?
    let song: [Song]?

    enum CodingKeys: String, CodingKey {
        case id, name, title, artist, artistId, coverArt, songCount, duration
        case year, genre, playCount, starred, song
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name)
            ?? c.decodeIfPresent(String.self, forKey: .title)
            ?? "Senza titolo"
        artist = try c.decodeIfPresent(String.self, forKey: .artist)
        artistId = try c.decodeIfPresent(String.self, forKey: .artistId)
        coverArt = try c.decodeIfPresent(String.self, forKey: .coverArt)
        songCount = try c.decodeIfPresent(Int.self, forKey: .songCount)
        duration = try c.decodeIfPresent(Int.self, forKey: .duration)
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        genre = try c.decodeIfPresent(String.self, forKey: .genre)
        playCount = try c.decodeIfPresent(Int.self, forKey: .playCount)
        starred = try c.decodeIfPresent(String.self, forKey: .starred)
        song = try c.decodeIfPresent([Song].self, forKey: .song)
    }

    static func == (lhs: Album, rhs: Album) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct Song: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let album: String?
    let albumId: String?
    let artist: String?
    let artistId: String?
    let track: Int?
    let discNumber: Int?
    let year: Int?
    let duration: Int?
    let coverArt: String?
    let suffix: String?
    let bitRate: Int?
    let starred: String?
    let bpm: Int?
    let bitDepth: Int?
    let samplingRate: Int?
    let playCount: Int?
    let genre: String?
    /// Solo per gli episodi dei podcast: indirizzo dell'audio e della copertina.
    var podcastAudioURL: URL? = nil
    var artworkURL: URL? = nil
    /// Feed del podcast a cui appartiene l'episodio (per le impostazioni "salta inizio/fine").
    var podcastFeed: URL? = nil

    /// È un episodio di podcast (non un brano di Navidrome)?
    var isPodcast: Bool { podcastAudioURL != nil }

    enum CodingKeys: String, CodingKey {
        case id, title, album, albumId, artist, artistId, track, discNumber
        case year, duration, coverArt, suffix, bitRate, starred
        case bpm, bitDepth, samplingRate, playCount, genre
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Senza titolo"
        album = try c.decodeIfPresent(String.self, forKey: .album)
        albumId = try c.decodeIfPresent(String.self, forKey: .albumId)
        artist = try c.decodeIfPresent(String.self, forKey: .artist)
        artistId = try c.decodeIfPresent(String.self, forKey: .artistId)
        track = try c.decodeIfPresent(Int.self, forKey: .track)
        discNumber = try c.decodeIfPresent(Int.self, forKey: .discNumber)
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        duration = try c.decodeIfPresent(Int.self, forKey: .duration)
        coverArt = try c.decodeIfPresent(String.self, forKey: .coverArt)
        suffix = try c.decodeIfPresent(String.self, forKey: .suffix)
        bitRate = try c.decodeIfPresent(Int.self, forKey: .bitRate)
        starred = try c.decodeIfPresent(String.self, forKey: .starred)
        bpm = try? c.decodeIfPresent(Int.self, forKey: .bpm)
        bitDepth = try? c.decodeIfPresent(Int.self, forKey: .bitDepth)
        samplingRate = try? c.decodeIfPresent(Int.self, forKey: .samplingRate)
        playCount = try? c.decodeIfPresent(Int.self, forKey: .playCount)
        genre = try? c.decodeIfPresent(String.self, forKey: .genre)
    }

    /// Episodio di podcast trasformato in "brano", così entra nella stessa coda della musica.
    init(episode: PodcastEpisode, podcast: Podcast?) {
        id = episode.songId
        title = episode.title
        album = podcast?.title
        albumId = nil
        artist = podcast?.title ?? podcast?.author
        artistId = nil
        track = nil
        discNumber = nil
        year = nil
        duration = episode.duration
        coverArt = nil
        suffix = nil
        bitRate = nil
        starred = nil
        bpm = nil
        bitDepth = nil
        samplingRate = nil
        playCount = nil
        genre = nil
        podcastAudioURL = episode.audioURL
        podcastFeed = episode.feedURL
        artworkURL = episode.artworkURL ?? podcast?.artworkURL
    }

    /// Qualità del file, es. "FLAC 24·96" oppure "MP3 320".
    var qualityLabel: String {
        if isPodcast { return "PODCAST" }
        let format = (suffix ?? "").uppercased()
        if let depth = bitDepth, depth > 0, let rate = samplingRate, rate > 0 {
            let khz = Double(rate) / 1000
            let khzText = khz == khz.rounded() ? String(Int(khz)) : String(format: "%.1f", khz)
            return "\(format) \(depth)·\(khzText)"
        }
        if let bitRate, bitRate > 0 { return "\(format) \(bitRate)" }
        return format
    }

    static func == (lhs: Song, rhs: Song) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - Risposte del server

struct AlbumList2Response: SubsonicBody {
    struct List: Decodable { let album: [Album]? }
    let status: String
    let error: SubsonicAPIError?
    let albumList2: List?
}

struct AlbumResponse: SubsonicBody {
    let status: String
    let error: SubsonicAPIError?
    let album: Album?
}

// MARK: - Formattazione

enum Format {
    /// 245 -> "4:05"
    static func time(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "-:--" }
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// 3725 -> "1 h 2 min"
    static func longDuration(_ seconds: Int?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        let h = seconds / 3600, m = (seconds % 3600) / 60
        return h > 0 ? "\(h) h \(m) min" : "\(max(m, 1)) min"
    }
}

// MARK: - Artisti

struct Artist: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let albumCount: Int?
    let coverArt: String?
    let starred: String?
    let album: [Album]?

    enum CodingKeys: String, CodingKey {
        case id, name, albumCount, coverArt, starred, album
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
        albumCount = nil
        coverArt = nil
        starred = nil
        album = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Artista sconosciuto"
        albumCount = try c.decodeIfPresent(Int.self, forKey: .albumCount)
        coverArt = try c.decodeIfPresent(String.self, forKey: .coverArt)
        starred = try c.decodeIfPresent(String.self, forKey: .starred)
        album = try c.decodeIfPresent([Album].self, forKey: .album)
    }

    static func == (lhs: Artist, rhs: Artist) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct ArtistIndex: Decodable {
    let name: String
    let artist: [Artist]?
}

struct ArtistsResponse: SubsonicBody {
    struct Container: Decodable { let index: [ArtistIndex]? }
    let status: String
    let error: SubsonicAPIError?
    let artists: Container?
}

struct ArtistResponse: SubsonicBody {
    let status: String
    let error: SubsonicAPIError?
    let artist: Artist?
}

// MARK: - Playlist

struct Playlist: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let comment: String?
    let owner: String?
    let songCount: Int?
    let duration: Int?
    let coverArt: String?
    let entry: [Song]?

    enum CodingKeys: String, CodingKey {
        case id, name, comment, owner, songCount, duration, coverArt, entry
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Playlist"
        comment = try c.decodeIfPresent(String.self, forKey: .comment)
        owner = try c.decodeIfPresent(String.self, forKey: .owner)
        songCount = try c.decodeIfPresent(Int.self, forKey: .songCount)
        duration = try c.decodeIfPresent(Int.self, forKey: .duration)
        coverArt = try c.decodeIfPresent(String.self, forKey: .coverArt)
        entry = try c.decodeIfPresent([Song].self, forKey: .entry)
    }

    static func == (lhs: Playlist, rhs: Playlist) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct PlaylistsResponse: SubsonicBody {
    struct Container: Decodable { let playlist: [Playlist]? }
    let status: String
    let error: SubsonicAPIError?
    let playlists: Container?
}

struct PlaylistResponse: SubsonicBody {
    let status: String
    let error: SubsonicAPIError?
    let playlist: Playlist?
}

// MARK: - Ricerca, preferiti, casuali

struct SearchResult: Decodable {
    let artist: [Artist]?
    let album: [Album]?
    let song: [Song]?

    static let empty = SearchResult(artist: nil, album: nil, song: nil)
}

struct Search3Response: SubsonicBody {
    let status: String
    let error: SubsonicAPIError?
    let searchResult3: SearchResult?
}

struct Starred2Response: SubsonicBody {
    let status: String
    let error: SubsonicAPIError?
    let starred2: SearchResult?
}

struct RandomSongsResponse: SubsonicBody {
    struct Container: Decodable { let song: [Song]? }
    let status: String
    let error: SubsonicAPIError?
    let randomSongs: Container?
}

struct EmptyResponse: SubsonicBody {
    let status: String
    let error: SubsonicAPIError?
}

struct SimilarSongs2Response: SubsonicBody {
    struct Container: Decodable { let song: [Song]? }
    let status: String
    let error: SubsonicAPIError?
    let similarSongs2: Container?
}

struct TopSongsResponse: SubsonicBody {
    struct Container: Decodable { let song: [Song]? }
    let status: String
    let error: SubsonicAPIError?
    let topSongs: Container?
}


// MARK: - Coda salvata sul server ("riprendi ovunque")

struct PlayQueueResponse: SubsonicBody {
    struct Queue: Decodable {
        let current: String?
        let position: Double?
        let changed: String?
        let entry: [Song]?

        enum CodingKeys: String, CodingKey { case current, position, changed, entry }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let text = try? c.decodeIfPresent(String.self, forKey: .current) {
                current = text
            } else if let number = try? c.decodeIfPresent(Int.self, forKey: .current) {
                current = String(number)
            } else {
                current = nil
            }
            position = try? c.decodeIfPresent(Double.self, forKey: .position)
            changed = try? c.decodeIfPresent(String.self, forKey: .changed)
            entry = try? c.decodeIfPresent([Song].self, forKey: .entry)
        }
    }
    let status: String
    let error: SubsonicAPIError?
    let playQueue: Queue?
}

/// La coda come l'ha salvata l'ultimo dispositivo.
struct SavedPlayQueue {
    let songs: [Song]
    let currentId: String?
    let position: Double
    let changed: Date?
}
