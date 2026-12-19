import Foundation
import SwiftUI
import Observation
import os
import LocalAuthentication
#if canImport(Security)
import Security
#endif
import PulseCore

/// The app's composition root.
///
/// Every service is constructed here and injected downward, so no view ever
/// reaches for a singleton and every screen can be previewed or tested with
/// substitutes. Secrets live only in `secretStore`; nothing else holds key
/// material.
@MainActor
@Observable
final class AppEnvironment {
    let configuration: PulseConfiguration
    let gamma: GammaService
    let data: DataService
    let clob: ClobService
    let authenticator: ClobAuthenticator
    let marketSocket: MarketSocket
    let secretStore: any SecretStore

    private(set) var auth: PrivyAuth
    private(set) var session: SessionStore
    private(set) var watchlist: WatchlistStore
    private(set) var settings: SettingsStore
    /// League names and icons, from Polymarket's `/sports`.
    let leagues: LeagueStore
    let trading: TradingService

    init(
        configuration: PulseConfiguration = .fromEnvironment(),
        secretStore: any SecretStore = AppEnvironment.defaultSecretStore()
    ) {
        self.configuration = configuration
        self.secretStore = secretStore

        let authenticator = ClobAuthenticator()
        self.authenticator = authenticator
        self.gamma = GammaService()
        self.data = DataService()
        self.clob = ClobService(authenticator: authenticator, configuration: configuration)
        self.marketSocket = MarketSocket()
        self.leagues = LeagueStore(gamma: self.gamma)

        self.watchlist = WatchlistStore()
        let settings = SettingsStore()
        self.settings = settings

        let auth = PrivyAuth(configuration: configuration)
        self.auth = auth
        // Gasless wallet setup goes through the Pulse relay, authenticated
        // with the user's Privy token. Without a relay URL the app still
        // browses; trading setup explains what is missing.
        let relayer = configuration.relayURL.map { url in
            RelayerClient(baseURL: url) { [auth] in try? await auth.accessToken() }
        }
        let session = SessionStore(
            secretStore: secretStore,
            sealer: EnclaveSecretSealer.make(store: secretStore),
            settings: settings,
            authenticator: authenticator,
            clob: clob,
            data: data,
            auth: auth,
            relayer: relayer
        )
        self.session = session

        // `session` is a @MainActor type and therefore Sendable, so the
        // signer closure can safely cross into the TradingService actor.
        self.trading = TradingService(
            clob: self.clob,
            configuration: configuration
        ) {
            try await session.signingContext()
        }
    }

    /// An Info.plist string, or nil when empty or still its xcconfig placeholder.
    static func infoValue(_ key: String, placeholder: String) -> String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != placeholder else { return nil }
        return trimmed
    }

    private static func defaultSecretStore() -> any SecretStore {
        #if canImport(Security)
        return KeychainStore()
        #else
        return InMemorySecretStore()
        #endif
    }
}

// MARK: - Configuration

