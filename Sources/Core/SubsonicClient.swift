import Foundation

enum SubsonicError: LocalizedError {
    case invalidURL
    case server(code: Int, message: String)
    case badHTTPStatus(Int)
    case decoding
    case network(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Indirizzo del server non valido."
        case .server(let code, let message):
            if code == 40 { return "Utente o password errati." }
            return "Errore del server (\(code)): \(message)"
        case .badHTTPStatus(let code):
            return "Il server ha risposto con errore HTTP \(code). Controlla indirizzo e porta."
        case .decoding:
            return "Risposta non riconosciuta. L'indirizzo punta davvero a Navidrome?"
        case .network(let error):
            if let urlError = error as? URLError {
                switch urlError.code {
                case .notConnectedToInternet:
                    return "Nessuna connessione a internet."
                case .timedOut:
                    return "Il server non risponde (tempo scaduto)."
                case .cannotFindHost, .dnsLookupFailed:
                    return "Indirizzo non trovato. Controlla di averlo scritto bene."
                case .cannotConnectToHost:
                    return "Impossibile collegarsi. Controlla la porta e che Navidrome sia acceso."
                case .appTransportSecurityRequiresSecureConnection:
                    return "iOS ha bloccato la connessione HTTP (ATS)."
                default:
                    break
                }
            }
            return error.localizedDescription
        }
    }
}

/// Parla con Navidrome usando l'API Subsonic.
final class SubsonicClient {
    static let apiVersion = "1.16.1"
    static let clientName = "ReSound"

    let credentials: ServerCredentials
    private let session: URLSession
    private let decoder = JSONDecoder()

