import Foundation

/// Build-time configuration injected through Info.plist (see Config/Locked.xcconfig).
/// Shared by the app and every extension so all processes agree on identifiers.
enum AppConfig {
    private static func info(_ key: String) -> String {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static let appGroup = info("LockedAppGroup")
    static let keychainGroup = info("LockedKeychainGroup")
    static let supabaseAnonKey = info("SupabaseAnonKey")
    static let supabaseURL: URL = {
        guard let url = URL(string: info("SupabaseURL")), url.host != nil else {
            assertionFailure("SupabaseURL missing from Info.plist — set SUPABASE_URL in Config/Locked.xcconfig")
            return URL(string: "https://invalid.supabase.co")!
        }
        return url
    }()

    static var functionsURL: URL { supabaseURL.appendingPathComponent("functions/v1") }

    /// Product rule: lockouts auto-release after 60 minutes.
    static let lockoutDuration: TimeInterval = 60 * 60
    /// Number of escalating relock thresholds registered per day.
    static let maxRelockStages = 12
    /// Free plan limits (mirrored server-side).
    static let freePartnerLimit = 1
    static let premiumPartnerLimit = 5
    static let freeScheduleLimit = 1
    static let premiumScheduleLimit = 8

    static let monthlyProductID = "locked.premium.monthly"
    static let yearlyProductID = "locked.premium.yearly"
    static let privacyURL = URL(string: "https://locked.ewdmarketing.co.za/privacy.html")!
    static let termsURL = URL(string: "https://locked.ewdmarketing.co.za/terms.html")!
    static let supportURL = URL(string: "https://locked.ewdmarketing.co.za/")!
}
