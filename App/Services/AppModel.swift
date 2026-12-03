import Foundation
import FamilyControls
import Observation
import Supabase
import UIKit
import SwiftUI

struct OnboardingDraft: Codable, Equatable {
    var displayName = ""
    var partnerName = ""
    var partnerEmail = ""
    var completed = false
    /// Onboarding goals (personalisation). Optional so older drafts still decode.
    var goals: [String]?

    var selectedGoals: Set<String> {
        get { Set(goals ?? ["limit", "block", "essentials", "partner", "progress"]) }
        set { goals = Array(newValue).sorted() }
    }

    var hasPartner: Bool { !partnerName.trimmingCharacters(in: .whitespaces).isEmpty && partnerEmail.isValidEmail }
}

struct Toast: Identifiable, Equatable {
    enum Style { case info, success, error }
    let id = UUID()
    var message: String
    var style: Style = .info
}

/// Root application state and orchestration.
@Observable
@MainActor
final class AppModel {
    enum Phase: Equatable { case launching, onboarding, auth, main }

    // Navigation
    var phase: Phase = .launching
    /// Selected main tab (kept here so switching visual identity doesn't reset navigation).
    var selectedTab = "today"
    /// Loosening change awaiting the partner's approval code (see SettingsGuard.swift).
    var guardPrompt: GuardPrompt?

    /// Visual identity (Men's / Women's). Cosmetic only — never affects features.
    private(set) var identity: ThemeIdentity = ThemeIdentity.current

    // Account
    private(set) var userId: UUID?
    private(set) var email: String?
    private(set) var profile: ProfileRow?
    private(set) var partners: [PartnerRow] = []
    private(set) var serverLockouts: [LockoutRow] = []
    private(set) var challenges: [ChallengeRow] = []

    // Device
    private(set) var config = SharedStore.shared.config
    private(set) var lockState = SharedStore.shared.lockState
    private(set) var localHistory = SharedStore.shared.history
    private(set) var authorizationStatus = AuthorizationCenter.shared.authorizationStatus
    private(set) var selectionsNeedRestore = false

    var draft: OnboardingDraft {
        didSet { persistDraft() }
    }

    var toast: Toast?
    let store = StoreManager()
    let protection = ProtectionModel()

