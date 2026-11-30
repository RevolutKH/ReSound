import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Il "motore" della musica: coda, riproduzione, schermata di blocco, scrobbling.
@MainActor
@Observable
final class PlayerController {
    /// Ripeti: spento, un brano (un LED), tutto l'album o la playlist (due LED).
    enum RepeatMode {
        case off, one, all
    }

    // MARK: Stato visibile alle schermate

    private(set) var queue: [Song] = []
    private(set) var currentIndex: Int?
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var shuffle = false
    private(set) var currentArtwork: UIImage?
    /// Colori presi dalla copertina in ascolto.
    private(set) var palette: AlbumPalette = .standard
    var repeatMode: RepeatMode = .off
    var showFullPlayer = false

    var currentSong: Song? {
        guard let index = currentIndex, queue.indices.contains(index) else { return nil }
        return queue[index]
    }

    /// Brani dopo quello attuale.
    var upNext: [Song] {
        guard let index = currentIndex else { return queue }
        return Array(queue.dropFirst(index + 1))
    }

    var progress: Double {
        duration > 0 ? min(max(currentTime / duration, 0), 1) : 0
    }

    // MARK: Interni

    @ObservationIgnored var client: SubsonicClient?
    private let player = AVPlayer()
    @ObservationIgnored private var originalQueue: [Song] = []
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []
    @ObservationIgnored private var scrobbledCurrent = false
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var resumeAfterInterruption = false

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        addObservers()
        configureRemoteCommands()
    }

    // MARK: - Comandi principali

    /// Riproduce un elenco di brani partendo da una posizione.
    func play(_ songs: [Song], startAt index: Int = 0, shuffled: Bool = false) {
        guard !songs.isEmpty else { return }
        originalQueue = songs
        if shuffled {
            queue = songs.shuffled()
            currentIndex = 0
            shuffle = true
        } else {
            queue = songs
            currentIndex = min(max(index, 0), songs.count - 1)
            shuffle = false
        }
        loadCurrent(autoPlay: true)
    }

    /// Mette il brano subito dopo quello in ascolto.
    func playNext(_ song: Song) {
        guard let index = currentIndex else { play([song]); return }
        queue.insert(song, at: index + 1)
        originalQueue.append(song)
    }

    /// Mette il brano in fondo alla coda.
    func addToQueue(_ song: Song) {
        guard currentIndex != nil else { play([song]); return }
        queue.append(song)
        originalQueue.append(song)
    }

    func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    func resume() {
        guard currentSong != nil else { return }
        activateSession()
        if player.currentItem == nil {
            loadCurrent(autoPlay: true)
        } else {
            player.play()
        }
    }

    func pause() {
        player.pause()
    }

    func next() {
        advance(userInitiated: true)
    }

    /// Brano precedente. Con il tasto: se sei oltre i 3 secondi ricomincia il brano.
    /// Con lo scorrimento (alwaysChangeTrack) passa sempre al brano prima.
    func previous(alwaysChangeTrack: Bool = false) {
        guard let index = currentIndex else { return }
        if index == 0 || (!alwaysChangeTrack && currentTime > 3) {
            seek(to: 0)
        } else {
            currentIndex = index - 1
            loadCurrent(autoPlay: true)
        }
    }

    /// Salta a un brano della coda.
    func jump(to index: Int) {
        guard queue.indices.contains(index) else { return }
        currentIndex = index
        loadCurrent(autoPlay: true)
    }

    func seek(to seconds: Double) {
        let target = max(0, seconds)
        currentTime = target
        isSeeking = true
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero,
                    toleranceAfter: .zero) { @Sendable [weak self] _ in
            Task { @MainActor in
                self?.isSeeking = false
                self?.updateNowPlaying()
            }
        }
    }

    func toggleShuffle() {
        guard let current = currentSong, let index = currentIndex else {
            shuffle.toggle()
            return
        }
        if shuffle {
            // Torna all'ordine originale, restando sul brano attuale
            queue = originalQueue
            currentIndex = queue.firstIndex(of: current) ?? 0
            shuffle = false
        } else {
            var rest = queue
            rest.remove(at: index)
            rest.shuffle()
            queue = [current] + rest
            currentIndex = 0
            shuffle = true
        }
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .one
        case .one: repeatMode = .all
        case .all: repeatMode = .off
        }
    }

    // MARK: - Modifica della coda (solo i "prossimi")

    func moveUpNext(from source: IndexSet, to destination: Int) {
        guard let index = currentIndex else { return }
        var next = upNext
        next.move(fromOffsets: source, toOffset: destination)
        queue = Array(queue.prefix(index + 1)) + next
    }

    func removeUpNext(at offsets: IndexSet) {
        guard let index = currentIndex else { return }
        var next = upNext
        let removed = offsets.map { next[$0] }
        next.remove(atOffsets: offsets)
        queue = Array(queue.prefix(index + 1)) + next
        for song in removed {
            if let i = originalQueue.firstIndex(of: song) { originalQueue.remove(at: i) }
        }
    }

    func clearUpNext() {
        guard let index = currentIndex else { return }
        queue = Array(queue.prefix(index + 1))
        originalQueue = queue
    }

    /// Ferma tutto (usato quando esci dall'account).
    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        queue = []
        originalQueue = []
        currentIndex = nil
        currentTime = 0
        duration = 0
        currentArtwork = nil
        palette = .standard
        showFullPlayer = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - Caricamento del brano

    private func loadCurrent(autoPlay: Bool) {
        guard let song = currentSong, let client, let url = client.streamURL(for: song) else { return }

        scrobbledCurrent = false
        currentTime = 0
        duration = Double(song.duration ?? 0)

        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        if autoPlay {
            activateSession()
            player.play()
        }

        updateNowPlaying()
        loadArtwork(for: song)

        Task {
            try? await client.scrobble(id: song.id, submission: false)
        }
    }

    private func advance(userInitiated: Bool) {
        guard let index = currentIndex else { return }

        if !userInitiated && repeatMode == .one {
            seek(to: 0)
            player.play()
            return
        }

        if index + 1 < queue.count {
            currentIndex = index + 1
            loadCurrent(autoPlay: true)
        } else if repeatMode != .off {
            currentIndex = 0
            loadCurrent(autoPlay: true)
        } else if !userInitiated {
            // Fine della coda: si ferma all'inizio dell'ultimo brano
            player.pause()
            seek(to: 0)
        }
    }

    private func loadArtwork(for song: Song) {
        currentArtwork = nil
        guard let cover = song.coverArt, let client, let url = client.coverArtURL(id: cover, size: 600) else {
            return
        }
        let key = "\(cover)-600"
        Task {
            let image = await ArtworkCache.shared.image(key: key, url: url)
            guard self.currentSong?.id == song.id else { return }
            self.currentArtwork = image
            if let image {
                let energetic = BeatClock.effectiveBPM(song.bpm) >= 115
                let palette = await Task.detached(priority: .userInitiated) {
                    AlbumPalette.make(from: image, energetic: energetic)
                }.value
                if self.currentSong?.id == song.id { self.palette = palette }
            }
            self.updateNowPlaying()
        }
    }

    private func activateSession() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    // MARK: - Avanzamento e scrobbling

    private func handleTick(_ seconds: Double) {
        guard !isSeeking, seconds.isFinite else { return }
        currentTime = seconds

        if let itemDuration = player.currentItem?.duration.seconds, itemDuration.isFinite, itemDuration > 0 {
            duration = itemDuration
        }

        // Regola classica: conta l'ascolto dopo metà brano o 4 minuti
        if !scrobbledCurrent, duration > 0, currentTime >= min(duration * 0.5, 240),
           let song = currentSong, let client {
            scrobbledCurrent = true
            Task { try? await client.scrobble(id: song.id, submission: true) }
        }
    }

    // MARK: - Osservatori

    private func addObservers() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { @Sendable [weak self] time in
            let seconds = time.seconds
            MainActor.assumeIsolated {
                self?.handleTick(seconds)
            }
        }

        statusObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { @Sendable [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = status != .paused
                self.isBuffering = status == .waitingToPlayAtSpecifiedRate
                self.updateNowPlaying()
            }
        }

        let center = NotificationCenter.default

        tokens.append(center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                         object: nil, queue: .main) { @Sendable [weak self] note in
            let item = note.object as? AVPlayerItem
            MainActor.assumeIsolated {
                guard let self, item === self.player.currentItem else { return }
                self.advance(userInitiated: false)
            }
        })

        tokens.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
                                         object: nil, queue: .main) { @Sendable [weak self] note in
            let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            MainActor.assumeIsolated {
                self?.handleInterruption(typeValue: typeValue, optionsValue: optionsValue)
            }
        })

        tokens.append(center.addObserver(forName: AVAudioSession.routeChangeNotification,
                                         object: nil, queue: .main) { @Sendable [weak self] note in
            let reasonValue = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated {
                // Cuffie scollegate: metti in pausa (come Apple Music)
                if let reasonValue,
                   AVAudioSession.RouteChangeReason(rawValue: reasonValue) == .oldDeviceUnavailable {
                    self?.pause()
                }
            }
        })
    }

    private func handleInterruption(typeValue: UInt?, optionsValue: UInt?) {
        guard let typeValue, let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        switch type {
        case .began:
            resumeAfterInterruption = isPlaying
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue ?? 0)
            if options.contains(.shouldResume) && resumeAfterInterruption {
                resume()
            }
            resumeAfterInterruption = false
        @unknown default:
            break
        }
    }

    // MARK: - Schermata di blocco e Centro di Controllo

    private func configureRemoteCommands() {
        let commands = MPRemoteCommandCenter.shared()

        commands.playCommand.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        commands.pauseCommand.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        commands.togglePlayPauseCommand.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        commands.nextTrackCommand.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        commands.previousTrackCommand.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        commands.changePlaybackPositionCommand.addTarget { @Sendable [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }
    }

    private func updateNowPlaying() {
        let infoCenter = MPNowPlayingInfoCenter.default()
        guard let song = currentSong else {
            infoCenter.nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist ?? "",
            MPMediaItemPropertyAlbumTitle: song.album ?? "",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let image = currentArtwork {
            info[MPMediaItemPropertyArtwork] = Self.makeArtwork(image)
        }
        infoCenter.nowPlayingInfo = info
    }

    /// Creata fuori dal MainActor: iOS chiede l'immagine da un thread secondario.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }
}
