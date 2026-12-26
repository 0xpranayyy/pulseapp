import SwiftUI
import Observation
import PulseCore

@MainActor
@Observable
final class ActivityViewModel {
    /// Open orders come first: what is still working in the market is what
    /// someone opening Activity most often needs; History sits beside it.
    enum Scope: String, CaseIterable, Identifiable {
        case openOrders = "Open orders"
        case history = "History"
        var id: String { rawValue }
    }

    private(set) var items: [ActivityItem] = []
    private(set) var openOrders: [OpenOrder] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var problem: ScreenProblem?
    var errorMessage: String? { problem?.message }
    /// A cancel that failed. Shown above the orders, not instead of them.
    private(set) var cancelError: String?
    /// Scopes that have loaded at least once for the current account, so a
    /// refresh keeps the rows on screen instead of swapping in skeletons.
    private(set) var loadedScopes: Set<Scope> = []
    private var loadedAddress: String?
    private(set) var hasMore = true

    var scope: Scope = .openOrders {
        didSet {
            guard scope != oldValue else { return }
            Task { await load(force: true) }
        }
    }

    /// The markets open orders rest on, by condition id: an order only
    /// carries its outcome ("Yes"), which says nothing without the question.
    private(set) var orderMarkets: [String: Market] = [:]

    private let data: DataService
    private let clob: ClobService
    private let gamma: GammaService
    private let session: SessionStore
    private var cursor: String?
    /// Counts loads, so the answer to an older one never lands on a newer.
    private var generation = 0

    init(data: DataService, clob: ClobService, gamma: GammaService, session: SessionStore) {
        self.data = data
        self.clob = clob
        self.gamma = gamma
        self.session = session
    }

    /// Looks up the markets of orders not seen yet. Rows show without a
    /// name until it arrives, so a slow lookup never holds up the list.
    private func resolveOrderMarkets() async {
        let missing = Set(openOrders.compactMap(\.market)).subtracting(orderMarkets.keys)
        guard !missing.isEmpty, let found = try? await gamma.markets(conditionIds: Array(missing)) else { return }
        for market in found {
            if let id = market.conditionId { orderMarkets[id] = market }
        }
    }

    func load(force: Bool = false) async {
        guard let address = session.address else { return }
        // A forced load (another scope, pull to refresh) takes over from
        // one in flight.
        guard force || !isLoading else { return }
        generation += 1
        let current = generation, scope = scope

        if address != loadedAddress {
            // Another account: nothing on screen belongs to it.
            loadedAddress = address
            loadedScopes = []
            items = []
            openOrders = []
        }
        // Open orders live on the exchange, which needs the trading
        // connection; until it is up there is nothing to fetch, and that
        // is a state of its own, not an error.
        if scope == .openOrders, !session.canTrade {
            openOrders = []
            problem = nil
            isLoading = false
            return
        }
        isLoading = true
        problem = nil
        cancelError = nil
        defer { if current == generation { isLoading = false } }

        do {
            switch scope {
            case .history:
                let page = try await data.activity(user: address, limit: 50)
                guard current == generation else { return }
                items = page.items
                cursor = page.nextCursor
                hasMore = page.hasMore
            case .openOrders:
                let orders = try await clob.openOrders()
                guard current == generation else { return }
                openOrders = orders
                Task { await resolveOrderMarkets() }
            }
            loadedScopes.insert(scope)
        } catch let error as APIError where error == .cancelled {
            return
        } catch {
            guard current == generation else { return }
            problem = ScreenProblem(error, fallback: scope == .openOrders
                ? "Couldn’t load your open orders." : "Couldn’t load your history.")
        }
    }

    /// Why open orders can't be shown yet, while trading isn't connected.
    enum Connection: Equatable {
        case connected
        /// Setup is running: orders appear when it finishes.
        case connecting
        /// Setup stopped; the reason, if there is one.
        case failed(String?)
    }

    var connection: Connection {
        if session.canTrade { return .connected }
        switch session.state {
        case .connecting, .settingUp: return .connecting
        default: return .failed(session.lastError)
        }
    }

