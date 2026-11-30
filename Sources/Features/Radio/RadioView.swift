import SwiftUI

/// Scheda Radio: sintonizzatore con display, 6 preset e le stazioni del server.
struct RadioView: View {
    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player
    @Environment(RadioPresets.self) private var presets

    @State private var serverStations: [RadioStation] = []
    @State private var serverLoaded = false
    @State private var search: SearchTarget?
    @State private var stationToSave: RadioStation?

    /// Ricerca aperta: per ascoltare, oppure per riempire un preset preciso.
    struct SearchTarget: Identifiable {
        let slot: Int?
        var id: Int { slot ?? -1 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    TunerDisplay()
                    transport
                    presetGrid
                    serverSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .deckClearance()
            .scrollIndicators(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .statusBarShield()
            .toolbar(.hidden, for: .navigationBar)
            .task { await loadServerStations() }
            .sheet(item: $search) { target in
                RadioSearchView(slot: target.slot)
            }
            .confirmationDialog("Salva nel preset", isPresented: Binding(
                get: { stationToSave != nil },
                set: { if !$0 { stationToSave = nil } }
            ), titleVisibility: .visible) {
                ForEach(0..<RadioPresets.count, id: \.self) { index in
                    Button("\(index + 1) · \(presets.slots[index]?.name ?? "vuoto")") {
                        if let station = stationToSave { presets.set(station, at: index) }
                        stationToSave = nil
                    }
                }
            }
        }
    }

