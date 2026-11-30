import Foundation

/// Ogni risposta Subsonic in JSON è racchiusa in { "subsonic-response": { ... } }
struct SubsonicEnvelope<Body: Decodable>: Decodable {
    let response: Body

    enum CodingKeys: String, CodingKey {
        case response = "subsonic-response"
    }
}

/// Campi presenti in tutte le risposte.
protocol SubsonicBody: Decodable {
    var status: String { get }
    var error: SubsonicAPIError? { get }
}

struct SubsonicAPIError: Decodable {
    let code: Int
    let message: String?
}

/// Risposta base (es. ping): dice anche che server è e che versione.
struct ServerInfo: SubsonicBody {
    let status: String
    let error: SubsonicAPIError?
    let version: String?
    let type: String?
    let serverVersion: String?
    let openSubsonic: Bool?
}

/// Dati di accesso al server.
struct ServerCredentials: Equatable {
    var url: URL
    var username: String
    var password: String
}
