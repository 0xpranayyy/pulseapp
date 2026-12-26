import Foundation
#if canImport(os)
import os
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Errors

public enum APIError: Error, Sendable, Equatable {
    case invalidURL
    case transport(String)
    case http(status: Int, body: String?)
    case decoding(String)
    case unauthorized
    case rateLimited(retryAfter: TimeInterval?)
    case cancelled
    case offline
    /// The request went out but no answer came back in time.
    case timedOut
    /// Polymarket's servers couldn't be reached at all (DNS, refused, lost).
    case unreachable
    /// The server answered 200 but the payload signalled failure.
    case server(message: String)

    public var isRetryable: Bool {
        switch self {
        case .transport, .offline, .timedOut, .unreachable: true
        case .rateLimited: true
        case .http(let status, _): status >= 500 || status == 408 || status == 429
        default: false
        }
    }

    /// One sentence for the person: what happened and what to do about it.
    public var userMessage: String {
        switch self {
        case .invalidURL:
            "Pulse couldn’t build that request. Try again."
        case .transport:
            "The connection dropped. Check your connection and try again."
        case .offline:
            "You’re offline. Connect to Wi-Fi or mobile data and try again."
        case .timedOut:
            "Polymarket is taking too long to answer. Your money is safe; try again in a moment."
        case .unreachable:
            "Pulse can’t reach Polymarket right now. Your money is safe; check your connection and try again."
        case .http(let status, _) where status == 404:
            "That isn’t available anymore."
        case .http(let status, _) where status >= 500:
            "Your money is safe. Polymarket is having trouble right now; try again in a minute."
        case .http(let status, let body):
            Self.serverReason(body) ?? "Polymarket couldn’t process that request (error \(status))."
        case .decoding:
            "Polymarket answered in a format Pulse couldn’t read. Try again, and update Pulse if it keeps happening."
        case .unauthorized:
            "Your connection to Polymarket expired. Pull down to reconnect."
        case .rateLimited:
            "Too many requests at once. Wait a few seconds and try again."
        case .cancelled:
            "Cancelled."
        case .server(let message):
            message
        }
    }

    /// A short heading for a full-screen error.
    public var userTitle: String {
        switch self {
        case .offline: "You’re offline"
        case .timedOut: "Taking too long"
        case .unreachable, .transport: "Can’t reach Polymarket"
        case .http(let status, _) where status >= 500: "Polymarket isn’t responding"
        case .http(let status, _) where status == 404: "Not available"
        case .rateLimited: "One moment"
        case .unauthorized: "Connection expired"
        case .decoding: "Couldn’t read the reply"
        default: "Something went wrong"
        }
    }

    /// The server's own words, whole: `error`, `errorMsg` or `message` from
    /// a JSON body, or a short plain-text body. For telling rejections
    /// apart (see `OrderRejection`), never shown as it is.
    public var rawReason: String? {
        switch self {
        case .server(let message): return message
        case .http(_, let body):
            guard let body = body?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty else { return nil }
            if let data = body.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return (object["error"] ?? object["errorMsg"] ?? object["message"]) as? String
            }
            return body.hasPrefix("<") ? nil : String(body.prefix(400))
        default: return nil
        }
    }

    /// Polymarket's own reason from an error body (`{"error": "…"}`), when
    /// it is short and readable enough to show.
    static func serverReason(_ body: String?) -> String? {
        guard let body, let data = body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let reason = (object["error"] ?? object["errorMsg"] ?? object["message"]) as? String
        guard let reason, !reason.isEmpty, reason.count <= 140 else { return nil }
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst() + (trimmed.hasSuffix(".") ? "" : ".")
    }
}

// MARK: - Request building

public struct HTTPRequest: Sendable {
    public enum Method: String, Sendable {
        case get = "GET", post = "POST", delete = "DELETE", put = "PUT", patch = "PATCH"
    }

    // An interrupted placement may already have reached the matching engine.
    // Read-only batch requests (including POST /midpoints) can still retry.
    // Asking for a combo price has no lookup if the answer is lost, so a
    // retry would open a second request.
    var allowsAutomaticRetry: Bool {
        if patience != nil { return false }
        #if PERPS
        // Perps commands that change something go once: adding money to a
        // position twice would move it twice.
        if method != .get, path.hasPrefix("/v1/trade/") || path == "/v1/account/withdraw" { return false }
        #endif
        return !(method == .post && (path == "/order" || path == ComboService.requestsPath))
    }

