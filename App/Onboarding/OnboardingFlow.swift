import SwiftUI
import FamilyControls

/// Pre-account setup. Choices are stored on-device and saved to the account
/// after sign-up (see AppModel.uploadOnboarding).
struct OnboardingFlow: View {
    @Environment(AppModel.self) private var model
    @State private var step: Step = .welcome
    @State private var forward = true

    enum Step: Int, CaseIterable {
        case welcome, goals, permission, apps, limit, essentials, schedules, partner, summary
    }

    var body: some View {
        ZStack {
            LockedBackground()
            VStack(spacing: 0) {
                if step != .welcome {
                    header.transition(.opacity)
                }
                content
                    .id(step)
                    .transition(.asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
                    ))
            }
        }
        .animation(Motion.smooth, value: step)
        .onAppear {
            // Returning from the account screen: resume at the summary.
            if model.draft.completed { step = .summary }
        }
    }

    private var header: some View {
        HStack(spacing: 18) {
            Button {
                go(to: Step(rawValue: step.rawValue - 1) ?? .welcome)
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.accentIcon)
                    .frame(width: 32, height: 44, alignment: .leading)
            }
            .accessibilityLabel("Back")
            SegmentedProgress(current: step.rawValue - 1, total: Step.allCases.count - 1)
        }
        .padding(.horizontal, 24)
        .padding(.top, 6)
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome: WelcomeStep(next: { go(to: .goals) }, signIn: { model.goToSignIn() })
        case .goals: GoalsStep(next: { go(to: .permission) })
        case .permission: PermissionStep(next: { go(to: .apps) })
        case .apps: AppsStep(next: { go(to: .limit) }, skipLimits: { go(to: .partner) })
        case .limit: LimitStep(next: { go(to: .essentials) })
        case .essentials: EssentialsStep(next: { go(to: .schedules) })
        case .schedules: SchedulesStep(next: { go(to: .partner) })
        case .partner: PartnerStep(next: { go(to: .summary) })
        case .summary: SummaryStep(finish: { model.completeOnboarding() })
        }
    }

    private func go(to target: Step) {
        forward = target.rawValue > step.rawValue
        step = target
    }
}

/// Yellow segment progress bar.
struct SegmentedProgress: View {
    var current: Int
    var total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { i in
                Capsule()
                    .fill(i <= current ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.strokeStrong))
                    .frame(height: 4)
            }
        }
        .animation(Motion.snappy, value: current)
        .accessibilityElement()
        .accessibilityLabel("Step \(current + 1) of \(total)")
    }
}

// MARK: - Shared step chrome

struct StepScaffold<Content: View, Footer: View>: View {
    var title: String
    var subtitle: String
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(title)
                            .font(LType.display(28))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(subtitle)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    content()
                }
                .padding(.horizontal, 24)
                .padding(.top, 26)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)

            VStack(spacing: 10) { footer() }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .padding(.top, 8)
        }
    }
}

// MARK: - Welcome

private struct WelcomeStep: View {
    var next: () -> Void
    var signIn: () -> Void
    @State private var appeared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            VStack(spacing: 22) {
                LogoMark(size: 58)
                Wordmark(size: 24)
            }
            .frame(maxWidth: .infinity)
            .opacity(appeared ? 1 : 0)
            .scaleEffect(appeared ? 1 : 0.94)
            Spacer()

            VStack(alignment: .leading, spacing: 14) {
                (Text("Take back\n").foregroundColor(Theme.textPrimary) + Text("control.").foregroundColor(Theme.accentIcon))
                    .font(LType.display(36))
                    .lineSpacing(-2)
                Text("Limit distractions, build better habits and stay accountable.")
                    .font(.system(size: 16)).foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: 280, alignment: .leading)
                HStack(spacing: 6) {
                    Circle().fill(Theme.accent).frame(width: 7, height: 7)
                    Circle().fill(Theme.strokeStrong).frame(width: 6, height: 6)
                    Circle().fill(Theme.strokeStrong).frame(width: 6, height: 6)
                }
                .padding(.top, 8)
                .accessibilityHidden(true)
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 14)

            VStack(alignment: .leading, spacing: 10) {
                Text("Choose your style").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textSecondary)
                IdentityPicker(compact: true)
                Text("Same features, protection and price — only the look changes. Switch any time in Settings.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
            }
            .padding(.top, 22)
            .opacity(appeared ? 1 : 0)

            VStack(spacing: 8) {
                Button(action: next) { ArrowLabel("Get Started") }.buttonStyle(.lockedPrimary)
                Button("I already have an account", action: signIn).buttonStyle(.lockedGhost)
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .onAppear { withAnimation(Motion.reveal.delay(0.1)) { appeared = true } }
    }
}

// MARK: - Goals

private struct GoalsStep: View {
    @Environment(AppModel.self) private var model
    var next: () -> Void

