import Foundation
import SwiftUI
import Observation
import os
import LocalAuthentication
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
    /// WalletConnect, for trading an existing Polymarket account from the
    /// wallet app it was created with.
    let walletConnection: WalletConnection
    private(set) var session: SessionStore
    private(set) var watchlist: WatchlistStore
    private(set) var settings: SettingsStore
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

        self.watchlist = WatchlistStore()
        self.settings = SettingsStore()

        let auth = PrivyAuth(configuration: configuration)
        self.auth = auth
        let walletConnection = WalletConnection(
            projectId: Self.infoValue("ReownProjectId", placeholder: "$(REOWN_PROJECT_ID)"),
            keychainGroup: Self.infoValue("PulseKeychainGroup", placeholder: "$(DEVELOPMENT_TEAM).$(PRODUCT_BUNDLE_IDENTIFIER)")
                .flatMap { $0.hasPrefix(".") ? nil : $0 },
            appURL: configuration.relayURL.flatMap { url in url.host.map { "https://\($0)" } }
                ?? "https://localhost"
        )
        self.walletConnection = walletConnection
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
            gamma: gamma,
            auth: auth,
            relayer: relayer,
            walletConnection: walletConnection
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
    /// Reads the builder code from the app's Info.plist, which is populated
    /// from an xcconfig that is **not** committed.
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
            builderCode: (code?.isEmpty == false && code != "$(POLYMARKET_BUILDER_CODE)") ? code : nil,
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
/// **Three ways in, one account model.** Every session ends up with a
/// `TradingAccount` — the wallet holding funds and positions, and the key that
/// signs for it — and `address` (what every screen queries) is that wallet.
///
/// 1. **Pulse wallet** (email, Google, Apple via Privy). Pulse sets up a
///    Deposit Wallet owned by the Privy key, gas-free through Polymarket's
///    relayer via the Pulse relay server. Setup runs once, is recorded in the
///    Keychain, and `retrySetup()` resumes it after a failure.
/// 2. **Existing account from a wallet app** (WalletConnect). The account is
///    already deployed and approved by polymarket.com. The wallet app signs;
///    for a Deposit Wallet, `enableInstantTrading()` swaps that for a session
///    key after one approval, so trades no longer open the wallet app.
/// 3. **Existing account by imported key** (email/Google Polymarket users).
///    For a Deposit Wallet the pasted key authorizes a session key once and
///    is not kept. A legacy Proxy or Safe account cannot use session keys, so
///    its key is kept in the Keychain behind Face ID (`OwnerKeyVault`).
///
/// **Session keys** (`SessionKeys`) are trade-only, cannot withdraw and
/// expire after about 180 days; one is stored per wallet and, when present,
/// signs every order.
@MainActor
@Observable
final class SessionStore {
    enum SetupStep: Equatable {
        case creatingWallet, approving, connectingExchange, enablingInstantTrading

