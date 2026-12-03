import SwiftUI
import UIKit

// MARK: - PIN gate

struct ProtectionPinGate: View {
    @Environment(AppModel.self) private var model
    @State private var pin = ""
    @State private var error: String?
    @State private var codeError = false
    @State private var verifying = false
    @State private var forgot: PendingApproval?

    private var p: ProtectionModel { model.protection }

    var body: some View {
        VStack(spacing: 22) {
            ShieldEmblem(active: true, size: 96).padding(.top, 30)
            VStack(spacing: 8) {
                Text("Protected settings").font(LType.title(22)).foregroundStyle(Theme.textPrimary)
                Text(p.pinHeldByPartner ? "Ask \(p.partnerName) for your protection PIN." : "Enter your 6-digit protection PIN.")
                    .font(LType.callout).foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            CodeEntryField(code: $pin, error: codeError) { digits in Task { await verify(digits) } }
                .disabled(verifying)
                .overlay { if verifying { ProgressView().tint(Theme.textPrimary) } }
            if let error { Text(error).font(LType.footnote).foregroundStyle(Theme.redline) }
            Button("Forgot PIN?") { forgot = PendingApproval(change: ProtectionChange(pinReset: true)) }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accentInk)
            Text("Wrong attempts are logged, and 5 in a row lock settings for 15 minutes and alert your partner.")
                .font(LType.footnote).foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .sheet(item: $forgot) { ApprovalSheet(approval: $0) }
    }

    private func verify(_ digits: String) async {
        verifying = true
        codeError = false
        defer { verifying = false }
        do {
            try await p.verifyPin(digits)
            error = nil
        } catch {
            self.error = error.localizedDescription
            codeError = true
            pin = ""
        }
    }
}

// MARK: - PIN setup

struct PinSetupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var first = ""
    @State private var second = ""
    @State private var confirming = false
    @State private var mismatch = false

    private var p: ProtectionModel { model.protection }

