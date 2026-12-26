#if PERPS
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum PerpProblem: Error, Sendable, Equatable {
    case notReady
    case notEnoughMoney
    case priceMoved
    case tooMuchLeverage
    case tooSmall
    case marketClosed
    case marketFull
    case alreadyOpen
    case beingClosed
    case stopTooClose
    case restricted
    case signInAgain
    case feeChanged
    /// The answer never came. The order may or may not have gone in.
    case unknownOutcome
    case refused(String)

    init(code: String) {
        switch code {
        case "insufficient_margin", "insufficient_margin_at_fill", "margin_below_required_initial": self = .notEnoughMoney
        case "fok_unfilled", "mark_price_stale", "mark_price_unavailable", "taker_cap_exceeded", "sweep_cap_exceeded": self = .priceMoved
        case "invalid_leverage": self = .tooMuchLeverage
        case "below_min_notional": self = .tooSmall
        case "instrument_disabled", "instrument_close_only", "instrument_settled", "stock_split_restricted",
             "post_only_rejected": self = .marketClosed
        case "open_interest_cap_exceeded", "account_open_interest_cap_exceeded": self = .marketFull
        case "account_liquidating": self = .beingClosed
        case "tp_sl_trigger_past_liquidation": self = .stopTooClose
        case "account_restricted": self = .restricted
        default: self = .refused(code)
        }
    }

    public var title: String {
        switch self {
        case .unknownOutcome: "Checking what happened"
        case .priceMoved: "The price moved"
        case .notEnoughMoney: "Not enough in Perps"
        case .feeChanged: "The fee was updated"
        default: "That didn’t go through"
        }
    }

    public var message: String {
        switch self {
        case .notReady: "Perps isn’t set up on this account yet."
        case .notEnoughMoney: "Add money to Perps, or put in less."
        case .priceMoved: "It moved further than you’d agreed to, so nothing was bought or sold. Try again at the new price."
        case .tooMuchLeverage: "This market doesn’t allow that much leverage at this size. Lower it and try again."
        case .tooSmall: "Positions start at $10 in size. Put in a little more."
        case .marketClosed: "This market isn’t taking new positions right now."
        case .marketFull: "This market has reached its limit for new positions. Try a smaller amount or come back later."
        case .alreadyOpen: "You already have a position here. Close it before opening another."
        case .beingClosed: "Polymarket is closing this position, so it can’t be changed."
        case .stopTooClose: "The price is already past that. Pick a stop further away."
        case .restricted: "Polymarket doesn’t allow perps on this account."
        case .signInAgain: "Your perps session ended. Try again to start a new one."
        case .feeChanged: "Check the new figure, then hold again. Nothing was sent."
        case .unknownOutcome: "The connection dropped before Polymarket answered. Check your positions before trying again."
        case .refused: "Polymarket refused it. Nothing changed. Try again in a moment."
        }
    }
}

/// An exit that waits at Polymarket for the price to reach it, so it works
/// with Pulse closed and the phone off.
public struct PerpExit: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case stop = "sl", take = "tp" }
    public let id: Int
    public let instrument: Int
    public let kind: Kind
    public let price: Double

    public init(id: Int, instrument: Int, kind: Kind, price: Double) {
        self.id = id; self.instrument = instrument; self.kind = kind; self.price = price
    }
}

public struct PerpAccount: Sendable, Hashable {
    public var portfolio: PerpPortfolio
    public var exits: [PerpExit]

    public init(portfolio: PerpPortfolio, exits: [PerpExit]) {
        self.portfolio = portfolio
        self.exits = exits
    }

    public func exit(_ kind: PerpExit.Kind, for instrument: Int) -> PerpExit? {
        let mine = exits.filter { $0.instrument == instrument && $0.kind == kind }
        guard let position = portfolio.positions.first(where: { $0.instrumentId == instrument }) else { return mine.first }
        // With two, the one that would act first is the one to show.
        return mine.min { abs($0.price - position.entry) < abs($1.price - position.entry) }
    }
}

