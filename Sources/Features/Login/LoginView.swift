import SwiftUI

struct LoginView: View {
    @Environment(AppSession.self) private var session
    /// Se c'è, la schermata serve ad aggiungere un profilo: alla fine si chiude.
    var onAdded: (() -> Void)? = nil

    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @FocusState private var focused: Field?

    private enum Field { case address, username, password }

    private var canSubmit: Bool {
        !address.isEmpty && !username.isEmpty && !password.isEmpty && !isLoading
    }

    var body: some View {
        ZStack {
            Theme.backgroundGradient.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 28) {
                    VStack(spacing: 12) {
                        LogoMark(size: 56)
                        Text("Re:Sound")
                            .font(.doto(38, black: true))
                            .foregroundStyle(.white)
                        Text(onAdded == nil ? "Collegati al tuo server Navidrome" : "Aggiungi un profilo")
                            .font(.doto(15))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.top, 60)

                    VStack(spacing: 14) {
                        LoginField(icon: "server.rack",
                                   placeholder: "http://indirizzo:4533",
                                   text: $address)
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .submitLabel(.next)
                            .focused($focused, equals: .address)
                            .onSubmit { focused = .username }

                        LoginField(icon: "person.fill",
                                   placeholder: "Utente",
                                   text: $username)
                            .textContentType(.username)
                            .submitLabel(.next)
                            .focused($focused, equals: .username)
                            .onSubmit { focused = .password }

                        LoginField(icon: "lock.fill",
                                   placeholder: "Password",
                                   text: $password,
                                   isSecure: true)
                            .textContentType(.password)
                            .submitLabel(.go)
                            .focused($focused, equals: .password)
                            .onSubmit { submit() }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    if let errorMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(errorMessage)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.doto(13))
                        .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.6))
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.red.opacity(0.12)))
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    Button(action: submit) {
                        ZStack {
                            if isLoading {
                                ProgressView().tint(.white)
                            } else {
                                Text("Connetti")
                                    .font(.doto(17, black: true))
                            }
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Theme.accentGradient))
                        .opacity(canSubmit || isLoading ? 1 : 0.45)
                    }
                    .disabled(!canSubmit)

                    Text("Puoi usare sia l'indirizzo di casa sia quello MyFRITZ. Se non scrivi http:// lo aggiungo io.")
                        .font(.doto(12))
                        .foregroundStyle(Theme.textTertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(.spring(duration: 0.35), value: errorMessage)
        .onAppear {
            if address.isEmpty { address = session.lastURL }
            if username.isEmpty, onAdded == nil { username = session.lastUser }
        }
    }

    private func submit() {
        guard canSubmit else { return }
        focused = nil
        isLoading = true
        errorMessage = nil
        Task {
            do {
                try await session.login(address: address, username: username, password: password)
                onAdded?()
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}

/// Campo di testo con icona, stile scuro arrotondato.
struct LoginField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var isSecure = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 22)

            Group {
                if isSecure {
                    SecureField("", text: $text,
                                prompt: Text(placeholder).foregroundStyle(Theme.textTertiary))
                } else {
                    TextField("", text: $text,
                              prompt: Text(placeholder).foregroundStyle(Theme.textTertiary))
                }
            }
            .foregroundStyle(.white)
            .tint(Theme.accent)
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }
}