    init(credentials: ServerCredentials) {
        self.credentials = credentials
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    /// Costruisce l'indirizzo completo di una chiamata, con l'autenticazione.
    func url(for endpoint: String, query: [URLQueryItem] = []) -> URL? {
        let salt = SubsonicAuth.makeSalt()
        let token = SubsonicAuth.token(password: credentials.password, salt: salt)

        let base = credentials.url
            .appendingPathComponent("rest")
            .appendingPathComponent(endpoint)

        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "u", value: credentials.username),
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "s", value: salt),
            URLQueryItem(name: "v", value: Self.apiVersion),
            URLQueryItem(name: "c", value: Self.clientName),
            URLQueryItem(name: "f", value: "json")
        ] + query
        return components?.url
    }

    /// Esegue una chiamata e decodifica la risposta.
    func request<T: SubsonicBody>(_ endpoint: String,
                                  query: [URLQueryItem] = [],
                                  as type: T.Type) async throws -> T {
        guard let url = url(for: endpoint, query: query) else {
            throw SubsonicError.invalidURL
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch {
            throw SubsonicError.network(error)
        }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SubsonicError.badHTTPStatus(http.statusCode)
        }

        let envelope: SubsonicEnvelope<T>
        do {
            envelope = try decoder.decode(SubsonicEnvelope<T>.self, from: data)
        } catch {
            throw SubsonicError.decoding
        }

        if let apiError = envelope.response.error {
            throw SubsonicError.server(code: apiError.code, message: apiError.message ?? "")
        }
        guard envelope.response.status == "ok" else {
            throw SubsonicError.server(code: 0, message: "stato \(envelope.response.status)")
        }
        return envelope.response
    }

    /// Verifica che server e credenziali funzionino.
    func ping() async throws -> ServerInfo {
        try await request("ping", as: ServerInfo.self)
    }

    // MARK: - Album

    /// Liste di album. Tipi utili: "recent" (ascoltati di recente),
    /// "newest" (aggiunti di recente), "frequent" (più ascoltati), "random".
    func albumList(type: String, size: Int = 20, offset: Int = 0) async throws -> [Album] {
        let response = try await request("getAlbumList2", query: [
            URLQueryItem(name: "type", value: type),
            URLQueryItem(name: "size", value: String(size)),
            URLQueryItem(name: "offset", value: String(offset))
        ], as: AlbumList2Response.self)
        return response.albumList2?.album ?? []
    }

    /// Album completo, con l'elenco dei brani.
    func album(id: String) async throws -> Album {
        let response = try await request("getAlbum", query: [
            URLQueryItem(name: "id", value: id)
        ], as: AlbumResponse.self)
        guard let album = response.album else { throw SubsonicError.decoding }
        return album
    }

    // MARK: - Artisti

    func artists() async throws -> [ArtistIndex] {
        let response = try await request("getArtists", as: ArtistsResponse.self)
        return response.artists?.index ?? []
    }

    func artist(id: String) async throws -> Artist {
        let response = try await request("getArtist", query: [
            URLQueryItem(name: "id", value: id)
        ], as: ArtistResponse.self)
        guard let artist = response.artist else { throw SubsonicError.decoding }
        return artist
    }

    // MARK: - Playlist

    func playlists() async throws -> [Playlist] {
        let response = try await request("getPlaylists", as: PlaylistsResponse.self)
        return response.playlists?.playlist ?? []
    }

    func playlist(id: String) async throws -> Playlist {
        let response = try await request("getPlaylist", query: [
            URLQueryItem(name: "id", value: id)
        ], as: PlaylistResponse.self)
        guard let playlist = response.playlist else { throw SubsonicError.decoding }
        return playlist
    }

    // MARK: - Riprendi ovunque

    /// Salva sul server coda, brano attuale e punto raggiunto (in millisecondi).
    func savePlayQueue(ids: [String], current: String, positionMs: Int) async throws {
        var query = ids.map { URLQueryItem(name: "id", value: $0) }
        query.append(URLQueryItem(name: "current", value: current))
        query.append(URLQueryItem(name: "position", value: String(positionMs)))
        _ = try await request("savePlayQueue", query: query, as: ServerInfo.self)
    }

    /// La coda salvata (da questa app o da un altro dispositivo).
    func playQueue() async throws -> SavedPlayQueue? {
        let response = try await request("getPlayQueue", as: PlayQueueResponse.self)
        guard let queue = response.playQueue, let songs = queue.entry, !songs.isEmpty else { return nil }
        return SavedPlayQueue(songs: songs, currentId: queue.current,
                              position: (queue.position ?? 0) / 1000,
                              changed: queue.changed.flatMap(Self.parseDate))
    }

    private static func parseDate(_ text: String) -> Date? {
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return precise.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    // MARK: - Ricerca, preferiti, casuali

    func search(_ query: String,
                artistCount: Int = 6,
                albumCount: Int = 12,
                songCount: Int = 30,
                songOffset: Int = 0) async throws -> SearchResult {
        let response = try await request("search3", query: [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "artistCount", value: String(artistCount)),
            URLQueryItem(name: "albumCount", value: String(albumCount)),
            URLQueryItem(name: "songCount", value: String(songCount)),
            URLQueryItem(name: "songOffset", value: String(songOffset))
        ], as: Search3Response.self)
        return response.searchResult3 ?? .empty
    }

    func starred() async throws -> SearchResult {
        let response = try await request("getStarred2", as: Starred2Response.self)
        return response.starred2 ?? .empty
    }

    func randomSongs(size: Int = 100) async throws -> [Song] {
        let response = try await request("getRandomSongs", query: [
            URLQueryItem(name: "size", value: String(size))
        ], as: RandomSongsResponse.self)
        return response.randomSongs?.song ?? []
    }

    /// Aggiunge o toglie dai preferiti (brano, album o artista).
    func setStarred(_ starred: Bool, songId: String? = nil, albumId: String? = nil, artistId: String? = nil) async throws {
        var query: [URLQueryItem] = []
        if let songId { query.append(URLQueryItem(name: "id", value: songId)) }
        if let albumId { query.append(URLQueryItem(name: "albumId", value: albumId)) }
        if let artistId { query.append(URLQueryItem(name: "artistId", value: artistId)) }
        _ = try await request(starred ? "star" : "unstar", query: query, as: EmptyResponse.self)
    }

    // MARK: - Mix

    /// Brani simili a un artista (Navidrome usa Last.fm).
    func similarSongs(artistId: String, count: Int = 50) async throws -> [Song] {
        let response = try await request("getSimilarSongs2", query: [
            URLQueryItem(name: "id", value: artistId),
            URLQueryItem(name: "count", value: String(count))
        ], as: SimilarSongs2Response.self)
        return response.similarSongs2?.song ?? []
    }

    /// I brani più famosi di un artista (da Last.fm) presenti nella libreria.
    func topSongs(artist: String, count: Int = 10) async throws -> [Song] {
        let response = try await request("getTopSongs", query: [
            URLQueryItem(name: "artist", value: artist),
            URLQueryItem(name: "count", value: String(count))
        ], as: TopSongsResponse.self)
        return response.topSongs?.song ?? []
    }

    // MARK: - Modifica playlist

    func createPlaylist(name: String, songIds: [String]) async throws {
        var query = [URLQueryItem(name: "name", value: name)]
        query += songIds.map { URLQueryItem(name: "songId", value: $0) }
        _ = try await request("createPlaylist", query: query, as: EmptyResponse.self)
    }

    func addToPlaylist(playlistId: String, songIds: [String]) async throws {
        var query = [URLQueryItem(name: "playlistId", value: playlistId)]
        query += songIds.map { URLQueryItem(name: "songIdToAdd", value: $0) }
        _ = try await request("updatePlaylist", query: query, as: EmptyResponse.self)
    }

    // MARK: - Riproduzione

    /// Comunica a Navidrome cosa stai ascoltando.
    /// submission = false: "in ascolto ora"; true: ascolto completato (conta nelle statistiche).
    func scrobble(id: String, submission: Bool) async throws {
        var query = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "submission", value: submission ? "true" : "false")
        ]
        if submission {
            let millis = Int64(Date().timeIntervalSince1970 * 1000)
            query.append(URLQueryItem(name: "time", value: String(millis)))
        }
        _ = try await request("scrobble", query: query, as: EmptyResponse.self)
    }

    /// Indirizzo per lo streaming. I formati che iPhone non sa leggere (opus, ogg, wma...)
    /// e le qualità ridotte scelte nelle Impostazioni arrivano convertiti in MP3 da Navidrome.
    /// original = sala d'ascolto: file originale, senza conversioni (salvo i formati che iPhone non legge).
    func streamURL(for song: Song, original: Bool = false) -> URL? {
        var query = [URLQueryItem(name: "id", value: song.id)]
        if let bitRate = Self.transcodeBitRate(for: song, original: original) {
            query += [
                URLQueryItem(name: "format", value: "mp3"),
                URLQueryItem(name: "maxBitRate", value: String(bitRate)),
                URLQueryItem(name: "estimateContentLength", value: "true")
            ]
        }
        return url(for: "stream", query: query)
    }

    /// Se il brano va convertito in MP3, a quale qualità. nil = file originale.
    static func transcodeBitRate(for song: Song, original: Bool = false) -> Int? {
        let unsupported: Set<String> = ["opus", "ogg", "oga", "wma", "ape", "wv", "mpc", "dsf", "dff", "webm"]
        let quality = AppSettings.currentQuality
        if let suffix = song.suffix?.lowercased(), unsupported.contains(suffix) {
            return quality.maxBitRate ?? 320
        }
        if original { return nil }
        return quality.maxBitRate
    }

    // MARK: - Copertine

    func coverArtURL(id: String, size: Int) -> URL? {
        url(for: "getCoverArt", query: [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "size", value: String(size))
        ])
    }
}
