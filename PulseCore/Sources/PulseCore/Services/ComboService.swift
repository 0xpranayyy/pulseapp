import Foundation

/// Buys and sells combos.
///
/// A combo has no order book. Pulse asks for a price, Polymarket's traders
/// compete to give the best one, and that price holds for a few seconds:
///
///  1. `requestPrice` opens a request and returns the winning quote,
///  2. `accept` signs an Exchange v3 order for exactly that quote,
///  3. `status` follows it until it is final.
///
/// Port of https://docs.polymarket.com/trading/combos/requesters. This
/// gateway refuses builder codes (`BUILDER_ATTRIBUTION_NOT_ALLOWED`), so a
/// combo carries none until Polymarket gives Pulse its Builder Gateway.
public actor ComboService {
    static let requestsPath = "/v1/requester/rfq/requests"

    private let client: HTTPClient
    private let accountProvider: @Sendable () async throws -> TradingAccount

    /// - Parameter account: who is trading. Asking for a price signs nothing,
    ///   so it must not prompt.
    public init(client: HTTPClient, account: @escaping @Sendable () async throws -> TradingAccount) {
        self.client = client
        self.accountProvider = account
    }

    public init(authenticator: ClobAuthenticator, account: @escaping @Sendable () async throws -> TradingAccount) {
        self.init(client: HTTPClient(baseURL: PolymarketHost.combos, authorizer: authenticator), account: account)
    }

    // MARK: Asking

    /// The best price for spending `dollars`, fees included, on every pick
    /// in `legs` coming true.
    public func priceToBuy(legs: [String], dollars: Double) async throws -> ComboQuote {
        guard let budget = PUSD.baseUnits(dollars) else { throw ComboProblem.amountTooSmall }
        return try await requestPrice(legs: legs, side: .buy, size: budget, holding: nil)
    }

    /// The best price for selling `shares` of a combo already held.
    public func priceToSell(_ position: ComboPosition, shares: Double) async throws -> ComboQuote {
        // Never ask to sell more than is held, whatever the caller typed.
        guard let size = PUSD.baseUnits(min(shares, position.shares)) else { throw ComboProblem.amountTooSmall }
        return try await requestPrice(legs: position.legs.map(\.positionId), side: .sell,
                                      size: size, holding: position.positionId)
    }

    private func requestPrice(legs: [String], side: OrderSide, size: UInt64, holding: String?) async throws -> ComboQuote {
        guard legs.count >= ComboDraft.minimum, Set(legs).count == legs.count else { throw ComboProblem.tooFewPicks }
        let account = try await accountProvider()
        guard account.type != .eoa else { throw ComboProblem.unsupportedWallet }

        let body = PriceRequest(
            signerAddress: account.orderSigner, makerAddress: account.maker,
            signatureType: account.type.rawValue, legs: legs, direction: side.rawValue,
            size: .init(unit: side == .buy ? "notional" : "shares", value: String(size))
        )
        let reply: Reply = try await send(.post, Self.requestsPath, body: body)
        if let error = reply.error { throw ComboProblem(code: error.code, conflict: nil) }
        guard let request = reply.request, let quote = reply.quote else { throw ComboProblem.noPrice }

        let result = ComboQuote(
            requestId: reply.id, quoteId: quote.id, side: side, wallet: account.maker,
            positionId: request.yesPositionId, legs: legs,
            makerAmount: quote.maker, takerAmount: quote.taker,
            required: quote.required, received: quote.received,
            receivedAt: Date(), deadline: reply.expiresAt.map { Date(timeIntervalSince1970: $0 / 1000) }
        )
        // The gateway writes the numbers Pulse signs, so none is taken on
        // trust: the order must be for these picks, inside this amount.
        guard Set(request.legs) == Set(legs), request.direction == side.rawValue,
              ComboQuote.isCombo(positionId: request.yesPositionId, condition: request.conditionId),
              holding == nil || holding == request.yesPositionId,
              result.isWithin(size) else { throw ComboProblem.unexpectedQuote }
        return result
    }

    // MARK: Taking it

    /// Signs and accepts a quote. Returns as soon as the exchange has it;
    /// follow with `settle`. The key comes from the caller because a price
    /// lasts five seconds: any Face ID prompt has to come before asking.
    public func accept(_ quote: ComboQuote, signer: EthereumSigner, account: TradingAccount) async throws -> ComboStatus {
        guard account.maker.lowercased() == quote.wallet.lowercased() else { throw ComboProblem.accountChanged }
        guard !quote.hasExpired() else { throw ComboProblem.priceExpired }

        let order = PolymarketOrder(
            salt: UInt64.random(in: 1...9_007_199_254_740_990),
            maker: account.maker, signer: account.orderSigner, tokenId: quote.positionId,
            makerAmount: String(quote.makerAmount), takerAmount: String(quote.takerAmount),
            side: quote.side, signatureType: account.type,
            // Seconds here, unlike the order book's milliseconds.
            timestamp: String(Int(Date().timeIntervalSince1970))
        )
        let signature = try await account.sign(order, exchange: .protocolV2, with: signer)
        let path = "\(Self.requestsPath)/\(quote.requestId)/accept"
        do {
            // Sending the same acceptance twice never trades twice, so the
            // client may repeat it when the connection drops.
            let reply: Reply = try await send(.post, path, body: Acceptance(quoteId: quote.quoteId, order: order, signature: signature))
            return ComboStatus(reply)
        } catch let error as APIError where error.leavesOutcomeOpen {
            // It may have gone through all the same. Its status decides.
            return ComboStatus(state: .working, transaction: nil, problem: nil)
        }
    }

    public func status(_ requestId: String) async throws -> ComboStatus {
        ComboStatus(try await send(.get, "\(Self.requestsPath)/\(requestId)", body: Optional<Acceptance>.none))
    }

    /// Follows an accepted quote to its end. Gives up watching after
    /// `timeout` with `.working`: the trade can still complete, and shows
    /// in the portfolio when it does.
    public func settle(_ quote: ComboQuote, from first: ComboStatus, timeout: TimeInterval = 60,
                       every pause: TimeInterval = 1) async throws -> ComboStatus {
        var latest = first
        let start = Date()
        while latest.state == .working, Date().timeIntervalSince(start) < timeout {
            try await Task.sleep(for: .seconds(pause))
            do {
                latest = try await status(quote.requestId)
            } catch ComboProblem.priceExpired {
                // 409: no acceptance on record. Past the deadline, with a
                // little room for one still on its way, none can come.
                if quote.hasExpired(at: Date().addingTimeInterval(-3)) { throw ComboProblem.priceExpired }
            } catch is ComboProblem {
                // Being asked too often, or any refusal to answer, is about
                // the question. The trade itself may be going through.
                continue
            } catch is APIError {
                continue
            }
        }
        if let problem = latest.problem, latest.state == .failed { throw problem }
        return latest
    }

    // MARK: Wire

    private func send<Body: Encodable>(_ method: HTTPRequest.Method, _ path: String, body: Body?) async throws -> Reply {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let request = HTTPRequest(method: method, path: path, body: try body.map(encoder.encode), requiresAuth: true)
        do {
            return try await client.send(request)
        } catch let APIError.http(status, text) {
            guard let data = text?.data(using: .utf8),
                  let failure = try? JSONDecoder().decode(Failure.self, from: data) else {
                throw APIError.http(status: status, body: text)
            }
            // A server fault says nothing about whether the trade happened,
            // except when it names the balance.
            if status >= 500, failure.code != "PRE_EXECUTION_BALANCE_RESERVATION_FAILED" {
                throw APIError.http(status: status, body: text)
            }
            throw ComboProblem(code: failure.code, conflict: failure.conflict.map { $0.legs + $0.with })
        } catch APIError.rateLimited {
            throw ComboProblem.tooManyRequests
        }
    }

    struct PriceRequest: Encodable {
        struct Size: Encodable {
            let unit: String
            let value: String
            enum CodingKeys: String, CodingKey { case unit, value = "value_e6" }
        }
        let signerAddress: String
        let makerAddress: String
        let signatureType: Int
        let legs: [String]
        let direction: String
        let side = "YES"
        let size: Size
        enum CodingKeys: String, CodingKey {
            case signerAddress = "signer_address", makerAddress = "maker_address", signatureType = "signature_type"
            case legs = "leg_position_ids", direction, side, size = "requested_size"
        }
    }

    struct Acceptance: Encodable {
        struct SignedOrder: Encodable {
            let salt, maker, signer, tokenId, makerAmount, takerAmount: String
            let side, signatureType: Int
            let timestamp, metadata, builder, signature: String
        }
        let quoteId: String
        let order: SignedOrder
        enum CodingKeys: String, CodingKey { case quoteId = "quote_id", order = "signed_order" }

        init(quoteId: String, order: PolymarketOrder, signature: String) {
            self.quoteId = quoteId
            self.order = SignedOrder(
                salt: String(order.salt), maker: order.maker, signer: order.signer, tokenId: order.tokenId,
                makerAmount: order.makerAmount, takerAmount: order.takerAmount,
                side: order.side == .buy ? 0 : 1, signatureType: order.signatureType.rawValue,
                timestamp: order.timestamp, metadata: order.metadata, builder: order.builder, signature: signature
            )
        }
    }

    struct Reply: Decodable, Sendable {
        struct Problem: Decodable, Sendable { let code: String }
        struct Request: Decodable, Sendable {
            let legs: [String]
            let conditionId: String
            let yesPositionId: String
            let direction: String
            enum CodingKeys: String, CodingKey {
                case legs = "leg_position_ids", conditionId = "condition_id", yesPositionId = "yes_position_id", direction
            }
        }
        struct Quote: Decodable, Sendable {
            let id: String
            let maker, taker, required, received: UInt64
            enum CodingKeys: String, CodingKey {
                case id = "quote_id", maker = "maker_amount_e6", taker = "taker_amount_e6"
                case required = "total_required_e6", received = "net_receive_e6"
            }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = try c.decode(String.self, forKey: .id)
                func units(_ key: CodingKeys) throws -> UInt64 {
                    guard let value = UInt64(try c.decode(String.self, forKey: key)) else {
                        throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "not a whole amount")
                    }
                    return value
                }
                maker = try units(.maker)
                taker = try units(.taker)
                required = try units(.required)
                received = try units(.received)
            }
        }
        let id: String
        let status: String
        let expiresAt: Double?
        let request: Request?
        let quote: Quote?
        let transaction: String?
        let error: Problem?
        enum CodingKeys: String, CodingKey {
            case id = "rfq_id", status, expiresAt = "expires_at", request, quote, transaction = "tx_hash", error
        }
    }

    private struct Failure: Decodable {
        struct Conflict: Decodable {
            let legs: [String]
            let with: [String]
            enum CodingKeys: String, CodingKey { case legs, with = "conflicts_with" }
        }
        let code: String
        let conflict: Conflict?
    }
}

