import SwiftUI

/// La cassa dei dischi, vista dall'alto: si sfoglia col dito, come al mercatino.
/// Trascini verso di te e i dischi si ribaltano in avanti uno a uno; tocchi quello che vuoi.
struct CrateView: View {
    let albums: [SlowAlbum]
    let isScanning: Bool
    let onPick: (SlowAlbum) -> Void

    @State private var index = 0
    @State private var dragStart: Int?
    @State private var dragMoved = false
    @State private var searching = false
    @State private var query = ""
    @State private var lifting: String?
    @State private var flipTask: Task<Void, Never>?
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 22)
                .padding(.top, 8)
            if albums.isEmpty {
                emptyState
            } else {
                crate
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(dragGesture)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibilityText)
                    .accessibilityHint("Scorri su o giù con un dito per sfogliare, tocca due volte per prendere il disco")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: step(to: index + 1)
                        case .decrement: step(to: index - 1)
                        @unknown default: break
                        }
                    }
                    .accessibilityAction { pickCurrent() }
                Text("TRASCINA PER SFOGLIARE · TOCCA PER PRENDERE")
                    .font(.doto(10, black: true))
                    .tracking(2)
                    .foregroundStyle(Theme.ink.opacity(0.35))
                    .padding(.bottom, 8)
            }
        }
        .onChange(of: albums) { _, new in
            index = min(index, max(new.count - 1, 0))
        }
    }

    // MARK: - Intestazione: titolo o ricerca, e la lente

    private var header: some View {
        HStack(spacing: 12) {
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
                        Text("La cassa")
                            .font(.doto(20, black: true))
                            .foregroundStyle(Theme.ink)
                        Text(isScanning && albums.isEmpty ? "CERCO GLI ALBUM LOSSLESS…" : "\(albums.count) DISCHI · SOLO LOSSLESS")
                            .font(.doto(10, black: true))
                            .tracking(1.5)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .frame(height: 56)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HardKey(accessibilityLabel: searching ? "Chiudi la ricerca" : "Cerca nella cassa", action: toggleSearch) {
                Image(systemName: searching ? "xmark" : "magnifyingglass")
                    .font(.system(size: 18, weight: .bold))
            }
        }
        .onChange(of: query) { _, text in searchAndFlip(text) }
    }

    private func toggleSearch() {
        searching.toggle()
        query = ""
        fieldFocused = searching
    }

    // MARK: - La cassa

    private var crate: some View {
        let lo = max(index - 4, 0)
        let hi = min(index + 9, albums.count - 1)
        return ZStack {
            // Fondo e pareti della cassa.
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x2A2530), Color(hex: 0x15121A)], startPoint: .top, endPoint: .bottom))
                .frame(width: 320, height: 330)
                .offset(y: -40)
                .shadow(color: .black.opacity(0.7), radius: 20, y: 10)

            ForEach(Array((lo...max(lo, hi)).reversed()), id: \.self) { k in
                record(k)
            }

            // Fronte della cassa, con la striscia LED a puntini e la lettera.
            VStack(spacing: 14) {
                Capsule()
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.1, 7]))
                    .frame(height: 3)
                    .shadow(color: Theme.accent.opacity(0.8), radius: 3)
                    .padding(.horizontal, 22)
                Text(albums.indices.contains(index) ? albums[index].letter : "")
                    .font(.doto(14, black: true))
                    .tracking(4)
                    .foregroundStyle(Theme.ink.opacity(0.6))
            }
            .frame(width: 340, height: 96)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x2D2935), Color(hex: 0x17141B)], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.7), radius: 16, y: 12)
            )
            .offset(y: 150)
            .zIndex(1000)
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: index)
        .animation(.easeInOut(duration: 1.4), value: lifting)
    }

    @ViewBuilder
    private func record(_ k: Int) -> some View {
        let album = albums[k]
        let d = k - index
        let isLifting = lifting == album.id
        let angle: Double = d < 0 ? -58 : 34
        let y: CGFloat = isLifting ? -560 : (d < 0 ? 70 + CGFloat(-d) * 9 : -CGFloat(d) * 11)
        let scale: CGFloat = d > 0 ? 1 - CGFloat(d) * 0.012 : 1
        let dim: Double = d < 0 ? -0.35 : -0.035 * Double(max(d, 0))

        ArtworkImage(coverArt: album.coverArt, size: 500, cornerRadius: 4)
            .frame(width: 240, height: 240)
            .overlay(alignment: .bottomLeading) {
                if d == 0 {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(album.name)
                            .font(.doto(14, black: true))
                            .lineLimit(1)
                        Text("\(album.artist) · \(album.quality)")
                            .font(.doto(10))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black, radius: 3)
                    .padding(10)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.14), lineWidth: 1))
            .brightness(dim)
            .rotation3DEffect(.degrees(isLifting ? 0 : angle), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.45)
            .scaleEffect(scale)
            .offset(y: y)
            .opacity(isLifting ? 0 : 1)
            .zIndex(Double(d < 0 ? 500 - d : 400 - d))
    }

    // MARK: - Gesti

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil {
                    dragStart = index
                    dragMoved = false
                }
                if abs(value.translation.height) > 8 { dragMoved = true }
                let steps = Int((value.translation.height / 26).rounded())
                step(to: (dragStart ?? index) + steps)
            }
            .onEnded { _ in
                if !dragMoved { pickCurrent() }
                dragStart = nil
            }
    }

    private func step(to target: Int) {
        guard !albums.isEmpty, lifting == nil else { return }
        let clamped = min(max(target, 0), albums.count - 1)
        guard clamped != index else { return }
        let oldLetter = albums[index].letter
        index = clamped
        Haptics.play(albums[index].letter != oldLetter ? .detent : .tick)
    }

    private func pickCurrent() {
        guard albums.indices.contains(index), lifting == nil else { return }
        let album = albums[index]
        Haptics.play(.medium)
        fieldFocused = false
        lifting = album.id
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            onPick(album)
            try? await Task.sleep(for: .seconds(1.8))
            lifting = nil
        }
    }

    /// Scrivi l'artista: la cassa sfoglia da sola fino a lui.
    private func searchAndFlip(_ text: String) {
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard q.count >= 2,
              let target = albums.firstIndex(where: { ($0.artist + " " + $0.name).lowercased().contains(q) }) else { return }
        flipTask?.cancel()
        flipTask = Task { @MainActor in
            while index != target, !Task.isCancelled {
                step(to: index + (target > index ? 1 : -1))
                try? await Task.sleep(for: .seconds(0.06))
            }
        }
    }

    private var accessibilityText: String {
        guard albums.indices.contains(index) else { return "Cassa vuota" }
        let a = albums[index]
        return "Cassa dei dischi. \(a.name) di \(a.artist), \(index + 1) di \(albums.count)"
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            if isScanning {
                ProgressView().tint(.white)
                Text("Cerco nel tuo server gli album lossless…")
            } else {
                Text("Nessun album lossless")
                    .font(.doto(18, black: true))
                Text("Nella cassa entrano solo gli album senza perdita: FLAC, ALAC, WAV o AIFF.")
                    .multilineTextAlignment(.center)
            }
            Spacer()
        }
        .font(.doto(13))
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, 30)
    }
}
