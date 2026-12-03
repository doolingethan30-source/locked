import SwiftUI

struct SchedulesView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: BlockSchedule?
    @State private var showPaywall = false

    private var schedules: [BlockSchedule] { model.config.schedules.filter { $0.kind == .block } }

    var body: some View {
        DetailScaffold(title: "Schedules", subtitle: "Selected apps are fully blocked during these windows. No limit, no unlock codes.") {
            if schedules.isEmpty {
                Panel {
                    Text("No schedules yet.").font(LType.callout).foregroundStyle(Theme.textSecondary)
                }
            }
            ForEach(schedules) { s in
                Button { editing = s } label: {
                    Panel {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text(s.name).font(LType.headline).foregroundStyle(Theme.textPrimary)
                                    if s.isActive(at: .now) {
                                        Text("Active").font(.system(size: 10, weight: .bold).width(.expanded)).textCase(.uppercase)
                                            .foregroundStyle(Theme.onAccent).padding(.horizontal, 7).padding(.vertical, 3)
                                            .background(Theme.accent, in: Capsule())
                                    }
                                }
                                Text("\(s.timeRange) · \(s.dayDescription)").font(LType.footnote).foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: s.enabled ? "checkmark.circle.fill" : "pause.circle")
                                .font(.system(size: 20)).foregroundStyle(s.enabled ? Theme.success : Theme.textTertiary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            Button {
                if model.config.schedules.count >= model.scheduleLimit {
                    if model.isPremium { model.show("You've reached the schedule limit.", .info) } else { showPaywall = true }
                } else {
                    editing = BlockSchedule(name: "Schedule \(schedules.count + 1)", startMinute: 9 * 60, endMinute: 17 * 60)
                }
            } label: {
                Label("Add schedule", systemImage: "plus")
            }
            .buttonStyle(.lockedSecondary)

            if !model.isPremium {
                HStack(spacing: 8) {
                    PremiumBadge()
                    Text("Up to 8 schedules with custom weekdays.").font(LType.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .sheet(item: $editing) { s in ScheduleEditor(schedule: s) }
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }
}

struct ScheduleEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var schedule: BlockSchedule
    @State private var error: String?

    private var isExisting: Bool { model.config.schedules.contains { $0.id == schedule.id } }

    var body: some View {
        NavigationStack {
            ZStack {
                LockedBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        LockedField(label: "Name", text: $schedule.name, prompt: "Work hours", capitalization: .words)
                        Panel {
                            TimeRow(label: "Starts", minute: $schedule.startMinute)
                            Divider().overlay(Theme.stroke)
                            TimeRow(label: "Ends", minute: $schedule.endMinute)
                            Divider().overlay(Theme.stroke)
                            HStack {
                                Text("Days").eyebrow()
                                if !model.isPremium { PremiumBadge() }
                            }
                            WeekdayPicker(selection: $schedule.weekdays, enabled: model.isPremium)
                            Divider().overlay(Theme.stroke)
                            Toggle(isOn: $schedule.enabled) {
                                Text("Enabled").font(LType.callout).foregroundStyle(Theme.textPrimary)
                            }
                            .tint(Theme.accent)
                        }
                        Text("Duration: \(schedule.durationMinutes / 60)h \(schedule.durationMinutes % 60)m")
                            .font(LType.footnote).foregroundStyle(Theme.textSecondary)

                        if let error { Text(error).font(LType.footnote).foregroundStyle(Theme.redline) }

                        AsyncButton {
                            do {
                                try await model.saveSchedule(schedule)
                                dismiss()
                            } catch {
                                self.error = error.localizedDescription
                            }
                        } label: { Text("Save schedule") }
                        .disabled(schedule.name.trimmingCharacters(in: .whitespaces).isEmpty)

                        if isExisting {
                            Button("Delete schedule", role: .destructive) {
                                Task { await model.deleteSchedule(schedule); dismiss() }
                            }
                            .buttonStyle(.lockedDestructive)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle(isExisting ? "Edit schedule" : "New schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDragIndicator(.visible)
    }
}
