import DeviceActivity
import ManagedSettings
import SwiftUI

/// Screen Time data can only be read and rendered inside this sandboxed
/// extension — it never leaves the device.
@main
struct LockedReportExtension: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        DashboardReport { DashboardReportView(model: $0) }
        InsightsReport { InsightsReportView(model: $0) }
        HourlyReport { HourlyReportView(model: $0) }
    }
}

// MARK: - Dashboard

struct DashboardReport: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .dashboard
    let content: (DashboardModel) -> DashboardReportView

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> DashboardModel {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let config = SharedStore.shared.config
        let essentials = config.essentialSelection.applicationTokens
        let pickedApps = config.socialSelection.applicationTokens
        let pickedCategories = config.socialSelection.categoryTokens
        var perDay: [Date: TimeInterval] = [:]
        for await deviceData in data {
            for await segment in deviceData.activitySegments {
                let day = cal.startOfDay(for: segment.dateInterval.start)
                // Count app by app so essential apps (WhatsApp, Messages, Phone…) are
                // never counted, even when the user picked a whole category.
                for await category in segment.categories {
                    let wholeCategory = category.category.token.map { pickedCategories.contains($0) } ?? false
                    for await app in category.applications {
                        guard let token = app.application.token else { continue }
                        if essentials.contains(token) { continue }
                        if wholeCategory || pickedApps.contains(token) {
                            perDay[day, default: 0] += app.totalActivityDuration
                        }
                    }
                    for await domain in category.webDomains where wholeCategory {
                        perDay[day, default: 0] += domain.totalActivityDuration
                    }
                }
            }
        }
        func minutes(daysAgo: Int) -> Double {
            guard let d = cal.date(byAdding: .day, value: -daysAgo, to: today) else { return 0 }
            return (perDay[d] ?? 0) / 60
        }
        let week = (0..<7).reversed().map { minutes(daysAgo: $0) }
        let lastWeek = (7..<14).map { minutes(daysAgo: $0) }.reduce(0, +)
        let stats = LockoutStats.current()
        return DashboardModel(
            usedToday: minutes(daysAgo: 0),
            limitMinutes: SharedStore.shared.config.dailyLimitMinutes,
            lockoutsToday: stats.today,
            streakDays: stats.streak,
            thisWeek: week.reduce(0, +),
            lastWeek: lastWeek,
            week: week,
            locked: stats.locked
        )
    }
}

struct DashboardReportView: View {
    let model: DashboardModel
    var body: some View { DashboardContent(model: model) }
}

// MARK: - Shared filtering

/// Decides whether an app's usage counts: picked apps, or any app inside a picked
/// category, but never an essential app.
struct UsageFilter {
    let essentials: Set<ApplicationToken>
    let apps: Set<ApplicationToken>
    let categories: Set<ActivityCategoryToken>

    static var current: UsageFilter {
        let c = SharedStore.shared.config
        return UsageFilter(essentials: c.essentialSelection.applicationTokens,
                           apps: c.socialSelection.applicationTokens,
                           categories: c.socialSelection.categoryTokens)
    }

    func counts(_ token: ApplicationToken?, inPickedCategory: Bool) -> Bool {
        guard let token, !essentials.contains(token) else { return false }
        return inPickedCategory || apps.contains(token)
    }

    func isPicked(_ category: ActivityCategoryToken?) -> Bool {
        category.map { categories.contains($0) } ?? false
    }
}

// MARK: - Insights (Premium)

struct AppUsage: Identifiable {
    let id: String
    let name: String
    let token: ApplicationToken?
    var duration: TimeInterval
    var pickups: Int
    var notifications: Int
}

struct DayUsage: Identifiable {
    let id: Date
    var duration: TimeInterval
    var pickups: Int
}

struct InsightsModel {
    /// Last 7 days, oldest → today.
    var days: [DayUsage]
    var previousWeekTotal: TimeInterval
    var apps: [AppUsage]
    var totalPickups: Int
    var totalNotifications: Int
    var limitMinutes: Int

