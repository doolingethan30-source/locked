import SwiftUI
import FamilyControls

/// Adult Content Protection hub (Premium).
struct AdultProtectionView: View {
    @Environment(AppModel.self) private var model
    @State private var pendingChange: PendingApproval?
    @State private var showHighRiskPicker = false
    @State private var highRiskSelection = FamilyActivitySelection()
    @State private var editingDomains: DomainListKind?
    @State private var showPinSetup = false
    @State private var showDNSSetup = false

    private var p: ProtectionModel { model.protection }
    private var s: ProtectionRow? { p.server }

    var body: some View {
        DetailScaffold(title: "Content Protection", subtitle: "Blocks adult websites, explicit search results and 18+ content using Apple's Screen Time and web filtering.") {
            if p.pinSet && !p.isUnlocked {
                ProtectionPinGate()
            } else if let s {
                hero(s)
                if let request = p.openRequest { RequestCard(request: request) }
                maximumCard(s)
                if p.needsDNSSetup { dnsCard }
                coverage(s)
                honesty
                controls(s)
                strictCard(s)
                security
                activity
            } else if let error = p.loadError {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 28)).foregroundStyle(Theme.textSecondary)
                    Text(error).font(.subheadline).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
                    Button("Try again") { Task { await p.refresh() } }
                        .font(.headline).padding(.horizontal, 22).padding(.vertical, 10)
                        .background(Capsule().fill(Theme.textSecondary.opacity(0.15)))
                }
                .frame(maxWidth: .infinity).padding(.top, 50).padding(.horizontal, 12)
            } else {
                ProgressView().tint(Theme.textSecondary).frame(maxWidth: .infinity).padding(.top, 60)
            }
        }
        .task { await p.refresh(); await p.recheckDNS() }
        .sheet(item: $pendingChange) { ApprovalSheet(approval: $0) }
        .sheet(item: $editingDomains) { DomainListView(kind: $0) }
        .sheet(isPresented: $showPinSetup) { PinSetupSheet() }
        .sheet(isPresented: $showDNSSetup) { DNSSetupSheet() }
        .familyActivityPicker(isPresented: $showHighRiskPicker, selection: $highRiskSelection)
        .onChange(of: showHighRiskPicker) { _, open in
            guard !open else { return }
            Task { await submitHighRisk() }
        }
    }

    // MARK: Hero

    private func hero(_ s: ProtectionRow) -> some View {
        let on = s.enabled
        return Panel(padding: 22, highlight: on ? Theme.accent : Theme.redline) {
            HStack(spacing: 18) {
                ShieldEmblem(active: on && !p.needsDNSSetup, size: 84)
                VStack(alignment: .leading, spacing: 8) {
                    Text(on ? (p.needsDNSSetup ? "Partially protected" : "Protected") : "Protection off")
                        .font(LType.title(20)).foregroundStyle(Theme.textPrimary)
                    HStack(spacing: 6) {
                        if s.strict {
                            tag("Strict", Theme.redline)
                        }
                        if p.pinSet { tag(p.pinHeldByPartner ? "Partner PIN" : "PIN", Theme.accentInk) }
                    }
                    Text(p.hasPartner ? "Turning anything off needs \(p.partnerName)'s approval." : "Add a partner so turning things off needs their approval.")
                        .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    // MARK: Maximum Protection

    /// Sites that host a lot of explicit content even though they aren't adult sites.
    static let highRiskSites = ["reddit.com", "redd.it", "x.com", "twitter.com", "tumblr.com",
                                "redgifs.com", "onlyfans.com", "fansly.com"]

    private func isMaximum(_ s: ProtectionRow) -> Bool {
        s.enabled && s.strict && s.safeSearch && s.blockAppInstalls
            && Set(Self.highRiskSites).isSubset(of: Set(s.extraBlockedDomains))
    }

    private func maximumCard(_ s: ProtectionRow) -> some View {
        let on = isMaximum(s)
        return Panel(highlight: on ? Theme.accent : Theme.redline) {
            HStack(spacing: 12) {
                Image(systemName: on ? "lock.shield.fill" : "shield.lefthalf.filled.badge.checkmark")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(on ? Theme.accentIcon : Theme.textPrimary)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Maximum Protection").font(LType.headline).foregroundStyle(Theme.textPrimary)
                    Text(on ? "On. Turning anything off needs \(p.partnerName)'s approval."
                            : "The strictest setup iOS allows, in one tap.")
                        .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
            if !on {
                VStack(alignment: .leading, spacing: 8) {
                    rule("network.badge.shield.half.filled", "Strict Protection: adult sites plus \(AdultBlocklist.bypass.count) known bypass sites blocked, SafeSearch forced.")
                    rule("bubble.left.and.exclamationmark.bubble.right.fill", "Blocks Reddit, X, Tumblr and other explicit-content sites in the browser.")
                    rule("square.and.arrow.down.on.square.fill", "No new apps can be installed, so no new browsers or VPNs.")
                }
                Button("Turn on Maximum Protection") {
                    let sites = Array(Set(s.extraBlockedDomains).union(Self.highRiskSites)).sorted()
                    request(ProtectionChange(enabled: true, strict: true, safeSearch: true,
                                             blockAppInstalls: true, extraBlockedDomains: sites))
                }
                .buttonStyle(.locked(.primary, compact: false))
            }
            Divider().overlay(Theme.stroke)
            Text("Finish these on your iPhone").eyebrow()
            checklistRow(done: p.dns == .active, "Turn on LOCKED's DNS filter",
                         "Settings › General › VPN & Device Management › DNS", action: p.dns == .active ? nil : { showDNSSetup = true })
            checklistRow(done: p.local.highRiskCount > 0, "Block Reddit, X, Telegram, VPN apps and other browsers",
                         "Use Choose apps under High-risk apps below.", action: p.local.highRiskCount > 0 ? nil : {
                highRiskSelection = p.local.highRiskSelection
                showHighRiskPicker = true
            })
            checklistRow(done: nil, "Turn off iCloud Private Relay", "Settings › [your name] › iCloud › Private Relay", action: nil)
            checklistRow(done: nil, "Let \(p.partnerName) set a Screen Time passcode",
                         "Settings › Screen Time › Lock Screen Time Settings. They keep the passcode.", action: nil)
        }
    }

    private func checklistRow(done: Bool?, _ title: String, _ detail: String, action: (() -> Void)?) -> some View {
        Button { action?() } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: done == true ? "checkmark.circle.fill" : (done == false ? "exclamationmark.circle.fill" : "circle"))
                    .font(.system(size: 18))
                    .foregroundStyle(done == true ? Theme.accentIcon : (done == false ? Theme.redline : Theme.textTertiary))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(LType.callout).foregroundStyle(Theme.textPrimary)
                    Text(detail).font(LType.footnote).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                if action != nil {
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.textTertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .heavy).width(.expanded))
            .textCase(.uppercase)
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
    }

    private var dnsCard: some View {
        Panel(highlight: Theme.accent) {
            Label("Finish SafeSearch setup", systemImage: "magnifyingglass.circle.fill")
                .font(LType.headline).foregroundStyle(Theme.textPrimary)
            Text(p.dns == .installedOff
                 ? "LOCKED's DNS filter is installed but switched off. Turn it on in Settings › General › VPN & Device Management › DNS."
                 : "Enforce SafeSearch and block adult domains in every app that uses system DNS — not only Safari.")
                .font(LType.callout).foregroundStyle(Theme.textSecondary)
            Button(p.dns == .installedOff ? "How to turn it on" : "Set up DNS filtering") { showDNSSetup = true }
                .buttonStyle(.locked(.primary, compact: true))
        }
    }

    // MARK: Coverage

    private func coverage(_ s: ProtectionRow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "What's covered")
            Panel(padding: 14) {
                VStack(spacing: 0) {
                    CoverageRow(icon: "safari.fill", title: "Websites",
                                detail: "Apple's adult-content filter plus \(p.domainCount) curated & custom domains in Safari and in-app browsers. Private Browsing is unavailable while active.",
                                level: s.enabled ? .enforced : .off)
                    Divider().overlay(Theme.stroke)
                    CoverageRow(icon: "magnifyingglass", title: "Search results",
                                detail: s.safeSearch
                                    ? (p.dns == .active ? "SafeSearch enforced on Google, Bing and DuckDuckGo via filtered DNS." : "Turn on LOCKED's DNS filter to enforce SafeSearch.")
                                    : "SafeSearch enforcement is off.",
                                level: !s.enabled || !s.safeSearch ? .off : (p.dns == .active ? .enforced : .partial))
                    Divider().overlay(Theme.stroke)
                    CoverageRow(icon: "music.note.tv.fill", title: "Explicit media",
                                detail: "Explicit music, podcasts and books, and Book Store erotica are blocked.",
                                level: s.enabled ? .enforced : .off)
                    Divider().overlay(Theme.stroke)
                    CoverageRow(icon: "square.stack.3d.up.fill", title: "Inside other apps",
                                detail: "iOS doesn't let any app scan images or video inside other apps. LOCKED restricts instead: high-risk app blocking and install locks.",
                                level: s.enabled ? .restricted : .off)
                }
            }
        }
    }

    private var honesty: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "info.circle.fill").foregroundStyle(Theme.accentInk)
            Text("Website and search content is detected and filtered. Content inside third-party apps (social feeds, messaging, games) can't be inspected on iOS. Block the apps you don't trust below.")
                .font(LType.footnote).foregroundStyle(Theme.textSecondary)
        }
        .padding(14)
        .background(Theme.accentSoft.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
    }

    // MARK: Controls

    private func controls(_ s: ProtectionRow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Protection")
            Panel(padding: 14) {
                VStack(spacing: 0) {
                    GuardedToggleRow(title: "Adult Content Protection", detail: "Master switch. On by default.", isOn: s.enabled) {
                        request(ProtectionChange(enabled: $0))
                    }
                    Divider().overlay(Theme.stroke)
                    GuardedToggleRow(title: "SafeSearch & DNS filter", detail: "Filters adult domains for the whole phone.", isOn: s.safeSearch) {
                        request(ProtectionChange(safeSearch: $0))
                    }
                    Divider().overlay(Theme.stroke)
                    GuardedToggleRow(title: "Block new app installs", detail: "Stops installing VPNs or browsers to get around protection.", isOn: s.blockAppInstalls) {
                        request(ProtectionChange(blockAppInstalls: $0))
                    }
                }
            }

            SectionHeader(title: "High-risk apps")
            Panel {
                Text("App age limit").eyebrow()
                HStack(spacing: 6) {
                    ForEach(AdultProtection.ratings, id: \.value) { r in
                        let selected = s.appRatingMax == r.value
                        Button {
                            guard !selected else { return }
                            request(ProtectionChange(appRatingMax: r.value))
                        } label: {
                            Text(r.label)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(selected ? Theme.onAccent : Theme.textPrimary)
                                .frame(maxWidth: .infinity).frame(height: 38)
                                .background(selected ? AnyShapeStyle(Theme.modenaGradient) : AnyShapeStyle(Theme.surfaceSunken),
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Apps rated \(r.label)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                Text(s.appRatingMax < 1000 ? "Apps rated above \(AdultProtection.ratingLabel(s.appRatingMax)) are hidden and can't be opened or installed." : "No age limit. Most social and messaging apps are rated 17+.")
                    .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                Divider().overlay(Theme.stroke)
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Always-blocked apps").font(LType.body).foregroundStyle(Theme.textPrimary)
                        Text("Browsers, VPNs or apps you don't trust.").font(LType.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Text("\(p.local.highRiskCount)").font(LType.numeric(22, weight: .bold)).foregroundStyle(Theme.textPrimary)
                }
                SelectionStrip(selection: p.local.highRiskSelection, emptyText: "None selected")
                Button("Choose apps") {
                    highRiskSelection = p.local.highRiskSelection
                    showHighRiskPicker = true
                }
                .buttonStyle(.locked(.secondary, compact: false))
            }

            SectionHeader(title: "Websites")
            Panel(padding: 14) {
                VStack(spacing: 0) {
                    GuardedToggleRow(title: "Approved websites only",
                                     detail: (s.allowlistOnly ?? false)
                                        ? "Every website is blocked except the \(s.allowedDomains.count) in Always allowed."
                                        : "Strongest option: block the whole web except sites you approve. Add sites to Always allowed first.",
                                     isOn: s.allowlistOnly ?? false) {
                        request(ProtectionChange(allowlistOnly: $0))
                    }
                    Divider().overlay(Theme.stroke)
                    domainRow("Blocked sites", count: s.extraBlockedDomains.count, detail: "Added on top of Apple's filter", kind: .blocked)
                    Divider().overlay(Theme.stroke)
                    domainRow("Always allowed", count: s.allowedDomains.count, detail: "Exceptions need approval", kind: .allowed)
                }
            }
        }
    }

    private func domainRow(_ title: String, count: Int, detail: String, kind: DomainListKind) -> some View {
        Button { editingDomains = kind } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(LType.body).foregroundStyle(Theme.textPrimary)
                    Text(detail).font(LType.footnote).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text("\(count)").font(LType.callout).foregroundStyle(Theme.textSecondary)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.textTertiary)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Strict

    private func strictCard(_ s: ProtectionRow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Strict Protection Mode")
            Panel(highlight: s.strict ? Theme.redline : nil) {
                GuardedToggleRow(title: "Strict Protection Mode", detail: "Blocks known ways around the filter.", isOn: s.strict) {
                    request(ProtectionChange(strict: $0))
                }
                VStack(alignment: .leading, spacing: 10) {
                    rule("arrow.triangle.branch", "Blocks \(AdultBlocklist.bypass.count) known bypass sites: web proxies, translate and archive mirrors, unfiltered search engines and explicit image boards.")
                }
            }
        }
    }

    private func rule(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accentInk).frame(width: 20)
            Text(text).font(LType.footnote).foregroundStyle(Theme.textSecondary)
        }
    }

    // MARK: Security

    private var security: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Settings PIN")
            Panel {
                HStack(spacing: 14) {
                    Image(systemName: p.pinSet ? "lock.rectangle.stack.fill" : "lock.open.fill")
                        .font(.system(size: 20)).foregroundStyle(Theme.accentInk)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.pinSet ? (p.pinHeldByPartner ? "\(p.partnerName) holds your PIN" : "PIN is on") : "No PIN")
                            .font(LType.headline).foregroundStyle(Theme.textPrimary)
                        Text(p.pinSet ? "Required to open these settings." : "Add a 6-digit PIN to guard these settings.")
                            .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                }
                if !p.pinSet {
                    Button("Set PIN") { showPinSetup = true }.buttonStyle(.locked(.secondary, compact: false))
                } else if !p.pinHeldByPartner && p.hasPartner {
                    AsyncButton(style: .locked(.secondary, compact: false)) {
                        do {
                            try await p.givePinToPartner(currentPin: nil)
                            model.show("New PIN sent to \(p.partnerName). You no longer know it.", .success)
                        } catch { model.show(error.localizedDescription, .error) }
                    } label: { Text("Let \(p.partnerName) hold the PIN") }
                }
                if p.pinSet {
                    Button("Reset PIN…") { request(ProtectionChange(pinReset: true)) }
                        .buttonStyle(.locked(.ghost, compact: false))
                }
            }
        }
    }

    // MARK: Activity

    @ViewBuilder
    private var activity: some View {
        if !p.events.isEmpty {
            SectionHeader(title: "Activity")
            Panel(padding: 6) {
                VStack(spacing: 0) {
                    ForEach(Array(p.events.prefix(12).enumerated()), id: \.element.id) { index, e in
                        HStack(spacing: 12) {
                            Image(systemName: icon(for: e.kind))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(alert(e.kind) ? Theme.redline : Theme.accentInk)
                                .frame(width: 32, height: 32)
                                .background(Theme.surfaceSunken, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title(for: e.kind)).font(LType.callout.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                                if let d = e.detail { Text(d).font(LType.footnote).foregroundStyle(Theme.textSecondary).lineLimit(2) }
                            }
                            Spacer()
                            Text(e.createdAt.formatted(.relative(presentation: .named)))
                                .font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 10)
                        if index < min(p.events.count, 12) - 1 { Divider().overlay(Theme.stroke).padding(.leading, 54) }
                    }
                }
            }
            Text("Your partner is emailed about every change and alert.")
                .font(LType.footnote).foregroundStyle(Theme.textTertiary)
        }
    }

    private func icon(for kind: String) -> String {
        switch kind {
        case "requested": return "paperplane.fill"
        case "approved", "applied": return "checkmark.seal.fill"
        case "cancelled": return "xmark.circle.fill"
        case "tightened", "enabled": return "shield.fill"
        case "pin_set": return "lock.fill"
        case "pin_failed": return "lock.trianglebadge.exclamationmark.fill"
        case "dns_disabled": return "network.slash"
        case "authorization_revoked": return "exclamationmark.shield.fill"
        case "new_device": return "iphone.gen3.badge.plus"
        case "premium_lapsed": return "crown"
        default: return "slider.horizontal.3"
        }
    }

    private func title(for kind: String) -> String {
        switch kind {
        case "requested": return "Change requested"
        case "approved": return "Partner approved"
        case "applied": return "Change applied"
        case "cancelled": return "Request withdrawn"
        case "tightened": return "Protection tightened"
        case "enabled": return "Protection on"
        case "pin_set": return "PIN updated"
        case "pin_failed": return "Wrong PIN entered"
        case "dns_disabled": return "DNS filter switched off"
        case "authorization_revoked": return "Screen Time access removed"
        case "new_device": return "Signed in on a device"
        case "premium_lapsed": return "Subscription ended"
        default: return "Settings changed"
        }
    }

    private func alert(_ kind: String) -> Bool {
        ["pin_failed", "dns_disabled", "authorization_revoked", "new_device", "premium_lapsed"].contains(kind)
    }

    // MARK: Actions

    private func request(_ change: ProtectionChange, pendingHighRisk: FamilyActivitySelection? = nil) {
        if p.weakens(change) {
            pendingChange = PendingApproval(change: change, pendingHighRisk: pendingHighRisk)
        } else {
            Task {
                do {
                    try await p.submit(change, pendingHighRisk: pendingHighRisk)
                    model.show("Protection updated. \(p.hasPartner ? "\(p.partnerName) was notified." : "")", .success)
                } catch { model.show(error.localizedDescription, .error) }
            }
        }
    }

    private func submitHighRisk() async {
        let current = p.local.highRiskSelection
        let removed = current.applicationTokens.subtracting(highRiskSelection.applicationTokens).count +
            current.categoryTokens.subtracting(highRiskSelection.categoryTokens).count
        let added = highRiskSelection.applicationTokens.subtracting(current.applicationTokens).count +
            highRiskSelection.categoryTokens.subtracting(current.categoryTokens).count
        guard removed + added > 0 else { return }
        let count = highRiskSelection.applicationTokens.count + highRiskSelection.categoryTokens.count
        request(ProtectionChange(highRiskCount: count, highRiskRemoved: removed), pendingHighRisk: highRiskSelection)
    }
}

