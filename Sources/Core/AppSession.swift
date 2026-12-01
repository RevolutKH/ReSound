import Foundation
import Observation

/// Stato generale dell'app: chi è collegato e a quale server.
@MainActor
@Observable
final class AppSession {
    enum State: Equatable {
        case checking
        case loggedOut
        case loggedIn
    }

    private enum Keys {
        // Vecchio accesso singolo (prima dei profili): viene convertito nel primo profilo.
        static let url = "server.url"
        static let user = "server.user"
        static let password = "server.password"
        // Profili
        static let accounts = "accounts.list"
        static let current = "accounts.current"
        static func passwordKey(_ id: String) -> String { "password." + id }
    }

    /// Un profilo: un utente di Navidrome salvato sul telefono.
    struct Account: Codable, Identifiable, Hashable {
        let id: String
        var url: URL
        var username: String
    }

    var state: State = .checking
    var client: SubsonicClient? {
        didSet { player.client = client }
    }
    var serverInfo: ServerInfo?

    /// Profili salvati e quello in uso.
    private(set) var accounts: [Account] = []
    private(set) var currentAccountId: String?
    var currentAccount: Account? { accounts.first { $0.id == currentAccountId } }

    /// Il lettore musicale (unico per tutta l'app).
    let player = PlayerController()

    /// I 6 preset della radio.
    let radioPresets = RadioPresets()

    /// I podcast seguiti e i loro episodi.
    let podcastStore = PodcastStore()

    /// Il saluto della Home, scelto una volta a ogni apertura dell'app.
    var greeting: String?

    /// Podcast da aprire nella scheda Podcast (es. dal tasto PUNTATE del player).
    var podcastToOpen: Podcast?

    /// Preferiti cambiati in questa sessione (id -> preferito sì/no).
    var starOverrides: [String: Bool] = [:]

    /// Ultimi dati usati, per precompilare il login.
    var lastURL: String { currentAccount?.url.absoluteString ?? accounts.first?.url.absoluteString ?? "" }
    var lastUser: String { currentAccount?.username ?? "" }

    /// All'avvio: se c'è un profilo salvato, entra subito e riprende la coda dal server.
    func restore() async {
        loadAccounts()
        migrateOldLogin()
        guard let account = currentAccount ?? accounts.first,
              let password = KeychainStore.load(account: Keys.passwordKey(account.id)) else {
            state = .loggedOut
            return
        }
        await activate(account, password: password)
    }

    /// Prova a collegarsi; se funziona salva il profilo (o lo aggiorna) e lo usa.
    func login(address: String, username: String, password: String) async throws {
        guard let url = Self.normalize(address) else {
            throw SubsonicError.invalidURL
        }
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let client = SubsonicClient(credentials: ServerCredentials(url: url, username: user, password: password))
        _ = try await client.ping()

        let account: Account
        if let existing = accounts.first(where: { $0.url == url && $0.username.lowercased() == user.lowercased() }) {
            account = existing
        } else {
            account = Account(id: UUID().uuidString, url: url, username: user)
            accounts.append(account)
        }
        KeychainStore.save(password, account: Keys.passwordKey(account.id))
        saveAccounts()
        await leaveCurrentProfile()
        await activate(account, password: password)
    }

    /// Passa a un altro profilo: salva la coda di chi esce, poi carica quella di chi entra.
    func switchTo(_ account: Account) async {
        guard account.id != currentAccountId,
              let password = KeychainStore.load(account: Keys.passwordKey(account.id)) else { return }
        await leaveCurrentProfile()
        await activate(account, password: password)
    }

    /// Esce dal profilo in uso e lo toglie dal telefono. Se ce ne sono altri, passa al primo.
    func logout() {
        guard let id = currentAccountId else { return }
        player.stop()
        starOverrides = [:]
        KeychainStore.delete(account: Keys.passwordKey(id))
        accounts.removeAll { $0.id == id }
        currentAccountId = nil
        client = nil
        serverInfo = nil
        saveAccounts()
        if let next = accounts.first, let password = KeychainStore.load(account: Keys.passwordKey(next.id)) {
            Task { await activate(next, password: password) }
        } else {
            state = .loggedOut
        }
    }

    /// Toglie un profilo che non è in uso.
    func remove(_ account: Account) {
        guard account.id != currentAccountId else { return }
        KeychainStore.delete(account: Keys.passwordKey(account.id))
        accounts.removeAll { $0.id == account.id }
        saveAccounts()
    }

    private func activate(_ account: Account, password: String) async {
        let client = SubsonicClient(credentials: ServerCredentials(url: account.url, username: account.username,
                                                                   password: password))
        currentAccountId = account.id
        saveAccounts()
        starOverrides = [:]
        self.client = client
        state = .loggedIn
        serverInfo = try? await client.ping()
        await player.restoreFromServer()
    }

    private func leaveCurrentProfile() async {
        guard client != nil else { return }
        await player.saveQueueNow()
        player.stop()
    }

    private func loadAccounts() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Keys.accounts),
           let saved = try? JSONDecoder().decode([Account].self, from: data) {
            accounts = saved
        }
        currentAccountId = defaults.string(forKey: Keys.current)
    }

    private func saveAccounts() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(accounts) {
            defaults.set(data, forKey: Keys.accounts)
        }
        defaults.set(currentAccountId, forKey: Keys.current)
    }

    /// Il vecchio accesso (un solo utente) diventa il primo profilo.
    private func migrateOldLogin() {
        let defaults = UserDefaults.standard
        guard accounts.isEmpty,
              let urlString = defaults.string(forKey: Keys.url), let url = URL(string: urlString),
              let user = defaults.string(forKey: Keys.user),
              let password = KeychainStore.load(account: Keys.password) else { return }
        let account = Account(id: UUID().uuidString, url: url, username: user)
        KeychainStore.save(password, account: Keys.passwordKey(account.id))
        accounts = [account]
        currentAccountId = account.id
        saveAccounts()
        KeychainStore.delete(account: Keys.password)
        defaults.removeObject(forKey: Keys.url)
        defaults.removeObject(forKey: Keys.user)
    }

    // MARK: - Preferiti

    func isStarred(id: String, initial: String?) -> Bool {
        starOverrides[id] ?? (initial != nil)
    }

    func toggleStar(song: Song) {
        setStar(!isStarred(id: song.id, initial: song.starred), id: song.id) { client, starred in
            try await client.setStarred(starred, songId: song.id)
        }
    }

    func toggleStar(album: Album) {
        setStar(!isStarred(id: album.id, initial: album.starred), id: album.id) { client, starred in
            try await client.setStarred(starred, albumId: album.id)
        }
    }

    func toggleStar(artist: Artist) {
        setStar(!isStarred(id: artist.id, initial: artist.starred), id: artist.id) { client, starred in
            try await client.setStarred(starred, artistId: artist.id)
        }
    }

    private func setStar(_ starred: Bool, id: String,
                         call: @escaping (SubsonicClient, Bool) async throws -> Void) {
        guard let client else { return }
        starOverrides[id] = starred
        Task {
            do {
                try await call(client, starred)
            } catch {
                starOverrides[id] = !starred
            }
        }
    }

    /// Accetta anche indirizzi scritti "a mano": aggiunge http:// e toglie la / finale.
    static func normalize(_ address: String) -> URL? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            text = "http://" + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), url.host != nil else { return nil }
        return url
    }
}
