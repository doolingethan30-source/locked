import Foundation
import FamilyControls

// MARK: - Configuration (written by the app, read by extensions)

struct LockedConfig: Codable {
    var socialSelection = FamilyActivitySelection()
    var essentialSelection = FamilyActivitySelection()
    var dailyLimitMinutes = 60
    /// Limit increases apply from the next day (anti-impulse rule). Decreases apply immediately.
    var pendingLimit: PendingLimit?
    var relockAllowanceMinutes = 15
    var schedules: [BlockSchedule] = []
    var strictMode = false
    var isPremium = false
    var blockedDomains: [String] = []
    var primaryPartnerName: String?
    var partnerCount = 0
    var monitoringActive = false
    /// Adult Content Protection (Premium). Optional so older stored configs still decode.
    var adult: AdultProtection?
    /// True when the user turned the daily scrolling limit off (e.g. they only want
    /// Content Protection). Optional so older stored configs still decode.
    var dailyLimitOff: Bool?

    /// The daily limit and its lockouts only run when this is true.
    var limitsEnabled: Bool { dailyLimitOff != true }

    var hasBlockedContent: Bool {
        !socialSelection.applicationTokens.isEmpty ||
        !socialSelection.categoryTokens.isEmpty ||
        !socialSelection.webDomainTokens.isEmpty
    }

    var socialItemCount: Int {
        socialSelection.applicationTokens.count + socialSelection.categoryTokens.count + socialSelection.webDomainTokens.count
    }

    var essentialItemCount: Int {
        essentialSelection.applicationTokens.count + essentialSelection.categoryTokens.count
    }

    /// Strict Mode is a Premium protection.
    var strictActive: Bool { strictMode && isPremium }
}

struct PendingLimit: Codable, Equatable {
    var minutes: Int
    var effectiveDay: String // yyyy-MM-dd
}

struct BlockSchedule: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable { case block, sleep }

    var id: UUID = UUID()
    var name: String
    var kind: Kind = .block
    var startMinute: Int
    var endMinute: Int
    /// Calendar weekdays: 1 = Sunday … 7 = Saturday.
    var weekdays: Set<Int> = Set(1...7)
    var enabled: Bool = true

    var crossesMidnight: Bool { startMinute > endMinute }

    var durationMinutes: Int {
        crossesMidnight ? (1440 - startMinute) + endMinute : endMinute - startMinute
    }

    var isEveryDay: Bool { weekdays.count == 7 }

    func isActive(at date: Date, calendar: Calendar = .current) -> Bool {
        guard enabled else { return false }
        let comps = calendar.dateComponents([.hour, .minute, .weekday], from: date)
        let minute = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let weekday = comps.weekday ?? 1
        if crossesMidnight {
            let previous = weekday == 1 ? 7 : weekday - 1
            return (minute >= startMinute && weekdays.contains(weekday)) ||
                   (minute < endMinute && weekdays.contains(previous))
        }
        return weekdays.contains(weekday) && minute >= startMinute && minute < endMinute
    }

    static func timeString(_ minute: Int) -> String {
        var c = DateComponents()
        c.hour = minute / 60
        c.minute = minute % 60
        let date = Calendar.current.date(from: c) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    var timeRange: String { "\(Self.timeString(startMinute)) – \(Self.timeString(endMinute))" }

    var dayDescription: String {
        if isEveryDay { return "Every day" }
        if weekdays == Set(2...6) { return "Weekdays" }
        if weekdays == [1, 7] { return "Weekends" }
        let symbols = Calendar.current.shortWeekdaySymbols
        return weekdays.sorted().map { symbols[$0 - 1] }.joined(separator: " ")
    }
}

// MARK: - Runtime state (written by app + extensions)

enum CodeStatus: String, Codable {
    case pending, sent, noPartner, failed
}

struct ActiveLockout: Codable, Equatable, Identifiable {
    var id: UUID
    var startedAt: Date
    var autoUnlockAt: Date
    var stage: Int
    var strict: Bool
    var codeStatus: CodeStatus = .pending
    var codeSentAt: Date?
    var partnersNotified: Int = 0

    func remaining(at now: Date = .now) -> TimeInterval { max(0, autoUnlockAt.timeIntervalSince(now)) }

    func progress(at now: Date = .now) -> Double {
        let total = autoUnlockAt.timeIntervalSince(startedAt)
        guard total > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(startedAt) / total))
    }
}

struct FocusSession: Codable, Equatable {
    var id = UUID()
    var startedAt: Date
    var endsAt: Date
}

struct LockState: Codable {
    var lockout: ActiveLockout?
    var handledDay = ""
    var handledStages: Set<Int> = []
    var focus: FocusSession?
    var lastUnlockAt: Date?
    var lastUnlockReason: EndReason?
}

enum EndReason: String, Codable {
    case code, timeout
}

struct LockoutRecord: Codable, Identifiable, Equatable {
    var id: UUID
    var startedAt: Date
    var autoUnlockAt: Date
    var endedAt: Date
    var endReason: EndReason
    var stage: Int
    var synced = false

    var duration: TimeInterval { endedAt.timeIntervalSince(startedAt) }
}

enum DayKey {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func of(_ date: Date) -> String {
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    static var today: String { of(.now) }
    static var tomorrow: String { of(Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now) }
}
