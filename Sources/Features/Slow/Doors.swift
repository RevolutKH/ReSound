import UIKit

/// La Home che si apre (e si richiude) in due ante, come una console.
/// Funziona con due "fotografie" dello schermo: si fanno scorrere via sopra la sala.
@MainActor
enum Doors {
    private static var window: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
    }

    /// Da chiamare PRIMA di aprire la sala: fotografa la Home e la fa aprire in due.
    static func open(splitAt y: CGFloat, delay: TimeInterval = 0.45, duration: TimeInterval = 0.95) {
        guard let window else { return }
        let bounds = window.bounds
        let split = min(max(y, 80), bounds.height - 80)
        let topRect = CGRect(x: 0, y: 0, width: bounds.width, height: split)
        let bottomRect = CGRect(x: 0, y: split, width: bounds.width, height: bounds.height - split)
        guard let top = window.resizableSnapshotView(from: topRect, afterScreenUpdates: false, withCapInsets: .zero),
              let bottom = window.resizableSnapshotView(from: bottomRect, afterScreenUpdates: false, withCapInsets: .zero)
        else { return }
        top.frame = topRect
        bottom.frame = bottomRect
        for door in [top, bottom] {
            door.layer.shadowColor = UIColor.black.cgColor
            door.layer.shadowOpacity = 0.8
            door.layer.shadowRadius = 18
            window.addSubview(door)
        }
        // Segue l'interruttore "Animazioni" dell'app, non "Riduci movimento" di iOS
        // (come lo sfondo a LED): le ante sono parte dell'esperienza.
        if !AppSettings.animationsEnabled {
            UIView.animate(withDuration: 0.7, delay: 0.2, options: []) {
                top.alpha = 0
                bottom.alpha = 0
            } completion: { _ in
                top.removeFromSuperview()
                bottom.removeFromSuperview()
            }
            return
        }
        UIView.animate(withDuration: duration, delay: delay, options: [.curveEaseIn]) {
            top.frame.origin.y = -split - 30
            bottom.frame.origin.y = bounds.height + 30
        } completion: { _ in
            top.removeFromSuperview()
            bottom.removeFromSuperview()
            Haptics.play(.limit)
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay + duration * 0.55))
            Haptics.play(.medium)
        }
    }

    /// Chiusura: copre la sala con la sua fotografia, la Home torna sotto,
    /// e le due ante della Home si richiudono sopra.
    /// `changeState` toglie la sala (la Home torna visibile sotto la copertura).
    static func close(splitAt y: CGFloat, duration: TimeInterval = 0.85, changeState: @escaping () -> Void) {
        guard let window, let root = window.rootViewController?.view,
              let cover = window.snapshotView(afterScreenUpdates: false) else {
            changeState()
            return
        }
        cover.frame = window.bounds
        window.addSubview(cover)
        changeState()
        Task { @MainActor in
            // Un attimo per far disegnare la Home sotto la copertura.
            try? await Task.sleep(for: .seconds(0.12))
            let bounds = window.bounds
            let split = min(max(y, 80), bounds.height - 80)
            let topRect = CGRect(x: 0, y: 0, width: bounds.width, height: split)
            let bottomRect = CGRect(x: 0, y: split, width: bounds.width, height: bounds.height - split)
            guard AppSettings.animationsEnabled,
                  let top = root.resizableSnapshotView(from: topRect, afterScreenUpdates: true, withCapInsets: .zero),
                  let bottom = root.resizableSnapshotView(from: bottomRect, afterScreenUpdates: true, withCapInsets: .zero)
            else {
                UIView.animate(withDuration: 0.7) { cover.alpha = 0 } completion: { _ in cover.removeFromSuperview() }
                return
            }
            top.frame = topRect.offsetBy(dx: 0, dy: -split - 30)
            bottom.frame = bottomRect.offsetBy(dx: 0, dy: bounds.height - split + 30)
            for door in [top, bottom] {
                door.layer.shadowColor = UIColor.black.cgColor
                door.layer.shadowOpacity = 0.8
                door.layer.shadowRadius = 18
                window.addSubview(door)
            }
            UIView.animate(withDuration: duration, delay: 0.35, options: [.curveEaseOut]) {
                top.frame = topRect
                bottom.frame = bottomRect
            } completion: { _ in
                Haptics.play(.limit)
                cover.removeFromSuperview()
                top.removeFromSuperview()
                bottom.removeFromSuperview()
            }
        }
    }
}
