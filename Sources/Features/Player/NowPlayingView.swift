import SwiftUI
import AVKit
import MediaPlayer

/// Player a schermo intero.
struct NowPlayingView: View {
    @Environment(PlayerController.self) private var player
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var tint: Color = Theme.purple
    @State private var showQueue = false
    @State private var scrubTime: Double?

    var body: some View {
        ZStack {
            background

            if let song = player.currentSong {
                VStack(spacing: 0) {
                    topBar
                        .padding(.top, 14)

                    Spacer(minLength: 16)

                    ArtworkImage(coverArt: song.coverArt, size: 800, cornerRadius: 16) { image in
                        if let color = ArtworkColors.backgroundColor(from: image) {
                            withAnimation(.easeInOut(duration: 0.8)) { tint = color }
                        }
                    }
                    .padding(.horizontal, player.isPlaying ? 28 : 64)
                    .shadow(color: .black.opacity(player.isPlaying ? 0.5 : 0.25),
                            radius: player.isPlaying ? 30 : 12, y: 14)
                    .animation(.spring(response: 0.5, dampingFraction: 0.7), value: player.isPlaying)
                    .gesture(swipeGesture)

                    Spacer(minLength: 24)

                    titleRow(song)
                        .padding(.horizontal, 28)

                    progressSection
                        .padding(.horizontal, 28)
                        .padding(.top, 22)

                    controls
                        .padding(.horizontal, 28)
                        .padding(.top, 18)

                    volumeRow
                        .padding(.horizontal, 28)
                        .padding(.top, 24)

                    bottomRow
                        .padding(.horizontal, 40)
                        .padding(.top, 18)
                        .padding(.bottom, 12)
                }
            } else {
                EmptyStateView(icon: "music.note", text: "Niente in riproduzione")
            }
        }
        .sheet(isPresented: $showQueue) {
            QueueView()
                .presentationDetents([.medium, .large])
                .presentationBackground(.ultraThinMaterial)
        }
        .onChange(of: player.currentSong == nil) { _, isEmpty in
            if isEmpty { dismiss() }
        }
    }

    // MARK: - Parti

    private var background: some View {
        LinearGradient(colors: [tint, tint.opacity(0.55), Theme.background],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.8), value: tint)
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            Spacer()
            Capsule()
                .fill(.white.opacity(0.35))
                .frame(width: 40, height: 5)
            Spacer()
            Button { showQueue = true } label: {
                Image(systemName: "list.bullet")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
    }

    private func titleRow(_ song: Song) -> some View {
        let starred = session.isStarred(id: song.id, initial: song.starred)
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(song.artist ?? "")
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer()
            Button {
                session.toggleStar(song: song)
            } label: {
                Image(systemName: starred ? "heart.fill" : "heart")
                    .font(.title2)
                    .foregroundStyle(starred ? Theme.accent : .white.opacity(0.8))
                    .symbolEffect(.bounce, value: starred)
                    .frame(width: 44, height: 44)
            }
        }
    }

    private var progressSection: some View {
        let shownTime = scrubTime ?? player.currentTime
        let fraction = player.duration > 0 ? min(max(shownTime / player.duration, 0), 1) : 0
        return VStack(spacing: 6) {
            ScrubBar(value: fraction) { newFraction in
                scrubTime = newFraction * player.duration
            } onEnded: { newFraction in
                player.seek(to: newFraction * player.duration)
                scrubTime = nil
            }

            HStack {
                Text(Format.time(Int(shownTime)))
                Spacer()
                if player.isBuffering {
                    ProgressView().controlSize(.mini).tint(.white)
                }
                Spacer()
                Text("-" + Format.time(Int(max(player.duration - shownTime, 0))))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
    }

    private var controls: some View {
        HStack {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(player.shuffle ? Theme.accent : .white.opacity(0.7))
                    .frame(width: 44, height: 44)
            }

            Spacer()

            Button { player.previous() } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 30))
                    .frame(width: 60, height: 60)
            }

            Spacer()

            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 34))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 78, height: 78)
                    .background(Circle().fill(.white.opacity(0.15)))
            }

            Spacer()

            Button { player.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 30))
                    .frame(width: 60, height: 60)
            }

            Spacer()

            Button { player.cycleRepeat() } label: {
                Image(systemName: player.repeatMode.icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.7) : Theme.accent)
                    .frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(.white)
        .buttonStyle(PressableStyle())
    }

    private var volumeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill")
            SystemVolumeSlider()
                .frame(height: 34)
            Image(systemName: "speaker.wave.3.fill")
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.6))
    }

    private var bottomRow: some View {
        HStack {
            AirPlayButton()
                .frame(width: 44, height: 44)
            Spacer()
            Button { showQueue = true } label: {
                Image(systemName: "list.bullet")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 44, height: 44)
            }
        }
    }

    /// Scorri a sinistra/destra sulla copertina per cambiare brano.
    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 30).onEnded { value in
            guard abs(value.translation.width) > abs(value.translation.height) else { return }
            if value.translation.width < -60 { player.next() }
            if value.translation.width > 60 { player.previous(alwaysChangeTrack: true) }
        }
    }
}

// MARK: - Barra di avanzamento trascinabile

struct ScrubBar: View {
    let value: Double
    let onChanged: (Double) -> Void
    let onEnded: (Double) -> Void

    @State private var isDragging = false

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white)
                    .frame(width: width * value)
            }
            .frame(height: isDragging ? 10 : 6)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging {
                            withAnimation(.spring(duration: 0.2)) { isDragging = true }
                        }
                        onChanged(min(max(drag.location.x / width, 0), 1))
                    }
                    .onEnded { drag in
                        onEnded(min(max(drag.location.x / width, 0), 1))
                        withAnimation(.spring(duration: 0.2)) { isDragging = false }
                    }
            )
        }
        .frame(height: 26)
    }
}

// MARK: - Componenti di sistema

/// Pulsante AirPlay / uscita audio.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor.white.withAlphaComponent(0.8)
        view.activeTintColor = UIColor(Theme.accent)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// Volume del sistema (quello dei tasti laterali).
struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.tintColor = .white
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}
