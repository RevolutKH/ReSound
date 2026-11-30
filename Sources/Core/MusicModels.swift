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

    enum CodingKeys: String, CodingKey {
        case id, title, album, albumId, artist, artistId, track, discNumber
        case year, duration, coverArt, suffix, bitRate, starred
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
