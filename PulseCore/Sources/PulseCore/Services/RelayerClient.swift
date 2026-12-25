import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Gasless wallet operations through Polymarket's relayer, via Pulse's own
/// relay server.
///
/// The relayer needs Builder API credentials on every write, and those are a
/// server secret — they must never ship in the app. So the app talks to the
/// Pulse relay (`server/pulse-relay`), which checks the caller's Privy token,
/// adds the builder headers and forwards to `relayer-v2.polymarket.com`. Paths
/// here are the relayer's own, under `/relayer`.
///
/// Only Pulse's own users (Privy wallets) use this. An existing Polymarket
/// account connected through a wallet app is already deployed and approved.
public actor RelayerClient {

    public struct Transaction: Decodable, Sendable {
        public let transactionID: String?
        public let transactionHash: String?
        public let proxyAddress: String?
        public let state: String?

        public var isConfirmed: Bool { state == "STATE_CONFIRMED" }
        public var isFailed: Bool { state == "STATE_FAILED" || state == "STATE_INVALID" }
    }

    public enum RelayerError: Error, Sendable, Equatable {
        case notConfigured
        case failed(state: String)
        /// Its end wasn't seen. It may well have happened, so never offer
        /// to do it again as if it hadn't.
        case timedOut
    }

    /// Sends something that moves money or permissions. When the answer is
    /// lost on the way back, that is `timedOut`, not a failure.
    private func write<T: Decodable & Sendable>(_ request: HTTPRequest) async throws -> T {
        do {
            return try await http.send(request)
        } catch let error as APIError where Self.leavesOutcomeOpen(error) {
            throw RelayerError.timedOut
        }
    }

    static func leavesOutcomeOpen(_ error: APIError) -> Bool {
        switch error {
        case .timedOut, .transport, .unreachable, .decoding: true
        // 503 is the relay itself declining before anything was sent.
        case .http(let status, _): status >= 500 && status != 503
        default: false
        }
    }

    private let http: HTTPClient

    /// - Parameters:
    ///   - baseURL: the Pulse relay server.
    ///   - token: the signed-in Pulse user's Privy access token, or nil for
    ///     someone connecting an existing Polymarket account (the relay
    ///     serves them only on owner-signed session-key routes).
    public init(
        baseURL: URL,
        session: URLSession = NetworkCache.session,
        token: @escaping @Sendable () async -> String?
    ) {
        // No automatic retries: a retried submit could relay a batch twice.
        // Polling is the retry.
        self.http = HTTPClient(
            baseURL: baseURL,
            session: session,
            authorizer: BearerAuthorizer(token: token),
            maxRetries: 0
        )
    }

    // MARK: Reads

    /// Whether a Deposit Wallet is already deployed at `wallet`.
    public func isDeployed(depositWallet wallet: String) async throws -> Bool {
        struct Response: Decodable { let deployed: Bool }
        let response: Response = try await http.send(HTTPRequest(
            path: "/relayer/deployed",
            query: ["address": wallet, "type": "WALLET"],
            requiresAuth: true
        ))
        return response.deployed
    }

    /// The Deposit Wallet batch nonce for an owner.
    public func walletNonce(owner: String) async throws -> String {
        struct Response: Decodable {
            let nonce: Nonce
            /// The relayer has returned the nonce as both a string and a number.
            enum Nonce: Decodable {
                case text(String)
                init(from decoder: Decoder) throws {
                    let c = try decoder.singleValueContainer()
                    if let s = try? c.decode(String.self) { self = .text(s) }
                    else { self = .text(String(try c.decode(UInt64.self))) }
                }
                var value: String { if case .text(let s) = self { s } else { "0" } }
            }
        }
        let response: Response = try await http.send(HTTPRequest(
            path: "/relayer/v1/account/transactions/params",
            query: ["address": owner, "type": "WALLET"],
            requiresAuth: true
        ))
        return response.nonce.value
    }

    public func transaction(id: String) async throws -> Transaction? {
        let list: [Transaction] = try await http.send(HTTPRequest(
            path: "/relayer/transaction",
            query: ["id": id],
            requiresAuth: true
        ))
        return list.first
    }

    // MARK: Writes

    /// Deploys the signer's Deposit Wallet. Returns the relayer transaction id.
    public func deployDepositWallet(signer: String) async throws -> String {
        try await submit([
            "type": "WALLET-CREATE",
            "from": signer,
            "to": PolymarketContracts.depositWalletFactory,
            "metadata": "Deploy Deposit Wallet"
        ])
    }

    /// Relays a batch of calls from a Deposit Wallet, signed by its owner.
    /// Returns the relayer transaction id.
    public func executeBatch(
        account: TradingAccount,
        calls: [ContractCall],
        metadata: String,
        signer: EthereumSigner,
        validFor seconds: TimeInterval = 600
    ) async throws -> String {
        let nonce = try await walletNonce(owner: account.signer)
        let deadline = String(Int(Date().timeIntervalSince1970 + seconds))
        let signature = try await signer.signTypedData(
            TypedData.depositWalletBatch(wallet: account.wallet, nonce: nonce, deadline: deadline, calls: calls)
        )
        return try await submit([
            "type": "WALLET",
            "from": account.signer,
            "to": PolymarketContracts.depositWalletFactory,
            "nonce": nonce,
            "signature": signature,
            "metadata": metadata,
            "depositWalletParams": [
                "depositWallet": account.wallet,
                "deadline": deadline,
                "calls": calls.map { ["target": $0.target, "value": $0.value, "data": $0.data] }
            ]
        ])
    }

    // MARK: Session keys

    /// Authorizes `sessionSigner` to trade for the owner's Deposit Wallet.
    ///
    /// The owner signs one batch calling `authorizeSessionSigner` on the
    /// wallet itself; the relayer registers it. Returns once the relayer
    /// transaction confirms. The caller then waits for the CLOB to list the
    /// signer (`ClobService.sessionSigners()`).
    public func authorizeSessionSigner(
        owner: TradingAccount,
        ownerSigner: EthereumSigner,
        sessionSigner: String,
        validUntil: Int
    ) async throws {
        guard let call = ContractCall.authorizeSessionSigner(
            wallet: owner.wallet, sessionSigner: sessionSigner, validUntil: UInt64(validUntil)
        ) else { throw SignerError.signingFailed("invalid session signer") }
        let (nonce, deadline, signature) = try await signBatch(owner: owner, calls: [call], signer: ownerSigner)
        let id = try await sessionSignerOperation("/relayer/v1/session-signers/authorizations", [
            "walletAddress": owner.wallet,
            "sessionSignerAddress": sessionSigner,
            "scopes": SessionKeys.scopes,
            "validUntil": String(validUntil),
            "nonce": nonce,
            "deadline": deadline,
            "signature": signature
        ])
        try await waitForAccountTransaction(id: id)
    }

    /// Revokes a session signer. Needs the owner's signature.
    public func revokeSessionSigner(
        owner: TradingAccount,
        ownerSigner: EthereumSigner,
        sessionSigner: String
    ) async throws {
        guard let call = ContractCall.revokeSessionSigner(wallet: owner.wallet, sessionSigner: sessionSigner)
        else { throw SignerError.signingFailed("invalid session signer") }
        let (nonce, deadline, signature) = try await signBatch(owner: owner, calls: [call], signer: ownerSigner)
        let id = try await sessionSignerOperation("/relayer/v1/session-signers/revocations", [
            "walletAddress": owner.wallet,
            "sessionSignerAddress": sessionSigner,
            "nonce": nonce,
            "deadline": deadline,
            "signature": signature
        ])
        try await waitForAccountTransaction(id: id)
    }

    /// Deletes the signed-in user's Pulse account: the relay asks Privy to
    /// delete the user (their login and the wallet Privy holds for them)
    /// and forgets the wallets it recorded for them. Irreversible.
    public func deleteAccount() async throws {
        _ = try await http.data(for: HTTPRequest(method: .post, path: "/account/delete", requiresAuth: true))
    }

    private func signBatch(
        owner: TradingAccount, calls: [ContractCall], signer: EthereumSigner
    ) async throws -> (nonce: String, deadline: String, signature: String) {
        let nonce = try await walletNonce(owner: owner.signer)
        let deadline = String(Int(Date().timeIntervalSince1970 + 600))
        let signature = try await signer.signTypedData(
            TypedData.depositWalletBatch(wallet: owner.wallet, nonce: nonce, deadline: deadline, calls: calls)
        )
        return (nonce, deadline, signature)
    }

    private func sessionSignerOperation(_ path: String, _ body: [String: Any]) async throws -> String {
        struct Response: Decodable { let status: String?; let transactionId: String }
        let data = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        let response: Response = try await write(HTTPRequest(
            method: .post,
            path: path,
            body: data,
            headers: ["Content-Type": "application/json", "Idempotency-Key": UUID().uuidString],
            requiresAuth: true
        ))
        if let status = response.status, ["FAILED", "SUPERSEDED", "REPAIR_REQUIRED"].contains(status) {
            throw RelayerError.failed(state: status)
        }
        return response.transactionId
    }

    /// Polls `/v1/account/transactions/{id}`, the endpoint session-key
    /// operations report on.
    public func waitForAccountTransaction(id: String, timeout: TimeInterval = 90) async throws {
        struct Response: Decodable { let state: String }
        let start = Date()
        while Date().timeIntervalSince(start) < timeout {
            if let tx: Response = try? await http.send(HTTPRequest(
                path: "/relayer/v1/account/transactions/\(id)", requiresAuth: true
            )) {
                if tx.state == "STATE_CONFIRMED" { return }
                if tx.state == "STATE_FAILED" || tx.state == "STATE_INVALID" {
                    throw RelayerError.failed(state: tx.state)
                }
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        throw RelayerError.timedOut
    }

    /// Polls until the transaction confirms, fails, or `timeout` passes.
    @discardableResult
    public func waitForConfirmation(
        id: String,
        timeout: TimeInterval = 90,
        interval: TimeInterval = 2
    ) async throws -> Transaction {
        let start = Date()
        while Date().timeIntervalSince(start) < timeout {
            if let tx = try? await transaction(id: id) {
                if tx.isConfirmed { return tx }
                if tx.isFailed { throw RelayerError.failed(state: tx.state ?? "unknown") }
            }
            try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
        }
        throw RelayerError.timedOut
    }

    private func submit(_ body: [String: Any]) async throws -> String {
        struct Response: Decodable { let transactionID: String }
        let data = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        let response: Response = try await write(HTTPRequest(
            method: .post,
            path: "/relayer/submit",
            body: data,
            headers: ["Content-Type": "application/json"],
            requiresAuth: true
        ))
        return response.transactionID
    }
}

/// `Authorization: Bearer <token>` for the Pulse relay, when there is one.
public struct BearerAuthorizer: RequestAuthorizing {
    private let token: @Sendable () async -> String?

    public init(token: @escaping @Sendable () async -> String?) {
        self.token = token
    }

    public func authorizationHeaders(method: String, path: String, body: Data?) async throws -> [String: String] {
        guard let token = await token() else { return [:] }
        return ["Authorization": "Bearer \(token)"]
    }
}