        var label: String {
            switch self {
            case .creatingWallet: "Creating your trading wallet…"
            case .approving: "Enabling trading…"
            case .connectingExchange: "Connecting to Polymarket…"
            case .enablingInstantTrading: "Turning on instant trading…"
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

    /// Where the owner key lives.
    enum Source: Equatable {
        case none
        /// A Pulse wallet: Privy holds the key.
        case privy
        /// An existing Polymarket account, owner key in a wallet app.
        case walletApp(address: String)
        /// An existing Polymarket account connected with its exported key.
        case importedKey(address: String)
    }

    /// What `inspectKey` found, for the user to confirm before connecting.
    struct ImportPreview: Equatable {
        let owner: String
        let wallet: String
        let type: SignatureType
        let profile: PublicProfile?

        /// Session keys need a Deposit Wallet; older accounts keep the key.
        var usesSessionKey: Bool { type == .depositWallet }
    }

    private(set) var state: State = .signedOut
    private(set) var lastError: String?
    /// The account orders are placed for. Set as soon as it is known, before
    /// setup finishes, so its funding address can be shown.
    private(set) var account: TradingAccount?
    private(set) var source: Source = .none
    /// The account's Polymarket profile (name, avatar), when it has one.
    private(set) var profile: PublicProfile?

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
    private let gamma: GammaService
    private let auth: PrivyAuth
    private let relayer: RelayerClient?
    private let walletConnection: WalletConnection

    /// The signer the session last adopted, so the launch-time restore and
    /// the auth-change observer cannot both run setup for it.
    private var adoptedSigner: String?

    private static let log = Logger(subsystem: "com.pulse.polymarket", category: "trading")

    init(
        secretStore: any SecretStore,
        sealer: any SecretSealer,
        settings: SettingsStore,
        authenticator: ClobAuthenticator,
        clob: ClobService,
        data: DataService,
        gamma: GammaService,
        auth: PrivyAuth,
        relayer: RelayerClient?,
        walletConnection: WalletConnection
    ) {
        self.secretStore = secretStore
        self.sealer = sealer
        self.settings = settings
        self.authenticator = authenticator
        self.clob = clob
        self.data = data
        self.gamma = gamma
        self.auth = auth
        self.relayer = relayer
        self.walletConnection = walletConnection
        walletConnection.onConnect = { [weak self] address in
            guard let self else { return }
            Task { await self.useWalletApp(address: address) }
        }
    }

    var address: String? { state.address }
    var canTrade: Bool { state.canTrade }
    var isSettingUp: Bool { if case .settingUp = state { true } else { false } }
    var isWalletApp: Bool { if case .walletApp = source { true } else { false } }
    var isExistingAccount: Bool {
        switch source {
        case .walletApp, .importedKey: true
        case .none, .privy: false
        }
    }

    /// True when each order still needs the wallet app's approval.
    var ordersNeedWalletApproval: Bool {
        isWalletApp && account?.signerKind == .owner
    }

    /// A wallet-app Deposit Wallet that can switch to a session key.
    var canEnableInstantTrading: Bool {
        guard isWalletApp, relayer != nil, let account else { return false }
        return account.type == .depositWallet && account.signerKind == .owner
    }

    var hasInstantTrading: Bool { account?.signerKind == .sessionKey }

    /// When the current session key expires.
    var instantTradingExpiry: Date? {
        guard let account, account.signerKind == .sessionKey,
              let stored = storedSessionKey(for: account.wallet) else { return nil }
        return Date(timeIntervalSince1970: Double(stored.validUntil))
    }

    // MARK: Launch

    /// Restores whichever account was connected last.
    func restore() async {
        // Builds before Privy stored an imported key here; never leave one behind.
        try? secretStore.remove(SecretKey.legacyWalletPrivateKey)

        if let address = walletConnection.connectedAddress {
            await useWalletApp(address: address)
            return
        }
        if let record = try? secretStore.getCodable(ExistingAccountRecord.self, for: ExistingAccountRecord.key) {
            await restoreImported(record)
            return
        }
        await auth.restore()
        await adoptWallet()
    }

    /// Brings the session in line with Privy's current wallet.
    ///
    /// Called after sign-in and after sign-out, so the two never drift: a
    /// signed-out Privy must not leave stale CLOB credentials behind that
    /// would let the UI believe it can still trade.
    func adoptWallet() async {
        // Privy is irrelevant while an existing account is connected.
        if isExistingAccount { return }
        let current = auth.state.address
        // Already adopted (or being adopted): nothing to do. Set before the
        // first await so a concurrent call sees it.
        if let current, current == adoptedSigner { return }
        adoptedSigner = current

        guard let signer = current else {
            await reset()
            return
        }
        source = .privy
        await setUpDepositWallet(signer: signer)
    }

    /// Runs setup again after a failure.
    func retrySetup() async {
        switch source {
        case .walletApp(let address):
            await useWalletApp(address: address)
        case .importedKey:
            if let record = try? secretStore.getCodable(ExistingAccountRecord.self, for: ExistingAccountRecord.key) {
                await restoreImported(record)
            }
        case .none, .privy:
            adoptedSigner = nil
            await adoptWallet()
        }
    }

    private func reset() async {
        await authenticator.update(credentials: nil, signerAddress: nil)
        source = .none
        state = .signedOut
        account = nil
        profile = nil
        lastError = nil
        availableBalance = nil
        portfolioValue = nil
    }

    // MARK: Existing account (wallet app)

    /// Connects the Polymarket account that `address` controls.
    ///
    /// The account's wallet comes from its public profile; its type is read
    /// off the address. A Deposit Wallet with a live session key trades
    /// without the wallet app at once.
    func useWalletApp(address: String) async {
        source = .walletApp(address: address)
        lastError = nil
        state = .connecting

        guard let owner = await lookUpAccount(owner: address) else { return }
        if let session = sessionAccount(for: owner) {
            self.account = session
            state = .settingUp(.connectingExchange)
            await connectExchange(session, signer: try? sessionSigner(for: session), refreshAllowances: false)
            return
        }
        self.account = owner
        state = .settingUp(.connectingExchange)
        await connectExchange(owner, signer: WalletAppSigner(address: address, connection: walletConnection),
                              refreshAllowances: false)
    }

    /// Swaps the wallet-app owner for a session key: one approval in the
    /// wallet app, then no more per-trade prompts.
    func enableInstantTrading() async {
        guard case .walletApp(let address) = source, let account, account.signerKind == .owner else { return }
        let ownerSigner = WalletAppSigner(address: address, connection: walletConnection)
        await authorizeSessionKey(owner: account, ownerSigner: ownerSigner)
    }

    /// Revokes the session key on-chain (wallet-app accounts, which still have
    /// an owner signer) and goes back to per-trade approval.
    func revokeInstantTrading() async {
        guard case .walletApp(let address) = source, let account, account.signerKind == .sessionKey,
              let relayer else { return }
        let owner = TradingAccount(signer: address, wallet: account.wallet, type: .depositWallet)
        do {
            try await relayer.revokeSessionSigner(
                owner: owner,
                ownerSigner: WalletAppSigner(address: address, connection: walletConnection),
                sessionSigner: account.signer
            )
        } catch {
            Self.log.error("Session key revocation failed: \(String(describing: error), privacy: .public)")
            lastError = "Couldn't revoke instant trading. Try again."
            return
        }
        try? secretStore.remove(SessionKeyStore.key(account.wallet))
        await useWalletApp(address: address)
    }

    // MARK: Existing account (imported key)

    /// Validates a pasted key and finds the Polymarket account it controls,
    /// without connecting anything. The key is not kept.
    func inspectKey(_ input: String) async throws -> ImportPreview {
        if Self.looksLikeRecoveryPhrase(input) { throw ImportError.recoveryPhrase }
        let signer = try PrivateKeySigner(privateKeyHex: Self.normalizedKey(input))
        let owner = try await signer.address
        guard let profile = try await gamma.publicProfile(address: owner), let wallet = profile.proxyWallet else {
            throw ImportError.noAccount
        }
        guard let type = WalletDerivation.classify(signer: owner, wallet: wallet) else {
            throw ImportError.notOwner
        }
        return ImportPreview(owner: owner, wallet: wallet, type: type, profile: profile)
    }

    /// Connects the account a pasted key owns.
    ///
    /// Deposit Wallet: the key authorizes a session key and is then dropped.
    /// Legacy Proxy or Safe: session keys are not available, so the key is
    /// kept in the Keychain behind Face ID.
    func importAccount(key input: String, preview: ImportPreview) async {
        lastError = nil
        if Self.looksLikeRecoveryPhrase(input) {
            lastError = ImportError.recoveryPhrase.message
            return
        }
        let hex = Self.normalizedKey(input)
        guard let ownerSigner = try? PrivateKeySigner(privateKeyHex: hex) else {
            lastError = ImportError.invalidKey.message
            return
        }
        // Leave whatever was connected before. The new source is set first,
        // so Privy's sign-out (which triggers `adoptWallet`) is ignored.
        let previous = source
        source = .importedKey(address: preview.owner)
        if case .walletApp = previous { await walletConnection.disconnect() }
        if previous == .privy { await auth.signOut() }

        profile = preview.profile
        let owner = TradingAccount(signer: preview.owner, wallet: preview.wallet, type: preview.type)
        self.account = owner
        state = .connecting

        if preview.usesSessionKey {
            guard relayer != nil else {
                fail("Instant trading needs the Pulse relay server, which isn't configured in this build.", address: owner.wallet)
                return
            }
            await authorizeSessionKey(owner: owner, ownerSigner: ownerSigner)
            guard hasInstantTrading else { return }
            try? secretStore.setCodable(
                ExistingAccountRecord(owner: owner.signer, wallet: owner.wallet, type: owner.type, ownerKeyInVault: false),
                for: ExistingAccountRecord.key
            )
        } else {
            do {
                try OwnerKeyVault.store(privateKeyHex: hex, sealer: sealer)
            } catch {
                fail("Couldn't store your key securely. Make sure this iPhone has a passcode and Face ID set up.", address: owner.wallet)
                return
            }
            try? secretStore.setCodable(
                ExistingAccountRecord(owner: owner.signer, wallet: owner.wallet, type: owner.type, ownerKeyInVault: true),
                for: ExistingAccountRecord.key
            )
            state = .settingUp(.connectingExchange)
            // The first exchange connection signs with the key in hand, so it
            // does not ask for Face ID; later orders do.
            await connectExchange(owner, signer: ownerSigner, refreshAllowances: false)
        }
    }

    private func restoreImported(_ record: ExistingAccountRecord) async {
        source = .importedKey(address: record.owner)
        lastError = nil
        state = .connecting
        profile = try? await gamma.publicProfile(address: record.wallet)
        let owner = TradingAccount(signer: record.owner, wallet: record.wallet, type: record.type)

        if let session = sessionAccount(for: owner) {
            self.account = session
            state = .settingUp(.connectingExchange)
            await connectExchange(session, signer: try? sessionSigner(for: session), refreshAllowances: false)
        } else if record.ownerKeyInVault {
            self.account = owner
            state = .settingUp(.connectingExchange)
            await connectExchange(owner, signer: VaultKeySigner(address: record.owner, sealer: sealer), refreshAllowances: false)
        } else {
            // The session key expired or was removed, and the owner key was
            // never kept: the user has to import again.
            self.account = owner
            fail("Instant trading has expired. Import your Polymarket key again to renew it.", address: owner.wallet)
        }
    }

    /// Twelve or more words: a recovery phrase, which Pulse never accepts.
    static func looksLikeRecoveryPhrase(_ input: String) -> Bool {
        input.split(whereSeparator: { $0.isWhitespace }).count >= 12
    }

    private static func normalizedKey(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("0x") || trimmed.hasPrefix("0X") ? trimmed : "0x" + trimmed
    }

    enum ImportError: Error {
        case invalidKey, noAccount, notOwner, recoveryPhrase

        var message: String {
            switch self {
            case .recoveryPhrase: "Pulse never accepts recovery phrases. A recovery phrase controls every account and chain it created. Export this account's private key instead."
            case .invalidKey: "That isn't a valid private key. It should be 64 characters, optionally starting with 0x."
            case .noAccount: "No Polymarket account uses this key."
            case .notOwner: "This key doesn't directly own a Polymarket account wallet, so Pulse can't trade it."
            }
        }
    }

    // MARK: Session keys

    /// Authorizes a fresh session key for a Deposit Wallet, waits until the
    /// exchange lists it, and switches the account to it.
    private func authorizeSessionKey(owner: TradingAccount, ownerSigner: EthereumSigner) async {
        guard let relayer else {
            fail("Instant trading needs the Pulse relay server, which isn't configured in this build.", address: owner.wallet)
            return
        }
        state = .settingUp(.enablingInstantTrading)
        do {
            // The owner's exchange credentials are needed to see the new
            // signer listed. Reuse stored ones so a wallet app isn't asked twice.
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
        } catch {
            Self.log.error("Session key authorization failed: \(String(describing: error), privacy: .public)")
            fail(Self.setupMessage(for: error), address: owner.wallet)
        }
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
        guard owner.type == .depositWallet, let stored = storedSessionKey(for: owner.wallet),
              !stored.needsRenewal() else { return nil }
        return TradingAccount(signer: stored.address, wallet: owner.wallet, type: .depositWallet, signerKind: .sessionKey)
    }

    private func sessionSigner(for account: TradingAccount) throws -> EthereumSigner {
        guard let stored = storedSessionKey(for: account.wallet) else { throw SignerError.noKeyAvailable }
        return try PrivateKeySigner(privateKeyHex: stored.privateKeyHex)
    }

    // MARK: Lookup

    private func lookUpAccount(owner address: String) async -> TradingAccount? {
        let found: PublicProfile?
        do {
            found = try await gamma.publicProfile(address: address)
        } catch {
            fail("Couldn't look up your Polymarket account. Check your connection and try again.", address: nil)
            return nil
        }
        guard let found, let wallet = found.proxyWallet else {
            fail("No Polymarket account uses this wallet. Sign in to Polymarket with it first, or use a Pulse wallet.", address: nil)
            return nil
        }
        guard let type = WalletDerivation.classify(signer: address, wallet: wallet),
              type == .depositWallet || type == .polyGnosisSafe || type == .eoa else {
            fail("This Polymarket account isn't controlled directly by this wallet, so Pulse can't trade it.", address: nil)
            return nil
        }
        profile = found
        return TradingAccount(signer: address, wallet: wallet, type: type)
    }

    // MARK: Pulse wallet setup

    private func setUpDepositWallet(signer: String) async {
        lastError = nil
        var record = (try? secretStore.getCodable(WalletSetup.self, for: WalletSetup.key(signer)))
            ?? WalletSetup(wallet: nil, approved: false)

        guard let derived = record.wallet ?? WalletDerivation.depositWallet(signer: signer) else {
            fail("Couldn't work out this account's trading wallet.", address: nil)
            return
        }
        var account = TradingAccount(signer: signer, wallet: derived, type: .depositWallet)
        self.account = account
        state = .walletOnly(address: account.wallet)

        if !record.approved {
            guard let relayer else {
                fail("Trading isn't set up in this build yet: the Pulse relay server isn't configured.",
                     address: account.wallet)
                return
            }
            do {
                let signingKey = try auth.signer()

                state = .settingUp(.creatingWallet)
                let deployed = try await relayer.isDeployed(depositWallet: account.wallet)
                if !deployed {
                    let id = try await relayer.deployDepositWallet(signer: signer)
                    let tx = try await relayer.waitForConfirmation(id: id)
                    // Trust the relayer's address over the derivation if they
                    // ever disagree, and say so in the log.
                    if let deployed = tx.proxyAddress, deployed.lowercased() != account.wallet.lowercased() {
                        let derivedWallet = account.wallet
                        Self.log.error("Deposit Wallet derived \(derivedWallet, privacy: .public) but deployed \(deployed, privacy: .public)")
                        account = TradingAccount(signer: signer, wallet: deployed, type: .depositWallet)
                        self.account = account
                    }
                }
                record = WalletSetup(wallet: account.wallet, approved: false)
                try? secretStore.setCodable(record, for: WalletSetup.key(signer))

                state = .settingUp(.approving)
                let id = try await relayer.executeBatch(
                    account: account,
                    calls: TradingApprovals.calls,
                    metadata: "Enable trading on Pulse",
                    signer: signingKey
                )
                try await relayer.waitForConfirmation(id: id)
                record = WalletSetup(wallet: account.wallet, approved: true)
                try? secretStore.setCodable(record, for: WalletSetup.key(signer))
            } catch {
                Self.log.error("Wallet setup failed: \(String(describing: error), privacy: .public)")
                fail(Self.setupMessage(for: error), address: account.wallet)
                return
            }
        }

        state = .settingUp(.connectingExchange)
        await connectExchange(account, signer: try? auth.signer(), refreshAllowances: true)
    }

    // MARK: Exchange

    /// Derives (or restores) the CLOB credentials for the account's signer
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
            Self.log.error("CLOB connection failed: \(String(describing: error), privacy: .public)")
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

    /// Whether funds can be withdrawn from inside Pulse.
    ///
    /// A withdrawal is a batch the Deposit Wallet's *owner* signs. Pulse can
    /// get that signature from a Pulse wallet (Privy) or a connected wallet
    /// app. A session key can't withdraw by design, and for imported
    /// accounts Pulse no longer holds the owner key — those withdraw on
    /// polymarket.com.
    var canWithdraw: Bool {
        guard relayer != nil, let account, account.type == .depositWallet else { return false }
        switch source {
        case .privy, .walletApp: return true
        case .importedKey, .none: return false
        }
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
        try await runOwnerBatch([call], metadata: "Withdraw from Pulse", relayer: relayer, account: account)
    }

    /// Redeems a resolved winning position for pUSD.
    ///
    /// Polymarket's AutoRedeemer normally does this by itself (Pulse wallets
    /// approve it during setup); this is the manual fallback. No Face ID:
    /// the money only moves into the user's own wallet.
    func redeem(_ position: Position) async throws {
        guard canWithdraw, let relayer, let account else { throw WithdrawError.unavailable }
        guard position.redeemable,
              let call = ContractCall.redeemPositions(conditionId: position.conditionId, negRisk: position.negativeRisk)
        else { throw WithdrawError.invalid("This position isn't ready to redeem.") }
        try await runOwnerBatch(
            [call], metadata: "Redeem \(position.title ?? "position") on Pulse", relayer: relayer, account: account
        )
    }

    /// Runs a batch the Deposit Wallet's owner signs: Privy for a Pulse
    /// wallet, the wallet app for a connected account.
    private func runOwnerBatch(
        _ calls: [ContractCall], metadata: String, relayer: RelayerClient, account: TradingAccount
    ) async throws {
        let owner: TradingAccount
        let ownerSigner: EthereumSigner
        switch source {
        case .walletApp(let address):
            owner = TradingAccount(signer: address, wallet: account.wallet, type: .depositWallet)
            ownerSigner = WalletAppSigner(address: address, connection: walletConnection)
        default:
            owner = TradingAccount(signer: account.signer, wallet: account.wallet, type: .depositWallet)
            ownerSigner = try auth.signer()
        }
        let id = try await relayer.executeBatch(account: owner, calls: calls, metadata: metadata, signer: ownerSigner)
        try await relayer.waitForConfirmation(id: id)
        try? await clob.updateBalanceAllowance(signatureType: account.type)
        await refreshBalances()
    }

    enum WithdrawError: Error {
        case unavailable
        case invalid(String)

        var message: String {
            switch self {
            case .unavailable: "Withdrawals for this account are made on polymarket.com."
            case .invalid(let reason): reason
            }
        }
    }

    // MARK: Sign out and balances

    /// Leaves the account and removes every key Pulse holds for it.
    ///
    /// A session key deleted here can no longer sign; for wallet-app accounts
    /// `revokeInstantTrading()` also revokes it on-chain.
    func signOut() async {
        try? secretStore.remove(SecretKey.clobCredentials)
        if let wallet = account?.wallet { try? secretStore.remove(SessionKeyStore.key(wallet)) }
        switch source {
        case .walletApp:
            await walletConnection.disconnect()
            await reset()
        case .importedKey:
            OwnerKeyVault.delete()
            try? secretStore.remove(ExistingAccountRecord.key)
            await reset()
        case .none, .privy:
            await auth.signOut()
            await adoptWallet()
        }
    }

    /// The key that signs for the current account.
    private func currentSigner() throws -> EthereumSigner {
        guard let account else { throw SignerError.noKeyAvailable }
        if account.signerKind == .sessionKey { return try sessionSigner(for: account) }
        switch source {
        case .walletApp(let address):
            return WalletAppSigner(address: address, connection: walletConnection)
        case .importedKey(let address):
            return VaultKeySigner(address: address, sealer: sealer)
        case .none, .privy:
            return try auth.signer()
        }
    }

    func refreshBalances() async {
        guard let account else { return }
        portfolioValue = try? await data.portfolioValue(user: account.wallet)
        if profile == nil, isExistingAccount {
            profile = try? await gamma.publicProfile(address: account.wallet)
        }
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
            let signer = try self.currentSigner()
            // The vaulted key already asks for Face ID; don't ask twice.
            let confirm = self.settings.confirmTradesWithFaceID && !(signer is VaultKeySigner)
            return (signer, account, confirm)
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

/// An existing Polymarket account connected by imported key, so it is
/// restored at launch. Holds no secret: a legacy account's key lives in
/// `OwnerKeyVault`, a Deposit Wallet's session key under `SessionKeyStore`.
private struct ExistingAccountRecord: Codable {
    let owner: String
    let wallet: String
    let type: SignatureType
    let ownerKeyInVault: Bool

    static let key = "pulse.existingAccount"
}

/// How far a signer's Deposit Wallet setup got, so it is never repeated.
private struct WalletSetup: Codable {
    let wallet: String?
    let approved: Bool

    static func key(_ signer: String) -> String {
        "pulse.wallet.setup.\(signer.lowercased())"
    }
}

/// CLOB credentials bound to the wallet that derived them.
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
    private(set) var eventIds: Set<String> = []
    private let defaultsKey = "pulse.watchlist.eventIds"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let stored = defaults.array(forKey: defaultsKey) as? [String] {
            eventIds = Set(stored)
        }
    }

    func contains(_ id: String) -> Bool { eventIds.contains(id) }

    func toggle(_ id: String) {
        if eventIds.contains(id) { eventIds.remove(id) } else { eventIds.insert(id) }
        defaults.set(Array(eventIds), forKey: defaultsKey)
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
        self.hasOnboarded = defaults.bool(forKey: "pulse.hasOnboarded")
        self.interests = defaults.stringArray(forKey: "pulse.interests") ?? []
        self.confirmTradesWithFaceID = defaults.bool(forKey: "pulse.confirmTradesWithFaceID")
    }
}

// MARK: - Haptics

/// Haptics for events with real consequences — an order submitted, an order
/// rejected — and for direct manipulation: a pill picked, a chart scrubbed
/// point by point. Never on scroll or on passive updates (a price ticking):
/// those become noise and get the whole app silenced.
@MainActor
enum Haptics {
    static func success(enabled: Bool) {
        #if canImport(UIKit)
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    static func warning(enabled: Bool) {
        #if canImport(UIKit)
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        #endif
    }

    static func error(enabled: Bool) {
        #if canImport(UIKit)
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        #endif
    }

    static func selection(enabled: Bool) {
        #if canImport(UIKit)
        guard enabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    /// A firm tap for committing to a step: Review, Sign & submit.
    static func impact(enabled: Bool) {
        #if canImport(UIKit)
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }
}
