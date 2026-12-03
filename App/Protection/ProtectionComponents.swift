import SwiftUI

/// Machined shield emblem: carbon body, titanium edge, Modena core.
struct ShieldEmblem: View {
    var active: Bool
    var size: CGFloat = 92
    var body: some View {
        ZStack {
            // Static halo (a looping blur animation here made scrolling stutter).
            Circle()
                .fill(RadialGradient(colors: [Theme.accent.opacity(active ? 0.22 : 0), .clear],
                                     center: .center, startRadius: 0, endRadius: size * 0.68))
                .frame(width: size * 1.35, height: size * 1.35)
            ShieldShape()
                .fill(Color.themed(original: (Palette.carbon900, Palette.carbon900), women: (WomenPalette.aubergine, WomenPalette.plum)))
                .overlay(CarbonWeave(cell: 5).clipShape(ShieldShape()).opacity(ThemeIdentity.isWomen ? 0 : 1))
                .overlay(ShieldShape().stroke(Theme.titaniumEdge, lineWidth: 2))
                .frame(width: size * 0.82, height: size)
                .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
            Image(systemName: active ? "checkmark" : "exclamationmark")
                .font(.system(size: size * 0.32, weight: .heavy))
                .foregroundStyle(active ? Theme.accent : Theme.redline)
                .offset(y: -size * 0.03)
        }
        .drawingGroup()
        .accessibilityHidden(true)
    }
}

struct ShieldShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + h * 0.16),
                   control1: CGPoint(x: r.midX + w * 0.22, y: r.minY + h * 0.08),
                   control2: CGPoint(x: r.maxX - w * 0.12, y: r.minY + h * 0.14))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + h * 0.48))
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY),
                   control1: CGPoint(x: r.maxX, y: r.minY + h * 0.76),
                   control2: CGPoint(x: r.midX + w * 0.28, y: r.maxY - h * 0.08))
        p.addCurve(to: CGPoint(x: r.minX, y: r.minY + h * 0.48),
                   control1: CGPoint(x: r.midX - w * 0.28, y: r.maxY - h * 0.08),
                   control2: CGPoint(x: r.minX, y: r.minY + h * 0.76))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + h * 0.16))
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY),
                   control1: CGPoint(x: r.minX + w * 0.12, y: r.minY + h * 0.14),
                   control2: CGPoint(x: r.midX - w * 0.22, y: r.minY + h * 0.08))
        p.closeSubpath()
        return p
    }
}

/// Coverage chip: what's enforced vs restricted vs not possible on iOS.
enum CoverageLevel {
    case enforced, partial, restricted, off

    var label: String {
        switch self {
        case .enforced: return "Blocked"
        case .partial: return "Action needed"
        case .restricted: return "Restricted"
        case .off: return "Off"
        }
    }

    var color: Color {
        switch self {
        case .enforced: return Theme.success
        case .partial: return Theme.accentInk
        case .restricted: return Theme.textSecondary
        case .off: return Theme.redline
        }
    }
}

struct CoverageRow: View {
    var icon: String
    var title: String
    var detail: String
    var level: CoverageLevel

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.accentInk)
                .frame(width: 36, height: 36)
                .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title).font(LType.headline).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(level.label)
                        .font(.system(size: 10, weight: .heavy).width(.expanded))
                        .textCase(.uppercase)
                        .foregroundStyle(level.color)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(level.color.opacity(0.12), in: Capsule())
                }
                Text(detail).font(LType.footnote).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

/// Toggle row where switching OFF may require partner approval (shown with a lock).
struct GuardedToggleRow: View {
    var title: String
    var detail: String
    var isOn: Bool
    var guardedWhenOn = true
    var action: (Bool) -> Void

    var body: some View {
        Button { action(!isOn) } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title).font(LType.body).foregroundStyle(Theme.textPrimary)
                        if isOn && guardedWhenOn {
                            Image(systemName: "lock.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.textTertiary)
                        }
                    }
                    Text(detail).font(LType.footnote).foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Capsule()
                    .fill(isOn ? AnyShapeStyle(Theme.modenaGradient) : AnyShapeStyle(Theme.strokeStrong))
                    .frame(width: 50, height: 30)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 24, height: 24).padding(3)
                            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    }
                    .animation(Motion.snappy, value: isOn)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: isOn)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityHint(isOn && guardedWhenOn ? "Turning off needs partner approval" : "")
        .accessibilityAddTraits(.isButton)
    }
}