    struct Goal: Identifiable {
        let id: String
        let title: String
        let icon: String
    }

    static let all: [Goal] = [
        Goal(id: "limit", title: "Limit social media time", icon: "checkmark.square"),
        Goal(id: "block", title: "Block apps when I over scroll", icon: "iphone"),
        Goal(id: "essentials", title: "Keep essential apps accessible", icon: "hand.raised"),
        Goal(id: "partner", title: "Use an accountability partner", icon: "person.2"),
        Goal(id: "progress", title: "Track my progress", icon: "chart.line.uptrend.xyaxis"),
    ]

    var body: some View {
        @Bindable var model = model
        StepScaffold(title: "What do you want LOCKED to do for you?", subtitle: "Set up your experience in a few steps.") {
            VStack(spacing: 10) {
                ForEach(Self.all) { goal in
                    let on = model.draft.selectedGoals.contains(goal.id)
                    CheckRow(title: goal.title, isOn: on, action: {
                        if on { model.draft.selectedGoals.remove(goal.id) } else { model.draft.selectedGoals.insert(goal.id) }
                    }) {
                        Image(systemName: goal.icon).font(.system(size: 17)).foregroundStyle(Theme.textSecondary).frame(width: 24)
                    }
                }
            }
        } footer: {
            Button(action: next) { ArrowLabel("Continue") }.buttonStyle(.lockedPrimary)
        }
    }
}

// MARK: - Permission

private struct PermissionStep: View {
    @Environment(AppModel.self) private var model
    var next: () -> Void
    @State private var denied = false

    var body: some View {
        StepScaffold(
            title: "Connect Screen Time",
            subtitle: "LOCKED uses Apple's Screen Time to measure and block apps. Your activity never leaves your iPhone — not even we can see it."
        ) {
            VStack(spacing: 10) {
                InfoCard(icon: "lock.shield", text: "Private by design — usage is processed on-device by iOS.")
                InfoCard(icon: "bolt.shield", text: "Enforced by iOS — blocks hold even when LOCKED is closed.")
                InfoCard(icon: "phone", text: "Calls always work — Phone and your essentials stay available.")
            }
            if denied {
                Text("Access wasn't granted. You can allow it in Settings › Screen Time, or try again.")
                    .font(LType.footnote).foregroundStyle(Theme.redline)
            }
        } footer: {
            AsyncButton {
                var approved = model.authorizationStatus == .approved
                if !approved { approved = await model.requestScreenTimeAuthorization() }
                if approved { next() } else { denied = true }
            } label: {
                ArrowLabel(model.authorizationStatus == .approved ? "Continue" : "Allow Screen Time")
            }
        }
    }
}

// MARK: - Apps

private struct AppsStep: View {
    @Environment(AppModel.self) private var model
    var next: () -> Void
    /// For people who only want Content Protection: turns the daily limit off.
    var skipLimits: () -> Void
    @State private var selection = FamilyActivitySelection()
    @State private var showPicker = false

    var body: some View {
        StepScaffold(title: "Select social media apps", subtitle: "All selected apps will count towards one daily limit.") {
            VStack(spacing: 8) {
                ForEach(Array(selection.applicationTokens), id: \.self) { token in
                    HStack(spacing: 12) {
                        Label(token).labelStyle(.titleAndIcon).font(.system(size: 15, weight: .medium))
                        Spacer()
                        CheckBox(isOn: true)
                    }
                    .padding(.horizontal, 14).frame(height: 52)
                    .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous).strokeBorder(Theme.stroke))
                }
                ForEach(Array(selection.categoryTokens), id: \.self) { token in
                    HStack(spacing: 12) {
                        Label(token).labelStyle(.titleAndIcon).font(.system(size: 15, weight: .medium))
                        Spacer()
                        CheckBox(isOn: true)
                    }
                    .padding(.horizontal, 14).frame(height: 52)
                    .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous).strokeBorder(Theme.stroke))
                }
                Button { showPicker = true } label: {
                    Label(count == 0 ? "Choose apps" : "Edit selection", systemImage: count == 0 ? "plus" : "slider.horizontal.3")
                }
                .buttonStyle(.lockedSecondary)
            }
            Text("Tip: select the Social category to include new social apps automatically.")
                .font(LType.footnote).foregroundStyle(Theme.textTertiary)
        } footer: {
            Button {
                model.updateConfig { $0.dailyLimitOff = nil }
                Task { await model.setSelections(social: selection) }
                next()
            } label: { ArrowLabel("Continue") }
            .buttonStyle(.lockedPrimary)
            .disabled(count == 0)

            Button("Skip — I only want to block adult content") {
                model.updateConfig { $0.dailyLimitOff = true }
                skipLimits()
            }
            .buttonStyle(.lockedGhost)
        }
        .familyActivityPicker(isPresented: $showPicker, selection: $selection)
        .onAppear { selection = model.config.socialSelection }
    }

    private var count: Int {
        selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count
    }
}

