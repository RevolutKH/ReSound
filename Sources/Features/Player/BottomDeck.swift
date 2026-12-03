import SwiftUI

/// Il modulo in basso: mini-player (quando c'è musica) + 5 tasti uguali.
struct BottomDeck: View {
    @Environment(PlayerController.self) private var player
    @Binding var tab: AppTab

    var body: some View {
        VStack(spacing: 10) {
            if showMini {
                MiniPlayerPanel(openRadio: { tab = .radio })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(spacing: 8) {
                ForEach(AppTab.allCases, id: \.self) { item in
                    DeckKey(item: item, isActive: tab == item, accent: player.palette.accent) {
                        tab = item
                    }
                }
            }
        }
        .padding(10)
        .padding(.bottom, 2)
        .chassis(cornerRadius: 26)
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: showMini)
    }

    /// Sulla scheda Radio, con la radio accesa, il mini-player sparisce: il display fa già da player.
    private var showMini: Bool {
        player.hasMedia && !(tab == .radio && player.station != nil)
    }
}

/// Tasto della barra: tutti uguali, quello attivo ha il disegno acceso.
struct DeckKey: View {
    let item: AppTab
    let isActive: Bool
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                DeckIconView(icon: item.icon, color: isActive ? accent : Theme.ink)
                    .shadow(color: isActive ? accent.opacity(0.8) : .clear, radius: 4)
                Text(item.title)
                    .font(.doto(9, black: true))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 2)
        }
        .buttonStyle(HardKeyStyle(kind: .dark, haptic: .click, cornerRadius: 14))
        .frame(height: 56)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(item.accessibilityName)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// Mini-player dentro il modulo: tocca per aprire, scorri per cambiare brano.
struct MiniPlayerPanel: View {
    /// Con la radio accesa, il tocco porta alla scheda Radio (è il suo "player").
    var openRadio: () -> Void = {}
    @Environment(PlayerController.self) private var player

    @State private var dragOffset: CGFloat = 0
    private let swipeThreshold: CGFloat = 60

    var body: some View {
        if player.hasMedia {
            HStack(spacing: 12) {
                HStack(spacing: 12) {
                    info
                    Spacer(minLength: 4)
                }
                .offset(x: dragOffset)
                .opacity(Double(1 - min(abs(dragOffset) / CGFloat(220), CGFloat(0.7))))
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture { open() }

                HardKey(kind: .hot(player.palette.key), haptic: .heavy, size: 48,
                        accessibilityLabel: player.isPlaying ? "Pausa" : "Riproduci",
                        action: { player.togglePlayPause() }) {
                    GlyphView(glyph: player.isPlaying ? .pause : .play, size: 18)
                }
                if player.currentSong?.isPodcast == true {
                    // Podcast: +30 secondi al posto di "successivo".
                    HardKey(haptic: .medium, size: 48, accessibilityLabel: "Avanti 30 secondi", action: { player.skip(by: 30) }) {
                        Text("+30").font(.doto(14, black: true))
                    }
                } else {
                    HardKey(haptic: .medium, size: 48, accessibilityLabel: "Successivo", action: { player.next() }) {
                        GlyphView(glyph: .next, size: 20)
                    }
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [player.palette.accent.opacity(0.18), player.palette.key.bottom.opacity(0.06)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            )
            .gesture(swipeGesture)
            .accessibilityAction(named: "Apri player") { open() }
        }
    }

    /// Copertina e testi: del brano, oppure della stazione radio.
    @ViewBuilder
    private var info: some View {
        if let station = player.station {
            StationLogo(station: station, size: 46, cornerRadius: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(station.name)
                    .font(.doto(14, black: true))
                    .lineLimit(1)
                Text(player.streamTitle ?? "In diretta")
                    .font(.doto(12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    LED(on: player.isPlaying && !player.isBuffering, color: Theme.ledRed, size: 5)
                    Text(player.isBuffering ? "SINTONIZZO" : (player.isPlaying ? "IN ONDA" : "PAUSA"))
                        .font(.doto(9, black: true))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(.top, 3)
            }
        } else if let song = player.currentSong {
            ArtworkImage(song: song, size: 120, cornerRadius: 10)
                .frame(width: 46, height: 46)
                // Da qui "nasce" il player quando lo apri, e qui rientra quando lo chiudi.
                .playerZoomSource()

            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.doto(14, black: true))
                    .lineLimit(1)
                Text(song.artist ?? "")
                    .font(.doto(12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                ProgressLEDs(progress: player.progress,
                             accent: player.palette.accent,
                             isPlaying: player.isPlaying && AppSettings.animationsEnabled,
                             pulse: { player.currentPulse() })
                    .padding(.top, 3)
            }
        }
    }

    private func open() {
        if player.station != nil {
            openRadio()
        } else {
            Haptics.play(.open)
            player.showFullPlayer = true
        }
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                dragOffset = value.translation.width * 0.7
            }
            .onEnded { value in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                if abs(horizontal) > abs(vertical) {
                    if horizontal < -swipeThreshold {
                        slide(direction: -1) { player.next() }
                    } else if horizontal > swipeThreshold {
                        slide(direction: 1) { player.previous(alwaysChangeTrack: true) }
                    } else {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { dragOffset = 0 }
                    }
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { dragOffset = 0 }
                    if vertical < -30 { open() }
                }
            }
    }

    private func slide(direction: CGFloat, change: @escaping () -> Void) {
        Haptics.play(.swipe)
        withAnimation(.easeIn(duration: 0.15)) {
            dragOffset = direction * 260
        } completion: {
            change()
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { dragOffset = -direction * 260 }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) { dragOffset = 0 }
        }
    }
}

/// 24 LED di avanzamento: quello attuale pulsa a tempo.
struct ProgressLEDs: View {
    var progress: Double
    var accent: Color
    var isPlaying: Bool
    var pulse: () -> Double
    private let count = 24
    @Environment(\.roomCovers) private var covered

    var body: some View {
        TimelineView(.animation(paused: !isPlaying || covered)) { _ in
            let beat = isPlaying ? pulse() : 0
            let lit = Int((progress * Double(count)).rounded(.down))
            HStack(spacing: 2) {
                ForEach(0..<count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(i < lit ? accent : (i == lit ? accent.opacity(0.55 + 0.45 * beat) : Theme.ledOff))
                        .frame(width: 4, height: 4)
                        .scaleEffect(i == lit ? 1 + 0.5 * beat : 1)
                        .shadow(color: i == lit ? accent : .clear, radius: 3)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