extension PulseConfiguration {
    /// Reads the builder code from the app's Info.plist, populated from
    /// `POLYMARKET_BUILDER_CODE` in Config.xcconfig. If that is missing or
    /// malformed, Pulse's own code (compiled into PulseCore) is used, so
    /// every order is attributed whatever the build settings.
    ///
    /// A builder code is a public attribution identifier, not a secret, so
    /// shipping it in the bundle is appropriate — unlike a private key, which
    /// never goes near the bundle. See `docs/CONFIGURATION.md`.
    static func fromEnvironment() -> PulseConfiguration {
        let bundle = Bundle.main
        let code = (bundle.object(forInfoDictionaryKey: "PolymarketBuilderCode") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        func value(_ key: String, placeholder: String) -> String? {
            guard let raw = bundle.object(forInfoDictionaryKey: key) as? String else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            // An unset xcconfig variable reaches Info.plist as its own
            // placeholder, which must not be mistaken for a real value.
            guard !trimmed.isEmpty, trimmed != placeholder else { return nil }
            return trimmed
        }

        return PulseConfiguration(
            builderCode: PulseConfiguration.resolveBuilderCode(bundleValue: code),
            privyAppId: value("PrivyAppId", placeholder: "$(PRIVY_APP_ID)"),
            privyClientId: value("PrivyClientId", placeholder: "$(PRIVY_CLIENT_ID)"),
            relayURL: value("PulseRelayURL", placeholder: "$(PULSE_RELAY_URL)")
                .flatMap(URL.init(string:))
                .flatMap { $0.scheme == "https" ? $0 : nil }
        )
    }
}

// MARK: - Session

/// The trading session.
///
/// **One way in.** Sign in with email, Apple or Google; Privy creates and
/// holds the wallet's owner key. Pulse never sees a key, and there is no
/// import, wallet app or recovery phrase.
///
/// **Setup** runs once per signer, gas-free through Polymarket's relayer via
/// the Pulse relay server, and is recorded in the Keychain so `retrySetup()`
/// resumes where it stopped:
/// 1. deploy the Deposit Wallet the Privy key owns,
/// 2. approve the exchange contracts,
/// 3. authorize a trade-only **session key** (`SessionKeys`), signed by the
///    Privy owner without a prompt,
/// 4. derive exchange credentials for the session key.
///
/// The session key then signs every order on the phone. It can't withdraw,
/// is sealed by the Secure Enclave, and is renewed by the owner before it
/// expires. If it can't be authorized, orders are signed by the Privy owner
/// instead and the next launch tries again. Withdrawals and redemptions are
/// always signed by the owner.
@MainActor
@Observable
final class SessionStore {
    enum SetupStep: Equatable {
        case creatingWallet, approving, enablingInstantTrading, connectingExchange

        var label: String {
            switch self {
            case .creatingWallet: "Creating your trading wallet…"
            case .approving: "Enabling trading…"
            case .enablingInstantTrading: "Turning on instant trading…"
            case .connectingExchange: "Connecting to Polymarket…"
            }
        }
    }

    enum State: Equatable {
        case signedOut
        case connecting
        case settingUp(SetupStep)
        /// Account known, but not (yet) able to trade.
        case walletOnly(address: String)
        case ready(address: String)

        var address: String? {
            switch self {
            case .walletOnly(let a), .ready(let a): a
            case .signedOut, .connecting, .settingUp: nil
            }
        }

        var canTrade: Bool { if case .ready = self { true } else { false } }
    }

    private(set) var state: State = .signedOut
    private(set) var lastError: String?
    /// The account orders are placed for. Set as soon as it is known, before
    /// setup finishes, so its funding address can be shown.
    private(set) var account: TradingAccount?

    /// Spendable pUSD. `nil` means "not yet known" and renders as a dash,
    /// never as $0.
    private(set) var availableBalance: Double?
    private(set) var portfolioValue: Double?

    private let secretStore: any SecretStore
    /// Seals every stored key to the Secure Enclave.
    private let sealer: any SecretSealer
    private let settings: SettingsStore
    private let authenticator: ClobAuthenticator
    private let clob: ClobService
    private let data: DataService
    private let auth: PrivyAuth
    private let relayer: RelayerClient?

    /// The Privy owner the session last adopted, so the launch-time restore
    /// and the auth-change observer cannot both run setup for it.
    private var adoptedSigner: String?

    private static let log = Logger(subsystem: "com.pulse.polymarket", category: "trading")

    init(
        secretStore: any SecretStore,
        sealer: any SecretSealer,
        settings: SettingsStore,
        authenticator: ClobAuthenticator,
        clob: ClobService,
        data: DataService,
        auth: PrivyAuth,
        relayer: RelayerClient?
    ) {
        self.secretStore = secretStore
        self.sealer = sealer
        self.settings = settings
        self.authenticator = authenticator
        self.clob = clob
        self.data = data
        self.auth = auth
        self.relayer = relayer
    }

    var address: String? { state.address }
    var canTrade: Bool { state.canTrade }
    var isSettingUp: Bool { if case .settingUp = state { true } else { false } }
    var hasInstantTrading: Bool { account?.signerKind == .sessionKey }

    // MARK: Launch

    /// Restores the signed-in account.
    func restore() async {
        removeRetiredSecrets()
        await auth.restore()
        await adoptWallet()
    }