private extension APIError {
    /// The request may have been carried out even though this came back.
    var leavesOutcomeOpen: Bool {
        if case .decoding = self { return true }
        return isRetryable
    }
}

// MARK: - A price

/// A trader's price for a combo, good for a few seconds. Amounts are in
/// millionths of a dollar or share, exactly as they will be signed.
public struct ComboQuote: Hashable, Sendable, Identifiable {
    public let requestId: String
    public let quoteId: String
    public let side: OrderSide
    public let wallet: String
    public let positionId: String
    public let legs: [String]
    public let makerAmount: UInt64
    public let takerAmount: UInt64
    /// Leaves the wallet: dollars with fees when buying, shares when selling.
    public let required: UInt64
    /// Arrives: shares when buying, dollars after fees when selling.
    public let received: UInt64
    public let receivedAt: Date
    public let deadline: Date?

    public var id: String { quoteId }

    public init(requestId: String, quoteId: String, side: OrderSide, wallet: String, positionId: String,
                legs: [String], makerAmount: UInt64, takerAmount: UInt64, required: UInt64, received: UInt64,
                receivedAt: Date, deadline: Date?) {
        self.requestId = requestId
        self.quoteId = quoteId
        self.side = side
        self.wallet = wallet
        self.positionId = positionId
        self.legs = legs
        self.makerAmount = makerAmount
        self.takerAmount = takerAmount
        self.required = required
        self.received = received
        self.receivedAt = receivedAt
        self.deadline = deadline
    }

