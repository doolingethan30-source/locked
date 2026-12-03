import Foundation

/// A loosening change waiting for the accountability partner's approval code.
struct GuardPrompt: Identifiable {
    let id = UUID()
    let kind: String
    let lines: [String]
    let requestId: UUID
    let apply: @MainActor () async -> Void
}

private struct GuardBody: Encodable {
    let action: String
    var kind: String?
    var lines: [String]?
    var requestId: UUID?
    var code: String?
}

private struct GuardResponse: Decodable {
    let status: String
    let requestId: UUID?
}

/// Partner oversight for core settings.
///  • Tightening changes apply at once and the partner is emailed.
///  • Loosening changes send the partner a one-time code and only apply once it's entered.
///  • Without a partner, `fallback` runs (or the change applies, if there's no fallback).
extension AppModel {
    func guarded(_ kind: String, _ lines: [String],
                 fallback: (@MainActor () async -> Void)? = nil,
                 apply: @escaping @MainActor () async -> Void) async {
        guard userId != nil else { await apply(); return }
        do {
            let token = try await DB.accessToken()
            let res: GuardResponse = try await BackendClient.shared.post(
                "settings-guard", body: GuardBody(action: "request", kind: kind, lines: lines), auth: .bearer(token))
            if res.status == "pending", let id = res.requestId {
                guardPrompt = GuardPrompt(kind: kind, lines: lines, requestId: id, apply: apply)
            } else if let fallback {
                await fallback()
            } else {
                await apply()
            }
        } catch {
            show(error.localizedDescription, .error)
        }
    }

    /// Emails partners about a tightening change. Fire-and-forget.
    func notifyPartners(_ lines: [String]) {
        guard userId != nil, !lines.isEmpty, config.partnerCount > 0 else { return }
        Task {
            guard let token = try? await DB.accessToken() else { return }
            let _: GuardResponse? = try? await BackendClient.shared.post(
                "settings-guard", body: GuardBody(action: "notify", lines: lines), auth: .bearer(token))
        }
    }

    func submitGuardCode(_ code: String) async throws {
        guard let prompt = guardPrompt else { return }
        let token = try await DB.accessToken()
        let _: GuardResponse = try await BackendClient.shared.post(
            "settings-guard", body: GuardBody(action: "approve", requestId: prompt.requestId, code: code), auth: .bearer(token))
        guardPrompt = nil
        await prompt.apply()
    }

    func cancelGuard() async {
        guardPrompt = nil
        guard let token = try? await DB.accessToken() else { return }
        let _: GuardResponse? = try? await BackendClient.shared.post(
            "settings-guard", body: GuardBody(action: "cancel"), auth: .bearer(token))
    }
}

/// "Stop limiting 2 apps" style counts.
func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
