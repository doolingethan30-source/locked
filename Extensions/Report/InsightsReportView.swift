import Charts
import FamilyControls
import ManagedSettings
import SwiftUI

// MARK: - Weekly insights

struct InsightsReportView: View {
    let model: InsightsModel
    @State private var grown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            hero.reveal(0)
            weekChart.reveal(1)
            tiles.reveal(2)
            topApps.reveal(3)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            guard !grown else { return }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.85).delay(0.25)) { grown = true }
        }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("This week on social").eyebrow()
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Fmt.duration(model.total))
                    .font(LType.hero(40))
                    .foregroundStyle(Theme.accentNumber)
                    .contentTransition(.numericText())
                if let change = model.weekChange {
                    ChangeBadge(change: change)
                }
            }
            Text(model.weekChange == nil
                 ? "About \(Fmt.duration(model.dailyAverage)) a day. Trends appear after two weeks of data."
                 : "About \(Fmt.duration(model.dailyAverage)) a day, compared with last week.")
                .font(LType.footnote).foregroundStyle(Theme.textSecondary)

            Divider().overlay(Theme.stroke)

            HStack(spacing: 6) {
                ForEach(model.days) { day in
                    let over = day.duration / 60 > Double(model.limitMinutes)
                    VStack(spacing: 6) {
                        Circle()
                            .fill(over ? Theme.redline : Theme.success)
                            .frame(width: 22, height: 22)
                            .overlay(
                                Image(systemName: over ? "xmark" : "checkmark")
                                    .font(.system(size: 10, weight: .heavy))
                                    .foregroundStyle(.white)
                            )
                            .scaleEffect(grown ? 1 : 0.4)
                            .opacity(grown ? 1 : 0)
                        Text(day.id.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Calendar.current.isDateInToday(day.id) ? Theme.textPrimary : Theme.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("\(model.daysWithinLimit) of 7 days within your \(model.limitMinutes)-minute limit")
                .font(LType.callout.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
        }
        .card()
    }

    // MARK: Chart

    private var weekChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Daily use").eyebrow()
                Spacer()
                Legend(color: Theme.accent, text: "Within")
                Legend(color: Theme.redline, text: "Over")
            }
            Chart {
                ForEach(model.days) { day in
                    let minutes = day.duration / 60
                    BarMark(
                        x: .value("Day", day.id, unit: .day),
                        y: .value("Minutes", grown ? minutes : 0)
                    )
                    .foregroundStyle(minutes > Double(model.limitMinutes) ? Theme.redline.gradient : Theme.accent.gradient)
                    .cornerRadius(6)
                    .annotation(position: .top) {
                        if grown && minutes >= 1 {
                            Text(Fmt.short(day.duration))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                RuleMark(y: .value("Limit", model.limitMinutes))
                    .foregroundStyle(Theme.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Limit \(model.limitMinutes)m").font(.caption2).foregroundStyle(Theme.textSecondary)
                    }
                RuleMark(y: .value("Average", model.dailyAverage / 60))
                    .foregroundStyle(Theme.accentInk.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .annotation(position: .bottom, alignment: .trailing) {
                        Text("Avg \(Fmt.short(model.dailyAverage))").font(.caption2.weight(.semibold)).foregroundStyle(Theme.accentInk)
                    }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Theme.stroke)
                    AxisValueLabel()
                }
            }
            .frame(height: 190)
        }
        .card()
    }

    // MARK: Tiles

    private var tiles: some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return LazyVGrid(columns: columns, spacing: 10) {
            InsightTile(icon: "hand.tap.fill", label: "Pickups / day",
                        value: String(format: "%.0f", model.pickupsPerDay),
                        detail: "\(model.totalPickups) this week")
            InsightTile(icon: "bell.badge.fill", label: "Notifications / day",
                        value: String(format: "%.0f", model.notificationsPerDay),
                        detail: "\(model.totalNotifications) this week")
            InsightTile(icon: "timer", label: "Avg session",
                        value: model.averageSession.map(Fmt.short) ?? "–",
                        detail: "Time per pickup")
            InsightTile(icon: "trophy.fill", label: "Best day",
                        value: model.bestDay.map { $0.id.formatted(.dateTime.weekday(.wide)) } ?? "–",
                        detail: model.bestDay.map { Fmt.duration($0.duration) } ?? "")
        }
    }

    // MARK: Top apps

    private var topApps: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Where your time went").eyebrow()
            if model.apps.isEmpty {
                Text("No social media use recorded this week.")
                    .font(LType.callout).foregroundStyle(Theme.textSecondary)
            }
            let maxDuration = max(model.apps.first?.duration ?? 1, 1)
            let total = max(model.total, 1)
            ForEach(Array(model.apps.enumerated()), id: \.element.id) { index, app in
                HStack(alignment: .top, spacing: 12) {
                    Group {
                        if let token = app.token {
                            Label(token).labelStyle(.iconOnly)
                        } else {
                            Image(systemName: "app.fill").foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .frame(width: 34, height: 34)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(app.name).font(LType.callout.weight(.semibold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                            Spacer()
                            Text(Fmt.duration(app.duration)).font(LType.numeric(15, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.stroke)
                                Capsule().fill(index == 0 ? Theme.redline.gradient : Theme.accent.gradient)
                                    .frame(width: grown ? max(6, geo.size.width * app.duration / maxDuration) : 6)
                            }
                        }
                        .frame(height: 6)
                        HStack(spacing: 12) {
                            Text("\(Int((app.duration / total * 100).rounded()))% of social time")
                            Text("\(app.pickups) pickups")
                            if app.pickups > 0 { Text("~\(Fmt.short(app.duration / Double(app.pickups))) each") }
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                }
            }
            if let top = model.apps.first, model.total > 0 {
                Label("\(top.name) takes \(Int((top.duration / total * 100).rounded()))% of your social time. Start there.",
                      systemImage: "lightbulb.fill")
                    .font(LType.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.top, 2)
            }
        }
        .card()
    }
}

// MARK: - Time of day

struct HourlyReportView: View {
    let model: HourlyModel
    @State private var grown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("When you scroll").eyebrow()
            if let peak = model.peakHour {
                Text("Most around \(Fmt.hour(peak))")
                    .font(LType.title(20)).foregroundStyle(Theme.textPrimary)
            } else {
                Text("Not enough data yet").font(LType.title(20)).foregroundStyle(Theme.textPrimary)
            }
            Chart {
                ForEach(0..<24, id: \.self) { hour in
                    BarMark(x: .value("Hour", hour), y: .value("Minutes", grown ? model.minutesByHour[hour] : 0))
                        .foregroundStyle(hour == model.peakHour ? Theme.redline.gradient : Theme.accent.gradient)
                        .cornerRadius(3)
                }
            }
            .chartXScale(domain: 0...23)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                    AxisValueLabel {
                        if let h = value.as(Int.self) { Text(Fmt.hour(h)) }
                    }
                }
            }
            .chartYAxis(.hidden)
            .frame(height: 120)

            HStack(spacing: 8) {
                PartOfDay(icon: "sunrise.fill", label: "Morning", minutes: model.mornings)
                PartOfDay(icon: "sun.max.fill", label: "Afternoon", minutes: model.afternoons)
                PartOfDay(icon: "sunset.fill", label: "Evening", minutes: model.evenings)
                PartOfDay(icon: "moon.stars.fill", label: "Late night", minutes: model.lateNight,
                          alert: model.lateNight >= 15)
            }
            if model.lateNight >= 15 {
                Label("You average \(Fmt.short(model.lateNight * 60)) a night after 10pm. A Sleep schedule in Modes can lock it.",
                      systemImage: "bed.double.fill")
                    .font(LType.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
        .reveal()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            guard !grown else { return }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.85).delay(0.2)) { grown = true }
        }
    }
}

