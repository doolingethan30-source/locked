import SwiftUI

/// Men's / Women's Mode chooser. Each card previews its own identity's
/// colours explicitly, independent of the identity currently applied.
struct IdentityPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    var compact = false

    var body: some View {
        HStack(spacing: 10) {
            ForEach(ThemeIdentity.allCases) { identity in
                card(identity)
            }
        }
        .sensoryFeedback(.selection, trigger: model.identity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Style")
    }

    private func card(_ identity: ThemeIdentity) -> some View {
        let selected = model.identity == identity
        return Button {
            model.setIdentity(identity)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                preview(identity)
                    .frame(height: compact ? 54 : 70)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(identity.title)
                        .font(identity == .women ? .system(size: 16, weight: .medium, design: .serif) : .system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    if !compact {
                        Text(identity.tagline).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous)
                    .strokeBorder(selected ? Theme.accentIcon : Theme.stroke, lineWidth: selected ? 1.5 : 1)
            )
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.accentIcon, Theme.surface)
                        .padding(6)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .scaleEffect(selected ? 1 : 0.98)
            .animation(Motion.snappy, value: selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(identity.title) style, \(identity.tagline)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func preview(_ identity: ThemeIdentity) -> some View {
        let dark = scheme == .dark
        switch identity {
        case .original:
            ZStack {
                LinearGradient(colors: dark ? [Color(hex: 0x1A1A1B), Color(hex: 0x070707)] : [Color(hex: 0xFFFFFF), Color(hex: 0xE6E6E8)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: 8) {
                    miniMark([Color(hex: Palette.modenaBright), Color(hex: 0xF5C400)])
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().fill(Color(hex: Palette.modena)).frame(width: 46, height: 6)
                        Capsule().fill(dark ? Color.white.opacity(0.25) : Color.black.opacity(0.15)).frame(width: 30, height: 4)
                    }
                }
            }
        case .women:
            ZStack {
                LinearGradient(colors: dark ? [Color(hex: 0x2A1F23), Color(hex: WomenPalette.espresso)] : [Color(hex: 0xFFFDFB), Color(hex: 0xF4E8E2)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color(hex: WomenPalette.blush).opacity(dark ? 0.25 : 0.45), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 70)
                HStack(spacing: 8) {
                    miniMark([Color(hex: WomenPalette.champagneLight), Color(hex: WomenPalette.champagneDeep)])
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().fill(Color(hex: WomenPalette.blush)).frame(width: 46, height: 6)
                        Capsule().fill(Color(hex: WomenPalette.champagne).opacity(0.6)).frame(width: 30, height: 4)
                    }
                }
            }
        }
    }

    private func miniMark(_ colors: [Color]) -> some View {
        HStack(spacing: -5) {
            ForEach(0..<2, id: \.self) { _ in
                Parallelogram().fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                    .frame(width: 14, height: 20)
            }
        }
    }
}
