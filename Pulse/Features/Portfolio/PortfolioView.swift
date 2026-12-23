import SwiftUI
import Observation
import PulseCore

@MainActor
@Observable
final class PortfolioViewModel {
    private(set) var portfolio: Portfolio = .empty
    private(set) var isLoading = false
    private(set) var problem: ScreenProblem?
    var errorMessage: String? { problem?.message }
    private(set) var hasLoadedOnce = false
    /// The filter the positions on screen were loaded for.
    private(set) var loadedFilter: PositionStatus?
    /// Bumped by every load, so a slow response for an old filter can't
    /// overwrite a newer one.
    private var generation = 0
    private(set) var loadedAddress: String?

    var statusFilter: PositionStatus = .open {
        didSet {
            guard statusFilter != oldValue else { return }
            Task { await load(force: true) }
        }
    }

    /// The account's open positions, for the summary at the top. Kept
    /// apart from `portfolio`, which follows the filter: switching to Lost
    /// must not turn the headline into "-100% all time".
    private(set) var summary: Portfolio = .empty
    private var hasSummary = false
    /// Winnings waiting to be redeemed, so the banner shows from any filter.
    private(set) var redeemableValue: Double = 0

    private let data: DataService
    private let clob: ClobService
    private let session: SessionStore
    /// Live order-book prices for the open positions, by token id. The Data
    /// API marks positions up to a minute late; these keep value and P&L on
    /// the same price the market page shows.
    private var livePrices: [String: Double] = [:]

    init(data: DataService, clob: ClobService, session: SessionStore) {
        self.data = data
        self.clob = clob
        self.session = session
    }

    /// Re-marks open positions at the order book's current prices. Rows
    /// only redraw when a price actually moved.
    func refreshPrices() async {
        guard loadedFilter == .open || loadedFilter == .mergeable else { return }
        let tokens = portfolio.positions
            .filter { !$0.redeemable && $0.currentSize > 0 }
            .map(\.tokenId)
        guard !tokens.isEmpty else { return }
        let current = generation
        let quotes = await clob.quotes(tokenIds: tokens)
        guard current == generation, !quotes.isEmpty else { return }
        livePrices.merge(quotes) { _, new in new }
        let next = portfolio.repriced(quotes)
        if next != portfolio { portfolio = next }
        if loadedFilter == .open, summary != portfolio { summary = portfolio }
    }

    /// Up to five pages of one status: a portfolio screen doesn't need
    /// thousands of rows, and unbounded paging on a long history would stall.
    private func fetch(_ status: PositionStatus, user: String) async throws -> [Position] {
        var collected: [Position] = []
        var cursor: String?
        for _ in 0..<5 {
            let page = try await data.positions(user: user, status: status, limit: 100, cursor: cursor)
            collected.append(contentsOf: page.items)
            guard page.hasMore, let next = page.nextCursor else { break }
            cursor = next
        }
        return collected
    }

    func load(force: Bool = false) async {
        if loadedAddress != session.address {
            generation += 1
            loadedAddress = session.address
            portfolio = .empty
            summary = .empty
            hasSummary = false
            redeemableValue = 0
            livePrices = [:]
            loadedFilter = nil
            hasLoadedOnce = false
            isLoading = false
            problem = nil
        }
        guard let address = session.address else {
            portfolio = .empty
            hasLoadedOnce = true
            return
        }
        // A forced load (a new filter, pull-to-refresh) supersedes one in
        // flight instead of being dropped.
        guard force || (!isLoading && !hasLoadedOnce) else { return }

        generation += 1
        let current = generation
        let filter = statusFilter
        isLoading = true
        problem = nil
        defer {
            if current == generation {
                isLoading = false
                hasLoadedOnce = true
            }
        }

        // Cash comes from the chain, beside the positions, so it is current
        // whenever the portfolio is.
        Task { await session.refreshBalances() }

        // Winnings to redeem, for the banner, beside the main load.
        if filter != .redeemable {
            Task {
                guard let won = try? await fetch(.redeemable, user: address),
                      address == session.address else { return }
                redeemableValue = won.filter { $0.redeemable }.reduce(0) { $0 + $1.currentValue }
            }
        }

        do {
            let collected = try await fetch(filter, user: address)
            // Opened on another filter first: the summary still needs the
            // open positions.
            let open = filter != .open && !hasSummary ? try? await fetch(.open, user: address) : nil

            let value = try? await data.portfolioValue(user: address)
            guard current == generation, address == session.address else { return }
            loadedFilter = filter
            // Mark at the last live prices straight away, so a reload never
            // flashes the API's older figures before the next tick.
            portfolio = Portfolio(
                positions: collected,
                reportedValue: value,
                availableBalance: session.availableBalance
            ).repriced(livePrices)
            if filter == .open {
                summary = portfolio
                hasSummary = true
            } else if let open {
                summary = Portfolio(positions: open, reportedValue: value,
                                    availableBalance: session.availableBalance).repriced(livePrices)
                hasSummary = true
            }
            if filter == .redeemable {
                redeemableValue = collected.filter { $0.redeemable }.reduce(0) { $0 + $1.currentValue }
            }
        } catch let error as APIError {
            guard current == generation else { return }
            guard error != .cancelled else { return }
            problem = ScreenProblem(error, fallback: "Couldn't load your portfolio.")
        } catch {
            guard current == generation else { return }
            problem = ScreenProblem(error, fallback: "Couldn't load your portfolio. Pull down to try again.")
        }
    }
}

