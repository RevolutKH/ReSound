import SwiftUI

/// Il player "nasce" dalla copertina del mini-player e ci rientra quando lo chiudi
/// (transizione zoom di iOS 18 e successivi). Su iOS 17 resta la tendina classica.
enum PlayerZoom {
    static let id = "nowPlaying"
}

private struct PlayerZoomNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var playerZoomNamespace: Namespace.ID? {
        get { self[PlayerZoomNamespaceKey.self] }
        set { self[PlayerZoomNamespaceKey.self] = newValue }
    }
}

/// Segna da dove parte lo zoom (la copertina del mini-player).
private struct PlayerZoomSource: ViewModifier {
    @Environment(\.playerZoomNamespace) private var namespace

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let namespace {
            content.matchedTransitionSource(id: PlayerZoom.id, in: namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        } else {
            content
        }
    }
}

/// Applica lo zoom al player a schermo intero.
private struct PlayerZoomDestination: ViewModifier {
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.navigationTransition(.zoom(sourceID: PlayerZoom.id, in: namespace))
        } else {
            content
        }
    }
}

extension View {
    func playerZoomSource() -> some View {
        modifier(PlayerZoomSource())
    }

    func playerZoomDestination(_ namespace: Namespace.ID) -> some View {
        modifier(PlayerZoomDestination(namespace: namespace))
    }
}

/// Con lo zoom, è iOS a gestire il "trascina giù per chiudere" (il player rimpicciolisce sotto il dito).
var systemHandlesPlayerDismiss: Bool {
    if #available(iOS 18.0, *) { return true }
    return false
}