    private var authListener: Task<Void, Never>?
    private static let draftKey = "locked.onboardingDraft"
    private static let tamperKey = "locked.tamperReported"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.draftKey),
           let d = try? JSONDecoder().decode(OnboardingDraft.self, from: data) {
            draft = d
        } else {
            draft = OnboardingDraft()
        }
        store.onEntitlementChange = { [weak self] active, jws in
            Task { await self?.entitlementChanged(active: active, signedTransaction: jws) }
        }
        protection.app = self
    }

    /// Adult Content Protection is on and enforceable → account exits need partner approval.
    var protectionLocksAccount: Bool { protection.active && config.monitoringActive }

    // MARK: Derived

    var isPremium: Bool { store.hasEntitlement || (profile?.premiumActive ?? false) }
    var displayName: String { profile?.displayName ?? draft.displayName }
    var isLocked: Bool { lockState.lockout != nil }
    var activeSchedules: [BlockSchedule] { ShieldEngine.activeSchedules() }
    var partnerLimit: Int { isPremium ? AppConfig.premiumPartnerLimit : AppConfig.freePartnerLimit }
    var scheduleLimit: Int { isPremium ? AppConfig.premiumScheduleLimit : AppConfig.freeScheduleLimit }

    /// Restrictions currently in force. While true, nothing that weakens protection can be changed.
    var restrictionsActive: Bool { isLocked || lockState.focus != nil || !activeSchedules.isEmpty }

    var protectionHealthy: Bool {
        config.monitoringActive && authorizationStatus == .approved && (config.hasBlockedContent || !config.limitsEnabled)
    }

    /// Lockouts merged from server + not-yet-synced local records, newest first.
    var history: [LockoutRow] {
        var byId = Dictionary(uniqueKeysWithValues: serverLockouts.map { ($0.id, $0) })
        for r in localHistory where byId[r.id] == nil {
            byId[r.id] = LockoutRow(id: r.id, startedAt: r.startedAt, autoUnlockAt: r.autoUnlockAt,
                                    endedAt: r.endedAt, endReason: r.endReason.rawValue, stage: r.stage, partnersNotified: 0)
        }
        return byId.values.filter { $0.endedAt != nil }.sorted { $0.startedAt > $1.startedAt }
    }

    var lockoutFreeStreak: Int {
        let cal = Calendar.current
        let days = Set(history.map { cal.startOfDay(for: $0.startedAt) })
        var streak = 0
        var day = cal.startOfDay(for: .now)
        if isLocked { return 0 }
        while !days.contains(day), streak < 365 {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
            if let created = profile?.onboardingCompletedAt, day < cal.startOfDay(for: created) { break }
        }
        return streak
    }

    var lockoutsThisWeek: Int {
        let start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: .now)) ?? .now
        return history.filter { $0.startedAt >= start }.count
    }

    // MARK: Lifecycle

    func start() async {
        await store.loadProducts()
        await store.refreshEntitlements()

        let existing = try? await DB.client.auth.session
        if let existing {
            await didAuthenticate(existing)
        } else {
            phase = draft.completed ? .auth : .onboarding
        }
        listenForAuthChanges()
    }

    private func listenForAuthChanges() {
        authListener?.cancel()
        authListener = Task { [weak self] in
            for await (event, _) in DB.client.auth.authStateChanges {
                guard let self else { return }
                if event == .signedOut, self.userId != nil {
                    await self.handleSignedOut()
                }
            }
        }
    }

    /// Foreground: self-heal enforcement, retry partner email, sync, check tampering.
    func onForeground() async {
        ShieldEngine.reconcile(tolerance: 30)
        refreshLocal()
        await checkAuthorization()
        guard userId != nil else { return }

        if let l = lockState.lockout, l.codeStatus == .pending || l.codeStatus == .failed {
            await LockoutCoordinator.requestCode()
            refreshLocal()
        }
        await syncHistory()
        await refreshRemote()
        await protection.foreground()
    }

    func refreshLocal() {
        config = SharedStore.shared.config
        lockState = SharedStore.shared.lockState
        localHistory = SharedStore.shared.history
    }

    // MARK: Visual identity

    /// Switches the visual identity everywhere (app, shields, reports) without touching data.
    func setIdentity(_ newValue: ThemeIdentity, syncToAccount: Bool = true) {
        guard newValue != identity else { return }
        ThemeIdentity.current = newValue
        withAnimation(Motion.smooth) { identity = newValue }
        guard phase == .main else { return }
        applyAppIcon()
        if syncToAccount {
            Task { await saveProfile(ProfileUpdate(themeIdentity: newValue.rawValue)) }
        }
    }

    /// Matches the Home Screen icon to the identity (iOS shows a brief confirmation).
    func applyAppIcon() {
        let app = UIApplication.shared
        guard app.supportsAlternateIcons, app.alternateIconName != identity.appIconName else { return }
        app.setAlternateIconName(identity.appIconName) { error in
            if let error { print("LOCKED: icon change failed \(error)") }
        }
    }

    // MARK: Onboarding & auth

    /// Sign-up is the default after onboarding; sign-in when coming from the welcome screen.
    var prefersSignIn = false

    func completeOnboarding() {
        draft.completed = true
        prefersSignIn = false
        phase = .auth
    }

    func goToSignIn() {
        prefersSignIn = true
        phase = .auth
    }

    func leaveAuth() {
        phase = .onboarding
    }

    func restartOnboarding() {
        draft.completed = false
        phase = .onboarding
    }

    func didAuthenticate(_ session: Session) async {
        userId = session.user.id
        email = session.user.email

        do {
            try await registerDeviceIfNeeded()
            var profile = try await fetchProfile()

            if profile.onboardingCompletedAt == nil && draft.completed {
                profile = try await uploadOnboarding(profile)
            } else {
                await restoreFromServer(profile)
            }
            self.profile = profile
            // The account remembers the chosen identity across devices and reinstalls.
            if let saved = profile.themeIdentity.flatMap(ThemeIdentity.init(rawValue:)), saved != identity {
                if profile.onboardingCompletedAt != nil && !draft.completed {
                    setIdentity(saved, syncToAccount: false)
                } else {
                    await saveProfile(ProfileUpdate(themeIdentity: identity.rawValue))
                }
            }
            await refreshRemote()
            phase = .main
            applyAppIcon()
            await activateProtection()
            await syncPremiumIfNeeded()
            _ = await LocalNotifier.requestAuthorization()
        } catch {
            show("Couldn't load your account. \(error.localizedDescription)", .error)
            phase = .main
        }
    }

    private func registerDeviceIfNeeded() async throws {
        guard SharedKeychain.get(.deviceKey) == nil else { return }
        let token = try await DB.accessToken()
        let res: RegisterDeviceResponse = try await BackendClient.shared.post(
            "register-device",
            body: RegisterDeviceRequest(deviceId: SharedStore.shared.deviceId, deviceName: UIDevice.current.name),
            auth: .bearer(token)
        )
        SharedKeychain.set(res.deviceKey, for: .deviceKey)
    }

    private func fetchProfile() async throws -> ProfileRow {
        guard let uid = userId else { throw URLError(.userAuthenticationRequired) }
        return try await DB.client.from("profiles").select().eq("id", value: uid.uuidString).single().execute().value
    }

    /// Saves the pre-account onboarding choices to the new account.
    private func uploadOnboarding(_ profile: ProfileRow) async throws -> ProfileRow {
        guard let uid = userId else { return profile }
        let name = draft.displayName.trimmingCharacters(in: .whitespaces)
        let update = ProfileUpdate(
            displayName: name.isEmpty ? nil : name,
            dailyLimitMinutes: config.dailyLimitMinutes,
            relockAllowanceMinutes: config.relockAllowanceMinutes,
            timezone: TimeZone.current.identifier,
            onboardingCompletedAt: .now,
            themeIdentity: identity.rawValue
        )
        let updated: ProfileRow = try await DB.client.from("profiles").update(update)
            .eq("id", value: uid.uuidString).select().single().execute().value

        if draft.hasPartner {
            try? await addPartner(name: draft.partnerName, email: draft.partnerEmail, silent: true)
        }
        for schedule in config.schedules {
            try? await DB.client.from("schedules").insert(ScheduleRow(schedule, userId: uid)).execute()
        }
        await uploadSelections()
        return updated
    }

    /// Returning user on this device: pull server preferences into the local config.
    private func restoreFromServer(_ profile: ProfileRow) async {
        guard let uid = userId else { return }
        let schedules: [ScheduleRow] = (try? await DB.client.from("schedules").select()
            .eq("user_id", value: uid.uuidString).execute().value) ?? []
        let deviceRows: [DeviceConfigRow] = (try? await DB.client.from("device_configs").select()
            .eq("user_id", value: uid.uuidString)
            .eq("device_id", value: SharedStore.shared.deviceId).execute().value) ?? []

        updateConfig { c in
            c.dailyLimitMinutes = profile.dailyLimitMinutes
            c.relockAllowanceMinutes = profile.relockAllowanceMinutes
            c.strictMode = profile.strictMode
            c.blockedDomains = profile.blockedDomains
            c.schedules = schedules.map(\.schedule)
            if !c.hasBlockedContent, let row = deviceRows.first {
                if let s = SelectionCoder.decode(row.socialSelection) { c.socialSelection = s }
                if let e = SelectionCoder.decode(row.essentialSelection) { c.essentialSelection = e }
            }
        }
        selectionsNeedRestore = !config.hasBlockedContent
        if config.hasBlockedContent { await uploadSelections() }
    }

    func refreshRemote() async {
        guard let uid = userId else { return }
        async let profileTask = Self.load { try await DB.client.from("profiles").select()
            .eq("id", value: uid.uuidString).single().execute().value as ProfileRow }
        async let partnersTask = Self.load { try await DB.client.from("partners").select()
            .eq("user_id", value: uid.uuidString).order("created_at").execute().value as [PartnerRow] }
        async let lockoutsTask = Self.load { try await DB.client.from("lockouts").select()
            .eq("user_id", value: uid.uuidString).order("started_at", ascending: false).limit(200).execute().value as [LockoutRow] }
        async let challengesTask = Self.load { try await DB.client.from("challenges").select()
            .eq("user_id", value: uid.uuidString).order("created_at", ascending: false).execute().value as [ChallengeRow] }

        let (loadedProfile, loadedPartners, loadedLockouts, loadedChallenges) =
            await (profileTask, partnersTask, lockoutsTask, challengesTask)
        if let loadedProfile { profile = loadedProfile }
        if let loadedPartners { partners = loadedPartners }
        if let loadedLockouts { serverLockouts = loadedLockouts }
        if let loadedChallenges { challenges = loadedChallenges }

        let notifiable = partners.filter { !$0.isDeclined }
        let premium = isPremium
        updateConfig { c in
            c.partnerCount = notifiable.count
            c.primaryPartnerName = notifiable.first?.name
            c.isPremium = premium
            if !premium { c.strictMode = false }
        }
        await evaluateChallenges()
        await protection.refresh()
    }

    /// Runs a request, logging and swallowing failures (used for parallel refreshes).
    nonisolated private static func load<T>(_ op: @Sendable () async throws -> T) async -> T? {
        do { return try await op() } catch {
            print("LOCKED: refresh failed \(error)")
            return nil
        }
    }

    func signOut() async {
        guard !isLocked else { show("You can't sign out during a lockout.", .error); return }
        guard !protectionLocksAccount else {
            show("Turn off Adult Content Protection first — it needs your partner's approval.", .error)
            return
        }
        try? await DB.client.auth.signOut()
        await handleSignedOut()
    }

    private func handleSignedOut() async {
        ActivityScheduler.stopAll()
        ShieldEngine.clearAll()
        SharedKeychain.set(nil, for: .deviceKey)
        SharedStore.shared.resetAll()
        protection.reset()
        userId = nil; email = nil; profile = nil
        partners = []; serverLockouts = []; challenges = []
        draft = OnboardingDraft()
        refreshLocal()
        phase = .onboarding
    }

    /// Always available (App Store Guideline 5.1.1(v)). The server emails partners
    /// before deleting, so accountability is kept.
    func deleteAccount() async throws {
        let token = try await DB.accessToken()
        let _: DeletedResponse = try await BackendClient.shared.post("delete-account", body: EmptyRequest(), auth: .bearer(token))
        try? await DB.client.auth.signOut()
        await handleSignedOut()
    }

    // MARK: Protection

    /// Sends Sign in with Apple's one-time code so the token can be revoked on deletion.
    func registerAppleAuthorizationCode(_ code: String) {
        Task {
            guard let token = try? await DB.accessToken() else { return }
            let _: AppleTokenResponse? = try? await BackendClient.shared.post(
                "apple-token", body: AppleTokenRequest(authorizationCode: code), auth: .bearer(token))
        }
    }

    func requestScreenTimeAuthorization() async -> Bool {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        } catch {
            print("LOCKED: authorization failed \(error)")
        }
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
        return authorizationStatus == .approved
    }

    func activateProtection() async {
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
        guard authorizationStatus == .approved else { return }
        updateConfig { $0.monitoringActive = true }
        UserDefaults.standard.set(false, forKey: Self.tamperKey)
        var state = SharedStore.shared.lockState
        if LockoutCoordinator.rollDayIfNeeded(&state) { refreshLocal() }
        SharedStore.shared.lockState = state
        ActivityScheduler.startAll()
        ShieldEngine.reconcile()
        refreshLocal()
    }

    private func checkAuthorization() async {
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
        guard config.monitoringActive, authorizationStatus != .approved else { return }
        // Screen Time access was removed in Settings → tell the partner once.
        if !UserDefaults.standard.bool(forKey: Self.tamperKey) {
            UserDefaults.standard.set(true, forKey: Self.tamperKey)
            await BackendClient.shared.reportTamper("authorization_revoked")
        }
    }

    func reenableProtection() async {
        if await requestScreenTimeAuthorization() {
            await activateProtection()
            show("Protection restored.", .success)
        }
    }

    // MARK: Lockout

    func submitUnlockCode(_ code: String) async throws {
        try await LockoutCoordinator.submitCode(code)
        refreshLocal()
        LocalNotifier.cancel([LocalNotifier.ID.locked])
        await refreshRemote()
    }

    func resendUnlockCode() async {
        let result = await LockoutCoordinator.requestCode(resend: lockState.lockout?.codeStatus == .sent)
        refreshLocal()
        switch result {
        case .success(.sent): show("Code sent to \(config.primaryPartnerName ?? "your partner").", .success)
        case .success(.noPartner): show("Add an accountability partner to unlock early.", .info)
        case .success: break
        case let .failure(error): show(error.localizedDescription, .error)
        }
    }

    private func syncHistory() async {
        let pending = SharedStore.shared.history.filter { !$0.synced && $0.endReason == .timeout }
        guard !pending.isEmpty else { return }
        var done = Set<UUID>()
        for r in pending {
            do {
                try await DB.client.rpc("record_lockout_timeout", params: RecordTimeoutParams(
                    p_id: r.id, p_device_id: SharedStore.shared.deviceId, p_stage: r.stage,
                    p_started_at: r.startedAt, p_auto_unlock_at: r.autoUnlockAt
                )).execute()
                done.insert(r.id)
            } catch {
                print("LOCKED: history sync failed \(error)")
            }
        }
        SharedStore.shared.markSynced(done)
        refreshLocal()
    }

    // MARK: Settings

    func updateConfig(_ mutate: (inout LockedConfig) -> Void) {
        SharedStore.shared.updateConfig(mutate)
        config = SharedStore.shared.config
    }

    func setSelections(social: FamilyActivitySelection? = nil, essential: FamilyActivitySelection? = nil) async {
        guard !restrictionsActive else { show("Apps can't be changed while restrictions are active.", .error); return }
        let cur = config
        var loosen: [String] = []
        var tighten: [String] = []
        if let social {
            let removed = cur.socialSelection.applicationTokens.subtracting(social.applicationTokens).count
                + cur.socialSelection.categoryTokens.subtracting(social.categoryTokens).count
                + cur.socialSelection.webDomainTokens.subtracting(social.webDomainTokens).count
            let added = social.applicationTokens.subtracting(cur.socialSelection.applicationTokens).count
                + social.categoryTokens.subtracting(cur.socialSelection.categoryTokens).count
                + social.webDomainTokens.subtracting(cur.socialSelection.webDomainTokens).count
            if removed > 0 { loosen.append("Stop limiting \(plural(removed, "app"))") }
            if added > 0 { tighten.append("Started limiting \(plural(added, "more app"))") }
        }
        if let essential {
            let added = essential.applicationTokens.subtracting(cur.essentialSelection.applicationTokens).count
                + essential.categoryTokens.subtracting(cur.essentialSelection.categoryTokens).count
            let removed = cur.essentialSelection.applicationTokens.subtracting(essential.applicationTokens).count
                + cur.essentialSelection.categoryTokens.subtracting(essential.categoryTokens).count
            if added > 0 { loosen.append("Make \(plural(added, "more app")) always available") }
            if removed > 0 { tighten.append("Removed \(plural(removed, "app")) from always-available") }
        }
        if loosen.isEmpty {
            await commitSelections(social: social, essential: essential)
            notifyPartners(tighten)
        } else {
            await guarded("apps", loosen + tighten) { [weak self] in
                await self?.commitSelections(social: social, essential: essential)
                self?.show("Apps updated.", .success)
            }
        }
    }

    private func commitSelections(social: FamilyActivitySelection?, essential: FamilyActivitySelection?) async {
        updateConfig { c in
            if let social { c.socialSelection = social }
            if let essential { c.essentialSelection = essential }
        }
        selectionsNeedRestore = !config.hasBlockedContent
        if userId != nil {
            ActivityScheduler.startAll()
            ShieldEngine.reconcile()
            await uploadSelections()
        }
    }

    private func uploadSelections() async {
        guard let uid = userId else { return }
        let row = DeviceConfigRow(
            userId: uid, deviceId: SharedStore.shared.deviceId,
            socialSelection: SelectionCoder.encode(config.socialSelection),
            essentialSelection: SelectionCoder.encode(config.essentialSelection)
        )
        try? await DB.client.from("device_configs").upsert(row).execute()
    }

    /// Decreases apply immediately (partner notified). Increases need the partner's
    /// approval code; without a partner they apply straight away.
    func setDailyLimit(_ minutes: Int) async {
        let current = config.dailyLimitMinutes
        if minutes <= current {
            updateConfig { $0.dailyLimitMinutes = minutes; $0.pendingLimit = nil }
            ActivityScheduler.startDaily(config)
            show("Daily limit set to \(minutes) min.", .success)
            await saveProfile(ProfileUpdate(dailyLimitMinutes: minutes))
            if minutes < current { notifyPartners(["Lowered daily limit from \(current) to \(minutes) min"]) }
            return
        }
        // No waiting period: with a partner the raise needs their code, otherwise it applies now.
        await guarded("limit", ["Raise daily limit from \(current) to \(minutes) min"]) { [weak self] in
            guard let self else { return }
            self.updateConfig { $0.dailyLimitMinutes = minutes; $0.pendingLimit = nil }
            ActivityScheduler.startDaily(self.config)
            self.show("Daily limit raised to \(minutes) min.", .success)
            await self.saveProfile(ProfileUpdate(dailyLimitMinutes: minutes))
        }
    }

    func setRelockAllowance(_ minutes: Int) async {
        guard !restrictionsActive else { return }
        let current = config.relockAllowanceMinutes
        let commit: @MainActor () async -> Void = { [weak self] in
            guard let self else { return }
            self.updateConfig { $0.relockAllowanceMinutes = minutes }
            ActivityScheduler.startDaily(self.config)
            await self.saveProfile(ProfileUpdate(relockAllowanceMinutes: minutes))
        }
        if minutes > current {
            await guarded("relock", ["Allow \(minutes) min after an unlock (was \(current) min)"], apply: commit)
        } else {
            await commit()
            if minutes < current { notifyPartners(["Shortened time after an unlock to \(minutes) min"]) }
        }
    }

    /// Turns the daily scrolling limit on or off. Turning it on applies at once and
    /// tells partners; turning it off is loosening, so it needs partner approval.
    func setDailyLimitEnabled(_ on: Bool) async {
        guard on != config.limitsEnabled else { return }
        let commit: @MainActor () async -> Void = { [weak self] in
            guard let self else { return }
            self.updateConfig { $0.dailyLimitOff = on ? nil : true }
            if !on { ActivityScheduler.stopLockoutTimer() }
            await self.activateProtection()
        }
        if on {
            await commit()
            selectionsNeedRestore = !config.hasBlockedContent
            notifyPartners(["Turned the daily scrolling limit back on (\(config.dailyLimitMinutes) min a day)"])
        } else {
            await guarded("limit", ["Turn off the daily scrolling limit",
                                    "Apps won't lock after too much scrolling. Content Protection stays on."],
                          apply: commit)
        }
    }

    func setStrictMode(_ on: Bool) async {
        guard isPremium else { return }
        if !on && restrictionsActive {
            show("Strict Lockouts can't be turned off while restrictions are active.", .error)
            return
        }
        let commit: @MainActor () async -> Void = { [weak self] in
            guard let self else { return }
            self.updateConfig { $0.strictMode = on }
            ShieldEngine.reconcile()
            await self.saveProfile(ProfileUpdate(strictMode: on))
        }
        if on {
            await commit()
            notifyPartners(["Turned on Strict Lockouts"])
        } else {
            await guarded("strict", ["Turn off Strict Lockouts"], apply: commit)
        }
    }

    func setBlockedDomains(_ domains: [String]) async {
        guard isPremium else { return }
        let removed = Set(config.blockedDomains).subtracting(domains)
        let added = Set(domains).subtracting(config.blockedDomains)
        let commit: @MainActor () async -> Void = { [weak self] in
            guard let self else { return }
            self.updateConfig { $0.blockedDomains = domains }
            ShieldEngine.reconcile()
            await self.saveProfile(ProfileUpdate(blockedDomains: domains))
        }
        if removed.isEmpty {
            await commit()
            if !added.isEmpty { notifyPartners(["Blocked \(added.sorted().joined(separator: ", "))"]) }
        } else {
            await guarded("domains", ["Unblock \(removed.sorted().joined(separator: ", "))"], apply: commit)
        }
    }

    func setDisplayName(_ name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        await saveProfile(ProfileUpdate(displayName: trimmed))
    }

    private func saveProfile(_ update: ProfileUpdate) async {
        guard let uid = userId else { return }
        do {
            profile = try await DB.client.from("profiles").update(update)
                .eq("id", value: uid.uuidString).select().single().execute().value
        } catch {
            show(serverMessage(error), .error)
        }
    }

    // MARK: Partners

    func addPartner(name: String, email: String, silent: Bool = false) async throws {
        guard let uid = userId else { return }
        let insert = PartnerInsert(userId: uid, name: name.trimmingCharacters(in: .whitespaces),
                                   email: email.trimmingCharacters(in: .whitespaces).lowercased())
        do {
            let row: PartnerRow = try await DB.client.from("partners").insert(insert).select().single().execute().value
            partners.append(row)
            try? await invite(row, silent: true)
            if !silent { show("Invitation sent to \(row.name).", .success) }
            await refreshRemote()
        } catch {
            throw AppError(serverMessage(error))
        }
    }

    func invite(_ partner: PartnerRow, silent: Bool = false) async throws {
        let token = try await DB.accessToken()
        let _: SentResponse = try await BackendClient.shared.post("invite-partner", body: InvitePartnerRequest(partnerId: partner.id), auth: .bearer(token))
        if !silent { show("Invitation re-sent to \(partner.name).", .success) }
    }

    func removePartner(_ partner: PartnerRow) async {
        guard !isLocked else { show("Partners can't be removed during a lockout.", .error); return }
        let others = partners.filter { $0.id != partner.id && !$0.isDeclined }
        guard !(protectionLocksAccount && others.isEmpty) else {
            show("Your partner approves protection changes. Add another partner before removing \(partner.name).", .error)
            return
        }
        await guarded("partner", ["Remove \(partner.name) as accountability partner"]) { [weak self] in
            guard let self else { return }
            do {
                try await DB.client.from("partners").delete().eq("id", value: partner.id.uuidString).execute()
                self.partners.removeAll { $0.id == partner.id }
                await self.refreshRemote()
                self.show("\(partner.name) was removed.", .success)
            } catch {
                self.show(self.serverMessage(error), .error)
            }
        }
    }

    // MARK: Schedules

    func saveSchedule(_ schedule: BlockSchedule) async throws {
        guard schedule.durationMinutes >= 15 else { throw AppError("Schedules must be at least 15 minutes long.") }
        let isExisting = config.schedules.contains { $0.id == schedule.id }
        if isExisting, restrictionsActive {
            throw AppError("Schedules can't be edited while restrictions are active.")
        }
        if isExisting {
            await guarded("schedule", ["Change the “\(schedule.name)” schedule"]) { [weak self] in
                do { try await self?.commitSchedule(schedule) } catch { self?.show(error.localizedDescription, .error) }
            }
        } else {
            try await commitSchedule(schedule)
            notifyPartners(["Added the “\(schedule.name)” schedule"])
        }
    }

    private func commitSchedule(_ schedule: BlockSchedule) async throws {
        if let uid = userId {
            do {
                try await DB.client.from("schedules").upsert(ScheduleRow(schedule, userId: uid)).execute()
            } catch {
                throw AppError(serverMessage(error))
            }
        }
        updateConfig { c in
            if let i = c.schedules.firstIndex(where: { $0.id == schedule.id }) { c.schedules[i] = schedule }
            else { c.schedules.append(schedule) }
        }
        ActivityScheduler.syncSchedules(config)
        ShieldEngine.reconcile()
    }

    func deleteSchedule(_ schedule: BlockSchedule) async {
        guard !(schedule.isActive(at: .now) || (config.strictActive && restrictionsActive)) else {
            show("An active schedule can't be removed.", .error)
            return
        }
        await guarded("schedule", ["Delete the “\(schedule.name)” schedule"]) { [weak self] in
            guard let self else { return }
            if self.userId != nil {
                try? await DB.client.from("schedules").delete().eq("id", value: schedule.id.uuidString).execute()
            }
            self.updateConfig { $0.schedules.removeAll { $0.id == schedule.id } }
            ActivityScheduler.syncSchedules(self.config)
            ShieldEngine.reconcile()
        }
    }

    // MARK: Focus Mode (Premium)

    func startFocus(minutes: Int) {
        guard isPremium, minutes >= 15 else { return }
        let now = Date.now
        let session = FocusSession(startedAt: now, endsAt: now.addingTimeInterval(TimeInterval(minutes * 60)))
        SharedStore.shared.updateLockState { $0.focus = session }
        ActivityScheduler.startFocusTimer(from: now, until: session.endsAt)
        ShieldEngine.reconcile()
        refreshLocal()
    }

    func endFocusEarly() {
        guard !config.strictActive else { show("Strict Lockouts: Focus sessions can't be ended early.", .error); return }
        Task {
            await guarded("focus", ["End a Focus session early"]) { [weak self] in
                SharedStore.shared.updateLockState { $0.focus = nil }
                ActivityScheduler.stopFocusTimer()
                ShieldEngine.reconcile()
                self?.refreshLocal()
            }
        }
    }

    // MARK: Challenges (Premium)

    func createChallenge(title: String, kind: String, targetMinutes: Int?, days: Int) async throws {
        guard let uid = userId else { return }
        let insert = ChallengeInsert(userId: uid, title: title, kind: kind, targetMinutes: targetMinutes,
                                     durationDays: days, startDate: DayKey.today)
        do {
            try await DB.client.from("challenges").insert(insert).execute()
        } catch {
            throw AppError(serverMessage(error))
        }
        if let target = targetMinutes, target < config.dailyLimitMinutes {
            await setDailyLimit(target)
        }
        await refreshRemote()
    }

    func abandonChallenge(_ c: ChallengeRow) async {
        try? await DB.client.from("challenges").update(["status": "abandoned"]).eq("id", value: c.id.uuidString).execute()
        await refreshRemote()
    }

    func progress(for c: ChallengeRow) -> ChallengeProgress {
        ChallengeProgress(challenge: c, history: history)
    }

    private func evaluateChallenges() async {
        for c in challenges where c.status == "active" {
            let p = progress(for: c)
            let newStatus: String? = p.failed ? "failed" : (p.completed ? "completed" : nil)
            if let newStatus {
                try? await DB.client.from("challenges").update(["status": newStatus]).eq("id", value: c.id.uuidString).execute()
                if let i = challenges.firstIndex(where: { $0.id == c.id }) { challenges[i].status = newStatus }
            }
        }
    }

    // MARK: Premium

    private func entitlementChanged(active: Bool, signedTransaction: String?) async {
        updateConfig { $0.isPremium = active || (profile?.premiumActive ?? false) }
        ActivityScheduler.startAll()
        ShieldEngine.reconcile()
        if active, let jws = signedTransaction { await syncEntitlement(jws) }
    }

    /// Restore from Settings or the paywall: re-reads Apple entitlements and always
    /// re-confirms them with the server, even when nothing changed on the device.
    func restorePurchases() async throws {
        try await store.restore()
        if let jws = store.latestSignedTransaction { await syncEntitlement(jws) }
    }

    private func syncPremiumIfNeeded() async {
        guard store.hasEntitlement, !(profile?.premiumActive ?? false), let jws = store.latestSignedTransaction else { return }
        await syncEntitlement(jws)
    }

    private func syncEntitlement(_ jws: String) async {
        guard userId != nil, let token = try? await DB.accessToken() else { return }
        do {
            let _: SyncEntitlementResponse = try await BackendClient.shared.post(
                "sync-entitlement", body: SyncEntitlementRequest(signedTransaction: jws), auth: .bearer(token))
        } catch {
            print("LOCKED: entitlement sync failed \(error)")
            show("Premium couldn't be confirmed with the server: \(error.localizedDescription) Tap Restore purchases to retry.", .error)
        }
        await refreshRemote()
    }

    // MARK: Feedback

    func show(_ message: String, _ style: Toast.Style = .info) {
        toast = Toast(message: message, style: style)
    }

    private func serverMessage(_ error: Error) -> String {
        if let e = error as? PostgrestError { return e.message }
        return error.localizedDescription
    }

    private func persistDraft() {
        if let data = try? JSONEncoder().encode(draft) {
            UserDefaults.standard.set(data, forKey: Self.draftKey)
        }
    }
}