struct PortfolioView: View {
    @HotReloadObserver private var hotReload
    private var theme: Palette.Theme { Palette.Tabs.portfolio }
    @Environment(AppEnvironment.self) private var environment
    @State private var model: PortfolioViewModel?
    /// The position being redeemed, and the last redemption error.
    @State private var redeeming: String?
    @State private var confirmedRedemptions: Set<String> = []
    @State private var redeemError: String?
    @State private var redeemed: Position?
    @State private var mode: AutoRedemption?
    @State private var modeBusy = false
    @State private var modeError: String?
    @State private var requestedMode: Bool?
    @State private var requestWallet: String?
    @State private var modeRevision = 0
    @State private var toast: ResultToast?
    @State private var showsWithdraw = false
    @State private var withdrawNote: String?
    @State private var showsSignIn = false
    @State private var showsLink = false
    /// Set once the banner below is dismissed; kept per install.
    @AppStorage("pulse.portfolio.linkBannerDismissed") private var linkBannerDismissed = false
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Side by side normally; stacked at the accessibility text sizes, where
    /// two columns would cut words in half.
    private func flow<Content: View>(
        spacing: CGFloat, alignment: VerticalAlignment = .center,
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        return layout(content)
    }
    @Environment(AppChrome.self) private var chrome: AppChrome?