    /// Earlier builds could connect an existing Polymarket account by pasted
    /// key. That path is gone; never leave its records behind.
    private func removeRetiredSecrets() {
        try? secretStore.remove(SecretKey.legacyWalletPrivateKey)
        try? secretStore.remove("pulse.existingAccount")
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.pulse.polymarket.ownerkey",
        ]
        SecItemDelete(query as CFDictionary)
        #endif
    }

    /// Brings the session in line with Privy's current wallet.
    ///
    /// Called after sign-in and after sign-out, so the two never drift: a
    /// signed-out Privy must not leave stale exchange credentials behind that
    /// would let the UI believe it can still trade.
    func adoptWallet() async {
        let current = auth.state.address
        // Already adopted (or being adopted): nothing to do. Set before the
        // first await so a concurrent call sees it.
        if let current, current == adoptedSigner { return }
        adoptedSigner = current

        guard let signer = current else {
            await reset()
            return
        }
        await setUp(signer: signer)
    }

    /// Runs setup again after a failure.
    func retrySetup() async {
        adoptedSigner = nil
        await adoptWallet()
    }

    private func reset() async {
        await authenticator.update(credentials: nil, signerAddress: nil)
        state = .signedOut
        account = nil
        lastError = nil
        availableBalance = nil
        portfolioValue = nil
    }

    // MARK: Setup

    private func setUp(signer: String) async {
        lastError = nil
        var record = (try? secretStore.getCodable(WalletSetup.self, for: WalletSetup.key(signer)))
            ?? WalletSetup(wallet: nil, approved: false)

        guard let derived = record.wallet ?? WalletDerivation.depositWallet(signer: signer) else {
            fail("Couldn't work out this account's trading wallet.", address: nil)
            return
        }
        var owner = TradingAccount(signer: signer, wallet: derived, type: .depositWallet)
        self.account = owner
        state = .walletOnly(address: owner.wallet)

        // 1–2. Deploy the wallet and approve the exchange, once.
        if !record.approved {
            guard let relayer else {
                fail("Trading isn't set up in this build yet: the Pulse relay server isn't configured.",
                     address: owner.wallet)
                return
            }
            do {
                let ownerSigner = try auth.signer()

                state = .settingUp(.creatingWallet)
                let deployed = try await relayer.isDeployed(depositWallet: owner.wallet)
                if !deployed {
                    let id = try await relayer.deployDepositWallet(signer: signer)
                    let tx = try await relayer.waitForConfirmation(id: id)
                    // Trust the relayer's address over the derivation if they
                    // ever disagree, and say so in the log.
                    if let deployed = tx.proxyAddress, deployed.lowercased() != owner.wallet.lowercased() {
                        let derivedWallet = owner.wallet
                        Self.log.error("Deposit Wallet derived \(derivedWallet, privacy: .public) but deployed \(deployed, privacy: .public)")
                        owner = TradingAccount(signer: signer, wallet: deployed, type: .depositWallet)
                        self.account = owner
                    }
                }
                record = WalletSetup(wallet: owner.wallet, approved: false)
                try? secretStore.setCodable(record, for: WalletSetup.key(signer))

                state = .settingUp(.approving)
                let id = try await relayer.executeBatch(
                    account: owner,
                    calls: TradingApprovals.calls,
                    metadata: "Enable trading on Pulse",
                    signer: ownerSigner
                )
                try await relayer.waitForConfirmation(id: id)
                record = WalletSetup(wallet: owner.wallet, approved: true)
                try? secretStore.setCodable(record, for: WalletSetup.key(signer))
            } catch {
                Self.log.error("Wallet setup failed: \(String(describing: error), privacy: .public)")
                fail(Self.setupMessage(for: error), address: owner.wallet)
                return
            }
        }

        // 3. A live session key trades at once.
        if let session = sessionAccount(for: owner) {
            self.account = session
            state = .settingUp(.connectingExchange)
            await connectExchange(session, signer: try? sessionSigner(for: session), refreshAllowances: false)
            return
        }

        // Otherwise authorize one (first time, or renewal before expiry).
        if relayer != nil {
            do {
                try await authorizeSessionKey(owner: owner, ownerSigner: try auth.signer())
                return
            } catch {
                // Not fatal: the owner can sign orders itself. The next
                // launch tries the session key again.
                Self.log.error("Session key authorization failed: \(String(describing: error), privacy: .public)")
            }
        }

        // 4. Fallback: the Privy owner signs orders.
        self.account = owner
        state = .settingUp(.connectingExchange)
        await connectExchange(owner, signer: try? auth.signer(), refreshAllowances: true)
    }