    func loadMoreIfNeeded(currentItem: ActivityItem) async {
        guard scope == .history, hasMore, !isLoadingMore,
              let address = session.address,
              let cursor,
              items.suffix(4).contains(where: { $0.id == currentItem.id })
        else { return }

        let current = generation
        isLoadingMore = true
        defer { isLoadingMore = false }

        // A page that fails is asked for again as the next row comes up.
        if let page = try? await data.activity(user: address, limit: 50, cursor: cursor) {
            guard current == generation else { return }
            let existing = Set(items.map(\.id))
            items.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            self.cursor = page.nextCursor
            hasMore = page.hasMore
        }
    }

    /// Returns whether the order was cancelled, for the caller's haptic.
    @discardableResult
    func cancel(order: OpenOrder) async -> Bool {
        cancelError = nil
        do {
            try await clob.cancel(orderId: order.id)
            withAnimation(Motion.standard) {
                openOrders.removeAll { $0.id == order.id }
            }
            return true
        } catch let error as APIError {
            cancelError = error.userMessage
        } catch {
            cancelError = "Couldn’t cancel that order."
        }
        return false
    }

    /// Something to show for the current scope, even if a refresh is running
    /// or just failed.
    var hasContent: Bool { loadedScopes.contains(scope) }
    /// Whether this scope can be asked for: open orders need the connection.
    var canLoad: Bool { scope == .history || connection == .connected }
}