    /// Screenshot routes: a pushed holding (sell sheets) and the filter.
    @State private var path: [HoldingRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if environment.session.address == nil {
                    signedOut
                } else if let model, model.loadedAddress == environment.session.address {
                    content(model)
                } else {
                    ProgressView()
                        .tint(theme.onField)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .tabScreen("Portfolio")
            .navigationDestination(for: HoldingRoute.self) { route in
                HoldingDestination(route: route)
            }
        }
        .sheet(item: $redeemed) { position in
            RedemptionReceipt(market: position.title ?? "Resolved market",
                              outcome: position.outcome ?? "Resolved position",
                              shares: position.currentSize)
        }
        .id(environment.session.address)
        .resultToast($toast)
        .confirmationDialog("Automatic redemption", isPresented: Binding(
            get: { requestedMode != nil },
            set: { if !$0 { requestedMode = nil } }
        ), presenting: requestedMode) { enabled in
            Button(enabled ? "Enable auto-redeem" : "Switch to manual") {
                if let wallet = requestWallet { Task { await changeMode(enabled, wallet: wallet) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { enabled in
            Text(enabled
                 ? "Polymarket’s auto-redeemer gets permission to move this wallet’s position tokens, so it can redeem wins for you. You can turn it off here at any time."
                 : "Polymarket’s auto-redeemer loses that permission. You’ll redeem future wins yourself.")
        }
        .task(id: environment.session.address) {
            mode = nil
            modeError = nil
            requestedMode = nil
            redeemError = nil
            if let wallet = environment.session.address { await readMode(wallet) }
        }
        .sheet(isPresented: $showsWithdraw) { WithdrawView() }
        .sheet(isPresented: $showsSignIn) { SignInView() }
        .sheet(isPresented: $showsLink) { LinkAccountView() }
        // Keyed on the account, so connecting or switching accounts reloads
        // at once instead of showing the signed-out result until a refresh.
        .task(id: environment.session.address) {
            if model == nil {
                model = PortfolioViewModel(data: environment.data, clob: environment.clob, session: environment.session)
            }
            switch ScreenshotRoute.current {
            case "portfolio-redeemable": model?.statusFilter = .redeemable
            case "portfolio-lost": model?.statusFilter = .redeemableLost
            case "portfolio-closed": model?.statusFilter = .closed
            default: break
            }
            await model?.load(force: true)
            await model?.refreshPrices()
            // Sell sheets: the first holding, or the one worth under $1.
            if let positions = model?.portfolio.positions, !positions.isEmpty {
                switch ScreenshotRoute.current {
                case "portfolio-sell": path = [HoldingRoute(position: positions[0], side: .sell)]
                case "portfolio-buy": path = [HoldingRoute(position: positions[0], side: .buy)]
                case "portfolio-sell-small":
                    if let small = positions.min(by: { $0.currentValue < $1.currentValue }) {
                        path = [HoldingRoute(position: small, side: .sell)]
                    }
                case "portfolio-holding": path = [HoldingRoute(position: positions[0])]
                default: break
                }
            }
            // While Portfolio is on screen, value and P&L follow the order
            // book every 10 seconds. Ends when the tab goes away.
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { break }
                ticks += 1
                if ticks.isMultiple(of: 6), model?.isLoading == false {
                    await model?.load(force: true)
                }
                await model?.refreshPrices()
            }
        }
    }

    /// For people who already trade on Polymarket and signed in with email,
    /// Apple or Google: their existing balance and positions live in another
    /// wallet until they link it. Shown on Portfolio, where they'd look for
    /// that money, until linked or dismissed.
    private var linkBanner: some View {
        HStack(alignment: .top, spacing: Layout.Space.m) {
            ZStack {
                Circle().fill(Brand.markLilac.opacity(0.22))
                Image(systemName: "link")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Brand.ink)
            }
            .frame(width: 36, height: 36)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text("Already trade on Polymarket?")
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.ink)
                Text("Link your account to see its balance, positions and orders here.")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    showsLink = true
                } label: {
                    Text("Link account")
                        .font(Typography.footnote.weight(.semibold))
                }
                .buttonStyle(.text(Brand.ink))
                .padding(.top, Layout.Space.xxs)
            }
            Spacer(minLength: 0)
            Button {
                withAnimation(Motion.quick) { linkBannerDismissed = true }
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.inkTertiary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(Layout.Space.l)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous)
                .fill(Brand.card)
        )
    }

    private var signedOut: some View {
        VStack(spacing: Layout.Space.l) {
            StateView(
                icon: "briefcase",
                title: "Not signed in",
                message: "Sign in to see your positions, or link the Polymarket account you already trade with.",
                ink: theme.onField
            )
            .padding(.top, Layout.Space.xxl)
            Button("Sign in") { showsSignIn = true }
                .buttonStyle(.primary)
                .padding(.horizontal, Layout.gutter)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func phase(_ model: PortfolioViewModel) -> Int {
        if model.isLoading && !model.hasLoadedOnce { return 0 }
        return model.problem != nil && model.portfolio.positions.isEmpty ? 1 : 2
    }

    /// One scroll view for loading, error and loaded: swapping scroll views
    /// re-attaches the large title and the header jumps.
    private func content(_ model: PortfolioViewModel) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(spacing: Layout.Space.l) {
                if model.isLoading && !model.hasLoadedOnce {
                    Group {
                        SkeletonBlock(height: 190, cornerRadius: Layout.Radius.large, ink: ink)
                        ForEach(0..<4, id: \.self) { _ in
                            SkeletonBlock(height: 96, cornerRadius: Layout.Radius.large, ink: ink)
                        }
                    }
                    .swapsIn()
                } else if let problem = model.problem, model.portfolio.positions.isEmpty {
                    StateView.problem(problem, ink: ink) { Task { await model.load(force: true) } }
                        .padding(.top, Layout.Space.xl)
                        .swapsIn()
                } else {
                    loaded(model).swapsIn()
                }
            }
            .animation(Motion.standard, value: phase(model))
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.xs)
            .frame(maxWidth: 840)
            .padding(.bottom, Layout.Size.tabBarClearance)
        }
        .refreshable {
            await model.load(force: true)
            if let wallet = environment.session.address { await readMode(wallet) }
        }
        // Screenshot route: the positions and what follows them.
        .task(id: model.hasLoadedOnce) {
            guard ScreenshotRoute.is("portfolio-lower"), model.hasLoadedOnce else { return }
            try? await Task.sleep(for: .seconds(0.6))
            proxy.scrollTo("positions", anchor: .top)
        }
        }
    }

    @ViewBuilder
    private func loaded(_ model: PortfolioViewModel) -> some View {
        summaryCard(model)

        positionsHeader(model)
            .id("positions")
        if model.statusFilter == .redeemableLost {
            Text("Settled losses move here automatically. They pay $0 and need nothing from you.")
                .font(Typography.footnote).foregroundStyle(Brand.inkSecondary)
        }
        if let redeemError {
            InlineNotice(message: redeemError, kind: .error)
            Link("Open Polymarket portfolio", destination: URL(string: "https://polymarket.com/portfolio")!)
        }

        if let error = model.errorMessage {
            InlineNotice(message: error, actionTitle: "Retry") {
                Task { await model.load(force: true) }
            }
        }

        if model.loadedFilter != model.statusFilter && !model.isLoading {
            Button("Retry loading positions") { Task { await model.load(force: true) } }
        } else if model.loadedFilter != model.statusFilter {
            // The old filter's rows would read as the new one's.
            ForEach(0..<3, id: \.self) { _ in
                SkeletonBlock(height: 96, cornerRadius: Layout.Radius.large, ink: ink)
            }
        } else if model.portfolio.positions.isEmpty {
            StateView(
                icon: "tray",
                title: emptyTitle(for: model.statusFilter),
                message: "Positions you take will appear here.",
                ink: ink,
                mood: .zzz
            )
            .padding(.top, Layout.Space.l)
        } else {

            let rows = model.portfolio.byValue
            let total = model.portfolio.positionsValue
            LazyVStack(spacing: 0) {
                ForEach(rows) { position in
                    if position.id != rows.first?.id { DottedRule() }
                    PositionRow(
                        position: position,
                        total: total,
                        canTradePosition: model.loadedFilter == .open || model.loadedFilter == .mergeable,
                        canRedeemHere: environment.session.canWithdraw,
                        isRedeeming: redeeming == position.id,
                        redemptionBusy: redeeming != nil || modeBusy,
                        redemptionConfirmed: confirmedRedemptions.contains(position.id),
                        onRedeem: { Task { await redeem(position, model: model) } }
                    )
                }
            }
        }

        // A setting, not news: it sits after the positions it affects.
        redemptionSettings
            .padding(.top, Layout.Space.l)

        // An offer, not the account: after everything that is.
        if !environment.session.isLinked && !linkBannerDismissed {
            linkBanner
                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
        }
    }

    private var ink: Color { theme.onField }

    private var redemptionSettings: some View {
        HStack(alignment: .center, spacing: Layout.Space.m) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(Typography.subheadlineMedium)
                .foregroundStyle(Brand.inkSecondary)
                .frame(width: 32, height: 32)
                .background(Brand.cardSunken, in: Circle())
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text("Auto-redeem")
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(ink)
                Text(modeError ?? modeDescription)
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Layout.Space.s)
            if modeBusy {
                ProgressView()
            } else if let wallet = environment.session.address {
                if environment.session.canWithdraw, let mode {
                    Menu {
                        Button("Automatic") { requestWallet = wallet; requestedMode = true }
                            .disabled(mode == .enabled)
                        Button("Manual") { requestWallet = wallet; requestedMode = false }
                            .disabled(mode == .manual)
                    } label: {
                        HStack(spacing: Layout.Space.xs) {
                            Text(mode == .enabled ? "On" : mode == .partial ? "Partial" : "Off")
                            Image(systemName: "chevron.up.chevron.down").font(Typography.caption)
                        }
                        .font(Typography.buttonSmall)
                        .foregroundStyle(ink)
                        .padding(.horizontal, Layout.Space.m)
                        .frame(minHeight: 36)
                        .background(Brand.cardSunken, in: Capsule())
                        .frame(minHeight: Layout.Size.minimumTapTarget)
                    }
                    .disabled(redeeming != nil)
                } else if modeError != nil {
                    Button("Retry") { Task { await readMode(wallet) } }
                        .font(Typography.buttonSmall)
                } else if !environment.session.canWithdraw {
                    Link("Polymarket", destination: URL(string: "https://polymarket.com/portfolio")!)
                        .font(Typography.buttonSmall)
                } else {
                    ProgressView()
                }
            }
        }
        .padding(Layout.Space.m)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private var modeDescription: String {
        switch mode {
        case .enabled: "Wins are redeemed for you"
        case .manual: "Redeem wins from the Redeemable tab"
        case .partial: "Some wins may need redeeming by hand"
        case nil: "Checking…"
        }
    }

    private func readMode(_ wallet: String) async {
        guard !modeBusy else { return }
        modeRevision += 1
        let revision = modeRevision
        let result = try? await environment.session.redemptionMode(wallet: wallet)
        guard !Task.isCancelled, revision == modeRevision, wallet == environment.session.address else { return }
        mode = result
        modeError = result == nil ? "Couldn’t verify wallet permissions." : nil
    }

    private func changeMode(_ enabled: Bool, wallet: String) async {
        guard !modeBusy, redeeming == nil, wallet == environment.session.address else { return }
        modeBusy = true
        modeRevision += 1
        modeError = nil
        do {
            try await environment.session.setAutoRedemption(enabled, wallet: wallet)
        } catch {
            if wallet == environment.session.address { modeError = "Change unconfirmed. Check your wallet before retrying." }
        }
        modeBusy = false
        guard let current = environment.session.address else { return }
        let warning = modeError
        await readMode(current)
        if current == wallet, current == environment.session.address, mode != (enabled ? .enabled : .manual) {
            modeError = warning ?? "Change not yet visible on Polygon. Pull to refresh."
        }
    }

    private func redeem(_ position: Position, model: PortfolioViewModel) async {
        guard !modeBusy, redeeming == nil, !confirmedRedemptions.contains(position.id) else { return }
        redeemError = nil
        redeeming = position.id
        defer { redeeming = nil }
        let haptics = environment.settings.hapticsEnabled
        do {
            try await environment.session.redeem(position)
            confirmedRedemptions.insert(position.id)
            guard environment.session.address?.lowercased() == position.proxyWallet.lowercased() else { return }
            // A win collected is the best moment in the app: a rising
            // celebration, then the receipt.
            Haptics.celebrate(enabled: haptics)
            redeemed = position
            await model.load(force: true)
        } catch let error as SessionStore.WithdrawError {
            Haptics.error(enabled: haptics)
            redeemError = error.message
        } catch RelayerClient.RelayerError.timedOut {
            redeemError = "Confirmation is pending. Check your balance before trying again."
            await model.load(force: true)
        } catch APIError.unauthorized {
            redeemError = "The relay needs a signed-in session. Reconnect or redeem on Polymarket."
        } catch {
            Haptics.error(enabled: haptics)
            redeemError = "Couldn’t confirm redemption. Check your balance and activity before retrying."
            await model.load(force: true)
        }
    }

    private func emptyTitle(for status: PositionStatus) -> String {
        switch status {
        case .open: "No open positions"
        case .redeemable: "Nothing to redeem"
        case .redeemableLost: "No losing positions"
        case .mergeable: "Nothing to merge"
        case .closed: "No closed positions"
        }
    }

    private var cash: Double? { environment.session.availableBalance }

    /// The account in one figure, then where it sits, then what it's done.
    private func summaryCard(_ model: PortfolioViewModel) -> some View {
        let portfolio = model.summary
        let invested = portfolio.totalValue
        let total = (cash ?? 0) + invested
        return VStack(alignment: .leading, spacing: Layout.Space.xl) {
            // One number is the point of this screen: everything you have.
            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                Text("Total value")
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.inkTertiary)
                Text(Format.currency(total))
                    .font(Typography.probabilityHero)
                    .tracking(Typography.heroTracking)
                    .foregroundStyle(ink)
                    .numericValue(total)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if let totalReturn = portfolio.totalReturn {
                    let up = portfolio.totalPnl >= 0
                    flow(spacing: Layout.Space.xs) {
                        Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                            .font(Typography.caption)
                        Text(Format.currency(portfolio.totalPnl, showSign: true))
                        Text(Format.percentChange(totalReturn))
                            .padding(.horizontal, Layout.Space.s)
                            .frame(height: 22)
                            .background((up ? Brand.yesInk : Brand.noInk).opacity(0.12), in: Capsule())
                        Text("all time").foregroundStyle(Brand.inkTertiary)
                    }
                    .font(Typography.subheadlineMedium.monospacedDigit())
                    .foregroundStyle(up ? Brand.yesInk : Brand.noInk)
                }
            }
            .padding(.top, Layout.Space.xs)
            .accessibilityElement(children: .combine)

            moneyPanel(cash: cash, invested: invested, total: total)

            // Results, as three even columns between two rules.
            flow(spacing: Layout.Space.m, alignment: .top) {
                StatTile(
                    label: "Unrealised",
                    value: Format.currency(portfolio.unrealizedPnl, showSign: true),
                    ink: ink,
                    tint: portfolio.unrealizedPnl >= 0 ? Brand.yesInk : Brand.noInk
                )
                StatTile(
                    label: "Realised",
                    value: Format.currency(portfolio.realizedPnl, showSign: true),
                    ink: ink,
                    tint: portfolio.realizedPnl >= 0 ? Brand.yesInk : Brand.noInk
                )
                // The payout only if every open position wins: a ceiling,
                // and named as one, never presented as a forecast.
                StatTile(label: "If all win", value: Format.currency(portfolio.maximumPayout), ink: ink)
                    .accessibilityHint("The most your open positions could pay, if every one wins")
            }
            .padding(.vertical, Layout.Space.m)
            .overlay(alignment: .top) { DottedRule() }
            .overlay(alignment: .bottom) { DottedRule() }

            if model.redeemableValue > 0, model.statusFilter != .redeemable {
                Button {
                    Haptics.selection(enabled: environment.settings.hapticsEnabled)
                    withAnimation(Motion.quick) { model.statusFilter = .redeemable }
                } label: {
                    HStack(spacing: Layout.Space.s) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(Brand.yesInk)
                        Text("\(Format.currency(model.redeemableValue)) ready to redeem")
                            .font(Typography.subheadlineMedium)
                            .foregroundStyle(ink)
                        Spacer(minLength: Layout.Space.s)
                        Image(systemName: "chevron.right")
                            .font(Typography.caption)
                            .foregroundStyle(Brand.inkTertiary)
                    }
                    .padding(Layout.Space.m)
                    .background(Brand.yesTint, in: RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the positions to redeem")
            }
        }
    }

    /// Where the money is: cash beside positions, the split as one bar,
    /// and the two things you do with cash right under it.
    private func moneyPanel(cash: Double?, invested: Double, total: Double) -> some View {
        let cashShare = total > 0 ? (cash ?? 0) / total : 0
        return VStack(alignment: .leading, spacing: Layout.Space.l) {
            flow(spacing: typeSize.isAccessibilitySize ? Layout.Space.m : 0, alignment: .top) {
                moneyFigure("Cash", value: cash, dot: Brand.ink)
                if !typeSize.isAccessibilitySize {
                    Rectangle().fill(Brand.hairline).frame(width: 1, height: 44)
                        .padding(.horizontal, Layout.Space.l)
                }
                moneyFigure("In positions", value: invested, dot: Brand.markLilac)
            }
            // Ink for cash, lilac for positions: never green or red, which
            // would read as winning and losing.
            GeometryReader { geometry in
                let gap: CGFloat = total > 0 && cashShare > 0 && cashShare < 1 ? 3 : 0
                let cashWidth = max(0, (geometry.size.width - gap) * cashShare)
                HStack(spacing: gap) {
                    if cashShare > 0 { Capsule().fill(Brand.ink).frame(width: max(cashWidth, 6)) }
                    if cashShare < 1 { Capsule().fill(Brand.markLilac) }
                }
            }
            .frame(height: 6)
            .animation(Motion.value, value: cashShare)
            .accessibilityHidden(true)

            flow(spacing: Layout.Space.s) {
                Button {
                    Haptics.selection(enabled: environment.settings.hapticsEnabled)
                    chrome?.showsDeposit = true
                } label: { Label("Deposit", systemImage: "plus") }
                    .buttonStyle(.prominent(Brand.ink, ink: Brand.onAccent, height: 46, font: Typography.buttonSmall))
                Button {
                    Haptics.selection(enabled: environment.settings.hapticsEnabled)
                    if let reason = environment.session.withdrawUnavailableReason {
                        withdrawNote = reason
                    } else {
                        showsWithdraw = true
                    }
                } label: { Label("Withdraw", systemImage: "arrow.up.right") }
                    .buttonStyle(.prominent(Brand.cardSunken, ink: Brand.ink, height: 46, font: Typography.buttonSmall))
            }
            if let withdrawNote {
                InlineNotice(message: withdrawNote, kind: .info)
                    .transition(.opacity)
            }
        }
        .padding(Layout.Space.l)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous))
        .animation(Motion.quick, value: withdrawNote)
    }

    private func moneyFigure(_ label: String, value: Double?, dot: Color) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xs) {
            HStack(spacing: Layout.Space.xs) {
                Circle().fill(dot).frame(width: 7, height: 7)
                Text(label)
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkTertiary)
                    .lineLimit(1)
            }
            Text(value.map { Format.currency($0) } ?? "—")
                .font(Typography.probability)
                .foregroundStyle(ink)
                .numericValue(value ?? 0)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// "Positions" with its count, then the status filters under it.
    private func positionsHeader(_ model: PortfolioViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Positions")
                    .font(Typography.title2)
                    .foregroundStyle(ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if model.loadedFilter == model.statusFilter, !model.portfolio.positions.isEmpty {
                    Text("\(model.portfolio.positions.count)")
                        .font(Typography.tabularMedium)
                        .foregroundStyle(Brand.inkTertiary)
                        .contentTransition(.numericText())
                }
            }
            filters(model)
        }
        .padding(.top, Layout.Space.s)
    }

    private func filters(_ model: PortfolioViewModel) -> some View {
        @Bindable var model = model
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Layout.Space.s) {
                ForEach(PositionStatus.allCases, id: \.self) { status in
                    FilterChip(
                        title: status.displayName,
                        isSelected: model.statusFilter == status
                    ) {
                        withAnimation(Motion.quick) { model.statusFilter = status }
                        Haptics.selection(enabled: environment.settings.hapticsEnabled)
                    }
                }
            }
            .padding(.vertical, Layout.Space.xxs)
        }
        .scrollClipDisabled()
    }
}

