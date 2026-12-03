import SwiftUI

/// Full-screen prompt for a loosening change waiting on the partner's approval code.
/// Shown as a root overlay (not a sheet) so it appears even if the change was made
/// from inside another sheet.
struct GuardApprovalOverlay: View {
    @Environment(AppModel.self) private var model
    let prompt: GuardPrompt
    @State private var code = ""
    @State private var error: String?
    @State private var working = false

    private var partner: String { model.config.primaryPartnerName ?? "your partner" }

    var body: some View {
        ZStack {
            LockedBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Image(systemName: "person.2.badge.key.fill")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(Theme.accentIcon)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Approval needed").eyebrow(Theme.accentInk)
                        Text("Ask \(partner) for the code")
                            .font(LType.display(26)).foregroundStyle(Theme.textPrimary)
                        Text("\(partner) just got an email with a one-time code. Nothing changes unless they share it with you.")
                            .font(LType.callout).foregroundStyle(Theme.textSecondary)
                    }
                    Panel {
                        Text("You're asking to").eyebrow()
                        ForEach(prompt.lines, id: \.self) { line in
                            Label(line, systemImage: "arrow.down.right.circle.fill")
                                .font(LType.callout).foregroundStyle(Theme.textPrimary)
                        }
                    }
                    CodeEntryField(code: $code, error: error != nil) { digits in
                        Task { await submit(digits) }
                    }
                    if let error {
                        Text(error).font(LType.footnote).foregroundStyle(Theme.redline)
                    }
                    if working { ProgressView().tint(Theme.textSecondary).frame(maxWidth: .infinity) }
                    Button("Keep my current settings") {
                        Task { await model.cancelGuard() }
                    }
                    .buttonStyle(.lockedGhost)
                    .frame(maxWidth: .infinity)
                }
                .padding(24)
            }
        }
        .transition(.opacity)
    }

    private func submit(_ digits: String) async {
        guard !working else { return }
        working = true
        defer { working = false }
        do {
            try await model.submitGuardCode(digits)
        } catch {
            self.error = error.localizedDescription
            code = ""
        }
    }
}
