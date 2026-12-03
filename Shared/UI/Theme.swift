import SwiftUI
import UIKit

// MARK: - Palette
// Matte black · Soft silver · Signal yellow

enum Palette {
    static let carbon950: UInt32 = 0x050505
    static let carbon900: UInt32 = 0x0A0A0A
    static let carbon850: UInt32 = 0x0F0F10
    static let carbon800: UInt32 = 0x151516
    static let carbon700: UInt32 = 0x1C1C1E
    static let carbon600: UInt32 = 0x262628
    static let carbon500: UInt32 = 0x333336

    static let titanium50: UInt32 = 0xFAFAFA
    static let titanium100: UInt32 = 0xF1F1F2
    static let titanium200: UInt32 = 0xE4E4E7
    static let titanium300: UInt32 = 0xC9CACE
    static let titanium400: UInt32 = 0xA1A1A6
    static let titanium500: UInt32 = 0x7C7C82
    static let titanium600: UInt32 = 0x5B5B61
    static let titanium700: UInt32 = 0x3F3F44

    static let modena: UInt32 = 0xFFD60A
    static let modenaBright: UInt32 = 0xFFE24D
    static let modenaDeep: UInt32 = 0x8A6D00
    static let redline: UInt32 = 0xE5322D
    static let green: UInt32 = 0x34C759
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    static func dynamic(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(uiColor: UIColor(hex: hex, alpha: opacity))
    }

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: .dynamic(light: light, dark: dark))
    }
}

// MARK: - Women's Mode palette
// Blush pink · Warm ivory · Champagne gold

enum WomenPalette {
    static let ivory: UInt32 = 0xFAF6F1
    static let ivoryDeep: UInt32 = 0xF2EAE3
    static let porcelain: UInt32 = 0xFFFDFB
    static let espresso: UInt32 = 0x161113
    static let espressoDeep: UInt32 = 0x0E0A0C
    static let plum: UInt32 = 0x211A1D
    static let aubergine: UInt32 = 0x2A1F23
    static let blush: UInt32 = 0xE8B4B8
    static let blushLight: UInt32 = 0xF3CBD0
    static let blushDeep: UInt32 = 0xE0A5AD
    static let rose: UInt32 = 0x9E5A66
    static let champagne: UInt32 = 0xD9BC8C
    static let champagneLight: UInt32 = 0xEED9B4
    static let champagneDeep: UInt32 = 0xA9844E
}

extension UIColor {
    /// Resolves per identity and per light/dark appearance at render time.
    static func themed(original: (light: UInt32, dark: UInt32), women: (light: UInt32, dark: UInt32)) -> UIColor {
        UIColor { traits in
            let pair = ThemeIdentity.isWomen ? women : original
            return UIColor(hex: traits.userInterfaceStyle == .dark ? pair.dark : pair.light)
        }
    }
}

extension Color {
    static func themed(original: (light: UInt32, dark: UInt32), women: (light: UInt32, dark: UInt32)) -> Color {
        Color(uiColor: .themed(original: original, women: women))
    }
}

// MARK: - Semantic colors

enum Theme {
    private typealias W = WomenPalette
    private typealias P = Palette

    static var background: Color { .themed(original: (P.titanium100, P.carbon900), women: (W.ivory, W.espresso)) }
    static var backgroundDeep: Color { .themed(original: (P.titanium200, P.carbon950), women: (W.ivoryDeep, W.espressoDeep)) }
    static var surface: Color { .themed(original: (0xFFFFFF, P.carbon800), women: (W.porcelain, W.plum)) }
    static var surfaceRaised: Color { .themed(original: (P.titanium50, P.carbon700), women: (0xFFFFFF, 0x2A2226)) }
    static var surfaceSunken: Color { .themed(original: (P.titanium100, 0x111112), women: (0xF6EFE9, 0x1A1417)) }
    static var stroke: Color { .themed(original: (P.titanium200, P.carbon600), women: (0xEFE4DC, 0x3A2E33)) }
    static var strokeStrong: Color { .themed(original: (P.titanium300, P.carbon500), women: (0xE2D3C9, 0x4A3B41)) }

    static var textPrimary: Color { .themed(original: (P.carbon900, 0xF5F5F7), women: (W.aubergine, 0xF8F0EA)) }
    static var textSecondary: Color { .themed(original: (P.titanium600, P.titanium400), women: (0x75645F, 0xC7B5AE)) }
    static var textTertiary: Color { .themed(original: (P.titanium500, P.titanium600), women: (0x8C7A75, 0x8E7C78)) }