    public var method: Method
    public var path: String
    public var query: [String: String?]
    /// A parameter Polymarket reads more than once (`exclude_tag_id=1&exclude_tag_id=2`).
    public var repeated: [String: [String]]
    public var body: Data?
    public var headers: [String: String]
    /// Set when the endpoint requires CLOB L2 authentication.
    public var requiresAuth: Bool
    /// How stale a cached response may be for this endpoint.
    public var freshness: NetworkCache.Freshness
    /// Seconds to wait for one try, with no second one: for a request that
    /// only helps the next one along and mustn't hold it up.
    public var patience: TimeInterval?

    public init(
        method: Method = .get,
        path: String,
        query: [String: String?] = [:],
        repeated: [String: [String]] = [:],
        body: Data? = nil,
        headers: [String: String] = [:],
        requiresAuth: Bool = false,
        freshness: NetworkCache.Freshness = .live,
        patience: TimeInterval? = nil
    ) {
        self.patience = patience
        self.method = method
        self.path = path
        self.query = query
        self.repeated = repeated
        self.body = body
        self.headers = headers
        self.requiresAuth = requiresAuth
        self.freshness = freshness
    }
}

/// Supplies L2 authentication headers for CLOB requests.
/// Implemented by `ClobAuthenticator`; injected so the HTTP layer never owns
/// secrets and so tests can run without any credentials.
public protocol RequestAuthorizing: Sendable {
    /// - Parameters:
    ///   - method: Uppercase HTTP method.
    ///   - path: Request path *without* query string, e.g. `/data/orders`.
    ///   - body: Exact serialized body bytes that will go on the wire, if any.
    func authorizationHeaders(
        method: String,
        path: String,
        body: Data?
    ) async throws -> [String: String]
}

// MARK: - Client

