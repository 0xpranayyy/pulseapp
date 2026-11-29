import XCTest
import Crypto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import PulseCore

/// The guarantees Pulse makes about keys, as tests.
final class KeySafetyTests: XCTestCase {

    // MARK: Envelope

    func testEnvelopeRoundTrip() throws {
        let recipient = P256.KeyAgreement.PrivateKey()
        let secret = Data(("0x" + String(repeating: "ab", count: 32)).utf8)
        let envelope = try KeyEnvelope.seal(secret, to: recipient.publicKey)
        XCTAssertNil(envelope.sealed.range(of: secret), "plaintext must not appear in the envelope")
        let opened = try envelope.open { try recipient.sharedSecretFromKeyAgreement(with: $0) }
        XCTAssertEqual(opened, secret)
    }

    func testEnvelopeRejectsWrongKeyAndTampering() throws {
        let recipient = P256.KeyAgreement.PrivateKey()
        let envelope = try KeyEnvelope.seal(Data("secret".utf8), to: recipient.publicKey)

        let stranger = P256.KeyAgreement.PrivateKey()
        XCTAssertThrowsError(try envelope.open { try stranger.sharedSecretFromKeyAgreement(with: $0) })

        var bytes = envelope.sealed
        bytes[bytes.count - 1] ^= 0x01
        let tampered = KeyEnvelope(version: envelope.version, ephemeralPublicKey: envelope.ephemeralPublicKey, sealed: bytes)
        XCTAssertThrowsError(try tampered.open { try recipient.sharedSecretFromKeyAgreement(with: $0) })
    }

    func testSealedStoreKeepsNoPlaintext() throws {
        let store = InMemorySecretStore()
        let sealer = SoftwareSecretSealer()
        let key = StoredSessionKey(privateKeyHex: "0x" + String(repeating: "cd", count: 32),
                                   address: "0x1", wallet: "0x2", validUntil: 1)
        try store.setSealed(key, for: "k", sealer: sealer)
        let raw = try XCTUnwrap(store.get("k"))
        XCTAssertNil(String(data: raw, encoding: .utf8)?.range(of: String(repeating: "cd", count: 32)))
        XCTAssertEqual(try store.getSealed(StoredSessionKey.self, for: "k", sealer: sealer), key)
    }

    // MARK: Nothing secret on the wire

    /// Authorizing a session key sends the session key's *address* and the
    /// owner's *signature* — never the session key's private key, and never
    /// the owner's.
    func testSessionAuthorizationNeverSendsPrivateKeys() async throws {
        let owner = try PrivateKeySigner(privateKeyHex: "0x" + String(repeating: "0", count: 63) + "1")
        let ownerAddress = try await owner.address
        let wallet = try XCTUnwrap(WalletDerivation.depositWallet(signer: ownerAddress))
        let (session, _) = try await StoredSessionKey.generate(wallet: wallet)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CapturingProtocol.self]
        CapturingProtocol.reset()
        let client = RelayerClient(
            baseURL: URL(string: "https://relay.test")!,
            session: URLSession(configuration: configuration),
            token: { nil }
        )

        try await client.authorizeSessionSigner(
            owner: TradingAccount(signer: ownerAddress, wallet: wallet, type: .depositWallet),
            ownerSigner: owner,
            sessionSigner: session.address,
            validUntil: session.validUntil
        )

        let sent = CapturingProtocol.captured.joined(separator: "\n").lowercased()
        XCTAssertTrue(sent.contains(session.address.lowercased().dropFirst(2)), "the session address is sent")
        XCTAssertFalse(sent.contains(session.privateKeyHex.lowercased().dropFirst(2)), "the session private key is never sent")
        XCTAssertFalse(sent.contains(String(repeating: "0", count: 63) + "1"), "the owner private key is never sent")
    }
}

/// Answers the relayer calls a session authorization makes and records
/// every URL and body sent.
private final class CapturingProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var captured: [String] = []
    private static let lock = NSLock()

    static func reset() { lock.lock(); captured = []; lock.unlock() }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                body.append(buffer, count: read)
            }
            stream.close()
        }
        let path = request.url?.path ?? ""
        Self.lock.lock()
        Self.captured.append((request.url?.absoluteString ?? "") + " " + (String(data: body, encoding: .utf8) ?? ""))
        Self.lock.unlock()

        let json: String
        if path.hasSuffix("/transactions/params") {
            json = #"{"address":"0x0000000000000000000000000000000000000001","nonce":"3"}"#
        } else if path.hasSuffix("/session-signers/authorizations") {
            json = #"{"status":"SUBMITTED","transactionId":"tx-1","transactionHash":null}"#
        } else {
            json = #"{"state":"STATE_CONFIRMED"}"#
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