// MARK: - Limit

private struct LimitStep: View {
    @Environment(AppModel.self) private var model
    var next: () -> Void
    @State private var hours = 1
    @State private var minutes = 0

    private var total: Int { max(5, hours * 60 + minutes) }

    var body: some View {
        StepScaffold(title: "Set your daily limit", subtitle: "One combined time limit across all selected apps.") {
            LimitWheel(hours: $hours, minutes: $minutes)
            InfoCard(icon: "lock", text: "When you reach \(Self.describe(total)), your selected apps will be blocked.")
        } footer: {
            Button {
                model.updateConfig { $0.dailyLimitMinutes = total }
                next()
            } label: { ArrowLabel("Continue") }
            .buttonStyle(.lockedPrimary)
        }
        .onAppear {
            let m = model.config.dailyLimitMinutes
            hours = m / 60
            minutes = (m % 60) / 5 * 5
        }
    }

    static func describe(_ m: Int) -> String {
        let h = m / 60, r = m % 60
        if h == 0 { return "\(r) minutes" }
        if r == 0 { return h == 1 ? "1 hour" : "\(h) hours" }
        return "\(h)h \(r)m"
    }
}

/// Hours + minutes wheels in a card.
struct LimitWheel: View {
    @Binding var hours: Int
    @Binding var minutes: Int

