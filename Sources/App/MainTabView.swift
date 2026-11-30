import SwiftUI

/// Struttura principale con le schede in basso.
struct MainTabView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }

            ComingSoonView(title: "Libreria", icon: "square.stack.fill")
                .tabItem { Label("Libreria", systemImage: "square.stack.fill") }

            ComingSoonView(title: "Cerca", icon: "magnifyingglass")
                .tabItem { Label("Cerca", systemImage: "magnifyingglass") }
        }
    }
}

/// Segnaposto per le schede non ancora pronte.
struct ComingSoonView: View {
    let title: String
    let icon: String

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.textTertiary)
                Text("In arrivo")
                    .font(.headline)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(title)
        }
    }
}
