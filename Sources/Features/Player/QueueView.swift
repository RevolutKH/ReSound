import SwiftUI

/// Coda di riproduzione: tocca per saltare, trascina per riordinare, scorri per togliere.
struct QueueView: View {
    @Environment(PlayerController.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let current = player.currentSong {
                    Section("In riproduzione") {
                        SongRow(song: current)
                            .listRowBackground(Color.white.opacity(0.08))
                    }
                }

                Section {
                    if player.upNext.isEmpty {
                        Text("Nessun brano in coda")
                            .foregroundStyle(Theme.textSecondary)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(Array(player.upNext.enumerated()), id: \.offset) { offset, song in
                        Button {
                            if let index = player.currentIndex {
                                player.jump(to: index + 1 + offset)
                            }
                        } label: {
                            SongRow(song: song)
                        }
                        .listRowBackground(Color.clear)
                    }
                    .onMove { player.moveUpNext(from: $0, to: $1) }
                    .onDelete { player.removeUpNext(at: $0) }
                } header: {
                    HStack {
                        Text("Prossimi")
                        Spacer()
                        if !player.upNext.isEmpty {
                            Button("Svuota") { player.clearUpNext() }
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .textCase(nil)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Coda")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fine") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}
