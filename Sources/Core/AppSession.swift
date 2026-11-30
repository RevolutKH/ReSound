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
        static let url = "server.url"
        static let user = "server.user"
        static let password = "server.password"
    }

    var state: State = .checking
    var client: SubsonicClient?
    var serverInfo: ServerInfo?

    /// Ultimi dati usati, per precompilare il login.
    var lastURL: String { UserDefaults.standard.string(forKey: Keys.url) ?? "" }
    var lastUser: String { UserDefaults.standard.string(forKey: Keys.user) ?? "" }

    /// All'avvio: se ci sono credenziali salvate, entra subito.
    func restore() async {
        let defaults = UserDefaults.standard
        guard
            let urlString = defaults.string(forKey: Keys.url),
            let url = URL(string: urlString),
            let user = defaults.string(forKey: Keys.user),
            let password = KeychainStore.load(account: Keys.password)
        else {
            state = .loggedOut
            return
        }

        let client = SubsonicClient(credentials: ServerCredentials(url: url, username: user, password: password))
        self.client = client
        state = .loggedIn
        serverInfo = try? await client.ping()
    }

    /// Prova a collegarsi; se funziona salva i dati.
    func login(address: String, username: String, password: String) async throws {
        guard let url = Self.normalize(address) else {
            throw SubsonicError.invalidURL
        }
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let client = SubsonicClient(credentials: ServerCredentials(url: url, username: user, password: password))
        let info = try await client.ping()

        let defaults = UserDefaults.standard
        defaults.set(url.absoluteString, forKey: Keys.url)
        defaults.set(user, forKey: Keys.user)
        KeychainStore.save(password, account: Keys.password)

        self.client = client
        self.serverInfo = info
        state = .loggedIn
    }

    func logout() {
        KeychainStore.delete(account: Keys.password)
        client = nil
        serverInfo = nil
        state = .loggedOut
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
