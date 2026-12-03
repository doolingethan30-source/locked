import Foundation
import FamilyControls
import ManagedSettings

/// Adult Content Protection (Premium). Mirrors the server's `protection_settings`
/// plus device-local pieces (high-risk app tokens, cached remote blocklist).
struct AdultProtection: Codable {
    var enabled = true
    var strict = false
    var safeSearch = true
    /// App Store age-rating ceiling: 100 (4+), 200 (9+), 300 (12+), 600 (17+), 1000 (all).
    var appRatingMax = 1000
    var blockAppInstalls = false
    var extraBlockedDomains: [String] = []
    var allowedDomains: [String] = []
    /// Approved-websites-only: every website is blocked except `allowedDomains`.
    var allowlistOnly = false
    /// Device-scoped tokens for apps that are always blocked while protection is on.
    var highRiskSelection = FamilyActivitySelection()
    /// Curated list fetched from `blocklist_domains`.
    var remoteDomains: [String] = []
    var pinHolder: String?

    var pinSet: Bool { pinHolder != nil }
    var highRiskCount: Int { highRiskSelection.applicationTokens.count + highRiskSelection.categoryTokens.count }

    struct Rating: Hashable {
        let value: Int
        let label: String
    }

    static let ratings: [Rating] = [
        Rating(value: 100, label: "4+"), Rating(value: 200, label: "9+"), Rating(value: 300, label: "12+"),
        Rating(value: 600, label: "17+"), Rating(value: 1000, label: "All"),
    ]

    static func ratingLabel(_ value: Int) -> String {
        ratings.first { $0.value == value }?.label ?? "All"
    }

    init() {}

    // Tolerant decoding: a field missing from settings saved by an older version
    // falls back to its default instead of failing (which would reset all settings).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        strict = try c.decodeIfPresent(Bool.self, forKey: .strict) ?? false
        safeSearch = try c.decodeIfPresent(Bool.self, forKey: .safeSearch) ?? true
        appRatingMax = try c.decodeIfPresent(Int.self, forKey: .appRatingMax) ?? 1000
        blockAppInstalls = try c.decodeIfPresent(Bool.self, forKey: .blockAppInstalls) ?? false
        extraBlockedDomains = try c.decodeIfPresent([String].self, forKey: .extraBlockedDomains) ?? []
        allowedDomains = try c.decodeIfPresent([String].self, forKey: .allowedDomains) ?? []
        allowlistOnly = try c.decodeIfPresent(Bool.self, forKey: .allowlistOnly) ?? false
        highRiskSelection = (try? c.decodeIfPresent(FamilyActivitySelection.self, forKey: .highRiskSelection)) ?? FamilyActivitySelection()
        remoteDomains = try c.decodeIfPresent([String].self, forKey: .remoteDomains) ?? []
        pinHolder = try c.decodeIfPresent(String.self, forKey: .pinHolder)
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, strict, safeSearch, appRatingMax, blockAppInstalls, extraBlockedDomains,
             allowedDomains, allowlistOnly, highRiskSelection, remoteDomains, pinHolder
    }
}

/// Offline fallback for the curated list (server table is the source of truth).
/// Apple's built-in adult filter (`.auto`) covers the long tail.
enum AdultBlocklist {
    static let seed: [String] = [
        "pornhub.com", "xvideos.com", "xnxx.com", "xhamster.com", "onlyfans.com",
        "chaturbate.com", "stripchat.com", "youporn.com", "redtube.com", "spankbang.com",
        "eporner.com", "tnaflix.com", "youjizz.com", "motherless.com", "bongacams.com",
        "livejasmin.com", "cam4.com", "camsoda.com", "fansly.com", "manyvids.com",
    ]

    /// Sites people use to get around filters: web proxies, translation/archive
    /// "mirrors" that load any page, unfiltered search engines and explicit image
    /// boards. Blocked whenever Strict Protection Mode is on.
    static let bypass: [String] = [
        // Proxies and mirrors
        "translate.goog", "archive.ph", "archive.is", "archive.today", "archive.li", "archive.vn", "archive.md",
        "12ft.io", "proxysite.com", "croxyproxy.com", "croxyproxy.rocks", "croxyproxy.net", "hide.me", "hidester.com",
        "kproxy.com", "proxyium.com", "blockaway.net", "hidemyass.com", "filterbypass.me", "proxyscrape.com",
        "vpnbook.com", "4everproxy.com", "megaproxy.com", "unblockvideos.com", "steganos.com",
        // Unfiltered search
        "yandex.com", "yandex.ru", "search.brave.com", "startpage.com", "presearch.com", "mojeek.com",
        // Explicit-heavy image boards and hosts
        "4chan.org", "4channel.org", "8kun.top", "rule34.xxx", "e621.net", "erome.com", "redgifs.com",
        "coomer.su", "kemono.su", "nhentai.net", "f95zone.to", "tumblr.com", "web.telegram.org", "t.me",
    ]

    /// Domains Apple always keeps reachable; never block or "allow" them.
    static let systemReserved: Set<String> = ["apple.com", "icloud.com"]

