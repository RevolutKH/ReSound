import SwiftUI

/// Impostazioni: si aprono dal tasto con l'iniziale, in alto a destra nella Home.
struct SettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss

    @AppStorage(AppSettings.Keys.hapticLevel) private var hapticLevel = AppSettings.hapticLevel.rawValue
    @AppStorage(AppSettings.Keys.animations) private var animationsEnabled = true
    @AppStorage(AppSettings.Keys.tilt) private var tiltEnabled = true
    @AppStorage(AppSettings.Keys.prefetch) private var prefetchCount = 3
    @AppStorage(AppSettings.Keys.wifiQuality) private var wifiQuality = StreamQuality.original.rawValue
    @AppStorage(AppSettings.Keys.cellularQuality) private var cellularQuality = StreamQuality.original.rawValue

    @State private var bufferSize: Int64 = 0
    @State private var confirmLogout = false
    @State private var showAddProfile = false
    @State private var switching = false
    @State private var showDiagnostics = false

    /// Le sezioni, nell'ordine in cui compaiono. I tasti in alto portano dritti alla sezione.
    private enum Section: String, CaseIterable {
        case profile = "PROFILO", sound = "SUONO", touch = "TATTO", memory = "MEMORIA", info = "INFO"

        var title: String {
            switch self {
            case .profile: return "PROFILO"
            case .sound: return "SUONO"
            case .touch: return "VIBRAZIONI E SCHERMO"
            case .memory: return "MEMORIA"
            case .info: return "INFO"
            }
        }
    }

    private let crossfadeSteps: [Double] = [0, 3, 6, 9, 12]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    sectionKeys(proxy)

                    section(.profile) { profileContent }
                    section(.sound) { soundContent }
                    section(.touch) { touchContent }
                    section(.memory) { memoryContent }
                    section(.info) { infoContent }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 40)
            }
        }
        .scrollIndicators(.hidden)
        .font(.doto(15))
        .foregroundStyle(Theme.ink)
        .background(Theme.background.ignoresSafeArea())
        .task { bufferSize = await TrackCache.shared.totalSize() }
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

    // MARK: - Sezioni

    @ViewBuilder
    private var profileContent: some View {
        ForEach(session.accounts) { account in
            profileRow(account)
        }
        infoRow("Server", serverName)
        HStack(spacing: 10) {
            wideKey("AGGIUNGI", led: Theme.ledGreen) { showAddProfile = true }
            wideKey("ESCI", led: Theme.ledRed) { confirmLogout = true }
        }
        note("Tocca un profilo per passare a quell'utente, tienilo premuto per toglierlo. Ogni profilo ha la sua musica e la sua coda; radio e podcast sono in comune su questo telefono.")
    }

    @ViewBuilder
    private var soundContent: some View {
        @Bindable var player = player
        presetRow("Qualità in Wi-Fi",
                  options: StreamQuality.allCases.map { ($0.rawValue, $0.label, $0.accessibilityName) },
                  selection: $wifiQuality)
        presetRow("Qualità su rete mobile",
                  options: StreamQuality.allCases.map { ($0.rawValue, $0.label, $0.accessibilityName) },
                  selection: $cellularQuality)
        note("ORIG = il file com'è. 320, 192 e 128 fanno convertire il brano in MP3: meno dati in giro.")
        divider
        presetRow("Crossfade",
                  options: crossfadeSteps.map { ($0, $0 == 0 ? "OFF" : "\(Int($0)) S", $0 == 0 ? "Crossfade spento" : "\(Int($0)) secondi") },
                  selection: $player.crossfadeSeconds)
        note("Il brano dopo entra mentre l'altro sfuma.")
        divider
        EqualizerPanel()
    }

    @ViewBuilder
    private var touchContent: some View {
        presetRow("Vibrazioni",
                  options: HapticLevel.allCases.map { ($0.rawValue, $0.label, "Vibrazioni \($0.label.lowercased())") },
                  selection: Binding(get: { hapticLevel }, set: { value in
                      hapticLevel = value
                      Haptics.demo()
                  }))
        HStack(spacing: 10) {
            note("Forti è il massimo dell'iPhone. Vale per tasti, tacche di barra e volume, gesti.")
            Spacer(minLength: 0)
            HardKey(size: 52, accessibilityLabel: "Prova le vibrazioni", action: { Haptics.demo() }) {
                Text("PROVA").font(.doto(10, black: true))
            }
            .disabled(hapticLevel == HapticLevel.off.rawValue)
        }
        divider
        ledToggle("Sfondo a LED animato", detail: "Le onde di colore del player e della Home", isOn: $animationsEnabled)
        ledToggle("Riflessi al movimento", detail: "La luce scivola su tasti e LED quando inclini il telefono", isOn: $tiltEnabled)
    }

    @ViewBuilder
    private var memoryContent: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Brani scaricati in anticipo")
                note("Per non fermarti in galleria")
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
                Haptics.play(.success)
            }
        }
    }

    @ViewBuilder
    private var infoContent: some View {
        infoRow("Versione", appVersion)
        infoRow("Font", "Doto · licenza OFL")
        infoRow("Codice", "github.com/RevolutKH/ReSound")
        wideKey(showDiagnostics ? "NASCONDI DIAGNOSTICA" : "DIAGNOSTICA", led: showDiagnostics ? Theme.ledGreen : Theme.ledOff) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showDiagnostics.toggle() }
        }
        if showDiagnostics {
            VStack(alignment: .leading, spacing: 12) {
                infoRow("Copertina animata", LockArtworkStatus.shared.supported)
                infoRow("Ultimi passaggi", LockArtworkStatus.shared.text)
            }
            .transition(.opacity)
        }
    }

    // MARK: - Pezzi

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Wordmark(size: 12)
                    .foregroundStyle(Theme.textSecondary)
                Text("IMPOSTAZIONI")
                    .font(.doto(26, black: true))
                    .accessibilityAddTraits(.isHeader)
            }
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

    /// Tasti in alto: portano dritti alla sezione, come il selettore d'ingresso di un amplificatore.
    private func sectionKeys(_ proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 6) {
            ForEach(Section.allCases, id: \.self) { item in
                Button {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) {
                        proxy.scrollTo(item, anchor: .top)
                    }
                } label: {
                    Text(item.rawValue)
                        .font(.doto(10, black: true))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 2)
                }
                .buttonStyle(HardKeyStyle(kind: .dark, haptic: .click, cornerRadius: 12))
                .frame(height: 40)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Vai a \(item.title.lowercased())")
            }
        }
    }

    private func section<Content: View>(_ item: Section, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.title)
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
        .id(item)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.doto(11))
            .foregroundStyle(Theme.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 1)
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
    private func ledToggle(_ label: String, detail: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                note(detail)
            }
            Spacer(minLength: 0)
            HardKey(size: 52, accessibilityLabel: label, action: { isOn.wrappedValue.toggle() }) {
                VStack(spacing: 5) {
                    Text(isOn.wrappedValue ? "ON" : "OFF").font(.doto(11, black: true))
                    LED(on: isOn.wrappedValue)
                }
            }
            .accessibilityValue(isOn.wrappedValue ? "attivo" : "spento")
        }
    }

    /// Scelta fra poche opzioni: tasti come le memorie di una radio, quello scelto resta abbassato col LED.
    private func presetRow<Value: Hashable>(_ label: String, options: [(Value, String, String)],
                                            selection: Binding<Value>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label)
            HStack(spacing: 8) {
                ForEach(options, id: \.0) { option in
                    let (value, title, spoken) = option
                    let selected = selection.wrappedValue == value
                    Button {
                        selection.wrappedValue = value
                    } label: {
                        VStack(spacing: 5) {
                            Text(title).font(.doto(11, black: true)).lineLimit(1).minimumScaleFactor(0.7)
                            LED(on: selected)
                        }
                        .padding(.horizontal, 2)
                    }
                    .buttonStyle(HardKeyStyle(kind: .dark, haptic: .click, cornerRadius: 12, latched: selected))
                    .frame(height: 50)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(spoken)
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

