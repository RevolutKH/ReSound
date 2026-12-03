import Foundation
import Observation
import SwiftUI

/// Un album della sala d'ascolto (solo hi-res).
struct SlowAlbum: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let artist: String
    let coverArt: String?
    let year: Int?
    /// Es. "FLAC 24·96"
    let quality: String

    /// Lettera del divisorio nella cassa.
    var letter: String {
        let first = artist.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "#"
        return first.rangeOfCharacter(from: .letters) == nil ? "#" : first
    }
}

/// Stato della sala d'ascolto («Slow»): è una zona a parte dell'app.
/// Resta aperta anche se chiudi l'app o arriva una chiamata: quando torni sei ancora lì.
@MainActor
@Observable
final class SlowRoom {
    enum Phase: Equatable {
        case intro      // la camera arriva sul giradischi
        case crate      // la cassa dei dischi, vista dall'alto
        case turntable  // un disco è sul piatto
    }

    private enum Keys {
        static let open = "slow.open"
        static let album = "slow.album"
    }

    /// La sala è aperta?
    private(set) var isOpen: Bool
    /// Altezza sullo schermo della leva della Home quando l'hai alzata: lì parte la macro.
    private(set) var entryLeverY: CGFloat = 420
    var phase: Phase = .crate
    /// Il disco sul piatto (nil = piatto vuoto).
    private(set) var album: SlowAlbum?
    /// Brani del disco sul piatto, in ordine.
    private(set) var tracks: [Song] = []

    /// Catalogo degli album lossless (FLAC, ALAC, WAV, AIFF).
    private(set) var albums: [SlowAlbum] = []
    private(set) var isScanning = false
    private(set) var scanError: String?

    init() {
        isOpen = UserDefaults.standard.bool(forKey: Keys.open)
        if let data = UserDefaults.standard.data(forKey: Keys.album),
           let saved = try? JSONDecoder().decode(SlowAlbum.self, from: data) {
            album = saved
        }
        albums = Self.loadCache()
    }

    // MARK: - Entrare e uscire

    /// Leva alzata: si entra. La musica si ferma, si parte sempre dalla scelta di un disco.
    func enter(player: PlayerController, leverY: CGFloat = 420) {
        entryLeverY = leverY
        player.pause()
        player.purist = true
        album = nil
        tracks = []
        saveAlbum()
        phase = .intro
        isOpen = true
        UserDefaults.standard.set(true, forKey: Keys.open)
    }

    /// Leva abbassata: si spegne l'impianto e si torna in Home.
    func leave(player: PlayerController) {
        player.pause()
        player.purist = false
        isOpen = false
        UserDefaults.standard.set(false, forKey: Keys.open)
    }

    /// Riaprendo l'app dentro la sala: si torna dove eri.
    func restore(player: PlayerController) {
        guard isOpen else { return }
        player.purist = true
        if let album, player.currentSong?.albumId == album.id {
            tracks = player.queue
            phase = .turntable
        } else {
            album = nil
            phase = .crate
        }
    }

    // MARK: - Dischi

    /// Mette il disco sul piatto e lo fa suonare dall'inizio.
    func place(_ chosen: SlowAlbum, client: SubsonicClient, player: PlayerController) async throws {
        let full = try await client.album(id: chosen.id)
        let songs = (full.song ?? []).sorted { a, b in
            (a.discNumber ?? 1, a.track ?? 0) < (b.discNumber ?? 1, b.track ?? 0)
        }
        guard !songs.isEmpty else { return }
        album = chosen
        tracks = songs
        saveAlbum()
        phase = .turntable
        player.purist = true
        // Il braccio arriva sul primo solco, poi la puntina scende e parte la musica.
        try? await Task.sleep(for: .seconds(1.4))
        guard album?.id == chosen.id, isOpen else { return }
        player.play(songs)
    }

    /// Togli il disco: torna nella sua busta e nella cassa.
    func removeRecord(player: PlayerController) {
        player.pause()
        album = nil
        tracks = []
        saveAlbum()
        phase = .crate
    }