    public var dollars: Double { Double(side == .buy ? required : received) / 1_000_000 }
    public var shares: Double { Double(side == .buy ? received : required) / 1_000_000 }
    /// What one share costs, or brings in, all fees counted.
    public var pricePerShare: Double { shares > 0 ? dollars / shares : 0 }
    /// Polymarket's fee inside `dollars`.
    public var fees: Double {
        let gross = side == .buy ? makerAmount : takerAmount
        let net = side == .buy ? required : received
        return Double(gross > net ? gross - net : net - gross) / 1_000_000
    }

    /// The traders' window as Polymarket documents it, for a phone whose
    /// clock disagrees with the server's.
    public static let window: TimeInterval = 5

    /// When this price stops counting, by this phone's clock.
    public var expires: Date {
        guard let deadline else { return receivedAt.addingTimeInterval(Self.window) }
        let left = deadline.timeIntervalSince(receivedAt)
        return left > 0.5 && left <= 15 ? deadline : receivedAt.addingTimeInterval(Self.window)
    }

    public func hasExpired(at now: Date = Date()) -> Bool { now >= expires }

    /// The same trade for the same money or better, so it can stand in for
    /// one a person already agreed to.
    public func isNoWorse(than agreed: ComboQuote) -> Bool {
        side == agreed.side && positionId == agreed.positionId && wallet == agreed.wallet
            && required <= agreed.required && received >= agreed.received
    }

