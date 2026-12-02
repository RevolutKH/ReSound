import SwiftUI

/// La sala d'ascolto: giradischi in 3D, cassa dei dischi, leva sul muro.
/// È una zona a parte: si entra alzando la leva in Home e si esce abbassandola.
struct SlowRoomView: View {
    @Environment(SlowRoom.self) private var slow
    @Environment(PlayerController.self) private var player
    @Environment(AppSession.self) private var session

    @State private var introToken = 0
    @State private var leverVisible = false
    @State private var labelImage: UIImage?
    @State private var showCatena = false
    @State private var showFader = false
    @State private var wheelSelection = 0
    @State private var leverMidY: CGFloat = 700
    @State private var volume = VolumeController()

    private var hasRecord: Bool { slow.phase == .turntable && slow.album != nil }

    var body: some View {
        ZStack {
            Color(hex: 0x0A090D).ignoresSafeArea()

            TurntableScene(hasRecord: hasRecord,
                           label: labelImage,
                           spinning: hasRecord && player.isPlaying,
                           armProgress: hasRecord ? albumProgress : nil,
                           armLifted: !(hasRecord && player.isPlaying),
                           introToken: introToken,
                           onIntroFinished: introFinished)
                .ignoresSafeArea()
                .offset(x: showFader ? -60 : 0)
                .gesture(removeGesture)
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 22)
                Spacer(minLength: 0)
                if slow.phase == .turntable {
                    playerControls
                        .padding(.horizontal, 22)
                        .padding(.bottom, 18)
                        .transition(.opacity)
                }
                wallLever
                    .padding(.bottom, 14)
            }

            if slow.phase == .crate {
                CrateView(albums: slow.albums, isScanning: slow.isScanning) { album in
                    pick(album)
                }
                .padding(.bottom, 130)
                .background(
                    Color(hex: 0x0D0B10).opacity(0.94)
                        .ignoresSafeArea()
                        .padding(.bottom, 120)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.85),
                                                     .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                )
                .transition(.flipFromBelow)
                .zIndex(2)
            }
        }
        .background { if showFader { HiddenVolumeView(controller: volume).frame(width: 1, height: 1) } }
        .sheet(isPresented: $showCatena) {
            CatenaView(song: player.currentSong)
                .presentationDragIndicator(.visible)
        }
        .task(id: slow.album?.id) { await loadLabel() }
        .task {
            if let client = session.client { await slow.scan(client: client) }
        }
        .onAppear(perform: appear)
        .onChange(of: player.currentIndex) { _, index in
            if let index, index != wheelSelection { wheelSelection = index }
        }
        .onChange(of: wheelSelection) { _, index in
            guard hasRecord, index != player.currentIndex, player.queue.indices.contains(index) else { return }
            player.jump(to: index)
        }
    }

    // MARK: - Arrivo

    private func appear() {
        if slow.phase == .intro {
            leverVisible = false
            introToken += 1
        } else {
            slow.restore(player: player)
            leverVisible = true
            if let index = player.currentIndex { wheelSelection = index }
        }
    }

    /// Fine del giro della camera: la leva fa «pop» sul muro, poi si apre la cassa.
    private func introFinished() {
        Task { @MainActor in
            // Un respiro, poi la leva fa «pop» sul muro e si incastra.
            try? await Task.sleep(for: .seconds(0.8))
            Haptics.play(.click)
            withAnimation(.spring(response: 0.8, dampingFraction: 0.55)) { leverVisible = true }
            try? await Task.sleep(for: .seconds(0.9))
            Haptics.play(.heavy)
            // Ancora un attimo sul giradischi vuoto, poi la visuale si ribalta sulla cassa.
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.easeInOut(duration: 1.8)) { slow.phase = .crate }
        }
    }

    // MARK: - Dischi

    private func pick(_ album: SlowAlbum) {
        guard let client = session.client else { return }
        Task {
            do {
                withAnimation(.easeInOut(duration: 1.8)) {
                    // La visuale torna al giradischi mentre il disco arriva.
                    slowPhaseToTurntablePlaceholder()
                }
                try await slow.place(album, client: client, player: player)
                wheelSelection = 0
            } catch {
                Haptics.play(.error)
                withAnimation { slow.phase = .crate }
            }
        }
    }

    /// Mentre si carica l'album la cassa si chiude già.
    private func slowPhaseToTurntablePlaceholder() {
        slow.phase = .turntable
    }

    /// Scorri in alto sul disco: torna nella sua busta e nella cassa.
    private var removeGesture: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                guard hasRecord, value.translation.height < -80,
                      abs(value.translation.height) > abs(value.translation.width) else { return }
                Haptics.play(.swipe)
                showFader = false
                slow.removeRecord(player: player)
                // removeRecord riporta alla cassa: la si fa apparire dopo che il disco è salito.
                slow.phase = .turntable
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.6))
                    withAnimation(.easeInOut(duration: 1.8)) { slow.phase = .crate }
                }
            }
    }

    private func loadLabel() async {
        guard let cover = slow.album?.coverArt, let client = session.client,
              let url = client.coverArtURL(id: cover, size: 600) else { return }
        labelImage = await ArtworkCache.shared.image(key: "\(cover)-600", url: url)
    }

    /// Avanzamento nell'album intero (per la posizione del braccio).
    private var albumProgress: Double {
        let durations = player.queue.map { Double($0.duration ?? 0) }
        let total = durations.reduce(0, +)
        guard total > 0, let index = player.currentIndex else { return 0 }
        let before = durations.prefix(index).reduce(0, +)
        return min(max((before + player.currentTime) / total, 0), 1)
    }

    // MARK: - Interfaccia

    private var topBar: some View {
        HStack {
            Spacer()
            HardKey(accessibilityLabel: "Catena: tutti i dati del suono", action: { showCatena = true }) {
                VStack(spacing: 4) {
                    Text("CATENA").font(.doto(9, black: true))
                    LED(on: player.currentSong != nil, color: Theme.ledGreen, size: 5)
                }
            }
        }
        .padding(.top, 6)
    }

    /// Scaletta a rotella + play, avanti e volume.
    private var playerControls: some View {
        VStack(spacing: 14) {
            if let album = slow.album {
                VStack(spacing: 3) {
                    Text(album.name).font(.doto(16, black: true)).lineLimit(1)
                    Text(album.artist).font(.doto(11)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
            }
            Picker("Scaletta", selection: $wheelSelection) {
                ForEach(Array(player.queue.enumerated()), id: \.offset) { index, song in
                    Text("\(index + 1). \(song.title)")
                        .font(.doto(15, black: true))
                        .foregroundStyle(Theme.ink)
                        .tag(index)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 110)
            .clipped()
            .recessed(cornerRadius: 18)
            .padding(.trailing, showFader ? 96 : 0)

            HStack(spacing: 22) {
                HardKey(kind: .hot(.standard), haptic: .heavy,
                        accessibilityLabel: player.isPlaying ? "Pausa" : "Riproduci",
                        action: { player.togglePlayPause() }) {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 22, weight: .bold))
                }
                HardKey(haptic: .medium, accessibilityLabel: "Brano successivo", action: { player.next() }) {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 19, weight: .bold))
                }
                HardKey(latched: showFader, accessibilityLabel: "Volume", action: {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { showFader.toggle() }
                }) {
                    VStack(spacing: 4) {
                        Text("VOL").font(.doto(10, black: true))
                        LED(on: showFader, size: 5)
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if showFader {
                    SlowFader(volume: volume)
                        .offset(x: 8, y: -70)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    /// La leva appoggiata al muro, nel suo incavo. La abbassi per tornare in Home.
    private var wallLever: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(hex: 0x09080B))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.black, .white.opacity(0.07)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
                )
                .frame(width: 92, height: 92)
                .opacity(leverVisible ? 1 : 0)
            if leverVisible {
                SlowLever(isUp: true, size: 80) {
                    Doors.close(splitAt: leverMidY) {
                        slow.leave(player: player)
                    }
                }
                .transition(.scale(scale: 0.2).combined(with: .opacity))
            }
        }
        .frame(height: 96)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midY } action: { leverMidY = $0 }
    }
}

