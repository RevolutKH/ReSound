import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Il "motore" della musica: coda, riproduzione con crossfade, buffer dei brani,
/// analisi del battito, schermata di blocco, scrobbling.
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
    /// Analisi del brano attuale (colpi, BPM, forma d'onda), pronta quando il file è nel buffer.
    private(set) var trackAnalysis: TrackAnalysis?

    /// Cosa sta facendo l'analisi del brano attuale (spia nel display).
    private(set) var analysisStatus = ""

    /// Forma d'onda del brano attuale.
    var waveform: [Float]? { trackAnalysis?.waveform }
    /// BPM trovato analizzando il brano.
    var detectedBPM: Int? { trackAnalysis.map { Int($0.bpm.rounded()) } }
    var repeatMode: RepeatMode = .off
    var showFullPlayer = false

    /// Stazione radio in onda (nil = si ascolta musica dalla libreria).
    private(set) var station: RadioStation?
    /// Cosa sta passando la radio adesso, se la stazione lo comunica ("Artista - Titolo").
    private(set) var streamTitle: String?
    /// Velocità dei podcast (1×, 1,5×, 2×). La musica va sempre a 1×.
    private(set) var podcastSpeed: Float = {
        let saved = UserDefaults.standard.float(forKey: "podcasts.speed")
        return [1, 1.5, 2].contains(saved) ? saved : 1
    }()

    var podcastSpeedLabel: String {
        podcastSpeed == 1 ? "×1" : (podcastSpeed == 2 ? "×2" : "×1.5")
    }

    /// Velocità che vale adesso.
    private var currentRate: Float { currentSong?.isPodcast == true ? podcastSpeed : 1 }

    /// C'è qualcosa nel lettore (brano o radio)?
    var hasMedia: Bool { currentSong != nil || station != nil }

    /// Durata del crossfade in secondi (0 = spento).
    var crossfadeSeconds: Double = 6 {
        didSet { UserDefaults.standard.set(crossfadeSeconds, forKey: Keys.crossfade) }
    }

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

    /// BPM da mostrare e da usare per le animazioni.
    var effectiveBPM: Double {
        if let bpm = currentSong?.bpm, bpm > 30 { return Double(bpm) }
        if let detectedBPM { return Double(detectedBPM) }
        return 96
    }

    // MARK: Interni

    private enum Keys { static let crossfade = "player.crossfade" }

    @ObservationIgnored var client: SubsonicClient?

    private let playerA = AVPlayer()
    private let playerB = AVPlayer()
    @ObservationIgnored private var activeIsA = true
    private var active: AVPlayer { activeIsA ? playerA : playerB }
    private var standby: AVPlayer { activeIsA ? playerB : playerA }

    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    @ObservationIgnored private var isCrossfading = false
    @ObservationIgnored private var originalQueue: [Song] = []
    @ObservationIgnored private var timeObservers: [Any] = []
    @ObservationIgnored private var statusObservations: [NSKeyValueObservation] = []
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []
    @ObservationIgnored private var scrobbledCurrent = false
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var paletteIsEnergetic = false
    /// Ritardo da compensare tra suono e luci, per l'uscita audio attuale (in secondi).
    @ObservationIgnored private var beatOffset: Double = 0
    /// Preset tra cui si passa con avanti/indietro quando è accesa la radio.
    @ObservationIgnored private var radioPresets: [RadioStation] = []
    @ObservationIgnored private let titleReader = StreamTitleReader()
    @ObservationIgnored private var radioStart: Task<Void, Never>?
    /// Controllo periodico del titolo in onda (per le radio che non lo mandano nello stream).
    @ObservationIgnored private var titlePoll: Task<Void, Never>?
    /// Ultima volta che lo stream ha mandato da solo il titolo.
    @ObservationIgnored private var lastStreamTitle: Date?
    /// Ultimo salvataggio del punto raggiunto in un podcast.
    @ObservationIgnored private var lastPodcastSave: Double = 0
    /// Attende che l'episodio sia caricato per riportarlo al punto salvato.
    @ObservationIgnored private var resumeObservation: NSKeyValueObservation?
    /// Il salto dei titoli di coda è già avvenuto per questo episodio.
    @ObservationIgnored private var outroSkipped = false
    @ObservationIgnored private var queueSaveTask: Task<Void, Never>?
    @ObservationIgnored private var leavingTask: UIBackgroundTaskIdentifier = .invalid
    /// Quando abbiamo salvato la coda l'ultima volta, e a che punto del brano.
    @ObservationIgnored private var lastQueueSave: Date = .distantPast
    @ObservationIgnored private var lastQueueSync: Double = 0
    /// Copertina animata della schermata di blocco: dati, anteprima e brano a cui si riferisce.
    @ObservationIgnored private var lockArtworkInput: LockScreenArtwork.Input?
    @ObservationIgnored private var lockPreview: UIImage?
    @ObservationIgnored private var lockArtworkSongId: String?
    @ObservationIgnored private var lockArtworkObject: AnyObject?

    init() {
        if let saved = UserDefaults.standard.object(forKey: Keys.crossfade) as? Double {
            crossfadeSeconds = saved
        }
        for player in [playerA, playerB] {
            player.automaticallyWaitsToMinimizeStalling = true
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        addObservers()
        configureRemoteCommands()
        titleReader.onTitle = { [weak self] title in
            guard let self, let station = self.station else { return }
            let clean = RadioNowPlaying.clean(title, stationName: station.name)
            if clean != nil { self.lastStreamTitle = Date() }
            self.streamTitle = clean ?? self.streamTitle
            self.updateNowPlaying()
        }
        refreshBeatOffset()
    }

    // MARK: - Sincronia del battito (per ogni uscita audio)

    /// Nome dell'uscita audio attuale (altoparlante, AirPods, autoradio…).
    var audioOutputName: String {
        AVAudioSession.sharedInstance().currentRoute.outputs.first?.portName ?? "iPhone"
    }

    private func offsetKey(for output: String) -> String { "settings.beatOffset." + output }

    /// Correzione in millisecondi salvata per l'uscita audio attuale.
    var beatOffsetMilliseconds: Int {
        UserDefaults.standard.integer(forKey: offsetKey(for: audioOutputName))
    }

    func setBeatOffset(milliseconds: Int) {
        UserDefaults.standard.set(milliseconds, forKey: offsetKey(for: audioOutputName))
        refreshBeatOffset()
    }

    private func refreshBeatOffset() {
        beatOffset = Double(beatOffsetMilliseconds) / 1000
    }

    // MARK: - Comandi principali

    /// Riproduce un elenco di brani partendo da una posizione.
    func play(_ songs: [Song], startAt index: Int = 0, shuffled: Bool = false) {
        guard !songs.isEmpty else { return }
        leaveRadio()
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

    /// Suona subito questo brano (o episodio) senza buttare la coda: entra al posto di quello attuale.
    func playNow(_ song: Song) {
        guard var index = currentIndex, station == nil else { play([song]); return }
        if currentSong?.id == song.id { resume(); return }
        if let existing = queue.firstIndex(of: song) {
            queue.remove(at: existing)
            if existing < index { index -= 1 }
        }
        let insertAt = index + 1
        queue.insert(song, at: insertAt)
        originalQueue.append(song)
        currentIndex = insertAt
        loadCurrent(autoPlay: true)
    }

    /// Tasto velocità del player dei podcast: 1× → 1,5× → 2× → 1×.
    func cyclePodcastSpeed() {
        podcastSpeed = podcastSpeed == 1 ? 1.5 : (podcastSpeed == 1.5 ? 2 : 1)
        UserDefaults.standard.set(podcastSpeed, forKey: "podcasts.speed")
        applyRate()
    }

    /// Imposta la velocità giusta sul lettore (anche per quando riparte dopo una pausa).
    private func applyRate() {
        let rate = currentRate
        active.defaultRate = rate
        if active.rate > 0, active.rate != rate { active.rate = rate }
        updateNowPlaying()
    }

    /// Avanti o indietro di qualche secondo (podcast).
    func skip(by seconds: Double) {
        guard station == nil, currentSong != nil else { return }
        let target = playbackTime() + seconds
        seek(to: duration > 0 ? min(max(target, 0), duration - 1) : max(target, 0))
    }

    /// Mette il brano subito dopo quello in ascolto.
    func playNext(_ song: Song) {
        guard let index = currentIndex else { play([song]); return }
        queue.insert(song, at: index + 1)
        originalQueue.append(song)
        prepareBuffer()
    }

    /// Mette il brano in fondo alla coda.
    func addToQueue(_ song: Song) {
        guard currentIndex != nil else { play([song]); return }
        queue.append(song)
        originalQueue.append(song)
        prepareBuffer()
    }

    func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    func resume() {
        // Radio: si riparte sempre dalla diretta.
        if station != nil { startStation(); return }
        guard currentSong != nil else { return }
        activateSession()
        if active.currentItem == nil {
            loadCurrent(autoPlay: true)
        } else {
            active.play()
        }
    }

    func pause() {
        finishCrossfadeNow()
        active.pause()
    }

    func next() {
        if station != nil { stepStation(1); return }
        advance(userInitiated: true)
    }

    /// Brano precedente. Con il tasto: se sei oltre i 3 secondi ricomincia il brano.
    /// Con lo scorrimento (alwaysChangeTrack) passa sempre al brano prima.
    func previous(alwaysChangeTrack: Bool = false) {
        if station != nil { stepStation(-1); return }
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
        guard station == nil else { return }
        finishCrossfadeNow()
        let target = max(0, seconds)
        currentTime = target
        isSeeking = true
        active.seek(to: CMTime(seconds: target, preferredTimescale: 600),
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
        prepareBuffer()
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
        prepareBuffer()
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
        prepareBuffer()
    }

    func clearUpNext() {
        guard let index = currentIndex else { return }
        queue = Array(queue.prefix(index + 1))
        originalQueue = queue
    }

    /// Ferma tutto (usato quando esci dall'account).
    func stop() {
        cancelCrossfade()
        for player in [playerA, playerB] {
            player.pause()
            player.replaceCurrentItem(with: nil)
            player.volume = 1
        }
        queue = []
        originalQueue = []
        currentIndex = nil
        currentTime = 0
        duration = 0
        currentArtwork = nil
        palette = .standard
        trackAnalysis = nil
        showFullPlayer = false
        radioStart?.cancel()
        titlePoll?.cancel()
        station = nil
        streamTitle = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - Radio

    /// Accende una stazione. La coda della musica si svuota (come in Apple Music).
    /// presets: le stazioni tra cui passare con avanti/indietro.
    func playRadio(_ station: RadioStation, presets: [RadioStation] = []) {
        cancelCrossfade()
        standby.pause()
        standby.replaceCurrentItem(with: nil)
        queue = []
        originalQueue = []
        currentIndex = nil
        currentTime = 0
        duration = 0
        trackAnalysis = nil
        analysisStatus = ""
        showFullPlayer = false
        if !presets.isEmpty { radioPresets = presets }
        let changed = self.station?.id != station.id
        self.station = station
        updateSkipCommands(podcast: false)
        if changed {
            streamTitle = nil
            loadStationLogo(station)
            Task { await RadioBrowser.countClick(station) }
        }
        startStation()
    }

    private func startStation() {
        guard let station else { return }
        radioStart?.cancel()
        activateSession()
        radioStart = Task {
            let url = await RadioStreamResolver.resolve(station.streamURL)
            guard !Task.isCancelled, self.station?.id == station.id else { return }
            let item = AVPlayerItem(url: url)
            self.titleReader.attach(to: item)
            Equalizer.attach(to: item)
            self.active.volume = 1
            self.active.replaceCurrentItem(with: item)
            self.active.play()
            self.updateNowPlaying()
            self.startTitlePolling(station, url: url)
        }
    }

    /// Ogni 20 secondi chiede al server della radio cosa sta passando,
    /// ma solo se lo stream non lo sta già comunicando da solo.
    private func startTitlePolling(_ station: RadioStation, url: URL) {
        titlePoll?.cancel()
        lastStreamTitle = nil
        titlePoll = Task {
            try? await Task.sleep(for: .seconds(3))
            while !Task.isCancelled, self.station?.id == station.id {
                let recent = self.lastStreamTitle.map { Date().timeIntervalSince($0) < 45 } ?? false
                if self.isPlaying, !recent {
                    let title = await RadioNowPlaying.shared.title(for: url, stationName: station.name)
                    guard !Task.isCancelled, self.station?.id == station.id else { return }
                    if let title, title != self.streamTitle {
                        self.streamTitle = title
                        self.updateNowPlaying()
                    }
                    if await RadioNowPlaying.shared.isUnsupported(url) { return }
                }
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    private func stepStation(_ direction: Int) {
        guard let station, !radioPresets.isEmpty else { return }
        let count = radioPresets.count
        let index = radioPresets.firstIndex(of: station) ?? (direction > 0 ? -1 : 0)
        let next = radioPresets[((index + direction) % count + count) % count]
        playRadio(next)
    }

    /// Torna alla musica: spegne la radio.
    private func leaveRadio() {
        guard station != nil else { return }
        radioStart?.cancel()
        titlePoll?.cancel()
        active.pause()
        active.replaceCurrentItem(with: nil)
        station = nil
        streamTitle = nil
        currentArtwork = nil
    }

    private func loadStationLogo(_ station: RadioStation) {
        currentArtwork = nil
        palette = .standard
        updateNowPlaying()
        Task {
            let image = await RadioLogoFinder.shared.image(for: station)
            guard self.station?.id == station.id, let image else { return }
            self.currentArtwork = image
            let palette = await Task.detached(priority: .userInitiated) {
                AlbumPalette.make(from: image, energetic: true)
            }.value
            if self.station?.id == station.id {
                self.palette = palette
                self.prepareLockArtwork()
            }
            self.updateNowPlaying()
        }
    }

    // MARK: - Caricamento del brano

    /// Crea l'elemento da suonare: dal buffer se il file è già scaricato, altrimenti in streaming.
    private func makeItem(for song: Song) -> AVPlayerItem? {
        let url: URL
        if let podcast = song.podcastAudioURL {
            // Podcast: sempre in streaming, niente buffer.
            url = podcast
        } else if let local = TrackCache.shared.cachedURL(for: song) {
            url = local
        } else if let remote = client?.streamURL(for: song) {
            url = remote
        } else {
            return nil
        }
        let item = AVPlayerItem(url: url)
        if song.isPodcast { item.audioTimePitchAlgorithm = .timeDomain }
        Equalizer.attach(to: item)
        return item
    }

    /// Cambio brano "secco" (tasti, tocco su un brano, inizio riproduzione).
    /// startAt: punto da cui partire (es. coda ripresa dal server).
    private func loadCurrent(autoPlay: Bool, startAt: Double? = nil) {
        cancelCrossfade()
        guard let song = currentSong, let item = makeItem(for: song) else { return }
        standby.pause()
        standby.replaceCurrentItem(with: nil)
        active.volume = 1
        active.replaceCurrentItem(with: item)
        resumeObservation = nil
        isSeeking = false
        var resumeAt = startAt ?? 0
        if startAt == nil, song.isPodcast {
            // Riprende dal punto salvato; se non c'è, salta l'inizio impostato per quel podcast.
            let progress = PodcastProgress.shared
            let saved = progress.isListened(song.id) ? 0 : progress.position(song.id)
            let intro = Double(progress.skipStart(for: song.podcastFeed))
            resumeAt = saved > 15 ? saved : intro
        }
        do {
            let target = resumeAt
            if target > 1 {
                // Il salto funziona solo quando il brano è pronto: si aspetta quel momento.
                isSeeking = true
                currentTime = target
                resumeObservation = item.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] observed, _ in
                    let status = observed.status
                    Task { @MainActor in
                        guard let self, observed === self.active.currentItem else { return }
                        switch status {
                        case .readyToPlay:
                            self.resumeObservation = nil
                            self.seek(to: target)
                        case .failed:
                            self.resumeObservation = nil
                            self.isSeeking = false
                        default:
                            break
                        }
                    }
                }
            }
        }
        if autoPlay {
            activateSession()
            active.play()
        }
        trackDidChange(to: song, startTime: resumeAt > 1 ? resumeAt : 0, announce: autoPlay)
    }

    /// announce = avvisa Last.fm che sta suonando (no quando la coda è solo ripresa, in pausa).
    private func trackDidChange(to song: Song, startTime: Double = 0, announce: Bool = true) {
        scrobbledCurrent = false
        currentTime = startTime
        duration = Double(song.duration ?? 0)
        trackAnalysis = nil
        analysisStatus = song.isPodcast ? "" : "SCARICO"
        lastPodcastSave = 0
        outroSkipped = false
        updateSkipCommands(podcast: song.isPodcast)
        applyRate()
        loadArtwork(for: song)
        prepareBuffer()

        if let client, !song.isPodcast, announce {
            Task { try? await client.scrobble(id: song.id, submission: false) }
        }
        if !song.isPodcast { scheduleQueueSave() }
    }

    // MARK: - Riprendi ovunque (coda salvata su Navidrome)

    /// Salva la coda fra qualche secondo (le modifiche ravvicinate diventano un solo salvataggio).
    private func scheduleQueueSave(after seconds: Double = 2) {
        queueSaveTask?.cancel()
        queueSaveTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self.saveQueueNow()
        }
    }

    /// Salva subito coda, brano e punto raggiunto sul server.
    func saveQueueNow() async {
        guard let client, station == nil, let index = currentIndex, let current = currentSong,
              !current.isPodcast else { return }
        // Una finestra attorno al brano attuale (gli episodi dei podcast non stanno sul server).
        let window = queue[max(0, index - 20)..<min(queue.count, index + 180)].filter { !$0.isPodcast }
        guard !window.isEmpty else { return }
        let position = Int(max(playbackTime(), 0) * 1000)
        lastQueueSave = Date()
        lastQueueSync = playbackTime()
        try? await client.savePlayQueue(ids: window.map(\.id), current: current.id, positionMs: position)
    }

    /// L'app va in secondo piano: chiede a iOS qualche secondo per finire il salvataggio.
    func saveQueueOnLeaving() {
        endLeavingTask()
        leavingTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            self?.endLeavingTask()
        }
        Task {
            await self.saveQueueNow()
            self.endLeavingTask()
        }
    }

    private func endLeavingTask() {
        guard leavingTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(leavingTask)
        leavingTask = .invalid
    }

    /// Riprende la coda salvata sul server: all'avvio, o se nel frattempo hai ascoltato da un altro dispositivo.
    /// Non parte da sola: resta in pausa al punto giusto.
    func restoreFromServer() async {
        guard let client, station == nil, !isPlaying else { return }
        guard let saved = try? await client.playQueue() else { return }
        // Se l'ultimo salvataggio è nostro, non c'è niente di nuovo.
        if let changed = saved.changed, changed <= lastQueueSave.addingTimeInterval(5) { return }
        guard !isPlaying, station == nil else { return }
        let index = saved.songs.firstIndex { $0.id == saved.currentId } ?? 0
        if currentSong?.id == saved.songs[index].id, abs(playbackTime() - saved.position) < 5 { return }
        originalQueue = saved.songs
        queue = saved.songs
        shuffle = false
        currentIndex = index
        lastQueueSave = Date()
        loadCurrent(autoPlay: false, startAt: saved.position)
    }

    /// Buffer: scarica il brano attuale e i 3 successivi, cancella il resto.
    /// Quando il brano attuale è scaricato, calcola la sua forma d'onda.
    private func prepareBuffer() {
        guard let client, let index = currentIndex, let current = currentSong else { return }
        let ahead = max(0, min(AppSettings.prefetchCount, 5))
        let upcoming = (ahead > 0 ? (1...ahead).compactMap { queue[safe: index + $0] } : [])
            .filter { !$0.isPodcast }
        let previous = queue[safe: index - 1]
        var keep = Set(upcoming.map(\.id))
        keep.insert(current.id)
        if let previous { keep.insert(previous.id) }

        let currentURL = current.isPodcast ? nil : client.streamURL(for: current)
        let upcomingDownloads: [(Song, URL)] = upcoming.compactMap { song in
            client.streamURL(for: song).map { (song, $0) }
        }

        Task(priority: .utility) {
            await TrackCache.shared.trim(keeping: keep)
            if let currentURL {
                await self.analyzeCurrent(current, from: currentURL)
            }
            // I prossimi brani: scaricati e analizzati in anticipo, così sono pronti subito.
            for (song, url) in upcomingDownloads {
                if let file = await TrackCache.shared.ensure(song, from: url) {
                    _ = await AnalysisStore.shared.analysis(for: song.id, file: file)
                }
            }
        }
    }

    private func analyzeCurrent(_ current: Song, from currentURL: URL) async {
        do {
            let file = await TrackCache.shared.ensure(current, from: currentURL)
            if self.currentSong?.id == current.id, self.trackAnalysis == nil {
                self.analysisStatus = file == nil ? "ERRORE DOWNLOAD" : "ANALIZZO"
            }
            if let file, self.currentSong?.id == current.id {
                let result = await AnalysisStore.shared.analysis(for: current.id, file: file)
                if self.currentSong?.id == current.id, result == nil {
                    self.analysisStatus = "ERRORE ANALISI"
                }
                if self.currentSong?.id == current.id, let result {
                    self.trackAnalysis = result
                    self.analysisStatus = ""
                    // Se il file non dichiara il BPM, i colori si adeguano a quello trovato.
                    let energetic = self.effectiveBPM >= 115
                    if current.bpm == nil, energetic != self.paletteIsEnergetic {
                        await self.updatePalette(energetic: energetic)
                    }
                }
            }
        }
    }

    private func advance(userInitiated: Bool) {
        guard let index = currentIndex else { return }

        if !userInitiated && repeatMode == .one {
            seek(to: 0)
            active.play()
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
            active.pause()
            seek(to: 0)
        }
    }

    // MARK: - Crossfade

    /// Negli ultimi secondi del brano parte il successivo sull'altro lettore
    /// e i volumi si incrociano.
    private func startCrossfadeIfNeeded() {
        guard crossfadeSeconds > 0, !isCrossfading, !isSeeking, repeatMode != .one, isPlaying,
              let index = currentIndex, duration > crossfadeSeconds * 2 + 5 else { return }
        let remaining = duration - currentTime
        guard remaining <= crossfadeSeconds, remaining > 0.6 else { return }

        let nextIndex: Int
        if index + 1 < queue.count {
            nextIndex = index + 1
        } else if repeatMode == .all {
            nextIndex = 0
        } else {
            return
        }
        let nextSong = queue[nextIndex]
        guard !nextSong.isPodcast, currentSong?.isPodcast != true,
              let item = makeItem(for: nextSong) else { return }

        isCrossfading = true
        let outgoing = active
        let incoming = standby
        incoming.volume = 0
        incoming.replaceCurrentItem(with: item)
        incoming.play()
        activeIsA.toggle()
        currentIndex = nextIndex
        trackDidChange(to: nextSong)

        let seconds = min(crossfadeSeconds, remaining)
        fadeTask = Task {
            let steps = 40
            for step in 1...steps {
                try? await Task.sleep(for: .seconds(seconds / Double(steps)))
                if Task.isCancelled { return }
                // Curva "a potenza costante": il volume totale non cala a metà.
                let p = Double(step) / Double(steps)
                incoming.volume = Float(sin(p * .pi / 2))
                outgoing.volume = Float(cos(p * .pi / 2))
            }
            outgoing.pause()
            outgoing.replaceCurrentItem(with: nil)
            outgoing.volume = 1
            incoming.volume = 1
            self.isCrossfading = false
            self.fadeTask = nil
        }
    }

    /// Chiude subito il crossfade in corso: resta solo il brano nuovo, a volume pieno.
    private func finishCrossfadeNow() {
        guard isCrossfading else { return }
        fadeTask?.cancel()
        fadeTask = nil
        standby.pause()
        standby.replaceCurrentItem(with: nil)
        standby.volume = 1
        active.volume = 1
        isCrossfading = false
    }

    private func cancelCrossfade() {
        finishCrossfadeNow()
    }

    // MARK: - Copertina e colori

    private func loadArtwork(for song: Song) {
        currentArtwork = nil
        if song.isPodcast {
            guard let url = song.artworkURL else { return }
            Task {
                let image = await ArtworkCache.shared.image(key: "pod-" + url.absoluteString, url: url)
                guard self.currentSong?.id == song.id, let image else { return }
                self.currentArtwork = image
                await self.updatePalette(energetic: false)
                self.updateNowPlaying()
            }
            return
        }
        guard let cover = song.coverArt, let client, let url = client.coverArtURL(id: cover, size: 600) else {
            return
        }
        let key = "\(cover)-600"
        Task {
            let image = await ArtworkCache.shared.image(key: key, url: url)
            guard self.currentSong?.id == song.id else { return }
            self.currentArtwork = image
            await self.updatePalette(energetic: self.effectiveBPM >= 115)
            self.updateNowPlaying()
        }
    }

    private func updatePalette(energetic: Bool) async {
        guard let image = currentArtwork, let songId = currentSong?.id else { return }
        paletteIsEnergetic = energetic
        let palette = await Task.detached(priority: .userInitiated) {
            AlbumPalette.make(from: image, energetic: energetic)
        }.value
        if currentSong?.id == songId {
            self.palette = palette
            prepareLockArtwork()
        }
    }

    // MARK: - Copertina animata della schermata di blocco

    /// Cosa è in ascolto adesso (brano, episodio o stazione), per abbinare la copertina animata.
    private var currentMediaId: String? {
        if let station { return "radio-" + station.id }
        return currentSong?.id
    }

    /// Prepara l'anteprima (primo fotogramma); il video vero si crea solo quando iOS lo chiede.
    /// Per la radio si usa il logo della stazione su una targhetta chiara.
    private func prepareLockArtwork() {
        guard AppSettings.animationsEnabled, let image = currentArtwork, let mediaId = currentMediaId else { return }
        let isRadio = station != nil
        let key: String
        if let station {
            key = "radio-" + station.id
        } else if let song = currentSong {
            key = song.coverArt ?? song.artworkURL?.absoluteString ?? song.id
        } else {
            return
        }
        let id = LockScreenArtwork.artworkID(key: key, energetic: isRadio || paletteIsEnergetic)
        if id == lockArtworkInput?.artworkID, lockPreview != nil {
            // Stesso album (o stessa stazione): si riusa quella già pronta.
            lockArtworkSongId = mediaId
            updateNowPlaying()
            return
        }
        let colors = palette.colors.map { UIColor($0) }
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> (LockScreenArtwork.Input, UIImage)? in
                let cover = isRadio ? LockScreenArtwork.logoPlate(image) : image
                let input = LockScreenArtwork.Input(artworkID: id, cover: cover, colors: colors)
                guard let preview = LockScreenArtwork.preview(for: input) else { return nil }
                return (input, preview)
            }.value
            guard self.currentMediaId == mediaId, let result else { return }
            let (input, preview) = result
            // Il video si prepara subito, così è pronto quando guardi la schermata di blocco.
            if !LockScreenArtwork.isReady(input) {
                LockScreenArtwork.note("Preparo il video…")
                Task.detached(priority: .background) { _ = await LockScreenArtwork.videoURL(for: input) }
            }
            self.lockArtworkInput = input
            self.lockPreview = preview
            self.lockArtworkObject = nil
            self.lockArtworkSongId = mediaId
            self.updateNowPlaying()
        }
    }

    /// Crea l'oggetto per iOS una volta sola per ogni copertina.
    private func lockAnimatedArtwork() -> AnyObject? {
        guard #available(iOS 26.0, *), AppSettings.animationsEnabled,
              let input = lockArtworkInput, let preview = lockPreview,
              lockArtworkSongId == currentMediaId else { return nil }
        if let existing = lockArtworkObject { return existing }
        let artwork = Self.makeAnimatedArtwork(input: input, preview: preview)
        lockArtworkObject = artwork
        return artwork
    }

    @available(iOS 26.0, *)
    nonisolated private static func makeAnimatedArtwork(input: LockScreenArtwork.Input, preview: UIImage) -> MPMediaItemAnimatedArtwork {
        MPMediaItemAnimatedArtwork(
            artworkID: input.artworkID,
            previewImageRequestHandler: { @Sendable _ in preview },
            videoAssetFileURLRequestHandler: { @Sendable _ in
                LockScreenArtwork.note("iOS ha chiesto il video")
                let url = await LockScreenArtwork.videoURL(for: input)
                LockScreenArtwork.note(url == nil ? "iOS ha chiesto il video, ma non è pronto" : "Video consegnato a iOS")
                return url
            }
        )
    }

    private func activateSession() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    // MARK: - Avanzamento, BPM riconosciuto e scrobbling

    private func handleTick(_ seconds: Double) {
        guard !isSeeking, seconds.isFinite else { return }
        currentTime = seconds

        // Titoli di coda: arrivati ai secondi finali impostati, l'episodio è finito e si passa oltre.
        if let song = currentSong, song.isPodcast, !outroSkipped, duration > 0, seconds > 5 {
            let outro = Double(PodcastProgress.shared.skipEnd(for: song.podcastFeed))
            if outro > 0, seconds >= duration - outro {
                outroSkipped = true
                PodcastProgress.shared.setListened(song.id, true)
                advance(userInitiated: false)
                return
            }
        }

        if let song = currentSong, !song.isPodcast, isPlaying, abs(seconds - lastQueueSync) >= 30 {
            lastQueueSync = seconds
            scheduleQueueSave(after: 0)
        }

        if let song = currentSong, song.isPodcast, abs(seconds - lastPodcastSave) >= 5 {
            lastPodcastSave = seconds
            let total = duration > 0 ? duration : Double(song.duration ?? 0)
            PodcastProgress.shared.update(song.id, time: seconds, duration: total)
        }

        if let itemDuration = active.currentItem?.duration.seconds, itemDuration.isFinite, itemDuration > 0 {
            duration = itemDuration
        }

        // Regola classica: conta l'ascolto dopo metà brano o 4 minuti
        if !scrobbledCurrent, duration > 0, currentTime >= min(duration * 0.5, 240),
           let song = currentSong, let client {
            scrobbledCurrent = true
            Task { try? await client.scrobble(id: song.id, submission: true) }
        }

        startCrossfadeIfNeeded()
    }

    /// Salva subito il punto dell'episodio in ascolto (alla pausa e quando l'app va in secondo piano).
    func savePodcastPosition() {
        guard let song = currentSong, song.isPodcast, !isSeeking else { return }
        let time = playbackTime()
        let total = duration > 0 ? duration : Double(song.duration ?? 0)
        guard time.isFinite else { return }
        PodcastProgress.shared.update(song.id, time: time, duration: total)
    }

    // MARK: - Battito per le animazioni

    /// Punto esatto del brano che stai ascoltando (letto a ogni fotogramma).
    func playbackTime() -> Double {
        let seconds = active.currentTime().seconds
        return seconds.isFinite ? seconds : currentTime
    }

    /// Valore del battito adesso (0…1): solo sui colpi di cassa veri.
    func currentPulse(now: Double = Date().timeIntervalSinceReferenceDate) -> Double {
        guard isPlaying, AppSettings.animationsEnabled else { return 0 }
        if let analysis = trackAnalysis, analysis.songId == currentSong?.id {
            return analysis.pulse(at: playbackTime() + beatOffset)
        }
        // Analisi non ancora pronta: tutto fermo, niente colpi finti.
        return 0
    }

    /// Intensità della musica adesso (0…1): fa "respirare" lo sfondo anche senza cassa.
    func currentEnergy() -> Double {
        guard isPlaying, AppSettings.animationsEnabled,
              let analysis = trackAnalysis, analysis.songId == currentSong?.id else { return 0.35 }
        return analysis.energy(at: playbackTime() + beatOffset)
    }

    // MARK: - Osservatori

    private func addObservers() {
        for player in [playerA, playerB] {
            let observer = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
                queue: .main
            ) { @Sendable [weak self, weak player] time in
                let seconds = time.seconds
                MainActor.assumeIsolated {
                    guard let self, let player, player === self.active else { return }
                    self.handleTick(seconds)
                }
            }
            timeObservers.append(observer)

            let observation = player.observe(\.timeControlStatus, options: [.initial, .new]) { @Sendable [weak self] observed, _ in
                let status = observed.timeControlStatus
                Task { @MainActor in
                    guard let self, observed === self.active else { return }
                    self.isPlaying = status != .paused
                    self.isBuffering = status == .waitingToPlayAtSpecifiedRate
                    self.updateNowPlaying()
                    if status == .paused {
                        self.savePodcastPosition()
                        self.scheduleQueueSave(after: 0.5)
                    }
                }
            }
            statusObservations.append(observation)
        }

        let center = NotificationCenter.default

        tokens.append(center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                         object: nil, queue: .main) { @Sendable [weak self] note in
            let item = note.object as? AVPlayerItem
            MainActor.assumeIsolated {
                guard let self, let item, item === self.active.currentItem else { return }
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
                // Cambia l'uscita audio: si usa la correzione salvata per quella.
                self?.refreshBeatOffset()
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
            finishCrossfadeNow()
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
        commands.skipForwardCommand.preferredIntervals = [30]
        commands.skipBackwardCommand.preferredIntervals = [15]
        commands.skipForwardCommand.isEnabled = false
        commands.skipBackwardCommand.isEnabled = false
        commands.skipForwardCommand.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in self?.skip(by: 30) }
            return .success
        }
        commands.skipBackwardCommand.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in self?.skip(by: -15) }
            return .success
        }
        commands.changePlaybackPositionCommand.addTarget { @Sendable [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }
    }

    /// Con un podcast, nella schermata di blocco compaiono -15 / +30 al posto di indietro / avanti.
    private func updateSkipCommands(podcast: Bool) {
        let commands = MPRemoteCommandCenter.shared()
        commands.skipForwardCommand.isEnabled = podcast
        commands.skipBackwardCommand.isEnabled = podcast
        commands.nextTrackCommand.isEnabled = !podcast
        commands.previousTrackCommand.isEnabled = !podcast
    }

    private func updateNowPlaying() {
        let infoCenter = MPNowPlayingInfoCenter.default()
        if let station {
            var info: [String: Any] = [
                MPMediaItemPropertyTitle: streamTitle ?? station.name,
                MPMediaItemPropertyArtist: station.name,
                MPNowPlayingInfoPropertyIsLiveStream: true,
                MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(currentRate) : 0.0,
                MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
            ]
            if let image = currentArtwork {
                info[MPMediaItemPropertyArtwork] = Self.makeArtwork(image)
            }
            if #available(iOS 26.0, *),
               MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork),
               let animated = lockAnimatedArtwork() {
                info[MPNowPlayingInfoProperty3x4AnimatedArtwork] = animated
            }
            infoCenter.nowPlayingInfo = info
            return
        }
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
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(currentRate) : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let image = currentArtwork {
            info[MPMediaItemPropertyArtwork] = Self.makeArtwork(image)
        }
        if #available(iOS 26.0, *) {
            let keys = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys
            LockArtworkStatus.shared.supported = keys.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork)
                ? "sì (a tutto schermo)" : (keys.isEmpty ? "no" : "solo quadrata")
            if keys.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork), let animated = lockAnimatedArtwork() {
                info[MPNowPlayingInfoProperty3x4AnimatedArtwork] = animated
            }
        } else {
            LockArtworkStatus.shared.supported = "no (serve iOS 26)"
        }
        infoCenter.nowPlayingInfo = info
    }

    /// Creata fuori dal MainActor: iOS chiede l'immagine da un thread secondario.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }
}


/// Legge dallo stream della radio il titolo del brano in onda (metadati "ICY").
final class StreamTitleReader: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    var onTitle: (@MainActor (String?) -> Void)?

    func attach(to item: AVPlayerItem) {
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(self, queue: .main)
        item.add(output)
    }

    func metadataOutput(_ output: AVPlayerItemMetadataOutput,
                        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                        from track: AVPlayerItemTrack?) {
        let items = groups.flatMap(\.items)
        let titleItem = items.first(where: { $0.identifier == .icyMetadataStreamTitle })
            ?? items.first(where: { $0.commonKey == .commonKeyTitle })
        let artistItem = items.first(where: { $0.commonKey == .commonKeyArtist })
        guard let titleItem else { return }
        Task { @MainActor [weak self] in
            let raw = try? await titleItem.load(.stringValue)
            var title = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
            // Flussi HLS: titolo e artista arrivano separati.
            if let artistItem, let artist = try? await artistItem.load(.stringValue),
               !artist.isEmpty, let current = title, !current.isEmpty, !current.contains(artist) {
                title = "\(artist) - \(current)"
            }
            self?.onTitle?(title?.isEmpty == false ? title : nil)
        }
    }
}