struct AppError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Day-by-day challenge evaluation. A day counts when no lockout occurred
/// (or for "No Shortcuts", when no lockout was ended early with a code).
struct ChallengeProgress {
    let challenge: ChallengeRow
    let dayResults: [Bool?] // nil = future/today pending

    init(challenge: ChallengeRow, history: [LockoutRow]) {
        self.challenge = challenge
        let cal = Calendar.current
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let start = formatter.date(from: challenge.startDate).map { cal.startOfDay(for: $0) } ?? cal.startOfDay(for: .now)
        let today = cal.startOfDay(for: .now)

        var results: [Bool?] = []
        for i in 0..<challenge.durationDays {
            guard let day = cal.date(byAdding: .day, value: i, to: start) else { results.append(nil); continue }
            let dayLockouts = history.filter { cal.isDate($0.startedAt, inSameDayAs: day) }
            let failedDay = challenge.kind == "strict"
                ? dayLockouts.contains { $0.endReason == "code" }
                : !dayLockouts.isEmpty
            if failedDay { results.append(false) }
            else if day < today { results.append(true) }
            else { results.append(nil) }
        }
        dayResults = results
    }

    var succeededDays: Int { dayResults.filter { $0 == true }.count }
    var failed: Bool { dayResults.contains { $0 == false } }
    var completed: Bool { !failed && succeededDays == challenge.durationDays }
    var fraction: Double { Double(succeededDays) / Double(max(1, challenge.durationDays)) }
}

extension String {
    var isValidEmail: Bool {
        let pattern = #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#
        return range(of: pattern, options: .regularExpression) != nil
    }
}