/// Il cursore del volume, come quelli dei giradischi: lo alzi e il volume sale.
struct SlowFader: View {
    let volume: VolumeController
    private let height: CGFloat = 190
    @State private var lastStep = -1

    var body: some View {
        let value = CGFloat(volume.volume)
        ZStack(alignment: .top) {
            // Scala a tacche.
            VStack(spacing: 0) {
                ForEach(0..<11, id: \.self) { i in
                    HStack(spacing: 4) {
                        Text("\(10 - i)").font(.doto(7, black: true)).foregroundStyle(Theme.textTertiary).frame(width: 12, alignment: .trailing)
                        Rectangle().fill(Theme.ink.opacity(i % 5 == 0 ? 0.5 : 0.25)).frame(width: i % 5 == 0 ? 10 : 6, height: 1.5)
                        Spacer()
                    }
                    .frame(height: height / 10)
                }
            }
            .frame(height: height + height / 10)
            .offset(y: -height / 20)
            // Fessura.
            Capsule()
                .fill(Color(hex: 0x050406))
                .frame(width: 6, height: height)
                .shadow(color: .white.opacity(0.06), radius: 0, y: 1)
                .offset(x: 10)
            // Cursore in alluminio.
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xECE7F0), Color(hex: 0x9C98A1), Color(hex: 0xC9C2CF)], startPoint: .top, endPoint: .bottom))
                .overlay(Rectangle().fill(.black.opacity(0.55)).frame(height: 2))
                .frame(width: 38, height: 22)
                .shadow(color: .black.opacity(0.6), radius: 4, y: 3)
                .offset(x: 10, y: (1 - value) * height - 11)
        }
        .frame(width: 72, height: height + 20)
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .chassis(cornerRadius: 18)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { drag in
                    let y = drag.location.y - 22
                    let newValue = Float(min(max(1 - y / height, 0), 1))
                    volume.set(newValue)
                    let step = Int(newValue * 20)
                    if step != lastStep {
                        lastStep = step
                        Haptics.play(step == 0 || step == 20 ? .limit : (step % 5 == 0 ? .detent : .tick))
                    }
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue("\(Int(volume.volume * 100)) per cento")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: volume.set(volume.volume + 0.0625)
            case .decrement: volume.set(volume.volume - 0.0625)
            @unknown default: break
            }
        }
    }
}

private struct FlipFromBelow: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(active ? 55 : 0), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.6)
            .offset(y: active ? 700 : 0)
            .opacity(active ? 0 : 1)
    }
}

extension AnyTransition {
    /// La visuale si ribalta: la cassa arriva dal basso, come se ti sporgessi sopra.
    static var flipFromBelow: AnyTransition {
        .modifier(active: FlipFromBelow(active: true), identity: FlipFromBelow(active: false))
    }
}