private struct HoldingRoute: Hashable {
    let position: Position
    var side: OrderSide?
}

private struct HoldingDestination: View {
    let route: HoldingRoute
    @Environment(AppEnvironment.self) private var environment
    @State private var destination: MarketRoute?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let destination {
                MarketDetailView(event: destination.event, initialMarket: destination.market,
                                 autoOpenOutcome: destination.autoOpenOutcome,
                                 initialSide: route.side ?? .buy,
                                 initialYes: destination.market?.yesTokenId == route.position.tokenId)
            } else if failed {
                StateView(icon: "questionmark.circle", title: "Market unavailable",
                          message: "We couldn’t match this position to a listed outcome.",
                          actionTitle: "Try again", action: { attempt += 1 }, mood: .oops)
            } else {
                ProgressView("Opening market…")
            }
        }
        .task(id: attempt) {
            guard destination == nil else { return }
            failed = false
            let position = route.position
            let gamma = environment.gamma
            var event: Event?
            if let id = position.eventId, !id.isEmpty {
                event = try? await gamma.event(id: id)
            }
            if event?.marketHolding(position.tokenId) == nil, !Task.isCancelled,
               let slug = position.eventSlug ?? position.slug, !slug.isEmpty {
                event = try? await gamma.event(slug: slug)
            }
            guard !Task.isCancelled else { return }
            guard let event, let market = event.marketHolding(position.tokenId) else {
                failed = true
                return
            }
            destination = MarketRoute(event: event, market: market,
                                      autoOpenOutcome: route.side == nil ? nil : market.yesTokenId == position.tokenId)
        }
    }
}

