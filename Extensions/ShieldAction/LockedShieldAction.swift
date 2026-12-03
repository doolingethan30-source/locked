import ManagedSettings
import Foundation

/// Handles shield buttons. Secondary button (re)sends the partner's unlock code.
final class LockedShieldAction: ShieldActionDelegate {

    override func handle(action: ShieldAction, for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        route(action, completionHandler)
    }

    override func handle(action: ShieldAction, for webDomain: WebDomainToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        route(action, completionHandler)
    }

    override func handle(action: ShieldAction, for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        route(action, completionHandler)
    }

    private func route(_ action: ShieldAction, _ completion: @escaping (ShieldActionResponse) -> Void) {
        // Self-heal: lift a lockout whose 60 minutes have passed.
        let state = ShieldEngine.reconcile(tolerance: 30)

        switch action {
        case .primaryButtonPressed:
            completion(.close)
        case .secondaryButtonPressed:
            // No lockout left (it just expired and was lifted above) → dismiss.
            guard let lockout = state.lockout else { completion(.close); return }
            Task {
                _ = await LockoutCoordinator.requestCode(resend: lockout.codeStatus == .sent)
                completion(.defer) // re-renders the shield with the updated status
            }
        @unknown default:
            completion(.close)
        }
    }
}
