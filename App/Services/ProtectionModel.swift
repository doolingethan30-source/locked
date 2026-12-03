import Foundation
import FamilyControls
import Observation
import Supabase

// MARK: - Rows & payloads

struct ProtectionRow: Codable, Equatable {
    var enabled: Bool
    var strict: Bool
    var safeSearch: Bool
    var appRatingMax: Int
    var blockAppInstalls: Bool
    var extraBlockedDomains: [String]
    var allowedDomains: [String]
    var allowlistOnly: Bool?
    var highRiskCount: Int
    var pinHolder: String?

    static let columns = "enabled,strict,safe_search,app_rating_max,block_app_installs,extra_blocked_domains,allowed_domains,allowlist_only,high_risk_count,pin_holder"

    enum CodingKeys: String, CodingKey {
        case enabled, strict
        case safeSearch = "safe_search"
        case appRatingMax = "app_rating_max"
        case blockAppInstalls = "block_app_installs"
        case extraBlockedDomains = "extra_blocked_domains"
        case allowedDomains = "allowed_domains"
        case allowlistOnly = "allowlist_only"
        case highRiskCount = "high_risk_count"
        case pinHolder = "pin_holder"
    }
}

struct ProtectionChange: Codable, Equatable {
    var enabled: Bool?
    var strict: Bool?
    var safeSearch: Bool?
    var appRatingMax: Int?
    var blockAppInstalls: Bool?
    var extraBlockedDomains: [String]?
    var allowedDomains: [String]?
    var highRiskCount: Int?
    var highRiskRemoved: Int?
    var pinReset: Bool?
    var allowlistOnly: Bool?

    enum CodingKeys: String, CodingKey {
        case enabled, strict
        case safeSearch = "safe_search"
        case appRatingMax = "app_rating_max"
        case blockAppInstalls = "block_app_installs"
        case extraBlockedDomains = "extra_blocked_domains"
        case allowedDomains = "allowed_domains"
        case highRiskCount = "high_risk_count"
        case highRiskRemoved = "high_risk_removed"
        case pinReset = "pin_reset"
        case allowlistOnly = "allowlist_only"
    }
}

struct ProtectionRequestRow: Codable, Identifiable, Equatable {
    var id: UUID
    var change: ProtectionChange
    var summary: String
    var requiresCode: Bool
    var status: String
    var effectiveAt: Date
    var expiresAt: Date
    var approvedAt: Date?
    var createdAt: Date

    static let columns = "id,change,summary,requires_code,status,effective_at,expires_at,approved_at,created_at"

    var isOpen: Bool { status == "pending" || status == "approved" }
    var awaitingCode: Bool { requiresCode && status == "pending" }
    var coolingOff: Bool { effectiveAt > .now }

    enum CodingKeys: String, CodingKey {
        case id, change, summary, status
        case requiresCode = "requires_code"
        case effectiveAt = "effective_at"
        case expiresAt = "expires_at"
        case approvedAt = "approved_at"
        case createdAt = "created_at"
    }
}

struct ProtectionEventRow: Codable, Identifiable, Equatable {
    var id: UUID
    var kind: String
    var detail: String?
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, kind, detail
        case createdAt = "created_at"
    }
}

private struct BlocklistRow: Decodable { let domain: String }

private struct UpdateRequest: Encodable { let action: String; let change: ProtectionChange?; var signedTransaction: String? = nil }
private struct UpdateResponse: Decodable {
    let status: String
    let requestId: String?
    let requiresCode: Bool?
    let effectiveAt: Date?
}
private struct ApproveRequest: Encodable { let requestId: UUID; let code: String? }
private struct ApproveResponse: Decodable { let status: String; let effectiveAt: Date? }
private struct PinRequest: Encodable { let action: String; let pin: String?; let currentPin: String?; var signedTransaction: String? = nil }
private struct PinResponse: Decodable { let ok: Bool }

// MARK: - Model