public struct PerpOpened: Sendable, Hashable {
    public let position: PerpPosition
    /// False only if Polymarket wouldn't take the stop that was asked for.
    /// The person must be told straight away.
    public let isStopOn: Bool

    public init(position: PerpPosition, isStopOn: Bool) {
        self.position = position
        self.isStopOn = isStopOn
    }
}

/// Opens, watches and closes perps positions.
///
/// Three rules keep this safe. Orders fill in full or not at all, because
/// Polymarket cancels a stop loss attached to an order that only part-fills.
/// Every order carries the worst price it may fill at. And nothing that
/// moves money is ever sent twice: a lost answer is looked up, not retried.
public actor PerpsTradingService {
    private let client: HTTPClient
    private let credentials: @Sendable () async throws -> PerpCredentials
    private let now: @Sendable () -> Date

    /// How far past the price on screen an order may fill: 0.5%.
    public static let priceAllowance = 0.005
    /// Closing matters more than price, so it's given more.
    static let closingAllowance = 0.03

    public init(client: HTTPClient = HTTPClient(baseURL: PolymarketHost.perps),
                now: @escaping @Sendable () -> Date = { Date() },
                credentials: @escaping @Sendable () async throws -> PerpCredentials) {
        self.client = client
        self.now = now
        self.credentials = credentials
    }

    // MARK: Setting up

    private struct Registered: Decodable, Sendable { let registered: Bool }
    private struct Secret: Decodable, Sendable { let secret: String }

    public static func isRegistered(_ owner: String, client: HTTPClient = HTTPClient(baseURL: PolymarketHost.perps)) async throws -> Bool {
        let reply: Registered = try await client.get("/v1/info/registered", query: ["address": owner])
        return reply.registered
    }

    /// Makes a week-long trading key and has the account's owner approve it.
    public static func authorize(owner: String, signer: EthereumSigner,
                                 client: HTTPClient = HTTPClient(baseURL: PolymarketHost.perps),
                                 now: Date = Date()) async throws -> PerpCredentials {
        let (key, _) = try await StoredSessionKey.generate(wallet: owner)
        let expires = now.addingTimeInterval(PerpCredentials.lifetime)
        let salt = UInt64(UInt32.random(in: 1...UInt32.max)), timestamp = milliseconds(now), expiry = milliseconds(expires)
        let signature = try await signer.signTypedData(
            PerpsTypedData.createProxy(address: key.address, expires: expiry, salt: salt, timestamp: timestamp)
        )
        let body: [String: Any] = [
            "op": ["type": "createProxy", "args": ["owner": owner, "proxy": key.address, "expiry": expiry] as [String: Any]] as [String: Any],
            "sig": signature, "salt": salt, "ts": timestamp, "label": "Pulse"
        ]
        let reply: Secret = try await client.send(HTTPRequest(method: .post, path: "/v1/account/proxy", body: try json(body),
                                                              headers: ["Content-Type": "application/json"]))
        return PerpCredentials(privateKeyHex: key.privateKeyHex, address: key.address, secret: reply.secret,
                               owner: owner, expires: expires)
    }

    // MARK: Reading

    private struct OpenOrder: Decodable, Sendable {
        struct Exit: Decodable, Sendable { let kind: String; let trp: LenientDouble? }
        let order_id: Int
        let instrument_id: Int
        let tpsl: Exit?
    }

    public func account() async throws -> PerpAccount {
        let headers = try await credentials().headers
        async let portfolio: PerpPortfolio = read("/v1/account/portfolio", headers: headers)
        async let orders: [OpenOrder] = read("/v1/account/open-orders", headers: headers)
        return PerpAccount(portfolio: try await portfolio, exits: try await orders.compactMap { order in
            guard let exit = order.tpsl, let kind = PerpExit.Kind(rawValue: exit.kind), let price = exit.trp?.value else { return nil }
            return PerpExit(id: order.order_id, instrument: order.instrument_id, kind: kind, price: price)
        })
    }

    private func read<T: Decodable & Sendable>(_ path: String, query: [String: String?] = [:], headers: [String: String]) async throws -> T {
        do {
            return try await client.send(HTTPRequest(path: path, query: query, headers: headers))
        } catch APIError.unauthorized {
            throw PerpProblem.signInAgain
        }
    }

    // MARK: Opening

    public func open(_ plan: PerpPlan) async throws -> PerpOpened {
        guard plan.problem == nil else { throw PerpProblem.tooSmall }
        let instrument = plan.instrument
        let before = try await account()
        guard !before.portfolio.positions.contains(where: { $0.instrumentId == instrument.id }) else { throw PerpProblem.alreadyOpen }
        guard before.portfolio.available + 0.005 >= plan.money + plan.openingFee else { throw PerpProblem.notEnoughMoney }

        // Always separate money, and always said outright: left alone,
        // Polymarket uses the market's highest leverage.
        try await setLeverage(plan.leverage, on: instrument.id)

        let quantity = PerpDecimal.text(plan.quantity, decimals: instrument.quantityDecimals)
        let clientId = Self.clientId()
        let worst = Self.worstPrice(plan.price, buying: plan.side == .long, allowance: Self.priceAllowance,
                                    decimals: instrument.priceDecimals)
        var orders = [PerpOrder(instrument: instrument.id, buys: plan.side == .long, price: worst,
                                quantity: quantity, timeInForce: "fok", clientId: clientId)]
        if let price = plan.takePrice {
            orders.append(exitOrder(instrument.id, plan.side, quantity, .take(PerpDecimal.text(price, decimals: instrument.priceDecimals))))
        }
        if let price = plan.stopPrice {
            orders.append(exitOrder(instrument.id, plan.side, quantity, .stop(PerpDecimal.text(price, decimals: instrument.priceDecimals))))
        }

        let acks: [Ack]
        do {
            acks = try await place(orders, group: orders.count > 1 ? "order" : nil)
        } catch PerpProblem.unknownOutcome {
            // It may be open. The position says so for certain.
            guard let opened = try? await waitForPosition(instrument.id) else { throw PerpProblem.unknownOutcome }
            return try await settle(opened, plan)
        }
        if let error = acks.first?.error { throw PerpProblem(code: error) }

        if let opened = try? await waitForPosition(instrument.id) { return try await settle(opened, plan) }
        // Accepted, then nothing: an order that couldn't fill in full.
        guard let status = try? await outcome(of: clientId), status != "filled" else { throw PerpProblem.unknownOutcome }
        throw PerpProblem(code: status)
    }

    private func exitOrder(_ instrument: Int, _ side: PerpSide, _ quantity: String, _ trigger: PerpOrder.Trigger) -> PerpOrder {
        PerpOrder(instrument: instrument, buys: side == .short, quantity: quantity, reducesOnly: true, trigger: trigger)
    }

    /// Reads back that the stop is really there, and sets one if it isn't.
    private func settle(_ found: PerpAccount, _ plan: PerpPlan) async throws -> PerpOpened {
        guard let position = found.portfolio.positions.first(where: { $0.instrumentId == plan.instrument.id }) else {
            throw PerpProblem.unknownOutcome
        }
        guard let price = plan.stopPrice else { return PerpOpened(position: position, isStopOn: true) }
        var current = found
        for attempt in 0..<3 {
            if current.exit(.stop, for: plan.instrument.id) != nil { return PerpOpened(position: position, isStopOn: true) }
            if attempt == 1 { try? await placeExit(.stop, at: price, on: position, decimals: plan.instrument.priceDecimals) }
            try? await Task.sleep(for: .milliseconds(500))
            if let next = try? await account() { current = next }
        }
        return PerpOpened(position: position, isStopOn: current.exit(.stop, for: plan.instrument.id) != nil)
    }

    private func waitForPosition(_ instrument: Int) async throws -> PerpAccount? {
        for attempt in 0..<8 {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(attempt < 4 ? 300 : 700)) }
            if let account = try? await account(),
               account.portfolio.positions.contains(where: { $0.instrumentId == instrument }) { return account }
        }
        throw PerpProblem.unknownOutcome
    }

    private struct OrderState: Decodable, Sendable { let status: String }

    private func outcome(of clientId: String) async throws -> String? {
        let states: [OrderState] = try await read("/v1/account/orders", query: ["client_order_id": clientId],
                                                  headers: try await credentials().headers)
        return states.first?.status
    }

    // MARK: Changing and closing

    /// Closes `share` of a position (1 is all of it). It can only ever make
    /// the position smaller, whatever has happened to it since.
    public func close(_ position: PerpPosition, share: Double = 1, instrument: PerpInstrument, price: Double) async throws {
        let whole = share >= 0.999
        let quantity = whole ? position.quantity
            : PerpMath.roundDown(position.quantity * share, decimals: instrument.quantityDecimals)
        guard quantity > 0 else { throw PerpProblem.tooSmall }
        let buying = position.side == .short
        let order = PerpOrder(
            instrument: instrument.id, buys: buying,
            price: Self.worstPrice(price, buying: buying, allowance: Self.closingAllowance, decimals: instrument.priceDecimals),
            quantity: PerpDecimal.text(quantity, decimals: instrument.quantityDecimals),
            // Part of a close is better than none, unlike part of an open.
            timeInForce: "ioc", reducesOnly: true, clientId: Self.clientId()
        )
        if let error = try await place([order], group: nil).first?.error { throw PerpProblem(code: error) }
    }

    /// Sets the stop or take profit for the whole position, in place of any
    /// there now. `nil` takes it off.
    public func setExit(_ kind: PerpExit.Kind, at price: Double?, on position: PerpPosition,
                        instrument: PerpInstrument, replacing old: [PerpExit]) async throws {
        let old = old.filter { $0.instrument == instrument.id && $0.kind == kind }
        if !old.isEmpty { try await cancel(old.map(\.id)) }
        guard let price else { return }
        do {
            try await placeExit(kind, at: price, on: position, decimals: instrument.priceDecimals)
        } catch {
            // The old one is gone. Put it back rather than leave nothing.
            if let previous = old.first {
                try? await placeExit(kind, at: previous.price, on: position, decimals: instrument.priceDecimals)
            }
            throw error
        }
    }

    private func placeExit(_ kind: PerpExit.Kind, at price: Double, on position: PerpPosition, decimals: Int) async throws {
        let text = PerpDecimal.text(price, decimals: decimals)
        // "0" means the whole position, however big it is when this acts.
        let order = exitOrder(position.instrumentId, position.side, "0", kind == .stop ? .stop(text) : .take(text))
        if let error = try await place([order], group: "position").first?.error { throw PerpProblem(code: error) }
    }

    private func cancel(_ ids: [Int]) async throws {
        let acks: [Ack] = try await command(.delete, "/v1/trade/orders", signed: [.string("cancelOrders"), .array(ids.map { .uint(UInt64($0)) })],
                                            body: ["type": "cancelOrders", "args": ids])
        // Already gone is what was wanted.
        let gone: Set = ["order_not_in_orderbook", "order_already_terminal", "order_not_found", "order_unknown"]
        if let error = acks.compactMap(\.error).first(where: { !gone.contains($0) }) { throw PerpProblem(code: error) }
    }

    /// Puts more money behind a position, which moves its forced close away.
    public func addMoney(_ dollars: Double, to position: PerpPosition) async throws {
        guard dollars > 0 else { throw PerpProblem.tooSmall }
        let amount = PerpDecimal.text(dollars, decimals: 2)
        let ack: Ack = try await command(.patch, "/v1/trade/margin",
                                         signed: [.string("updateMargin"), .array([.uint(UInt64(position.instrumentId)), .string(amount)])],
                                         body: ["type": "updateMargin", "args": ["iid": position.instrumentId, "amt": amount] as [String: Any]])
        if let error = ack.error { throw PerpProblem(code: error) }
    }

    private func setLeverage(_ leverage: Int, on instrument: Int) async throws {
        let ack: Ack = try await command(.patch, "/v1/trade/leverage",
                                         signed: [.string("updateLeverage"), .array([.uint(UInt64(instrument)), .uint(UInt64(leverage)), .bool(false)])],
                                         body: ["type": "updateLeverage", "args": ["iid": instrument, "lev": leverage, "cross": false] as [String: Any]])
        if let error = ack.error { throw PerpProblem(code: error) }
    }

    // MARK: Money in and out

    /// Moves pUSD from the trading wallet into Perps. Approves exactly this
    /// amount, never more, so nothing stays open afterwards.
    public static func depositCalls(dollars: Double, owner: String) -> [ContractCall]? {
        guard let amount = PUSD.baseUnits(dollars), amount > 0,
              let token = EIP712.encodeAddress(PolymarketContracts.collateralToken),
              let spender = EIP712.encodeAddress(PolymarketContracts.perpsDeposit),
              let to = EIP712.encodeAddress(owner) else { return nil }
        let approve = Data([0x09, 0x5e, 0xa7, 0xb3]) + spender + EIP712.encodeUInt(amount)
        let deposit = Data([0xf4, 0x53, 0x46, 0xdc]) + token + EIP712.encodeUInt(amount) + to
        return [ContractCall(target: PolymarketContracts.collateralToken, data: approve.hexString(prefixed: true)),
                ContractCall(target: PolymarketContracts.perpsDeposit, data: deposit.hexString(prefixed: true))]
    }

    private struct Withdrawn: Decodable, Sendable { let status: String; let error: String? }

    /// Moves money back to the account's own trading wallet, and nowhere else.
    public static func withdraw(dollars: Double, owner: String, wallet: String, signer: EthereumSigner,
                                client: HTTPClient = HTTPClient(baseURL: PolymarketHost.perps), now: Date = Date()) async throws {
        guard let amount = PUSD.baseUnits(dollars), amount > 0 else { throw PerpProblem.tooSmall }
        let salt = UInt64(UInt32.random(in: 1...UInt32.max)), timestamp = UInt64(now.timeIntervalSince1970)
        let signature = try await signer.signTypedData(
            PerpsTypedData.withdraw(account: owner, amount: amount, to: wallet, salt: salt, timestamp: timestamp)
        )
        let body: [String: Any] = [
            "op": ["type": "withdraw", "args": ["account": owner, "token": PolymarketContracts.collateralToken,
                                                "amount": String(amount), "to": wallet]] as [String: Any],
            "sig": signature, "salt": salt, "ts": timestamp
        ]
        let reply: Withdrawn = try await once(client, HTTPRequest(method: .post, path: "/v1/account/withdraw", body: try json(body),
                                                                  headers: ["Content-Type": "application/json"]))
        if let error = reply.error { throw PerpProblem(code: error) }
    }

    // MARK: Sending

    struct Ack: Decodable, Sendable {
        let status: String
        let error: String?
    }

    /// Refusals about Pulse's fee, not about the order.
    private static let feeRefusals: Set = ["builder_approval_required", "builder_not_enabled", "builder_codes_disabled",
                                           "invalid_builder_fee", "builder_to_self"]

    /// Sends orders with Pulse's fee, if this account has signed for one. If
    /// Polymarket refuses because of the fee, the order goes in without it:
    /// nobody is held in a position over Pulse's cut.
    private func place(_ orders: [PerpOrder], group: String?) async throws -> [Ack] {
        guard let fee = try await credentials().pulseFee else { return try await submit(orders, group: group) }
        let marked = orders.map { order in
            var order = order
            order.builder = fee
            return order
        }
        do {
            let acks = try await submit(marked, group: group)
            // Only when every order was turned away, so none goes in twice.
            guard !acks.isEmpty, acks.allSatisfy({ $0.error != nil }),
                  acks.contains(where: { Self.feeRefusals.contains($0.error ?? "") }) else { return acks }
        } catch PerpProblem.refused(let code) where Self.feeRefusals.contains(code) {}
        return try await submit(orders, group: group)
    }

    private func submit(_ orders: [PerpOrder], group: String?) async throws -> [Ack] {
        var signed: [PackedValue] = [.string("createOrders"), .array(orders.map(\.signed))]
        var body: [String: Any] = ["type": "createOrders", "args": orders.map(\.body)]
        if let group {
            signed.append(.string(group))
            body["grp"] = group
        }
        return try await command(.post, "/v1/trade/orders", signed: signed, body: body)
    }

    private func command<T: Decodable & Sendable>(_ method: HTTPRequest.Method, _ path: String,
                                                  signed: [PackedValue], body: [String: Any]) async throws -> T {
        let credentials = try await credentials()
        let signer = try PrivateKeySigner(privateKeyHex: credentials.privateKeyHex)
        let salt = UInt64(UInt32.random(in: 1...UInt32.max)), timestamp = Self.milliseconds(now())
        let signature = try await signer.signTypedData(PerpsTypedData.operation(.array(signed), salt: salt, timestamp: timestamp))
        let request = HTTPRequest(
            method: method, path: path,
            body: try Self.json(["op": body, "sig": signature, "salt": salt, "ts": timestamp]),
            headers: ["Content-Type": "application/json"]
        )
        return try await Self.once(client, request)
    }

    private struct Refusal: Decodable { let error: String }

    /// Sends one request that changes something. `HTTPRequest` never retries
    /// these paths; here a lost or garbled answer becomes `unknownOutcome`
    /// rather than a failure, because the change may have been made.
    private static func once<T: Decodable & Sendable>(_ client: HTTPClient, _ request: HTTPRequest) async throws -> T {
        do {
            return try await client.send(request)
        } catch let APIError.http(status, body) {
            if status == 403 || status == 451 { throw PerpProblem.restricted }
            guard (400..<500).contains(status) else { throw PerpProblem.unknownOutcome }
            let code = body.flatMap { try? JSONDecoder().decode(Refusal.self, from: Data($0.utf8)) }?.error
            throw PerpProblem(code: code ?? "http_\(status)")
        } catch let error as APIError {
            switch error {
            case .unauthorized: throw PerpProblem.signInAgain
            // Never left the phone, or was turned away at the door.
            case .offline, .invalidURL, .rateLimited: throw error
            default: throw PerpProblem.unknownOutcome
            }
        }
    }

    // MARK: Helpers

    static func worstPrice(_ price: Double, buying: Bool, allowance: Double, decimals: Int) -> String {
        let limit = price * (buying ? 1 + allowance : 1 - allowance)
        let scale = pow(10, Double(decimals))
        // Rounded towards the better price, so it never allows more than agreed.
        let rounded = buying ? (limit * scale + 1e-9).rounded(.down) : (limit * scale - 1e-9).rounded(.up)
        return PerpDecimal.text(rounded / scale, decimals: decimals)
    }

    static func clientId() -> String {
        (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }

    static func milliseconds(_ date: Date) -> UInt64 { UInt64(date.timeIntervalSince1970 * 1000) }

    static func json(_ body: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
    }
}