    /// The order takes no more than was offered up.
    func isWithin(_ size: UInt64) -> Bool {
        guard makerAmount > 0, takerAmount > 0, required <= size, makerAmount <= required else { return false }
        return side == .buy ? received == takerAmount && received >= required : received <= takerAmount && received > 0
            && received <= required
    }

    /// A combo's id is its 31-byte condition, which starts 0x03, followed by
    /// the outcome; 0 is Yes.
    static func isCombo(positionId: String, condition: String) -> Bool {
        guard let id = EIP712.encodeUInt256(decimalString: positionId), let condition = Data(hexString: condition),
              condition.count >= 31, condition.first == 3 else { return false }
        return id.prefix(31) == condition.prefix(31) && id.last == 0
    }
}

/// Where an accepted combo is.
public struct ComboStatus: Hashable, Sendable {
    public enum State: Hashable, Sendable { case working, done, failed }
    public let state: State
    public let transaction: String?
    public let problem: ComboProblem?

    public init(state: State, transaction: String?, problem: ComboProblem?) {
        self.state = state
        self.transaction = transaction
        self.problem = problem
    }

    init(_ reply: ComboService.Reply) {
        transaction = reply.transaction
        switch reply.status {
        case "FILLED", "CONFIRMED":
            state = .done
            problem = nil
        case "FAILED", "EXPIRED", "CANCELED", "REJECTED":
            state = .failed
            problem = reply.status == "EXPIRED" ? .priceExpired
                : reply.error.map { ComboProblem(code: $0.code, conflict: nil, accepted: true) } ?? .declined
        // Anything new counts as still going: never call a trade finished
        // on a word Pulse doesn't know.
        default:
            state = .working
            problem = nil
        }
    }
}

// MARK: - What can go wrong

public enum ComboProblem: Error, Hashable, Sendable {
    case noPrice
    case priceExpired
    /// The picks, by position id, that can't all happen.
    case cannotCombine([String])
    case notEnoughMoney
    case tooManyRequests
    case declined
    case unsupportedWallet
    case accountChanged
    case amountTooSmall
    case tooFewPicks
    case unexpectedQuote
    case unavailable

    init(code: String, conflict: [String]?, accepted: Bool = false) {
        switch code {
        case "NO_QUOTES": self = .noPrice
        case "CONTRADICTORY_LEGS": self = .cannotCombine(conflict ?? [])
        case "EXPIRED_RFQ", "INVALID_RFQ_STATE", "QUOTE_MISMATCH": self = .priceExpired
        case "PRE_EXECUTION_BALANCE_RESERVATION_FAILED": self = .notEnoughMoney
        case "RATE_LIMITED": self = .tooManyRequests
        case "UNSUPPORTED_REQUESTER_SIGNATURE_TYPE": self = .unsupportedWallet
        default: self = accepted ? .declined : .unavailable
        }
    }

    public var title: String {
        switch self {
        case .noPrice: "No price right now"
        case .priceExpired: "That price ran out"
        case .cannotCombine: "These can’t all happen"
        case .notEnoughMoney: "Not enough cash"
        case .tooManyRequests: "One moment"
        case .declined: "The trade didn’t go through"
        case .unsupportedWallet: "This account can’t trade combos"
        case .accountChanged: "Account changed"
        case .amountTooSmall: "Enter a bigger amount"
        case .tooFewPicks: "Add another pick"
        case .unexpectedQuote: "That price didn’t match"
        case .unavailable: "Combos aren’t available"
        }
    }

    public var message: String {
        switch self {
        case .noPrice: "No trader offered a price for this combo. Try again, change the amount, or remove a pick."
        case .priceExpired: "Nothing was traded. Get a new price to carry on."
        case .cannotCombine: "At least two of your picks rule each other out. Remove one to carry on."
        case .notEnoughMoney: "Your cash doesn’t cover this. Nothing was traded."
        case .tooManyRequests: "You’ve asked for a lot of prices. Wait a minute and try again."
        case .declined: "The trader pulled out before it was final. Nothing was traded."
        case .unsupportedWallet: "Combos need a Polymarket account wallet."
        case .accountChanged: "Get a new price for the account you’re using now."
        case .amountTooSmall: "This amount is too small to price."
        case .tooFewPicks: "A combo needs at least two picks."
        case .unexpectedQuote: "Pulse turned it down because it wasn’t for what you asked. Nothing was traded."
        case .unavailable: "Polymarket couldn’t price this combo. One of the picks may have closed. Nothing was traded."
        }
    }
}