// MARK: - Approval

struct PendingApproval: Identifiable {
    let id = UUID()
    var change: ProtectionChange
    var pendingHighRisk: FamilyActivitySelection?
}

struct ApprovalSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let approval: PendingApproval

    private var p: ProtectionModel { model.protection }

    var body: some View {
        ZStack {
            LockedBackground()
            VStack(alignment: .leading, spacing: 22) {
                Capsule().fill(Theme.strokeStrong).frame(width: 40, height: 5).frame(maxWidth: .infinity)
                ShieldEmblem(active: true, size: 64).frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Approval required").eyebrow(Theme.accentInk)
                    Text(p.hasPartner ? "Ask \(p.partnerName)" : "Turn off protection?")
                        .font(LType.display(26)).foregroundStyle(Theme.textPrimary)
                    Text(explanation).font(LType.callout).foregroundStyle(Theme.textSecondary)
                }
                Panel {
                    Text("You're asking to").eyebrow()
                    ForEach(lines, id: \.self) { line in
                        Label(line, systemImage: "arrow.down.right.circle.fill")
                            .font(LType.callout).foregroundStyle(Theme.textPrimary)
                    }
                }
                Spacer()
                AsyncButton {
                    do {
                        let outcome = try await p.submit(approval.change, pendingHighRisk: approval.pendingHighRisk)
                        switch outcome {
                        case .applied: model.show("Protection updated.", .success)
                        case let .pending(requiresCode, effectiveAt):
                            model.show(requiresCode
                                       ? "Request sent to \(p.partnerName). Enter their code when they share it."
                                       : "Change scheduled for \(effectiveAt.formatted(date: .abbreviated, time: .shortened)).", .info)
                        }
                        dismiss()
                    } catch {
                        model.show(error.localizedDescription, .error)
                    }
                } label: { Text(p.hasPartner ? "Send request" : "Turn off") }
                Button("Keep protection") { dismiss() }.buttonStyle(.lockedGhost)
            }
            .padding(24)
        }
        .presentationDetents([.large])
    }

    private var explanation: String {
        if p.hasPartner {
            return "\(p.partnerName) gets a one-time approval code by email. Nothing changes unless they share it with you."
        }
        return "You have no accountability partner, so this change applies straight away. Add a partner to require their approval."
    }

    private var lines: [String] {
        let c = approval.change
        var out: [String] = []
        if c.enabled == false { out.append("Turn off Adult Content Protection") }
        if c.strict == false { out.append("Turn off Strict Protection Mode") }
        if c.safeSearch == false { out.append("Turn off SafeSearch & DNS filtering") }
        if let r = c.appRatingMax { out.append("Allow apps rated \(AdultProtection.ratingLabel(r))") }
        if c.blockAppInstalls == false { out.append("Allow installing new apps") }
        if c.extraBlockedDomains != nil { out.append("Unblock websites") }
        if c.allowedDomains != nil { out.append("Always allow websites") }
        if let n = c.highRiskRemoved, n > 0 { out.append("Stop blocking \(n) high-risk app\(n == 1 ? "" : "s")") }
        if c.pinReset == true { out.append("Reset the settings PIN") }
        if c.allowlistOnly == false { out.append("Turn off approved-websites-only mode") }
        return out.isEmpty ? ["Change protection settings"] : out
    }
}