    var body: some View {
        HStack(spacing: 0) {
            wheel(selection: $hours, values: Array(0...6), unit: "h", label: "Hours")
            wheel(selection: $minutes, values: Array(stride(from: 0, through: 55, by: 5)), unit: "m", label: "Minutes")
        }
        .frame(height: 170)
        .padding(.horizontal, 8)
        .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous).strokeBorder(Theme.titaniumEdge, lineWidth: 1))
        .sensoryFeedback(.selection, trigger: hours * 100 + minutes)
        .onChange(of: hours) { _, h in if h == 0 && minutes == 0 { minutes = 5 } }
        .onChange(of: minutes) { _, m in if hours == 0 && m == 0 { minutes = 5 } }
    }

    private func wheel(selection: Binding<Int>, values: [Int], unit: String, label: String) -> some View {
        Picker(label, selection: selection) {
            ForEach(values, id: \.self) { v in
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(String(format: "%02d", v)).font(.system(size: 30, weight: .bold).monospacedDigit())
                    Text(unit).font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.textSecondary)
                }
                .tag(v)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Essentials

private struct EssentialsStep: View {
    @Environment(AppModel.self) private var model
    var next: () -> Void
    @State private var selection = FamilyActivitySelection()
    @State private var showPicker = false

    var body: some View {
        StepScaffold(
            title: "Keep essential apps open",
            subtitle: "Essential apps are never blocked — even inside a blocked category, during Sleep Mode or Strict lockouts."
        ) {
            VStack(spacing: 10) {
                InfoCard(icon: "phone", text: "Suggested: Phone, Messages, WhatsApp, Mail, Music and Maps.")
                Panel {
                    Text("Your essentials").eyebrow()
                    SelectionStrip(selection: selection, emptyText: "Pick the apps you rely on")
                    Button(selection.applicationTokens.isEmpty ? "Choose essentials" : "Edit essentials") { showPicker = true }
                        .buttonStyle(.lockedSecondary)
                }
            }
            Text("Phone calls and emergency features always work, regardless of settings.")
                .font(LType.footnote).foregroundStyle(Theme.textTertiary)
        } footer: {
            Button {
                Task { await model.setSelections(essential: selection) }
                next()
            } label: { ArrowLabel("Continue") }
            .buttonStyle(.lockedPrimary)
        }
        .familyActivityPicker(isPresented: $showPicker, selection: $selection)
        .onAppear { selection = model.config.essentialSelection }
    }
}

// MARK: - Schedules

private struct SchedulesStep: View {
    @Environment(AppModel.self) private var model
    var next: () -> Void
    @State private var chosen: BlockSchedule?

    private static let presets: [BlockSchedule] = [
        BlockSchedule(name: "Morning focus", startMinute: 6 * 60, endMinute: 9 * 60),
        BlockSchedule(name: "Work hours", startMinute: 9 * 60, endMinute: 17 * 60),
        BlockSchedule(name: "Evening wind-down", startMinute: 21 * 60, endMinute: 23 * 60),
    ]

    var body: some View {
        StepScaffold(title: "Block by the clock", subtitle: "During a schedule your selected apps are blocked outright. Optional.") {
            VStack(spacing: 10) {
                ForEach(Self.presets) { preset in
                    let isOn = chosen?.name == preset.name
                    CheckRow(title: "\(preset.name)  ·  \(preset.timeRange)", isOn: isOn, action: {
                        withAnimation(Motion.snappy) { chosen = isOn ? nil : preset }
                    }) {
                        Image(systemName: "clock").font(.system(size: 17)).foregroundStyle(Theme.textSecondary).frame(width: 24)
                    }
                }
            }
            if let chosen {
                Panel {
                    Text("Fine-tune").eyebrow()
                    TimeRow(label: "Starts", minute: Binding(
                        get: { self.chosen?.startMinute ?? chosen.startMinute },
                        set: { self.chosen?.startMinute = $0 }))
                    TimeRow(label: "Ends", minute: Binding(
                        get: { self.chosen?.endMinute ?? chosen.endMinute },
                        set: { self.chosen?.endMinute = $0 }))
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            HStack(spacing: 8) {
                PremiumBadge()
                Text("Multiple schedules, custom days and Sleep Mode").font(LType.footnote).foregroundStyle(Theme.textSecondary)
            }
        } footer: {
            Button {
                if var s = chosen {
                    s.id = UUID()
                    model.updateConfig { $0.schedules = s.durationMinutes >= 15 ? [s] : [] }
                } else {
                    model.updateConfig { $0.schedules = [] }
                }
                next()
            } label: { ArrowLabel(chosen == nil ? "Skip for now" : "Continue") }
            .buttonStyle(chosen == nil ? .lockedSecondary : .lockedPrimary)
        }
        .onAppear { chosen = model.config.schedules.first }
    }
}

struct TimeRow: View {
    var label: String
    @Binding var minute: Int

    var body: some View {
        DatePicker(selection: Binding(
            get: { Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: .now) ?? .now },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        ), displayedComponents: .hourAndMinute) {
            Text(label).font(LType.callout).foregroundStyle(Theme.textSecondary)
        }
        .tint(Theme.accentInk)
    }
}

// MARK: - Partner

private struct PartnerStep: View {
    @Environment(AppModel.self) private var model
    var next: () -> Void

    var body: some View {
        @Bindable var model = model
        StepScaffold(
            title: "Add your accountability partner",
            subtitle: "They'll receive an unlock code by email when you're locked out."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Partner's name").font(.system(size: 14)).foregroundStyle(Theme.textSecondary)
                IconField(icon: "person", placeholder: "Sam", text: $model.draft.partnerName,
                          contentType: .name, capitalization: .words)
                Text("Partner's email").font(.system(size: 14)).foregroundStyle(Theme.textSecondary).padding(.top, 6)
                IconField(icon: "envelope", placeholder: "friend@email.com", text: $model.draft.partnerEmail,
                          contentType: .emailAddress, keyboard: .emailAddress, capitalization: .never)
            }
            InfoCard(icon: "envelope", text: "They'll get a unique code immediately when a lockout happens. Without it, apps unlock after 60 minutes.")
        } footer: {
            Button(action: next) { ArrowLabel("Continue") }
                .buttonStyle(.lockedPrimary)
                .disabled(!model.draft.hasPartner)
            Button("Add a partner later") {
                model.draft.partnerName = ""
                model.draft.partnerEmail = ""
                next()
            }
            .buttonStyle(.lockedGhost)
        }
    }
}

// MARK: - Summary

private struct SummaryStep: View {
    @Environment(AppModel.self) private var model
    var finish: () -> Void

    var body: some View {
        let c = model.config
        StepScaffold(title: "You're all set", subtitle: "Create your account to activate LOCKED. Your setup is saved to it automatically.") {
            Panel {
                VStack(spacing: 0) {
                    SpecRow(label: "Limited apps", value: "\(c.socialItemCount) selected", icon: "square.grid.2x2")
                    Divider().overlay(Theme.stroke)
                    SpecRow(label: "Daily limit", value: c.limitsEnabled ? LimitStep.describe(c.dailyLimitMinutes) : "Off", icon: "clock")
                    Divider().overlay(Theme.stroke)
                    SpecRow(label: "Lockout", value: "60 min or partner code", icon: "lock")
                    Divider().overlay(Theme.stroke)
                    SpecRow(label: "Essentials", value: c.essentialItemCount == 0 ? "None" : "\(c.essentialItemCount) always on", icon: "checkmark.shield")
                    Divider().overlay(Theme.stroke)
                    SpecRow(label: "Schedule", value: c.schedules.first.map { "\($0.name), \($0.timeRange)" } ?? "None", icon: "calendar")
                    Divider().overlay(Theme.stroke)
                    SpecRow(label: "Partner", value: model.draft.hasPartner ? model.draft.partnerName : "Not set", icon: "person.2")
                }
            }
        } footer: {
            Button(action: finish) { ArrowLabel("Create account") }.buttonStyle(.lockedPrimary)
        }
    }
}
