import SwiftUI

// MARK: - Buttons

struct LockedButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, ghost, destructive, tonal }
    var kind: Kind = .primary
    var compact = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 14 : 17, weight: ThemeIdentity.isWomen ? .semibold : .bold))
            .tracking(ThemeIdentity.isWomen ? 0.3 : 0)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: compact ? nil : .infinity)
            .frame(height: compact ? 40 : 54)
            .padding(.horizontal, compact ? 16 : 22)
            .foregroundStyle(foreground)
            .background(background(pressed: configuration.isPressed))
            .clipShape(RoundedRectangle(cornerRadius: compact ? Theme.Radius.medium : Theme.Radius.button, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: compact ? Theme.Radius.medium : Theme.Radius.button, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            )
            .shadow(color: isYellow ? Theme.accent.opacity(configuration.isPressed ? 0.1 : 0.25) : .clear, radius: 12, y: 5)
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(Motion.snappy, value: configuration.isPressed)
    }

    /// Tonal = muted grey on black, yellow on silver (the lockout screen's "Enter Unlock Code").
    private var isYellow: Bool { kind == .primary || (kind == .tonal && scheme == .light) }

    private var foreground: Color {
        switch kind {
        case .primary, .tonal: return Theme.onAccent
        case .secondary: return Theme.textPrimary
        case .ghost: return Theme.accentInk
        case .destructive: return Theme.redline
        }
    }

    @ViewBuilder
    private func background(pressed: Bool) -> some View {
        switch kind {
        case .primary:
            Theme.modenaGradient.opacity(pressed ? 0.85 : 1)
        case .tonal:
            if scheme == .dark {
                LinearGradient(colors: [.themed(original: (0x8A8A8E, 0x8A8A8E), women: (0xB49A93, 0xB49A93)),
                                        .themed(original: (0x5E5E62, 0x5E5E62), women: (0x8A726C, 0x8A726C))],
                               startPoint: .top, endPoint: .bottom)
            } else {
                Theme.modenaGradient
            }
        case .secondary:
            Theme.surface
        case .ghost, .destructive:
            Color.clear
        }
    }

    private var border: AnyShapeStyle {
        switch kind {
        case .primary, .tonal: return AnyShapeStyle(Color.clear)
        case .secondary: return AnyShapeStyle(Theme.stroke)
        case .ghost: return AnyShapeStyle(Color.clear)
        case .destructive: return AnyShapeStyle(Theme.redline.opacity(0.4))
        }
    }
}

/// Button label with trailing arrow, as on onboarding CTAs.
struct ArrowLabel: View {
    var title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        ZStack {
            Text(title)
            HStack {
                Spacer()
                Image(systemName: "arrow.right").font(.system(size: 16, weight: .bold))
            }
        }
    }
}

extension ButtonStyle where Self == LockedButtonStyle {
    static var lockedPrimary: LockedButtonStyle { LockedButtonStyle(kind: .primary) }
    static var lockedSecondary: LockedButtonStyle { LockedButtonStyle(kind: .secondary) }
    static var lockedGhost: LockedButtonStyle { LockedButtonStyle(kind: .ghost) }
    static var lockedTonal: LockedButtonStyle { LockedButtonStyle(kind: .tonal) }
    static var lockedDestructive: LockedButtonStyle { LockedButtonStyle(kind: .destructive) }
    static func locked(_ kind: LockedButtonStyle.Kind, compact: Bool = false) -> LockedButtonStyle {
        LockedButtonStyle(kind: kind, compact: compact)
    }
}

/// Button that shows a spinner while its async action runs.
struct AsyncButton<Label: View>: View {
    var style: LockedButtonStyle = .lockedPrimary
    var action: () async -> Void
    @ViewBuilder var label: () -> Label
    @State private var running = false

    var body: some View {
        Button {
            guard !running else { return }
            running = true
            Task {
                await action()
                running = false
            }
        } label: {
            ZStack {
                label().opacity(running ? 0 : 1)
                if running { ProgressView().tint(style.kind == .primary ? Theme.onAccent : Theme.textPrimary) }
            }
        }
        .buttonStyle(style)
        .sensoryFeedback(.impact(weight: .medium), trigger: running) { _, new in new }
    }
}

// MARK: - Surfaces

struct Panel<Content: View>: View {
    var padding: CGFloat = 18
    var highlight: Color? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                    .fill(Theme.surface)
                    .shadow(color: (highlight ?? .black).opacity(highlight == nil ? 0.06 : 0.16), radius: highlight == nil ? 6 : 12, y: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                    .strokeBorder(highlight.map { AnyShapeStyle($0.opacity(0.7)) } ?? AnyShapeStyle(Theme.titaniumEdge), lineWidth: 1)
            )
            .reveal()
    }
}

struct SectionHeader: View {
    var title: String
    var trailing: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).eyebrow()
            Spacer()
            if let trailing, let action {
                Button(trailing, action: action)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accentInk)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Checkbox row (onboarding goals, app lists).
struct CheckRow<Leading: View>: View {
    var title: String
    var isOn: Bool
    var action: () -> Void
    @ViewBuilder var leading: () -> Leading

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                leading()
                Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer()
                CheckBox(isOn: isOn)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 54)
            .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isOn)
    }
}

struct CheckBox: View {
    var isOn: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(isOn ? Color.clear : Theme.strokeStrong, lineWidth: 1.5))
            .overlay { if isOn { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.onAccent) } }
            .frame(width: 22, height: 22)
            .animation(Motion.snappy, value: isOn)
            .accessibilityHidden(true)
    }
}

