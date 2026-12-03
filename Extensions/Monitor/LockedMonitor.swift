import DeviceActivity
import Foundation

/// Runs in the background whenever a monitored interval starts/ends or the
/// combined daily threshold is reached. Must stay light (≈6 MB memory budget).
final class LockedMonitor: DeviceActivityMonitor {

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)

        if activity == .daily {
            var restartDaily = false
            SharedStore.shared.updateLockState { state in
                restartDaily = LockoutCoordinator.rollDayIfNeeded(&state)
            }
            if restartDaily { ActivityScheduler.startDaily(SharedStore.shared.config) }
            ShieldEngine.reconcile()
            return
        }

        ShieldEngine.reconcile(tolerance: 90)

        if activity.isSchedule, let schedule = schedule(for: activity), schedule.isActive(at: .now.addingTimeInterval(90)) {
            let end = BlockSchedule.timeString(schedule.endMinute)
            LocalNotifier.post(
                id: LocalNotifier.ID.scheduleStart,
                title: schedule.kind == .sleep ? "Sleep Mode on" : "\(schedule.name) is on",
                body: schedule.kind == .sleep
                    ? "Everything except your essentials is paused until \(end). Rest well."
                    : "Social media is paused until \(end)."
            )
        }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        // Tolerance covers callbacks delivered slightly before the boundary.
        ShieldEngine.reconcile(tolerance: 90)

        if activity == .focus, SharedStore.shared.lockState.focus == nil {
            LocalNotifier.post(id: LocalNotifier.ID.focusEnd, title: "Focus complete",
                               body: "Nice work. Your apps are available again.")
        }
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        guard activity == .daily else { return }

        if event == .warning {
            guard SharedStore.shared.lockState.lockout == nil else { return }
            LocalNotifier.post(
                id: LocalNotifier.ID.warning,
                title: "5 minutes left",
                body: "You're almost at today's social media limit. Finish up."
            )
            return
        }

        guard let stage = event.stageIndex,
              let lockout = LockoutCoordinator.beginLockout(stage: stage) else { return }

        if lockout.codeStatus == .pending {
            // Email the partner now; the app and shield retry if this fails.
            LockoutCoordinator.runBlocking(timeout: 12) {
                await LockoutCoordinator.requestCode()
            }
        }
    }

    private func schedule(for activity: DeviceActivityName) -> BlockSchedule? {
        let id = UUID(uuidString: String(activity.rawValue.dropFirst(DeviceActivityName.schedulePrefix.count)))
        return SharedStore.shared.config.schedules.first { $0.id == id }
    }
}
