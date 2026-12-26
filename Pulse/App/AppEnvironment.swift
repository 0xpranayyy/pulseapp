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
    let secretStore: any SecretStore

    private(set) var auth: PrivyAuth
    private(set) var session: SessionStore
    private(set) var watchlist: WatchlistStore
    /// Your free daily calls, goals and stickers.
    private(set) var calls: CallJournalStore
    /// Picks made with friends.
    let sides: FriendSidesStore
    /// The Pulse, printed once a day.
    let paper: PaperStore
    private(set) var settings: SettingsStore
    /// Crashes iOS told us about, waiting for a yes before they're sent.
    let crashReports: CrashReports
    /// League names and icons, from Polymarket's `/sports`.
    let leagues: LeagueStore
    /// The onboarding page on screen is drawn dark (the welcome's stories),
    /// so the status bar turns light with it.
    var onboardingIsDark = false
    let trading: TradingService
    /// Prices and trades for combos, and the one being put together.
    let combos: ComboService
    let comboDraft = ComboDraftStore()
    /// Scores heard on market pages, for the lists behind them.
    let scores = LiveScores()
    #if PERPS
    /// Perps prices, and the account's perps money and positions.
    let perps: PerpsStore
    let perpsAccount: PerpsAccountStore
    #endif

    /// Money kept apart from the wallet at Polymarket, which still counts in
    /// every total: what's in Perps, in the builds that have them.
    var separateBalance: Double {
        #if PERPS
        perpsAccount.isReady ? perpsAccount.total : 0
        #else
        0
        #endif
    }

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
        self.leagues = LeagueStore(gamma: self.gamma)

        self.watchlist = WatchlistStore()
        self.calls = CallJournalStore(gamma: self.gamma)
        self.sides = FriendSidesStore(gamma: self.gamma, clob: self.clob)
        self.paper = PaperStore(gamma: self.gamma, data: self.data)
        let settings = SettingsStore()
        self.settings = settings
        self.crashReports = CrashReports(relay: configuration.relayURL)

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
            gamma: self.gamma,
            auth: auth,
            relayer: relayer
        )
        self.session = session

        #if PERPS
        let perps = PerpsStore()
        self.perps = perps
        self.perpsAccount = PerpsAccountStore(session: session, prices: perps)
        #endif

        // `session` is a @MainActor type and therefore Sendable, so the
        // signer closure can safely cross into the TradingService actor.
        self.trading = TradingService(
            clob: self.clob,
            configuration: configuration
        ) {
            try await session.signingContext()
        }
        self.combos = ComboService(authenticator: authenticator) {
            try await MainActor.run {
                guard session.canTrade, let account = session.account else {
                    throw TradingService.TradingError.notAuthenticated
                }
                return account
            }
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
/// **One way in, two kinds of account.** Everyone signs in with email,
/// Apple or Google through Privy. A new user then trades from a Pulse wallet
/// whose owner key Privy holds. Someone who already trades on Polymarket can
/// **link** that account instead, by its exported key: the key is sealed by
/// the Secure Enclave behind Face ID (`OwnerKeyVault`), and the account's own
/// balance, positions, orders and history are what Pulse shows and trades.
/// A recovery phrase is accepted only to find and link such an account: the
/// one account key it chooses is derived on the phone and vaulted like a
/// pasted key, and the phrase itself is never stored.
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

    /// Whose account is being traded.
    enum Source: Equatable {
        case none
        /// A Pulse wallet, owned by the Privy key.
        case pulse
        /// An existing Polymarket account, linked by its exported key.
        case linked(owner: String)
    }

    /// What `inspectKey` found, for the user to confirm before linking.
    struct LinkPreview: Equatable {
        let owner: String
        let wallet: String
        let type: SignatureType
        let profile: PublicProfile?

        /// Deposit Wallets trade through a session key; older Proxy and Safe
        /// accounts sign each order with the vaulted key, behind Face ID.
        var usesSessionKey: Bool { type == .depositWallet }
    }

    private(set) var state: State = .signedOut
    private(set) var source: Source = .none
    /// The linked account's Polymarket profile (name, picture), if it has one.
    private(set) var profile: PublicProfile?
    private(set) var lastError: String?
    /// The account orders are placed for. Set as soon as it is known, before
    /// setup finishes, so its funding address can be shown.
    private(set) var account: TradingAccount?

    /// Spendable pUSD. `nil` means "not yet known" and renders as a dash,
    /// never as $0.
    private(set) var availableBalance: Double?
    private(set) var portfolioValue: Double?

    /// Where Polymarket says this phone is. Orders from a blocked region are
    /// refused by Polymarket, so Pulse doesn't offer them; browsing,
    /// withdrawing and redeeming still work. Unknown (no answer) blocks
    /// nothing: Polymarket checks again when an order arrives.
    private(set) var region: RegionStatus?
    private var regionCheckedAt: Date?
    var regionBlocked: Bool { region?.blocked == true }

    /// Reads cash straight from Polygon, so it shows without CLOB credentials.
    private let chain = ChainBalances()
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

    /// Set while someone who already trades on Polymarket signs in to link
    /// that account: the Pulse wallet isn't set up for them in the meantime.
    var awaitingLink = false

    /// The Privy owner the session last adopted, so the launch-time restore
    /// and the auth-change observer cannot both run setup for it.
    private var adoptedSigner: String?
    /// Keys derived from a recovery phrase while the user picks which
    /// account to link, by owner address. Held only until linking or
    /// cancelling (`forgetPhraseKeys`), never written anywhere, so the
    /// screen never holds a key or the phrase after the lookup.
    private var phraseKeys: [String: String] = [:]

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
        relayer: RelayerClient?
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
    }

    var address: String? { state.address }
    var canTrade: Bool { state.canTrade && !regionBlocked }
    var isSettingUp: Bool { if case .settingUp = state { true } else { false } }
    var hasInstantTrading: Bool { account?.signerKind == .sessionKey }
    var isLinked: Bool { if case .linked = source { true } else { false } }
    /// Each order asks for Face ID: an older linked account, or a linked
    /// Deposit Wallet whose session key couldn't be set up.
    var ordersNeedFaceID: Bool { isLinked && account?.signerKind != .sessionKey }

    // MARK: Launch

    /// Restores the signed-in account.
    func restore() async {
        #if DEBUG
        if DemoAccount.isOn { await enterDemo(); return }
        #endif
        removeRetiredSecrets()
        await auth.restore()
        await adoptWallet()
    }

    #if DEBUG
    /// Signs in to `DemoAccount`'s made-up wallet, ready to trade, for the
    /// screenshot runs. It holds no key: anything that signs fails.
    func enterDemo() async {
        adoptedSigner = DemoAccount.owner
        source = .pulse
        account = TradingAccount(signer: DemoAccount.sessionKey, wallet: DemoAccount.wallet,
                                 type: .depositWallet, signerKind: .sessionKey)
        availableBalance = DemoAccount.cash
        // Placeholder credentials, so open-order requests are built; the demo
        // stub answers them before they leave the phone.
        await authenticator.update(
            credentials: ClobCredentials(apiKey: "demo", secret: "ZGVtby1zZWNyZXQtZGVtby1zZWNyZXQ=", passphrase: "demo"),
            signerAddress: DemoAccount.wallet
        )
        state = .ready(address: DemoAccount.wallet)
    }
    #endif

    /// Records from earlier builds that no current path reads.
    private func removeRetiredSecrets() {
        try? secretStore.remove(SecretKey.legacyWalletPrivateKey)
        try? secretStore.remove("pulse.existingAccount")
    }

    private var linkedRecord: LinkedAccountRecord? {
        try? secretStore.getCodable(LinkedAccountRecord.self, for: LinkedAccountRecord.key)
    }

    /// Brings the session in line with Privy's current wallet.
    ///
    /// Called after sign-in and after sign-out, so the two never drift: a
    /// signed-out Privy must not leave stale exchange credentials behind that
    /// would let the UI believe it can still trade.
    func adoptWallet() async {
        #if DEBUG
        if DemoAccount.isOn { return }
        #endif
        let current = auth.state.address
        // Already adopted (or being adopted): nothing to do. Set before the
        // first await so a concurrent call sees it.
        if let current, current == adoptedSigner { return }
        adoptedSigner = current
        Task { await refreshRegion() }

        guard let signer = current else {
            await reset()
            return
        }
        if let record = linkedRecord, record.pulseUser == signer.lowercased() {
            await restoreLinked(record)
        } else if awaitingLink {
            // Signed in; the account comes from the link step.
            source = .none
            account = nil
            state = .connecting
        } else {
            await setUp(signer: signer)
        }
    }

    /// Runs setup again after a failure.
    func retrySetup() async {
        adoptedSigner = nil
        await adoptWallet()
    }

    private func reset() async {
        await authenticator.update(credentials: nil, signerAddress: nil)
        state = .signedOut
        awaitingLink = false
        source = .none
        profile = nil
        account = nil
        lastError = nil
        availableBalance = nil
        portfolioValue = nil
    }

    // MARK: Setup

    private func setUp(signer: String) async {
        lastError = nil
        source = .pulse
        profile = nil
        var record = (try? secretStore.getCodable(WalletSetup.self, for: WalletSetup.key(signer)))
            ?? WalletSetup(wallet: nil, approved: false)

        guard let derived = record.wallet ?? WalletDerivation.depositWallet(signer: signer) else {
            fail("Couldn’t work out this account’s trading wallet.", address: nil)
            return
        }
        var owner = TradingAccount(signer: signer, wallet: derived, type: .depositWallet)
        self.account = owner
        state = .walletOnly(address: owner.wallet)

        // 1–2. Deploy the wallet and approve the exchange, once.
        if !record.approved {
            guard let relayer else {
                fail("Trading isn’t set up in this build yet: the Pulse relay server isn’t configured.",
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
                        Self.log.error("Deposit Wallet derived \(derivedWallet, privacy: .private) but deployed \(deployed, privacy: .private)")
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
                Self.log.error("Wallet setup failed: \(String(describing: type(of: error)), privacy: .private)")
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
                Self.log.error("Session key authorization failed: \(String(describing: type(of: error)), privacy: .private)")
            }
        }

        // 4. Fallback: the Privy owner signs orders.
        self.account = owner
        state = .settingUp(.connectingExchange)
        await connectExchange(owner, signer: try? auth.signer(), refreshAllowances: true)
    }

    // MARK: Linked Polymarket account

    /// Checks a pasted key and finds the Polymarket account it owns, without
    /// linking anything or keeping the key.
    func inspectKey(_ input: String) async throws -> LinkPreview {
        if Self.looksLikeRecoveryPhrase(input) { throw LinkError.recoveryPhrase }
        return try await preview(forKey: Self.normalizedKey(input))
    }

    private func preview(forKey hex: String) async throws -> LinkPreview {
        let signer = try PrivateKeySigner(privateKeyHex: hex)
        let owner = try await signer.address
        guard let profile = try await gamma.publicProfile(address: owner), let wallet = profile.proxyWallet else {
            throw LinkError.noAccount
        }
        guard let type = WalletDerivation.classify(signer: owner, wallet: wallet) else {
            throw LinkError.notOwner
        }
        return LinkPreview(owner: owner, wallet: wallet, type: type, profile: profile)
    }

    /// How many accounts of a recovery phrase are searched: wallet apps put
    /// a user's accounts at the first few indexes.
    nonisolated static let phraseAccountsSearched: UInt32 = 10

    /// Finds the Polymarket accounts a recovery phrase holds.
    ///
    /// The phrase is checked (words and checksum), turned into a seed on a
    /// background task, and the first ten accounts of the standard Ethereum
    /// path are derived and looked up together. Only the keys of accounts
    /// that own a Polymarket wallet are kept, in memory, for `linkPhraseAccount`;
    /// the seed and every other key are wiped before this returns.
    func inspectPhrase(words: [String], passphrase: String) async throws -> [LinkPreview] {
        forgetPhraseKeys()
        if let problem = Mnemonic.problem(with: words) { throw LinkError.phrase(problem) }
        let count = Self.phraseAccountsSearched
        let keys: [String] = try await Task.detached(priority: .userInitiated) {
            var seed = try Mnemonic.seed(words: words, passphrase: passphrase)
            defer { Mnemonic.wipe(&seed) }
            return try (0..<count).map { index in
                var key = try Mnemonic.ethereumPrivateKey(seed: seed, account: index)
                defer { Mnemonic.wipe(&key) }
                return "0x" + key.map { String(format: "%02x", $0) }.joined()
            }
        }.value

        var lookupFailed = false
        var found: [(Int, LinkPreview)] = []
        struct Lookup: Sendable { var preview: LinkPreview?; var failed = false }
        let lookups: [Lookup] = await concurrentMap(keys) { [weak self] hex in
            do {
                return Lookup(preview: try await self?.preview(forKey: hex))
            } catch is LinkError {
                return Lookup()
            } catch {
                return Lookup(failed: true)
            }
        }
        for (i, lookup) in lookups.enumerated() {
            if let preview = lookup.preview { found.append((i, preview)) }
            if lookup.failed { lookupFailed = true }
        }
        found.sort { $0.0 < $1.0 }
        // Offline is not "no account": say so instead.
        guard !found.isEmpty else { throw lookupFailed ? LinkError.lookupFailed : LinkError.noPhraseAccount }
        for (i, preview) in found { phraseKeys[preview.owner.lowercased()] = keys[i] }
        return found.map(\.1)
    }

    /// Links one of the accounts `inspectPhrase` found.
    func linkPhraseAccount(_ preview: LinkPreview) async {
        guard let hex = phraseKeys[preview.owner.lowercased()] else {
            lastError = "Enter your recovery phrase again."
            return
        }
        forgetPhraseKeys()
        await linkAccount(key: hex, preview: preview)
    }

    /// Drops every key derived from a phrase.
    func forgetPhraseKeys() { phraseKeys.removeAll() }

    /// Links the account a pasted key owns to the signed-in Pulse user.
    ///
    /// The key goes into the vault first (sealed, behind Face ID); the copy
    /// in hand is used once to set things up and then dropped. A Deposit
    /// Wallet authorizes a trade-only session key, so orders need no prompt.
    func linkAccount(key input: String, preview: LinkPreview) async {
        lastError = nil
        guard let pulseUser = auth.state.address else {
            lastError = "Sign in to Pulse first, then link your Polymarket account."
            return
        }
        if Self.looksLikeRecoveryPhrase(input) { lastError = LinkError.recoveryPhrase.message; return }
        let hex = Self.normalizedKey(input)
        guard let ownerSigner = try? PrivateKeySigner(privateKeyHex: hex),
              (try? await ownerSigner.address)?.lowercased() == preview.owner.lowercased() else {
            lastError = LinkError.invalidKey.message
            return
        }
        do {
            try OwnerKeyVault.store(privateKeyHex: hex, sealer: sealer)
        } catch {
            lastError = "Couldn’t store your key securely. Make sure this iPhone has a passcode and Face ID set up."
            return
        }
        let record = LinkedAccountRecord(
            pulseUser: pulseUser.lowercased(), owner: preview.owner, wallet: preview.wallet, type: preview.type
        )
        try? secretStore.setCodable(record, for: LinkedAccountRecord.key)
        try? secretStore.remove(SecretKey.clobCredentials)

        awaitingLink = false
        source = .linked(owner: preview.owner)
        profile = preview.profile
        let owner = record.ownerAccount
        account = owner
        state = .connecting
        await connectLinked(owner, ownerSigner: ownerSigner, mayAuthorize: true)
    }

    /// Restores a linked account at launch: its session key if it has a
    /// live one, otherwise the vaulted owner key.
    private func restoreLinked(_ record: LinkedAccountRecord) async {
        lastError = nil
        source = .linked(owner: record.owner)
        let owner = record.ownerAccount
        account = owner
        state = .connecting
        Task { [gamma] in
            let found = try? await gamma.publicProfile(address: record.owner)
            await MainActor.run { self.profile = found }
        }
        // Renewing a session key needs the owner's signature, which means a
        // Face ID prompt; only ask when there is no usable key at all.
        await connectLinked(owner, ownerSigner: VaultKeySigner(address: record.owner, sealer: sealer),
                            mayAuthorize: storedSessionKey(for: owner.wallet) == nil)
    }

    private func connectLinked(_ owner: TradingAccount, ownerSigner: EthereumSigner, mayAuthorize: Bool) async {
        if owner.type == .depositWallet {
            if let session = sessionAccount(for: owner) {
                account = session
                state = .settingUp(.connectingExchange)
                await connectExchange(session, signer: try? sessionSigner(for: session), refreshAllowances: false)
                return
            }
            if mayAuthorize, relayer != nil {
                do {
                    try await authorizeSessionKey(owner: owner, ownerSigner: ownerSigner)
                    return
                } catch {
                    Self.log.error("Linked session key failed: \(String(describing: type(of: error)), privacy: .private)")
                }
            }
        }
        // Older accounts, or no session key: the owner key signs orders,
        // read from the vault with Face ID each time.
        account = owner
        state = .settingUp(.connectingExchange)
        await connectExchange(owner, signer: ownerSigner, refreshAllowances: false)
    }

    /// Looks up the Polymarket profile (name, photo) of the account in use,
    /// when there isn't one yet, so a Pulse wallet that has a profile on
    /// polymarket.com gets its photo too. Quiet on failure.
    func loadProfileIfNeeded() async {
        guard profile == nil, let account else { return }
        let owner = account.signerKind == .owner ? account.signer : auth.state.address
        for address in [owner, account.wallet].compactMap({ $0 }) {
            if let found = try? await gamma.publicProfile(address: address) {
                guard self.account?.wallet == account.wallet, profile == nil else { return }
                profile = found
                return
            }
        }
    }

    /// Gives up on linking during onboarding: set up a Pulse wallet instead.
    func cancelLink() async {
        guard awaitingLink else { return }
        awaitingLink = false
        adoptedSigner = nil
        await adoptWallet()
    }

    /// Unlinks the Polymarket account and goes back to the Pulse wallet.
    func unlinkAccount() async {
        #if PERPS
        await revokePerpsKey()
        #endif
        await revokeSessionKey()
        forgetLinkedAccount()
        adoptedSigner = nil
        await adoptWallet()
    }

    private func forgetLinkedAccount() {
        forgetPhraseKeys()
        if let wallet = linkedRecord?.wallet { try? secretStore.remove(SessionKeyStore.key(wallet)) }
        try? secretStore.remove(LinkedAccountRecord.key)
        try? secretStore.remove(SecretKey.clobCredentials)
        OwnerKeyVault.delete()
        profile = nil
    }

    /// Twelve or more words: a recovery phrase, which Pulse never accepts.
    static func looksLikeRecoveryPhrase(_ input: String) -> Bool {
        input.split(whereSeparator: { $0.isWhitespace }).count >= 12
    }

    private static func normalizedKey(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("0x") || trimmed.hasPrefix("0X") ? trimmed : "0x" + trimmed
    }

    enum LinkError: Error {
        case invalidKey, noAccount, notOwner, recoveryPhrase, noPhraseAccount, lookupFailed
        case phrase(Mnemonic.Problem)

        var message: String {
            switch self {
            case .recoveryPhrase: "That’s a recovery phrase. Choose Recovery phrase above to use it."
            case .lookupFailed: "Couldn’t look up your accounts. Check your connection and try again."
            case .noPhraseAccount: "None of the first \(SessionStore.phraseAccountsSearched) accounts of this phrase has a Polymarket account. If you set a passphrase in your wallet app, add it under Advanced."
            case .phrase(.wordCount(let n)): "A recovery phrase is 12, 15, 18, 21 or 24 words. This has \(n)."
            case .phrase(.unknownWords(let at)): at.count == 1
                ? "Word \(at[0] + 1) isn’t a recovery phrase word. Check its spelling."
                : "Words \(at.map { String($0 + 1) }.joined(separator: ", ")) aren’t recovery phrase words. Check their spelling."
            case .phrase(.checksum): "Every word is real, but they don’t form a phrase. One may be wrong or out of order."
            case .invalidKey: "That isn’t a valid private key. It’s 64 characters, optionally starting with 0x."
            case .noAccount: "No Polymarket account uses this key."
            case .notOwner: "This key doesn’t directly own a Polymarket account wallet, so Pulse can’t trade it."
            }
        }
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

    /// The account as its owner, whichever key signs orders: the linked
    /// account's own key, or the Pulse wallet's Privy key.
    private var ownerAccount: TradingAccount? {
        if case .linked = source { return linkedRecord?.ownerAccount }
        guard let owner = adoptedSigner, let account else { return nil }
        return TradingAccount(signer: owner, wallet: account.wallet, type: .depositWallet)
    }

    /// Signs as the owner: the vaulted key (Face ID) or Privy.
    private func ownerSigner() throws -> EthereumSigner {
        if case .linked(let owner) = source { return VaultKeySigner(address: owner, sealer: sealer) }
        return try auth.signer()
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
            healApprovalsInBackground()
        } catch {
            Self.log.error("Exchange connection failed: \(String(describing: type(of: error)), privacy: .private)")
            fail((error as? APIError)?.userMessage ?? "Couldn’t connect this account to Polymarket.",
                 address: account.wallet)
            // Trading isn't connected, but the money is still there: show it.
            await refreshBalances()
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
            "Polymarket couldn’t complete that step. Try again."
        case let api as APIError:
            api.userMessage
        case let signer as SignerError:
            switch signer {
            case .blocked(let reason): reason
            case .cancelled: "Signing was cancelled."
            default: "Your key couldn’t sign that. Try again."
            }
        default:
            "Something went wrong. Try again."
        }
    }

    // MARK: Withdraw

    /// Whether funds can be withdrawn from inside Pulse: a batch the Deposit
    /// Wallet's Privy owner signs, sent through the relay.
    var canWithdraw: Bool {
        relayer != nil && ownerAccount?.type == .depositWallet
    }

    /// Why Withdraw isn't offered, when it isn't.
    var withdrawUnavailableReason: String? {
        guard !canWithdraw else { return nil }
        if let owner = ownerAccount, owner.type != .depositWallet {
            return "This is an older Polymarket account type. Withdraw from it on polymarket.com."
        }
        return WithdrawError.unavailable.message
    }

    /// Sends pUSD from the trading wallet to `recipient` on Polygon.
    ///
    /// Always asks for Face ID (or the passcode) first, whatever the trade
    /// setting: moving money out is the one action that must never happen
    /// from an unlocked phone left on a table.
    /// What a finished withdrawal left behind, for its receipt.
    struct WithdrawalReceipt: Equatable {
        let amount: Double
        let recipient: String
        let from: String
        let transactionHash: String?
        let relayId: String?
        let date: Date
    }

    @discardableResult
    func withdraw(dollars: Double, to recipient: String) async throws -> WithdrawalReceipt {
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
            throw WithdrawError.invalid("That’s more than the \(Format.currency(available)) available.")
        }

        // A linked account's key is read with Face ID anyway; don't ask twice.
        if !isLinked { try await Self.confirmWithDeviceOwner(reason: "Confirm your withdrawal") }
        guard self.account == account else { throw WithdrawError.unavailable }
        let to = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
        let tx = try await runOwnerBatch([call], metadata: "Withdraw from Pulse", relayer: relayer)
        return WithdrawalReceipt(
            amount: dollars, recipient: EthereumAddress.checksummed(to), from: account.wallet,
            transactionHash: tx.transactionHash, relayId: tx.transactionID, date: Date()
        )
    }

    func redemptionMode(wallet: String) async throws -> AutoRedemption {
        guard wallet == address else { throw WithdrawError.unavailable }
        return try await chain.autoRedemption(holder: wallet)
    }

    func setAutoRedemption(_ enabled: Bool, wallet: String) async throws {
        let calls = AutoRedemption.approvals(enabled: enabled)
        guard canWithdraw, let relayer, calls.count == 2, wallet == address,
              ownerAccount?.wallet == wallet else { throw WithdrawError.unavailable }
        if !isLinked { try await Self.confirmWithDeviceOwner(reason: "Change automatic redemption") }
        guard wallet == address, ownerAccount?.wallet == wallet else { throw WithdrawError.unavailable }
        try await runOwnerBatch(calls, metadata: enabled ? "Enable automatic redemption" : "Disable automatic redemption",
                                relayer: relayer)
    }

    /// Manual collection remains available even when the operator is approved.
    func redeem(_ position: Position) async throws {
        guard canWithdraw, let relayer, let wallet = account?.wallet,
              wallet.lowercased() == position.proxyWallet.lowercased() else {
            throw WithdrawError.invalid("Check that the account holding this position is connected.")
        }
        guard position.redeemable, position.currentSize > 0, position.currentValue > 0,
              let route = RedemptionRoute(conditionId: position.conditionId, tokenId: position.tokenId,
                                          outcomeIndex: position.outcomeIndex)
        else { throw WithdrawError.invalid("This position isn’t ready to redeem.") }
        let call: ContractCall
        switch route {
        case .ctf:
            guard let adapter = ContractCall.redeemPositions(conditionId: position.conditionId,
                                                             negRisk: position.negativeRisk) else {
                throw WithdrawError.invalid("Couldn’t verify the market condition.")
            }
            call = adapter
        case .router:
            let balance = try await chain.positionBalance(holder: wallet, tokenId: position.tokenId)
            guard let redemption = route.routerCall(balance: balance) else {
                throw WithdrawError.invalid("No shares left to redeem. Refresh your portfolio to check the balance.")
            }
            call = redemption
        }
        guard account?.wallet == wallet else { throw WithdrawError.invalid("Account changed. Refresh your portfolio.") }
        try await runOwnerBatch(
            [call], metadata: "Redeem \(position.title ?? "position") on Pulse", relayer: relayer
        )
    }

    /// Collects a combo that has settled. Combos pay out through the same
    /// contract as Polymarket's newer markets.
    func redeem(_ combo: ComboPosition) async throws {
        guard canWithdraw, let relayer, let wallet = account?.wallet,
              wallet.lowercased() == combo.wallet.lowercased() else {
            throw WithdrawError.invalid("Check that the account holding this combo is connected.")
        }
        guard combo.redeemable, combo.shares > 0,
              let route = RedemptionRoute(conditionId: combo.conditionId, tokenId: combo.positionId,
                                          outcomeIndex: combo.outcomeIndex), case .router = route
        else { throw WithdrawError.invalid("This combo isn’t ready to redeem.") }
        let balance = try await chain.positionBalance(holder: wallet, tokenId: combo.positionId)
        guard let call = route.routerCall(balance: balance) else {
            throw WithdrawError.invalid("No shares left to redeem. Refresh your portfolio to check the balance.")
        }
        guard account?.wallet == wallet else { throw WithdrawError.invalid("Account changed. Refresh your portfolio.") }
        try await runOwnerBatch([call], metadata: "Redeem a combo on Pulse", relayer: relayer)
    }

    #if PERPS
    // MARK: Perps

    /// The address Polymarket files this account's perps under: its own
    /// signer, not the wallet that holds its cash.
    var perpsOwner: String? {
        guard let owner = ownerAccount, owner.type == .depositWallet else { return nil }
        return owner.signer
    }

    /// The perps trading key on this phone, if one is stored and in date.
    var perpsKey: PerpCredentials? {
        guard let owner = perpsOwner,
              let key = try? secretStore.getSealed(PerpCredentials.self, for: PerpsKeyStore.key(owner), sealer: sealer),
              key.expires > Date() else { return nil }
        return key
    }

    /// Approves a new trading key for the week. Silent for a Pulse wallet;
    /// one Face ID for a linked account.
    @discardableResult
    func authorizePerps() async throws -> PerpCredentials {
        guard let owner = perpsOwner else { throw PerpProblem.notReady }
        let old = perpsKey
        let signer = try ownerSigner()
        var key = try await PerpsTradingService.authorize(owner: owner, signer: signer)
        guard perpsOwner == owner else { throw PerpProblem.notReady }
        key.pulseFee = old?.pulseFee
        try secretStore.setSealed(key, for: PerpsKeyStore.key(owner), sealer: sealer)
        // A Pulse wallet signs without asking, so the old one can go too.
        if let old, !isLinked { try? await PerpsTradingService.revoke(old, signer: signer) }
        return key
    }

    /// Has the account sign for Pulse's fee as it was shown, if it hasn't.
    func approvePerpsFee(_ fee: PerpBuilderFee?) async throws {
        guard let owner = perpsOwner, var key = perpsKey else { throw PerpProblem.notReady }
        guard key.pulseFee != fee else { return }
        if let fee { try await PerpsTradingService.approve(fee, credentials: key, signer: try ownerSigner()) }
        guard perpsOwner == owner else { throw PerpProblem.notReady }
        key.pulseFee = fee
        try secretStore.setSealed(key, for: PerpsKeyStore.key(owner), sealer: sealer)
    }

    func forgetPerpsKey() {
        if let owner = perpsOwner { try? secretStore.remove(PerpsKeyStore.key(owner)) }
    }

    /// Moves cash from the wallet into Perps.
    func depositToPerps(dollars: Double) async throws {
        guard canWithdraw, let relayer, let owner = perpsOwner,
              let calls = PerpsTradingService.depositCalls(dollars: dollars, owner: owner) else { throw WithdrawError.unavailable }
        if let available = availableBalance, dollars > available + 0.000_001 {
            throw WithdrawError.invalid("That’s more than the \(Format.currency(available)) in your wallet.")
        }
        try await runOwnerBatch(calls, metadata: "Move money to Perps on Pulse", relayer: relayer)
    }

    /// Brings money back from Perps to the account's own wallet.
    func withdrawFromPerps(dollars: Double) async throws {
        guard let owner = perpsOwner, let wallet = account?.wallet else { throw PerpProblem.notReady }
        try await PerpsTradingService.withdraw(dollars: dollars, owner: owner, wallet: wallet, signer: try ownerSigner())
    }

    /// Face ID before a perps order, if the person asked for it on orders.
    func confirmPerpsOrder() async throws {
        guard settings.confirmTradesWithFaceID else { return }
        try await Self.confirmWithDeviceOwner(reason: "Confirm your order")
    }

    private func revokePerpsKey() async {
        guard let key = perpsKey else { return }
        if !isLinked, let signer = try? ownerSigner() { try? await PerpsTradingService.revoke(key, signer: signer) }
        forgetPerpsKey()
    }
    #endif

    // MARK: Trading repair

    enum TradingRepair: Equatable {
        /// The exchange's copy of the wallet was refreshed; nothing else was
        /// missing. Worth one more try.
        case refreshed
        /// Missing approvals were granted on-chain. Worth one more try.
        case approved
        /// Couldn't be fixed from here; the reason says what to do.
        case failed(String)
    }

    /// Puts right what makes the exchange answer "not enough balance /
    /// allowance": refreshes its copy of the wallet, then grants any trading
    /// approval the wallet is missing, read on-chain (a Deposit Wallet's
    /// owner signs; for a linked account that is a Face ID prompt).
    func repairTrading() async -> TradingRepair {
        guard let account, let owner = ownerAccount else {
            return .failed("Sign in to trade.")
        }
        try? await clob.updateBalanceAllowance(signatureType: account.type)
        guard owner.type == .depositWallet else {
            // Older Proxy and Safe wallets approve through polymarket.com.
            return .refreshed
        }
        guard let missing = await chain.missingApprovals(wallet: owner.wallet) else {
            return .refreshed
        }
        guard !missing.isEmpty else { return .refreshed }
        guard let relayer else {
            return .failed("This wallet needs its trading approvals, and the Pulse relay isn’t reachable. Try again shortly.")
        }
        do {
            try await runOwnerBatch(missing, metadata: "Turn on trading on Pulse", relayer: relayer)
            if source == .pulse {
                try? secretStore.setCodable(WalletSetup(wallet: owner.wallet, approved: true),
                                            for: WalletSetup.key(owner.signer))
            }
            return .approved
        } catch {
            Self.log.error("Approval repair failed: \(String(describing: type(of: error)), privacy: .public): \(String(describing: error), privacy: .private)")
            return .failed(Self.setupMessage(for: error))
        }
    }

    /// Checks a Pulse wallet's approvals in the background once it is ready,
    /// so a wallet set up before an exchange was added gets it without a
    /// failed order first. Pulse wallets only: the Privy owner signs
    /// silently, where a linked account would need Face ID.
    private func healApprovalsInBackground() {
        guard source == .pulse, relayer != nil, let owner = ownerAccount, owner.type == .depositWallet else { return }
        Task { [weak self, chain] in
            guard let missing = await chain.missingApprovals(wallet: owner.wallet), !missing.isEmpty else { return }
            _ = await self?.repairTrading()
        }
    }

    /// Runs a batch the Deposit Wallet's Privy owner signs. A session key
    /// can't, by design.
    @discardableResult
    private func runOwnerBatch(_ calls: [ContractCall], metadata: String,
                               relayer: RelayerClient) async throws -> RelayerClient.Transaction {
        guard let owner = ownerAccount, let account, owner.wallet == account.wallet,
              owner.type == .depositWallet, address == account.wallet else { throw WithdrawError.unavailable }
        let id = try await relayer.executeBatch(account: owner, calls: calls, metadata: metadata, signer: try ownerSigner())
        let tx = try await relayer.waitForConfirmation(id: id)
        guard self.account == account else { return tx }
        try? await clob.updateBalanceAllowance(signatureType: account.type)
        await refreshBalances()
        return tx
    }

    enum WithdrawError: Error {
        case unavailable
        case invalid(String)

        var message: String {
            switch self {
            case .unavailable: "Withdrawals need the Pulse relay server, which isn’t reachable right now."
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
        #if PERPS
        await revokePerpsKey()
        #endif
        await revokeSessionKey()
        try? secretStore.remove(SecretKey.clobCredentials)
        if let wallet = account?.wallet { try? secretStore.remove(SessionKeyStore.key(wallet)) }
        forgetLinkedAccount()
        await auth.signOut()
        await adoptWallet()
    }

    /// Asks Polymarket whether it takes orders from here, at most every ten
    /// minutes unless forced.
    func refreshRegion(force: Bool = false) async {
        #if DEBUG
        // The capture machines sit where Polymarket refuses orders; the demo
        // shows the screens as a customer where it accepts them would.
        if DemoAccount.isOn { return }
        #endif
        if !force, let at = regionCheckedAt, Date().timeIntervalSince(at) < 600 { return }
        guard let status = try? await Geoblock.check() else { return }
        region = status
        regionCheckedAt = Date()
    }

    enum DeleteAccountError: Error {
        case unavailable
        case failed

        var message: String {
            switch self {
            case .unavailable:
                "Account deletion isn’t available right now. Email support@pulseswipe.online and we’ll delete it for you."
            case .failed:
                "Your account couldn’t be deleted. Check your connection and try again, or email support@pulseswipe.online."
            }
        }
    }

    /// Deletes the Pulse account: the session key is switched off, Privy
    /// deletes the login and the wallet it holds, and every key and record
    /// on this iPhone is removed. A linked Polymarket account itself is
    /// untouched; only Pulse's copy of its key goes. Irreversible: whatever
    /// is still in a Pulse wallet can't be recovered afterwards.
    func deleteAccount() async throws {
        guard let relayer, auth.state.address != nil else { throw DeleteAccountError.unavailable }
        try await Self.confirmWithDeviceOwner(reason: "Delete your Pulse account")
        #if PERPS
        await revokePerpsKey()
        #endif
        await revokeSessionKey()
        do {
            try await relayer.deleteAccount()
        } catch let APIError.http(status, _) where status == 503 {
            throw DeleteAccountError.unavailable
        } catch {
            Self.log.error("Account deletion failed: \(String(describing: type(of: error)), privacy: .private)")
            throw DeleteAccountError.failed
        }
        try? secretStore.remove(SecretKey.clobCredentials)
        if let wallet = account?.wallet { try? secretStore.remove(SessionKeyStore.key(wallet)) }
        forgetLinkedAccount()
        await auth.signOut()
        await adoptWallet()
    }

    /// Switches the session key off on-chain, best effort, signed by the
    /// owner (for a linked account that is a Face ID prompt).
    private func revokeSessionKey() async {
        guard let account, account.signerKind == .sessionKey,
              let relayer, let owner = ownerAccount, let signer = try? ownerSigner() else { return }
        do {
            try await relayer.revokeSessionSigner(owner: owner, ownerSigner: signer, sessionSigner: account.signer)
        } catch {
            Self.log.error("Session key revocation failed: \(String(describing: type(of: error)), privacy: .private)")
        }
    }

    /// The key that signs orders for the current account.
    private func currentSigner() throws -> EthereumSigner {
        guard let account else { throw SignerError.noKeyAvailable }
        if account.signerKind == .sessionKey { return try sessionSigner(for: account) }
        return try ownerSigner()
    }

    /// Cash and positions value for the account in use.
    ///
    /// Cash is the pUSD in the account's wallet, read on-chain: the same
    /// number polymarket.com shows, and known even while trading is being
    /// set up or after setup failed. The exchange's own figure is the
    /// fallback when no Polygon node answers. A failed read keeps the last
    /// known value rather than dropping to a dash.
    func refreshBalances() async {
        guard let account else { return }
        #if DEBUG
        if DemoAccount.isOn {
            availableBalance = DemoAccount.cash
            if let value = try? await data.portfolioValue(user: account.wallet) { portfolioValue = value }
            return
        }
        #endif
        let wallet = account.wallet
        async let onChain = try? chain.collateral(of: wallet)
        async let value = try? data.portfolioValue(user: wallet)
        var cash = await onChain
        let positions = await value
        if cash == nil, canTrade {
            cash = try? await clob.collateralBalance(signatureType: account.type)
        }
        // The account may have changed while this was in flight.
        guard self.account?.wallet == wallet else { return }
        if let cash { availableBalance = cash }
        if let positions { portfolioValue = positions }
    }

    /// Supplies the signer and account to `TradingService` at submission time.
    nonisolated func signingContext() async throws
        -> (signer: EthereumSigner, account: TradingAccount) {
        let (signer, account, confirm) = try await MainActor.run {
            guard self.canTrade, let account = self.account else {
                throw TradingService.TradingError.notAuthenticated
            }
            // A vaulted key asks for Face ID itself when it signs.
            return (try self.currentSigner(), account, self.settings.confirmTradesWithFaceID && !self.ordersNeedFaceID)
        }
        if confirm { try await Self.confirmWithDeviceOwner(reason: "Confirm your order") }
        return (signer, account)
    }

    /// Face ID, Touch ID or the passcode, before money moves.
    nonisolated private static func confirmWithDeviceOwner(reason: String) async throws {
        let context = LAContext()
        do {
            let passed = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            guard passed else { throw SignerError.cancelled }
        } catch let error as LAError where error.code == .userCancel || error.code == .appCancel || error.code == .systemCancel {
            throw SignerError.cancelled
        }
    }
}

/// Where a wallet's session key is kept.
private enum SessionKeyStore {
    static func key(_ wallet: String) -> String { "pulse.session.\(wallet.lowercased())" }
}

#if PERPS
/// Where an owner's perps trading key is kept.
private enum PerpsKeyStore {
    static func key(_ owner: String) -> String { "pulse.perps.\(owner.lowercased())" }
}
#endif

/// A Polymarket account linked to a Pulse user, restored at launch. Holds no
/// secret: the owner key lives in `OwnerKeyVault`, a session key under
/// `SessionKeyStore`. Bound to the Pulse user who linked it, so another
/// sign-in on this phone never inherits it.
private struct LinkedAccountRecord: Codable {
    let pulseUser: String
    let owner: String
    let wallet: String
    let type: SignatureType

    var ownerAccount: TradingAccount { TradingAccount(signer: owner, wallet: wallet, type: type) }

    static let key = "pulse.linkedAccount"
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

    struct Removal: Identifiable {
        let id = UUID()
        let eventID: String
        let position: Int
    }

    @discardableResult
    func toggle(_ id: String) -> Removal? {
        if let position = orderedIds.firstIndex(of: id) {
            eventIds.remove(id)
            orderedIds.remove(at: position)
            defaults.set(orderedIds, forKey: defaultsKey)
            return Removal(eventID: id, position: position)
        }
        insert(id, at: 0)
        return nil
    }

    func restore(_ removal: Removal) {
        insert(removal.eventID, at: removal.position)
    }

    private func insert(_ id: String, at index: Int) {
        guard eventIds.insert(id).inserted else { return }
        orderedIds.insert(id, at: min(index, orderedIds.count))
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

    /// Pip, the mascot, in empty states, results and the daily call. Off
    /// shows the plain Pulse mark instead.
    var showsPip: Bool {
        didSet { defaults.set(showsPip, forKey: "pulse.showsPip") }
    }

    /// Sound effects: today only the receipt printer. They also follow the
    /// phone's silent switch.
    var soundsEnabled: Bool {
        didSet { defaults.set(soundsEnabled, forKey: "pulse.sounds") }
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

    /// Each account's chosen picture (`AvatarChoice.stored`), by address.
    private(set) var avatarChoices: [String: String] {
        didSet { defaults.set(avatarChoices, forKey: "pulse.avatars") }
    }

    /// The picture an account shows: what it chose, else its Polymarket
    /// photo if it has one, else its first pattern.
    func avatarChoice(for address: String, hasPhoto: Bool) -> AvatarChoice {
        let chosen = AvatarChoice(stored: avatarChoices[address.lowercased()])
        if chosen == .photo && !hasPhoto { return .pattern(0) }
        return chosen ?? (hasPhoto ? .photo : .pattern(0))
    }

    func setAvatarChoice(_ choice: AvatarChoice, for address: String) {
        avatarChoices[address.lowercased()] = choice.stored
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
        self.showsPip = defaults.object(forKey: "pulse.showsPip") as? Bool ?? true
        self.soundsEnabled = defaults.object(forKey: "pulse.sounds") as? Bool ?? true
        self.oddsFormat = defaults.string(forKey: "pulse.oddsFormat").flatMap(OddsFormat.init(rawValue:)) ?? .percent
        self.hasOnboarded = defaults.bool(forKey: "pulse.hasOnboarded")
        self.interests = defaults.stringArray(forKey: "pulse.interests") ?? []
        self.confirmTradesWithFaceID = defaults.bool(forKey: "pulse.confirmTradesWithFaceID")
        self.avatarChoices = defaults.dictionary(forKey: "pulse.avatars") as? [String: String] ?? [:]
        // Screenshot runs (Debug only) show onboarding or skip it, whatever
        // was stored. Set here, so `didSet` doesn't save it.
        if let screen = ScreenshotRoute.current {
            self.hasOnboarded = !screen.hasPrefix("onboarding")
        }
    }
}
