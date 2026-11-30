import SwiftUI

/// Provvisoria: conferma che il collegamento funziona.
/// Al prossimo passo diventa la vera Home con gli album.
struct HomeView: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        ZStack {
            Theme.backgroundGradient.ignoresSafeArea()

            VStack(spacing: 20) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(Theme.accent)
                    .symbolEffect(.bounce, value: session.serverInfo?.serverVersion)

                Text("Collegato!")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                VStack(spacing: 10) {
                    infoRow("Server", serverName)
                    infoRow("Utente", session.client?.credentials.username ?? "-")
                    infoRow("Indirizzo", session.client?.credentials.url.absoluteString ?? "-")
                    infoRow("OpenSubsonic", session.serverInfo?.openSubsonic == true ? "sì" : "no")
                }
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))

                Button("Esci") {
                    session.logout()
                }
                .font(.headline)
                .foregroundStyle(Theme.accent)
                .padding(.top, 8)
            }
            .padding(24)
        }
    }

    private var serverName: String {
        guard let info = session.serverInfo else { return "non raggiungibile" }
        let name = (info.type ?? "subsonic").capitalized
        if let version = info.serverVersion { return "\(name) \(version)" }
        return name
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 16)
            Text(value)
                .foregroundStyle(.white)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .truncationMode(.middle)
        }
        .font(.subheadline)
    }
}