struct ActivityView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @HotReloadObserver private var hotReload
    private var theme: Palette.Theme { Palette.Tabs.activity }
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ActivityViewModel?
    @State private var toast: ResultToast?
    @State private var showsSignIn = false

    var body: some View {
        NavigationStack {
            Group {
                if environment.session.address == nil {
                    VStack(spacing: Layout.Space.l) {
                        StateView(
                            icon: "clock.arrow.circlepath",
                            title: "Not signed in",
                            message: "Sign in to see your open orders and history, or link the Polymarket account you already trade with.",
                            ink: theme.onField
                        )
                        .padding(.top, Layout.Space.xxl)
                        Button("Sign in") { showsSignIn = true }
                            .buttonStyle(.primary)
                            .padding(.horizontal, Layout.gutter)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let model {
                    content(model)
                } else {
                    ProgressView()
                        .tint(theme.onField)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .tabScreen("Activity")
        }
        .resultToast($toast)
        .sheet(isPresented: $showsSignIn) { SignInView() }
        // Keyed on the account, so connecting or switching accounts reloads
        // at once instead of showing the signed-out result until a refresh.
        // Keyed on the connection too, so open orders load the moment
        // trading comes up.
        .task(id: "\(environment.session.address ?? "")|\(environment.session.canTrade)") {
            if model == nil {
                model = ActivityViewModel(
                    data: environment.data,
                    clob: environment.clob,
                    gamma: environment.gamma,
                    session: environment.session
                )
                if ScreenshotRoute.is("activity-history") { model?.scope = .history }
            }
            await model?.load(force: true)
        }
    }

    /// "Buy Yes at 42¢".
    private func cancelDetail(_ order: OpenOrder) -> String? {
        guard let side = order.side, let price = order.price else { return nil }
        let verb = side == .buy ? "Buy" : "Sell"
        return "\(verb) \(order.outcome ?? "") at \(Format.cents(price))"
            .replacingOccurrences(of: "  ", with: " ")
    }

    /// One scroll view for every state and both scopes: swapping scroll
    /// views re-attaches the large title and the header jumps.
    private func content(_ model: ActivityViewModel) -> some View {
        @Bindable var model = model

        return ScrollView {
            VStack(spacing: Layout.Space.m) {
                if !model.hasContent, model.isLoading || (model.problem == nil && model.canLoad) {
                    // The shape of a row, so the list doesn't jump when it lands.
                    VStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { index in
                            if index > 0 { DottedRule().padding(.leading, 38 + Layout.Space.m) }
                            ActivityRowSkeleton()
                        }
                    }
                    .swapsIn()
                } else if model.scope == .openOrders, model.connection != .connected {
                    notConnected(model.connection)
                        .padding(.top, Layout.Space.xxxl)
                        .swapsIn()
                } else if let problem = model.problem, !model.hasContent {
                    StateView.problem(problem) { Task { await model.load(force: true) } }
                        .padding(.top, Layout.Space.xxxl)
                        .swapsIn()
                } else {
                    // Open orders sit left of history: each slides in from its side.
                    switch model.scope {
                    case .history: history(model).transition(slide(from: 1))
                    case .openOrders: orders(model).transition(slide(from: -1))
                    }
                }
            }
            .animation(Motion.standard, value: phase(model))
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.s)
            .frame(maxWidth: 840)
            .padding(.bottom, Layout.Size.tabBarClearance)
        }
        .refreshable { await model.load(force: true) }
        // The system's own segmented control: in glass, under the title,
        // the content scrolling beneath it.
        .safeAreaBar(edge: .top) {
            Picker("Show", selection: $model.scope) {
                ForEach(ActivityViewModel.Scope.allCases) { scope in
                    Text(label(scope, model)).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .padding(.horizontal, Layout.gutter)
            .padding(.bottom, Layout.Space.s)
        }
        .haptic(Haptics.selection(enabled:), on: model.scope)
    }

    private func phase(_ model: ActivityViewModel) -> String {
        if !model.hasContent, model.isLoading || (model.problem == nil && model.canLoad) { return "loading" }
        if model.scope == .openOrders, model.connection != .connected { return "connecting" }
        if model.problem != nil && !model.hasContent { return "problem" }
        return model.scope == .history ? "history" : "orders"
    }

    private func slide(from side: CGFloat) -> AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 28 * side)),
            removal: .opacity.combined(with: .offset(x: -14 * side))
        )
    }

    /// Open orders before trading is connected: honest about why, with the
    /// one thing that helps.
    @ViewBuilder
    private func notConnected(_ connection: ActivityViewModel.Connection) -> some View {
        switch connection {
        case .connecting:
            VStack(spacing: Layout.Space.m) {
                ProgressView().controlSize(.large).tint(Brand.inkSecondary)
                StateView(
                    icon: "arrow.triangle.2.circlepath",
                    title: "Connecting to Polymarket",
                    message: "Your open orders appear as soon as your account is connected."
                )
            }
        case .failed(let reason):
            StateView(
                icon: "bolt.horizontal.circle",
                title: "Trading isn’t connected",
                message: (reason.map { $0 + " " } ?? "") + "Your history still works; open orders need the connection.",
                actionTitle: "Reconnect",
                action: { Task { await environment.session.retrySetup() } }
            )
        case .connected:
            EmptyView()
        }
    }

    /// "Open orders 3" once the count is known.
    private func label(_ scope: ActivityViewModel.Scope, _ model: ActivityViewModel) -> String {
        guard scope == .openOrders, model.loadedScopes.contains(.openOrders), !model.openOrders.isEmpty else {
            return scope.rawValue
        }
        return "\(scope.rawValue) \(model.openOrders.count)"
    }

    @ViewBuilder
    private func history(_ model: ActivityViewModel) -> some View {
        if model.items.isEmpty {
            StateView(
                icon: "tray",
                title: "No history yet",
                message: "Your trades, redemptions and other account activity show here after your first trade.",
                mood: .zzz
            )
            .padding(.top, Layout.Space.xxxl)
        } else {
            if let error = model.errorMessage {
                InlineNotice(message: error, actionTitle: "Retry") {
                    Task { await model.load(force: true) }
                }
            }
            // Rows on the page, dotted rules between: a log reads as
            // a list, not a stack of cards. Lazy, so paging still triggers
            // only as rows come into view.
            LazyVStack(spacing: 0) {
                ForEach(model.items) { item in
                    ActivityRow(item: item, theme: theme)
                        .task { await model.loadMoreIfNeeded(currentItem: item) }
                    if item.id != model.items.last?.id {
                        DottedRule()
                            .padding(.leading, 38 + Layout.Space.m)
                    }
                }
            }
            if model.isLoadingMore {
                ProgressView().padding(.vertical, Layout.Space.l)
            }
        }
    }

    @ViewBuilder
    private func orders(_ model: ActivityViewModel) -> some View {
        if model.openOrders.isEmpty {
            StateView(
                icon: "list.bullet.rectangle",
                title: "No open orders",
                message: "Limit orders waiting to fill show here. Market orders fill at once, so they go straight to History.",
                mood: .zzz
            )
            .padding(.top, Layout.Space.xxxl)
        } else {
            LazyVStack(spacing: 0) {
                if let error = model.cancelError ?? model.errorMessage {
                    InlineNotice(message: error, kind: .error)
                        .transition(.opacity)
                }
                ForEach(model.openOrders) { order in
                    if order.id != model.openOrders.first?.id { DottedRule() }
                    OpenOrderRow(order: order, market: order.market.flatMap { model.orderMarkets[$0] }, theme: theme) {
                        Task {
                            let cancelled = await model.cancel(order: order)
                            if cancelled {
                                Haptics.toggle(false, enabled: environment.settings.hapticsEnabled)
                                toast = ResultToast(kind: .cancelled, title: "Order cancelled", detail: cancelDetail(order))
                            } else {
                                Haptics.error(enabled: environment.settings.hapticsEnabled)
                            }
                        }
                    }
                    // A cancelled order slides away to the left, the
                    // rows below closing the gap behind it.
                    .transition(.asymmetric(
                        insertion: .opacity,
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
                }
            }
            .animation(Motion.standard, value: model.cancelError)
            .animation(Motion.standard, value: model.openOrders.map(\.id))
        }
    }
}

/// One line of the log: what happened, where, and the money that moved.
///
/// The icon is ink on soft grey, the same for every kind of entry, so the
/// page stays quiet. Colour is kept for meaning: the outcome is green for
/// Yes and red for No, and money coming in is green with a plus sign;
/// money going out is plain ink.
struct ActivityRow: View {
    let item: ActivityItem
    let theme: Palette.Theme

    private var icon: String {
        switch item.type {
        case .trade: item.orderSide == .buy ? "arrow.down.left" : "arrow.up.right"
        case .split: "arrow.triangle.branch"
        case .merge: "arrow.triangle.merge"
        case .redeem: "checkmark"
        case .reward: "gift"
        case .conversion: "arrow.2.squarepath"
        case .unknown: "circle"
        }
    }

    /// Money that arrived: a sale, a payout or a reward.
    private var isIncoming: Bool {
        switch item.type {
        case .trade: item.orderSide == .sell
        case .redeem, .reward, .merge: true
        default: false
        }
    }

    private var verb: String {
        switch item.type {
        case .trade: item.orderSide == .buy ? "Bought" : "Sold"
        default: item.type.displayName
        }
    }

    private var outcomeTint: Color {
        switch item.outcome?.lowercased() {
        case "yes": Brand.yesInk
        case "no": Brand.noInk
        default: Brand.ink
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: Layout.Space.m) {
            Group {
                if let url = item.icon.flatMap(URL.init(string:)) {
                    MarketArt(url: url, fallbackText: item.title ?? "Market", size: 44, cornerRadius: 12)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Brand.ink)
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.card))
                }
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text(item.title ?? "Market")
                    .font(Typography.body)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: Layout.Space.xs) {
                    Text(verb).foregroundStyle(Brand.inkSecondary)
                    if item.type == .trade, item.hasOutcome, let outcome = item.outcome {
                        Text(outcome).foregroundStyle(outcomeTint)
                    }
                    if item.type == .trade, item.price > 0 {
                        Text("· \(Format.shares(item.size)) at \(Format.cents(item.price))")
                            .foregroundStyle(Brand.inkTertiary)
                    }
                }
                .font(Typography.footnote)
                .lineLimit(1)
            }

            Spacer(minLength: Layout.Space.s)

            VStack(alignment: .trailing, spacing: Layout.Space.xxs) {
                Text((isIncoming ? "+" : "") + Format.currency(item.usdcSize))
                    .font(Typography.currency)
                    .foregroundStyle(isIncoming ? Brand.yesInk : Brand.ink)
                Text(Format.relative(item.date))
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkTertiary)
            }
            .fixedSize()
        }
        .padding(.vertical, Layout.Space.m)
        .accessibilityElement(children: .combine)
    }
}

