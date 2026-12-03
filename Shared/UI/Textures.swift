import SwiftUI

/// 2×2 twill forged-carbon weave, drawn procedurally (no image assets).
struct CarbonWeave: View {
    var cell: CGFloat = 7
    var intensity: Double = 1

    var body: some View {
        Canvas { ctx, size in
            let light = Color.white.opacity(0.055 * intensity)
            let dark = Color.black.opacity(0.35 * intensity)
            let cols = Int(size.width / cell) + 2
            let rows = Int(size.height / cell) + 2
            for row in 0..<rows {
                for col in 0..<cols {
                    let rect = CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    // 2/2 twill: pairs of cells alternate orientation, shifted one cell per row.
                    let horizontal = (col + row) % 4 < 2
                    let start = horizontal ? CGPoint(x: rect.minX, y: rect.midY) : CGPoint(x: rect.midX, y: rect.minY)
                    let end = horizontal ? CGPoint(x: rect.maxX, y: rect.midY) : CGPoint(x: rect.midX, y: rect.maxY)
                    ctx.fill(Path(rect.insetBy(dx: 0.25, dy: 0.25)),
                             with: .linearGradient(Gradient(colors: [dark, light, dark]), startPoint: start, endPoint: end))
                }
            }
        }
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Fine brushed-titanium grain for light mode surfaces.
struct BrushedTitanium: View {
    var body: some View {
        Canvas { ctx, size in
            var seed: UInt64 = 0x9E3779B97F4A7C15
            var y: CGFloat = 0
            while y < size.height {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let v = Double((seed >> 33) % 1000) / 1000
                let line = Path(CGRect(x: 0, y: y, width: size.width, height: 0.6))
                ctx.fill(line, with: .color(v > 0.5 ? Color.white.opacity(0.5 * v) : Color.black.opacity(0.025 * (1 - v))))
                y += 1.2
            }
        }
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Crumpled matte finish: soft, deterministic light/shadow folds.
struct MatteTexture: View {
    var dark: Bool

    var body: some View {
        Canvas { ctx, size in
            var seed: UInt64 = 0x2545F4914F6CDD1D
            func rand() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat((seed >> 33) % 10_000) / 10_000
            }
            for _ in 0..<70 {
                let x = rand() * size.width, y = rand() * size.height
                let r = 40 + rand() * 170
                let lightFold = rand() > 0.5
                let color: Color = dark
                    ? (lightFold ? .white.opacity(0.035 + rand() * 0.03) : .black.opacity(0.25 + rand() * 0.2))
                    : (lightFold ? .white.opacity(0.5 + rand() * 0.3) : .black.opacity(0.025 + rand() * 0.025))
                let rect = CGRect(x: x - r, y: y - r * 0.6, width: r * 2, height: r * 1.2)
                ctx.fill(Path(ellipseIn: rect),
                         with: .radialGradient(Gradient(colors: [color, color.opacity(0)]),
                                               center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
            }
        }
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Silk/satin sheen for Women's Mode: long, soft diagonal light bands.
struct SilkTexture: View {
    var dark: Bool

    var body: some View {
        Canvas { ctx, size in
            let bands: [(CGFloat, CGFloat, Double)] = [(-0.15, 0.55, 1), (0.35, 0.35, 0.7), (0.75, 0.5, 0.85), (1.1, 0.4, 0.6)]
            for (pos, width, strength) in bands {
                let x = pos * size.width
                let w = width * size.width
                var path = Path()
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x + w, y: 0))
                path.addLine(to: CGPoint(x: x + w - size.height * 0.45, y: size.height))
                path.addLine(to: CGPoint(x: x - size.height * 0.45, y: size.height))
                path.closeSubpath()
                let tint: Color = dark ? Color(hex: WomenPalette.blush).opacity(0.05 * strength) : .white.opacity(0.55 * strength)
                ctx.fill(path, with: .linearGradient(Gradient(colors: [.clear, tint, .clear]),
                                                     startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + w, y: 0)))
            }
        }
        .drawingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Renders a procedural texture once per (key, size) and reuses the bitmap.
/// Drawing the textures live made every screen redraw dozens of gradients on each
/// state change, which caused lag; a cached image costs almost nothing.
@MainActor
enum TextureCache {
    private static var images: [String: Image] = [:]

    static func image<V: View>(_ key: String, size: CGSize, scheme: ColorScheme, @ViewBuilder content: () -> V) -> Image? {
        guard size.width > 1, size.height > 1 else { return nil }
        let id = "\(key)-\(Int(size.width))x\(Int(size.height))"
        if let cached = images[id] { return cached }
        let renderer = ImageRenderer(content: content()
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, scheme))
        renderer.scale = 2
        guard let cg = renderer.cgImage else { return nil }
        let image = Image(decorative: cg, scale: 2)
        images[id] = image
        return image
    }
}

/// App-wide background. Men's: matte black / soft silver.
/// Women's: deep espresso with a blush glow / warm ivory satin.
struct LockedBackground: View {
    @Environment(\.colorScheme) private var scheme
    var glow: Color = Theme.accent

    var body: some View {
        GeometryReader { geo in
            let women = ThemeIdentity.isWomen
            let key = "bg-\(women ? "w" : "m")-\(scheme == .dark ? "d" : "l")"
            if let image = TextureCache.image(key, size: geo.size, scheme: scheme, content: { layers(women: women) }) {
                image.resizable().frame(width: geo.size.width, height: geo.size.height)
            } else {
                layers(women: women)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func layers(women: Bool) -> some View {
        ZStack {
            Theme.background
            if women {
                if scheme == .dark {
                    LinearGradient(colors: [Color(hex: 0x231A1D), Color(hex: WomenPalette.espresso), Color(hex: WomenPalette.espressoDeep)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    RadialGradient(colors: [Color(hex: WomenPalette.blush).opacity(0.10), .clear],
                                   center: UnitPoint(x: 0.85, y: 0.05), startRadius: 0, endRadius: 420)
                    SilkTexture(dark: true)
                } else {
                    LinearGradient(colors: [Color(hex: 0xFFFDFB), Color(hex: WomenPalette.ivory), Color(hex: 0xF3E9E1)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    RadialGradient(colors: [Color(hex: WomenPalette.blush).opacity(0.18), .clear],
                                   center: UnitPoint(x: 0.9, y: 0.0), startRadius: 0, endRadius: 380)
                    SilkTexture(dark: false)
                }
            } else if scheme == .dark {
                LinearGradient(colors: [Color(hex: 0x141415), Color(hex: Palette.carbon900), Color(hex: 0x060606)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                MatteTexture(dark: true)
            } else {
                LinearGradient(colors: [Color(hex: 0xFFFFFF), Color(hex: 0xF0F0F1), Color(hex: 0xE6E6E8)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                MatteTexture(dark: false)
            }
        }
    }
}
