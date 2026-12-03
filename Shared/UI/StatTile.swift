import SwiftUI

struct StatTile: View {
    var label: String
    var value: String
    var unit: String? = nil
    var tint: Color = Theme.textPrimary
    var icon: String? = nil

    var body: some View {
        VStack(spacing: 8) {
            if let icon {
                Image(systemName: icon).font(.system(size: 22, weight: ThemeIdentity.isWomen ? .light : .regular)).foregroundStyle(Theme.accentIcon)
            }
            Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.textPrimary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 14, weight: .semibold)).foregroundStyle(tint)
                    .contentTransition(.numericText())
                if let unit { Text(unit).font(.system(size: 14, weight: .semibold)).foregroundStyle(tint) }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous).strokeBorder(Theme.titaniumEdge, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

