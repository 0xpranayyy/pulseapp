import Foundation
import Observation
import os
import PulseCore
import PrivySDK

/// Wallet and identity, via Privy.
///
/// The only way into Pulse: email, Apple or Google. Nothing in the app ever
/// sees the wallet's key: Privy holds it and returns signatures, so the
/// worst case for a lost device is a session, not a key.
///
/// The signing path is unchanged. `PulseCore` still builds the EIP-712
/// digest — the Keccak, domain separator and order struct work that is
/// covered by tests — and Privy only performs the final secp256k1 operation
/// over that digest. Swapping the signer did not move any logic that decides
/// what gets signed.
@MainActor
@Observable
final class PrivyAuth {

    enum State: Equatable {
        case starting
        case signedOut
        /// A code has been sent and we are waiting for the user to enter it.
        case awaitingCode(destination: String)
        case working
        case signedIn(address: String)

        var address: String? {
            if case .signedIn(let address) = self { return address }
            return nil
        }
    }

    private(set) var state: State = .starting
    private(set) var lastError: String?

    /// The raw errors behind the friendly messages, for the Xcode console.
    private static let log = Logger(subsystem: "com.pulse.polymarket", category: "auth")

    private let privy: (any Privy)?
    private var wallet: (any EmbeddedEthereumWallet)?

    /// The URL scheme OAuth returns to. Must match a CFBundleURLSchemes entry.
    private let callbackScheme: String

    init(configuration: PulseConfiguration, callbackScheme: String = "pulse") {
        self.callbackScheme = callbackScheme

        guard let appId = configuration.privyAppId,
              let clientId = configuration.privyClientId else {
            // Running without Privy configured is a valid state: browsing
            // needs no account, so the app stays usable and only trading is
            // unavailable.
            self.privy = nil
            self.state = .signedOut
            return
        }

        // `PrivySdk.initialize` per Privy's docs and the 2.19 interface;
        // `Privy` is the protocol the returned instance conforms to.
        self.privy = PrivySdk.initialize(
            config: PrivyConfig(appId: appId, appClientId: clientId)
        )
    }

    var isConfigured: Bool { privy != nil }

    /// The signed-in user's Privy access token, for the Pulse relay server.
    func accessToken() async throws -> String {
        guard let privy, let user = await privy.getUser() else {
            throw SignerError.noKeyAvailable
        }
        return try await user.getAccessToken()
    }

    // MARK: Session

