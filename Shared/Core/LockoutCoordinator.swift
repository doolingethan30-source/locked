import Foundation

/// Lockout lifecycle shared by the monitor extension, shield action extension
/// and the app: begin → request partner code → end (code | timeout).
enum LockoutCoordinator {

    /// Starts a lockout for a reached threshold stage. Returns nil if this
    /// stage was already handled today or a lockout is already running.
    @discardableResult
    static func beginLockout(stage: Int, now: Date = .now) -> ActiveLockout? {
        let store = SharedStore.shared
        let config = store.config
        guard config.monitoringActive, config.limitsEnabled else { return nil }

        var started: ActiveLockout?
        store.updateLockState { state in
            rollDayIfNeeded(&state, now: now)
            guard !state.handledStages.contains(stage) else { return }
            state.handledStages.insert(stage)
            guard state.lockout == nil else { return }
            let lockout = ActiveLockout(
                id: UUID(),
                startedAt: now,
                autoUnlockAt: now.addingTimeInterval(AppConfig.lockoutDuration),
                stage: stage,
                strict: config.strictActive,
                codeStatus: config.partnerCount > 0 ? .pending : .noPartner
            )
            state.lockout = lockout
            started = lockout
        }
        guard let lockout = started else { return nil }

        ShieldEngine.reconcile(now: now)
        ActivityScheduler.startLockoutTimer(from: now, until: lockout.autoUnlockAt)

        let unlockTime = lockout.autoUnlockAt.formatted(date: .omitted, time: .shortened)
        let partner = config.primaryPartnerName
        LocalNotifier.post(
            id: LocalNotifier.ID.locked,
            title: "LOCKED",
            body: partner.map { "Daily limit reached. Unlock code sent to \($0). Auto-unlocks at \(unlockTime)." }
                ?? "Daily limit reached. Your apps unlock automatically at \(unlockTime)."
        )
        return lockout
    }

    /// Emails the unlock code to partner(s). Updates shared state with the result.
    @discardableResult
    static func requestCode(resend: Bool = false) async -> Result<CodeStatus, BackendClient.BackendError> {
        guard let lockout = SharedStore.shared.lockState.lockout else { return .success(.failed) }
        if SharedStore.shared.config.partnerCount == 0 {
            update(lockout.id) { $0.codeStatus = .noPartner }
            return .success(.noPartner)
        }
        do {
            let res = try await BackendClient.shared.issueCode(for: lockout, resend: resend)
            switch res.status {
            case "code_sent":
                update(lockout.id) {
                    $0.codeStatus = .sent
                    $0.codeSentAt = res.codeSentAt ?? .now
                    $0.partnersNotified = res.partnersNotified ?? 1
                }
                return .success(.sent)
            case "no_partner":
                update(lockout.id) { $0.codeStatus = .noPartner }
                return .success(.noPartner)
            case "ended":
                endLockout(reason: .code)
                return .success(.sent)
            default: // expired
                ShieldEngine.reconcile(tolerance: 120)
                return .success(.failed)
            }
        } catch let error as BackendClient.BackendError {
            if !resend { update(lockout.id) { $0.codeStatus = .failed } }
            return .failure(error)
        } catch {
            return .failure(.transport(error))
        }
    }

    /// Verifies a code server-side, then lifts the lockout locally.
    static func submitCode(_ code: String) async throws {
        guard let lockout = SharedStore.shared.lockState.lockout else { return }
        let res = try await BackendClient.shared.verifyCode(lockoutId: lockout.id, code: code)
        if res.unlocked { endLockout(reason: .code) }
    }

    static func endLockout(reason: EndReason, now: Date = .now) {
        let store = SharedStore.shared
        var ended: ActiveLockout?
        store.updateLockState { state in
            ended = state.lockout
            state.lockout = nil
            state.lastUnlockAt = now
            state.lastUnlockReason = reason
        }
        guard let lockout = ended else { return }
        store.appendHistory(LockoutRecord(
            id: lockout.id, startedAt: lockout.startedAt, autoUnlockAt: lockout.autoUnlockAt,
            endedAt: now, endReason: reason, stage: lockout.stage,
            synced: reason == .code // code unlocks are recorded server-side by verify-unlock-code
        ))
        ActivityScheduler.stopLockoutTimer()
        ShieldEngine.reconcile(now: now)
    }

    /// Resets per-day stage tracking at midnight and applies pending limit increases.
    /// Returns true if the daily monitor must be re-registered.
    @discardableResult
    static func rollDayIfNeeded(_ state: inout LockState, now: Date = .now) -> Bool {
        let today = DayKey.of(now)
        guard state.handledDay != today else { return false }
        state.handledDay = today
        state.handledStages = []
        return applyPendingLimitIfDue(today: today)
    }

    @discardableResult
    static func applyPendingLimitIfDue(today: String = DayKey.today) -> Bool {
        let store = SharedStore.shared
        guard let pending = store.config.pendingLimit, pending.effectiveDay <= today else { return false }
        store.updateConfig {
            $0.dailyLimitMinutes = pending.minutes
            $0.pendingLimit = nil
        }
        return true
    }

    private static func update(_ id: UUID, _ mutate: @escaping (inout ActiveLockout) -> Void) {
        SharedStore.shared.updateLockState { state in
            guard var l = state.lockout, l.id == id else { return }
            mutate(&l)
            state.lockout = l
        }
    }
}

extension LockoutCoordinator {
    /// Runs an async operation synchronously, bounded by a timeout. Used by
    /// extension callbacks that must finish work before returning.
    static func runBlocking(timeout: TimeInterval = 12, _ operation: @escaping () async -> Void) {
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            await operation()
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + timeout)
    }
}
