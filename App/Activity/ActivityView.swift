import SwiftUI
import Charts
import DeviceActivity

struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @State private var showPaywall = false

    var body: some View {
        ScreenScaffold(title: "Stats") {
            SectionHeader(title: "Screen time")
            if model.isPremium {
                if model.config.hasBlockedContent && model.authorizationStatus == .approved {
                    // Remote Screen Time views: pass touches through so swipes always scroll.
                    DeviceActivityReport(.insights, filter: filter(days: 14, hourly: false))
                        .frame(height: 1300)
                        .allowsHitTesting(false)
                    DeviceActivityReport(.hourly, filter: filter(days: 7, hourly: true))
                        .frame(height: 400)
                        .allowsHitTesting(false)
                } else {
                    Panel { Text("Choose apps to limit to see analytics.").font(LType.callout).foregroundStyle(Theme.textSecondary) }
                }
            } else {
                lockedAnalytics
            }

            SectionHeader(title: "Lockouts")
            lockoutChart
            lockoutInsights

            SectionHeader(title: "Lockout history")
            historyList
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }

    // MARK: Lockout chart (free)

    private struct DayCount: Identifiable {
        let id: Date
        var code: Int
        var timeout: Int
    }

    private var last14: [DayCount] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        return (0..<14).reversed().compactMap { offset -> DayCount? in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let items = model.history.filter { cal.isDate($0.startedAt, inSameDayAs: day) }
            return DayCount(id: day,
                            code: items.filter { $0.endReason == "code" }.count,
                            timeout: items.filter { $0.endReason != "code" }.count)
        }
    }

    private var lockoutChart: some View {
        Panel {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Lockouts · 14 days").eyebrow()
                    Spacer()
                    legend(Theme.accent, "Waited out")
                    legend(Theme.titaniumBar, "Partner code")
                }
                Chart {
                    ForEach(last14) { d in
                        BarMark(x: .value("Day", d.id, unit: .day), y: .value("Waited", d.timeout))
                            .foregroundStyle(Theme.accent)
                            .cornerRadius(4)
                        BarMark(x: .value("Day", d.id, unit: .day), y: .value("Code", d.code))
                            .foregroundStyle(Theme.titaniumBar)
                            .cornerRadius(4)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.narrow), centered: true)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(Theme.stroke)
                        AxisValueLabel()
                    }
                }
                .frame(height: 150)

                HStack(spacing: 12) {
                    mini("Total", "\(model.history.count)")
                    mini("Waited out", "\(model.history.filter { $0.endReason != "code" }.count)")
                    mini("Clean streak", "\(model.lockoutFreeStreak)d")
                }
            }
        }
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
        }
    }

    private func mini(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.textTertiary)
            Text(value).font(LType.numeric(20, weight: .bold)).foregroundStyle(Theme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Lockout insights (free)

    private var lockoutInsights: some View {
        let h = model.history
        let ended = h.compactMap { r in r.endedAt.map { $0.timeIntervalSince(r.startedAt) } }
        let avg = ended.isEmpty ? nil : ended.reduce(0, +) / Double(ended.count)
        let waited = h.filter { $0.endReason != "code" }.count
        let hours = Dictionary(grouping: h) { Calendar.current.component(.hour, from: $0.startedAt) }
        let peak = hours.max { $0.value.count < $1.value.count }?.key
        let thisWeek = h.filter { $0.startedAt > Date.now.addingTimeInterval(-7 * 86_400) }.count
        let lastWeek = h.filter {
            $0.startedAt <= Date.now.addingTimeInterval(-7 * 86_400) && $0.startedAt > Date.now.addingTimeInterval(-14 * 86_400)
        }.count
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return LazyVGrid(columns: columns, spacing: 10) {
            insightTile("calendar", "This week", "\(thisWeek)",
                        thisWeek == lastWeek ? "Same as last week" : (thisWeek < lastWeek ? "\(lastWeek - thisWeek) fewer than last week" : "\(thisWeek - lastWeek) more than last week"))
            insightTile("hourglass", "Waited it out", h.isEmpty ? "–" : "\(Int((Double(waited) / Double(h.count) * 100).rounded()))%",
                        "Lockouts you didn't unlock early")
            insightTile("timer", "Avg lockout", avg.map { "\(max(1, Int($0 / 60)))m" } ?? "–", "From lock to unlock")
            insightTile("clock.badge.exclamationmark", "Riskiest time", peak.map { String(format: "%02d:00", $0) } ?? "–",
                        "When most lockouts start")
            insightTile("flame.fill", "Clean streak", "\(model.lockoutFreeStreak)d", "Days without a lockout")
            insightTile("star.fill", "Best streak", "\(longestCleanStreak)d", "Your record")
        }
        .reveal(1)
    }

    private var longestCleanStreak: Int {
        let cal = Calendar.current
        let lockDays = Set(model.history.map { cal.startOfDay(for: $0.startedAt) })
        let start = model.profile?.onboardingCompletedAt ?? model.history.map(\.startedAt).min() ?? .now
        var day = cal.startOfDay(for: start)
        let today = cal.startOfDay(for: .now)
        var best = 0, run = 0
        while day <= today {
            run = lockDays.contains(day) ? 0 : run + 1
            best = max(best, run)
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return max(best, model.lockoutFreeStreak)
    }

    private func insightTile(_ icon: String, _ label: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accentInk)
                .frame(width: 32, height: 32)
                .background(Theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textSecondary)
            Text(value).font(LType.numeric(22, weight: .bold)).foregroundStyle(Theme.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(detail).font(.system(size: 11)).foregroundStyle(Theme.textTertiary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous).strokeBorder(Theme.stroke))
    }

    // MARK: Analytics

    private func filter(days: Int, hourly: Bool) -> DeviceActivityFilter {
        let cal = Calendar.current
        let end = cal.dateInterval(of: .day, for: .now)?.end ?? .now
        let start = cal.date(byAdding: .day, value: -days, to: end) ?? .now
        let interval = DateInterval(start: start, end: end)
        let c = model.config
        return DeviceActivityFilter(
            segment: hourly ? .hourly(during: interval) : .daily(during: interval),
            users: .all,
            devices: .init([.iPhone]),
            applications: c.socialSelection.applicationTokens.subtracting(c.essentialSelection.applicationTokens),
            categories: c.socialSelection.categoryTokens,
            webDomains: c.socialSelection.webDomainTokens
        )
    }

    private var lockedAnalytics: some View {
        Button { showPaywall = true } label: {
            Panel {
                VStack(alignment: .leading, spacing: 12) {
                    HStack { PremiumBadge(); Spacer() }
                    Text("See where your time actually goes")
                        .font(LType.title(18)).foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text("Week vs last week, per-app share, pickups, notifications, session length and when in the day you scroll most.")
                        .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.leading)
                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach([0.4, 0.7, 0.5, 0.9, 0.6, 0.3, 0.55], id: \.self) { h in
                            RoundedRectangle(cornerRadius: 4).fill(Theme.stroke).frame(height: 60 * h)
                        }
                    }
                    .frame(height: 60)
                    .blur(radius: 1.5)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: History

    @ViewBuilder
    private var historyList: some View {
        let items = Array(model.history.prefix(50))
        if items.isEmpty {
            Panel {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 22)).foregroundStyle(Theme.success)
                    Text("No lockouts yet. Keep it that way.").font(LType.callout).foregroundStyle(Theme.textSecondary)
                }
            }
        } else {
            Panel(padding: 6) {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        HistoryRow(item: item)
                        if index < items.count - 1 { Divider().overlay(Theme.stroke).padding(.leading, 56) }
                    }
                }
            }
        }
    }
}

private struct HistoryRow: View {
    let item: LockoutRow

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: item.endReason == "code" ? "key.fill" : "hourglass.bottomhalf.filled")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(item.endReason == "code" ? Theme.textSecondary : Theme.accentInk)
                .frame(width: 34, height: 34)
                .background(Theme.surfaceSunken, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(item.startedAt.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                    .font(LType.callout.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                Text("\(item.startedAt.formatted(date: .omitted, time: .shortened)) · \(item.stage == 0 ? "Daily limit" : "Relock \(item.stage)")")
                    .font(LType.footnote).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(durationText).font(LType.numeric(16, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                Text(item.endReason == "code" ? "Partner code" : "Waited out")
                    .font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    private var durationText: String {
        guard let end = item.endedAt else { return "—" }
        return "\(max(1, Int(end.timeIntervalSince(item.startedAt) / 60)))m"
    }
}

extension Theme {
    static var titaniumBar: Color { .themed(original: (Palette.titanium400, Palette.titanium600), women: (0xD9C2B6, 0x6E5A5F)) }
}
