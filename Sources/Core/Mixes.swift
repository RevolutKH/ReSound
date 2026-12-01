import Foundation

/// Mix automatici della Home.
enum Mixes {
    /// I tuoi più ascoltati: i brani con più ascolti dagli album che senti di più.
    static func mostPlayed(client: SubsonicClient) async throws -> [Song] {
        let albums = try await client.albumList(type: "frequent", size: 12)
        let songs = await songs(of: albums.map(\.id), client: client)
        let sorted = songs.sorted { ($0.playCount ?? 0) > ($1.playCount ?? 0) }
        return Array(sorted.prefix(50)).shuffled()
    }

    /// Radio infinita: brani simili (Last.fm) a un artista che ascolti spesso.
    static func radio(client: SubsonicClient, seedArtistId: String?) async throws -> [Song] {
        var artistId = seedArtistId
        if artistId == nil {
            let albums = try await client.albumList(type: "frequent", size: 20)
            artistId = albums.compactMap(\.artistId).randomElement()
        }
        if let artistId {
            let similar = try await client.similarSongs(artistId: artistId, count: 60)
            if !similar.isEmpty { return similar }
        }
        return try await client.randomSongs(size: 60)
    }

    /// Riscopri: album che ascoltavi spesso ma di artisti che ultimamente non senti.
    static func rediscover(client: SubsonicClient) async throws -> [Song] {
        async let frequentAlbums = client.albumList(type: "frequent", size: 80)
        async let recentAlbums = client.albumList(type: "recent", size: 40)
        let (frequent, recent) = try await (frequentAlbums, recentAlbums)
        let recentArtists = Set(recent.compactMap(\.artistId))
        var pool = frequent.filter { album in album.artistId.map { !recentArtists.contains($0) } ?? true }
        if pool.count < 4 { pool = try await client.albumList(type: "random", size: 12) }
        let picked = await songs(of: Array(pool.shuffled().prefix(10)).map(\.id), client: client)
        return Array(picked.shuffled().prefix(60))
    }

    // MARK: - Mix del momento

    /// Mattina: brani carichi (BPM alti o generi energici).
    static func wakeUp(client: SubsonicClient) async throws -> [Song] {
        try await pick(client: client) { song in
            if let bpm = song.bpm, bpm > 30 { return bpm >= 118 }
            return matches(song.genre, energeticGenres)
        }
    }

    /// Pomeriggio: brani della tua libreria che non hai mai ascoltato.
    static func discoveries(client: SubsonicClient) async throws -> [Song] {
        try await pick(client: client) { ($0.playCount ?? 0) == 0 }
    }

    /// Sera e notte: brani tranquilli (BPM bassi o generi calmi). Di notte ancora più lenti.
    static func calm(client: SubsonicClient, night: Bool) async throws -> [Song] {
        let limit = night ? 95 : 108
        return try await pick(client: client) { song in
            if let bpm = song.bpm, bpm > 30 { return bpm <= limit }
            return matches(song.genre, calmGenres)
        }
    }

    /// Pesca a caso nella libreria e tiene i brani che passano il filtro.
    /// Se non bastano (pochi BPM o generi nei file), completa con brani a caso: il mix parte sempre.
    private static func pick(client: SubsonicClient, size: Int = 60, where keep: (Song) -> Bool) async throws -> [Song] {
        var kept: [Song] = []
        var seen = Set<String>()
        var spare: [Song] = []
        for _ in 0..<2 {
            guard kept.count < size else { break }
            for song in try await client.randomSongs(size: 500) {
                guard seen.insert(song.id).inserted else { continue }
                if keep(song) { kept.append(song) } else { spare.append(song) }
            }
        }
        if kept.count < 20 { kept += spare.shuffled().prefix(size - kept.count) }
        return Array(kept.shuffled().prefix(size))
    }

