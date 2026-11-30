import SwiftUI

/// Impostazioni: si aprono dal tasto con l'iniziale, in alto a destra nella Home.
struct SettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss

    @AppStorage(AppSettings.Keys.haptics) private var hapticsEnabled = true
    @AppStorage(AppSettings.Keys.animations) private var animationsEnabled = true
    @AppStorage(AppSettings.Keys.prefetch) private var prefetchCount = 3
    @AppStorage(AppSettings.Keys.wifiQuality) private var wifiQuality = StreamQuality.original.rawValue
    @AppStorage(AppSettings.Keys.cellularQuality) private var cellularQuality = StreamQuality.original.rawValue

    @State private var bufferSize: Int64 = 0
    @State private var offsetMs = 0
    @State private var outputName = ""
    @State private var confirmLogout = false
    @State private var showAddProfile = false
    @State private var switching = false

    var body: some View {
        @Bindable var player = player

        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header

                section("PROFILI") {
                    ForEach(session.accounts) { account in
                        profileRow(account)
                    }
                    infoRow("Server", serverName)
                    wideKey("AGGIUNGI PROFILO", led: Theme.ledGreen) { showAddProfile = true }
                    wideKey("ESCI DA QUESTO PROFILO", led: Color(hex: 0xFF5C5C)) { confirmLogout = true }
                    Text("Ogni profilo ha la sua musica e la sua coda su Navidrome. Radio e podcast sono in comune su questo telefono.")
                        .font(.doto(11))
                        .foregroundStyle(Theme.textTertiary)
                }

                section("RIPRODUZIONE") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Crossfade")
                            Spacer()
                            Text(player.crossfadeSeconds == 0 ? "OFF" : "\(Int(player.crossfadeSeconds)) S")
                                .font(.doto(18, black: true))
                                .foregroundStyle(Theme.accent)
                        }
                        TickScrubBar(fraction: player.crossfadeSeconds / 12, accent: Theme.accent, isDragging: false) { value in
                            player.crossfadeSeconds = (value * 12).rounded()
                        } onEnded: { value in
                            player.crossfadeSeconds = (value * 12).rounded()
                        }
                        Text("0 = spento. Il brano dopo entra mentre l'altro sfuma.")
                            .font(.doto(12))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    qualityRow("Qualità in Wi-Fi", selection: $wifiQuality)
                    qualityRow("Qualità su rete mobile", selection: $cellularQuality)
                }

                section("SINCRONIA BATTITO") {
                    infoRow("Uscita audio", outputName.uppercased())
                    HStack(spacing: 12) {
                        BeatLamp()
                        Spacer()
                        HardKey(size: 44, accessibilityLabel: "Luci prima", action: { changeOffset(-20) }) {
                            Text("−").font(.doto(20, black: true))
                        }
                        Text(offsetMs == 0 ? "0 MS" : String(format: "%+d MS", offsetMs))
                            .font(.doto(18, black: true))
                            .foregroundStyle(Theme.accent)
                            .frame(minWidth: 84)
                        HardKey(size: 44, accessibilityLabel: "Luci dopo", action: { changeOffset(20) }) {
                            Text("+").font(.doto(20, black: true))
                        }
                    }
                    Text("Con un brano in play guarda la luce: se si accende dopo il colpo premi +, se si accende prima premi −. Ogni uscita (altoparlante, cuffie, auto) ricorda la sua regolazione.")
                        .font(.doto(12))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    if offsetMs != 0 {
                        wideKey("AZZERA", led: Theme.accent) { changeOffset(-offsetMs) }
                    }
                }

                section("BUFFER") {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Brani scaricati in anticipo")
                            Text("Per non fermarti in galleria")
                                .font(.doto(12))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        Spacer()
                        HardKey(size: 44, accessibilityLabel: "Meno brani in anticipo", action: {
                            prefetchCount = max(prefetchCount - 1, 0)
                        }) { Text("−").font(.doto(20, black: true)) }
                        Text("\(prefetchCount)")
                            .font(.doto(24, black: true))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 30)
                            .accessibilityLabel("\(prefetchCount) brani")
                        HardKey(size: 44, accessibilityLabel: "Più brani in anticipo", action: {
                            prefetchCount = min(prefetchCount + 1, 5)
                        }) { Text("+").font(.doto(20, black: true)) }
                    }
                    infoRow("Spazio usato", ByteCountFormatter.string(fromByteCount: bufferSize, countStyle: .file).uppercased())
                    wideKey("SVUOTA BUFFER", led: Theme.accent) {
                        Task {
                            await TrackCache.shared.clear()
                            bufferSize = await TrackCache.shared.totalSize()
                        }
                    }
                }

                section("INTERFACCIA") {
                    ledToggle("Vibrazioni dei tasti", isOn: $hapticsEnabled)
                    ledToggle("Animazioni a tempo", isOn: $animationsEnabled)
                }

                section("IN ARRIVO") {
                    Text("Profili, equalizzatore, timer di spegnimento, testi.")
                        .foregroundStyle(Theme.textTertiary)
                }

                section("INFO") {
                    infoRow("Versione", appVersion)
                    infoRow("Font", "Doto · licenza OFL")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .font(.doto(15))
        .foregroundStyle(Theme.ink)
        .background(Theme.background.ignoresSafeArea())
        .task { bufferSize = await TrackCache.shared.totalSize() }
        .onAppear {
            offsetMs = player.beatOffsetMilliseconds
            outputName = player.audioOutputName
        }
        .sheet(isPresented: $showAddProfile) {
            LoginView(onAdded: { showAddProfile = false })
        }
        .confirmationDialog("Vuoi uscire da questo profilo?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Esci", role: .destructive) {
                dismiss()
                session.logout()
            }
            Button("Annulla", role: .cancel) {}
        }
    }

    // MARK: - Pezzi

    private var header: some View {
        HStack {
            Text("IMPOSTAZIONI")
                .font(.doto(26, black: true))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HardKey(accessibilityLabel: "Chiudi impostazioni", action: { dismiss() }) {
                GlyphView(glyph: .close, size: 18)
            }
        }
    }

    /// Riga di un profilo: tocca per passare a quell'utente. LED verde = in uso.
    private func profileRow(_ account: AppSession.Account) -> some View {
        let isCurrent = account.id == session.currentAccountId
        return Button {
            guard !isCurrent, !switching else { return }
            switching = true
            Task {
                await session.switchTo(account)
                switching = false
                Haptics.play(.medium)
            }
        } label: {
            HStack(spacing: 12) {
                LED(on: isCurrent, color: Theme.ledGreen, size: 7)
                Text(String(account.username.prefix(1)).uppercased())
                    .font(.doto(18, black: true))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(isCurrent ? Theme.accent.opacity(0.25) : Theme.surface))
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.username)
                        .font(.doto(15, black: true))
                        .foregroundStyle(isCurrent ? Theme.accent : Theme.ink)
                    Text(account.url.host ?? account.url.absoluteString)
                        .font(.doto(11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer()
                if isCurrent {
                    Text("IN USO").font(.doto(10, black: true)).foregroundStyle(Theme.textTertiary)
                } else if switching {
                    ProgressView().controlSize(.small).tint(Theme.ink)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if !isCurrent {
                Button(role: .destructive) { session.remove(account) } label: {
                    Label("Togli questo profilo", systemImage: "person.crop.circle.badge.minus")
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.doto(13, black: true))
                .tracking(2)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 16) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .recessed(cornerRadius: 20)
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 16)
            Text(value)
                .font(.doto(15, black: true))
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }

    /// Interruttore "hardware": tasto con LED acceso/spento.
    private func ledToggle(_ label: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(label)
            Spacer()
            HardKey(size: 52, accessibilityLabel: label, action: { isOn.wrappedValue.toggle() }) {
                VStack(spacing: 5) {
                    Text(isOn.wrappedValue ? "ON" : "OFF").font(.doto(11, black: true))
                    LED(on: isOn.wrappedValue)
                }
            }
            .accessibilityValue(isOn.wrappedValue ? "attivo" : "spento")
        }
    }

    /// Scelta della qualità: quattro tasti come le memorie di una radio, quello scelto resta abbassato.
    private func qualityRow(_ label: String, selection: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label)
            HStack(spacing: 8) {
                ForEach(StreamQuality.allCases) { quality in
                    let selected = selection.wrappedValue == quality.rawValue
                    Button {
                        selection.wrappedValue = quality.rawValue
                    } label: {
                        VStack(spacing: 5) {
                            Text(quality.label).font(.doto(12, black: true))
                            LED(on: selected)
                        }
                    }
                    .buttonStyle(HardKeyStyle(kind: .dark, haptic: .click, cornerRadius: 12, latched: selected))
                    .frame(height: 50)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(quality.accessibilityName)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private func wideKey(_ title: String, led: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                LED(on: true, color: led)
                Text(title).font(.doto(14, black: true))
            }
        }
        .buttonStyle(HardKeyStyle(kind: .dark, haptic: .click, cornerRadius: 14))
        .frame(height: 50)
        .frame(maxWidth: .infinity)
    }

    private func changeOffset(_ delta: Int) {
        offsetMs = min(max(offsetMs + delta, -600), 600)
        player.setBeatOffset(milliseconds: offsetMs)
    }

    private var serverName: String {
        guard let info = session.serverInfo else { return "non raggiungibile" }
        let name = (info.type ?? "subsonic").capitalized
        if let version = info.serverVersion { return "\(name) \(version)" }
        return name
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

/// Luce grande che lampeggia sul battito: serve per regolare la sincronia a occhio.
struct BeatLamp: View {
    @Environment(PlayerController.self) private var player

    var body: some View {
        TimelineView(.animation(paused: !player.isPlaying)) { _ in
            let beat = player.isPlaying ? player.currentPulse() : 0
            Circle()
                .fill(player.palette.accent)
                .frame(width: 34, height: 34)
                .opacity(0.2 + 0.8 * beat)
                .shadow(color: player.palette.accent, radius: 4 + 14 * beat)
        }
        .accessibilityHidden(true)
    }
}
