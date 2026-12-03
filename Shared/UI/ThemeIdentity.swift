import Foundation

/// LOCKED's two visual identities: Men's (stored as `original`) and Women's. Purely cosmetic: every feature, rule,
/// protection layer and price is identical in both.
enum ThemeIdentity: String, Codable, CaseIterable, Identifiable {
    case original
    case women

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "Men"
        case .women: return "Women"
        }
    }

    var tagline: String {
        switch self {
        case .original: return "Matte black & signal yellow"
        case .women: return "Blush, ivory & champagne"
        }
    }

    /// Alternate app icon name (nil = primary icon).
    var appIconName: String? { self == .women ? "AppIconWomen" : nil }

    private static let key = "locked.themeIdentity"
    private static let defaults = UserDefaults(suiteName: AppConfig.appGroup) ?? .standard

    /// Shared with the Screen Time extensions (App Group), so shields and
    /// reports render in the same identity as the app. Read on every colour
    /// resolve (UserDefaults keeps it in memory), so extensions never go stale.
    static var current: ThemeIdentity {
        get { defaults.string(forKey: key).flatMap(ThemeIdentity.init(rawValue:)) ?? .original }
        set { defaults.set(newValue.rawValue, forKey: key) }
    }

    static var isWomen: Bool { current == .women }
}
