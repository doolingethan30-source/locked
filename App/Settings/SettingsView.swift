import SwiftUI
import FamilyControls
import StoreKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system.rawValue
    @State private var showPaywall = false
    @State private var confirmSignOut = false
    @State private var confirmDelete = false
    @State private var showManageSubscriptions = false

    var body: some View {
        ScreenScaffold(title: "Settings") {
            accountHeader

            group("Protection") {
                link("gauge.with.needle.fill", "Daily limit", value: model.config.limitsEnabled ? "\(model.config.dailyLimitMinutes) min" : "Off") { LimitSettingsView() }
                divider
                link("square.grid.2x2.fill", "Blocked apps", value: "\(model.config.socialItemCount)") { AppSelectionView(kind: .social) }
                divider
                link("checkmark.shield.fill", "Essential apps", value: "\(model.config.essentialItemCount)") { AppSelectionView(kind: .essential) }
                divider
                link("person.2.fill", "Accountability partners", value: "\(model.partners.count)") { PartnersView() }
            }

            group("Premium protection") {
                premiumRow("checkmark.shield.fill", "Content Protection", value: contentProtectionValue) { AdultProtectionView() }
                divider
                premiumRow("shield.lefthalf.filled", "Strict Lockouts", value: model.config.strictActive ? "On" : "Off") { StrictModeView() }
                divider
                premiumRow("globe", "Website blocking", value: model.config.blockedDomains.isEmpty ? "Off" : "\(model.config.blockedDomains.count)") { WebsiteBlockingView() }
            }

            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Style")
                IdentityPicker()
                Text("Men and Women modes share every feature, protection layer and price. Switching never changes your data.")
                    .font(LType.footnote).foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 4)
            }

            group("Appearance") {
                HStack(spacing: 8) {
                    ForEach(Appearance.allCases) { option in
                        let on = appearance == option.rawValue
                        Button {
                            withAnimation(Motion.smooth) { appearance = option.rawValue }
                        } label: {
                            VStack(spacing: 8) {
                                AppearanceSwatch(option: option)
                                    .frame(height: 64)
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(on ? Theme.accent : Theme.stroke, lineWidth: on ? 2 : 1))
                                Text(option.label).font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(on ? Theme.textPrimary : Theme.textSecondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
            }

            group("Subscription") {
                if model.isPremium {
                    row("crown.fill", "LOCKED Premium", value: "Active")
                    divider
                    Button { showManageSubscriptions = true } label: { row("creditcard.fill", "Manage subscription", chevron: true) }
                        .buttonStyle(.plain)
                } else {
                    Button { showPaywall = true } label: { row("crown.fill", "Upgrade to Premium", chevron: true) }
                        .buttonStyle(.plain)
                }
                divider
                Button {
                    Task {
                        do { try await model.restorePurchases(); model.show("Purchases restored.", .success) }
                        catch { model.show(error.localizedDescription, .error) }
                    }
                } label: { row("arrow.clockwise", "Restore purchases") }
                .buttonStyle(.plain)
            }

            group("About") {
                Link(destination: AppConfig.supportURL) { row("questionmark.circle.fill", "Help & support", chevron: true) }
                divider
                Link(destination: AppConfig.privacyURL) { row("hand.raised.fill", "Privacy policy", chevron: true) }
                divider
                Link(destination: AppConfig.termsURL) { row("doc.text.fill", "Terms of use", chevron: true) }
                divider
                row("info.circle.fill", "Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
            }

            VStack(spacing: 10) {
                Button("Sign out") { confirmSignOut = true }
                    .buttonStyle(.lockedSecondary)
                    .disabled(model.isLocked || model.protectionLocksAccount)
                Button("Delete account") { confirmDelete = true }
                    .buttonStyle(.lockedDestructive)
                if model.isLocked {
                    Text("Signing out is unavailable during a lockout.")
                        .font(LType.footnote).foregroundStyle(Theme.textTertiary)
                } else if model.protectionLocksAccount {
                    Text("Content Protection is on, so signing out needs your partner's approval first.")
                        .font(LType.footnote).foregroundStyle(Theme.textTertiary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.top, 6)
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
        .confirmationDialog("Sign out of LOCKED?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await model.signOut() } }
        } message: {
            Text("Limits stop being enforced on this iPhone until you sign in again.")
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete permanently", role: .destructive) {
                Task {
                    do { try await model.deleteAccount() }
                    catch { model.show(error.localizedDescription, .error) }
                }
            }
        } message: {
            Text("This permanently deletes your account, partners and history, and stops all limits and protection on this iPhone. Your accountability partners will be emailed. Subscriptions must be cancelled separately in the App Store.")
        }
    }

    // MARK: Pieces

    private var accountHeader: some View {
        Panel {
            HStack(spacing: 14) {
                Text(String(model.displayName.prefix(1)).uppercased())
                    .font(.system(size: 22, weight: .heavy).width(.expanded))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 54, height: 54)
                    .background(Theme.modenaGradient, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(model.displayName.isEmpty ? "Your account" : model.displayName)
                            .font(LType.title(18)).foregroundStyle(Theme.textPrimary)
                        if model.isPremium { PremiumBadge() }
                    }
                    Text(model.email ?? "").font(LType.footnote).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }
        }
    }

    private var contentProtectionValue: String {
        guard let s = model.protection.server else { return "On" }
        if !s.enabled { return "Off" }
        return s.strict ? "Strict" : (model.protection.needsDNSSetup ? "Setup" : "On")
    }

    private var divider: some View { Divider().overlay(Theme.stroke).padding(.leading, 44) }

    private func group<Content: View>(_ title: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title)
            Panel(padding: 14) {
                VStack(spacing: 0) { content() }
            }
        }
    }

    private func row(_ icon: String, _ title: String, value: String? = nil, chevron: Bool = false) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accentInk)
                .frame(width: 30)
            Text(title).font(LType.body).foregroundStyle(Theme.textPrimary)
            Spacer()
            if let value { Text(value).font(LType.callout).foregroundStyle(Theme.textSecondary) }
            if chevron { Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.textTertiary) }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func link<D: View>(_ icon: String, _ title: String, value: String? = nil, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink { destination() } label: { row(icon, title, value: value, chevron: true) }
            .buttonStyle(.plain)
    }

    @ViewBuilder
    private func premiumRow<D: View>(_ icon: String, _ title: String, value: String, @ViewBuilder destination: @escaping () -> D) -> some View {
        if model.isPremium {
            link(icon, title, value: value, destination: destination)
        } else {
            Button { showPaywall = true } label: {
                HStack(spacing: 0) {
                    row(icon, title)
                    PremiumBadge()
                }
            }
            .buttonStyle(.plain)
        }
    }
}