/// A small, dependency-free HTTP client built on `URLSession` with
/// retry-with-backoff, request coalescing-friendly cancellation, and a shared
/// JSON decoder.
public actor HTTPClient {
    private let baseURL: URL
    private let session: URLSession
    private let authorizer: RequestAuthorizing?
    private let maxRetries: Int

    public init(
        baseURL: URL,
        session: URLSession = NetworkCache.session,
        authorizer: RequestAuthorizing? = nil,
        maxRetries: Int = 2
    ) {
        self.baseURL = baseURL
        self.session = session
        self.authorizer = authorizer
        self.maxRetries = maxRetries
    }

    public static let jsonDecoder: JSONDecoder = JSONDecoder()

    // MARK: Public API

    public func get<T: Decodable & Sendable>(
        _ path: String,
        query: [String: String?] = [:],
        repeated: [String: [String]] = [:],
        as type: T.Type = T.self,
        requiresAuth: Bool = false,
        freshness: NetworkCache.Freshness = .live
    ) async throws -> T {
        try await send(
            HTTPRequest(
                path: path, query: query, repeated: repeated,
                requiresAuth: requiresAuth, freshness: freshness
            )
        )
    }

    public func send<T: Decodable & Sendable>(
        _ request: HTTPRequest,
        as type: T.Type = T.self
    ) async throws -> T {
        let data = try await data(for: request)
        return try await Self.decode(T.self, from: data)
    }

    /// Decodes away from this actor. A nonisolated async function runs on
    /// the shared concurrent pool, so the three feeds Home asks for at once
    /// decode in parallel instead of queueing behind each other here, and a
    /// large page never holds up a small one.
    private nonisolated static func decode<T: Decodable & Sendable>(
        _ type: T.Type, from data: Data
    ) async throws -> T {
        do {
            return try jsonDecoder.decode(T.self, from: data)
        } catch {
            #if canImport(os)
            // The detail that the person-facing message leaves out, for the
            // device console: which type, which field, what came back.
            Logger(subsystem: "com.pulse.polymarket", category: "decoding")
                .error("\(String(describing: type), privacy: .public): \(Self.decodingSummary(error), privacy: .public)")
            #endif
            // Never the body: an unreadable reply can still carry secrets
            // (the CLOB's credential response holds the API secret and
            // passphrase), and errors end up in logs.
            throw APIError.decoding("\(type): \(Self.decodingSummary(error))")
        }
    }

    /// Which field failed and why, without any of the values.
    nonisolated static func decodingSummary(_ error: Error) -> String {
        guard let decoding = error as? DecodingError else { return "unreadable" }
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
        }
        switch decoding {
        case .keyNotFound(let key, let c): return "missing \(key.stringValue) at \(path(c))"
        case .typeMismatch(let type, let c): return "expected \(type) at \(path(c))"
        case .valueNotFound(let type, let c): return "null \(type) at \(path(c))"
        case .dataCorrupted(let c): return "not JSON at \(path(c))"
        @unknown default: return "unreadable"
        }
    }

    /// Performs the request, retrying transient failures with exponential
    /// backoff and honouring `Retry-After` on 429.
    public func data(for request: HTTPRequest) async throws -> Data {
        var attempt = 0
        while true {
            do {
                return try await performOnce(request)
            } catch let error as APIError {
                attempt += 1
                guard request.allowsAutomaticRetry, error.isRetryable, attempt <= maxRetries else { throw error }

                var delay = pow(2.0, Double(attempt - 1)) * 0.4
                if case .rateLimited(let retryAfter) = error, let retryAfter {
                    // The server's wait, within reason: never negative, and
                    // never so long that a screen seems stuck.
                    delay = retryAfter.isFinite ? min(max(retryAfter, 0), 10) : 1
                }
                // Jitter avoids a thundering herd when many cells refresh at once.
                delay += Double.random(in: 0...0.2)
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                try Task.checkCancellation()
            }
        }
    }

    // MARK: Internals

    private func performOnce(_ request: HTTPRequest) async throws -> Data {
        let urlRequest = try await buildURLRequest(request)

        do {
            let (data, response) = try await session(for: request, urlRequest).data(for: urlRequest)
            guard let http = response as? HTTPURLResponse else {
                throw APIError.transport("Non-HTTP response")
            }

            switch http.statusCode {
            case 200..<300:
                return data
            case 401:
                throw APIError.unauthorized
            case 403:
                // Polymarket answers an order from a blocked region with 403
                // and says so; that is a rejection to explain, not an
                // expired login to repair.
                let body = String(data: data.prefix(1000), encoding: .utf8)
                if let text = body?.lowercased(),
                   ["region", "restricted", "geoblock", "banned", "closed only"].contains(where: text.contains) {
                    throw APIError.http(status: 403, body: body)
                }
                throw APIError.unauthorized
            case 429:
                let retryAfter = (http.value(forHTTPHeaderField: "Retry-After")).flatMap(TimeInterval.init)
                throw APIError.rateLimited(retryAfter: retryAfter)
            default:
                // Long enough for Polymarket's longest rejection (a missing
                // approval names every spender), so it can be classified.
                let body = String(data: data.prefix(1000), encoding: .utf8)
                throw APIError.http(status: http.statusCode, body: body)
            }
        } catch let error as APIError {
            throw error
        } catch is CancellationError {
            throw APIError.cancelled
        } catch let urlError as URLError {
            switch urlError.code {
            case .cancelled: throw APIError.cancelled
            case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: throw APIError.offline
            case .timedOut: throw APIError.timedOut
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .networkConnectionLost,
                 .secureConnectionFailed: throw APIError.unreachable
            default: throw APIError.transport(urlError.localizedDescription)
            }
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
    }

    /// Signed requests skip the shared cache. A session passed in by a test
    /// is used as is.
    private func session(for request: HTTPRequest, _ urlRequest: URLRequest) -> URLSession {
        guard session === NetworkCache.session else { return session }
        let isPrivate = request.requiresAuth
            || urlRequest.value(forHTTPHeaderField: "Authorization") != nil
            || urlRequest.value(forHTTPHeaderField: "POLY_ADDRESS") != nil
        return isPrivate ? NetworkCache.privateSession : session
    }

    private func buildURLRequest(_ request: HTTPRequest) async throws -> URLRequest {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent(request.path.hasPrefix("/")
                ? String(request.path.dropFirst())
                : request.path),
            resolvingAgainstBaseURL: false
        ) else { throw APIError.invalidURL }

        let repeated = request.repeated.flatMap { key, values in
            values.map { URLQueryItem(name: key, value: $0) }
        }
        let items = (request.query
            .compactMap { key, value -> URLQueryItem? in
                guard let value, !value.isEmpty else { return nil }
                return URLQueryItem(name: key, value: value)
            }
            + repeated)
            .sorted { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") }
        if !items.isEmpty { components.queryItems = items }

        guard let url = components.url else { throw APIError.invalidURL }

        var req = URLRequest(url: url, cachePolicy: request.freshness.policy)
        req.httpMethod = request.method.rawValue
        req.httpBody = request.body
        req.timeoutInterval = request.patience ?? 25
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if request.body != nil {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (k, v) in request.headers { req.setValue(v, forHTTPHeaderField: k) }

        if request.requiresAuth {
            guard let authorizer else { throw APIError.unauthorized }
            // The L2 signature covers the path only — never the query string.
            let path = components.path
            let headers = try await authorizer.authorizationHeaders(
                method: request.method.rawValue,
                path: path,
                body: request.body
            )
            for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        }

        return req
    }
}