// MARK: - Pulse's fee

extension PerpsTradingService {
    private struct Builder: Decodable, Sendable {
        let registered: Bool
        let enabled: Bool
        let admission_enabled: Bool
        let max_fee_rate: String
    }

    private struct Approval: Decodable, Sendable {
        let builder: String
        let max_fee_rate: String
        let approval_version: Int
    }

    private struct Approvals: Decodable, Sendable { let data: [Approval] }

    /// Pulse's fee as set at Polymarket now. `nil` when there's none to
    /// charge: it's switched off, or this is Pulse's own account.
    public static func pulseFee(for owner: String, builder: String = PulseConfiguration.pulsePerpsBuilder,
                                client: HTTPClient = HTTPClient(baseURL: PolymarketHost.perps)) async throws -> PerpBuilderFee? {
        guard owner.lowercased() != builder.lowercased() else { return nil }
        let status: Builder = try await client.get("/v1/info/builder", query: ["address": builder])
        let fee = PerpBuilderFee(address: builder, feeRate: status.max_fee_rate)
        guard status.registered, status.enabled, status.admission_enabled,
              fee.rate > 0, fee.rate <= PerpBuilderFee.highest else { return nil }
        return fee
    }

    /// Has the account's owner sign for the fee, once. An account that has
    /// already agreed to this much isn't asked again.
    public static func approve(_ fee: PerpBuilderFee, credentials: PerpCredentials, signer: EthereumSigner,
                               client: HTTPClient = HTTPClient(baseURL: PolymarketHost.perps), now: Date = Date()) async throws {
        let before = try await approval(of: fee, credentials, client)
        if let before, (Double(before.max_fee_rate) ?? 0) >= fee.rate { return }
        let version = (before?.approval_version ?? 0) + 1
        let salt = UInt64(UInt32.random(in: 1...UInt32.max)), timestamp = milliseconds(now)
        let signature = try await signer.signTypedData(PerpsTypedData.operation(
            .array([.string("approveBuilder"), .array([.string(fee.address), .string(fee.feeRate), .uint(UInt64(version))])]),
            salt: salt, timestamp: timestamp))
        let args: [String: Any] = ["builder": fee.address, "max_fee_rate": fee.feeRate, "approval_version": version]
        let body: [String: Any] = ["op": ["type": "approveBuilder", "args": args] as [String: Any],
                                   "sig": signature, "salt": salt, "ts": timestamp]
        do {
            let _: Approval = try await client.send(HTTPRequest(method: .post, path: "/v1/account/builder-approvals", body: try json(body),
                                                                headers: ["Content-Type": "application/json"]))
        } catch {
            // The answer may be all that was lost.
            guard let after = try? await approval(of: fee, credentials, client),
                  (Double(after.max_fee_rate) ?? 0) >= fee.rate else { throw error }
        }
    }

