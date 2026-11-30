import SwiftUI

/// Mini-player in basso, sopra le schede (stile Apple Music).
struct MiniPlayerBar: View {
    @Environment(PlayerController.self) private var player

    /// Spostamento orizzontale mentre scorri col dito.
    @State private var dragOffset: CGFloat = 0
    /// Cambia a ogni scorrimento riuscito: fa partire la vibrazione leggera.
    @State private var swipeCount = 0

    private let swipeThreshold: CGFloat = 60

    var body: some View {
        if let song = player.currentSong {
            HStack(spacing: 12) {
                HStack(spacing: 12) {
                    ArtworkImage(coverArt: song.coverArt, size: 120, cornerRadius: 8)
                        .frame(width: 44, height: 44)
                        .shadow(color: .black.opacity(0.3), radius: 4, y: 2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(song.artist ?? "")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)
                }
                .offset(x: dragOffset)
                .opacity(1 - min(abs(dragOffset) / 220, 0.7))
                .clipped()

                Button {
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 40, height: 40)
                }

                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 6)
            .padding(.vertical, 8)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Theme.stroke, lineWidth: 1)
                    )
            }
            .overlay(alignment: .bottom) {
                MiniProgressLine()
                    .padding(.horizontal, 18)
                    .padding(.bottom, 1)
            }
            .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
            .onTapGesture { player.showFullPlayer = true }
            .gesture(swipeGesture)
            .sensoryFeedback(.impact(weight: .light), trigger: swipeCount)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Scorri a sinistra: brano successivo. A destra: precedente. In su: apre il player.
    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                let horizontal = value.translation.width
                guard abs(horizontal) > abs(value.translation.height) else { return }
                // Il testo segue il dito, con un po' di "resistenza"
                dragOffset = horizontal * 0.7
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
                    if vertical < -30 { player.showFullPlayer = true }
                }
            }
    }

    /// Il brano attuale esce da un lato, il nuovo entra dall'altro.
    private func slide(direction: CGFloat, change: @escaping () -> Void) {
        swipeCount += 1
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

/// Sottile barra di avanzamento sotto il mini-player.
private struct MiniProgressLine: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(Theme.accent)
                .frame(width: geo.size.width * player.progress, height: 2)
                .animation(.linear(duration: 0.5), value: player.progress)
        }
        .frame(height: 2)
    }
}
