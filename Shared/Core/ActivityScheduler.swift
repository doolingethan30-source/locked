import Foundation
import DeviceActivity
import FamilyControls

extension DeviceActivityName {
    static let daily = Self("locked.daily")
    static let lockout = Self("locked.lockout")
    static let focus = Self("locked.focus")
    static let schedulePrefix = "locked.schedule."
    static func schedule(_ id: UUID) -> Self { Self(schedulePrefix + id.uuidString) }

    var isSchedule: Bool { rawValue.hasPrefix(Self.schedulePrefix) }
}

extension DeviceActivityEvent.Name {
    static let warning = Self("locked.warning")
    static let stagePrefix = "locked.stage."
    static func stage(_ n: Int) -> Self { Self(stagePrefix + String(n)) }

    var stageIndex: Int? {
        guard rawValue.hasPrefix(Self.stagePrefix) else { return nil }
        return Int(rawValue.dropFirst(Self.stagePrefix.count))
    }
}

/// Registers DeviceActivity monitors.
///
/// Daily limit design: one monitor spanning the whole day with *cumulative*
/// thresholds across all selected apps combined:
///   stage 0 → limit, stage n → limit + n × relock allowance.
/// After an unlock (code or timeout) the next stage relocks the apps once the
/// user has spent the allowance — no monitor restarts needed mid-day.
enum ActivityScheduler {
    private static var center: DeviceActivityCenter { DeviceActivityCenter() }

    static func startAll() {
        let config = SharedStore.shared.config
        guard config.monitoringActive else { stopAll(); return }
        startDaily(config)
        syncSchedules(config)
    }

    static func stopAll() {
        center.stopMonitoring()
    }

    // MARK: Daily limit

    static func startDaily(_ config: LockedConfig) {
        center.stopMonitoring([.daily])
        guard config.monitoringActive, config.limitsEnabled, config.hasBlockedContent else { return }

        let schedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: 0, minute: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59, second: 59),
            repeats: true
        )

        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        let limit = config.dailyLimitMinutes
        if limit >= 15 {
            events[.warning] = event(config, minutes: limit - 5)
        }
        for stage in 0..<AppConfig.maxRelockStages {
            let minutes = limit + stage * config.relockAllowanceMinutes
            guard minutes < 24 * 60 else { break }
            events[.stage(stage)] = event(config, minutes: minutes)
        }

        do {
            try center.startMonitoring(.daily, during: schedule, events: events)
        } catch {
            print("LOCKED: failed to start daily monitor: \(error)")
        }
    }

    private static func event(_ config: LockedConfig, minutes: Int) -> DeviceActivityEvent {
        let threshold = DateComponents(hour: minutes / 60, minute: minutes % 60)
        let apps = config.socialSelection.applicationTokens.subtracting(config.essentialSelection.applicationTokens)
        let categories = config.socialSelection.categoryTokens
        let domains = config.socialSelection.webDomainTokens
        if #available(iOS 17.4, *) {
            // Count usage from earlier today so limits survive app updates/restarts.
            return DeviceActivityEvent(applications: apps, categories: categories, webDomains: domains,
                                       threshold: threshold, includesPastActivity: true)
        }
        return DeviceActivityEvent(applications: apps, categories: categories, webDomains: domains, threshold: threshold)
    }

    // MARK: Lockout & focus timers

    static func startLockoutTimer(from start: Date, until end: Date) {
        startOneShot(.lockout, from: start, until: end)
    }

    static func stopLockoutTimer() {
        center.stopMonitoring([.lockout])
    }

    static func startFocusTimer(from start: Date, until end: Date) {
        startOneShot(.focus, from: start, until: end)
    }

    static func stopFocusTimer() {
        center.stopMonitoring([.focus])
    }

    /// DeviceActivity requires intervals ≥ 15 minutes; callers guarantee this.
    private static func startOneShot(_ name: DeviceActivityName, from start: Date, until end: Date) {
        center.stopMonitoring([name])
        let cal = Calendar.current
        let schedule = DeviceActivitySchedule(
            intervalStart: cal.dateComponents([.hour, .minute, .second], from: start),
            intervalEnd: cal.dateComponents([.hour, .minute, .second], from: end),
            repeats: false
        )
        do {
            try center.startMonitoring(name, during: schedule)
        } catch {
            print("LOCKED: failed to start \(name.rawValue): \(error)")
        }
    }

    // MARK: Schedules

    static func syncSchedules(_ config: LockedConfig) {
        let existing = center.activities.filter { $0.isSchedule }
        if !existing.isEmpty { center.stopMonitoring(existing) }
        guard config.monitoringActive else { return }

        for s in config.schedules where s.enabled && (config.isPremium || s.kind == .block) && s.durationMinutes >= 15 {
            let schedule = DeviceActivitySchedule(
                intervalStart: DateComponents(hour: s.startMinute / 60, minute: s.startMinute % 60),
                intervalEnd: DateComponents(hour: s.endMinute / 60, minute: s.endMinute % 60),
                repeats: true
            )
            do {
                try center.startMonitoring(.schedule(s.id), during: schedule)
            } catch {
                print("LOCKED: failed to start schedule \(s.name): \(error)")
            }
        }
    }
}