    private static func approval(of fee: PerpBuilderFee, _ credentials: PerpCredentials, _ client: HTTPClient) async throws -> Approval? {
        let saved: Approvals = try await client.send(HTTPRequest(path: "/v1/account/builder-approvals", query: ["builder": fee.address],
                                                                 headers: credentials.headers))
        return saved.data.filter { $0.builder.lowercased() == fee.address.lowercased() }.max { $0.approval_version < $1.approval_version }
    }
}

// MARK: - Ending a session

extension PerpsTradingService {
    /// Switches a trading key off at Polymarket. Positions and their stops
    /// stay as they are.
    public static func revoke(_ credentials: PerpCredentials, signer: EthereumSigner,
                       client: HTTPClient = HTTPClient(baseURL: PolymarketHost.perps), now: Date = Date()) async throws {
        let salt = UInt64(UInt32.random(in: 1...UInt32.max)), timestamp = milliseconds(now)
        let signature = try await signer.signTypedData(PerpsTypedData.operation(
            .array([.string("deleteProxy"), .array([.string(credentials.address)])]), salt: salt, timestamp: timestamp))
        let body: [String: Any] = [
            "op": ["type": "deleteProxy", "args": ["proxy": credentials.address]] as [String: Any],
            "sig": signature, "salt": salt, "ts": timestamp
        ]
        let _: Ack = try await client.send(HTTPRequest(method: .delete, path: "/v1/account/proxy", body: try json(body),
                                                       headers: ["Content-Type": "application/json"]))
    }
}
#endif
