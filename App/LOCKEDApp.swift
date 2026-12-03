import SwiftUI

@main
struct LOCKEDApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(Appearance(rawValue: appearance)?.colorScheme)
                .task { await model.start() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await model.onForeground() } }
                }
                .onOpenURL { url in
                    // Email confirmation / password recovery deep links (locked://auth-callback)
                    Task {
                        let session = try? await DB.client.auth.session(from: url)
                        if let session { await model.didAuthenticate(session) }
                    }
                }
        }
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, dark, light
    static let storageKey = "locked.appearance"
    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    var label: String {
        switch self {
        case .system: return "Automatic"
        case .dark: return "Dark"
        case .light: return "Light"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            switch model.phase {
            case .launching: SplashView()
            case .onboarding: OnboardingFlow().transition(.opacity)
            case .auth: AuthView().transition(.opacity)
            case .main: MainTabView().transition(.opacity)
            }
        }
        // Rebuilds the view tree with the new identity's colours and type.
        // All state that matters lives in AppModel / SharedStore, so nothing is lost.
        .id(model.identity)
        .transition(.opacity)
        .tint(Theme.accentInk)
        .animation(Motion.smooth, value: model.phase)
        .animation(Motion.smooth, value: model.identity)
        .overlay {
            if let prompt = model.guardPrompt {
                GuardApprovalOverlay(prompt: prompt).id(prompt.id)
            }
        }
        .animation(Motion.smooth, value: model.guardPrompt?.id)
        .overlay(alignment: .top) { toastOverlay }
    }

    @ViewBuilder
    private var toastOverlay: some View {
        if let toast = model.toast {
            ToastView(toast: toast)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(toast.id)
                .task(id: toast.id) {
                    try? await Task.sleep(for: .seconds(3.2))
                    withAnimation(Motion.smooth) { if model.toast?.id == toast.id { model.toast = nil } }
                }
                .onTapGesture { withAnimation { model.toast = nil } }
        }
    }
}

struct SplashView: View {
    @State private var lit = false

    var body: some View {
        ZStack {
            LockedBackground()
            VStack(spacing: 18) {
                Wordmark(size: 30)
                    .opacity(lit ? 1 : 0.2)
                    .scaleEffect(lit ? 1 : 0.96)
                ProgressView().tint(Theme.textSecondary).opacity(lit ? 1 : 0)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.8)) { lit = true } }
    }
}
