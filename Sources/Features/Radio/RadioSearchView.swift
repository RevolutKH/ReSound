import SwiftUI

/// Ricerca nel catalogo Radio Browser.
/// slot = nil: tocchi una radio e la ascolti. slot = n: la radio scelta va nel preset n.
struct RadioSearchView: View {
    let slot: Int?

    @Environment(PlayerController.self) private var player
    @Environment(RadioPresets.self) private var presets
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [RadioStation] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var stationToSave: RadioStation?

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(trimmed.isEmpty ? "LE PIÙ ASCOLTATE IN ITALIA" : "RISULTATI")
                        .font(.doto(13, black: true))
                        .foregroundStyle(Theme.textSecondary)

                    if let errorMessage {
                        ErrorBanner(message: errorMessage) { Task { await load() } }
                    } else if isLoading && results.isEmpty {
                        ProgressView().tint(.white).frame(maxWidth: .infinity).padding(30)
                    } else if results.isEmpty {
                        Text("Nessuna radio trovata.")
                            .font(.doto(13))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.vertical, 20)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(results) { station in
                                StationRow(station: station,
                                           onAir: player.station?.id == station.id,
                                           accent: player.palette.accent,
                                           onPlay: { choose(station) },
                                           onSave: { save(station) })
                            }
                        }
                        .padding(.vertical, 4)
                        .recessed(cornerRadius: 18)
                    }

                    Text("Catalogo libero di radio-browser.info")
                        .font(.doto(10))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(slot.map { "Preset \($0 + 1)" } ?? "Cerca radio")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Nome della radio")
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("CHIUDI") { dismiss() }
                        .font(.doto(13, black: true))
                }
            }
            .task(id: trimmed) {
                // Piccola attesa mentre scrivi, così non parte una ricerca per ogni lettera.
                if !trimmed.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
                guard !Task.isCancelled else { return }
                await load()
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
        .presentationBackground(Theme.background)
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let list = trimmed.isEmpty ? try await RadioBrowser.top() : try await RadioBrowser.search(trimmed)
            guard !Task.isCancelled else { return }
            results = list
        } catch {
            if !Task.isCancelled {
                errorMessage = "Il catalogo delle radio non risponde. Controlla la connessione."
            }
        }
        isLoading = false
    }

    /// Tocco su una radio: se stai riempiendo un preset la salva lì; poi la accende.
    private func choose(_ station: RadioStation) {
        if let slot {
            presets.set(station, at: slot)
            dismiss()
        }
        player.playRadio(station, presets: presets.filled)
    }

    private func save(_ station: RadioStation) {
        if let slot {
            presets.set(station, at: slot)
            dismiss()
        } else {
            stationToSave = station
        }
    }
}