struct PositionRow: View {
    let position: Position
    /// Total positions value, used for the share-of-portfolio read.
    var total: Double = 0
    var canTradePosition = false
    @State private var shareTicket: TradeTicket?
    /// Whether this account can redeem from inside Pulse (owner key available).
    var canRedeemHere: Bool = false
    var isRedeeming: Bool = false
    var redemptionBusy = false
    var redemptionConfirmed = false
    var onRedeem: (() -> Void)? = nil


    private var isYes: Bool { (position.outcomeIndex ?? 0) == 0 }
    private var outcomeTint: Color { isYes ? Palette.yes : Palette.no }
    private var share: Double { total > 0 ? position.currentValue / total : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            NavigationLink(value: HoldingRoute(position: position)) {
                positionSummary
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityDescription)
            .accessibilityHint("Opens this market")

            if canTradePosition, !position.redeemable, !position.archived, position.currentSize > 0 {
                HStack(spacing: Layout.Space.s) {
                    tradeLink(.sell)
                    tradeLink(.buy)
                    Button {
                        shareTicket = TradeTicket(position: position)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(Typography.headline)
                            .foregroundStyle(Brand.ink)
                            .frame(width: 40, height: 40)
                            .background(Brand.card, in: Circle())
                            .frame(width: Layout.Size.minimumTapTarget, height: Layout.Size.minimumTapTarget)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Share position")
                    .accessibilityHint(position.displayTitle)
                }
            }

            redeemRow

            if (position.redeemable && position.currentValue > 0) || share > 0.25 {
                HStack(spacing: Layout.Space.s) {
                    if position.redeemable && position.currentValue > 0 {
                        Label("Redeemable", systemImage: "checkmark.seal")
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.yesInk)
                    }
                    if share > 0.25 {
                        Label(
                            "\(Format.probability(share)) of portfolio",
                            systemImage: "briefcase"
                        )
                        .font(Typography.footnote)
                        .foregroundStyle(Palette.caution)
                    }
                    Spacer()
                }
            }
        }
        .padding(.vertical, Layout.Space.l)
        .sheet(isPresented: Binding(get: { shareTicket != nil }, set: { if !$0 { shareTicket = nil } })) {
            if let shareTicket {
                TicketPreview(ticket: shareTicket) { self.shareTicket = nil }
                    .presentationDragIndicator(.hidden)
            }
        }
    }

    private var positionSummary: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(alignment: .top, spacing: Layout.Space.m) {
                MarketArt(
                    url: position.icon.flatMap(URL.init(string:)),
                    fallbackText: position.displayTitle,
                    size: 40,
                    cornerRadius: 11
                )

                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text(position.eventTitle ?? position.title ?? "Position")
                        .font(Typography.body)
                        .foregroundStyle(Brand.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    // The side in its own colour, then the leg, in one line.
                    HStack(spacing: Layout.Space.xs) {
                        if let outcome = position.outcome, !outcome.isEmpty {
                            Text(outcome)
                                .font(Typography.footnote.weight(.medium))
                                .foregroundStyle(isYes ? Brand.yesInk : Brand.noInk)
                        }
                        if let leg = position.groupItemTitle, !leg.isEmpty {
                            Text("·")
                            Text(leg).lineLimit(1)
                        }
                    }
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkTertiary)
                }

                Spacer(minLength: Layout.Space.s)

                VStack(alignment: .trailing, spacing: Layout.Space.xxs) {
                    Text(Format.currency(position.currentValue))
                        .font(Typography.bodyMedium.monospacedDigit())
                        .foregroundStyle(Brand.ink)
                        .numericValue(position.currentValue)
                    Text(Format.currency(position.unrealizedPnl, showSign: true))
                        .font(Typography.footnote.monospacedDigit())
                        .foregroundStyle(position.unrealizedPnl >= 0 ? Brand.yesInk : Brand.noInk)
                }
                .fixedSize()
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
            }

            // Entry versus now, drawn as one thin line: the fill is the
            // current price and the pin marks what was paid, so a
            // position's direction reads without comparing two numbers.
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                priceTrack
                // Three aligned facts instead of one long sentence.
                HStack(alignment: .top, spacing: Layout.Space.m) {
                    fact("Shares", Format.shares(position.currentSize))
                    fact("Paid → now", "\(Format.tradePrice(position.avgPrice)) → \(Format.tradePrice(position.currentPrice))")
                    fact("Pays if right", Format.currency(position.payoutIfWon))
                }
            }
            .padding(.leading, 40 + Layout.Space.m)

        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xxs) {
            Text(name)
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
                .lineLimit(1)
            Text(value)
                .font(Typography.tabularMedium)
                .foregroundStyle(Brand.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func tradeLink(_ side: OrderSide) -> some View {
        NavigationLink(value: HoldingRoute(position: position, side: side)) {
            Label(side == .buy ? "Buy more" : "Sell", systemImage: side == .buy ? "plus" : "minus")
                .font(Typography.subheadlineMedium)
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(side == .buy ? Brand.ink : Brand.onAccent)
                .background(side == .buy ? Brand.card : Brand.ink, in: Capsule())
                .frame(minHeight: Layout.Size.minimumTapTarget)
        }
        .buttonStyle(.plain)
        .accessibilityHint(position.displayTitle)
    }

    /// Manual fallback for confirmed positive payouts.
    @ViewBuilder
    private var redeemRow: some View {
        if position.redeemable {
            if redemptionConfirmed {
                Text("Redemption confirmed · Updating balance")
                    .font(Typography.footnote)
            } else if position.currentValue <= 0 || position.currentSize <= 0 {
                Text("No winnings to redeem").font(Typography.footnote)
            } else if canRedeemHere, let onRedeem {
                Button(action: onRedeem) {
                    if isRedeeming {
                        HStack(spacing: Layout.Space.s) { ProgressView().tint(Brand.onAccent); Text("Redeeming…") }
                    } else {
                        Label("Redeem \(Format.currency(position.currentValue))", systemImage: "arrow.down")
                    }
                }
                .buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent, height: 46, font: Typography.buttonSmall))
                .disabled(redemptionBusy)
                .buttonLoading(isRedeeming)
            } else {
                Link("Redeem on Polymarket", destination: URL(string: "https://polymarket.com/portfolio")!)
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkSecondary)
            }
        }
    }

    private var priceTrack: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let now = min(1, max(0, position.currentPrice))
            let entry = min(1, max(0, position.avgPrice))

            ZStack(alignment: .leading) {
                Capsule().fill(Brand.cardSunken).frame(height: 4)
                Capsule()
                    .fill(outcomeTint)
                    .frame(height: 4)
                    .frame(width: max(4, width * now))
                // The entry marker: what was paid, as an ink pin on the line.
                Capsule()
                    .fill(Brand.ink)
                    .frame(width: 2.5, height: 12)
                    .offset(x: max(0, min(width - 2.5, width * entry - 1.25)))
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }

    private var accessibilityDescription: String {
        let title = position.eventTitle ?? position.title ?? "Position"
        let pnl = position.unrealizedPnl >= 0 ? "up" : "down"
        return """
            \(title), \(position.outcome ?? ""), worth \
            \(Format.currency(position.currentValue)), \(pnl) \
            \(Format.currency(abs(position.unrealizedPnl)))
            """
    }
}
