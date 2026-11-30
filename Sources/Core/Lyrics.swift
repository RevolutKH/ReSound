import Foundation

/// Testo di un brano: righe con il loro tempo (sincronizzato) oppure solo righe.
struct Lyrics: Equatable {
    struct Line: Equatable, Identifiable {
        let id: Int
        let time: Double?
        let text: String
    }

    let lines: [Line]
    let synced: Bool
    /// Da dove arriva: "NAVIDROME" o "LRCLIB".
    let source: String

    /// Riga in corso a quel punto del brano.
    func index(at time: Double) -> Int? {
        guard synced else { return nil }
        var found: Int?
        for line in lines {
            guard let start = line.time else { continue }
            if start <= time { found = line.id } else { break }
        }
        return found
    }

    /// Legge il formato .lrc: "[01:23.45] testo".
    static func parseLRC(_ text: String, source: String) -> Lyrics? {
        var lines: [(Double?, String)] = []
        var timed = false
        let pattern = try? NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#)
        for raw in text.components(separatedBy: .newlines) {
            let range = NSRange(raw.startIndex..., in: raw)
            let matches = pattern?.matches(in: raw, range: range) ?? []
            let content = (pattern?.stringByReplacingMatches(in: raw, range: range, withTemplate: "") ?? raw)
                .trimmingCharacters(in: .whitespaces)
            if matches.isEmpty {
                // Righe tipo [ar:Artista] o vuote: si saltano se il file è sincronizzato.
                if raw.hasPrefix("[") && raw.contains(":") && raw.hasSuffix("]") { continue }
                lines.append((nil, content))
                continue
            }
            timed = true
            for match in matches {
                guard let m = Range(match.range(at: 1), in: raw), let s = Range(match.range(at: 2), in: raw) else { continue }
                let minutes = Double(raw[m]) ?? 0
                let seconds = Double(raw[s].replacingOccurrences(of: ":", with: ".")) ?? 0
                lines.append((minutes * 60 + seconds, content))
            }
        }
        if timed {
            lines = lines.filter { $0.0 != nil }.sorted { ($0.0 ?? 0) < ($1.0 ?? 0) }
        }
        let result = lines.enumerated().map { Line(id: $0.offset, time: $0.element.0, text: $0.element.1) }
        guard result.contains(where: { !$0.text.isEmpty }) else { return nil }
        return Lyrics(lines: result, synced: timed, source: source)
    }
}

// MARK: - Risposte di Navidrome

struct LyricsListResponse: SubsonicBody {
    struct Line: Decodable {
        let start: Double?
        let value: String?
    }
    struct Structured: Decodable {
        let offset: Double?
        let synced: Bool?
        let line: [Line]?
    }
    struct Container: Decodable { let structuredLyrics: [Structured]? }
    let status: String
    let error: SubsonicAPIError?
    let lyricsList: Container?
}

struct LegacyLyricsResponse: SubsonicBody {
    struct Body: Decodable { let value: String? }
    let status: String
    let error: SubsonicAPIError?
    let lyrics: Body?
}

// MARK: - Ricerca del testo

/// Cerca il testo: prima nei tuoi file su Navidrome (testo dentro il file o .lrc accanto),
/// poi nell'archivio libero LRCLIB. I risultati restano in memoria finché l'app è aperta.
actor LyricsProvider {
    static let shared = LyricsProvider()

    private var cache: [String: Lyrics?] = [:]

    func lyrics(for song: Song, client: SubsonicClient?) async -> Lyrics? {
        if let cached = cache[song.id] { return cached }
        var result: Lyrics?
        if !song.isPodcast {
            if let client { result = await fromNavidrome(song, client: client) }
            if result == nil || result?.synced == false {
                if let online = await fromLRCLIB(song), online.synced || result == nil { result = online }
            }
        }
        cache[song.id] = result
        return result
    }

    private func fromNavidrome(_ song: Song, client: SubsonicClient) async -> Lyrics? {
        // Versione moderna (OpenSubsonic): righe con il tempo.
        if let response = try? await client.request("getLyricsBySongId", query: [URLQueryItem(name: "id", value: song.id)],
                                                    as: LyricsListResponse.self),
           let list = response.lyricsList?.structuredLyrics, !list.isEmpty {
            let best = list.first { $0.synced == true } ?? list[0]
            let offset = (best.offset ?? 0) / 1000
            let synced = best.synced == true
            let lines = (best.line ?? []).enumerated().map { index, line in
                Lyrics.Line(id: index,
                            time: synced ? max(((line.start ?? 0) / 1000) - offset, 0) : nil,
                            text: (line.value ?? "").trimmingCharacters(in: .whitespaces))
            }
            if lines.contains(where: { !$0.text.isEmpty }) {
                return Lyrics(lines: lines, synced: synced, source: "NAVIDROME")
            }
        }
        // Versione vecchia: testo semplice per artista e titolo.
        guard let artist = song.artist,
              let response = try? await client.request("getLyrics", query: [
                URLQueryItem(name: "artist", value: artist),
                URLQueryItem(name: "title", value: song.title)
              ], as: LegacyLyricsResponse.self),
              let text = response.lyrics?.value, !text.isEmpty else { return nil }
        return Lyrics.parseLRC(text, source: "NAVIDROME")
    }

    private struct LRCLIBResult: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
    }

    private func fromLRCLIB(_ song: Song) async -> Lyrics? {
        guard let artist = song.artist else { return nil }
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        var query = [URLQueryItem(name: "artist_name", value: artist),
                     URLQueryItem(name: "track_name", value: song.title)]
        if let album = song.album { query.append(URLQueryItem(name: "album_name", value: album)) }
        if let duration = song.duration { query.append(URLQueryItem(name: "duration", value: String(duration))) }
        components.queryItems = query
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("ReSound/1.0 (app personale)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let result = try? JSONDecoder().decode(LRCLIBResult.self, from: data) else { return nil }
        if let synced = result.syncedLyrics, let lyrics = Lyrics.parseLRC(synced, source: "LRCLIB") { return lyrics }
        if let plain = result.plainLyrics, let lyrics = Lyrics.parseLRC(plain, source: "LRCLIB") { return lyrics }
        return nil
    }
}