/// A placeholder in the shape of an `ActivityRow`.
struct ActivityRowSkeleton: View {
    var body: some View {
        HStack(spacing: Layout.Space.m) {
            SkeletonBlock(width: 44, height: 44, cornerRadius: 12)
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                SkeletonBlock(height: 13)
                SkeletonBlock(width: 120, height: 10)
            }
            Spacer(minLength: Layout.Space.l)
            VStack(alignment: .trailing, spacing: Layout.Space.s) {
                SkeletonBlock(width: 58, height: 13)
                SkeletonBlock(width: 34, height: 10)
            }
        }
        .padding(.vertical, Layout.Space.m)
        .accessibilityHidden(true)
    }
}

struct OpenOrderRow: View {
    let order: OpenOrder
    /// The market it rests on, once looked up.
    var market: Market? = nil
    let theme: Palette.Theme
    let onCancel: () -> Void

    @State private var confirmingCancel = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var outcomeTint: Color {
        switch order.outcome?.lowercased() {
        case "yes": Brand.yesInk
        case "no": Brand.noInk
        default: Brand.ink
        }
    }

    /// The market's price now for the side this order is on, so "you're
    /// 3¢ below it" reads without opening the market.
    private var marketPrice: Double? {
        guard let market, let yes = market.yesProbability else { return nil }
        let labels = market.outcomeLabels.map { $0.lowercased() }
        let index = order.outcome.flatMap { labels.firstIndex(of: $0.lowercased()) } ?? 0
        return index == 1 ? 1 - yes : yes
    }

