import SwiftUI

struct ModesView: View {
    @Environment(AppModel.self) private var model
    @State private var showPaywall = false

    var body: some View {
        ScreenScaffold(title: "Modes") {
            Text("Drive modes for your attention.")
                .font(LType.callout).foregroundStyle(Theme.textSecondary)
                .padding(.top, -10)

            modeLink(icon: "checkmark.shield.fill", title: "Content Protection",
                     detail: "Block adult sites, explicit search and 18+ content.", premium: true) { AdultProtectionView() }

            modeLink(icon: "clock.badge.checkmark.fill", title: "Schedules",
                     detail: scheduleDetail, premium: false) { SchedulesView() }

            modeLink(icon: "scope", title: "Focus Mode",
                     detail: "Block everything but essentials for a session.", premium: true) { FocusModeView() }

            modeLink(icon: "moon.stars.fill", title: "Sleep Mode",
                     detail: sleepDetail, premium: true) { SleepModeView() }

            modeLink(icon: "flag.checkered", title: "Challenges",
                     detail: challengeDetail, premium: true) { ChallengesView() }
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }

    private var scheduleDetail: String {
        let blocks = model.config.schedules.filter { $0.kind == .block }
        return blocks.isEmpty ? "Block social apps by the clock." : "\(blocks.count) active · \(blocks.first!.timeRange)"
    }

    private var sleepDetail: String {
        if let s = model.config.schedules.first(where: { $0.kind == .sleep && $0.enabled }) { return "Bedtime \(s.timeRange)" }
        return "Wind down — only essentials overnight."
    }

    private var challengeDetail: String {
        let active = model.challenges.filter { $0.status == "active" }.count
        return active > 0 ? "\(active) in progress" : "Build streaks with structured goals."
    }

    @ViewBuilder
    private func modeLink<Destination: View>(icon: String, title: String, detail: String, premium: Bool,
                                             @ViewBuilder destination: @escaping () -> Destination) -> some View {
        let locked = premium && !model.isPremium
        let row = HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(locked ? Theme.textTertiary : Theme.accentInk)
                .frame(width: 48, height: 48)
                .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(title).font(LType.headline).foregroundStyle(Theme.textPrimary)
                    if premium && !model.isPremium { PremiumBadge() }
                }
                Text(detail).font(LType.footnote).foregroundStyle(Theme.textSecondary).lineLimit(2)
            }
            Spacer()
            Image(systemName: locked ? "lock.fill" : "chevron.right")
                .font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.textTertiary)
        }

        if locked {
            Button { showPaywall = true } label: { Panel { row } }.buttonStyle(.plain)
        } else {
            NavigationLink { destination() } label: { Panel { row } }.buttonStyle(.plain)
        }
    }
}

/// Detail screen chrome with back button and title.
struct DetailScaffold<Content: View>: View {
    var title: String
    var subtitle: String? = nil
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            LockedBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title).font(LType.display(28)).foregroundStyle(Theme.textPrimary)
                        if let subtitle {
                            Text(subtitle).font(LType.callout).foregroundStyle(Theme.textSecondary)
                        }
                    }
                    content()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(Theme.surface, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.titaniumEdge, lineWidth: 1))
                }
                .accessibilityLabel("Back")
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
    }
}

// MARK: - Focus Mode

struct FocusModeView: View {
    @Environment(AppModel.self) private var model
    @State private var minutes = 50
    private let options = [25, 50, 90, 120]

    var body: some View {
        DetailScaffold(title: "Focus Mode", subtitle: "Everything except your essentials is blocked until the session ends.") {
            if let focus = model.lockState.focus {
                FocusActivePanel(session: focus)
            } else {
                LimitDial(minutes: $minutes, range: 15...240, step: 5, caption: "Session")
                    .frame(maxWidth: 280).frame(maxWidth: .infinity)
                HStack(spacing: 8) {
                    ForEach(options, id: \.self) { m in
                        Button("\(m)m") { withAnimation(Motion.snappy) { minutes = m } }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(minutes == m ? Theme.onAccent : Theme.textPrimary)
                            .frame(maxWidth: .infinity).frame(height: 40)
                            .background(minutes == m ? AnyShapeStyle(Theme.modenaGradient) : AnyShapeStyle(Theme.surface), in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.stroke, lineWidth: minutes == m ? 0 : 1))
                    }
                }
                if model.config.strictActive {
                    Label("Strict Lockouts is on — this session can't be ended early.", systemImage: "shield.lefthalf.filled")
                        .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                }
                Button("Start \(minutes)-minute focus") { model.startFocus(minutes: minutes) }
                    .buttonStyle(.lockedPrimary)
                    .disabled(!model.protectionHealthy)
            }
        }
    }
}

// MARK: - Sleep Mode

struct SleepModeView: View {
    @Environment(AppModel.self) private var model
    @State private var schedule = BlockSchedule(name: "Sleep", kind: .sleep, startMinute: 22 * 60 + 30, endMinute: 6 * 60 + 30)
    @State private var error: String?

    var body: some View {
        DetailScaffold(title: "Sleep Mode", subtitle: "Overnight, only your essentials stay available — alarms, calls and messages from the people you need.") {
            Panel {
                Toggle(isOn: $schedule.enabled) {
                    Text("Sleep Mode").font(LType.headline).foregroundStyle(Theme.textPrimary)
                }
                .tint(Theme.accent)
                Divider().overlay(Theme.stroke)
                TimeRow(label: "Bedtime", minute: $schedule.startMinute)
                TimeRow(label: "Wake up", minute: $schedule.endMinute)
                Divider().overlay(Theme.stroke)
                WeekdayPicker(selection: $schedule.weekdays)
            }
            if let error { Text(error).font(LType.footnote).foregroundStyle(Theme.redline) }
            AsyncButton {
                do {
                    try await model.saveSchedule(schedule)
                    error = nil
                    model.show("Sleep Mode saved.", .success)
                } catch {
                    self.error = error.localizedDescription
                }
            } label: { Text("Save") }
        }
        .onAppear {
            if let existing = model.config.schedules.first(where: { $0.kind == .sleep }) { schedule = existing }
        }
    }
}

struct WeekdayPicker: View {
    @Binding var selection: Set<Int>
    var enabled = true

    var body: some View {
        let symbols = Calendar.current.veryShortWeekdaySymbols
        let order = Array(Calendar.current.firstWeekday...7) + Array(1..<Calendar.current.firstWeekday)
        HStack(spacing: 6) {
            ForEach(order, id: \.self) { day in
                let on = selection.contains(day)
                Button {
                    guard enabled else { return }
                    if on, selection.count > 1 { selection.remove(day) } else { selection.insert(day) }
                } label: {
                    Text(symbols[day - 1])
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(on ? Theme.onAccent : Theme.textSecondary)
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .background(on ? AnyShapeStyle(Theme.modenaGradient) : AnyShapeStyle(Theme.surfaceSunken), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .opacity(enabled ? 1 : 0.5)
        .sensoryFeedback(.selection, trigger: selection)
    }
}
