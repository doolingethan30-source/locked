import SwiftUI

/// Home dashboard data. Usage minutes come from Screen Time (rendered inside the
/// report extension); lockout stats come from the shared App Group.
struct DashboardModel {
    var usedToday: Double
    var limitMinutes: Int
    var lockoutsToday: Int
    var streakDays: Int
    var thisWeek: Double
    var lastWeek: Double
    /// Minutes per day, oldest → today (7 values).
    var week: [Double]
    var locked: Bool

    var remaining: Int { max(0, limitMinutes - Int(usedToday.rounded())) }
    var progress: Double { limitMinutes > 0 ? min(1, usedToday / Double(limitMinutes)) : 0 }
    /// Positive = less scrolling than last week.
    var weeklyChange: Int? {
        guard lastWeek >= 5 else { return nil }
        return Int(((lastWeek - thisWeek) / lastWeek * 100).rounded())
    }

    static func placeholder(limit: Int) -> DashboardModel {
        let stats = LockoutStats.current()
        return DashboardModel(usedToday: 0, limitMinutes: limit, lockoutsToday: stats.today, streakDays: stats.streak,
                              thisWeek: 0, lastWeek: 0, week: Array(repeating: 0, count: 7), locked: stats.locked)
    }
}

enum LockoutStats {
    static func current(now: Date = .now) -> (today: Int, streak: Int, locked: Bool) {
        let store = SharedStore.shared
        let history = store.history
        let locked = store.lockState.lockout != nil
        let cal = Calendar.current
        var days = Set(history.map { cal.startOfDay(for: $0.startedAt) })
        if let l = store.lockState.lockout { days.insert(cal.startOfDay(for: l.startedAt)) }
        let todayStart = cal.startOfDay(for: now)
        let today = history.filter { cal.isDate($0.startedAt, inSameDayAs: now) }.count + (locked ? 1 : 0)
        var streak = 0
        var day = todayStart
        let earliest = history.map(\.startedAt).min().map { cal.startOfDay(for: $0) }
        while !days.contains(day), streak < 365 {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
            if let earliest, day < earliest { break }
            if earliest == nil && streak >= 1 { break }
        }
        return (today, streak, locked)
    }
}

struct DashboardContent: View {
    let model: DashboardModel
    @State private var grown = false

    var body: some View {
        VStack(spacing: 12) {
            allowance.reveal(0)
            HStack(spacing: 10) {
                StatTile(label: "Usage", value: Self.minutes(model.usedToday), icon: "clock")
                StatTile(label: "Lockouts", value: "\(model.lockoutsToday)", icon: "lock")
                StatTile(label: "Streak", value: "\(model.streakDays) day\(model.streakDays == 1 ? "" : "s")", icon: "star")
            }
            .reveal(1)
            thisWeek.reveal(2)
        }
        .onAppear {
            guard !grown else { return }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.86).delay(0.2)) { grown = true }
        }
    }

    private var allowance: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Today's Allowance").font(LType.title(16)).foregroundStyle(Theme.textPrimary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(model.locked ? "0" : "\(model.remaining)")
                    .font(LType.hero(44))
                    .foregroundStyle(model.locked ? Theme.redline : Theme.accentNumber)
                    .contentTransition(.numericText())
                Text("min left").font(ThemeIdentity.isWomen ? .system(size: 22, weight: .regular, design: .serif) : .system(size: 22, weight: .medium))
                    .foregroundStyle(model.locked ? Theme.redline : Theme.accentNumber)
            }
            Text("of \(Self.limitText(model.limitMinutes))").font(.system(size: 15)).foregroundStyle(Theme.textSecondary)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.stroke)
                    Capsule().fill(model.locked || model.progress >= 1 ? AnyShapeStyle(Theme.redline) : AnyShapeStyle(Theme.modenaGradient))
                        .frame(width: max(10, geo.size.width * (grown ? 1 - model.progress : 0)))
                        .animation(Motion.smooth, value: model.progress)
                }
            }
            .frame(height: 12)
            .padding(.top, 4)
            .accessibilityLabel("\(model.remaining) minutes left of \(model.limitMinutes)")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous).strokeBorder(Theme.titaniumEdge, lineWidth: 1))
    }

    private var thisWeek: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text("This Week").font(LType.title(16)).foregroundStyle(Theme.textPrimary)
                if let change = model.weeklyChange {
                    HStack(spacing: 4) {
                        Image(systemName: change >= 0 ? "arrow.down" : "arrow.up")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(change >= 0 ? Theme.success : Theme.redline)
                        Text("\(abs(change))%").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.accentIcon)
                        Text(change >= 0 ? "less scrolling" : "more scrolling").font(.system(size: 15)).foregroundStyle(Theme.textPrimary)
                    }
                    Text("vs. last week").font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                } else {
                    Text("\(Self.minutes(model.thisWeek)) on social").font(.system(size: 15)).foregroundStyle(Theme.textPrimary)
                    Text("Trends appear after a full week").font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()
            HStack(alignment: .bottom, spacing: 5) {
                let peak = max(model.week.max() ?? 1, 1)
                ForEach(Array(model.week.enumerated()), id: \.offset) { _, v in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(ThemeIdentity.isWomen ? Theme.markGradient : Theme.modenaGradient)
                        .frame(width: 7, height: grown ? max(6, 44 * v / peak) : 6)
                }
            }
            .frame(height: 46, alignment: .bottom)
            .accessibilityHidden(true)
        }
        .padding(18)
        .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous).strokeBorder(Theme.titaniumEdge, lineWidth: 1))
    }

    static func minutes(_ m: Double) -> String {
        let v = Int(m.rounded())
        return v >= 60 ? "\(v / 60)h \(v % 60)m" : "\(v) min"
    }

    static func limitText(_ m: Int) -> String {
        "\(m / 60) h \(String(format: "%02d", m % 60)) m"
    }
}
