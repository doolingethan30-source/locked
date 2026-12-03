import SwiftUI
import FamilyControls
import ManagedSettings

/// Rotary limit selector — drag around the dial like a drive-mode knob.
struct LimitDial: View {
    @Binding var minutes: Int
    var range: ClosedRange<Int> = 5...240
    var step: Int = 5
    var caption = "Daily limit"

    private let start: Double = 135
    private let sweep: Double = 270

    private var fraction: Double {
        Double(minutes - range.lowerBound) / Double(range.upperBound - range.lowerBound)
    }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let r = side / 2 - 22
            ZStack {
                Circle()
                    .fill(Theme.surfaceSunken)
                    .overlay(Circle().strokeBorder(Theme.titaniumEdge, lineWidth: 1.5))
                    .padding(6)

                GaugeArc(startAngle: start, endAngle: start + sweep)
                    .stroke(Theme.stroke, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .padding(22)

                GaugeArc(startAngle: start, endAngle: start + sweep * fraction)
                    .stroke(Theme.modenaGradient, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .padding(22)
                    .shadow(color: Theme.accent.opacity(0.5), radius: 8)

                ForEach(0...24, id: \.self) { i in
                    Capsule()
                        .fill(Double(i) / 24 <= fraction ? Theme.accentInk : Theme.textTertiary.opacity(0.6))
                        .frame(width: i % 6 == 0 ? 2 : 1, height: i % 6 == 0 ? 9 : 5)
                        .offset(y: -(r - 22))
                        .rotationEffect(.degrees(start + sweep * Double(i) / 24 + 90))
                }

                // Knob
                let angle = Angle.degrees(start + sweep * fraction).radians
                Circle()
                    .fill(Theme.surfaceRaised)
                    .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 3))
                    .frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                    .offset(x: r * cos(angle), y: r * sin(angle))

                VStack(spacing: 2) {
                    Text(Self.format(minutes))
                        .font(LType.numeric(side * 0.2, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .contentTransition(.numericText(value: Double(minutes)))
                    Text(minutes >= 60 ? caption : "Minutes · \(caption)").eyebrow()
                }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                    update(for: value.location, center: center)
                }
            )
        }
        .aspectRatio(1, contentMode: .fit)
        .sensoryFeedback(.selection, trigger: minutes)
        .accessibilityElement()
        .accessibilityLabel(caption)
        .accessibilityValue(Self.format(minutes))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: minutes = min(range.upperBound, minutes + step)
            case .decrement: minutes = max(range.lowerBound, minutes - step)
            @unknown default: break
            }
        }
    }

    private func update(for point: CGPoint, center: CGPoint) {
        var deg = atan2(point.y - center.y, point.x - center.x) * 180 / .pi
        if deg < 0 { deg += 360 }
        var rel = deg - start
        if rel < 0 { rel += 360 }
        if rel > sweep { rel = rel - sweep < (360 - sweep) / 2 ? sweep : 0 }
        let raw = Double(range.lowerBound) + rel / sweep * Double(range.upperBound - range.lowerBound)
        let snapped = Int((raw / Double(step)).rounded()) * step
        let clamped = min(range.upperBound, max(range.lowerBound, snapped))
        if clamped != minutes {
            withAnimation(Motion.snappy) { minutes = clamped }
        }
    }

    static func format(_ m: Int) -> String {
        m >= 60 ? (m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)") : "\(m)"
    }
}

/// Segmented "gear" progress indicator for onboarding.
struct GearProgress: View {
    var current: Int
    var total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { i in
                Capsule()
                    .fill(i <= current ? AnyShapeStyle(Theme.modenaGradient) : AnyShapeStyle(Theme.stroke))
                    .frame(width: i == current ? 26 : 10, height: 4)
            }
        }
        .animation(Motion.snappy, value: current)
        .accessibilityLabel("Step \(current + 1) of \(total)")
    }
}

/// Icons for chosen apps/categories/sites (rendered by the system from opaque tokens).
struct SelectionStrip: View {
    var selection: FamilyActivitySelection
    var emptyText = "Nothing selected"
    var max = 8

    var body: some View {
        let apps = Array(selection.applicationTokens)
        let cats = Array(selection.categoryTokens)
        let total = apps.count + cats.count + selection.webDomainTokens.count
        HStack(spacing: -6) {
            if total == 0 {
                Text(emptyText).font(LType.footnote).foregroundStyle(Theme.textTertiary)
            }
            ForEach(Array(apps.prefix(max).enumerated()), id: \.offset) { _, token in
                Label(token).labelStyle(.iconOnly)
                    .frame(width: 34, height: 34)
                    .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.surface, lineWidth: 2))
            }
            ForEach(Array(cats.prefix(Swift.max(0, max - apps.count)).enumerated()), id: \.offset) { _, token in
                Label(token).labelStyle(.iconOnly)
                    .frame(width: 34, height: 34)
                    .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.surface, lineWidth: 2))
            }
            if total > max {
                Text("+\(total - max)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 34, height: 34)
                    .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
    }
}

/// The "//" mark: two slanted signal-yellow bars.
struct LogoMark: View {
    var size: CGFloat = 40

    var body: some View {
        HStack(spacing: -size * 0.22) {
            ForEach(0..<2, id: \.self) { _ in
                Parallelogram()
                    .fill(Theme.markGradient)
                    .frame(width: size * 0.72, height: size)
            }
        }
        .shadow(color: Theme.accentIcon.opacity(ThemeIdentity.isWomen ? 0.18 : 0.25), radius: size * 0.2)
        .accessibilityHidden(true)
    }
}

struct Parallelogram: Shape {
    func path(in r: CGRect) -> Path {
        let slant = r.height * 0.38
        var p = Path()
        p.move(to: CGPoint(x: r.minX + slant, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - slant, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// LOCKED wordmark: extended, widely spaced letterforms.
struct Wordmark: View {
    var size: CGFloat = 28
    var showsMark = false

    var body: some View {
        HStack(spacing: size * 0.5) {
            if showsMark { LogoMark(size: size * 1.1) }
            Text("LOCKED")
                .font(LType.wordmark(size))
                .tracking(size * (ThemeIdentity.isWomen ? 0.5 : 0.42))
                .foregroundStyle(Theme.textPrimary)
        }
        .accessibilityElement()
        .accessibilityLabel("LOCKED")
    }
}

/// Spec-sheet row (label left, value right) used in summaries.
struct SpecRow: View {
    var label: String
    var value: String
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accentIcon)
                    .frame(width: 22)
            }
            Text(label).font(LType.callout).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 11)
    }
}