    // MARK: Intestazione

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("RADIO")
                    .font(.doto(30, black: true))
                Text("SINTONIZZATORE")
                    .font(.doto(11, black: true))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            HardKey(haptic: .click, size: 48, accessibilityLabel: "Cerca una radio",
                    action: { search = SearchTarget(slot: nil) }) {
                DeckIconView(icon: .search, color: Theme.ink)
            }
        }
    }

    // MARK: Tasti

    private var transport: some View {
        HStack(spacing: 16) {
            HardKey(haptic: .medium, accessibilityLabel: "Stazione precedente", action: previous) {
                GlyphView(glyph: .previous, size: 20)
            }
            .disabled(presets.filled.isEmpty)

            HardKey(kind: .hot(player.palette.key), haptic: .heavy, size: 72,
                    accessibilityLabel: isOnAir ? "Pausa" : "Accendi",
                    action: playPause) {
                GlyphView(glyph: isOnAir ? .pause : .play, size: 26)
            }
            .disabled(player.station == nil && presets.filled.isEmpty)

            HardKey(haptic: .medium, accessibilityLabel: "Stazione successiva", action: next) {
                GlyphView(glyph: .next, size: 20)
            }
            .disabled(presets.filled.isEmpty)
        }
        .frame(maxWidth: .infinity)
    }

    private var isOnAir: Bool { player.station != nil && player.isPlaying }

    private func playPause() {
        if player.station != nil {
            player.togglePlayPause()
        } else if let first = presets.filled.first {
            player.playRadio(first, presets: presets.filled)
        }
    }

    private func next() {
        if player.station != nil { player.next() } else { step(1) }
    }

    private func previous() {
        if player.station != nil { player.previous() } else { step(-1) }
    }

    private func step(_ direction: Int) {
        let list = presets.filled
        guard !list.isEmpty else { return }
        player.playRadio(direction > 0 ? list[0] : list[list.count - 1], presets: list)
    }

    // MARK: Preset

    private var presetGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("PRESET")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 14) {
                ForEach(0..<RadioPresets.count, id: \.self) { index in
                    PresetKey(number: index + 1,
                              station: presets.slots[index],
                              onAir: presets.slots[index] != nil && presets.slots[index]?.id == player.station?.id,
                              accent: player.palette.accent) {
                        if let station = presets.slots[index] {
                            player.playRadio(station, presets: presets.filled)
                        } else {
                            search = SearchTarget(slot: index)
                        }
                    }
                    .contextMenu {
                        if presets.slots[index] != nil {
                            Button {
                                search = SearchTarget(slot: index)
                            } label: {
                                Label("Cambia stazione", systemImage: "arrow.triangle.2.circlepath")
                            }
                            Button(role: .destructive) {
                                presets.set(nil, at: index)
                            } label: {
                                Label("Svuota preset", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            Text("Tieni premuto un preset per cambiarlo o svuotarlo.")
                .font(.doto(11))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    // MARK: Stazioni su Navidrome

    @ViewBuilder
    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("SUL TUO SERVER")
            if !serverLoaded {
                ProgressView().tint(.white).frame(maxWidth: .infinity).padding(20)
            } else if serverStations.isEmpty {
                Text("Nessuna radio su Navidrome.")
                    .font(.doto(12))
                    .foregroundStyle(Theme.textTertiary)
            } else {
                VStack(spacing: 0) {
                    ForEach(serverStations) { station in
                        StationRow(station: station,
                                   onAir: player.station?.id == station.id,
                                   accent: player.palette.accent,
                                   onPlay: { player.playRadio(station, presets: presets.filled) },
                                   onSave: { stationToSave = station })
                    }
                }
                .padding(.vertical, 4)
                .recessed(cornerRadius: 18)
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.doto(13, black: true))
            .foregroundStyle(Theme.textSecondary)
    }

    /// Carica le radio di Navidrome e cerca su Radio Browser logo e formato di ciascuna.
    private func loadServerStations() async {
        guard let client = session.client else { serverLoaded = true; return }
        let list = (try? await client.internetRadioStations()) ?? []
        serverStations = list
        serverLoaded = true
        for station in list {
            guard let found = await RadioBrowser.match(streamURL: station.streamURL, name: station.name) else { continue }
            var enriched = station
            enriched.logoURL = found.logoURL
            enriched.country = found.country
            enriched.codec = found.codec
            enriched.bitrate = found.bitrate
            if let index = serverStations.firstIndex(of: station) {
                serverStations[index] = enriched
            }
            presets.refresh(enriched)
            player.refreshStation(enriched)
        }
    }
}

// MARK: - Display del sintonizzatore

struct TunerDisplay: View {
    @Environment(PlayerController.self) private var player
    @Environment(RadioPresets.self) private var presets

    var body: some View {
        let station = player.station
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 7) {
                LED(on: station != nil && player.isPlaying && !player.isBuffering, color: Theme.ledGreen, size: 7)
                Text(status)
                    .font(.doto(11, black: true))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                if let station {
                    Text(station.detail)
                        .font(.doto(11, black: true))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 14) {
                StationLogo(url: station?.logoURL, size: 92, cornerRadius: 16)
                VStack(alignment: .leading, spacing: 6) {
                    Text(station?.name ?? "NESSUNA STAZIONE")
                        .font(.doto(20, black: true))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(subtitle)
                        .font(.doto(13))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(3)
                }
                Spacer(minLength: 0)
            }

            TunerDial(position: dialPosition, color: player.palette.accent)
        }
        .padding(16)
        .recessed(cornerRadius: 22)
    }

    private var status: String {
        guard player.station != nil else { return "SPENTO" }
        if player.isBuffering { return "SINTONIZZO…" }
        return player.isPlaying ? "IN ONDA" : "PAUSA"
    }

    private var subtitle: String {
        guard player.station != nil else { return "Tocca un preset o cerca una radio" }
        return player.streamTitle ?? "In diretta"
    }

    /// Dove sta l'ago: sul preset in onda, altrimenti in un punto fisso per quella stazione.
    private var dialPosition: Double? {
        guard let station = player.station else { return nil }
        if let index = presets.index(of: station) {
            return (Double(index) + 0.5) / Double(RadioPresets.count)
        }
        let hash = station.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return 0.05 + Double(hash % 900) / 1000
    }
}

/// Scala delle frequenze con l'ago che si sposta.
struct TunerDial: View {
    var position: Double?
    var color: Color
    private let labels = ["88", "92", "96", "100", "104", "108"]

    var body: some View {
        VStack(spacing: 6) {
            Canvas { context, size in
                let count = 51
                for i in 0..<count {
                    let x = size.width * CGFloat(i) / CGFloat(count - 1)
                    let tall = i % 10 == 0
                    let mid = i % 5 == 0
                    let h: CGFloat = tall ? size.height : (mid ? size.height * 0.65 : size.height * 0.4)
                    let rect = CGRect(x: x - 0.75, y: size.height - h, width: 1.5, height: h)
                    context.fill(Path(rect), with: .color(Theme.textTertiary.opacity(tall ? 1 : 0.6)))
                }
            }
            .frame(height: 16)
            .overlay {
                GeometryReader { geo in
                    if let position {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(color)
                            .frame(width: 3, height: 26)
                            .shadow(color: color, radius: 5)
                            .position(x: geo.size.width * position, y: geo.size.height / 2)
                    }
                }
            }
            HStack {
                ForEach(labels.indices, id: \.self) { i in
                    Text(labels[i])
                        .font(.doto(9, black: true))
                        .foregroundStyle(Theme.textTertiary)
                    if i < labels.count - 1 { Spacer() }
                }
            }
        }
        .animation(.spring(response: 0.55, dampingFraction: 0.7), value: position)
        .accessibilityHidden(true)
    }
}

// MARK: - Tasto preset

struct PresetKey: View {
    let number: Int
    let station: RadioStation?
    let onAir: Bool
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack {
                    Text("\(number)")
                        .font(.doto(12, black: true))
                        .foregroundStyle(onAir ? accent : Theme.ink)
                    Spacer()
                    LED(on: onAir, color: Theme.ledGreen, size: 6)
                }
                if let station {
                    StationLogo(url: station.logoURL, size: 34, cornerRadius: 8)
                    Text(station.name)
                        .font(.doto(10, black: true))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Text("+")
                        .font(.doto(26, black: true))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(height: 34)
                    Text("VUOTO")
                        .font(.doto(10, black: true))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(9)
        }
        .buttonStyle(HardKeyStyle(kind: .dark, haptic: .click, cornerRadius: 16, latched: onAir))
        .frame(height: 96)
        .accessibilityLabel(station.map { "Preset \(number), \($0.name)" } ?? "Preset \(number), vuoto")
    }
}

// MARK: - Riga stazione

struct StationRow: View {
    let station: RadioStation
    let onAir: Bool
    let accent: Color
    let onPlay: () -> Void
    let onSave: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                HStack(spacing: 12) {
                    StationLogo(url: station.logoURL, size: 44, cornerRadius: 10)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(station.name)
                            .font(.doto(14, black: true))
                            .foregroundStyle(onAir ? accent : Theme.ink)
                            .lineLimit(1)
                        Text(station.detail)
                            .font(.doto(11))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    LED(on: onAir, color: Theme.ledGreen, size: 6)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HardKey(haptic: .click, size: 40, accessibilityLabel: "Salva nei preset", action: onSave) {
                Text("+").font(.doto(20, black: true))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// MARK: - Logo della stazione

struct StationLogo: View {
    let url: URL?
    var size: CGFloat
    var cornerRadius: CGFloat = 10

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                // I loghi sono spesso scuri su fondo trasparente: targhetta chiara dietro.
                Color(hex: 0xF4EEF8)
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.08)
            } else {
                LinearGradient(colors: [Theme.chassisTop, Theme.chassisBottom], startPoint: .top, endPoint: .bottom)
                DeckIconView(icon: .radio, color: Theme.textTertiary)
                    .scaleEffect(max(size / 56, 0.6))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: url) {
            image = nil
            guard let url else { return }
            image = await ArtworkCache.shared.image(key: "radio-" + url.absoluteString, url: url)
        }
        .accessibilityHidden(true)
    }
}