    /// "12 of 40 filled · market 49¢".
    private var progressLine: String {
        var parts = ["\(Format.shares(order.sizeMatched ?? 0)) of \(Format.shares(order.originalSize)) filled"]
        if let marketPrice { parts.append("market \(Format.cents(marketPrice))") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        // The quiet row: picture, the market, what the order is, how much
        // has filled, and Cancel at the end of the line.
        EventRowLayout {
            MarketArt(url: (market?.icon ?? market?.image).flatMap(URL.init(string:)), fallbackText: market?.displayTitle ?? "Order",
                      size: 44, cornerRadius: 12)
                .accessibilityHidden(true)
        } words: {
                // A placeholder line holds the height until the name arrives.
                // Two lines: one cut "…$55,000 in D" just where the date starts.
                Text(market?.question ?? market?.displayTitle ?? "Loading the name of the market this order is on")
                    .font(Typography.body)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(typeSize.isAccessibilitySize ? 5 : 2)
                    .redacted(reason: market == nil ? .placeholder : [])
                // "Buy Yes at 42¢": one sentence, so it wraps as words.
                Text("\(Text(order.side == .buy ? "Buy" : "Sell")) \(Text(order.outcome ?? "").foregroundStyle(outcomeTint)) \(Text("at \(Format.cents(order.price))"))")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
                HStack(spacing: Layout.Space.xs) {
                    FillRing(fraction: order.fillFraction)
                    Text(progressLine)
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                }
                .font(Typography.footnote.monospacedDigit())
                .foregroundStyle(Brand.inkTertiary)
        } trailing: {
            // Destructive, so it is a word to aim for, with a full target.
            Button { confirmingCancel = true } label: {
                Text("Cancel")
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.inkSecondary)
                    .frame(minWidth: Layout.Size.minimumTapTarget, minHeight: Layout.Size.minimumTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Cancel order")
        }
        .padding(.vertical, Layout.Space.m)
        .accessibilityElement(children: .contain)
        .confirmationDialog(
            "Cancel this order?",
            isPresented: $confirmingCancel,
            titleVisibility: .visible
        ) {
            Button("Cancel order", role: .destructive, action: onCancel)
            Button("Keep order", role: .cancel) {}
        } message: {
            Text(order.fillFraction > 0
                 ? "The \(Format.shares(order.remainingSize)) unfilled shares are cancelled. Shares already filled stay in your portfolio."
                 : "This order is removed from the book. Nothing has filled yet.")
        }
    }
}

/// How much of an order has filled, as a small ring: empty when nothing
/// has, closing as it fills.
struct FillRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle().stroke(Brand.inkTertiary.opacity(0.5), lineWidth: 1.5)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(Brand.lilacLine, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 10, height: 10)
        .animation(Motion.value, value: fraction)
        .accessibilityHidden(true)
    }
}