/// Adult Content Protection state and actions. Settings are server-authoritative;
/// the device mirrors them into the App Group config so the shield engine and
/// extensions can enforce them.
@Observable
@MainActor
final class ProtectionModel {
    enum SubmitOutcome: Equatable {
        case applied
        case pending(requiresCode: Bool, effectiveAt: Date)
    }

    weak var app: AppModel?

    private(set) var server: ProtectionRow?
    private(set) var loadError: String?
    private(set) var request: ProtectionRequestRow?
    private(set) var events: [ProtectionEventRow] = []
    private(set) var dns: DNSProtection.Status = .notInstalled
    private(set) var unlockedUntil: Date?

    private static let pendingHighRiskKey = "locked.pendingHighRisk"
    private static let dnsWasActiveKey = "locked.dnsWasActive"
    private static let introSeenKey = "locked.protectionIntroSeen"

    // MARK: Derived

    var local: AdultProtection { SharedStore.shared.config.adult ?? AdultProtection() }
    var available: Bool { app?.isPremium ?? false }
    var active: Bool { available && (server?.enabled ?? true) }
    var strict: Bool { server?.strict ?? false }
    var pinSet: Bool { server?.pinHolder != nil }
    var pinHeldByPartner: Bool { server?.pinHolder == "partner" }
    var isUnlocked: Bool { !pinSet || (unlockedUntil ?? .distantPast) > .now }
    var partnerName: String { app?.config.primaryPartnerName ?? "your partner" }
    var hasPartner: Bool { (app?.config.partnerCount ?? 0) > 0 }
    var openRequest: ProtectionRequestRow? { request?.isOpen == true ? request : nil }
    var domainCount: Int {
        Set(local.extraBlockedDomains + local.remoteDomains + AdultBlocklist.seed).subtracting(local.allowedDomains).count
    }
    var needsDNSSetup: Bool { active && (server?.safeSearch ?? true) && dns != .active }
    var shouldShowIntro: Bool { available && !UserDefaults.standard.bool(forKey: Self.introSeenKey) }

    func markIntroSeen() { UserDefaults.standard.set(true, forKey: Self.introSeenKey) }

    // MARK: Sync

    func refresh() async {
        guard let uid = app?.userId else {
            if server == nil { loadError = "You're not signed in on this device. Sign out and back in, then try again." }
            return
        }
        let id = uid.uuidString
        do {
            let rows: [ProtectionRow] = try await DB.client.from("protection_settings").select(ProtectionRow.columns)
                .eq("user_id", value: id).limit(1).execute().value
            if let row = rows.first {
                server = row
                loadError = nil
            } else if server == nil {
                loadError = "Your protection settings weren't found on the server. Pull to retry, or contact support."
            }
        } catch {
            print("LOCKED: protection settings fetch failed \(error)")
            if server == nil { loadError = "Couldn't load Content Protection: \(error.localizedDescription)" }
        }
        let requests: [ProtectionRequestRow] = (try? await DB.client.from("protection_change_requests")
            .select(ProtectionRequestRow.columns).eq("user_id", value: id)
            .order("created_at", ascending: false).limit(1).execute().value) ?? []
        request = requests.first
        events = (try? await DB.client.from("protection_events").select("id,kind,detail,created_at")
            .eq("user_id", value: id).order("created_at", ascending: false).limit(30).execute().value) ?? []
        let blocklist: [BlocklistRow] = (try? await DB.client.from("blocklist_domains").select("domain")
            .eq("category", value: "adult").order("priority").limit(5000).execute().value) ?? []

        mirrorToDevice(remoteDomains: blocklist.isEmpty ? nil : blocklist.map(\.domain))
        await finalizeIfReady()
    }

