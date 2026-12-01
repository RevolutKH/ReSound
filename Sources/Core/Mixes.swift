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

    /// Dai tuoi artisti preferiti: brani preferiti + i più famosi degli artisti preferiti.
    static func favorites(client: SubsonicClient) async throws -> [Song] {
        let starred = try await client.starred()
        var result = starred.song ?? []
        for artist in (starred.artist ?? []).shuffled().prefix(6) {
            result += (try? await client.topSongs(artist: artist.name, count: 8)) ?? []
        }
        var seen = Set<String>()
        result = result.filter { seen.insert($0.id).inserted }
        if result.isEmpty { result = try await client.randomSongs(size: 50) }
        return result.shuffled()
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