    var total: TimeInterval { days.reduce(0) { $0 + $1.duration } }
    var dailyAverage: TimeInterval { total / 7 }
    var daysOverLimit: Int { days.filter { $0.duration / 60 > Double(limitMinutes) }.count }
    var daysWithinLimit: Int { days.count - daysOverLimit }
    var pickupsPerDay: Double { Double(totalPickups) / 7 }
    var notificationsPerDay: Double { Double(totalNotifications) / 7 }
    /// Average time per pickup.
    var averageSession: TimeInterval? { totalPickups > 0 ? total / Double(totalPickups) : nil }
    var bestDay: DayUsage? { days.min { $0.duration < $1.duration } }
    var worstDay: DayUsage? { days.max { $0.duration < $1.duration } }
    /// Positive = less than last week.
    var weekChange: Int? {
        guard previousWeekTotal >= 300 else { return nil }
        return Int(((previousWeekTotal - total) / previousWeekTotal * 100).rounded())
    }
}

struct InsightsReport: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .insights
    let content: (InsightsModel) -> InsightsReportView

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> InsightsModel {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let weekStart = cal.date(byAdding: .day, value: -6, to: today) ?? today
        let filter = UsageFilter.current
        var durations: [Date: TimeInterval] = [:]
        var pickupsByDay: [Date: Int] = [:]
        var apps: [String: AppUsage] = [:]
        var pickups = 0
        var notifications = 0

        for await deviceData in data {
            for await segment in deviceData.activitySegments {
                let day = cal.startOfDay(for: segment.dateInterval.start)
                let thisWeek = day >= weekStart
                for await category in segment.categories {
                    let picked = filter.isPicked(category.category.token)
                    for await app in category.applications {
                        guard filter.counts(app.application.token, inPickedCategory: picked) else { continue }
                        durations[day, default: 0] += app.totalActivityDuration
                        guard thisWeek else { continue }
                        pickupsByDay[day, default: 0] += app.numberOfPickups
                        let name = app.application.localizedDisplayName ?? app.application.bundleIdentifier ?? "App"
                        let key = app.application.bundleIdentifier ?? name
                        var entry = apps[key] ?? AppUsage(id: key, name: name, token: app.application.token,
                                                          duration: 0, pickups: 0, notifications: 0)
                        entry.duration += app.totalActivityDuration
                        entry.pickups += app.numberOfPickups
                        entry.notifications += app.numberOfNotifications
                        apps[key] = entry
                        pickups += app.numberOfPickups
                        notifications += app.numberOfNotifications
                    }
                }
            }
        }

        let week = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        let previous = (7..<14).compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        return InsightsModel(
            days: week.map { DayUsage(id: $0, duration: durations[$0] ?? 0, pickups: pickupsByDay[$0] ?? 0) },
            previousWeekTotal: previous.reduce(0) { $0 + (durations[$1] ?? 0) },
            apps: Array(apps.values.sorted { $0.duration > $1.duration }.prefix(5)),
            totalPickups: pickups,
            totalNotifications: notifications,
            limitMinutes: SharedStore.shared.config.dailyLimitMinutes
        )
    }
}

// MARK: - Time of day (Premium)

struct HourlyModel {
    /// Average minutes per day for each hour 0–23 over the last 7 days.
    var minutesByHour: [Double]

    var peakHour: Int? {
        guard let max = minutesByHour.max(), max >= 1 else { return nil }
        return minutesByHour.firstIndex(of: max)
    }
    /// Average minutes per day between 22:00 and 05:00.
    var lateNight: Double { [22, 23, 0, 1, 2, 3, 4].reduce(0) { $0 + minutesByHour[$1] } }
    var mornings: Double { (5..<12).reduce(0) { $0 + minutesByHour[$1] } }
    var afternoons: Double { (12..<17).reduce(0) { $0 + minutesByHour[$1] } }
    var evenings: Double { (17..<22).reduce(0) { $0 + minutesByHour[$1] } }
}

struct HourlyReport: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context = .hourly
    let content: (HourlyModel) -> HourlyReportView

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> HourlyModel {
        let cal = Calendar.current
        let filter = UsageFilter.current
        var seconds = Array(repeating: 0.0, count: 24)

        for await deviceData in data {
            for await segment in deviceData.activitySegments {
                let hour = cal.component(.hour, from: segment.dateInterval.start)
                for await category in segment.categories {
                    let picked = filter.isPicked(category.category.token)
                    for await app in category.applications where filter.counts(app.application.token, inPickedCategory: picked) {
                        seconds[hour] += app.totalActivityDuration
                    }
                }
            }
        }
        return HourlyModel(minutesByHour: seconds.map { $0 / 60 / 7 })
    }
}