    /// Primary fill (buttons, bars, checkboxes): signal yellow / blush. Pair with `onAccent`.
    static var accent: Color { .themed(original: (P.modena, P.modena), women: (W.blush, W.blush)) }
    /// Accent for text on surfaces (contrast-safe in both appearances).
    static var accentInk: Color { .themed(original: (P.modenaDeep, P.modena), women: (W.rose, 0xF2C9CE)) }
    /// Icons and glyphs: yellow / champagne gold.
    static var accentIcon: Color { .themed(original: (0xF2C200, P.modena), women: (W.champagneDeep, W.champagne)) }
    /// Hero numbers.
    static var accentNumber: Color { .themed(original: (P.carbon900, P.modena), women: (W.aubergine, W.champagneLight)) }
    static var onAccent: Color { .themed(original: (P.carbon900, P.carbon900), women: (W.aubergine, W.aubergine)) }
    static var accentSoft: Color { .themed(original: (0xFFF6CC, 0x2A2408), women: (0xFBEDEE, 0x2E2124)) }

    static var redline: Color { .themed(original: (P.redline, P.redline), women: (0xC9534F, 0xE07A76)) }
    static var success: Color { .themed(original: (0x1E9E4A, P.green), women: (0x4F8462, 0x9CC4A6)) }

    /// Hairline card edge.
    static var titaniumEdge: LinearGradient {
        LinearGradient(
            colors: [
                .themed(original: (0xECECEF, 0x2E2E31), women: (0xF3E8E1, 0x3E3237)),
                .themed(original: (0xDEDEE2, 0x1F1F21), women: (0xE8D9CF, 0x2A2125)),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }

    /// Primary button fill.
    static var modenaGradient: LinearGradient {
        LinearGradient(colors: [.themed(original: (P.modenaBright, P.modenaBright), women: (W.blushLight, W.blushLight)),
                                .themed(original: (P.modena, P.modena), women: (W.blushDeep, W.blushDeep))],
                       startPoint: .top, endPoint: .bottom)
    }

    /// Logo / ornament fill: signal yellow or champagne gold.
    static var markGradient: LinearGradient {
        LinearGradient(colors: [.themed(original: (P.modenaBright, P.modenaBright), women: (W.champagneLight, W.champagneLight)),
                                .themed(original: (0xF5C400, 0xF5C400), women: (W.champagneDeep, W.champagne))],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    enum Radius {
        static var small: CGFloat { ThemeIdentity.isWomen ? 12 : 10 }
        static var medium: CGFloat { ThemeIdentity.isWomen ? 16 : 14 }
        static var large: CGFloat { ThemeIdentity.isWomen ? 22 : 18 }
        static var button: CGFloat { ThemeIdentity.isWomen ? 27 : 22 }
    }

    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 16
        static let l: CGFloat = 24
        static let xl: CGFloat = 32
    }
}

// MARK: - Typography

enum LType {
    private static var serif: Bool { ThemeIdentity.isWomen }

    /// Screen titles — bold SF Pro (Men's) or New York serif (Women's).
    static func display(_ size: CGFloat = 30) -> Font {
        serif ? .system(size: size + 1, weight: .medium, design: .serif) : .system(size: size, weight: .bold)
    }
    static func title(_ size: CGFloat = 22) -> Font {
        serif ? .system(size: size, weight: .medium, design: .serif) : .system(size: size, weight: .bold)
    }
    static var headline: Font { .system(size: 17, weight: serif ? .medium : .semibold) }
    static let body = Font.system(size: 16, weight: .regular)
    static let callout = Font.system(size: 15, weight: .regular)
    static let footnote = Font.system(size: 13, weight: .regular)
    /// Card labels ("Today's Allowance", "This Week").
    static var eyebrow: Font { .system(size: 14, weight: serif ? .medium : .semibold) }
    /// The LOCKED wordmark: extended sans (Men's) or airy serif capitals (Women's).
    static func wordmark(_ size: CGFloat) -> Font {
        serif ? .system(size: size * 1.05, weight: .regular, design: .serif) : .system(size: size, weight: .medium).width(.expanded)
    }
    static func numeric(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        serif ? .system(size: size, weight: .medium, design: .serif).monospacedDigit() : .system(size: size, weight: weight).monospacedDigit()
    }
    /// Large hero numbers (allowance, countdown).
    static func hero(_ size: CGFloat) -> Font {
        serif ? .system(size: size + 2, weight: .regular, design: .serif).monospacedDigit() : .system(size: size, weight: .bold).monospacedDigit()
    }
}

struct EyebrowStyle: ViewModifier {
    var color: Color = Theme.textSecondary
    func body(content: Content) -> some View {
        content.font(LType.eyebrow).foregroundStyle(color)
    }
}

extension View {
    func eyebrow(_ color: Color = Theme.textSecondary) -> some View { modifier(EyebrowStyle(color: color)) }
}

// MARK: - Motion

enum Motion {
    static let snappy = Animation.spring(response: 0.35, dampingFraction: 0.82)
    static let smooth = Animation.spring(response: 0.55, dampingFraction: 0.9)
    static let needle = Animation.interpolatingSpring(stiffness: 70, damping: 11)
    static let reveal = Animation.easeOut(duration: 0.5)
}
