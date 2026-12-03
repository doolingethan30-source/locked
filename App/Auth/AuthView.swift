import SwiftUI
import AuthenticationServices
import CryptoKit
import Supabase

struct AuthView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    enum Mode { case signUp, signIn }

    @State private var mode: Mode = .signUp
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var error: String?
    @State private var awaitingConfirmation = false
    @State private var nonce = ""

    var body: some View {
        ZStack {
            LockedBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    HStack(spacing: 18) {
                        Button {
                            model.leaveAuth()
                        } label: {
                            Image(systemName: "arrow.left")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Theme.accentIcon)
                                .frame(width: 32, height: 44, alignment: .leading)
                        }
                        .accessibilityLabel(model.draft.completed ? "Back to setup" : "Back")
                        if model.draft.completed {
                            SegmentedProgress(current: 8, total: 9)
                        } else {
                            Spacer()
                        }
                    }

                    if awaitingConfirmation {
                        confirmation
                    } else {
                        form
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            mode = model.prefersSignIn ? .signIn : .signUp
            if name.isEmpty { name = model.draft.displayName }
        }
        .animation(Motion.smooth, value: mode)
        .animation(Motion.smooth, value: awaitingConfirmation)
    }

    // MARK: Form

    private var form: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text(mode == .signUp ? "Create your account" : "Welcome back")
                    .font(LType.display(28)).foregroundStyle(Theme.textPrimary)
                Text(mode == .signUp ? "Save your setup and start using LOCKED." : "Sign in to restore your limits, partners and history.")
                    .font(.system(size: 15)).foregroundStyle(Theme.textSecondary)
            }

            VStack(spacing: 12) {
                if mode == .signUp {
                    IconField(icon: "person", placeholder: "Full name", text: $name, contentType: .name, capitalization: .words)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                IconField(icon: "envelope", placeholder: "Email", text: $email,
                          contentType: .emailAddress, keyboard: .emailAddress, capitalization: .never)
                IconField(icon: "lock", placeholder: "Password", text: $password,
                          contentType: mode == .signUp ? .newPassword : .password, secure: true, capitalization: .never)
            }

            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(LType.footnote).foregroundStyle(Theme.redline)
            }

            AsyncButton(action: submit) {
                Text(mode == .signUp ? "Create Account" : "Sign In")
            }
            .disabled(!formValid)

            HStack(spacing: 4) {
                Text(mode == .signUp ? "Already have an account?" : "New to LOCKED?")
                    .foregroundStyle(Theme.textSecondary)
                Button(mode == .signUp ? "Sign In" : "Create one") {
                    withAnimation(Motion.smooth) { mode = mode == .signUp ? .signIn : .signUp }
                    error = nil
                }
                .fontWeight(.semibold)
                .foregroundStyle(Theme.accentInk)
            }
            .font(.system(size: 14))
            .frame(maxWidth: .infinity)

            if mode == .signIn {
                Button("Forgot password?") { Task { await resetPassword() } }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
            }

            HStack {
                Rectangle().fill(Theme.stroke).frame(height: 1)
                Text("or").font(LType.footnote).foregroundStyle(Theme.textTertiary)
                Rectangle().fill(Theme.stroke).frame(height: 1)
            }

            SignInWithAppleButton(mode == .signUp ? .signUp : .signIn) { request in
                nonce = Self.randomNonce()
                request.requestedScopes = [.fullName, .email]
                request.nonce = Self.sha256(nonce)
            } onCompletion: { result in
                Task { await handleApple(result) }
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

            Text(LocalizedStringKey(legalMarkdown))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .tint(Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
    }

    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: "envelope.badge")
                .font(.system(size: 44))
                .foregroundStyle(Theme.accentIcon)
            Text("Confirm your email").font(LType.display(28)).foregroundStyle(Theme.textPrimary)
            Text("We sent a confirmation link to \(email). Tap it, then come back and sign in.")
                .font(LType.body).foregroundStyle(Theme.textSecondary)
            AsyncButton(action: {
                mode = .signIn
                await submit()
            }) { Text("I've confirmed — sign in") }
            AsyncButton(style: .lockedGhost, action: {
                try? await DB.client.auth.resend(email: email, type: .signup)
                model.show("Confirmation email re-sent.", .success)
            }) { Text("Resend email") }
        }
    }

    private var legalMarkdown: String {
        "By continuing you agree to the [Terms](\(AppConfig.termsURL.absoluteString)) and [Privacy Policy](\(AppConfig.privacyURL.absoluteString))."
    }

    private var formValid: Bool {
        email.isValidEmail && password.count >= (mode == .signUp ? 8 : 1) &&
        (mode == .signIn || !name.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    // MARK: Actions

    private func submit() async {
        error = nil
        do {
            switch mode {
            case .signUp:
                let trimmed = name.trimmingCharacters(in: .whitespaces)
                model.draft.displayName = trimmed
                let response = try await DB.client.auth.signUp(
                    email: email.trimmingCharacters(in: .whitespaces).lowercased(),
                    password: password,
                    data: ["display_name": .string(trimmed)]
                )
                if let session = response.session {
                    await model.didAuthenticate(session)
                } else {
                    awaitingConfirmation = true
                }
            case .signIn:
                let session = try await DB.client.auth.signIn(
                    email: email.trimmingCharacters(in: .whitespaces).lowercased(), password: password)
                awaitingConfirmation = false
                await model.didAuthenticate(session)
            }
        } catch {
            self.error = friendly(error)
        }
    }

    private func resetPassword() async {
        guard email.isValidEmail else { error = "Enter your email first."; return }
        do {
            try await DB.client.auth.resetPasswordForEmail(email)
            model.show("Password reset email sent.", .success)
        } catch {
            self.error = friendly(error)
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case let .success(auth):
            guard let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                error = "Apple sign-in failed. Please try again."
                return
            }
            if let given = credential.fullName?.givenName, !given.isEmpty {
                model.draft.displayName = given
            }
            do {
                let session = try await DB.client.auth.signInWithIdToken(
                    credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce))
                await model.didAuthenticate(session)
                if let codeData = credential.authorizationCode, let code = String(data: codeData, encoding: .utf8) {
                    model.registerAppleAuthorizationCode(code)
                }
            } catch {
                self.error = friendly(error)
            }
        case let .failure(err):
            if (err as? ASAuthorizationError)?.code != .canceled { error = err.localizedDescription }
        }
    }

    private func friendly(_ error: Error) -> String {
        let text = error.localizedDescription
        if text.localizedCaseInsensitiveContains("invalid login") { return "Incorrect email or password." }
        if text.localizedCaseInsensitiveContains("already registered") { return "An account with this email already exists. Sign in instead." }
        if text.localizedCaseInsensitiveContains("email not confirmed") { return "Please confirm your email first." }
        return text
    }

    // MARK: Nonce

    static func randomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        return String(bytes.map { charset[Int($0) % charset.count] })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
