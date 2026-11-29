import Foundation

/// Who an order is placed for, and who signs it.
///
/// From https://docs.polymarket.com/trading/place-orders:
///
/// | Wallet  | type | `maker`        | order `signer`  |
/// |---------|------|----------------|-----------------|
/// | Deposit | 3    | Deposit Wallet | Deposit Wallet  |
/// | Proxy   | 1    | Proxy Wallet   | account signer  |
/// | Safe    | 2    | Safe Wallet    | account signer  |
/// | EOA     | 0    | EOA            | EOA             |
///
/// The account signer is always the key that actually produces signatures
/// and authenticates with the CLOB (`POLY_ADDRESS`); `wallet` holds the funds.
public struct TradingAccount: Sendable, Hashable, Codable {
    /// How `signer` relates to the wallet.
    public enum SignerKind: String, Sendable, Hashable, Codable {
        /// The wallet's owner key.
        case owner
        /// A trade-only session key the owner authorized (Deposit Wallets only).
        case sessionKey
    }

    /// The key that signs (a Privy embedded wallet, a wallet app's EOA, or a
    /// session key).
    public let signer: String
    /// The account wallet holding funds and positions.
    public let wallet: String
    public let type: SignatureType
    public let signerKind: SignerKind

    public init(signer: String, wallet: String, type: SignatureType, signerKind: SignerKind = .owner) {
        self.signer = signer
        self.wallet = wallet
        self.type = type
        self.signerKind = signerKind
    }

    /// A plain EOA trading for itself.
    public static func eoa(_ address: String) -> TradingAccount {
        TradingAccount(signer: address, wallet: address, type: .eoa)
    }

    public var maker: String { wallet }

    /// The address that goes in the order's `signer` field.
    public var orderSigner: String {
        switch type {
        case .depositWallet, .eoa: wallet
        case .polyProxy, .polyGnosisSafe: signer
        }
    }

    /// Signs an order for this account.
    ///
    /// Deposit Wallets validate through ERC-7739, so the owner signs the
    /// order nested in a `TypedDataSign` and the result is wrapped; every
    /// other wallet type signs the exchange `Order` directly.
    public func sign(
        _ order: PolymarketOrder,
        exchange: ExchangeDomain,
        with signer: EthereumSigner
    ) async throws -> String {
        switch type {
        case .depositWallet:
            let inner = try await signer.signTypedData(
                TypedData.depositWalletOrder(order, exchange: exchange)
            )
            let wrapped = try DepositWalletSignature.wrap(
                innerSignature: inner, order: order, exchange: exchange
            )
            // A session key's signature also names the session signer, so
            // the wallet checks it against its authorized signers.
            return signerKind == .sessionKey
                ? try SessionKeys.wrap(signature: wrapped, sessionSigner: self.signer)
                : wrapped
        case .eoa, .polyProxy, .polyGnosisSafe:
            return try await signer.signTypedData(TypedData.order(order, exchange: exchange))
        }
    }
}
