import Foundation
import ManagedSettings
import FamilyControls

extension ManagedSettingsStore.Name {
    static let lockout = Self("locked.lockout")
    static let schedule = Self("locked.schedule")
    static let focus = Self("locked.focus")
}

/// Single source of truth for what is shielded. Every process calls
/// `reconcile()` after any event; it derives the desired shields from the
/// shared config + lock state and applies them idempotently. This makes
/// enforcement self-healing if an extension callback is ever missed.
enum ShieldEngine {
    enum Mode {
        /// Only the user's selected social apps/categories/sites.
        case social
        /// Everything except essential apps (Strict lockouts, Sleep, Focus).
        case allExceptEssentials
    }

    @discardableResult
    static func reconcile(now: Date = .now, tolerance: TimeInterval = 0) -> LockState {
        let store = SharedStore.shared
        let config = store.config
        var expired: ActiveLockout?

        store.updateLockState { state in
            if let lockout = state.lockout, now.addingTimeInterval(tolerance) >= lockout.autoUnlockAt {
                expired = lockout
                state.lockout = nil
                state.lastUnlockAt = now
                state.lastUnlockReason = .timeout
            }
            if let focus = state.focus, now.addingTimeInterval(tolerance) >= focus.endsAt {
                state.focus = nil
            }
            // Daily limit switched off: no lockout may stay active.
            if !config.limitsEnabled, state.lockout != nil {
                state.lockout = nil
                state.lastUnlockAt = now
            }
        }

        if let expired {
            store.appendHistory(LockoutRecord(
                id: expired.id, startedAt: expired.startedAt, autoUnlockAt: expired.autoUnlockAt,
                endedAt: expired.autoUnlockAt, endReason: .timeout, stage: expired.stage
            ))
            ActivityScheduler.stopLockoutTimer()
            LocalNotifier.post(
                id: LocalNotifier.ID.unlocked,
                title: "Unlocked",
                body: "Your apps are open again. You have \(config.relockAllowanceMinutes) minutes before LOCKED engages again today."
            )
        }

        let state = store.lockState
        guard config.monitoringActive else {
            clearAll()
            return state
        }

        // Lockout
        if let lockout = state.lockout {
            apply(.lockout, mode: lockout.strict ? .allExceptEssentials : .social,
                  config: config, denyAppRemoval: lockout.strict)
        } else {
            ManagedSettingsStore(named: .lockout).clearAllSettings()
        }

        // Schedules (union of all active). Boundary callbacks can arrive a few
        // seconds early, so evaluate slightly ahead when a tolerance is given.
        let probe = now.addingTimeInterval(tolerance)
        let active = config.schedules.filter { s in
            s.isActive(at: probe) && (config.isPremium || s.kind == .block)
        }
        if active.isEmpty {
            ManagedSettingsStore(named: .schedule).clearAllSettings()
        } else {
            let mode: Mode = active.contains { $0.kind == .sleep } ? .allExceptEssentials : .social
            apply(.schedule, mode: mode, config: config, denyAppRemoval: config.strictActive)
        }

        // Focus
        if state.focus != nil, config.isPremium {
            apply(.focus, mode: .allExceptEssentials, config: config, denyAppRemoval: config.strictActive)
        } else {
            ManagedSettingsStore(named: .focus).clearAllSettings()
        }

        // Adult Content Protection (always-on layer, independent of limits)
        AdultShield.apply(config)

        return state
    }

    static func activeSchedules(now: Date = .now) -> [BlockSchedule] {
        let config = SharedStore.shared.config
        guard config.monitoringActive else { return [] }
        return config.schedules.filter { $0.isActive(at: now) && (config.isPremium || $0.kind == .block) }
    }

    static func clearAll() {
        [ManagedSettingsStore.Name.lockout, .schedule, .focus].forEach {
            ManagedSettingsStore(named: $0).clearAllSettings()
        }
        AdultShield.clear()
    }

    private static func apply(_ name: ManagedSettingsStore.Name, mode: Mode, config: LockedConfig, denyAppRemoval: Bool) {
        let store = ManagedSettingsStore(named: name)
        let essentialApps = config.essentialSelection.applicationTokens
        let essentialSites = config.essentialSelection.webDomainTokens
        let social = config.socialSelection

        switch mode {
        case .social:
            let apps = social.applicationTokens.subtracting(essentialApps)
            store.shield.applications = apps.isEmpty ? nil : apps
            store.shield.applicationCategories = social.categoryTokens.isEmpty
                ? nil : .specific(social.categoryTokens, except: essentialApps)
            store.shield.webDomains = social.webDomainTokens.isEmpty ? nil : social.webDomainTokens
            store.shield.webDomainCategories = social.categoryTokens.isEmpty
                ? nil : .specific(social.categoryTokens, except: essentialSites)
        case .allExceptEssentials:
            store.shield.applications = nil
            store.shield.applicationCategories = .all(except: essentialApps)
            store.shield.webDomains = nil
            store.shield.webDomainCategories = .all(except: essentialSites)
        }

        if config.isPremium, !config.blockedDomains.isEmpty {
            store.webContent.blockedByFilter = .specific(Set(config.blockedDomains.map { WebDomain(domain: $0) }))
        } else {
            store.webContent.blockedByFilter = nil
        }
        store.application.denyAppRemoval = denyAppRemoval ? true : nil
    }
}
