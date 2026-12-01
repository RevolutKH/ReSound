import SwiftUI
import AVKit

/// Player a schermo intero, stile «Hardware vivo».
struct NowPlayingView: View {
    @Environment(PlayerController.self) private var player
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var volume = VolumeController()
    @State private var volumeOpen = false
    @State private var volumePinned = false
    @State private var closeTask: Task<Void, Never>?

    @State private var playlistOpen = false
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var showEpisodeInfo = false
    @State private var showCreatePlaylist = false
    @State private var newPlaylistName = ""
    @State private var showAddToPlaylist = false
    @State private var toast: String?
    @State private var dismissOffset: CGFloat = 0
    /// Mentre sposti la barra del brano, il player non si chiude se il dito scivola in giù.
    @State private var scrubbing = false

    private let artSize: CGFloat = 260
    private let spring = Animation.spring(response: 0.42, dampingFraction: 0.74)

    private var bpm: Double { player.effectiveBPM }
    private var accent: Color { player.palette.accent }

    var body: some View {
        ZStack {
            LiveBackground(palette: player.palette, bpm: bpm, isPlaying: player.isPlaying,
                           energy: { player.currentEnergy() })

            HiddenVolumeView(controller: volume)
                .frame(width: 1, height: 1)

            if let song = player.currentSong {
                content(song)
            } else {
                EmptyStateView(icon: "music.note", text: "Niente in riproduzione")
            }

            if let toast {
                VStack {
                    Text(toast)
                        .font(.doto(14, black: true))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .recessed(cornerRadius: 14)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    Spacer()
                }
                .padding(.top, 8)
            }
        }
        .font(.doto(15))
        .foregroundStyle(Theme.ink)
        .mask {
            RoundedRectangle(cornerRadius: dismissOffset > 0 ? 40 : 0, style: .continuous)
                .ignoresSafeArea()
        }
        .offset(y: dismissOffset)
        // Con la rotella del volume aperta o mentre scorri il brano, niente chiusura col dito.
        .interactiveDismissDisabled(volumeOpen || scrubbing)
        .sheet(isPresented: $showQueue) {
            QueueView()
                .presentationDetents([.medium, .large])
                .presentationBackground(.ultraThinMaterial)
        }
        .sheet(isPresented: $showEpisodeInfo) {
            if let song = player.currentSong {
                EpisodeInfoView(song: song)
            }
        }
        .sheet(isPresented: $showLyrics) {
            if let song = player.currentSong {
                LyricsView(song: song)
                    .presentationBackground(Theme.background)
            }
        }
        .sheet(isPresented: $showAddToPlaylist) {
            if let song = player.currentSong {
                AddToPlaylistSheet(song: song) { name in
                    showToast("AGGIUNTO A \(name.uppercased())")
                }
                .presentationDetents([.medium, .large])
            }
        }
        .alert("Nuova playlist", isPresented: $showCreatePlaylist) {
            TextField("Nome", text: $newPlaylistName)
            Button("Crea") { createPlaylist() }
            Button("Annulla", role: .cancel) { newPlaylistName = "" }
        } message: {
            Text("Conterrà il brano in ascolto.")
        }
        .onChange(of: player.currentSong == nil) { _, isEmpty in
            if isEmpty { dismiss() }
        }
        .onChange(of: volume.externalChanges) { _, _ in
            // Tasti fisici dell'iPhone: appare la rotella al posto della bolla di iOS.
            openVolume(pinned: false)
        }
    }

    // MARK: - Struttura

    private func content(_ song: Song) -> some View {
        VStack(spacing: 16) {
            topBar
            artwork(song)
            titleRow(song)
                .zIndex(2)
            PlayerDisplay(song: song, accent: accent) { scrubbing = $0 }
            controls
            Spacer(minLength: 0)
            bottomRow
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    /// Trascina giù (dalla barra in alto o dalla copertina) per chiudere il player.
    /// Da iOS 18 lo fa iOS stesso con lo zoom: il player rimpicciolisce sotto il dito e rientra nel mini-player.
    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 15)
            .onChanged { value in
                guard !systemHandlesPlayerDismiss, value.translation.height > 0,
                      abs(value.translation.height) > abs(value.translation.width) else { return }
                dismissOffset = value.translation.height
            }
            .onEnded { value in
                if dismissOffset > 140 || value.predictedEndTranslation.height > 420 {
                    dismiss()
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { dismissOffset = 0 }
                }
            }
    }

