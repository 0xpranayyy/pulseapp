#if PERPS
import Foundation

/// The key Pulse trades perps with: made on the phone, approved once by the
/// account's owner, and good for a week. It can place and close orders. It
/// can't take money out: a withdrawal needs the owner's own signature.
public struct PerpCredentials: Codable, Sendable, Hashable {
    public let privateKeyHex: String
    public let address: String
    public let secret: String
    /// The account's own signer, which Polymarket files the perps account under.
    public let owner: String
    public let expires: Date
    /// The Pulse fee this account has signed for. Orders carry exactly this
    /// and never more. `nil` is no fee.
    public var pulseFee: PerpBuilderFee?

    public init(privateKeyHex: String, address: String, secret: String, owner: String, expires: Date,
                pulseFee: PerpBuilderFee? = nil) {
        self.privateKeyHex = privateKeyHex; self.address = address; self.secret = secret
        self.owner = owner; self.expires = expires; self.pulseFee = pulseFee
    }

    /// The official client's lifetime.
    static let lifetime: TimeInterval = 7 * 86_400

    /// Renewed a day early, so it never runs out with a position open.
    public func needsRenewal(now: Date = Date()) -> Bool { expires.timeIntervalSince(now) < 86_400 }

    var headers: [String: String] { ["polymarket-proxy": address, "polymarket-secret": secret] }
}

/// What Pulse adds to a perps order, and who receives it. The rate stays as
/// text because the same characters are signed, sent and compared.
public struct PerpBuilderFee: Codable, Sendable, Hashable {
    public let address: String
    /// A share of the position's size: "0.001" is 0.1%.
    public let feeRate: String

    public init(address: String, feeRate: String) { self.address = address; self.feeRate = feeRate }

    public var rate: Double { Double(feeRate) ?? 0 }
    /// Polymarket's own ceiling. Anything above it isn't ours.
    static let highest = 0.001

    var signed: PackedValue { .array([.string(address), .string(feeRate)]) }
    var body: [String: Any] { ["address": address, "fee_rate": feeRate] }
}

/// A trading command as Polymarket signs it: a short array, packed as
/// MessagePack, hashed, then signed as EIP-712 `Op`.
///
/// Port of https://docs.polymarket.com/perps/trading and
/// `@polymarket/client` 0.24.0, checked against vectors made with viem and
/// @msgpack/msgpack in `PerpsTradingTests`.
enum PackedValue: Sendable, Hashable {
    case string(String)
    case uint(UInt64)
    case bool(Bool)
    case array([PackedValue])

    func pack(into out: inout Data) {
        switch self {
        case .bool(let value):
            out.append(value ? 0xc3 : 0xc2)
        case .uint(let value):
            switch value {
            case 0..<0x80: out.append(UInt8(value))
            case 0..<0x100: out.append(0xcc); out.append(UInt8(value))
            case 0..<0x1_0000: out.append(0xcd); Self.big(value, 2, &out)
            case 0..<0x1_0000_0000: out.append(0xce); Self.big(value, 4, &out)
            default: out.append(0xcf); Self.big(value, 8, &out)
            }
        case .string(let value):
            let bytes = Data(value.utf8)
            switch bytes.count {
            case 0..<32: out.append(0xa0 | UInt8(bytes.count))
            case 32..<256: out.append(0xd9); out.append(UInt8(bytes.count))
            default: out.append(0xda); Self.big(UInt64(bytes.count), 2, &out)
            }
            out.append(bytes)
        case .array(let items):
            if items.count < 16 {
                out.append(0x90 | UInt8(items.count))
            } else {
                out.append(0xdc); Self.big(UInt64(items.count), 2, &out)
            }
            for item in items { item.pack(into: &out) }
        }
    }

    private static func big(_ value: UInt64, _ bytes: Int, _ out: inout Data) {
        for shift in stride(from: (bytes - 1) * 8, through: 0, by: -8) { out.append(UInt8(value >> UInt64(shift) & 0xff)) }
    }

    var packed: Data {
        var out = Data()
        pack(into: &out)
        return out
    }
}