    /// Foreground checks: DNS health (alerting partners if it was switched off) and request finalisation.
    func foreground() async {
        dns = await DNSProtection.status()
        let defaults = UserDefaults.standard
        if dns == .active {
            defaults.set(true, forKey: Self.dnsWasActiveKey)
        } else if active, server?.safeSearch == true, defaults.bool(forKey: Self.dnsWasActiveKey) {
            defaults.set(false, forKey: Self.dnsWasActiveKey)
            await BackendClient.shared.reportTamper("dns_disabled")
        }
        await finalizeIfReady()
    }

    private func mirrorToDevice(remoteDomains: [String]?) {
        guard let s = server else { return }
        app?.updateConfig { c in
            var p = c.adult ?? AdultProtection()
            p.enabled = s.enabled
            p.strict = s.strict
            p.safeSearch = s.safeSearch
            p.appRatingMax = s.appRatingMax
            p.blockAppInstalls = s.blockAppInstalls
            p.extraBlockedDomains = s.extraBlockedDomains
            p.allowedDomains = s.allowedDomains
            p.allowlistOnly = s.allowlistOnly ?? false
            p.pinHolder = s.pinHolder
            if let remoteDomains { p.remoteDomains = remoteDomains }
            c.adult = p
        }
        ShieldEngine.reconcile()
        Task { await syncDNS() }
    }

    /// Keeps the DNS profile in line with settings (level follows Strict Mode).
    private func syncDNS() async {
        guard let s = server, available else { return }
        if s.enabled && s.safeSearch {
            if dns != .notInstalled { try? await DNSProtection.install(.adult) }
        } else {
            try? await DNSProtection.remove()
        }
        dns = await DNSProtection.status()
    }

    private func finalizeIfReady() async {
        guard let r = request, r.isOpen, !r.awaitingCode, !r.coolingOff else { return }
        _ = try? await approve(code: nil)
    }

    // MARK: Changes

    /// Client-side mirror of the server's weakening rules (for UX only; the server decides).
    func weakens(_ c: ProtectionChange) -> Bool {
        guard let s = server else { return false }
        if c.enabled == false && s.enabled { return true }
        if c.strict == false && s.strict { return true }
        if c.safeSearch == false && s.safeSearch { return true }
        if let r = c.appRatingMax, r > s.appRatingMax { return true }
        if c.blockAppInstalls == false && s.blockAppInstalls { return true }
        if let list = c.extraBlockedDomains, !Set(s.extraBlockedDomains).isSubset(of: Set(list)) { return true }
        if let list = c.allowedDomains, !Set(list).isSubset(of: Set(s.allowedDomains)) { return true }
        if (c.highRiskRemoved ?? 0) > 0 { return true }
        if c.pinReset == true && pinSet { return true }
        if c.allowlistOnly == false && (s.allowlistOnly ?? false) { return true }
        return false
    }

    @discardableResult
    func submit(_ change: ProtectionChange, pendingHighRisk: FamilyActivitySelection? = nil) async throws -> SubmitOutcome {
        let token = try await DB.accessToken()
        let res: UpdateResponse = try await BackendClient.shared.post(
            "protection-update", body: UpdateRequest(action: "change", change: change, signedTransaction: app?.store.latestSignedTransaction), auth: .bearer(token))
        if res.status == "applied" {
            if let pendingHighRisk { applyHighRisk(pendingHighRisk) }
            await refresh()
            return .applied
        }
        if let pendingHighRisk, let id = res.requestId { storePendingHighRisk(pendingHighRisk, requestId: id) }
        await refresh()
        return .pending(requiresCode: res.requiresCode ?? false, effectiveAt: res.effectiveAt ?? .now)
    }

    /// Enters the partner's approval code (or finalises after cooling-off when `code` is nil).
    @discardableResult
    func approve(code: String?) async throws -> String {
        guard let r = request else { return "none" }
        let token = try await DB.accessToken()
        let res: ApproveResponse = try await BackendClient.shared.post(
            "protection-approve", body: ApproveRequest(requestId: r.id, code: code), auth: .bearer(token))
        if res.status == "applied" {
            if (r.change.highRiskRemoved ?? 0) > 0, let selection = takePendingHighRisk(requestId: r.id.uuidString.lowercased()) {
                applyHighRisk(selection)
            }
            if r.change.pinReset == true { unlockedUntil = nil }
        }
        await refresh()
        return res.status
    }

