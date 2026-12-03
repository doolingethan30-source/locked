import Foundation
import FamilyControls
import Supabase

/// Supabase client + typed rows. Row coding keys are explicit snake_case so the
/// models don't depend on SDK encoder defaults.
enum DB {
    static let client = SupabaseClient(supabaseURL: AppConfig.supabaseURL, supabaseKey: AppConfig.supabaseAnonKey)

    static func accessToken() async throws -> String {
        try await client.auth.session.accessToken
    }
}

// MARK: - Rows

struct ProfileRow: Codable, Equatable {
    var id: UUID
    var displayName: String?
    var dailyLimitMinutes: Int
    var relockAllowanceMinutes: Int
    var strictMode: Bool
    var blockedDomains: [String]
    var timezone: String
    var onboardingCompletedAt: Date?
    var isPremium: Bool
    var premiumExpiresAt: Date?
    var appAccountToken: UUID
    var themeIdentity: String?

    var premiumActive: Bool { isPremium && (premiumExpiresAt.map { $0 > .now } ?? true) }

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case dailyLimitMinutes = "daily_limit_minutes"
        case relockAllowanceMinutes = "relock_allowance_minutes"
        case strictMode = "strict_mode"
        case blockedDomains = "blocked_domains"
        case timezone
        case onboardingCompletedAt = "onboarding_completed_at"
        case isPremium = "is_premium"
        case premiumExpiresAt = "premium_expires_at"
        case appAccountToken = "app_account_token"
        case themeIdentity = "theme_identity"
    }
}

/// Only non-nil fields are sent (synthesised Encodable skips nil optionals).
struct ProfileUpdate: Encodable {
    var displayName: String?
    var dailyLimitMinutes: Int?
    var relockAllowanceMinutes: Int?
    var strictMode: Bool?
    var blockedDomains: [String]?
    var timezone: String?
    var onboardingCompletedAt: Date?
    var themeIdentity: String?

    enum CodingKeys: String, CodingKey {
        case themeIdentity = "theme_identity"
        case displayName = "display_name"
        case dailyLimitMinutes = "daily_limit_minutes"
        case relockAllowanceMinutes = "relock_allowance_minutes"
        case strictMode = "strict_mode"
        case blockedDomains = "blocked_domains"
        case timezone
        case onboardingCompletedAt = "onboarding_completed_at"
    }
}

struct PartnerRow: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var email: String
    var status: String
    var invitedAt: Date?
    var createdAt: Date

    var isActive: Bool { status == "active" }
    var isDeclined: Bool { status == "declined" }

    enum CodingKeys: String, CodingKey {
        case id, name, email, status
        case invitedAt = "invited_at"
        case createdAt = "created_at"
    }
}

struct PartnerInsert: Encodable {
    var userId: UUID
    var name: String
    var email: String

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case name, email
    }
}

struct ScheduleRow: Codable {
    var id: UUID
    var userId: UUID
    var name: String
    var kind: String
    var startMinute: Int
    var endMinute: Int
    var weekdays: [Int]
    var enabled: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, kind, weekdays, enabled
        case userId = "user_id"
        case startMinute = "start_minute"
        case endMinute = "end_minute"
    }

    init(_ s: BlockSchedule, userId: UUID) {
        id = s.id; self.userId = userId; name = s.name; kind = s.kind.rawValue
        startMinute = s.startMinute; endMinute = s.endMinute
        weekdays = s.weekdays.sorted(); enabled = s.enabled
    }

    var schedule: BlockSchedule {
        BlockSchedule(id: id, name: name, kind: BlockSchedule.Kind(rawValue: kind) ?? .block,
                      startMinute: startMinute, endMinute: endMinute, weekdays: Set(weekdays), enabled: enabled)
    }
}

struct LockoutRow: Codable, Identifiable, Equatable {
    var id: UUID
    var startedAt: Date
    var autoUnlockAt: Date
    var endedAt: Date?
    var endReason: String?
    var stage: Int
    var partnersNotified: Int

    enum CodingKeys: String, CodingKey {
        case id, stage
        case startedAt = "started_at"
        case autoUnlockAt = "auto_unlock_at"
        case endedAt = "ended_at"
        case endReason = "end_reason"
        case partnersNotified = "partners_notified"
    }
}

struct ChallengeRow: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var kind: String
    var targetMinutes: Int?
    var durationDays: Int
    var startDate: String
    var status: String

    enum CodingKeys: String, CodingKey {
        case id, title, kind, status
        case targetMinutes = "target_minutes"
        case durationDays = "duration_days"
        case startDate = "start_date"
    }
}

struct ChallengeInsert: Encodable {
    var userId: UUID
    var title: String
    var kind: String
    var targetMinutes: Int?
    var durationDays: Int
    var startDate: String

    enum CodingKeys: String, CodingKey {
        case title, kind
        case userId = "user_id"
        case targetMinutes = "target_minutes"
        case durationDays = "duration_days"
        case startDate = "start_date"
    }
}

struct DeviceConfigRow: Codable {
    var userId: UUID
    var deviceId: String
    var socialSelection: String?
    var essentialSelection: String?

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case deviceId = "device_id"
        case socialSelection = "social_selection"
        case essentialSelection = "essential_selection"
    }
}

struct RecordTimeoutParams: Encodable {
    let p_id: UUID
    let p_device_id: String
    let p_stage: Int
    let p_started_at: Date
    let p_auto_unlock_at: Date
}

// MARK: - Selection coding (opaque, device-scoped tokens)

enum SelectionCoder {
    static func encode(_ s: FamilyActivitySelection) -> String? {
        (try? JSONEncoder().encode(s))?.base64EncodedString()
    }

    static func decode(_ string: String?) -> FamilyActivitySelection? {
        guard let string, let data = Data(base64Encoded: string) else { return nil }
        return try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)
    }
}

// MARK: - Edge function payloads

struct RegisterDeviceRequest: Encodable { let deviceId: String; let deviceName: String }
struct RegisterDeviceResponse: Decodable { let deviceKey: String }
struct InvitePartnerRequest: Encodable { let partnerId: UUID }
struct SentResponse: Decodable { let sent: Bool }
struct AppleTokenRequest: Encodable { let authorizationCode: String }
struct AppleTokenResponse: Decodable { let stored: Bool }
struct SyncEntitlementRequest: Encodable { let signedTransaction: String }
struct SyncEntitlementResponse: Decodable { let premium: Bool }
struct DeletedResponse: Decodable { let deleted: Bool }
struct EmptyRequest: Encodable {}