private struct AppearanceSwatch: View {
    let option: Appearance

    var body: some View {
        ZStack {
            switch option {
            case .dark:
                darkSwatch
            case .light:
                lightSwatch
            case .system:
                HStack(spacing: 0) { darkSwatch; lightSwatch }
            }
            Capsule().fill(Theme.markGradient).frame(width: 26, height: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var darkSwatch: some View {
        ThemeIdentity.isWomen ? Color(hex: WomenPalette.espresso) : Color(hex: Palette.carbon900)
    }

    private var lightSwatch: some View {
        ThemeIdentity.isWomen ? Color(hex: WomenPalette.ivory) : Color(hex: Palette.titanium100)
    }
}

// MARK: - Limit settings

struct LimitSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var minutes = 60
    @State private var relock = 15

    var body: some View {
        DetailScaffold(title: "Daily limit", subtitle: model.config.limitsEnabled
                       ? "Changes apply straight away. Raising your limit needs your partner's approval."
                       : "The daily limit is off. Your apps won't lock after scrolling, and Content Protection keeps working.") {
            Panel {
                Toggle(isOn: Binding(
                    get: { model.config.limitsEnabled },
                    set: { on in Task { await model.setDailyLimitEnabled(on) } }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Lock apps after my limit").font(LType.headline).foregroundStyle(Theme.textPrimary)
                        Text(model.config.limitsEnabled
                             ? "Turning this off needs your partner's approval."
                             : "Turn on to limit social apps again.")
                            .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                    }
                }
                .tint(Theme.accent)
            }

            if model.config.limitsEnabled { limitControls }
        }
        .onAppear {
            minutes = model.config.pendingLimit?.minutes ?? model.config.dailyLimitMinutes
            relock = model.config.relockAllowanceMinutes
        }
    }

    @ViewBuilder
    private var limitControls: some View {
            LimitDial(minutes: $minutes)
                .frame(maxWidth: 300).frame(maxWidth: .infinity)

            if let pending = model.config.pendingLimit {
                Label("Scheduled: \(pending.minutes) min from tomorrow", systemImage: "clock.arrow.circlepath")
                    .font(LType.footnote).foregroundStyle(Theme.textSecondary)
            }

            AsyncButton { await model.setDailyLimit(minutes) } label: {
                Text(minutes > model.config.dailyLimitMinutes ? "Raise limit" : "Save limit")
            }
            .disabled(minutes == model.config.dailyLimitMinutes && model.config.pendingLimit == nil)

            Panel {
                Text("Relock allowance").eyebrow()
                Text("After a lockout ends, you get this much extra time before LOCKED engages again the same day.")
                    .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                Stepper(value: $relock, in: 5...60, step: 5) {
                    Text("\(relock) minutes").font(LType.numeric(22, weight: .bold)).foregroundStyle(Theme.textPrimary)
                }
                .disabled(model.restrictionsActive)
                .onChange(of: relock) { _, new in
                    guard new != model.config.relockAllowanceMinutes else { return }
                    Task { await model.setRelockAllowance(new) }
                }
            }
    }
}

// MARK: - App selection

struct AppSelectionView: View {
    enum Kind { case social, essential }
    @Environment(AppModel.self) private var model
    let kind: Kind
    @State private var selection = FamilyActivitySelection()
    @State private var showPicker = false

    var body: some View {
        DetailScaffold(
            title: kind == .social ? "Blocked apps" : "Essential apps",
            subtitle: kind == .social
                ? "These apps share one combined daily limit and are blocked during lockouts and schedules."
                : "Never blocked — even in Strict lockouts, Sleep Mode and Focus Mode."
        ) {
            Panel {
                SelectionStrip(selection: selection, emptyText: "Nothing selected", max: 10)
                Button("Edit selection") { showPicker = true }
                    .buttonStyle(.locked(.secondary, compact: false))
                    .disabled(model.restrictionsActive)
            }
            if model.restrictionsActive {
                Label("Locked while restrictions are active.", systemImage: "lock.fill")
                    .font(LType.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
        .familyActivityPicker(isPresented: $showPicker, selection: $selection)
        .onChange(of: showPicker) { _, open in
            guard !open else { return }
            Task {
                if kind == .social { await model.setSelections(social: selection) }
                else { await model.setSelections(essential: selection) }
            }
        }
        .onAppear {
            selection = kind == .social ? model.config.socialSelection : model.config.essentialSelection
        }
    }
}

// MARK: - Strict Mode

struct StrictModeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        DetailScaffold(title: "Strict Lockouts", subtitle: "Makes lockouts harder to escape. Separate from Strict Protection Mode in Content Protection.") {
            Panel {
                Toggle(isOn: Binding(
                    get: { model.config.strictMode },
                    set: { on in Task { await model.setStrictMode(on) } }
                )) {
                    Text("Strict Lockouts").font(LType.headline).foregroundStyle(Theme.textPrimary)
                }
                .tint(Theme.accent)
            }
            Panel {
                VStack(alignment: .leading, spacing: 14) {
                    rule("square.grid.3x3.fill", "Lockouts block everything except your essentials — not just social apps.")
                    rule("trash.slash.fill", "Apps can't be deleted during a lockout, so LOCKED can't be removed to escape.")
                    rule("timer", "Focus sessions can't be ended early.")
                    rule("lock.fill", "Strict Lockouts can't be switched off while restrictions are active.")
                }
            }
        }
    }

    private func rule(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accentInk).frame(width: 22)
            Text(text).font(LType.callout).foregroundStyle(Theme.textSecondary)
        }
    }
}

// MARK: - Website blocking

struct WebsiteBlockingView: View {
    @Environment(AppModel.self) private var model
    @State private var domains: [String] = []
    @State private var newDomain = ""

