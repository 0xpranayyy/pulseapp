import Foundation
import CryptoKit
import os
import PulseCore
#if canImport(Security)
import Security
#endif

/// Seals stored keys to this iPhone's Secure Enclave (`KeyEnvelope`).
///
/// The Enclave holds a P-256 key-agreement key that never leaves it; the
/// Keychain keeps only an opaque handle that works on this device alone.
/// Every stored session key and imported key is encrypted to that Enclave
/// key, so copying the Keychain — from a backup, a forensic image or a
/// jailbreak dump — yields ciphertext.
struct EnclaveSecretSealer: SecretSealer {
    private static let handleKey = "pulse.enclave.keyAgreement"
    private static let log = Logger(subsystem: "com.pulse.polymarket", category: "security")

    let isHardwareBacked = true
    private let store: any SecretStore

    /// The Enclave sealer, or the Keychain's own protection alone on
    /// devices without an Enclave (the Simulator).
    static func make(store: any SecretStore) -> any SecretSealer {
        guard SecureEnclave.isAvailable else {
            log.error("No Secure Enclave: stored keys rely on Keychain protection only.")
            return PlainSecretSealer()
        }
        let sealer = EnclaveSecretSealer(store: store)
        do {
            _ = try sealer.enclaveKey()
            return sealer
        } catch {
            log.error("Secure Enclave key unavailable: \(String(describing: type(of: error)), privacy: .public): \(String(describing: error), privacy: .private)")
            return PlainSecretSealer()
        }
    }

    private func enclaveKey() throws -> SecureEnclave.P256.KeyAgreement.PrivateKey {
        if let handle = try store.get(Self.handleKey) {
            return try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: handle)
        }
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .privateKeyUsage, &error
        ) else {
            throw error?.takeRetainedValue() ?? SecretStoreError.unavailable
        }
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
        try store.set(key.dataRepresentation, for: Self.handleKey)
        return key
    }

    func seal(_ secret: Data) throws -> Data {
        try JSONEncoder().encode(KeyEnvelope.seal(secret, to: try enclaveKey().publicKey))
    }

    func open(_ stored: Data) throws -> Data {
        let envelope = try JSONDecoder().decode(KeyEnvelope.self, from: stored)
        let key = try enclaveKey()
        return try envelope.open { try key.sharedSecretFromKeyAgreement(with: $0) }
    }
}
