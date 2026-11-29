import Foundation
import Crypto

/// A secret encrypted to a P-256 key: the way every key Pulse stores is
/// locked to this device's Secure Enclave.
///
/// The Enclave cannot hold Ethereum (secp256k1) keys, so it holds a P-256
/// *key-agreement* key instead, and each stored secret is encrypted to it:
/// an ephemeral P-256 key agrees a secret with the Enclave key, HKDF-SHA256
/// derives an AES-256-GCM key from it, and the secret is sealed with that.
/// Opening needs the Enclave to perform the agreement, which it does only on
/// this device — so a copy of the Keychain alone (from a backup, an image of
/// the phone, or a jailbreak dump) yields ciphertext.
///
/// The agreement is passed in as a closure so this file stays platform-free
/// and testable with a software key; the app supplies the Enclave.
public struct KeyEnvelope: Codable, Sendable, Hashable {
    public static let currentVersion = 1
    private static let info = Data("pulse.key-envelope.v1".utf8)

    public let version: Int
    /// The ephemeral public key, X9.63 encoded.
    public let ephemeralPublicKey: Data
    /// AES-GCM combined representation: nonce ‖ ciphertext ‖ tag.
    public let sealed: Data

    public enum EnvelopeError: Error, Sendable, Equatable {
        case unsupportedVersion(Int)
        case malformed
    }

    /// Encrypts `secret` so only the holder of `recipient`'s private key can
    /// open it.
    public static func seal(_ secret: Data, to recipient: P256.KeyAgreement.PublicKey) throws -> KeyEnvelope {
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: recipient)
        let ephemeralBytes = ephemeral.publicKey.x963Representation
        let key = symmetricKey(from: shared, ephemeral: ephemeralBytes)
        let box = try AES.GCM.seal(secret, using: key, authenticating: ephemeralBytes)
        guard let combined = box.combined else { throw EnvelopeError.malformed }
        return KeyEnvelope(version: currentVersion, ephemeralPublicKey: ephemeralBytes, sealed: combined)
    }

    /// Decrypts, asking `agree` to perform the key agreement with the
    /// ephemeral public key (the Enclave, on device).
    public func open(agree: (P256.KeyAgreement.PublicKey) throws -> SharedSecret) throws -> Data {
        guard version == Self.currentVersion else { throw EnvelopeError.unsupportedVersion(version) }
        let ephemeral = try P256.KeyAgreement.PublicKey(x963Representation: ephemeralPublicKey)
        let key = Self.symmetricKey(from: try agree(ephemeral), ephemeral: ephemeralPublicKey)
        return try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key, authenticating: ephemeralPublicKey)
    }

    private static func symmetricKey(from shared: SharedSecret, ephemeral: Data) -> SymmetricKey {
        shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: ephemeral, sharedInfo: info, outputByteCount: 32)
    }
}

/// Seals and opens stored secrets. The app's implementation uses the Secure
/// Enclave; `PlainSecretSealer` exists only for devices without one (the
/// Simulator) and for tests.
public protocol SecretSealer: Sendable {
    func seal(_ secret: Data) throws -> Data
    func open(_ stored: Data) throws -> Data
    /// False when secrets are stored without Enclave encryption.
    var isHardwareBacked: Bool { get }
}

/// Envelope sealing with a software P-256 key. Used by tests; never on a
/// device that has a Secure Enclave.
public struct SoftwareSecretSealer: SecretSealer {
    /// Raw key bytes: `Data` is Sendable on every platform, the key type is not.
    private let keyBytes: Data
    private var key: P256.KeyAgreement.PrivateKey {
        // Constructed from bytes this type produced, so it cannot fail.
        try! P256.KeyAgreement.PrivateKey(rawRepresentation: keyBytes)
    }

    public init(key: P256.KeyAgreement.PrivateKey = .init()) { self.keyBytes = key.rawRepresentation }

    public var isHardwareBacked: Bool { false }

    public func seal(_ secret: Data) throws -> Data {
        try JSONEncoder().encode(KeyEnvelope.seal(secret, to: key.publicKey))
    }

    public func open(_ stored: Data) throws -> Data {
        let envelope = try JSONDecoder().decode(KeyEnvelope.self, from: stored)
        return try envelope.open { try key.sharedSecretFromKeyAgreement(with: $0) }
    }
}

/// No encryption beyond the Keychain's own. Only for devices without a
/// Secure Enclave.
public struct PlainSecretSealer: SecretSealer {
    public init() {}
    public var isHardwareBacked: Bool { false }
    public func seal(_ secret: Data) throws -> Data { secret }
    public func open(_ stored: Data) throws -> Data { stored }
}

public extension SecretStore {
    /// Stores a Codable value sealed by `sealer`.
    func setSealed<T: Encodable>(_ value: T, for key: String, sealer: SecretSealer) throws {
        try set(try sealer.seal(try JSONEncoder().encode(value)), for: key)
    }

    /// Reads a value stored with `setSealed`.
    func getSealed<T: Decodable>(_ type: T.Type, for key: String, sealer: SecretSealer) throws -> T? {
        guard let data = try get(key) else { return nil }
        return try JSONDecoder().decode(T.self, from: try sealer.open(data))
    }
}