    var body: some View {
        NavigationStack {
            ZStack {
                LockedBackground()
                VStack(alignment: .leading, spacing: 22) {
                    Text(confirming ? "Confirm PIN" : "Create a PIN").font(LType.display(26)).foregroundStyle(Theme.textPrimary)
                    Text(p.hasPartner ? "Required to open Content Protection. Resetting it later needs \(p.partnerName)'s approval." : "Required to open Content Protection. Add a partner so resetting it needs their approval.")
                        .font(LType.callout).foregroundStyle(Theme.textSecondary)
                    if confirming {
                        CodeEntryField(code: $second, error: mismatch) { digits in Task { await save(digits) } }
                    } else {
                        CodeEntryField(code: $first, error: false) { _ in withAnimation(Motion.snappy) { confirming = true } }
                    }
                    if mismatch { Text("PINs didn't match. Try again.").font(LType.footnote).foregroundStyle(Theme.redline) }
                    if p.hasPartner {
                        Divider().overlay(Theme.stroke)
                        Text("Strongest option").eyebrow()
                        Text("Let \(p.partnerName) hold the PIN. We email it to them only — you'll never see it.")
                            .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                        AsyncButton(style: .locked(.secondary, compact: false)) {
                            do {
                                try await p.givePinToPartner(currentPin: nil)
                                model.show("PIN sent to \(p.partnerName).", .success)
                                dismiss()
                            } catch { model.show(error.localizedDescription, .error) }
                        } label: { Text("Partner holds the PIN") }
                    }
                    Spacer()
                }
                .padding(24)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func save(_ digits: String) async {
        guard digits == first else {
            mismatch = true
            second = ""
            first = ""
            confirming = false
            return
        }
        do {
            try await p.setPin(digits)
            model.show("PIN set. \(p.hasPartner ? "\(p.partnerName) was notified." : "")", .success)
            dismiss()
        } catch {
            model.show(error.localizedDescription, .error)
        }
    }
}

// MARK: - DNS setup

struct DNSSetupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    private var p: ProtectionModel { model.protection }

    var body: some View {
        NavigationStack {
            ZStack {
                LockedBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("SafeSearch everywhere").font(LType.display(26)).foregroundStyle(Theme.textPrimary)
                        Text("LOCKED installs an encrypted DNS filter (CleanBrowsing) that blocks adult domains and forces SafeSearch on Google, Bing and DuckDuckGo — in every app that uses system DNS.")
                            .font(LType.callout).foregroundStyle(Theme.textSecondary)
                        Panel {
                            step(1, "Install the filter", "Tap below. iOS will ask to allow the DNS configuration.")
                            step(2, "Switch it on", "Settings › General › VPN & Device Management › DNS › LOCKED Content Protection.")
                            step(3, "Come back", "LOCKED checks it's on and alerts your partner if it's ever switched off.")
                        }
                        AsyncButton {
                            do {
                                try await p.installDNS()
                                model.show(p.dns == .active ? "DNS filter active." : "Installed. Now switch it on in Settings.", .success)
                            } catch { model.show(error.localizedDescription, .error) }
                        } label: { Text(p.dns == .notInstalled ? "Install DNS filter" : "Reinstall DNS filter") }
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .buttonStyle(.lockedSecondary)
                        AsyncButton(style: .lockedGhost) {
                            await p.recheckDNS()
                            if p.dns == .active { model.show("DNS filter active.", .success); dismiss() }
                            else { model.show("Not on yet — check Settings › General › VPN & Device Management.", .info) }
                        } label: { Text("I've turned it on") }
                        Text("Note: an active VPN can override system DNS. Block VPN apps under High-risk apps, or use Strict Protection Mode's stricter filter.")
                            .font(LType.footnote).foregroundStyle(Theme.textTertiary)
                    }
                    .padding(24)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func step(_ n: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(n)").font(LType.numeric(13, weight: .bold)).foregroundStyle(Theme.onAccent)
                .frame(width: 26, height: 26).background(Theme.modenaGradient, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(LType.headline).foregroundStyle(Theme.textPrimary)
                Text(detail).font(LType.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

// MARK: - Domain lists

enum DomainListKind: String, Identifiable {
    case blocked, allowed
    var id: String { rawValue }
}

struct DomainListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let kind: DomainListKind
    @State private var domains: [String] = []
    @State private var original: [String] = []
    @State private var input = ""
    @State private var approval: PendingApproval?

    private var p: ProtectionModel { model.protection }

    var body: some View {
        NavigationStack {
            ZStack {
                LockedBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(kind == .blocked
                             ? "Blocked in addition to Apple's adult filter and LOCKED's curated list. Adding applies instantly; removing needs approval."
                             : "Sites reachable even if the filter treats them as adult (e.g. medical or education sites). Every addition needs approval.")
                            .font(LType.callout).foregroundStyle(Theme.textSecondary)
                        HStack(spacing: 10) {
                            LockedField(label: "Website", text: $input, prompt: "example.com", keyboard: .URL, capitalization: .never)
                            Button { add() } label: {
                                Image(systemName: "plus").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.onAccent)
                                    .frame(width: 54, height: 54)
                                    .background(Theme.modenaGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .padding(.top, 22)
                            .disabled(AdultBlocklist.normalize(input) == nil)
                            .accessibilityLabel("Add website")
                        }
                        if !domains.isEmpty {
                            Panel(padding: 10) {
                                VStack(spacing: 0) {
                                    ForEach(domains, id: \.self) { d in
                                        HStack {
                                            Image(systemName: kind == .blocked ? "nosign" : "checkmark.circle").foregroundStyle(Theme.accentInk)
                                            Text(d).font(LType.body).foregroundStyle(Theme.textPrimary)
                                            Spacer()
                                            Button { domains.removeAll { $0 == d } } label: {
                                                Image(systemName: "minus.circle.fill").foregroundStyle(Theme.textTertiary)
                                            }
                                            .accessibilityLabel("Remove \(d)")
                                        }
                                        .padding(.vertical, 10).padding(.horizontal, 6)
                                    }
                                }
                            }
                        }
                        AsyncButton { await save() } label: { Text(needsApproval ? "Request approval" : "Save") }
                            .disabled(domains == original)
                    }
                    .padding(20)
                }
            }
            .navigationTitle(kind == .blocked ? "Blocked sites" : "Always allowed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .sheet(item: $approval, onDismiss: { dismiss() }) { ApprovalSheet(approval: $0) }
        .onAppear {
            original = kind == .blocked ? (p.server?.extraBlockedDomains ?? []) : (p.server?.allowedDomains ?? [])
            domains = original
        }
    }

    private var change: ProtectionChange {
        kind == .blocked ? ProtectionChange(extraBlockedDomains: domains) : ProtectionChange(allowedDomains: domains)
    }

    private var needsApproval: Bool { p.weakens(change) }

    private func add() {
        guard let d = AdultBlocklist.normalize(input), !domains.contains(d) else { return }
        domains.append(d)
        input = ""
    }

    private func save() async {
        if needsApproval {
            approval = PendingApproval(change: change)
            return
        }
        do {
            try await p.submit(change)
            model.show("Blocked sites updated.", .success)
            dismiss()
        } catch {
            model.show(error.localizedDescription, .error)
        }
    }
}

// MARK: - First-run intro (shown once after upgrading)

struct ProtectionIntroSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var openProtection: () -> Void

    var body: some View {
        ZStack {
            LockedBackground()
            VStack(spacing: 22) {
                Spacer()
                ShieldEmblem(active: true, size: 110)
                Text("Content Protection is on").font(LType.display(26)).foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                Text("Premium blocks adult websites, explicit media right away. Finish setup to enforce SafeSearch everywhere and choose high-risk apps.")
                    .font(LType.callout).foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                Text("Turning it off later needs your partner's approval.")
                    .font(LType.footnote).foregroundStyle(Theme.textTertiary)
                Spacer()
                Button("Finish setup") {
                    model.protection.markIntroSeen()
                    dismiss()
                    openProtection()
                }
                .buttonStyle(.lockedPrimary)
                Button("Later") { model.protection.markIntroSeen(); dismiss() }.buttonStyle(.lockedGhost)
            }
            .padding(24)
        }
        .interactiveDismissDisabled()
    }
}
