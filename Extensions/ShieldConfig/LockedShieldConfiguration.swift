import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Branded shield shown over blocked apps and sites.
final class LockedShieldConfiguration: ShieldConfigurationDataSource {

    override func configuration(shielding application: Application) -> ShieldConfiguration {
        make(name: application.localizedDisplayName, token: application.token)
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        make(name: application.localizedDisplayName, token: application.token)
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        make(name: webDomain.domain)
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        make(name: webDomain.domain)
    }

    private func make(name: String?, token: ApplicationToken? = nil) -> ShieldConfiguration {
        // Read-only here: enforcement changes happen in the monitor/action extensions.
        let state = SharedStore.shared.lockState
        let config = SharedStore.shared.config
        let appName = name ?? "This app"

        let title: String
        let subtitle: String
        var secondary: String?

        if AdultShield.isHighRisk(token, config: config) {
            title = "Protected"
            subtitle = "\(appName) is restricted by Adult Content Protection. Changes need your accountability partner's approval."
        } else if let lockout = state.lockout, lockout.autoUnlockAt <= .now {
            title = "Time's up"
            subtitle = "Your lockout has ended. Tap Unlock to continue."
            secondary = "Unlock"
        } else if let lockout = state.lockout {
            let time = lockout.autoUnlockAt.formatted(date: .omitted, time: .shortened)
            title = "Limit reached"
            switch lockout.codeStatus {
            case .sent:
                let who = config.primaryPartnerName ?? "your partner"
                subtitle = "\(appName) is locked. Ask \(who) for your unlock code and enter it in LOCKED — or wait until \(time)."
                secondary = "Resend code"
            case .noPartner:
                subtitle = "\(appName) is locked until \(time). Add an accountability partner in LOCKED to unlock early with a code."
            case .pending, .failed:
                subtitle = "\(appName) is locked until \(time). We couldn't reach your partner yet."
                secondary = "Send unlock code"
            }
        } else if let focus = state.focus {
            let end = focus.endsAt.formatted(date: .omitted, time: .shortened)
            title = "Focus Mode"
            subtitle = "Deep work until \(end). Only your essentials are available."
        } else if let schedule = ShieldEngine.activeSchedules().first {
            let end = BlockSchedule.timeString(schedule.endMinute)
            title = schedule.kind == .sleep ? "Sleep Mode" : schedule.name
            subtitle = schedule.kind == .sleep
                ? "Wind down. \(appName) is paused until \(end)."
                : "\(appName) is paused until \(end)."
        } else {
            title = "LOCKED"
            subtitle = "\(appName) is paused."
        }

        let women = ThemeIdentity.isWomen
        return ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: UIColor(hex: women ? WomenPalette.espresso : Palette.carbon900, alpha: 0.94),
            icon: UIImage(named: women ? "ShieldIconWomen" : "ShieldIcon"),
            title: .init(text: women ? title : title.uppercased(), color: UIColor(hex: women ? 0xF8F0EA : 0xF4F5F7)),
            subtitle: .init(text: subtitle, color: UIColor(hex: women ? 0xC7B5AE : Palette.titanium300)),
            primaryButtonLabel: .init(text: "Close", color: UIColor(hex: women ? WomenPalette.aubergine : Palette.carbon900)),
            primaryButtonBackgroundColor: UIColor(hex: women ? WomenPalette.blush : Palette.modena),
            secondaryButtonLabel: secondary.map { .init(text: $0, color: UIColor(hex: women ? WomenPalette.champagne : Palette.modena)) }
        )
    }
}
