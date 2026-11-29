import XCTest
@testable import PulseCore

/// Vectors computed with `ox` using `@polymarket/client` 0.20.1's session-key
/// code (`abis.ts`, `actions/gasless.ts`, `wallet.ts` `createSessionSignerSignature`).
final class SessionKeyTests: XCTestCase {

    private let wallet = "0x6f908b3b67b9f9c40413775fff48b286aef9a081"
    private let session = "0x2B5AD5c4795c026514f8317c7a215E218DcCD6cF"

    func testAuthorizeAndRevokeCalldata() {
        XCTAssertEqual(
            ContractCall.authorizeSessionSigner(wallet: wallet, sessionSigner: session, validUntil: 1_800_000_000)?.data,
            "0x24017fae0000000000000000000000002b5ad5c4795c026514f8317c7a215e218dccd6cf000000000000000000000000000000000000000000000000000000006b49d200"
        )
        XCTAssertEqual(
            ContractCall.revokeSessionSigner(wallet: wallet, sessionSigner: session)?.data,
            "0xe63f952f0000000000000000000000002b5ad5c4795c026514f8317c7a215e218dccd6cf"
        )
        // Called on the wallet itself.
        XCTAssertEqual(ContractCall.authorizeSessionSigner(wallet: wallet, sessionSigner: session, validUntil: 1)?.target, wallet)
    }

    func testAuthorizationBatchDigest() throws {
        let call = try XCTUnwrap(ContractCall.authorizeSessionSigner(wallet: wallet, sessionSigner: session, validUntil: 1_800_000_000))
        let batch = TypedData.depositWalletBatch(wallet: wallet, nonce: "3", deadline: "1760000600", calls: [call])
        XCTAssertEqual(try batch.signingDigest().hexString(prefixed: true),
                       "0xf5cb0537a19e7ad70731000bebf239cde4a05a4ff9513b3b608964c05cdaf8c0")
    }

    func testSessionSignatureWrap() throws {
        let inner = "0x" + String(repeating: "22", count: 64) + "1c" + String(repeating: "ab", count: 10)
        let wrapped = try SessionKeys.wrap(signature: inner, sessionSigner: session)
        XCTAssertEqual(wrapped.lowercased(), "0x0000000000000000000000002B5AD5c4795c026514f8317c7a215E218DcCD6cF00000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000060000000000000000000000000000000000000000000000000000000000000004b222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222222221cabababababababababab0000000000000000000000000000000000000000006492649264926492649264926492649264926492649264926492649264926492".lowercased())
    }

    /// A session-key account signs the Deposit Wallet order, wraps it for
    /// ERC-7739, then for the session signer; the inner signature still
    /// recovers to the session key.
    func testSessionKeyAccountSigning() async throws {
        let (stored, key) = try await StoredSessionKey.generate(wallet: wallet)
        XCTAssertEqual(stored.wallet, wallet)
        XCTAssertFalse(stored.needsRenewal())
        XCTAssertTrue(stored.needsRenewal(now: Date(timeIntervalSince1970: Double(stored.validUntil) - 3600)))

        let account = TradingAccount(signer: stored.address, wallet: wallet, type: .depositWallet, signerKind: .sessionKey)
        XCTAssertEqual(account.orderSigner, wallet)

        let order = PolymarketOrder(
            salt: 1, maker: wallet, signer: wallet, tokenId: "1", makerAmount: "1000000",
            takerAmount: "2000000", side: .buy, signatureType: .depositWallet, timestamp: "1760000000000"
        )
        let signature = try await account.sign(order, exchange: .ctf, with: key)
        let bytes = try XCTUnwrap(Data(hexString: signature))
        // Ends with the session magic, starts with the session signer id.
        XCTAssertEqual(bytes.suffix(32).hexString(prefixed: false), String(repeating: "6492", count: 16))
        XCTAssertEqual(bytes.prefix(32).suffix(20).hexString(prefixed: true).lowercased(), stored.address.lowercased())

        // The embedded owner signature recovers to the session key.
        let innerSignature = bytes.dropFirst(128).prefix(65).hexString(prefixed: true)
        let digest = try TypedData.depositWalletOrder(order, exchange: .ctf).signingDigest()
        XCTAssertEqual(try EthereumRecovery.address(signature: innerSignature, digest: digest).lowercased(),
                       stored.address.lowercased())
    }

    func testPublicProfileDisplayName() throws {
        let json = #"{"proxyWallet":"0x1","name":"0xCA15-1773874366841","pseudonym":"Stained-Boundary","displayUsernamePublic":true}"#
        let profile = try JSONDecoder().decode(PublicProfile.self, from: Data(json.utf8))
        XCTAssertEqual(profile.displayName, "Stained-Boundary")
        let named = try JSONDecoder().decode(PublicProfile.self, from: Data(#"{"name":"pranay","pseudonym":"X"}"#.utf8))
        XCTAssertEqual(named.displayName, "pranay")
    }
}
