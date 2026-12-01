import Foundation
import Network

/// Qualità dello streaming. "Originale" = il file così com'è; le altre fanno convertire
/// il brano in MP3 da Navidrome (meno dati, utile in macchina con la rete mobile).
enum StreamQuality: String, CaseIterable, Identifiable {
    case original, k320, k192, k128

    var id: String { rawValue }

    var label: String {
        switch self {
        case .original: return "ORIG"
        case .k320: return "320"
        case .k192: return "192"
        case .k128: return "128"
        }
    }

    var accessibilityName: String {
        switch self {
        case .original: return "Originale"
        case .k320: return "MP3 320 kbps"
        case .k192: return "MP3 192 kbps"
        case .k128: return "MP3 128 kbps"
        }
    }

    var maxBitRate: Int? {
        switch self {
        case .original: return nil
        case .k320: return 320
        case .k192: return 192
        case .k128: return 128
        }
    }
}

/// Le impostazioni dell'app, salvate sull'iPhone.
enum AppSettings {
    enum Keys {
        static let haptics = "settings.haptics"
        static let hapticLevel = "settings.hapticLevel"
        static let animations = "settings.animations"
        static let tilt = "settings.tilt"
        static let prefetch = "settings.prefetch"
        static let wifiQuality = "settings.quality.wifi"
        static let cellularQuality = "settings.quality.cellular"
    }

    /// Forza delle vibrazioni. Chi aveva spento le vibrazioni nella versione vecchia le ritrova spente.
    static var hapticLevel: HapticLevel {
        if let raw = UserDefaults.standard.object(forKey: Keys.hapticLevel) as? Int, let level = HapticLevel(rawValue: raw) {
            return level
        }
        let wasOn = UserDefaults.standard.object(forKey: Keys.haptics) as? Bool ?? true
        return wasOn ? .strong : .off
    }

    static var animationsEnabled: Bool {
        UserDefaults.standard.object(forKey: Keys.animations) as? Bool ?? true
    }

    /// Quanti brani scaricare in anticipo (0–5).
    static var prefetchCount: Int {
        UserDefaults.standard.object(forKey: Keys.prefetch) as? Int ?? 3
    }

    /// Qualità da usare adesso: dipende se sei in Wi-Fi o su rete mobile.
    static var currentQuality: StreamQuality {
        let key = NetworkMonitor.shared.isExpensive ? Keys.cellularQuality : Keys.wifiQuality
        return StreamQuality(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .original
    }
}

/// Sa se l'iPhone è su rete mobile (o hotspot) oppure su Wi-Fi.
final class NetworkMonitor: @unchecked Sendable {
    static let shared = NetworkMonitor()

    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var expensive = false

    var isExpensive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return expensive
    }

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock()
            self.expensive = path.isExpensive
            self.lock.unlock()
        }
        monitor.start(queue: DispatchQueue(label: "resound.network"))
    }
}