    func cancelRequest() async {
        guard let token = try? await DB.accessToken() else { return }
        let _: UpdateResponse? = try? await BackendClient.shared.post(
            "protection-update", body: UpdateRequest(action: "cancel", change: nil), auth: .bearer(token))
        UserDefaults.standard.removeObject(forKey: Self.pendingHighRiskKey)
        await refresh()
    }

    /// High-risk apps are device tokens: additions apply at once; removals need approval.
    func updateHighRisk(_ selection: FamilyActivitySelection) async throws -> SubmitOutcome {
        let current = local.highRiskSelection
        let removedApps = current.applicationTokens.subtracting(selection.applicationTokens).count
        let removedCats = current.categoryTokens.subtracting(selection.categoryTokens).count
        let count = selection.applicationTokens.count + selection.categoryTokens.count
        return try await submit(
            ProtectionChange(highRiskCount: count, highRiskRemoved: removedApps + removedCats),
            pendingHighRisk: selection
        )
    }

    private func applyHighRisk(_ selection: FamilyActivitySelection) {
        app?.updateConfig { c in
            var p = c.adult ?? AdultProtection()
            p.highRiskSelection = selection
            c.adult = p
        }
        ShieldEngine.reconcile()
    }

    private func storePendingHighRisk(_ selection: FamilyActivitySelection, requestId: String) {
        guard let data = SelectionCoder.encode(selection) else { return }
        UserDefaults.standard.set(["id": requestId.lowercased(), "selection": data], forKey: Self.pendingHighRiskKey)
    }

    private func takePendingHighRisk(requestId: String) -> FamilyActivitySelection? {
        guard let stored = UserDefaults.standard.dictionary(forKey: Self.pendingHighRiskKey),
              (stored["id"] as? String) == requestId else { return nil }
        UserDefaults.standard.removeObject(forKey: Self.pendingHighRiskKey)
        return SelectionCoder.decode(stored["selection"] as? String)
    }

    // MARK: DNS

    func installDNS() async throws {
        try await DNSProtection.install(.adult)
        dns = await DNSProtection.status()
    }

    func recheckDNS() async {
        dns = await DNSProtection.status()
        if dns == .active { UserDefaults.standard.set(true, forKey: Self.dnsWasActiveKey) }
    }

    // MARK: PIN

    func setPin(_ pin: String) async throws {
        try await pinCall(PinRequest(action: "set_self", pin: pin, currentPin: nil))
        unlockedUntil = Date.now.addingTimeInterval(300)
        await refresh()
    }

    func givePinToPartner(currentPin: String?) async throws {
        try await pinCall(PinRequest(action: "set_partner", pin: nil, currentPin: currentPin))
        unlockedUntil = nil
        await refresh()
    }

    func verifyPin(_ pin: String) async throws {
        try await pinCall(PinRequest(action: "verify", pin: pin, currentPin: nil))
        unlockedUntil = Date.now.addingTimeInterval(300) // 5-minute session
    }

    func lock() { unlockedUntil = nil }

    private func pinCall(_ body: PinRequest) async throws {
        let token = try await DB.accessToken()
        var body = body
        body.signedTransaction = app?.store.latestSignedTransaction
        let _: PinResponse = try await BackendClient.shared.post("protection-pin", body: body, auth: .bearer(token))
    }

    func reset() {
        server = nil
        request = nil
        events = []
        unlockedUntil = nil
        UserDefaults.standard.removeObject(forKey: Self.pendingHighRiskKey)
        UserDefaults.standard.removeObject(forKey: Self.dnsWasActiveKey)
    }
}
