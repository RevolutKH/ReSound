import SwiftUI

/// La sala d'ascolto: giradischi in 3D, cassa dei dischi, leva sul muro.
/// È una zona a parte: si entra alzando la leva in Home e si esce abbassandola.
struct SlowRoomView: View {
    @Environment(SlowRoom.self) private var slow
    @Environment(PlayerController.self) private var player
    @Environment(AppSession.self) private var session

    @State private var director = RoomDirector()
    @State private var volume = VolumeController()
    @State private var crateIndex = 0
    @State private var showCatena = false
    @State private var showFader = false
    @State private var wheelSelection = 0
    @State private var busy = false

    // Leva: dov'è e quanto è grande (si muove nello spazio "room", cioè lo schermo intero).
    private enum LeverPhase { case hidden, flying, onWall }
    @State private var leverPhase: LeverPhase = .hidden
    @State private var leverPos: CGPoint = .zero
    @State private var leverScale: CGFloat = 1
    @State private var socketVisible = false
    @State private var wallCenter: CGPoint = .zero

    // Cassa: sfoglio e ricerca.
    @State private var dragStart: Int?
    @State private var dragMoved = false
    @State private var searching = false
    @State private var query = ""
    @State private var flipTask: Task<Void, Never>?
    @FocusState private var fieldFocused: Bool

    private var hasRecord: Bool { slow.phase == .turntable && slow.album != nil }

    var body: some View {
        GeometryReader { geo in
            room(insets: geo.safeAreaInsets)
        }
    }

    private func room(insets: EdgeInsets) -> some View {
        ZStack {
            Color(hex: 0x0A090D)

            TurntableScene(director: director,
                           spinning: hasRecord && player.isPlaying,
                           armProgress: hasRecord ? albumProgress : nil,
                           armLifted: !(hasRecord && player.isPlaying),
                           volume: volume.volume,
                           crateIndex: crateIndex,
                           albums: slow.albums)
                .offset(x: showFader ? -78 : 0)
                .accessibilityHidden(true)

            // Superficie per i gesti sulla scena (sopra i controlli in basso).
            gestureSurface

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 22)
                Spacer(minLength: 0)
                if slow.phase == .crate {
                    Text(slow.albums.isEmpty
                         ? (slow.isScanning ? "CERCO GLI ALBUM LOSSLESS…" : "NESSUN ALBUM LOSSLESS")
                         : "TRASCINA PER SFOGLIARE · TOCCA PER PRENDERE")
                        .font(.doto(10, black: true))
                        .tracking(2)
                        .foregroundStyle(Theme.ink.opacity(0.4))
                        .padding(.bottom, 14)
                        .transition(.opacity)
                }
                if hasRecord && !busy {
                    playerControls
                        .padding(.leading, 22)
                        .padding(.trailing, showFader ? 112 : 22)
                        .padding(.bottom, 16)
                        .transition(.opacity)
                }
                socket
                    .padding(.bottom, 12)
            }
            .padding(.top, insets.top)
            .padding(.bottom, insets.bottom)

