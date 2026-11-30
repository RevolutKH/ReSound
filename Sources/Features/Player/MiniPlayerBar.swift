import SwiftUI

/// Mini-player in basso, sopra le schede (stile Apple Music).
struct MiniPlayerBar: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        if let song = player.currentSong {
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
            .gesture(
                DragGesture(minimumDistance: 20).onEnded { value in
                    if value.translation.height < -30 { player.showFullPlayer = true }
                }
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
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