    private var topBar: some View {
        HStack {
            HardKey(accessibilityLabel: "Chiudi player", action: { dismiss() }) {
                GlyphView(glyph: .close, size: 18)
            }
            Spacer()
            HStack(spacing: 8) {
                BeatLED(isPlaying: player.isPlaying, color: Theme.ledRed, pulse: { player.currentPulse() })
                Text(player.isPlaying ? "IN ONDA" : "PAUSA")
                    .font(.doto(13, black: true))
                    .tracking(2)
            }
            Spacer()
            HardKey(accessibilityLabel: "Coda", action: { showQueue = true }) {
                GlyphView(glyph: .list, size: 20)
            }
        }
        .contentShape(Rectangle())
        .gesture(dismissDrag, including: systemHandlesPlayerDismiss ? .subviews : .all)
    }

    private func artwork(_ song: Song) -> some View {
        // La copertina sta ferma: si rimpicciolisce solo un poco quando è in pausa.
        // Copertina e ombra vengono "fotografate" in un'unica immagine (drawingGroup):
        // quando la rotella del volume la sposta, si muove l'immagine e l'ombra non si ricalcola.
        ArtworkImage(song: song, size: 800, cornerRadius: 24)
            .frame(width: artSize, height: artSize)
            .scaleEffect(player.isPlaying ? 1 : 0.92)
            .shadow(color: player.palette.key.glow.opacity(0.45), radius: 30, y: 16)
            .padding(60)
            .drawingGroup()
            .padding(-60)
        .offset(x: volumeOpen ? -40 : 0)
        .frame(maxWidth: .infinity)
        .animation(spring, value: volumeOpen)
        .animation(spring, value: player.isPlaying)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 20)
                .onChanged { value in
                    if !systemHandlesPlayerDismiss, value.translation.height > 0,
                       abs(value.translation.height) > abs(value.translation.width) {
                        dismissOffset = value.translation.height
                    }
                }
                .onEnded { value in
                    if abs(value.translation.width) > abs(value.translation.height) {
                        if value.translation.width < -60 { Haptics.play(.swipe); player.next() }
                        if value.translation.width > 60 { Haptics.play(.swipe); player.previous(alwaysChangeTrack: true) }
                    } else if !systemHandlesPlayerDismiss,
                              dismissOffset > 140 || value.predictedEndTranslation.height > 420 {
                        dismiss()
                        return
                    }
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { dismissOffset = 0 }
                }
        )
    }

    private func titleRow(_ song: Song) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title)
                    .font(.doto(24, black: true))
                    .lineLimit(1)
                Text(song.artist ?? "")
                    .font(.doto(15))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            volumeKey
        }
    }

    // MARK: - Volume: il tasto si allunga e diventa la rotella

    private var volumeKey: some View {
        Color.clear
            .frame(width: 56, height: 56)
            .overlay(alignment: .bottom) {
                ZStack(alignment: .bottom) {
                    if volumeOpen {
                        VolumeWheel(volume: volume, accent: accent,
                                    onInteract: { scheduleClose() },
                                    onClose: { closeVolume() })
                            .transition(.opacity)
                    } else {
                        HardKey(accessibilityLabel: "Volume", action: { openVolume(pinned: false) }) {
                            GlyphView(glyph: .speaker, size: 22)
                        }
                        .simultaneousGesture(
                            LongPressGesture(minimumDuration: 0.5).onEnded { _ in openVolume(pinned: true) }
                        )
                        .transition(.opacity)
                    }
                }
                .frame(width: 56, height: volumeOpen ? artSize + 72 : 56, alignment: .bottom)
            }
    }

    private func openVolume(pinned: Bool) {
        if pinned {
            volumePinned = true
            Haptics.play(.heavy)
        } else if !volumeOpen {
            Haptics.play(.open)
        }
        withAnimation(spring) { volumeOpen = true }
        scheduleClose()
    }

    private func scheduleClose() {
        closeTask?.cancel()
        guard !volumePinned else { return }
        closeTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(spring) { volumeOpen = false }
        }
    }

    private func closeVolume() {
        closeTask?.cancel()
        volumePinned = false
        withAnimation(spring) { volumeOpen = false }
    }

    // MARK: - Display

    // MARK: - Tasti

    @ViewBuilder
    private var controls: some View {
        if player.currentSong?.isPodcast == true {
            podcastControls
        } else {
            musicControls
        }
    }

    /// Podcast: a sinistra la pagina del podcast, al centro −15 / play / +30, a destra la velocità.
    private var podcastControls: some View {
        HStack(spacing: 0) {
            HardKey(accessibilityLabel: "Tutte le puntate di questo podcast", action: openPodcastPage) {
                VStack(spacing: 5) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 15, weight: .bold))
                    Text("PUNTATE").font(.doto(9, black: true))
                }
            }
            Spacer(minLength: 4)
            HardKey(haptic: .medium, accessibilityLabel: "Indietro 15 secondi", action: { player.skip(by: -15) }) {
                Text("-15").font(.doto(16, black: true))
            }
            Spacer(minLength: 4)
            HardKey(kind: .hot(player.palette.key), haptic: .heavy,
                    accessibilityLabel: player.isPlaying ? "Pausa" : "Riproduci",
                    action: { player.togglePlayPause() }) {
                GlyphView(glyph: player.isPlaying ? .pause : .play, size: 24)
            }
            Spacer(minLength: 4)
            HardKey(haptic: .medium, accessibilityLabel: "Avanti 30 secondi", action: { player.skip(by: 30) }) {
                Text("+30").font(.doto(16, black: true))
            }
            Spacer(minLength: 4)
            HardKey(accessibilityLabel: "Velocità \(player.podcastSpeedLabel)", action: { player.cyclePodcastSpeed() }) {
                VStack(spacing: 5) {
                    Text(player.podcastSpeedLabel).font(.doto(13, black: true))
                    LED(on: player.podcastSpeed != 1, color: accent)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.black.opacity(0.38).shadow(.inner(color: .black.opacity(0.6), radius: 8, y: 2)))
        )
    }

    private func openPodcastPage() {
        guard let feed = player.currentSong?.podcastFeed,
              let podcast = session.podcastStore.podcasts.first(where: { $0.feedURL == feed }) else { return }
        session.podcastToOpen = podcast
        dismiss()
    }

    private var musicControls: some View {
        HStack(spacing: 0) {
            HardKey(accessibilityLabel: player.shuffle ? "Casuale attivo" : "Casuale", action: { player.toggleShuffle() }) {
                VStack(spacing: 5) {
                    Text("RANDOM").font(.doto(10, black: true))
                    LED(on: player.shuffle, color: accent)
                }
            }
            Spacer(minLength: 4)
            HardKey(haptic: .medium, accessibilityLabel: "Precedente", action: { player.previous() }) {
                GlyphView(glyph: .previous, size: 24)
            }
            Spacer(minLength: 4)
            HardKey(kind: .hot(player.palette.key), haptic: .heavy,
                    accessibilityLabel: player.isPlaying ? "Pausa" : "Riproduci",
                    action: { player.togglePlayPause() }) {
                GlyphView(glyph: player.isPlaying ? .pause : .play, size: 24)
            }
            Spacer(minLength: 4)
            HardKey(haptic: .medium, accessibilityLabel: "Successivo", action: { player.next() }) {
                GlyphView(glyph: .next, size: 24)
            }
            Spacer(minLength: 4)
            HardKey(accessibilityLabel: repeatLabel, action: { player.cycleRepeat() }) {
                VStack(spacing: 5) {
                    Text("REPEAT").font(.doto(10, black: true))
                    HStack(spacing: 4) {
                        LED(on: player.repeatMode != .off, color: accent)
                        LED(on: player.repeatMode == .all, color: accent)
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.black.opacity(0.38).shadow(.inner(color: .black.opacity(0.6), radius: 8, y: 2)))
        )
    }

    /// BPM del file, oppure quello riconosciuto ascoltando (con la tilde).

    private var repeatLabel: String {
        switch player.repeatMode {
        case .off: return "Ripeti: spento"
        case .one: return "Ripeti: brano"
        case .all: return "Ripeti: album o playlist"
        }
    }

    private var bottomRow: some View {
        HStack(spacing: 10) {
            ZStack {
                HardKey(accessibilityLabel: "Uscita audio", action: {}) {
                    PixelIcon(rects: PixelArt.airplay)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                AirPlayPicker()
                    .frame(width: 56, height: 56)
            }
            .frame(width: 56, height: 56)

            if playlistOpen {
                HardKey(accessibilityLabel: "Crea playlist", action: {
                    newPlaylistName = ""
                    showCreatePlaylist = true
                }) {
                    PixelIcon(rects: PixelArt.createPlaylist)
                }
                .transition(.scale(scale: 0.2).combined(with: .opacity))
            }

            HardKey(accessibilityLabel: playlistOpen ? "Chiudi opzioni playlist" : "Playlist", action: {
                withAnimation(spring) { playlistOpen.toggle() }
            }) {
                VStack(spacing: 4) {
                    PixelIcon(rects: PixelArt.playlist, size: 20)
                    LED(on: playlistOpen, color: accent)
                }
            }
            // Gli episodi dei podcast non possono andare nelle playlist di Navidrome.
            .disabled(player.currentSong?.isPodcast == true)

            if playlistOpen {
                HardKey(accessibilityLabel: "Aggiungi a playlist", action: { showAddToPlaylist = true }) {
                    PixelIcon(rects: PixelArt.addToPlaylist)
                }
                .transition(.scale(scale: 0.2).combined(with: .opacity))
            }

            if player.currentSong?.isPodcast == true {
                // Podcast: al posto del testo, le INFO della puntata.
                HardKey(accessibilityLabel: "Informazioni sulla puntata", action: { showEpisodeInfo = true }) {
                    PixelIcon(rects: PixelArt.info)
                }
            } else {
                HardKey(accessibilityLabel: "Testo del brano", action: { showLyrics = true }) {
                    PixelIcon(rects: PixelArt.lyrics)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Azioni playlist

    private func createPlaylist() {
        let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let song = player.currentSong, let client = session.client else { return }
        Task {
            do {
                try await client.createPlaylist(name: name, songIds: [song.id])
                Haptics.play(.success)
                showToast("PLAYLIST CREATA")
            } catch {
                Haptics.play(.error)
                showToast("ERRORE: \(error.localizedDescription)")
            }
        }
    }

    private func showToast(_ text: String) {
        withAnimation(.spring(duration: 0.3)) { toast = text }
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            withAnimation(.easeOut(duration: 0.3)) { if toast == text { toast = nil } }
        }
    }
}

// MARK: - LED che pulsa a tempo

struct BeatLED: View {
    var isPlaying: Bool
    var color: Color
    var pulse: () -> Double

    var body: some View {
        TimelineView(.animation(paused: !isPlaying || !AppSettings.animationsEnabled)) { _ in
            let beat = isPlaying ? pulse() : 0
            RoundedRectangle(cornerRadius: 2)
                .fill(isPlaying ? color : Theme.ledOff)
                .frame(width: 8, height: 8)
                .shadow(color: isPlaying ? color : .clear, radius: 4 + 4 * beat)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Barra di avanzamento a tacche

struct TickScrubBar: View {
    var fraction: Double
    var accent: Color
    var isDragging: Bool
    /// Forma d'onda: mentre trascini, le tacche diventano la forma del brano.
    var waveform: [Float]? = nil
    var onChanged: (Double) -> Void
    var onEnded: (Double) -> Void

    @State private var lastTick = -1

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            Canvas { context, size in
                if isDragging, let waveform, !waveform.isEmpty {
                    // Forma d'onda: una barretta per ogni pezzo del brano, alta quanto il suo volume.
                    let slot = size.width / CGFloat(waveform.count)
                    let barWidth = max(slot * 0.6, 1)
                    for (i, value) in waveform.enumerated() {
                        let x = CGFloat(i) * slot
                        let tall = max(2, CGFloat(value) * size.height)
                        let played = Double((x + slot / 2) / size.width) <= fraction
                        context.fill(Path(CGRect(x: x, y: (size.height - tall) / 2, width: barWidth, height: tall)),
                                     with: .color(played ? accent : Theme.ink.opacity(0.32)))
                    }
                } else {
                    let step: CGFloat = 9
                    let count = Int(size.width / step)
                    for i in 0...count {
                        let x = CGFloat(i) * step
                        let major = i % 5 == 0
                        let tall: CGFloat = isDragging ? (major ? size.height : size.height * 0.72) : size.height * 0.55
                        let played = Double(x / size.width) <= fraction
                        context.fill(Path(CGRect(x: x, y: (size.height - tall) / 2, width: 2, height: tall)),
                                     with: .color(played ? accent : Theme.ink.opacity(0.28)))
                    }
                }
                let thumbX = size.width * CGFloat(fraction)
                context.fill(Path(roundedRect: CGRect(x: thumbX - 2, y: 0, width: 4, height: size.height), cornerRadius: 2),
                             with: .color(.white))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let value = min(max(drag.location.x / width, 0), 1)
                        let tick = Int(value * width / 9)
                        if tick != lastTick {
                            if lastTick >= 0 {
                                if value <= 0 || value >= 1 {
                                    Haptics.play(.limit)
                                } else {
                                    Haptics.play(tick % 5 == 0 ? .detent : .tick)
                                }
                            } else {
                                Haptics.play(.tick)
                            }
                            lastTick = tick
                        }
                        onChanged(Double(value))
                    }
                    .onEnded { drag in
                        onEnded(Double(min(max(drag.location.x / width, 0), 1)))
                        lastTick = -1
                    }
            )
        }
        .frame(height: isDragging ? 44 : 26)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isDragging)
        .accessibilityElement()
        .accessibilityLabel("Avanzamento del brano")
        .accessibilityValue("\(Int(fraction * 100)) per cento")
    }
}

// MARK: - Rotella del volume

struct VolumeWheel: View {
    let volume: VolumeController
    let accent: Color
    let onInteract: () -> Void
    let onClose: () -> Void

    @State private var lastTick = -1

    private var percent: Int { Int((volume.volume * 100).rounded()) }

    var body: some View {
        VStack(spacing: 8) {
            Text("\(percent)")
                .font(.doto(18, black: true))
                .foregroundStyle(accent)
                .shadow(color: accent, radius: 6)

            GeometryReader { geo in
                let height = max(geo.size.height, 1)
                Canvas { context, size in
                    let step: CGFloat = 9
                    let count = Int((size.height - 8) / step)
                    let fill = CGFloat(volume.volume)
                    for i in 0...max(count, 0) {
                        let y = size.height - 4 - CGFloat(i) * step
                        let filled = CGFloat(i) / CGFloat(max(count, 1)) <= fill
                        context.fill(Path(CGRect(x: 9, y: y - 1, width: size.width - 18, height: 2)),
                                     with: .color(filled ? accent : Theme.ink.opacity(0.28)))
                    }
                    let thumbY = size.height - 4 - fill * CGFloat(count) * step
                    context.fill(Path(roundedRect: CGRect(x: 3, y: thumbY - 2, width: size.width - 6, height: 4), cornerRadius: 2),
                                 with: .color(.white))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let value = 1 - min(max(drag.location.y / height, 0), 1)
                            volume.set(Float(value))
                            // Una vibrazione per ogni tacca disegnata; più forte ogni 5 e a fine corsa.
                            let count = max(Int((height - 8) / 9), 1)
                            let tick = Int((value * CGFloat(count)).rounded())
                            if tick != lastTick {
                                if lastTick >= 0 {
                                    if tick == 0 || tick == count {
                                        Haptics.play(.limit)
                                    } else {
                                        Haptics.play(tick % 5 == 0 ? .detent : .tick)
                                    }
                                } else {
                                    Haptics.play(.tick)
                                }
                                lastTick = tick
                            }
                            onInteract()
                        }
                        .onEnded { _ in
                            lastTick = -1
                            onInteract()
                        }
                )
            }
            .padding(.vertical, 6)
            .recessed(cornerRadius: 12)
            .padding(.horizontal, 6)

            Button(action: onClose) {
                GlyphView(glyph: .speaker, size: 18)
                    .frame(width: 44, height: 30)
            }
            .accessibilityLabel("Chiudi volume")
        }
        .padding(.vertical, 12)
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Theme.keyEdge).offset(y: 5)
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.chassisTop, Theme.chassisBottom], startPoint: .top, endPoint: .bottom))
            }
            .compositingGroup()
            .shadow(color: .black.opacity(0.45), radius: 9, y: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue("\(percent) per cento")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: volume.set(volume.volume + 0.0625)
            case .decrement: volume.set(volume.volume - 0.0625)
            @unknown default: break
            }
            onInteract()
        }
    }
}

