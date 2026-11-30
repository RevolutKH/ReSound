import Foundation
import CryptoKit

/// Autenticazione Subsonic "token + salt":
/// la password non viaggia mai in chiaro, ma come MD5(password + salt).
enum SubsonicAuth {
    static func makeSalt(length: Int = 12) -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<length).map { _ in chars.randomElement()! })
    }

    static func token(password: String, salt: String) -> String {
        let digest = Insecure.MD5.hash(data: Data((password + salt).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