    /// Restores an existing session. Privy persists its own, so a returning
    /// user is signed in before the first screen appears.
    ///
    /// At a cold launch Privy reports `notReady` until it has loaded its
    /// stored session, and `authenticatedUnverified` while it checks that
    /// session with its server. Reading either as "signed out" logged
    /// returning users out at random; wait for a settled answer instead
    /// (up to 8 seconds), and keep an unverified session rather than drop it.
    func restore() async {
        guard let privy else { return }
        let deadline = Date().addingTimeInterval(8)
        while true {
            switch await privy.getAuthState() {
            case .authenticated(let user):
                await adopt(user)
                return
            case .unauthenticated:
                state = .signedOut
                return
            case .notReady, .authenticatedUnverified:
                guard Date() < deadline, !Task.isCancelled else {
                    // Still unsettled: if Privy holds a user, keep them.
                    if let user = await privy.getUser() { await adopt(user) } else { state = .signedOut }
                    return
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    // MARK: Email

    func sendCode(to email: String) async {
        guard let privy else { return }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        state = .working
        lastError = nil
        do {
            try await privy.email.sendCode(to: address)
            state = .awaitingCode(destination: address)
        } catch {
            Self.log.error("\(String(describing: type(of: error)), privacy: .public): \(String(describing: error), privacy: .private)")
            lastError = Self.message(for: error)
            state = .signedOut
        }
    }

    func submit(code: String, for email: String) async {
        guard let privy else { return }
        state = .working
        lastError = nil
        do {
            let user = try await privy.email.loginWithCode(code, sentTo: email)
            await adopt(user)
        } catch {
            Self.log.error("\(String(describing: type(of: error)), privacy: .public): \(String(describing: error), privacy: .private)")
            lastError = Self.message(for: error)
            // Back to the code screen, not all the way out: the user has
            // a code in hand and most likely just mistyped it.
            state = .awaitingCode(destination: email)
        }
    }

    // MARK: OAuth

    func signIn(with provider: OAuthProvider) async {
        guard let privy else { return }
        state = .working
        lastError = nil
        do {
            let user = try await privy.oAuth.login(
                with: provider, appUrlScheme: callbackScheme
            )
            await adopt(user)
        } catch {
            Self.log.error("\(String(describing: type(of: error)), privacy: .public): \(String(describing: error), privacy: .private)")
            let message = Self.message(for: error)
            // A provider that fails for an unrecognised reason is almost
            // always one that isn't switched on yet: say which, and offer
            // the way in that works.
            lastError = message == Self.genericFailure
                ? "Couldn't sign in with \(Self.name(of: provider)). Use email for now."
                : message
            state = .signedOut
        }
    }

    // MARK: Sign out

    func signOut() async {
        guard let privy, let user = await privy.getUser() else {
            state = .signedOut
            return
        }
        await user.logout()
        wallet = nil
        state = .signedOut
    }

    // MARK: Wallet

    /// Adopts a signed-in user, creating the embedded wallet on first login.
    ///
    /// Right after a login the user's wallet list can still be empty while
    /// Privy syncs it, and creating one then fails because one exists. That
    /// failure used to sign the user out, so sign-in "worked on the second
    /// or third try". Now a failed create re-reads the wallets a few times
    /// before giving up.
    private func adopt(_ user: any PrivyUser) async {
        var current = user
        var lastFailure: Error?
        for attempt in 0..<4 {
            if let existing = current.embeddedEthereumWallets.first {
                wallet = existing
                state = .signedIn(address: existing.address)
                lastError = nil
                return
            }
            if attempt == 0 {
                do {
                    let created = try await current.createEthereumWallet()
                    wallet = created
                    state = .signedIn(address: created.address)
                    lastError = nil
                    return
                } catch {
                    lastFailure = error
                    Self.log.error("create wallet: \(String(describing: type(of: error)), privacy: .private)")
                }
            }
            try? await Task.sleep(nanoseconds: UInt64(400_000_000 * (attempt + 1)))
            if let privy, let refreshed = await privy.getUser() { current = refreshed }
        }
        lastError = Self.message(for: lastFailure ?? SignerError.noKeyAvailable)
        state = .signedOut
    }

    /// A signer backed by the embedded wallet, for `TradingService`.
    func signer() throws -> any EthereumSigner {
        guard let wallet else { throw SignerError.noKeyAvailable }
        return PrivySigner(wallet: wallet)
    }

    // MARK: Errors

    /// Privy's errors are not written for end users, so anything unrecognised
    /// becomes a plain sentence rather than a leaked type name.
    private static func message(for error: Error) -> String {
        let text = String(describing: error).lowercased()
        if text.contains("code") && (text.contains("invalid") || text.contains("expired")) {
            return "That code didn't work. Check it, or send a new one."
        }
        if text.contains("network") || text.contains("connection") {
            return "Network problem. Check your connection and try again."
        }
        if text.contains("cancel") {
            return "Sign-in was cancelled."
        }
        // A provider that is off in the Privy dashboard fails here rather
        // than at launch, so say which knob is wrong instead of "try again"
        // — retrying cannot succeed.
        if text.contains("not enabled") || text.contains("unsupported")
            || text.contains("not allowed") || text.contains("disabled") {
            return "That sign-in method isn't enabled for this app yet. Use email instead."
        }
        return genericFailure
    }

    private static let genericFailure = "Couldn't sign in. Try again."

    private static func name(of provider: OAuthProvider) -> String {
        switch provider {
        case .apple: "Apple"
        case .google: "Google"
        default: "that account"
        }
    }
}

// MARK: - Signer

/// Signs EIP-712 digests with a Privy embedded wallet.
///
/// `secp256k1Sign` takes the 32-byte digest directly, which is what the
/// order flow needs: `PolymarketOrder` has already produced the digest and
/// must not have it re-hashed. Using `personalSign` here would prefix the
/// Ethereum signed-message header and produce a signature the exchange
/// rejects.
struct PrivySigner: EthereumSigner {
    let wallet: any EmbeddedEthereumWallet

    var address: String {
        get async throws { wallet.address }
    }

    func signDigest(_ digest: Data) async throws -> String {
        guard digest.count == 32 else {
            throw SignerError.invalidDigestLength(digest.count)
        }

        let signature = try await wallet.provider.request(
            .secp256k1Sign(hash: digest.hexString(prefixed: true))
        )

        guard let bytes = Data(hexString: signature), bytes.count == 65 else {
            throw SignerError.signingFailed(
                "expected a 65-byte signature, got \(signature.count) characters"
            )
        }

        // Privy may return v as 0/1 rather than 27/28. Both appear in the
        // wild; the exchange only accepts the latter.
        var normalised = Data(bytes.prefix(64))
        let v = bytes[bytes.index(bytes.startIndex, offsetBy: 64)]
        normalised.append(v < 27 ? v &+ 27 : v)
        return normalised.hexString(prefixed: true)
    }
}
