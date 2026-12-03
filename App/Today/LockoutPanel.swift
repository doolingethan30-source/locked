import SwiftUI

/// Shown while locked: live countdown to auto-unlock, partner-code status and code entry.
struct LockoutPanel: View {
    @Environment(AppModel.self) private var model
    @State private var code = ""
    @State private var verifying = false
    @State private var errorText: String?
    @State private var codeError = false
    @State private var unlocked = 0

    var body: some View {
        if let lockout = model.lockState.lockout {
            Panel(padding: 20, highlight: Theme.redline) {
                VStack(alignment: .leading, spacing: 20) {
                    header(lockout)
                    countdown(lockout)
                    statusLine(lockout)
                    if lockout.codeStatus != .noPartner {
                        codeEntry
                    }
                    actions(lockout)
                }
            }
            .sensoryFeedback(.success, trigger: unlocked)
        }
    }

    private func header(_ l: ActiveLockout) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Limit reached").eyebrow(Theme.redline)
                Text(l.stage == 0 ? "You're locked out." : "Locked again.")
                    .font(LType.title(22)).foregroundStyle(Theme.textPrimary)
            }
            Spacer()
            if l.strict {
                Label("Strict", systemImage: "shield.lefthalf.filled")
                    .font(.system(size: 11, weight: .bold).width(.expanded))
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.redline)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Theme.redline.opacity(0.12), in: Capsule())
            }
        }
    }

    private func countdown(_ l: ActiveLockout) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = l.remaining(at: context.date)
            let progress = l.progress(at: context.date)
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(Theme.stroke, lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Theme.modenaGradient, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: progress)
                    Image(systemName: "lock.fill").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.textPrimary)
                }
                .frame(width: 64, height: 64)

                VStack(alignment: .leading, spacing: 4) {
                    Text(Duration.seconds(remaining).formatted(.time(pattern: .minuteSecond)))
                        .font(LType.numeric(40, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .contentTransition(.numericText(countsDown: true))
                    Text("Auto-unlocks at \(l.autoUnlockAt.formatted(date: .omitted, time: .shortened))")
                        .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private func statusLine(_ l: ActiveLockout) -> some View {
        let partner = model.config.primaryPartnerName ?? "your partner"
        switch l.codeStatus {
        case .sent:
            Label {
                Text("Code sent to \(l.partnersNotified > 1 ? "\(l.partnersNotified) partners" : partner)" +
                     (l.codeSentAt.map { " at \($0.formatted(date: .omitted, time: .shortened))" } ?? "") +
                     ". Ask them for it.")
            } icon: {
                Image(systemName: "envelope.badge.shield.half.filled.fill").foregroundStyle(Theme.success)
            }
            .font(LType.callout).foregroundStyle(Theme.textSecondary)
        case .pending:
            Label("Sending your unlock code to \(partner)…", systemImage: "paperplane.fill")
                .font(LType.callout).foregroundStyle(Theme.textSecondary)
        case .failed:
            Label("Couldn't reach \(partner) yet. Check your connection and resend.", systemImage: "wifi.exclamationmark")
                .font(LType.callout).foregroundStyle(Theme.redline)
        case .noPartner:
            Label("No accountability partner — this lockout can only be waited out.", systemImage: "person.fill.questionmark")
                .font(LType.callout).foregroundStyle(Theme.textSecondary)
        }
    }

    private var codeEntry: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Unlock code").eyebrow()
            CodeEntryField(code: $code, error: codeError) { digits in
                Task { await submit(digits) }
            }
            .disabled(verifying)
            .overlay { if verifying { ProgressView().tint(Theme.textPrimary) } }
            if let errorText {
                Text(errorText).font(LType.footnote).foregroundStyle(Theme.redline)
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private func actions(_ l: ActiveLockout) -> some View {
        if l.codeStatus == .noPartner {
            NavigationLink {
                PartnersView()
            } label: {
                Text("Add a partner for next time")
            }
            .buttonStyle(.locked(.secondary, compact: false))
        } else {
            AsyncButton(style: .locked(.ghost, compact: false)) {
                await model.resendUnlockCode()
            } label: {
                Text(l.codeStatus == .sent ? "Resend code" : "Send code now")
            }
        }
    }

    private func submit(_ digits: String) async {
        guard !verifying else { return }
        verifying = true
        codeError = false
        defer { verifying = false }
        do {
            try await model.submitUnlockCode(digits)
            unlocked += 1
            code = ""
            errorText = nil
            model.show("Unlocked. You have \(model.config.relockAllowanceMinutes) minutes before LOCKED re-engages.", .success)
        } catch {
            withAnimation { errorText = error.localizedDescription }
            codeError = true
            code = ""
        }
    }
}