// MARK: - Pieces

private struct ChangeBadge: View {
    let change: Int
    var body: some View {
        let better = change >= 0
        HStack(spacing: 3) {
            Image(systemName: better ? "arrow.down.right" : "arrow.up.right").font(.system(size: 11, weight: .heavy))
            Text("\(abs(change))%").font(.system(size: 13, weight: .bold))
        }
        .foregroundStyle(better ? Theme.success : Theme.redline)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background((better ? Theme.success : Theme.redline).opacity(0.14), in: Capsule())
        .accessibilityLabel(better ? "\(change) percent less than last week" : "\(abs(change)) percent more than last week")
    }
}

private struct Legend: View {
    let color: Color
    let text: String
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
        }
    }
}

private struct InsightTile: View {
    let icon: String
    let label: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accentInk)
                .frame(width: 32, height: 32)
                .background(Theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textSecondary)
            Text(value)
                .font(LType.numeric(22, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(detail).font(.system(size: 11)).foregroundStyle(Theme.textTertiary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous).strokeBorder(Theme.stroke))
    }
}

private struct PartOfDay: View {
    let icon: String
    let label: String
    let minutes: Double
    var alert = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 13)).foregroundStyle(alert ? Theme.redline : Theme.accentInk)
            Text(Fmt.short(minutes * 60)).font(LType.numeric(14, weight: .bold)).foregroundStyle(Theme.textPrimary)
            Text(label).font(.system(size: 10)).foregroundStyle(Theme.textTertiary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private extension View {
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous).strokeBorder(Theme.stroke))
    }
}

enum Fmt {
    /// "2h 05m" / "34m" / "<1m"
    static func duration(_ t: TimeInterval) -> String {
        let m = Int((t / 60).rounded())
        if m < 1 { return "<1m" }
        return m >= 60 ? "\(m / 60)h \(String(format: "%02d", m % 60))m" : "\(m)m"
    }

    /// Compact: "1h5" / "34m" / "40s"
    static func short(_ t: TimeInterval) -> String {
        if t < 60 { return "\(Int(t.rounded()))s" }
        let m = Int((t / 60).rounded())
        return m >= 60 ? "\(m / 60)h\(m % 60 == 0 ? "" : "\(m % 60)")" : "\(m)m"
    }

    static func hour(_ h: Int) -> String {
        String(format: "%02d:00", h)
    }
}