// MARK: - Componenti di sistema

/// Selettore AirPlay invisibile, sovrapposto al nostro tasto.
struct AirPlayPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .clear
        view.activeTintColor = .clear
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// Elenco delle playlist per aggiungere il brano in ascolto.
struct AddToPlaylistSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    let song: Song
    let onAdded: (String) -> Void

    @State private var playlists: [Playlist] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    ErrorBanner(message: errorMessage)
                        .listRowBackground(Color.clear)
                }
                ForEach(playlists) { playlist in
                    Button {
                        add(to: playlist)
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkImage(coverArt: playlist.coverArt, size: 120, cornerRadius: 8)
                                .frame(width: 44, height: 44)
                            Text(playlist.name)
                                .font(.doto(16, black: true))
                                .foregroundStyle(Theme.ink)
                            Spacer()
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .overlay { if isLoading { ProgressView().tint(.white) } }
            .navigationTitle("Aggiungi a playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Chiudi") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard let client = session.client else { return }
        do {
            playlists = try await client.playlists()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func add(to playlist: Playlist) {
        guard let client = session.client else { return }
        Task {
            do {
                try await client.addToPlaylist(playlistId: playlist.id, songIds: [song.id])
                Haptics.play(.success)
                onAdded(playlist.name)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}


/// Il display del player (tempo, tacche, BPM e qualità). È una vista a parte:
/// il tempo cambia 4 volte al secondo e così si ridisegna solo questo, non tutto il player.
struct PlayerDisplay: View {
    let song: Song
    let accent: Color
    /// Avvisa quando inizi e finisci di spostare la barra.
    var onScrubbing: (Bool) -> Void = { _ in }
    @Environment(PlayerController.self) private var player
    @State private var scrubFraction: Double?

    var body: some View {
        let duration = max(player.duration, 1)
        let fraction = scrubFraction ?? player.progress
        let shown = fraction * player.duration
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(Format.time(Int(shown)))
                    .font(.doto(34, black: true))
                    .foregroundStyle(accent)
                    .shadow(color: accent.opacity(0.8), radius: 8)
                Spacer()
                if player.isBuffering {
                    ProgressView().controlSize(.mini).tint(accent)
                }
                Text("-" + Format.time(Int(max(player.duration - shown, 0))))
                    .font(.doto(16, black: true))
                    .foregroundStyle(Theme.textTertiary)
            }

            TickScrubBar(fraction: fraction, accent: accent, isDragging: scrubFraction != nil,
                         waveform: player.waveform) { value in
                if scrubFraction == nil { onScrubbing(true) }
                scrubFraction = value
            } onEnded: { value in
                player.seek(to: value * duration)
                scrubFraction = nil
                onScrubbing(false)
            }

            HStack {
                Text(bpmLabel)
                Spacer()
                Text(song.isPodcast && player.podcastSpeed != 1 ? "PODCAST · \(player.podcastSpeedLabel)" : song.qualityLabel)
            }
            .font(.doto(12, black: true))
            .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .recessed(cornerRadius: 20)
    }

    private var bpmLabel: String {
        if song.isPodcast { return (song.album ?? "").uppercased() }
        if let bpm = song.bpm, bpm > 30 { return "\(bpm) BPM" }
        if let detected = player.detectedBPM { return "\(detected) BPM" }
        if !player.analysisStatus.isEmpty { return player.analysisStatus + "…" }
        return "— BPM"
    }
}
