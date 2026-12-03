import SwiftUI
import DeviceActivity
import FamilyControls

struct TodayView: View {
    @Environment(AppModel.self) private var model
    var openModes: () -> Void

    var body: some View {
        if model.isLocked {
            LockoutScreen()
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
        } else {
            HomeView(openModes: openModes)
                .transition(.opacity)
        }
    }
}

// MARK: - Home

private struct HomeView: View {
    @Environment(AppModel.self) private var model
    var openModes: () -> Void

    @State private var showPaywall = false
    @State private var showAppPicker = false
    @State private var pickerSelection = FamilyActivitySelection()
    @State private var filterRefresh = Date.now
    @State private var showProtectionIntro = false
    @State private var openProtection = false

    var body: some View {
        ZStack {
            LockedBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    if model.authorizationStatus != .approved && model.phase == .main {
                        protectionOffBanner
                    } else if model.config.limitsEnabled && (model.selectionsNeedRestore || !model.config.hasBlockedContent) {
                        restoreBanner
                    }

                    if model.config.limitsEnabled {
                        dashboard
                    } else {
                        limitOffCard
                    }

                    if let focus = model.lockState.focus {
                        FocusActivePanel(session: focus)
                    } else if let schedule = model.activeSchedules.first {
                        scheduleBanner(schedule)
                    }

                    partnerCard
                    if model.isPremium { protectionCard } else { premiumCard }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .refreshable { await model.onForeground(); filterRefresh = .now }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .familyActivityPicker(isPresented: $showAppPicker, selection: $pickerSelection)
        .onChange(of: showAppPicker) { _, open in
            if !open, pickerSelection.applicationTokens.count + pickerSelection.categoryTokens.count > 0 {
                Task {
                    await model.setSelections(social: pickerSelection)
                    await model.activateProtection()
                }
            }
        }
        .navigationDestination(isPresented: $openProtection) { AdultProtectionView() }
        .sheet(isPresented: $showProtectionIntro) {
            ProtectionIntroSheet(openProtection: { openProtection = true })
        }
        .onChange(of: model.isPremium, initial: true) { _, premium in
            if premium && model.protection.shouldShowIntro { showProtectionIntro = true }
        }
    }

    private var header: some View {
        HStack {
            Wordmark(size: 17)
            Spacer()
            NavigationLink { ActivityView() } label: {
                Image(systemName: "bell")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Lockout history")
        }
        .padding(.top, 6)
    }

    // MARK: Dashboard

    @ViewBuilder
    private var dashboard: some View {
        let config = model.config
        if config.hasBlockedContent && model.authorizationStatus == .approved {
            DeviceActivityReport(.dashboard, filter: twoWeekFilter(config))
                .frame(height: 438)
                // The report is a remote view; letting it take touches made scrolling stick
                // whenever a swipe started on it. It has nothing to tap, so pass touches through.
                .allowsHitTesting(false)
                .id(filterRefresh)
        } else {
            DashboardContent(model: .placeholder(limit: config.dailyLimitMinutes))
                .opacity(0.7)
        }
        if let pending = config.pendingLimit {
            Label("Limit rises to \(pending.minutes) min tomorrow", systemImage: "clock.arrow.circlepath")
                .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
        }
    }

    private func twoWeekFilter(_ config: LockedConfig) -> DeviceActivityFilter {
        let cal = Calendar.current
        let end = cal.dateInterval(of: .day, for: .now)?.end ?? .now
        let start = cal.date(byAdding: .day, value: -14, to: end) ?? .now
        return DeviceActivityFilter(
            segment: .daily(during: DateInterval(start: start, end: end)),
            users: .all,
            devices: .init([.iPhone]),
            applications: config.socialSelection.applicationTokens.subtracting(config.essentialSelection.applicationTokens),
            categories: config.socialSelection.categoryTokens,
            webDomains: config.socialSelection.webDomainTokens
        )
    }

    // MARK: Banners

    private var protectionOffBanner: some View {
        Panel(highlight: Theme.redline) {
            Label("Protection is off", systemImage: "exclamationmark.shield.fill")
                .font(LType.headline).foregroundStyle(Theme.redline)
            Text("LOCKED no longer has Screen Time access, so your limits aren't enforced. Your partner has been notified.")
                .font(LType.callout).foregroundStyle(Theme.textSecondary)
            AsyncButton(style: .locked(.primary, compact: true)) {
                await model.reenableProtection()
            } label: { Text("Re-enable") }
        }
    }

    private var restoreBanner: some View {
        Panel(highlight: Theme.accent) {
            Label("Set up this iPhone", systemImage: "iphone.gen3")
                .font(LType.headline).foregroundStyle(Theme.textPrimary)
            Text("Choose the social apps to limit on this device. App choices are device-specific in iOS.")
                .font(LType.callout).foregroundStyle(Theme.textSecondary)
            Button("Choose apps") {
                pickerSelection = model.config.socialSelection
                showAppPicker = true
            }
            .buttonStyle(.locked(.primary, compact: true))
        }
    }

    private var limitOffCard: some View {
        Panel {
            HStack(spacing: 14) {
                Image(systemName: "gauge.with.needle")
                    .font(.system(size: 24)).foregroundStyle(Theme.accentIcon)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Daily limit is off").font(LType.headline).foregroundStyle(Theme.textPrimary)
                    Text("Your apps won't lock after scrolling. Content Protection still works.")
                        .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
            }
            AsyncButton(style: .locked(.secondary, compact: true)) {
                await model.setDailyLimitEnabled(true)
            } label: { Text("Turn on daily limit") }
        }
    }

    private func scheduleBanner(_ s: BlockSchedule) -> some View {
        Panel(highlight: Theme.accent) {
            HStack(spacing: 14) {
                Image(systemName: s.kind == .sleep ? "moon.stars" : "clock.badge.checkmark")
                    .font(.system(size: 24)).foregroundStyle(Theme.accentIcon)
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.kind == .sleep ? "Sleep Mode" : s.name).font(LType.headline).foregroundStyle(Theme.textPrimary)
                    Text("Blocking until \(BlockSchedule.timeString(s.endMinute))").font(LType.footnote).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }
        }
    }

    // MARK: Cards

    private var partnerCard: some View {
        NavigationLink { PartnersView() } label: {
            Panel {
                HStack(spacing: 14) {
                    Image(systemName: model.partners.isEmpty ? "person.badge.plus" : "person.2")
                        .font(.system(size: 20)).foregroundStyle(Theme.accentIcon).frame(width: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        if let partner = model.partners.first(where: { !$0.isDeclined }) {
                            Text("Accountability partner").font(LType.footnote).foregroundStyle(Theme.textSecondary)
                            Text(partner.name + (model.partners.count > 1 ? " +\(model.partners.count - 1)" : ""))
                                .font(LType.headline).foregroundStyle(Theme.textPrimary)
                        } else {
                            Text("Add an accountability partner").font(LType.headline).foregroundStyle(Theme.textPrimary)
                            Text("Without one, lockouts can't end early.").font(LType.footnote).foregroundStyle(Theme.textSecondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var protectionCard: some View {
        let p = model.protection
        let on = p.server?.enabled ?? true
        return Button { openProtection = true } label: {
            Panel {
                HStack(spacing: 14) {
                    Image(systemName: on ? "checkmark.shield" : "exclamationmark.shield")
                        .font(.system(size: 22)).foregroundStyle(on ? Theme.accentIcon : Theme.redline).frame(width: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Content Protection").font(LType.footnote).foregroundStyle(Theme.textSecondary)
                        Text(on ? (p.needsDNSSetup ? "Finish SafeSearch setup" : "Adult content blocked") : "Off")
                            .font(LType.headline).foregroundStyle(Theme.textPrimary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var premiumCard: some View {
        Button { showPaywall = true } label: {
            Panel(highlight: Theme.accent) {
                HStack(spacing: 14) {
                    Image(systemName: "crown").font(.system(size: 22)).foregroundStyle(Theme.accentIcon).frame(width: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("LOCKED Premium").font(LType.headline).foregroundStyle(Theme.textPrimary)
                        Text("Content Protection, Focus & Sleep, schedules and more").font(LType.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Lockout (full screen)

struct LockoutScreen: View {
    @Environment(AppModel.self) private var model
    @State private var showCode = false

    var body: some View {
        ZStack {
            LockedBackground()
            if let lockout = model.lockState.lockout {
                VStack(spacing: 0) {
                    Spacer()
                    Image(systemName: "lock")
                        .font(.system(size: 64, weight: ThemeIdentity.isWomen ? .ultraLight : .regular))
                        .foregroundStyle(Theme.accentIcon)
                        .symbolEffect(.pulse, options: .repeating.speed(0.4))
                        .padding(.bottom, 26)
                    Text(lockout.stage == 0 ? "You're locked out." : "Locked again.")
                        .font(LType.display(30)).foregroundStyle(Theme.textPrimary)
                    Text(message(lockout))
                        .font(.system(size: 16)).foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                        .padding(.top, 14)

                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        VStack(spacing: 6) {
                            Text("Unlocks automatically in").font(.system(size: 15)).foregroundStyle(Theme.textPrimary)
                            Text(Duration.seconds(lockout.remaining(at: context.date)).formatted(.time(pattern: .minuteSecond)))
                                .font(LType.hero(40))
                                .foregroundStyle(Theme.accentNumber)
                                .contentTransition(.numericText(countsDown: true))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous).strokeBorder(Theme.titaniumEdge, lineWidth: 1))
                    }
                    .padding(.top, 30)

                    if lockout.codeStatus != .noPartner {
                        Button("Enter Unlock Code") { showCode = true }
                            .buttonStyle(.lockedTonal)
                            .padding(.top, 22)
                    } else {
                        NavigationLink { PartnersView() } label: { Text("Add a partner for next time") }
                            .buttonStyle(.lockedSecondary)
                            .padding(.top, 22)
                    }
                    Spacer()
                    Text("Auto-unlocks at \(lockout.autoUnlockAt.formatted(date: .omitted, time: .shortened))")
                        .font(LType.footnote).foregroundStyle(Theme.textTertiary)
                        .padding(.bottom, 12)
                }
                .padding(.horizontal, 24)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showCode) {
            ZStack {
                LockedBackground()
                ScrollView { LockoutPanel().padding(20) }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .onChange(of: model.isLocked) { _, locked in if !locked { showCode = false } }
    }

    private func message(_ l: ActiveLockout) -> String {
        switch l.codeStatus {
        case .noPartner:
            return "Your daily social media limit has been reached. Add an accountability partner to unlock early next time."
        case .sent:
            return "Your daily social media limit has been reached. Your accountability partner has been emailed a unique unlock code."
        case .pending, .failed:
            return "Your daily social media limit has been reached. We're sending your accountability partner a unique unlock code."
        }
    }
}

// MARK: - Focus active

struct FocusActivePanel: View {
    @Environment(AppModel.self) private var model
    let session: FocusSession

    var body: some View {
        Panel(highlight: Theme.accent) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, session.endsAt.timeIntervalSince(context.date))
                HStack(spacing: 14) {
                    Image(systemName: "scope").font(.system(size: 24)).foregroundStyle(Theme.accentIcon)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Focus Mode").font(LType.headline).foregroundStyle(Theme.textPrimary)
                        Text("Only essentials until \(session.endsAt.formatted(date: .omitted, time: .shortened))")
                            .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Text(Duration.seconds(remaining).formatted(.time(pattern: remaining >= 3600 ? .hourMinuteSecond : .minuteSecond)))
                        .font(LType.numeric(22)).foregroundStyle(Theme.textPrimary)
                }
            }
            if !model.config.strictActive {
                Button("End early") { model.endFocusEarly() }
                    .buttonStyle(.locked(.ghost, compact: true))
            }
        }
    }
}
