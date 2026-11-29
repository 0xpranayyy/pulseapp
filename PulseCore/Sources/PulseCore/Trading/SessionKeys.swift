import Foundation

/// Session keys: a separate, trade-only signer a Deposit Wallet's owner
/// authorizes once, so orders can then be signed without the owner.
///
/// This is how Pulse trades an existing Polymarket account without a prompt
/// per order. Per https://docs.polymarket.com/trading/session-keys a session
/// key is scoped (Pulse asks for `CLOB` only), expires after about 180 days,
/// cannot withdraw funds, and works only for Deposit Wallets.
///
/// Port of `@polymarket/client` 0.20.1 (`actions/session-keys.ts`,
/// `abis.ts`, `wallet.ts` `createSessionSignerSignature`), checked against
/// vectors from that code in `SessionKeyTests`.
public enum SessionKeys {

    /// The SDK's lifetime: 4,315 hours. The relayer rejects other values.
    public static let lifetime: TimeInterval = 4_315 * 60 * 60

    /// Re-authorize this long before expiry.
    public static let renewalWindow: TimeInterval = 7 * 24 * 60 * 60

    public static let scopes = ["CLOB"]

    private static let magicSuffix = Data(hexString: "0x6492649264926492649264926492649264926492649264926492649264926492") ?? Data()

    /// Wraps a Deposit Wallet signature (already ERC-7739 wrapped) so the
    /// wallet validates it against an authorized session signer:
    /// `abi.encode(bytes32 signerId, bytes32 0, bytes signature) ‖ 0x6492…6492`.
    public static func wrap(signature: String, sessionSigner: String) throws -> String {
        guard let signerId = EIP712.encodeAddress(sessionSigner),
              let inner = Data(hexString: signature) else {
            throw SignerError.signingFailed("malformed session signature")
        }
        var out = signerId
        out += Data(repeating: 0, count: 32)
        out += EIP712.encodeUInt(96)                     // offset of `bytes`
        out += EIP712.encodeUInt(UInt64(inner.count))    // its length
        out += inner
        let padding = (32 - inner.count % 32) % 32
        out += Data(repeating: 0, count: padding)
        out += magicSuffix
        return out.hexString(prefixed: true)
    }
}

public extension ContractCall {
    /// `authorizeSessionSigner(address sessionSigner, uint256 validUntil)`,
    /// called on the Deposit Wallet itself.
    static func authorizeSessionSigner(wallet: String, sessionSigner: String, validUntil: UInt64) -> ContractCall? {
        guard let encodedSigner = EIP712.encodeAddress(sessionSigner) else { return nil }
        let data = Data([0x24, 0x01, 0x7f, 0xae]) + encodedSigner + EIP712.encodeUInt(validUntil)
        return ContractCall(target: wallet, data: data.hexString(prefixed: true))
    }

    /// `revokeSessionSigner(address sessionSigner)`, called on the Deposit Wallet.
    static func revokeSessionSigner(wallet: String, sessionSigner: String) -> ContractCall? {
        guard let encodedSigner = EIP712.encodeAddress(sessionSigner) else { return nil }
        let data = Data([0xe6, 0x3f, 0x95, 0x2f]) + encodedSigner
        return ContractCall(target: wallet, data: data.hexString(prefixed: true))
    }
}

/// A session signer as the CLOB reports it.
public struct SessionSigner: Decodable, Sendable, Hashable {
    public let address: String
    public let scopes: [String]
    public let validUntil: Int

    enum CodingKeys: String, CodingKey {
        case address, scopes
        case validUntil = "valid_until"
    }
}

/// A stored session key: its private key, and what it was authorized for.
public struct StoredSessionKey: Codable, Sendable, Hashable {
    public let privateKeyHex: String
    public let address: String
    public let wallet: String
    public let validUntil: Int

    public init(privateKeyHex: String, address: String, wallet: String, validUntil: Int) {
        self.privateKeyHex = privateKeyHex
        self.address = address
        self.wallet = wallet
        self.validUntil = validUntil
    }

    public func needsRenewal(now: Date = Date()) -> Bool {
        Double(validUntil) - now.timeIntervalSince1970 < SessionKeys.renewalWindow
    }

    /// A fresh random key. Uses the system's secure random generator.
    public static func generate(wallet: String) async throws -> (key: StoredSessionKey, signer: PrivateKeySigner) {
        var bytes = [UInt8](repeating: 0, count: 32)
        var generator = SystemRandomNumberGenerator()
        for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255, using: &generator) }
        let hex = Data(bytes).hexString(prefixed: true)
        let signer = try PrivateKeySigner(privateKeyHex: hex)
        let address = try await signer.address
        let validUntil = Int(Date().timeIntervalSince1970 + SessionKeys.lifetime)
        return (StoredSessionKey(privateKeyHex: hex, address: address, wallet: wallet, validUntil: validUntil), signer)
    }
}