    private static let energeticGenres = ["rock", "punk", "metal", "dance", "electro", "house", "techno", "trance",
                                          "drum", "dubstep", "edm", "hip hop", "hip-hop", "rap", "trap", "pop",
                                          "funk", "disco", "reggaeton", "hardstyle", "garage", "grime"]
    private static let calmGenres = ["ambient", "chill", "lo-fi", "lofi", "jazz", "classical", "classica", "acoustic",
                                     "folk", "soul", "blues", "piano", "downtempo", "trip hop", "trip-hop",
                                     "bossa", "singer", "cantautor", "new age", "soundtrack", "colonna sonora", "r&b"]

    private static func matches(_ genre: String?, _ words: [String]) -> Bool {
        guard let genre = genre?.lowercased(), !genre.isEmpty else { return false }
        return words.contains { genre.contains($0) }
    }

    private static func songs(of albumIds: [String], client: SubsonicClient) async -> [Song] {
        await withTaskGroup(of: [Song].self) { group in
            for id in albumIds {
                group.addTask { (try? await client.album(id: id))?.song ?? [] }
            }
            var all: [Song] = []
            for await songs in group { all += songs }
            return all
        }
    }
}

/// Il momento della giornata: la Home cambia ordine e propone un mix adatto.
enum DayMoment: Equatable {
    case morning, afternoon, evening, night

    static func now(_ date: Date = Date()) -> DayMoment {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: return .morning
        case 12..<18: return .afternoon
        case 18..<23: return .evening
        default: return .night
        }
    }

    /// Etichetta della sezione mix.
    var label: String {
        switch self {
        case .morning: return "STAMATTINA"
        case .afternoon: return "OGGI POMERIGGIO"
        case .evening: return "STASERA"
        case .night: return "STANOTTE"
        }
    }

    var mixTitle: String {
        switch self {
        case .morning: return "SVEGLIA"
        case .afternoon: return "MAI SENTITI"
        case .evening: return "TRANQUILLO"
        case .night: return "NOTTURNO"
        }
    }

    var mixSubtitle: String {
        switch self {
        case .morning: return "brani carichi per partire"
        case .afternoon: return "brani tuoi che non hai mai ascoltato"
        case .evening: return "brani calmi per la sera"
        case .night: return "lenti, a volume basso"
        }
    }

    var mixIcon: String {
        switch self {
        case .morning: return "sunrise"
        case .afternoon: return "sparkles"
        case .evening: return "sunset"
        case .night: return "moon.stars"
        }
    }
}

/// I saluti della Home: uno a caso a ogni apertura dell'app.
enum Greetings {
    static let fixed = [
        "Giù di corda?", "Una gioia?", "Giornata tosta?", "Tutto a posto, capo?", "Serve una carica?",
        "Che aria tira oggi?", "Respira. Play.", "Spacca tutto", "Cosa droppiamo oggi?", "Alza il volume",
        "Fuoco alle trombe", "Sotto cassa!", "Oggi si suda", "Concentriamoci.", "Caffè e cassa dritta?"
    ]

    static func pick(frequentArtists: [String], forgottenArtists: [String], genres: [String], date: Date = Date()) -> String {
        var options = fixed
        let calendar = Calendar(identifier: .gregorian)
        let weekday = calendar.component(.weekday, from: date)   // 1 = domenica
        let hour = calendar.component(.hour, from: date)
        if weekday == 2 { options.append("Lunedì, eh?") }
        if weekday == 6 { options.append("Venerdì, si parte") }
        if (5..<12).contains(hour) { options.append("Buongiorno, si fa per dire") }
        if let artist = frequentArtists.randomElement() {
            options += ["Vai di \(artist)", "Ancora \(artist)? Ok."]
        }
        if let artist = forgottenArtists.randomElement() {
            options.append("È da un po' che non senti \(artist)")
        }
        if let genre = genres.randomElement() {
            options += ["Oggi \(genre.lowercased())?", "\(genre.capitalized) a palla?"]
        }
        return options.randomElement() ?? "Play."
    }
}