enum PerpsTypedData {
    static func domain(contract: String? = nil) -> EIP712.Domain {
        EIP712.Domain(name: "Polymarket", version: "1", chainId: 137, verifyingContract: contract)
    }

    static func operation(_ command: PackedValue, salt: UInt64, timestamp: UInt64) -> TypedData {
        TypedData(
            domain: domain(),
            types: ["Op": [.init("data", "bytes32"), .init("salt", "uint64"), .init("ts", "uint64")]],
            primaryType: "Op",
            message: ["data": .string(Keccak256.hash(command.packed).hexString(prefixed: true)),
                      "salt": .uint(salt), "ts": .uint(timestamp)]
        )
    }

    static func createProxy(address: String, expires: UInt64, salt: UInt64, timestamp: UInt64) -> TypedData {
        TypedData(
            domain: domain(),
            types: ["CreateProxy": [.init("addr", "address"), .init("exp", "uint64"),
                                    .init("salt", "uint64"), .init("ts", "uint64")]],
            primaryType: "CreateProxy",
            message: ["addr": .string(address), "exp": .uint(expires), "salt": .uint(salt), "ts": .uint(timestamp)]
        )
    }

    /// `timestamp` is in seconds here, unlike everywhere else: a contract
    /// checks it against the block's time.
    static func withdraw(account: String, amount: UInt64, to: String, salt: UInt64, timestamp: UInt64) -> TypedData {
        TypedData(
            domain: domain(contract: PolymarketContracts.perpsDeposit),
            types: ["Withdraw": [.init("account", "address"), .init("token", "address"), .init("amount", "uint256"),
                                 .init("fee", "uint256"), .init("to", "address"),
                                 .init("salt", "uint64"), .init("ts", "uint64")]],
            primaryType: "Withdraw",
            message: ["account": .string(account), "token": .string(PolymarketContracts.collateralToken),
                      "amount": .uint(amount), "fee": .uint(0), "to": .string(to),
                      "salt": .uint(salt), "ts": .uint(timestamp)]
        )
    }
}

// MARK: - Orders

/// One order inside a command, in both its forms: the array that is signed
/// and the object that is sent. They must describe the same thing.
struct PerpOrder: Sendable, Hashable {
    enum Trigger: Sendable, Hashable {
        case stop(String)
        case take(String)

        var price: String { switch self { case .stop(let p), .take(let p): p } }
        var kind: String { switch self { case .stop: "sl"; case .take: "tp" } }
    }

    let instrument: Int
    let buys: Bool
    var price: String?
    let quantity: String
    var timeInForce: String?
    var reducesOnly = false
    var clientId: String?
    var trigger: Trigger?
    var builder: PerpBuilderFee?

    /// `[iid, buy, p, qty, tif, po, ro, c, tr, gtd, builder]` with what's absent left out.
    var signed: PackedValue {
        var items: [PackedValue] = [.uint(UInt64(instrument)), .bool(buys)]
        if let price { items.append(.string(price)) }
        items.append(.string(quantity))
        if let timeInForce { items.append(.string(timeInForce)) }
        items.append(.bool(false))
        if reducesOnly { items.append(.bool(true)) }
        if let clientId { items.append(.string(clientId)) }
        if let trigger { items.append(.array([.bool(true), .string(trigger.price), .string(trigger.kind)])) }
        if let builder { items.append(builder.signed) }
        return .array(items)
    }

    var body: [String: Any] {
        var body: [String: Any] = ["iid": instrument, "buy": buys, "qty": quantity, "po": false]
        if let price { body["p"] = price }
        if let timeInForce { body["tif"] = timeInForce }
        if reducesOnly { body["ro"] = true }
        if let clientId { body["c"] = clientId }
        if let trigger { body["tr"] = ["market": true, "trp": trigger.price, "tpsl": trigger.kind] as [String: Any] }
        if let builder { body["builder"] = builder.body }
        return body
    }
}

enum PerpDecimal {
    /// "65000", "0.01": no exponent, no trailing zeros, never more places
    /// than the market allows.
    static func text(_ value: Double, decimals: Int) -> String {
        var text = String(format: "%.\(max(0, decimals))f", locale: Locale(identifier: "en_US_POSIX"), value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text == "-0" ? "0" : text
    }
}
#endif