    var body: some View {
        DetailScaffold(title: "Website blocking", subtitle: "Blocked in Safari and in-app browsers whenever your apps are locked, scheduled or in Focus.") {
            HStack(spacing: 10) {
                LockedField(label: "Add website", text: $newDomain, prompt: "instagram.com", keyboard: .URL, capitalization: .never)
                Button { add() } label: {
                    Image(systemName: "plus").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.onAccent)
                        .frame(width: 54, height: 54).background(Theme.modenaGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(.top, 22)
                .disabled(normalized(newDomain) == nil)
                .accessibilityLabel("Add website")
            }

            if !domains.isEmpty {
                Panel(padding: 10) {
                    VStack(spacing: 0) {
                        ForEach(domains, id: \.self) { d in
                            HStack {
                                Image(systemName: "globe").foregroundStyle(Theme.accentInk)
                                Text(d).font(LType.body).foregroundStyle(Theme.textPrimary)
                                Spacer()
                                Button {
                                    domains.removeAll { $0 == d }
                                    save()
                                } label: { Image(systemName: "minus.circle.fill").foregroundStyle(Theme.textTertiary) }
                                .disabled(model.restrictionsActive)
                                .accessibilityLabel("Remove \(d)")
                            }
                            .padding(.vertical, 10).padding(.horizontal, 6)
                        }
                    }
                }
            }

            Button("Add popular social sites") {
                for d in ["instagram.com", "tiktok.com", "facebook.com", "x.com", "reddit.com", "youtube.com", "snapchat.com"] where !domains.contains(d) {
                    domains.append(d)
                }
                save()
            }
            .buttonStyle(.lockedGhost)
        }
        .onAppear { domains = model.config.blockedDomains }
    }

    private func normalized(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        for prefix in ["https://", "http://", "www."] where s.hasPrefix(prefix) { s.removeFirst(prefix.count) }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        return s.contains(".") && !s.contains(" ") && s.count >= 4 ? s : nil
    }

    private func add() {
        guard let d = normalized(newDomain), !domains.contains(d), domains.count < 50 else { return }
        domains.append(d)
        newDomain = ""
        save()
    }

    private func save() {
        Task { await model.setBlockedDomains(domains) }
    }
}
