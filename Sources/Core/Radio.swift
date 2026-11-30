import Foundation
import Observation

// MARK: - Stazione

/// Una stazione radio: da Navidrome o dal catalogo Radio Browser.
struct RadioStation: Codable, Hashable, Identifiable {
    enum Source: String, Codable { case navidrome, radioBrowser }

    let id: String
    var name: String
    var streamURL: URL
    var logoURL: URL?
    var homepage: URL?
    var country: String?
    var codec: String?
    var bitrate: Int?
    var tags: String?
    var source: Source

    static func == (lhs: RadioStation, rhs: RadioStation) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// Riga di dettagli per il display: "IT · MP3 128K".
    var detail: String {
        var parts: [String] = []
        if let country, !country.isEmpty { parts.append(country.uppercased()) }
        var format = (codec ?? "").uppercased()
        if let bitrate, bitrate > 0 { format += format.isEmpty ? "\(bitrate)K" : " \(bitrate)K" }
        if !format.isEmpty { parts.append(format) }
        if parts.isEmpty { parts.append(source == .navidrome ? "NAVIDROME" : "WEB RADIO") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Radio Browser (catalogo libero e open-source di radio)

enum RadioBrowser {
    /// Più server dello stesso catalogo: se uno non risponde si prova il successivo.
    private static let hosts = [
        "https://de1.api.radio-browser.info",
        "https://nl1.api.radio-browser.info",
        "https://at1.api.radio-browser.info",
        "https://api.radio-browser.info"
    ]

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.httpAdditionalHeaders = ["User-Agent": "ReSound/1.0"]
        return URLSession(configuration: config)
    }()

    private struct RBStation: Decodable {
        let stationuuid: String
        let name: String?
        let url: String?
        let url_resolved: String?
        let favicon: String?
        let homepage: String?
        let countrycode: String?
        let codec: String?
        let bitrate: Int?
        let tags: String?
    }

    private static func get(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
        var lastError: Error = URLError(.cannotConnectToHost)
        for host in hosts {
            guard var components = URLComponents(string: host + path) else { continue }
            if !query.isEmpty { components.queryItems = query }
            guard let url = components.url else { continue }
            do {
                let (data, response) = try await session.data(from: url)
                if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                    return data
                }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private static func stations(_ path: String, query: [URLQueryItem]) async throws -> [RadioStation] {
        let data = try await get(path, query: query)
        let list = try JSONDecoder().decode([RBStation].self, from: data)
        var seen = Set<String>()
        return list.compactMap { item in
            let address = (item.url_resolved?.isEmpty == false ? item.url_resolved : item.url) ?? ""
            guard let stream = URL(string: address.trimmingCharacters(in: .whitespaces)),
                  let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty
            else { return nil }
            // Lo stesso nome compare spesso più volte: si tiene la versione più ascoltata.
            let key = name.lowercased()
            guard !seen.contains(key) else { return nil }
            seen.insert(key)
            return RadioStation(id: "rb-" + item.stationuuid,
                                name: name,
                                streamURL: stream,
                                logoURL: item.favicon.flatMap { $0.isEmpty ? nil : URL(string: $0) },
                                homepage: item.homepage.flatMap { URL(string: $0) },
                                country: item.countrycode,
                                codec: item.codec,
                                bitrate: item.bitrate,
                                tags: item.tags,
                                source: .radioBrowser)
        }
    }

    /// Cerca per nome (ordinate dalle più ascoltate, senza quelle guaste).
    static func search(_ text: String) async throws -> [RadioStation] {
        try await stations("/json/stations/search", query: [
            URLQueryItem(name: "name", value: text),
            URLQueryItem(name: "order", value: "clickcount"),
            URLQueryItem(name: "reverse", value: "true"),
            URLQueryItem(name: "hidebroken", value: "true"),
            URLQueryItem(name: "limit", value: "60")
        ])
    }

    /// Le più ascoltate di un paese (di base l'Italia).
    static func top(countryCode: String = "IT") async throws -> [RadioStation] {
        try await stations("/json/stations/search", query: [
            URLQueryItem(name: "countrycode", value: countryCode),
            URLQueryItem(name: "order", value: "clickcount"),
            URLQueryItem(name: "reverse", value: "true"),
            URLQueryItem(name: "hidebroken", value: "true"),
            URLQueryItem(name: "limit", value: "40")
        ])
    }

    /// Cerca nel catalogo la stazione con lo stesso indirizzo (per trovare logo e formato).
    static func match(streamURL: URL, name: String) async -> RadioStation? {
        if let found = try? await stations("/json/stations/byurl", query: [
            URLQueryItem(name: "url", value: streamURL.absoluteString)
        ]).first {
            return found
        }
        return try? await stations("/json/stations/search", query: [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "name_exact", value: "true"),
            URLQueryItem(name: "order", value: "clickcount"),
            URLQueryItem(name: "reverse", value: "true"),
            URLQueryItem(name: "limit", value: "1")
        ]).first
    }

    /// Segnala al catalogo che la stazione è stata ascoltata (così resta "viva" nelle classifiche).
    static func countClick(_ station: RadioStation) async {
        guard station.source == .radioBrowser, station.id.hasPrefix("rb-") else { return }
        _ = try? await get("/json/url/" + station.id.dropFirst(3))
    }
}

// MARK: - Indirizzi .pls e .m3u

enum RadioStreamResolver {
    /// Alcune radio danno un file playlist (.pls/.m3u) invece dell'audio: si legge il primo indirizzo dentro.
    static func resolve(_ url: URL) async -> URL {
        let ext = url.pathExtension.lowercased()
        guard ext == "pls" || ext == "m3u" else { return url }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { return url }
        for rawLine in text.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if ext == "pls" {
                guard line.lowercased().hasPrefix("file"), let eq = line.firstIndex(of: "=") else { continue }
                line = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            }
            if line.lowercased().hasPrefix("http"), let found = URL(string: line) {
                return found
            }
        }
        return url
    }
}

// MARK: - I 6 preset

@MainActor
@Observable
final class RadioPresets {
    static let count = 6
    private static let key = "radio.presets"

    private(set) var slots: [RadioStation?]

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([RadioStation?].self, from: data) {
            slots = Array((saved + Array(repeating: nil, count: Self.count)).prefix(Self.count))
        } else {
            slots = Array(repeating: nil, count: Self.count)
        }
    }

    var filled: [RadioStation] { slots.compactMap { $0 } }

    func index(of station: RadioStation?) -> Int? {
        guard let station else { return nil }
        return slots.firstIndex { $0?.id == station.id }
    }

    func set(_ station: RadioStation?, at index: Int) {
        guard slots.indices.contains(index) else { return }
        slots[index] = station
        if let data = try? JSONEncoder().encode(slots) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    /// Aggiorna logo e dettagli di una stazione già salvata (es. trovati dopo su Radio Browser).
    func refresh(_ station: RadioStation) {
        guard let index = index(of: station) else { return }
        set(station, at: index)
    }
}