    // MARK: Session keys

    /// Authorizes a fresh session key for the Deposit Wallet, waits until the
    /// exchange lists it, and switches the account to it.
    private func authorizeSessionKey(owner: TradingAccount, ownerSigner: EthereumSigner) async throws {
        guard let relayer else { throw SignerError.noKeyAvailable }
        state = .settingUp(.enablingInstantTrading)

        // The owner's exchange credentials are needed to see the new signer
        // listed.
        let ownerCredentials: ClobCredentials
        if let stored = try? secretStore.getCodable(StoredCredentials.self, for: SecretKey.clobCredentials),
           stored.address.lowercased() == owner.signer.lowercased() {
            ownerCredentials = stored.credentials
        } else {
            ownerCredentials = try await clob.deriveOrCreateCredentials(signer: ownerSigner)
        }
        let (stored, key) = try await StoredSessionKey.generate(wallet: owner.wallet)

        try await relayer.authorizeSessionSigner(
            owner: owner, ownerSigner: ownerSigner,
            sessionSigner: stored.address, validUntil: stored.validUntil
        )

        await authenticator.update(credentials: ownerCredentials, signerAddress: owner.signer)
        try await waitUntilListed(stored.address)

        try secretStore.setSealed(stored, for: SessionKeyStore.key(owner.wallet), sealer: sealer)
        let session = TradingAccount(
            signer: stored.address, wallet: owner.wallet, type: .depositWallet, signerKind: .sessionKey
        )
        self.account = session
        state = .settingUp(.connectingExchange)
        await connectExchange(session, signer: key, refreshAllowances: true)
    }

