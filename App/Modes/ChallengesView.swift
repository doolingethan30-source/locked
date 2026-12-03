import SwiftUI

struct ChallengesView: View {
    @Environment(AppModel.self) private var model
    @State private var showCustom = false

    private struct Template: Identifiable {
        let id = UUID()
        let title: String
        let kind: String
        let days: Int
        let detail: String
        let icon: String
        let targetFactor: Double?
    }

    private let templates: [Template] = [
        Template(title: "7 Clean Days", kind: "lockout_free", days: 7,
                 detail: "Stay under your limit every day for a week.", icon: "checkmark.seal.fill", targetFactor: nil),
        Template(title: "Halve It", kind: "limit", days: 7,
                 detail: "Cut your daily limit in half for 7 days.", icon: "divide.circle.fill", targetFactor: 0.5),
        Template(title: "No Shortcuts", kind: "strict", days: 14,
                 detail: "Two weeks without asking for an unlock code.", icon: "figure.walk.motion", targetFactor: nil),
        Template(title: "30-Day Reset", kind: "lockout_free", days: 30,
                 detail: "A full month of staying in control.", icon: "flag.checkered", targetFactor: nil),
    ]

    private var active: [ChallengeRow] { model.challenges.filter { $0.status == "active" } }
    private var past: [ChallengeRow] { model.challenges.filter { $0.status != "active" } }

    var body: some View {
        DetailScaffold(title: "Challenges", subtitle: "Structured goals that build real streaks. A day counts when you finish it without a lockout.") {
            if !active.isEmpty {
                SectionHeader(title: "In progress")
                ForEach(active) { c in ChallengeCard(challenge: c, progress: model.progress(for: c)) }
            }

            SectionHeader(title: "Start a challenge", trailing: "Custom") { showCustom = true }
            ForEach(templates) { t in
                Panel {
                    HStack(spacing: 14) {
                        Image(systemName: t.icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.accentInk)
                            .frame(width: 44, height: 44).background(Theme.surfaceSunken, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t.title).font(LType.headline).foregroundStyle(Theme.textPrimary)
                            Text(t.detail).font(LType.footnote).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        AsyncButton(style: .locked(.secondary, compact: true)) {
                            let target = t.targetFactor.map { max(5, Int(Double(model.config.dailyLimitMinutes) * $0) / 5 * 5) }
                            do {
                                try await model.createChallenge(title: t.title, kind: t.kind, targetMinutes: target, days: t.days)
                                model.show("\(t.title) started. Day 1 begins now.", .success)
                            } catch {
                                model.show(error.localizedDescription, .error)
                            }
                        } label: { Text("Start") }
                        .fixedSize()
                    }
                }
            }

            if !past.isEmpty {
                SectionHeader(title: "History")
                ForEach(past) { c in
                    HStack {
                        Image(systemName: c.status == "completed" ? "trophy.fill" : "xmark.circle")
                            .foregroundStyle(c.status == "completed" ? Theme.accentInk : Theme.textTertiary)
                        Text(c.title).font(LType.callout).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text(c.status.capitalized).font(LType.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.horizontal, 6)
                }
            }
        }
        .sheet(isPresented: $showCustom) { CustomChallengeSheet() }
    }
}

struct ChallengeCard: View {
    @Environment(AppModel.self) private var model
    let challenge: ChallengeRow
    let progress: ChallengeProgress
    @State private var confirmAbandon = false

    var body: some View {
        Panel(highlight: Theme.accent) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(challenge.title).font(LType.title(18)).foregroundStyle(Theme.textPrimary)
                    Text("\(progress.succeededDays) of \(challenge.durationDays) days" +
                         (challenge.targetMinutes.map { " · \($0) min limit" } ?? ""))
                        .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text("\(Int(progress.fraction * 100))%").font(LType.numeric(26, weight: .bold)).foregroundStyle(Theme.accentInk)
            }
            // Day pips
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: min(10, challenge.durationDays)), spacing: 5) {
                ForEach(Array(progress.dayResults.enumerated()), id: \.offset) { _, result in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(result == true ? AnyShapeStyle(Theme.modenaGradient)
                              : result == false ? AnyShapeStyle(Theme.redline) : AnyShapeStyle(Theme.stroke))
                        .frame(height: 8)
                }
            }
            Button("Abandon") { confirmAbandon = true }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textTertiary)
        }
        .confirmationDialog("Abandon \(challenge.title)?", isPresented: $confirmAbandon, titleVisibility: .visible) {
            Button("Abandon challenge", role: .destructive) { Task { await model.abandonChallenge(challenge) } }
        }
    }
}

private struct CustomChallengeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var target = 45
    @State private var days = 7

    var body: some View {
        NavigationStack {
            ZStack {
                LockedBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        LockedField(label: "Challenge name", text: $title, prompt: "Exam season", capitalization: .words)
                        Panel {
                            Stepper(value: $target, in: 5...240, step: 5) {
                                SpecRow(label: "Daily limit", value: "\(target) min")
                            }
                            Divider().overlay(Theme.stroke)
                            Stepper(value: $days, in: 3...90) {
                                SpecRow(label: "Duration", value: "\(days) days")
                            }
                        }
                        Text("Your daily limit drops to \(target) min while the challenge runs (if lower than today's).")
                            .font(LType.footnote).foregroundStyle(Theme.textSecondary)
                        AsyncButton {
                            do {
                                try await model.createChallenge(title: title.trimmingCharacters(in: .whitespaces),
                                                                kind: "custom", targetMinutes: target, days: days)
                                dismiss()
                            } catch {
                                model.show(error.localizedDescription, .error)
                            }
                        } label: { Text("Start challenge") }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Custom challenge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
