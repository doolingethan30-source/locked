import Foundation

/// Minimal, dependency-free client for LOCKED edge functions. Safe to use from
/// memory-constrained Screen Time extensions (no Supabase SDK required there).
struct BackendClient {
    static let shared = BackendClient()

    enum Auth {
        case device
        case bearer(String)
    }

    enum BackendError: LocalizedError {
        case notRegistered
        case server(status: Int, code: String, message: String)
        case transport(Error)
        case decoding

        var errorDescription: String? {
            switch self {
            case .notRegistered: return "This device isn't connected to your account yet."
            case let .server(_, _, message): return message
            case .transport: return "No connection. Check your internet and try again."
            case .decoding: return "Unexpected response from server."
            }
        }

        var code: String? {
            if case let .server(_, code, _) = self { return code }
            return nil
        }
    }

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.timeoutIntervalForResource = 15
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            let withFraction = ISO8601DateFormatter()
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: raw) ?? ISO8601DateFormatter().date(from: raw) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(raw)"))
        }
        return d
    }()

    func post<Body: Encodable, Response: Decodable>(_ function: String, body: Body, auth: Auth) async throws -> Response {
        var request = URLRequest(url: AppConfig.functionsURL.appendingPathComponent(function))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        switch auth {
        case .device:
            guard let key = SharedKeychain.get(.deviceKey) else { throw BackendError.notRegistered }
            request.setValue(key, forHTTPHeaderField: "x-locked-device-key")
            request.setValue("Bearer \(AppConfig.supabaseAnonKey)", forHTTPHeaderField: "Authorization")
        case let .bearer(token):
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try Self.encoder.encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw BackendError.transport(error)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let payload = try? Self.decoder.decode(ErrorPayload.self, from: data)
            throw BackendError.server(
                status: status,
                code: payload?.error ?? "http_\(status)",
                message: payload?.message ?? "Request failed (\(status))."
            )
        }
        do {
            return try Self.decoder.decode(Response.self, from: data)
        } catch {
            throw BackendError.decoding
        }
    }

    private struct ErrorPayload: Decodable {
        let error: String?
        let message: String?
    }
}

// MARK: - Endpoints

struct IssueCodeRequest: Encodable {
    let lockoutId: UUID
    let startedAt: Date
    let autoUnlockAt: Date
    let stage: Int
    let resend: Bool
}

struct IssueCodeResponse: Decodable {
    let lockoutId: String
    let status: String // code_sent | no_partner | ended | expired
    let codeSentAt: Date?
    let partnersNotified: Int?
    let endReason: String?
}

struct VerifyCodeRequest: Encodable {
    let lockoutId: UUID
    let code: String
}

struct VerifyCodeResponse: Decodable {
    let unlocked: Bool
}

struct TamperRequest: Encodable {
    let kind: String
}

struct EmptyResponse: Decodable {}

extension BackendClient {
    func issueCode(for lockout: ActiveLockout, resend: Bool) async throws -> IssueCodeResponse {
        try await post("issue-unlock-code", body: IssueCodeRequest(
            lockoutId: lockout.id, startedAt: lockout.startedAt, autoUnlockAt: lockout.autoUnlockAt,
            stage: lockout.stage, resend: resend
        ), auth: .device)
    }

    func verifyCode(lockoutId: UUID, code: String) async throws -> VerifyCodeResponse {
        try await post("verify-unlock-code", body: VerifyCodeRequest(lockoutId: lockoutId, code: code), auth: .device)
    }

    func reportTamper(_ kind: String) async {
        let _: EmptyResponse? = try? await post("report-tamper", body: TamperRequest(kind: kind), auth: .device)
    }
}