    private func saveAlbum() {
        if let album, let data = try? JSONEncoder().encode(album) {
            UserDefaults.standard.set(data, forKey: Keys.album)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.album)
        }
    }

    // MARK: - Catalogo hi-res

    /// Cerca nel server tutti gli album in alta risoluzione. Il risultato resta salvato sul telefono.
    func scan(client: SubsonicClient) async {
        guard !isScanning else { return }
        isScanning = true
        scanError = nil
        defer { isScanning = false }
        do {
            var found = try await Self.scanBySongs(client: client)
            if found == nil { found = try await Self.scanByAlbums(client: client) }
            let unique = Self.removeDuplicates(found ?? [])
            let sorted = unique.map(\.album).sorted {
                ($0.artist.lowercased(), $0.year ?? 0, $0.name.lowercased()) < ($1.artist.lowercased(), $1.year ?? 0, $1.name.lowercased())
            }
            albums = sorted
            Self.saveCache(sorted)
        } catch {
            if albums.isEmpty { scanError = error.localizedDescription }
        }
    }

    /// Nella cassa entrano gli album lossless: tutti i brani senza perdita (FLAC, ALAC, WAV, AIFF),
    /// qualità CD o superiore. Gli hi-res (24 bit, sopra 44,1 kHz) lo mostrano nell'etichetta.
    private static func isHiRes(_ song: Song) -> Bool {
        let suffix = (song.suffix ?? "").lowercased()
        let lossless: Set<String> = ["flac", "alac", "wav", "aif", "aiff"]
        if lossless.contains(suffix) { return true }
        // .m4a può essere ALAC (senza perdita, ha la profondità in bit) o AAC (compresso, non ce l'ha).
        if suffix == "m4a", let depth = song.bitDepth, depth >= 16 { return true }
        return false
    }

    /// Metodo veloce: Navidrome restituisce tutti i brani con una ricerca vuota.
    /// nil = il server non lo permette.
    /// Un album trovato, con i dati per scegliere la copia migliore se è doppio.
    private struct Candidate {
        let album: SlowAlbum
        let bitDepth: Int
        let sampleRate: Int
        let bitRate: Int

        init(album: SlowAlbum, song: Song) {
            self.album = album
            bitDepth = song.bitDepth ?? 0
            sampleRate = song.samplingRate ?? 0
            bitRate = song.bitRate ?? 0
        }

        /// Stesso artista e stesso titolo = stesso album (maiuscole, accenti e spazi non contano).
        var key: String {
            func norm(_ text: String) -> String {
                text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                    .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }
            return norm(album.artist) + "|" + norm(album.name)
        }

        func isBetter(than other: Candidate) -> Bool {
            (bitDepth, sampleRate, bitRate) > (other.bitDepth, other.sampleRate, other.bitRate)
        }
    }

    /// Album presenti due volte sul NAS: resta solo la copia con la qualità più alta
    /// (se sono identiche, la prima).
    private static func removeDuplicates(_ candidates: [Candidate]) -> [Candidate] {
        var best: [String: Candidate] = [:]
        var order: [String] = []
        for candidate in candidates {
            let key = candidate.key
            if let current = best[key] {
                if candidate.isBetter(than: current) { best[key] = candidate }
            } else {
                best[key] = candidate
                order.append(key)
            }
        }
        return order.compactMap { best[$0] }
    }

    private static func scanBySongs(client: SubsonicClient) async throws -> [Candidate]? {
        var offset = 0
        let page = 500
        var groups: [String: (first: Song, allHiRes: Bool)] = [:]
        var order: [String] = []
        while true {
            let result = try await client.search("", artistCount: 0, albumCount: 0, songCount: page, songOffset: offset)
            let songs = result.song ?? []
            if offset == 0 && songs.isEmpty { return nil }
            for song in songs {
                guard let albumId = song.albumId else { continue }
                if let existing = groups[albumId] {
                    groups[albumId] = (existing.first, existing.allHiRes && isHiRes(song))
                } else {
                    groups[albumId] = (song, isHiRes(song))
                    order.append(albumId)
                }
            }
            if songs.count < page { break }
            offset += page
            if offset > 200_000 { break }
        }
        return order.compactMap { id in
            guard let group = groups[id], group.allHiRes else { return nil }
            let s = group.first
            return Candidate(album: SlowAlbum(id: id, name: s.album ?? "Senza titolo", artist: s.artist ?? "Artista sconosciuto",
                                              coverArt: s.coverArt, year: s.year, quality: s.qualityLabel),
                             song: s)
        }
    }

    /// Metodo lento (se la ricerca vuota non funziona): album per album.
    private static func scanByAlbums(client: SubsonicClient) async throws -> [Candidate] {
        var all: [Album] = []
        var offset = 0
        while true {
            let page = try await client.albumList(type: "alphabeticalByArtist", size: 500, offset: offset)
            all += page
            if page.count < 500 { break }
            offset += 500
        }
        var result: [Candidate] = []
        for album in all {
            guard let full = try? await client.album(id: album.id), let songs = full.song, !songs.isEmpty,
                  songs.allSatisfy(isHiRes) else { continue }
            result.append(Candidate(album: SlowAlbum(id: album.id, name: album.name, artist: album.artist ?? "Artista sconosciuto",
                                                     coverArt: album.coverArt, year: album.year, quality: songs[0].qualityLabel),
                                    song: songs[0]))
        }
        return result
    }

    private static var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("slow-lossless.json")
    }

    private static func loadCache() -> [SlowAlbum] {
        guard let data = try? Data(contentsOf: cacheURL) else { return [] }
        return (try? JSONDecoder().decode([SlowAlbum].self, from: data)) ?? []
    }

    private static func saveCache(_ albums: [SlowAlbum]) {
        if let data = try? JSONEncoder().encode(albums) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }
}

/// Vero quando la sala d'ascolto copre l'app: le animazioni che stanno sotto si fermano
/// (non si vedono e scalderebbero il telefono per niente).
private struct RoomCoversKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var roomCovers: Bool {
        get { self[RoomCoversKey.self] }
        set { self[RoomCoversKey.self] = newValue }
    }
}
