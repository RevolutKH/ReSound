import SwiftUI

/// Testo del brano: la riga in corso si accende e resta al centro; tocca una riga per andare lì.
struct LyricsView: View {
    let song: Song

    @Environment(AppSession.self) private var session
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss

    @State private var lyrics: Lyrics?
    @State private var loading = true

    var body: some View {
        ZStack {
            LinearGradient(colors: [player.palette.accent.opacity(0.35), Theme.background, Theme.background],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 10)

                if loading {
                    Spacer()
                    ProgressView().tint(.white)
                    Spacer()
                } else if let lyrics {
                    if lyrics.synced {
                        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                            SyncedLines(lyrics: lyrics,
                                        current: lyrics.index(at: player.playbackTime()),
                                        accent: player.palette.accent) { time in
                                player.seek(to: time)
                                if !player.isPlaying { player.resume() }
                            }
                        }
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(lyrics.lines) { line in
                                    Text(line.text.isEmpty ? " " : line.text)
                                        .font(.doto(20, black: true))
                                        .foregroundStyle(Theme.ink.opacity(0.85))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(24)
                        }
                    }
                } else {
                    Spacer()
                    VStack(spacing: 12) {
                        LED(on: false, size: 10)
                        Text("NESSUN TESTO")
                            .font(.doto(18, black: true))
                        Text(song.isPodcast ? "I podcast non hanno testi." : "Questo brano non ha un testo né nei file né su LRCLIB.")
                            .font(.doto(13))
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(30)
                    Spacer()
                }
            }
        }
        .task(id: song.id) {
            loading = true
            lyrics = await LyricsProvider.shared.lyrics(for: song, client: session.client)
            loading = false
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ArtworkImage(song: song, size: 120, cornerRadius: 8)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.doto(15, black: true))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(song.artist ?? "")
                        .lineLimit(1)
                    if let lyrics {
                        Text("· \(lyrics.source)\(lyrics.synced ? "" : " · NON SINCRONIZZATO")")
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }
                .font(.doto(11))
                .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            HardKey(size: 44, accessibilityLabel: "Chiudi", action: { dismiss() }) {
                GlyphView(glyph: .close, size: 16)
            }
        }
    }
}

/// Righe sincronizzate: quella attuale accesa e al centro, le passate spente, le prossime soffuse.
private struct SyncedLines: View {
    let lyrics: Lyrics
    let current: Int?
    let accent: Color
    let onTap: (Double) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear.frame(height: 160)
                    ForEach(lyrics.lines) { line in
                        let isCurrent = line.id == current
                        let isPast = (current ?? -1) > line.id
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.doto(isCurrent ? 26 : 22, black: true))
                            .foregroundStyle(isCurrent ? Theme.ink : (isPast ? Theme.textTertiary : Theme.textSecondary))
                            .shadow(color: isCurrent ? accent.opacity(0.9) : .clear, radius: 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if let time = line.time { onTap(time) }
                            }
                            .id(line.id)
                            .animation(.easeOut(duration: 0.25), value: isCurrent)
                    }
                    Color.clear.frame(height: 260)
                }
                .padding(.horizontal, 24)
            }
            .scrollIndicators(.hidden)
            .onChange(of: current) { _, index in
                guard let index else { return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
                    proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.38))
                }
            }
            .onAppear {
                if let current { proxy.scrollTo(current, anchor: UnitPoint(x: 0.5, y: 0.38)) }
            }
        }
    }
}
