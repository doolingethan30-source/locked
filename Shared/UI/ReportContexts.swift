import DeviceActivity
import SwiftUI

extension DeviceActivityReport.Context {
    /// Home dashboard: today's allowance, usage, lockouts, streak and weekly trend.
    static let dashboard = Self("locked.dashboard")
    /// Premium analytics: last 7 days by day + per-app breakdown.
    static let insights = Self("locked.insights")
    /// Premium analytics: average use by hour of day over the last 7 days.
    static let hourly = Self("locked.hourly")
}
