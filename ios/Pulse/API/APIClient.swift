import Foundation

enum APIError: LocalizedError {
    case network(String)
    case server(status: Int, code: String, message: String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .network(let message): return "Can't reach the server. \(message)"
        case .server(_, _, let message): return message
        case .decoding: return "Unexpected response from the server."
        }
    }

    var isNetwork: Bool {
        if case .network = self { return true }
        return false
    }
}

@MainActor
final class APIClient {
    let baseURL: URL
    var token: String?
    var onUnauthorized: (@MainActor () -> Void)?

    private let session: URLSession
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()

    init(baseURL: URL, token: String?, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    func send<T: Decodable>(
        _ method: String,
        _ path: String,
        body: (any Encodable)? = nil,
        idempotencyKey: String? = nil
    ) async throws -> T {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let idempotencyKey {
            request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }
        if let body {
            request.httpBody = try encoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.network(error.localizedDescription)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if status == 401 { onUnauthorized?() }
            let envelope = try? decoder.decode(ErrorEnvelope.self, from: data)
            throw APIError.server(
                status: status,
                code: envelope?.error.code ?? "http_\(status)",
                message: envelope?.error.message ?? "Request failed (\(status))."
            )
        }

        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }
}

// MARK: - Endpoints

private struct PhoneBody: Encodable { let phone: String }
private struct VerifyBody: Encodable { let phone: String; let code: String }
private struct TopUpBody: Encodable { let amount: Int }
private struct StartCallBody: Encodable { let listenerId: String }
private struct Empty: Encodable {}

extension APIClient {
    func requestOTP(phone: String) async throws -> OTPRequestResponse {
        try await send("POST", "/auth/otp/request", body: PhoneBody(phone: phone))
    }

    func verifyOTP(phone: String, code: String) async throws -> VerifyResponse {
        try await send("POST", "/auth/otp/verify", body: VerifyBody(phone: phone, code: code))
    }

    func wallet() async throws -> Wallet {
        try await send("GET", "/wallet")
    }

    /// `rupees` is whole rupees; the server credits `rupees * 100` paise.
    func topUp(rupees: Int, idempotencyKey: String) async throws -> Wallet {
        try await send("POST", "/wallet/topups", body: TopUpBody(amount: rupees), idempotencyKey: idempotencyKey)
    }

    func listeners() async throws -> [Listener] {
        let response: ListenersResponse = try await send("GET", "/listeners")
        return response.listeners
    }

    func startCall(listenerID: String, idempotencyKey: String) async throws -> CallState {
        try await send("POST", "/calls", body: StartCallBody(listenerId: listenerID), idempotencyKey: idempotencyKey)
    }

    func heartbeat(callID: String) async throws -> CallState {
        try await send("POST", "/calls/\(callID)/heartbeat", body: Empty())
    }

    func endCall(callID: String) async throws -> CallState {
        try await send("POST", "/calls/\(callID)/end", body: Empty())
    }
}