// MARK: - Open request

struct RequestCard: View {
    @Environment(AppModel.self) private var model
    let request: ProtectionRequestRow
    @State private var code = ""
    @State private var error: String?
    @State private var codeError = false
    @State private var verifying = false

    private var p: ProtectionModel { model.protection }

    var body: some View {
        Panel(highlight: Theme.accent) {
            HStack {
                Text("Pending change").eyebrow(Theme.accentInk)
                Spacer()
                Text(request.createdAt.formatted(.relative(presentation: .named)))
                    .font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
            }
            Text(request.summary).font(LType.headline).foregroundStyle(Theme.textPrimary)

            if request.awaitingCode {
                Text("Waiting for \(p.partnerName) to share the approval code from their email.")
                    .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                CodeEntryField(code: $code, error: codeError) { digits in Task { await submit(digits) } }
                    .disabled(verifying)
                if let error { Text(error).font(LType.footnote).foregroundStyle(Theme.redline) }
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Label(request.coolingOff
                          ? "Takes effect \(request.effectiveAt.formatted(.relative(presentation: .named)))"
                          : "Ready to apply",
                          systemImage: "hourglass")
                        .font(LType.callout).foregroundStyle(Theme.textSecondary)
                }
                if !request.coolingOff {
                    AsyncButton(style: .locked(.primary, compact: true)) {
                        _ = try? await p.approve(code: nil)
                    } label: { Text("Apply now") }
                }
            }
            AsyncButton(style: .locked(.ghost, compact: false)) {
                await p.cancelRequest()
                model.show("Request withdrawn. Protection stays as it is.", .success)
            } label: { Text("Withdraw request") }
        }
    }

    private func submit(_ digits: String) async {
        verifying = true
        codeError = false
        defer { verifying = false }
        do {
            let status = try await p.approve(code: digits)
            code = ""
            error = nil
            model.show(status == "applied" ? "Approved and applied." : "Approved. Applying the change…", .success)
        } catch {
            self.error = error.localizedDescription
            codeError = true
            code = ""
        }
    }
}