    private func waitUntilListed(_ signer: String, timeout: TimeInterval = 90) async throws {
        let start = Date()
        while Date().timeIntervalSince(start) < timeout {
            if let signers = try? await clob.sessionSigners(),
               signers.contains(where: { $0.address.lowercased() == signer.lowercased() }) {
                return
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        throw RelayerClient.RelayerError.timedOut
    }

    /// The wallet's session key, opened through the Secure Enclave. A key
    /// stored by an earlier build without sealing is re-sealed on first read.
    private func storedSessionKey(for wallet: String) -> StoredSessionKey? {
        let key = SessionKeyStore.key(wallet)
        if let sealed = try? secretStore.getSealed(StoredSessionKey.self, for: key, sealer: sealer) {
            return sealed
        }
        guard let plain = try? secretStore.getCodable(StoredSessionKey.self, for: key) else { return nil }
        try? secretStore.setSealed(plain, for: key, sealer: sealer)
        return plain
    }

    /// The session-key account for an owner's Deposit Wallet, if a key is
    /// stored and not due for renewal.
    private func sessionAccount(for owner: TradingAccount) -> TradingAccount? {
        guard let stored = storedSessionKey(for: owner.wallet), !stored.needsRenewal() else { return nil }
        return TradingAccount(signer: stored.address, wallet: owner.wallet, type: .depositWallet, signerKind: .sessionKey)
    }

    private func sessionSigner(for account: TradingAccount) throws -> EthereumSigner {
        guard let stored = storedSessionKey(for: account.wallet) else { throw SignerError.noKeyAvailable }
        return try PrivateKeySigner(privateKeyHex: stored.privateKeyHex)
    }

    /// The Deposit Wallet as its Privy owner, whichever key signs orders.
    private var ownerAccount: TradingAccount? {
        guard let owner = adoptedSigner, let account else { return nil }
        return TradingAccount(signer: owner, wallet: account.wallet, type: .depositWallet)
    }

    // MARK: Exchange

    /// Derives (or restores) the exchange credentials for the account's signer
    /// and refreshes the exchange's view of its balance and approvals.
    private func connectExchange(_ account: TradingAccount, signer: EthereumSigner?, refreshAllowances: Bool) async {
        do {
            if let stored = try? secretStore.getCodable(StoredCredentials.self, for: SecretKey.clobCredentials),
               stored.address.lowercased() == account.signer.lowercased() {
                await authenticator.update(credentials: stored.credentials, signerAddress: account.signer)
            } else {
                guard let signer else { throw SignerError.noKeyAvailable }
                let credentials = try await clob.deriveOrCreateCredentials(signer: signer)
                try? secretStore.setCodable(
                    StoredCredentials(address: account.signer, credentials: credentials),
                    for: SecretKey.clobCredentials
                )
                await authenticator.update(credentials: credentials, signerAddress: account.signer)
            }
            if refreshAllowances {
                try? await clob.updateBalanceAllowance(signatureType: account.type)
            }
            state = .ready(address: account.wallet)
            lastError = nil
        } catch {
            Self.log.error("Exchange connection failed: \(String(describing: error), privacy: .public)")
            fail((error as? APIError)?.userMessage ?? "Couldn't connect this account to Polymarket.",
                 address: account.wallet)
            return
        }
        await refreshBalances()
    }

    private func fail(_ message: String, address: String?) {
        lastError = message
        state = address.map { .walletOnly(address: $0) } ?? .signedOut
    }

    private static func setupMessage(for error: Error) -> String {
        switch error {
        case RelayerClient.RelayerError.timedOut:
            "Polymarket is taking a while. Try again in a minute."
        case RelayerClient.RelayerError.failed:
            "Polymarket couldn't complete that step. Try again."
        case let api as APIError:
            api.userMessage
        case let signer as SignerError:
            if case .signingFailed(let reason) = signer { reason } else { "Signing was cancelled." }
        default:
            "Something went wrong. Try again."
        }
    }

    // MARK: Withdraw

    /// Whether funds can be withdrawn from inside Pulse: a batch the Deposit
    /// Wallet's Privy owner signs, sent through the relay.
    var canWithdraw: Bool {
        relayer != nil && ownerAccount != nil
    }

    /// Sends pUSD from the trading wallet to `recipient` on Polygon.
    ///
    /// Always asks for Face ID (or the passcode) first, whatever the trade
    /// setting: moving money out is the one action that must never happen
    /// from an unlocked phone left on a table.
    func withdraw(dollars: Double, to recipient: String) async throws {
        guard canWithdraw, let relayer, let account else { throw WithdrawError.unavailable }
        if let problem = EthereumAddress.withdrawalProblem(recipient, from: account.wallet) {
            throw WithdrawError.invalid(problem)
        }
        guard let amount = PUSD.baseUnits(dollars),
              let call = ContractCall.transferErc20(
                token: PolymarketContracts.collateralToken,
                to: recipient.trimmingCharacters(in: .whitespacesAndNewlines),
                amount: amount
              ) else { throw WithdrawError.invalid("Enter an amount above zero.") }
        if let available = availableBalance, dollars > available + 0.000_001 {
            throw WithdrawError.invalid("That's more than the \(Format.currency(available)) available.")
        }

        try await Self.confirmWithDeviceOwner(reason: "Confirm your withdrawal")
        try await runOwnerBatch([call], metadata: "Withdraw from Pulse", relayer: relayer)
    }

    /// Redeems a resolved winning position for pUSD.
    ///
    /// Polymarket's AutoRedeemer normally does this by itself (Pulse wallets
    /// approve it during setup); this is the manual fallback. No Face ID:
    /// the money only moves into the user's own wallet.
    func redeem(_ position: Position) async throws {
        guard canWithdraw, let relayer else { throw WithdrawError.unavailable }
        guard position.redeemable,
              let call = ContractCall.redeemPositions(conditionId: position.conditionId, negRisk: position.negativeRisk)
        else { throw WithdrawError.invalid("This position isn't ready to redeem.") }
        try await runOwnerBatch(
            [call], metadata: "Redeem \(position.title ?? "position") on Pulse", relayer: relayer
        )
    }

    /// Runs a batch the Deposit Wallet's Privy owner signs. A session key
    /// can't, by design.
    private func runOwnerBatch(_ calls: [ContractCall], metadata: String, relayer: RelayerClient) async throws {
        guard let owner = ownerAccount, let account else { throw WithdrawError.unavailable }
        let id = try await relayer.executeBatch(account: owner, calls: calls, metadata: metadata, signer: try auth.signer())
        try await relayer.waitForConfirmation(id: id)
        try? await clob.updateBalanceAllowance(signatureType: account.type)
        await refreshBalances()
    }

    enum WithdrawError: Error {
        case unavailable
        case invalid(String)

        var message: String {
            switch self {
            case .unavailable: "Withdrawals need the Pulse relay server, which isn't reachable right now."
            case .invalid(let reason): reason
            }
        }
    }

    // MARK: Sign out and balances

    /// Signs out and removes every key Pulse holds for the account.
    ///
    /// The session key is also switched off on-chain (best effort, signed by
    /// the owner), so a copy of it could not trade even before it expires.
    func signOut() async {
        if let account, account.signerKind == .sessionKey,
           let relayer, let owner = ownerAccount, let ownerSigner = try? auth.signer() {
            do {
                try await relayer.revokeSessionSigner(owner: owner, ownerSigner: ownerSigner, sessionSigner: account.signer)
            } catch {
                Self.log.error("Session key revocation failed: \(String(describing: error), privacy: .public)")
            }
        }
        try? secretStore.remove(SecretKey.clobCredentials)
        if let wallet = account?.wallet { try? secretStore.remove(SessionKeyStore.key(wallet)) }
        await auth.signOut()
        await adoptWallet()
    }

    /// The key that signs orders for the current account.
    private func currentSigner() throws -> EthereumSigner {
        guard let account else { throw SignerError.noKeyAvailable }
        if account.signerKind == .sessionKey { return try sessionSigner(for: account) }
        return try auth.signer()
    }

    func refreshBalances() async {
        guard let account else { return }
        portfolioValue = try? await data.portfolioValue(user: account.wallet)
        if canTrade {
            availableBalance = try? await clob.collateralBalance(signatureType: account.type)
        }
    }

    /// Supplies the signer and account to `TradingService` at submission time.
    nonisolated func signingContext() async throws
        -> (signer: EthereumSigner, account: TradingAccount) {
        let (signer, account, confirm) = try await MainActor.run {
            guard self.canTrade, let account = self.account else {
                throw TradingService.TradingError.notAuthenticated
            }
            return (try self.currentSigner(), account, self.settings.confirmTradesWithFaceID)
        }
        if confirm { try await Self.confirmWithDeviceOwner(reason: "Confirm your order") }
        return (signer, account)
    }

    /// Face ID, Touch ID or the passcode, before money moves.
    nonisolated private static func confirmWithDeviceOwner(reason: String) async throws {
        let context = LAContext()
        do {
            let passed = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            guard passed else { throw SignerError.signingFailed("Cancelled.") }
        } catch let error as LAError where error.code == .userCancel || error.code == .appCancel || error.code == .systemCancel {
            throw SignerError.signingFailed("Cancelled.")
        }
    }
}

/// Where a wallet's session key is kept.
private enum SessionKeyStore {
    static func key(_ wallet: String) -> String { "pulse.session.\(wallet.lowercased())" }
}

/// How far a signer's Deposit Wallet setup got, so it is never repeated.
private struct WalletSetup: Codable {
    let wallet: String?
    let approved: Bool

    static func key(_ signer: String) -> String {
        "pulse.wallet.setup.\(signer.lowercased())"
    }
}

/// Exchange credentials bound to the signer that derived them.
private struct StoredCredentials: Codable {
    let address: String
    let credentials: ClobCredentials
}

// MARK: - Watchlist

/// Locally stored favourites.
///
/// Deliberately device-local: syncing a watchlist would mean an account
/// system the app does not have, and silently uploading what someone watches
/// is not a trade worth making for convenience.
@MainActor
@Observable
final class WatchlistStore {
    /// Newest star first, which is the order the Watchlist page shows.
    private(set) var orderedIds: [String] = []
    private(set) var eventIds: Set<String> = []
    private let defaultsKey = "pulse.watchlist.eventIds"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let stored = defaults.array(forKey: defaultsKey) as? [String] {
            var seen = Set<String>()
            orderedIds = stored.filter { seen.insert($0).inserted }
            eventIds = seen
        }
    }

    var count: Int { orderedIds.count }

    func contains(_ id: String) -> Bool { eventIds.contains(id) }

    func toggle(_ id: String) {
        if eventIds.contains(id) {
            eventIds.remove(id)
            orderedIds.removeAll { $0 == id }
        } else {
            eventIds.insert(id)
            orderedIds.insert(id, at: 0)
        }
        defaults.set(orderedIds, forKey: defaultsKey)
    }
}

// MARK: - Settings

@MainActor
@Observable
final class SettingsStore {
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .system: "System"
            case .light: "Light"
            case .dark: "Dark"
            }
        }
        var colorScheme: ColorScheme? {
            switch self {
            case .system: nil
            case .light: .light
            case .dark: .dark
            }
        }
    }

    var appearance: Appearance {
        didSet { defaults.set(appearance.rawValue, forKey: "pulse.appearance") }
    }

    /// Maximum tolerated price impact on a market order, as a fraction.
    var slippageLimit: Double {
        didSet { defaults.set(slippageLimit, forKey: "pulse.slippageLimit") }
    }

    /// Require a confirmation step before submitting any order.
    var confirmBeforeTrading: Bool {
        didSet { defaults.set(confirmBeforeTrading, forKey: "pulse.confirmBeforeTrading") }
    }

    var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: "pulse.haptics") }
    }

    /// How outcome prices are written on buttons and cards: a chance (27%),
    /// a price (27¢) or what a dollar pays back (3.70x).
    var oddsFormat: OddsFormat {
        didSet { defaults.set(oddsFormat.rawValue, forKey: "pulse.oddsFormat") }
    }

    /// Ask for Face ID (or the passcode) before each order is signed. Off by
    /// default: trading stays instant unless the user opts in.
    var confirmTradesWithFaceID: Bool {
        didSet { defaults.set(confirmTradesWithFaceID, forKey: "pulse.confirmTradesWithFaceID") }
    }

    /// False until onboarding has been completed or skipped.
    var hasOnboarded: Bool {
        didSet { defaults.set(hasOnboarded, forKey: "pulse.hasOnboarded") }
    }

    /// The categories picked in onboarding ("What are you into?"), as
    /// Explore category ids. Home leads with them; empty means no
    /// preference, and Home shows the general feed only.
    var interests: [String] {
        didSet { defaults.set(interests, forKey: "pulse.interests") }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.string(forKey: "pulse.appearance") ?? Appearance.system.rawValue
        self.appearance = Appearance(rawValue: stored) ?? .system
        let slippage = defaults.double(forKey: "pulse.slippageLimit")
        self.slippageLimit = slippage > 0 ? slippage : 0.05
        self.confirmBeforeTrading = defaults.object(forKey: "pulse.confirmBeforeTrading") as? Bool ?? true
        self.hapticsEnabled = defaults.object(forKey: "pulse.haptics") as? Bool ?? true
        self.oddsFormat = defaults.string(forKey: "pulse.oddsFormat").flatMap(OddsFormat.init(rawValue:)) ?? .percent
        self.hasOnboarded = defaults.bool(forKey: "pulse.hasOnboarded")
        self.interests = defaults.stringArray(forKey: "pulse.interests") ?? []
        self.confirmTradesWithFaceID = defaults.bool(forKey: "pulse.confirmTradesWithFaceID")
        // Screenshot runs (Debug only) show onboarding or skip it, whatever
        // was stored. Set here, so `didSet` doesn't save it.
        if let screen = ScreenshotRoute.current {
            self.hasOnboarded = !screen.hasPrefix("onboarding")
        }
    }
}