    static func normalize(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://", "www."] where s.hasPrefix(prefix) { s.removeFirst(prefix.count) }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        let valid = s.range(of: #"^([a-z0-9-]+\.)+[a-z]{2,}$"#, options: .regularExpression) != nil
        return valid && s.count >= 4 && !systemReserved.contains(s) ? s : nil
    }
}

extension ManagedSettingsStore.Name {
    static let adult = Self("locked.adult")
    static func adultShard(_ index: Int) -> Self { Self("locked.adult.\(index)") }
}

/// Applies Adult Content Protection through Apple's ManagedSettings.
///
/// Coverage (what iOS lets an app enforce):
///  • Web: Apple's built-in adult filter (`.auto`) in Safari/WebKit (Private
///    Browsing is unavailable while a filter is active) + curated/custom domains.
///  • Explicit media: music/podcasts/books, Book Store erotica.
///  • Apps: App Store age-rating ceiling, always-blocked high-risk apps,
///    optional install lock.
///  • Strict: also blocks the known bypass sites (proxies, mirrors, unfiltered search).
/// iOS does not allow scanning images or video inside other apps.
enum AdultShield {
    /// iOS silently ignores web filters holding more than ~50 domains per store,
    /// so the list is sharded across named stores (≤ 50 stores per process).
    static let domainsPerStore = 40
    static let maxShards = 10

    static func apply(_ config: LockedConfig) {
        guard config.monitoringActive, config.isPremium, let p = config.adult, p.enabled else {
            clear()
            return
        }

        let allowed = Set(p.allowedDomains.compactMap(AdultBlocklist.normalize))
        let core = ManagedSettingsStore(named: .adult)

        // Approved-websites-only: block the whole web except the approved list.
        if p.allowlistOnly {
            core.webContent.blockedByFilter = .all(except: Set(allowed.map { WebDomain(domain: $0) }))
            for index in 1..<maxShards { ManagedSettingsStore(named: .adultShard(index)).clearAllSettings() }
            applyNonWeb(core, config: config, p: p)
            return
        }

        // Custom and bypass domains come first so they're never cut by the shard limit.
        var seen = Set<String>()
        let domains = (p.extraBlockedDomains + (p.strict ? AdultBlocklist.bypass : []) + AdultBlocklist.seed + p.remoteDomains)
            .compactMap(AdultBlocklist.normalize)
            .filter { !allowed.contains($0) && seen.insert($0).inserted }
        let chunks = stride(from: 0, to: domains.count, by: domainsPerStore).map {
            Array(domains[$0..<min($0 + domainsPerStore, domains.count)])
        }

        // Web — Apple's adult filter plus the first shard; `except` keeps allow-listed sites reachable.
        core.webContent.blockedByFilter = .auto(
            Set((chunks.first ?? []).map { WebDomain(domain: $0) }),
            except: Set(allowed.map { WebDomain(domain: $0) })
        )
        for index in 1..<maxShards {
            let shard = ManagedSettingsStore(named: .adultShard(index))
            if index < chunks.count {
                shard.webContent.blockedByFilter = .specific(Set(chunks[index].map { WebDomain(domain: $0) }))
            } else {
                shard.clearAllSettings()
            }
        }

        applyNonWeb(core, config: config, p: p)
    }

    /// Media, app and bypass-prevention restrictions (shared by both web modes).
    private static func applyNonWeb(_ core: ManagedSettingsStore, config: LockedConfig, p: AdultProtection) {
        // Media (explicit music/podcasts/books)
        core.media.denyExplicitContent = true
        core.media.denyBookstoreErotica = true

        // Apps
        core.appStore.maximumRating = p.appRatingMax < 1000 ? p.appRatingMax : nil
        let essentials = config.essentialSelection.applicationTokens
        let highRiskApps = p.highRiskSelection.applicationTokens.subtracting(essentials)
        core.shield.applications = highRiskApps.isEmpty ? nil : highRiskApps
        core.shield.applicationCategories = p.highRiskSelection.categoryTokens.isEmpty
            ? nil : .specific(p.highRiskSelection.categoryTokens, except: essentials)
        core.application.denyAppInstallation = p.blockAppInstalls ? true : nil

        // Strict Protection Mode only adds the bypass-site list (handled in `apply`).
        // It must not lock app removal or the clock, so make sure neither is set.
        core.application.denyAppRemoval = nil
        core.dateAndTime.requireAutomaticDateAndTime = nil
    }

    static func clear() {
        ManagedSettingsStore(named: .adult).clearAllSettings()
        for index in 1..<maxShards { ManagedSettingsStore(named: .adultShard(index)).clearAllSettings() }
    }

    static func isActive(_ config: LockedConfig) -> Bool {
        config.monitoringActive && config.isPremium && (config.adult?.enabled ?? false)
    }

    static func isHighRisk(_ token: ApplicationToken?, config: LockedConfig) -> Bool {
        guard let token, isActive(config) else { return false }
        return config.adult?.highRiskSelection.applicationTokens.contains(token) ?? false
    }
}
