import SwiftUI

struct PartnersView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var email = ""
    @State private var error: String?
    @State private var showPaywall = false
    @State private var removing: PartnerRow?

    private var canAdd: Bool { model.partners.count < model.partnerLimit }

    var body: some View {
        DetailScaffold(title: "Partners", subtitle: "When you hit your limit, every active partner gets a one-time unlock code by email.") {
            if model.partners.isEmpty {
                Panel {
                    HStack(spacing: 12) {
                        Image(systemName: "person.fill.questionmark").font(.system(size: 22)).foregroundStyle(Theme.textTertiary)
                        Text("No partner yet. Lockouts can only be waited out (60 min).")
                            .font(LType.callout).foregroundStyle(Theme.textSecondary)
                    }
                }
            }

            ForEach(Array(model.partners.enumerated()), id: \.element.id) { index, partner in
                PartnerRowView(partner: partner, notified: model.isPremium || index == 0) {
                    try? await model.invite(partner)
                } onRemove: {
                    removing = partner
                }
            }

            if canAdd {
                SectionHeader(title: model.partners.isEmpty ? "Add a partner" : "Add another partner")
                VStack(spacing: 14) {
                    LockedField(label: "Name", text: $name, prompt: "Sam", contentType: .name, capitalization: .words)
                    LockedField(label: "Email", text: $email, prompt: "sam@example.com",
                                contentType: .emailAddress, keyboard: .emailAddress, capitalization: .never)
                    if let error { Text(error).font(LType.footnote).foregroundStyle(Theme.redline) }
                    AsyncButton {
                        do {
                            try await model.addPartner(name: name, email: email)
                            name = ""; email = ""; error = nil
                        } catch {
                            self.error = error.localizedDescription
                        }
                    } label: { Text("Send invitation") }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || !email.isValidEmail)
                }
            } else if !model.isPremium {
                Button { showPaywall = true } label: {
                    Panel {
                        HStack(spacing: 12) {
                            PremiumBadge()
                            Text("Add up to 5 accountability partners").font(LType.callout).foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.textTertiary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            Text("Partners don't need the app. They can decline at any time via the link in their emails.")
                .font(LType.footnote).foregroundStyle(Theme.textTertiary)
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .confirmationDialog("Remove \(removing?.name ?? "partner")?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let p = removing { Task { await model.removePartner(p) } }
            }
        }
    }
}

private struct PartnerRowView: View {
    let partner: PartnerRow
    let notified: Bool
    var onResend: () async -> Void
    var onRemove: () -> Void

    var body: some View {
        Panel {
            HStack(spacing: 14) {
                Text(String(partner.name.prefix(1)).uppercased())
                    .font(.system(size: 18, weight: .heavy).width(.expanded))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 46, height: 46)
                    .background(Theme.surfaceSunken, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.titaniumEdge, lineWidth: 1))
                VStack(alignment: .leading, spacing: 3) {
                    Text(partner.name).font(LType.headline).foregroundStyle(Theme.textPrimary)
                    Text(partner.email).font(LType.footnote).foregroundStyle(Theme.textSecondary)
                    statusChip
                }
                Spacer()
                Menu {
                    if !partner.isActive && !partner.isDeclined {
                        Button { Task { await onResend() } } label: { Label("Resend invitation", systemImage: "paperplane") }
                    }
                    Button(role: .destructive, action: onRemove) { Label("Remove", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Options for \(partner.name)")
            }
        }
    }

    private var statusChip: some View {
        let (text, color): (String, Color) = {
            if partner.isDeclined { return ("Declined", Theme.redline) }
            if !notified { return ("Paused · Premium", Theme.textTertiary) }
            if partner.isActive { return ("Active", Theme.success) }
            return ("Invited · codes enabled", Theme.accentInk)
        }()
        return Text(text)
            .font(.system(size: 10, weight: .bold).width(.expanded))
            .textCase(.uppercase)
            .foregroundStyle(color)
            .padding(.top, 2)
    }
}
