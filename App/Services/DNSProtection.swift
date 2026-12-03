import Foundation
import NetworkExtension

/// System-wide encrypted DNS (NEDNSSettingsManager) pointing at CleanBrowsing's
/// filtering resolvers. This is how LOCKED enforces SafeSearch (Google, Bing,
/// DuckDuckGo) and blocks adult domains in every app that uses system DNS —
/// not only Safari.
///
/// iOS requires the user to switch the profile on once in
/// Settings › General › VPN & Device Management › DNS, and lets them switch it
/// off again; LOCKED detects that and alerts the partner. An active VPN can
/// override system DNS.
enum DNSProtection {
    enum Level {
        /// Adult content + SafeSearch on Google/Bing/DuckDuckGo.
        case adult
        /// Adds proxies/VPN sites, mixed-content platforms and YouTube Restricted Mode.
        case strict

        var serverURL: URL {
            switch self {
            case .adult: return URL(string: "https://doh.cleanbrowsing.org/doh/adult-filter/")!
            case .strict: return URL(string: "https://doh.cleanbrowsing.org/doh/family-filter/")!
            }
        }

        var servers: [String] {
            switch self {
            case .adult: return ["185.228.168.10", "185.228.169.11", "2a0d:2a00:1::1", "2a0d:2a00:2::1"]
            case .strict: return ["185.228.168.168", "185.228.169.168", "2a0d:2a00:1::", "2a0d:2a00:2::"]
            }
        }
    }

    enum Status: Equatable {
        case notInstalled
        case installedOff
        case active
    }

    static func status() async -> Status {
        let manager = NEDNSSettingsManager.shared()
        do {
            try await manager.loadFromPreferences()
        } catch {
            return .notInstalled
        }
        guard manager.dnsSettings != nil else { return .notInstalled }
        return manager.isEnabled ? .active : .installedOff
    }

    /// Saves (or updates) LOCKED's DNS configuration.
    static func install(_ level: Level) async throws {
        let manager = NEDNSSettingsManager.shared()
        try await manager.loadFromPreferences()
        let settings = NEDNSOverHTTPSSettings(servers: level.servers)
        settings.serverURL = level.serverURL
        manager.dnsSettings = settings
        manager.localizedDescription = "LOCKED Content Protection"
        manager.onDemandRules = nil // apply on every network
        try await manager.saveToPreferences()
    }

    static func remove() async throws {
        let manager = NEDNSSettingsManager.shared()
        try await manager.loadFromPreferences()
        guard manager.dnsSettings != nil else { return }
        try await manager.removeFromPreferences()
    }
}