            if showFader {
                SlowFader(volume: volume)
                    .padding(.trailing, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.top, 120)
                    .padding(.bottom, 150)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            leverOverlay
        }
        .coordinateSpace(name: "room")
        .ignoresSafeArea()
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: showFader)
        .background { if showFader { HiddenVolumeView(controller: volume).frame(width: 1, height: 1) } }
        .sheet(isPresented: $showCatena) {
            CatenaView(song: player.currentSong)
                .presentationDragIndicator(.visible)
        }
        .task {
            director.coverLoader = { @MainActor [session] cover in
                guard let url = session.client?.coverArtURL(id: cover, size: 600) else { return nil }
                return await ArtworkCache.shared.image(key: "\(cover)-600", url: url)
            }
            if let client = session.client { await slow.scan(client: client) }
        }
        .onAppear(perform: appear)
        .onChange(of: wallCenter) { _, center in
            if leverPhase == .onWall { leverPos = center }
        }
        .onChange(of: player.currentIndex) { _, index in
            if let index, index != wheelSelection { wheelSelection = index }
        }
        .onChange(of: wheelSelection) { _, index in
            guard hasRecord, index != player.currentIndex, player.queue.indices.contains(index) else { return }
            player.jump(to: index)
        }
        .onChange(of: query) { _, text in searchAndFlip(text) }
    }

    // MARK: - Arrivo

    private func appear() {
        if slow.phase == .intro {
            leverPhase = .hidden
            socketVisible = false
            Task { @MainActor in
                // Aspetta che la scena sia pronta, poi la macro sulla leva e il giro.
                try? await Task.sleep(for: .seconds(0.05))
                director.coordinator?.startIntro(leverScreenY: slow.entryLeverY) { point, size in
                    popLever(from: point, apparentSize: size)
                }
            }
        } else {
            slow.restore(player: player)
            socketVisible = true
            leverPhase = .onWall
            if let index = player.currentIndex { wheelSelection = index }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.1))
                leverPos = wallCenter
                if slow.phase == .turntable, let album = slow.album, let index = slow.albums.firstIndex(where: { $0.id == album.id }) {
                    crateIndex = index
                    director.coordinator?.restorePlatter(index: index)
                }
                director.coordinator?.jump(toCrate: slow.phase == .crate)
            }
        }
    }

    /// La leva fa «pop» fuori dal giradischi, resta sospesa, vola al muro e si incastra («pop»).
    private func popLever(from point: CGPoint, apparentSize: CGFloat) {
        leverPos = point
        leverScale = apparentSize / 80
        leverPhase = .flying
        director.coordinator?.setLeverVisible(false)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.05))
            // Pop fuori.
            Haptics.play(.click)
            withAnimation(.spring(response: 0.28, dampingFraction: 0.55)) {
                leverPos = CGPoint(x: point.x, y: point.y - 70)
                leverScale = 0.72
            }
            try? await Task.sleep(for: .seconds(0.35))
            // Sospesa: galleggia un attimo, intanto compare l'incavo sul muro.
            withAnimation(.easeInOut(duration: 0.45)) { leverPos.y -= 7; socketVisible = true }
            try? await Task.sleep(for: .seconds(0.45))
            withAnimation(.easeInOut(duration: 0.45)) { leverPos.y += 5 }
            try? await Task.sleep(for: .seconds(0.45))
            // Vola al muro, un po' più grande, come se fosse davanti.
            withAnimation(.easeIn(duration: 0.42)) {
                leverPos = wallCenter
                leverScale = 1.12
            }
            try? await Task.sleep(for: .seconds(0.42))
            // Pop dentro l'incavo.
            Haptics.play(.heavy)
            withAnimation(.spring(response: 0.22, dampingFraction: 0.5)) { leverScale = 1 }
            leverPhase = .onWall
            // Un respiro sul giradischi vuoto, poi la camera va sulla cassa.
            try? await Task.sleep(for: .seconds(1.2))
            director.coordinator?.showCrate(duration: 1.6)
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.easeOut(duration: 0.5)) { slow.phase = .crate }
        }
    }

    // MARK: - Cassa e disco

    private var gestureSurface: some View {
        Color.clear
            .contentShape(Rectangle())
            .padding(.top, 130)
            .padding(.bottom, hasRecord ? 360 : 140)
            .gesture(slow.phase == .crate ? crateGesture : nil)
            .simultaneousGesture(hasRecord ? removeGesture : nil)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(crateAccessibilityLabel)
            .accessibilityAdjustableAction { direction in
                guard slow.phase == .crate else { return }
                switch direction {
                case .increment: step(to: crateIndex + 1)
                case .decrement: step(to: crateIndex - 1)
                @unknown default: break
                }
            }
            .accessibilityAction { if slow.phase == .crate { pickCurrent() } }
    }

    private var crateGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil {
                    dragStart = crateIndex
                    dragMoved = false
                }
                if abs(value.translation.height) > 8 { dragMoved = true }
                // Verso di te (giù) i dischi si ribaltano in avanti.
                let steps = Int((value.translation.height / 30).rounded())
                step(to: (dragStart ?? crateIndex) + steps)
            }
            .onEnded { _ in
                if !dragMoved { pickCurrent() }
                dragStart = nil
            }
    }

    private func step(to target: Int) {
        guard !slow.albums.isEmpty, !busy else { return }
        let clamped = min(max(target, 0), slow.albums.count - 1)
        guard clamped != crateIndex else { return }
        let oldLetter = slow.albums[crateIndex].letter
        crateIndex = clamped
        Haptics.play(slow.albums[crateIndex].letter != oldLetter ? .detent : .tick)
    }

    private func pickCurrent() {
        guard slow.phase == .crate, !busy, slow.albums.indices.contains(crateIndex),
              let client = session.client, let coordinator = director.coordinator else { return }
        let album = slow.albums[crateIndex]
        busy = true
        fieldFocused = false
        searching = false
        coordinator.pick(crateIndex) {
            Task { @MainActor in
                do {
                    try await slow.place(album, client: client, player: player)
                    wheelSelection = 0
                } catch {
                    Haptics.play(.error)
                }
                withAnimation(.easeOut(duration: 0.4)) { busy = false }
            }
        }
    }

    /// Scorri in alto sul disco: torna nella sua busta e nella cassa.
    private var removeGesture: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                guard hasRecord, !busy, value.translation.height < -80,
                      abs(value.translation.height) > abs(value.translation.width) else { return }
                Haptics.play(.swipe)
                showFader = false
                busy = true
                slow.removeRecord(player: player)
                slow.phase = .turntable
                director.coordinator?.putBack {
                    withAnimation(.easeOut(duration: 0.4)) {
                        slow.phase = .crate
                        busy = false
                    }
                }
            }
    }

    private var crateAccessibilityLabel: String {
        guard slow.phase == .crate, slow.albums.indices.contains(crateIndex) else { return "Giradischi" }
        let a = slow.albums[crateIndex]
        return "Cassa dei dischi. \(a.name) di \(a.artist), \(crateIndex + 1) di \(slow.albums.count)"
    }

    /// Scrivi l'artista: la cassa sfoglia da sola fino a lui.
    private func searchAndFlip(_ text: String) {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard q.count >= 2,
              let target = slow.albums.firstIndex(where: { ($0.artist + " " + $0.name).lowercased().contains(q) }) else { return }
        flipTask?.cancel()
        flipTask = Task { @MainActor in
            while crateIndex != target, !Task.isCancelled {
                step(to: crateIndex + (target > crateIndex ? 1 : -1))
                try? await Task.sleep(for: .seconds(0.06))
            }
        }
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
        HStack(spacing: 12) {
            if slow.phase == .crate {
                ZStack(alignment: .leading) {
                    if searching {
                        TextField("", text: $query, prompt: Text("Cerca artista o album").foregroundStyle(Theme.textTertiary))
                            .font(.doto(16, black: true))
                            .foregroundStyle(Theme.ink)
                            .focused($fieldFocused)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .padding(.horizontal, 14)
                            .frame(height: 56)
                            .recessed(cornerRadius: 17)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("La cassa").font(.doto(20, black: true)).foregroundStyle(Theme.ink)
                            Text(slow.albums.isEmpty ? " " : "\(slow.albums.count) DISCHI · SOLO LOSSLESS")
                                .font(.doto(10, black: true))
                                .tracking(1.5)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .frame(height: 56)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HardKey(accessibilityLabel: searching ? "Chiudi la ricerca" : "Cerca nella cassa", action: {
                    searching.toggle()
                    query = ""
                    fieldFocused = searching
                }) {
                    Image(systemName: searching ? "xmark" : "magnifyingglass").font(.system(size: 18, weight: .bold))
                }
            } else {
                Spacer()
            }
            HardKey(accessibilityLabel: "Catena: tutti i dati del suono", action: { showCatena = true }) {
                VStack(spacing: 4) {
                    Text("CATENA").font(.doto(9, black: true))
                    LED(on: player.currentSong != nil && hasRecord, color: Theme.ledGreen, size: 5)
                }
            }
        }
        .padding(.top, 6)
        .animation(.easeOut(duration: 0.3), value: slow.phase)
    }

    /// Scaletta a rotella + play, avanti e volume.
    private var playerControls: some View {
        VStack(spacing: 14) {
            if let album = slow.album {
                VStack(spacing: 3) {
                    Text(album.name).font(.doto(16, black: true)).lineLimit(1)
                    Text(album.artist).font(.doto(11)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
                .foregroundStyle(Theme.ink)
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

            HStack(spacing: 22) {
                HardKey(kind: .hot(.standard), haptic: .heavy,
                        accessibilityLabel: player.isPlaying ? "Pausa" : "Riproduci",
                        action: { player.togglePlayPause() }) {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 22, weight: .bold))
                }
                HardKey(haptic: .medium, accessibilityLabel: "Brano successivo", action: { player.next() }) {
                    Image(systemName: "forward.end.fill").font(.system(size: 19, weight: .bold))
                }
                HardKey(latched: showFader, accessibilityLabel: "Volume", action: { showFader.toggle() }) {
                    VStack(spacing: 4) {
                        Text("VOL").font(.doto(10, black: true))
                        LED(on: showFader, size: 5)
                    }
                }
            }
        }
    }

    /// L'incavo sul muro dove si incastra la leva.
    private var socket: some View {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
            .fill(Color(hex: 0x09080B))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.black, .white.opacity(0.07)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
            )
            .frame(width: 92, height: 92)
            .opacity(socketVisible ? 1 : 0)
            .onGeometryChange(for: CGPoint.self) { proxy in
                let frame = proxy.frame(in: .named("room"))
                return CGPoint(x: frame.midX, y: frame.midY)
            } action: { wallCenter = $0 }
    }

    @ViewBuilder
    private var leverOverlay: some View {
        if leverPhase != .hidden {
            SlowLever(isUp: true, size: 80) {
                Doors.close(splitAt: wallCenter.y) {
                    slow.leave(player: player)
                }
            }
            .allowsHitTesting(leverPhase == .onWall)
            .scaleEffect(leverScale)
            .shadow(color: .black.opacity(leverPhase == .flying ? 0.55 : 0), radius: 14, y: 18)
            .position(leverPos)
        }
    }
}

/// Il cursore del volume, come quelli dei giradischi: lo alzi e il volume sale.
/// Occupa la fascia a destra che si libera quando la scena scivola a sinistra.
struct SlowFader: View {
    let volume: VolumeController
    @State private var lastStep = -1

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height - 40
            let value = CGFloat(volume.volume)
            ZStack(alignment: .top) {
                // Scala a tacche.
                VStack(spacing: 0) {
                    ForEach(0..<11, id: \.self) { i in
                        HStack(spacing: 4) {
                            Text("\(10 - i)").font(.doto(8, black: true)).foregroundStyle(Theme.textTertiary).frame(width: 14, alignment: .trailing)
                            Rectangle().fill(Theme.ink.opacity(i % 5 == 0 ? 0.5 : 0.25)).frame(width: i % 5 == 0 ? 12 : 7, height: 1.5)
                            Spacer(minLength: 0)
                        }
                        .frame(height: height / 10)
                    }
                }
                .frame(height: height + height / 10)
                .offset(y: 20 - height / 20)
                // Fessura.
                Capsule()
                    .fill(Color(hex: 0x050406))
                    .frame(width: 7, height: height)
                    .offset(x: 12, y: 20)
                // Cursore in alluminio.
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0xECE7F0), Color(hex: 0x9C98A1), Color(hex: 0xC9C2CF)], startPoint: .top, endPoint: .bottom))
                    .overlay(Rectangle().fill(.black.opacity(0.55)).frame(height: 2))
                    .frame(width: 42, height: 26)
                    .shadow(color: .black.opacity(0.6), radius: 4, y: 3)
                    .offset(x: 12, y: 20 + (1 - value) * height - 13)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { drag in
                        let newValue = Float(min(max(1 - (drag.location.y - 20) / height, 0), 1))
                        volume.set(newValue)
                        let step = Int(newValue * 20)
                        if step != lastStep {
                            lastStep = step
                            Haptics.play(step == 0 || step == 20 ? .limit : (step % 5 == 0 ? .detent : .tick))
                        }
                    }
            )
        }
        .frame(width: 84)
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .chassis(cornerRadius: 20)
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
