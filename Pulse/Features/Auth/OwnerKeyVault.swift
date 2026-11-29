import Foundation
import LocalAuthentication
import PulseCore
#if canImport(Security)
import Security
#endif

/// Holds an imported Polymarket key for **legacy** accounts only (Proxy and
/// Safe wallets), which Polymarket does not yet support session keys for.
///
/// The key stays in this device's Keychain: it is
/// excluded from backups (`…ThisDeviceOnly`), is unreadable without a
/// passcode set, and every read requires Face ID or Touch ID for the current
/// enrolment (`.biometryCurrentSet`: enrolling a new face invalidates it).
///
/// Two locks: the key is first sealed to the Secure Enclave
/// (`EnclaveSecretSealer`), then stored in a Keychain item that needs Face ID.
///
/// Deposit Wallet accounts never come here: their pasted key is used once
/// to authorize a trade-only session key and is not stored.
enum OwnerKeyVault {
    private static let service = "com.pulse.polymarket.ownerkey"
    private static let account = "imported-owner-key"

    enum VaultError: Error {
        case unavailable
        /// Face ID enrolment changed, which locks the item away for good.
        case invalidated
        case cancelled
        case status(OSStatus)
    }

    static func store(privateKeyHex: String, sealer: any SecretSealer) throws {
        guard let plain = privateKeyHex.data(using: .utf8) else { throw VaultError.unavailable }
        let data = try sealer.seal(plain)
        guard let access = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil
              ) else { throw VaultError.unavailable }
        delete()
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessControl as String: access,
            kSecValueData as String: data
        ]
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw VaultError.status(status) }
    }

    /// Reads the key, prompting for Face ID. Blocks while the prompt is up,
    /// so it must not run on the main thread.
    static func load(reason: String, sealer: any SecretSealer) throws -> String {
        let context = LAContext()
        context.localizedReason = reason
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess: break
        case errSecUserCanceled: throw VaultError.cancelled
        case errSecItemNotFound, errSecAuthFailed: throw VaultError.invalidated
        default: throw VaultError.status(status)
        }
        guard let sealed = item as? Data,
              let key = String(data: try sealer.open(sealed), encoding: .utf8) else {
            throw VaultError.invalidated
        }
        return key
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Signs with the vaulted key, asking for Face ID each time.
struct VaultKeySigner: PulseCore.EthereumSigner {
    let address: String
    let sealer: any SecretSealer

    func signDigest(_ digest: Data) async throws -> String {
        let sealer = self.sealer
        let key: String
        do {
            key = try await Task.detached(priority: .userInitiated) {
                try OwnerKeyVault.load(reason: "Sign your Polymarket order", sealer: sealer)
            }.value
        } catch OwnerKeyVault.VaultError.invalidated {
            throw SignerError.signingFailed(
                "Face ID changed on this iPhone, so your saved key was locked away. Sign out and import your Polymarket key again."
            )
        } catch OwnerKeyVault.VaultError.cancelled {
            throw SignerError.signingFailed("Order cancelled.")
        }
        return try await PrivateKeySigner(privateKeyHex: key).signDigest(digest)
    }
}
