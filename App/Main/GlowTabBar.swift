import SwiftUI

/// Floating capsule tab bar. A glowing line runs along the bottom edge and rises
/// into a smooth hump around the selected tab; the hump springs to the new tab
/// when you tap.
struct GlowTabBar<Item: Hashable & Identifiable>: View {
    let items: [Item]
    let selection: Item
    let title: (Item) -> String
    let icon: (Item, Bool) -> String
    let onSelect: (Item) -> Void

    private let height: CGFloat = 66
    private let inset: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            let count = CGFloat(max(items.count, 1))
            let slot = (geo.size.width - inset * 2) / count
            let index = CGFloat(items.firstIndex(of: selection) ?? 0)
            let center = inset + slot * (index + 0.5)

            ZStack {

                // Soft fill inside the hump.
                HumpShape(center: center, slot: slot, closed: true)
                    .fill(LinearGradient(colors: [Theme.accent.opacity(0.22), Theme.accent.opacity(0.02)],
                                         startPoint: .top, endPoint: .bottom))
                // Glowing line.
                HumpShape(center: center, slot: slot, closed: false)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .shadow(color: Theme.accent.opacity(0.75), radius: 5)
                    .shadow(color: Theme.accent.opacity(0.35), radius: 10)

                HStack(spacing: 0) {
                    ForEach(items) { item in
                        let selected = item == selection
                        Button { onSelect(item) } label: {
                            VStack(spacing: 3) {
                                Image(systemName: icon(item, selected))
                                    .font(.system(size: 20, weight: selected ? .semibold : .regular))
                                    .symbolEffect(.bounce.down, value: selected)
                                    .frame(height: 24)
                                Circle()
                                    .fill(Theme.accent)
                                    .frame(width: 4, height: 4)
                                    .opacity(selected ? 1 : 0)
                                    .scaleEffect(selected ? 1 : 0.2)
                                Text(title(item))
                                    .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                            }
                            .foregroundStyle(selected ? Theme.textPrimary : Theme.textSecondary)
                            .offset(y: selected ? -3 : 0)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TabPressStyle())
                        .accessibilityLabel(title(item))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, inset)
            }
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Theme.titaniumEdge, lineWidth: 1))
            .background(
                Capsule()
                    .fill(Theme.surface)
                    .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            )
            .animation(.spring(response: 0.42, dampingFraction: 0.74), value: selection)
        }
        .frame(height: height)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

private struct TabPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Bottom line that follows the capsule's lower edge (including its rounded ends)
/// and rises into a smooth bell-shaped hump centred on `center`. The hump and the
/// capsule edge merge naturally at the ends. `closed` returns the area under the
/// hump for filling.
struct HumpShape: Shape {
    var center: CGFloat
    var slot: CGFloat
    var closed: Bool

    var animatableData: CGFloat {
        get { center }
        set { center = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let inset: CGFloat = 3
        let r = rect.height / 2
        let ring = r - inset
        let base = rect.maxY - inset
        let top = rect.minY + 7
        let lift = base - top
        let half = min(slot * 0.58, 54)

        // Lower edge of the capsule, inset, as a function of x.
        func edge(_ x: CGFloat) -> CGFloat {
            if x < rect.minX + r {
                let dx = rect.minX + r - x
                return rect.midY + (max(ring * ring - dx * dx, 0)).squareRoot()
            }
            if x > rect.maxX - r {
                let dx = x - (rect.maxX - r)
                return rect.midY + (max(ring * ring - dx * dx, 0)).squareRoot()
            }
            return base
        }
        // Smooth bell (raised cosine).
        func hump(_ x: CGFloat) -> CGFloat {
            let u = abs(x - center) / half
            // Beyond the bell, keep falling below the edge so the blend stays continuous.
            guard u < 1 else { return base + 40 * (u - 1) }
            return base - lift * (1 + cos(.pi * u)) / 2
        }

        // Start/end where the edge sits ~40% of the radius below the middle.
        let startDx = (max(ring * ring - (0.4 * r) * (0.4 * r), 0)).squareRoot()
        let x0 = rect.minX + r - startDx
        let x1 = rect.maxX - r + startDx
        let step: CGFloat = 1.5

        // Smooth minimum, so the hump blends into the rounded ends without a notch.
        func blend(_ x: CGFloat) -> CGFloat {
            let a = Double(edge(x)), b = Double(hump(x)), k = 2.0
            let m = Swift.min(a, b)
            return CGFloat(m - k * log(exp(-(a - m) / k) + exp(-(b - m) / k)))
        }

        var curve: [CGPoint] = []
        var x = x0
        while x <= x1 {
            curve.append(CGPoint(x: x, y: blend(x)))
            x += step
        }
        curve.append(CGPoint(x: x1, y: blend(x1)))

        var p = Path()
        if closed {
            // Area between the hump and the capsule edge.
            let lo = max(center - half, x0), hi = min(center + half, x1)
            let pts = curve.filter { $0.x >= lo && $0.x <= hi }
            guard let first = pts.first else { return p }
            p.move(to: first)
            p.addLines(pts)
            var back = hi
            while back >= lo {
                p.addLine(to: CGPoint(x: back, y: edge(back)))
                back -= step
            }
            p.closeSubpath()
        } else {
            p.addLines(curve)
        }
        return p
    }
}