/// Text field with a leading icon (and an eye toggle for passwords).
struct IconField: View {
    var icon: String
    var placeholder: String
    @Binding var text: String
    var contentType: UITextContentType? = nil
    var keyboard: UIKeyboardType = .default
    var secure = false
    var capitalization: TextInputAutocapitalization = .sentences

    @State private var revealed = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Theme.textSecondary).frame(width: 22)
            Group {
                if secure && !revealed {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .font(LType.body)
            .foregroundStyle(Theme.textPrimary)
            .textContentType(contentType)
            .keyboardType(keyboard)
            .textInputAutocapitalization(capitalization)
            .autocorrectionDisabled(secure || keyboard == .emailAddress)
            .focused($focused)
            if secure {
                Button { revealed.toggle() } label: {
                    Image(systemName: revealed ? "eye.slash" : "eye").foregroundStyle(Theme.textSecondary)
                }
                .accessibilityLabel(revealed ? "Hide password" : "Show password")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous)
            .strokeBorder(focused ? Theme.accent : Theme.stroke, lineWidth: focused ? 1.5 : 1))
        .animation(Motion.snappy, value: focused)
    }
}

/// Info card with icon (limit explanation, partner explanation).
struct InfoCard: View {
    var icon: String
    var text: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 22)).foregroundStyle(Theme.accentIcon)
            Text(text).font(.system(size: 14)).foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
    }
}

struct PremiumBadge: View {
    var body: some View {
        Text("Premium")
            .font(.system(size: 9, weight: .heavy).width(.expanded))
            .tracking(1.2)
            .textCase(.uppercase)
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Theme.modenaGradient, in: Capsule())
    }
}

enum ProtectionStatus: Equatable {
    case armed, locked, schedule(String), focus, off

    var label: String {
        switch self {
        case .armed: return "Armed"
        case .locked: return "Locked"
        case let .schedule(name): return name
        case .focus: return "Focus"
        case .off: return "Protection off"
        }
    }

    var color: Color {
        switch self {
        case .armed: return Theme.success
        case .locked: return Theme.redline
        case .schedule, .focus: return Theme.accentInk
        case .off: return Theme.textTertiary
        }
    }
}

struct StatusPill: View {
    var status: ProtectionStatus
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                Circle().fill(status.color.opacity(0.35)).frame(width: 14, height: 14)
                    .scaleEffect(pulse ? 1.3 : 0.7).opacity(pulse ? 0 : 1)
                Circle().fill(status.color).frame(width: 7, height: 7)
            }
            Text(status.label)
                .font(.system(size: 11, weight: .bold).width(.expanded))
                .tracking(1.5)
                .textCase(.uppercase)
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.titaniumEdge, lineWidth: 1))
        .accessibilityLabel("Status: \(status.label)")
    }
}

// MARK: - Inputs

struct LockedField: View {
    var label: String
    @Binding var text: String
    var prompt: String = ""
    var contentType: UITextContentType? = nil
    var keyboard: UIKeyboardType = .default
    var secure = false
    var capitalization: TextInputAutocapitalization = .sentences

    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).eyebrow(focused ? Theme.accentInk : Theme.textSecondary)
            Group {
                if secure {
                    SecureField(prompt, text: $text)
                } else {
                    TextField(prompt, text: $text)
                }
            }
            .font(LType.body)
            .foregroundStyle(Theme.textPrimary)
            .textContentType(contentType)
            .keyboardType(keyboard)
            .textInputAutocapitalization(capitalization)
            .autocorrectionDisabled(secure || keyboard == .emailAddress)
            .focused($focused)
            .padding(.horizontal, 16)
            .frame(height: 54)
            .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(focused ? Theme.accent : Theme.stroke, lineWidth: focused ? 1.5 : 1)
            )
            .animation(Motion.snappy, value: focused)
        }
    }
}

/// Six-digit unlock code entry with shake-on-error.
struct CodeEntryField: View {
    @Binding var code: String
    var error: Bool
    var onComplete: (String) -> Void

    @FocusState private var focused: Bool
    @State private var shake: CGFloat = 0

    var body: some View {
        ZStack {
            TextField("", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($focused)
                .opacity(0.01)
                .onChange(of: code) { _, new in
                    let digits = String(new.filter(\.isNumber).prefix(6))
                    if digits != new { code = digits }
                    if digits.count == 6 { onComplete(digits) }
                }

            HStack(spacing: 8) {
                ForEach(0..<6, id: \.self) { i in
                    let chars = Array(code)
                    let char = i < chars.count ? String(chars[i]) : ""
                    let isCurrent = focused && i == min(chars.count, 5)
                    Text(char)
                        .font(LType.numeric(28, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 60)
                        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(error ? Theme.redline : (isCurrent ? Theme.accent : Theme.stroke),
                                              lineWidth: isCurrent || error ? 1.5 : 1)
                        )
                    if i == 2 { Rectangle().fill(Theme.strokeStrong).frame(width: 8, height: 2) }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
        }
        .modifier(ShakeEffect(animatableData: shake))
        .onChange(of: error) { _, isError in
            guard isError else { return }
            withAnimation(.linear(duration: 0.4)) { shake += 1 }
        }
        .sensoryFeedback(.error, trigger: shake)
        .accessibilityElement()
        .accessibilityLabel("Unlock code, \(code.count) of 6 digits entered")
        .onAppear { focused = true }
    }
}

struct ShakeEffect: GeometryEffect {
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(animatableData * .pi * 6), y: 0))
    }
}

// MARK: - Toast

struct ToastView: View {
    let toast: Toast

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(toast.message).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.titaniumEdge, lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
        .padding(.horizontal, 20)
    }

    private var icon: String {
        switch toast.style {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch toast.style {
        case .info: return Theme.accentInk
        case .success: return Theme.success
        case .error: return Theme.redline
        }
    }
}
