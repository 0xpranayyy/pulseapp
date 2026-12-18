import SwiftUI
import Charts
import PulseCore

struct MarketDetailView: View {
    @HotReloadObserver private var hotReload
    let event: Event
    let initialMarket: Market?
    /// When set, the trade sheet opens straight away on this outcome, so a
    /// Yes/No tap in the feed lands where the user aimed.
    var autoOpenOutcome: Bool?

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var model: MarketDetailViewModel?
    @State private var liveActivity = LiveActivityController()
    @State private var tradeRequest: TradeRequest?
    @State private var showsRules = false
    /// The event has no market to show (Gamma returned it without outcomes).
    @State private var isUnavailable = false
    /// The header has scrolled up under the navigation bar, so the bar
    /// carries the live price instead.
    @State private var headerCollapsed = false

    private static let scrollSpace = "market.scroll"

    /// Ink on the canvas for the body of the screen; the category colour
    /// lives only in the header.
    private var theme: Palette.Theme { Palette.brand }
    private var category: MarketCategory { event.category }

    /// Sorted once per screen rather than on every body pass.
    private var sortedOutcomes: [Market] {
        (event.markets ?? []).sorted { ($0.yesProbability ?? 0) > ($1.yesProbability ?? 0) }
    }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else if isUnavailable {
                StateView(
                    icon: "questionmark.circle",
                    title: "Market unavailable",
                    message: "Polymarket isn't listing any outcomes for this market right now.",
                    actionTitle: "Go back",
                    action: { dismiss() },
                    mood: .oops
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(ColourField(market: event.id))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        // The Buy bar takes the bottom edge; the tab bar would cover it.
        .hidesAppChrome()
        .sheet(item: $tradeRequest) { request in
            TradeSheet(request: request)
                .presentationDetents([.large])
                // The sheet draws its own grabber and cancel control; the
                // system indicator would be a second one.
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showsRules) {
            MarketRulesSheet(event: event, market: model?.selectedMarket)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .task {
            if model == nil {
                let market = initialMarket ?? event.primaryMarket
                guard let market else {
                    isUnavailable = true
                    return
                }
                model = MarketDetailViewModel(
                    event: event,
                    market: market,
                    gamma: environment.gamma,
                    clob: environment.clob,
                    data: environment.data,
                    socket: environment.marketSocket
                )
                await model?.load()

                if let isYes = autoOpenOutcome, let loaded = model {
                    openTrade(loaded, isYes: isYes)
                }
            }
        }
        .onChange(of: model?.displayedProbability) { _, new in
            guard let new, liveActivity.isTracking else { return }
            liveActivity.update(probability: new, book: model?.book)
        }
        .onDisappear {
            // Release the socket when leaving: keeping a subscription open per
            // visited market would leak connections across navigation.
            Task { [model] in await model?.stopStreaming() }
            liveActivity.stop()
        }
    }

    /// The system navigation bar, in Liquid Glass: back on the left, the
    /// market's controls grouped on the right, and — once the big number
    /// has scrolled away — the live price in the middle.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            if headerCollapsed, let compactPrice {
                Text(compactPrice)
                    .font(Typography.subheadlineMedium.monospacedDigit())
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.numericText())
                    .animation(Motion.value, value: compactPrice)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        if let model {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    environment.watchlist.toggle(event.id)
                    Haptics.toggle(environment.watchlist.contains(event.id),
                                   enabled: environment.settings.hapticsEnabled)
                } label: {
                    Image(systemName: environment.watchlist.contains(event.id) ? "star.fill" : "star")
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(environment.watchlist.contains(event.id)
                                    ? "Remove from watchlist" : "Add to watchlist")

                Button {
                    toggleLiveActivity()
                } label: {
                    Image(systemName: liveActivity.isTracking ? "bolt.horizontal.fill" : "bolt.horizontal")
                        .contentTransition(.symbolEffect(.replace))
                }
                .disabled(!liveActivity.isAvailable || model.activeTokenId == nil)
                .accessibilityLabel(liveActivity.isTracking
                                    ? "Stop tracking in Dynamic Island" : "Track in Dynamic Island")
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Rules & resolution", systemImage: "doc.text") { showsRules = true }
                    if let url = shareURL {
                        ShareLink(item: url) { Label("Share market", systemImage: "square.and.arrow.up") }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More")
            }
        }
    }

    private var shareURL: URL? {
        event.slug.flatMap { URL(string: "https://polymarket.com/event/\($0)") }
    }

    /// "64% Yes", for the navigation bar once the header is out of view.
    private var compactPrice: String? {
        guard let model, let p = model.displayedProbability else { return nil }
        return "\(Format.probability(p)) \(model.outcomeLabel)"
    }

    // MARK: Content

    private func content(_ model: MarketDetailViewModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.l) {
                header(model)

                if event.isMultiOutcome {
                    outcomePicker(model)
                }

                chartSection(model)
                statsSection(model)
                orderBookSection(model)

                if !model.recentTrades.isEmpty {
                    recentTradesSection(model)
                }

                if !model.holders.isEmpty {
                    holdersSection(model)
                }

                descriptionSection

                if !model.relatedEvents.isEmpty {
                    relatedSection(model)
                }

                RiskNotice()
                    .padding(.horizontal, Layout.gutter)
            }
            .padding(.bottom, Layout.Space.xl)
        }
        .coordinateSpace(.named(Self.scrollSpace))
        .ignoresSafeArea(edges: .top)
        .refreshable { await model.refresh() }
        .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        // A bar the content scrolls beneath, so the glass has something to
        // refract and the scroll-edge effect fades rows out under it.
        .safeAreaBar(edge: .bottom) { tradeBar(model) }
    }

    /// The market's own stage: its artwork, washed into its category's
    /// colour and then into the canvas, the way a music app lets an album
    /// set the colour of its page. The question, the odds as a number and
    /// as a tug sit on the colour; everything below sits on the calm canvas
    /// so the chart and the book do not compete with it.
    private func header(_ model: MarketDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            HStack(alignment: .bottom, spacing: Layout.Space.m) {
                MarketArt(url: event.imageURL, category: category, fallbackText: event.displayTitle,
                          size: 72, cornerRadius: 18)
                    .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
                Spacer(minLength: 0)
                Group {
                    if model.isPriceStale {
                        Label("Delayed", systemImage: "clock.arrow.circlepath")
                            .font(Typography.captionMedium)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 26)
                            .glassEffect(.regular.tint(Palette.caution.opacity(0.5)), in: .capsule)
                            .accessibilityLabel("Prices may be out of date")
                            .transition(.opacity)
                    } else if model.socketState.isLive {
                        LiveBadge()
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                }
                .animation(Motion.quick, value: model.socketState)
            }

            VStack(alignment: .leading, spacing: Layout.Space.s) {
                HStack(spacing: 6) {
                    Image(systemName: category.symbol)
                        .font(.system(size: 11, weight: .semibold))
                    Text(category.title.uppercased())
                    if let volume = model.selectedMarket.volumeTotal {
                        Text("·")
                        Text("\(Format.compactCurrency(volume)) vol")
                    }
                }
                .overlineStyle()
                .opacity(0.8)

                Text(event.displayTitle)
                    .font(Typography.title)
                    .tracking(Typography.displayTracking)
                    .fixedSize(horizontal: false, vertical: true)

                if event.isMultiOutcome {
                    Text(model.selectedMarket.displayTitle)
                        .font(Typography.subheadlineMedium)
                        .opacity(0.85)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.m) {
                // Tabular figures, so the number keeps its width as it
                // ticks and "chance of Yes" beside it stays put.
                Text(Format.probability(model.displayedProbability))
                    .font(Typography.probabilityHero)
                    .tracking(Typography.heroTracking)
                    .numericValue(model.displayedProbability)
                    .fixedSize()
                VStack(alignment: .leading, spacing: 4) {
                    Text("chance of \(model.outcomeLabel)")
                        .font(Typography.headline)
                    if let change = model.selectedMarket.dayChange, abs(change) >= 0.005 {
                        ChangeChip(change: change, suffix: "today", filled: true)
                    }
                }
            }

            if let p = model.displayedProbability {
                VStack(spacing: 6) {
                    HStack {
                        Text("\(model.selectedMarket.outcomeLabels.first ?? "Yes") \(Format.cents(p))")
                        Spacer()
                        Text("\(model.selectedMarket.outcomeLabels.count > 1 ? model.selectedMarket.outcomeLabels[1] : "No") \(Format.cents(1 - p))")
                    }
                    .font(Typography.subheadlineMedium.monospacedDigit())
                    TugBar(probability: p, size: .header)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Layout.gutter)
        .padding(.top, 116)
        .padding(.bottom, Layout.Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { headerStage }
        // Watches where the header's bottom edge is; once the big number
        // has gone up under the navigation bar, the bar shows the price.
        .background {
            GeometryReader { geometry in
                let collapsed = geometry.frame(in: .named(Self.scrollSpace)).maxY < 190
                Color.clear.onChange(of: collapsed, initial: true) { _, value in
                    guard value != headerCollapsed else { return }
                    withAnimation(Motion.quick) { headerCollapsed = value }
                }
            }
        }
    }

    /// The artwork, blurred huge behind the header, over the category's
    /// deep shade, with the bottom edge dissolving into the canvas. White
    /// type always has a dark ground, whatever the picture is.
    private var headerStage: some View {
        let panel = Brand.panel(category)
        return ZStack {
            panel
            AsyncImage(url: event.imageURL) { phase in
                if case .success(let image) = phase {
                    image.resizable().aspectRatio(contentMode: .fill)
                        .blur(radius: 40)
                        .opacity(0.55)
                }
            }
            LinearGradient(
                stops: [
                    .init(color: panel.opacity(0.2), location: 0),
                    .init(color: panel.opacity(0.85), location: 0.7),
                    .init(color: panel, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [panel.opacity(0), Brand.canvas], startPoint: .top, endPoint: .bottom)
                .frame(height: 28)
                .offset(y: 27)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private func outcomePicker(_ model: MarketDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            SectionHeader(title: "Outcomes")
                .padding(.horizontal, Layout.gutter)

            VStack(spacing: Layout.Space.s) {
                ForEach(sortedOutcomes, id: \.id) { market in
                    Button {
                        Task { await model.select(market: market) }
                    } label: {
                        HStack(spacing: Layout.Space.m) {
                            Text(market.displayTitle)
                                .font(Typography.subheadlineMedium)
                                .foregroundStyle(theme.onField)
                                .lineLimit(1)
                            Spacer()
                            Text(Format.probability(market.yesProbability))
                                .font(Typography.subheadlineMedium.monospacedDigit())
                                .foregroundStyle(theme.onField)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.onField.opacity(0.5))
                        }
                        .padding(Layout.Space.m)
                        .background(
                            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                                .fill(market.id == model.selectedMarket.id ? Brand.accentTint : Brand.card)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                                .strokeBorder(market.id == model.selectedMarket.id ? Brand.accent : Brand.hairline,
                                              lineWidth: market.id == model.selectedMarket.id ? 1.5 : 1)
                        )
                        .animation(Motion.quick, value: model.selectedMarket.id)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.horizontal, Layout.gutter)
        }
    }

    // MARK: Chart

    private func chartSection(_ model: MarketDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Layout.Space.s) {
                    ForEach(PriceHistoryInterval.allCases, id: \.self) { interval in
                        FilterChip(
                            title: interval.displayName,
                            isSelected: model.interval == interval
                        ) {
                            model.interval = interval
                            Haptics.selection(enabled: environment.settings.hapticsEnabled)
                        }
                    }
                }
            }

            Group {
                if model.isLoadingHistory && model.history.isEmpty {
                    SkeletonBlock(height: 180, cornerRadius: Layout.Radius.medium)
                } else if model.history.count < 2 {
                    Text("Not enough price history yet.")
                        .font(Typography.subheadline)
                        .foregroundStyle(Brand.inkTertiary)
                        .frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    PriceChart(points: model.history, theme: theme, accent: Brand.panel(category))
                        .frame(height: 180)
                }
            }
        }
        .padding(Layout.Space.l)
        .surfaceCard()
        .padding(.horizontal, Layout.gutter)
    }

    // MARK: Stats

    private func statsSection(_ model: MarketDetailViewModel) -> some View {
        let market = model.selectedMarket
        return VStack(alignment: .leading, spacing: Layout.Space.m) {
            SectionHeader(title: "Market")
                .padding(.horizontal, Layout.gutter)

            VStack(spacing: Layout.Space.m) {
                HStack(spacing: Layout.Space.l) {
                    StatTile(label: "Volume", value: Format.compactCurrency(market.volumeTotal))
                    StatTile(label: "24h volume", value: Format.compactCurrency(market.volume24hr?.value))
                    StatTile(label: "Liquidity", value: Format.compactCurrency(market.liquidityTotal))
                }
                Divider().background(theme.onField.opacity(0.18))
                HStack(spacing: Layout.Space.l) {
                    StatTile(
                        label: "Spread",
                        value: model.book.spread.map { Format.cents($0) } ?? "—"
                    )
                    StatTile(
                        label: "Closes",
                        value: Format.timeRemaining(until: market.resolvedEndDate),
                        caption: Format.date(market.resolvedEndDate)
                    )
                    StatTile(
                        label: "Min order",
                        value: "\(Format.shares(market.minimumOrderSize)) sh"
                    )
                }
            }
            .padding(Layout.Space.l)
            .fieldPanel(theme, radius: Layout.Radius.large)
            .padding(.horizontal, Layout.gutter)
        }
    }

    // MARK: Order book

    private func orderBookSection(_ model: MarketDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            SectionHeader(
                title: "Order book",
                subtitle: "\(model.outcomeLabel) · top of book"
            )
            .padding(.horizontal, Layout.gutter)

            OrderBookView(book: model.book, theme: theme, isLoading: model.isLoadingBook,
                          outcomeLabel: model.outcomeLabel, failed: model.bookFailed,
                          onRetry: { Task { await model.refresh() } })
                .padding(.horizontal, Layout.gutter)
        }
    }

    private func recentTradesSection(_ model: MarketDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            SectionHeader(title: "Recent trades", subtitle: "Across all outcomes")
                .padding(.horizontal, Layout.gutter)

            VStack(spacing: Layout.Space.s) {
                ForEach(model.recentTrades.prefix(8)) { trade in
                    HStack(spacing: Layout.Space.s) {
                        Text(trade.side == .buy ? "Buy" : "Sell")
                            .font(Typography.caption)
                            .foregroundStyle(trade.side == .buy ? Palette.up : Palette.down)
                            .frame(width: 32, alignment: .leading)

                        if let outcome = trade.outcome, !outcome.isEmpty {
                            Text(outcome)
                                .font(Typography.caption)
                                .foregroundStyle(theme.onField)
                                .lineLimit(1)
                        }

                        Spacer(minLength: Layout.Space.xs)

                        Text("\(Format.shares(trade.size)) @ \(Format.cents(trade.price))")
                            .font(Typography.tabular)
                            .foregroundStyle(theme.onField.opacity(0.68))

                        Text(Format.relative(trade.date))
                            .font(Typography.caption)
                            .foregroundStyle(theme.onField.opacity(0.5))
                            .frame(width: 58, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(Layout.Space.l)
            .fieldPanel(theme, radius: Layout.Radius.large)
            .padding(.horizontal, Layout.gutter)
        }
    }

    private func relatedSection(_ model: MarketDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            SectionHeader(title: "Related markets")
                .padding(.horizontal, Layout.gutter)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Layout.Space.m) {
                    ForEach(model.relatedEvents) { related in
                        NavigationLink {
                            MarketDetailView(
                                event: related,
                                initialMarket: related.primaryMarket
                            )
                        } label: {
                            FeaturedEventCard(event: related)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Layout.gutter)
            }
            .scrollClipDisabled()
        }
    }

    private func holdersSection(_ model: MarketDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            SectionHeader(title: "Top holders", subtitle: model.outcomeLabel)
                .padding(.horizontal, Layout.gutter)

            VStack(spacing: Layout.Space.s) {
                ForEach(model.holders) { holder in
                    HStack {
                        Text(holder.displayName)
                            .font(Typography.subheadline)
                            .foregroundStyle(theme.onField)
                            .lineLimit(1)
                        Spacer()
                        Text("\(Format.shares(holder.amount)) sh")
                            .font(Typography.tabular)
                            .foregroundStyle(theme.onField.opacity(0.68))
                    }
                }
            }
            .padding(Layout.Space.l)
            .fieldPanel(theme, radius: Layout.Radius.large)
            .padding(.horizontal, Layout.gutter)
        }
    }

    @ViewBuilder
    private var descriptionSection: some View {
        if let description = event.description ?? initialMarket?.description,
           !description.isEmpty {
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                SectionHeader(title: "About")
                Text(description)
                    .font(Typography.callout)
                    .foregroundStyle(theme.onField.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Rules & resolution") { showsRules = true }
                    .buttonStyle(.pill(.quiet, tint: theme.onField))
                    .padding(.top, Layout.Space.xs)
            }
            .padding(.horizontal, Layout.gutter)
        }
    }

    // MARK: Trade bar

    private func tradeBar(_ model: MarketDetailViewModel) -> some View {
        GlassEffectContainer(spacing: Layout.Space.s) {
            if !model.canTrade {
                HStack(spacing: Layout.Space.s) {
                    Image(systemName: "moon.zzz.fill")
                        .foregroundStyle(Brand.inkTertiary)
                    Text(
                        model.selectedMarket.closed == true
                            ? "This market has closed."
                            : "This market isn't accepting orders."
                    )
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.inkSecondary)
                }
                .padding(.horizontal, Layout.Space.l)
                .frame(maxWidth: .infinity, minHeight: 54)
                .glassEffect(.regular, in: .capsule)
            } else {
                HStack(spacing: Layout.Space.s) {
                    tradeButton(
                        model,
                        label: model.selectedMarket.outcomeLabels.first ?? "Yes",
                        price: model.selectedMarket.yesProbability,
                        isYes: true
                    )
                    tradeButton(
                        model,
                        label: model.selectedMarket.outcomeLabels.count > 1
                            ? model.selectedMarket.outcomeLabels[1] : "No",
                        price: model.selectedMarket.yesProbability.map { 1 - $0 },
                        isYes: false
                    )
                }
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .padding(.bottom, Layout.Space.xs)
    }

    private func toggleLiveActivity() {
        guard let model else { return }
        if liveActivity.isTracking {
            liveActivity.stop()
        } else {
            guard let tokenId = model.activeTokenId,
                  let probability = model.displayedProbability else { return }
            liveActivity.start(
                market: model.selectedMarket,
                tokenId: tokenId,
                outcomeLabel: model.outcomeLabel,
                probability: probability,
                book: model.book,
                category: category,
                tracksYes: model.isViewingYes
            )
        }
        Haptics.selection(enabled: environment.settings.hapticsEnabled)
    }

    /// Builds the trade request for one outcome, or does nothing when that
    /// outcome has no tradable token.
    private func openTrade(_ model: MarketDetailViewModel, isYes: Bool) {
        let labels = model.selectedMarket.outcomeLabels
        let label = isYes
            ? (labels.first ?? "Yes")
            : (labels.count > 1 ? labels[1] : "No")
        guard let tokenId = isYes
            ? model.selectedMarket.yesTokenId
            : model.selectedMarket.noTokenId,
            model.selectedMarket.isTradable
        else { return }

        tradeRequest = TradeRequest(
            event: event,
            market: model.selectedMarket,
            tokenId: tokenId,
            outcomeLabel: label,
            isYes: isYes,
            side: .buy
        )
    }

    private func tradeButton(
        _ model: MarketDetailViewModel,
        label: String,
        price: Double?,
        isYes: Bool
    ) -> some View {
        Button {
            openTrade(model, isYes: isYes)
        } label: {
            HStack(spacing: 6) {
                Text("Buy \(label)")
                Text(Format.cents(price))
                    .monospacedDigit()
                    .opacity(0.85)
                    .contentTransition(.numericText())
                    .animation(Motion.value, value: price)
            }
        }
        .buttonStyle(isYes ? PulseButtonStyle.buyYes : PulseButtonStyle.buyNo)
        .accessibilityLabel("Buy \(label) at \(Format.cents(price))")
    }
}

// MARK: - Price chart

/// Native Swift Charts line chart with a scrubbable selection.
struct PriceChart: View {
    let points: [PricePoint]
    let theme: Palette.Theme
    /// The market's category colour. The line is deliberately not green or
    /// red: those mean Yes and No, and a falling Yes price is not "No".
    var accent: Color = Brand.ink

    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    /// The date under the finger while scrubbing. Charts' own selection
    /// gesture rather than a drag gesture laid over the plot: that one took
    /// every touch, so the page couldn't scroll over the chart.
    @State private var selectedDate: Date?

    private var selected: PricePoint? { selectedDate.flatMap(nearest(to:)) }

    private var range: ClosedRange<Double> {
        let values = points.map(\.p)
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        // Pad by a tenth of the range so a flat line is not glued to an edge.
        let padding = max(0.02, (high - low) * 0.1)
        return max(0, low - padding)...min(1, high + padding)
    }

    private var lineColor: Color { accent }

    var body: some View {
        Chart {
            ForEach(points) { point in
                LineMark(
                    x: .value("Time", point.date),
                    y: .value("Probability", point.p)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(lineColor)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                AreaMark(
                    x: .value("Time", point.date),
                    yStart: .value("Floor", range.lowerBound),
                    yEnd: .value("Probability", point.p)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [lineColor.opacity(0.22), lineColor.opacity(0.01)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }

            // The live end of the line.
            if selected == nil, let last = points.last {
                PointMark(x: .value("Time", last.date), y: .value("Probability", last.p))
                    .symbol {
                        Circle()
                            .fill(lineColor)
                            .overlay(Circle().strokeBorder(Brand.card, lineWidth: 2.5))
                            .frame(width: 12, height: 12)
                            .shadow(color: lineColor.opacity(0.6), radius: 6)
                    }
            }

            if let selected {
                RuleMark(x: .value("Selected", selected.date))
                    .foregroundStyle(theme.onField.opacity(0.5).opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))

                PointMark(
                    x: .value("Time", selected.date),
                    y: .value("Probability", selected.p)
                )
                .foregroundStyle(lineColor)
                .symbolSize(90)
                .annotation(position: .top, spacing: 6) {
                    VStack(spacing: 1) {
                        Text(Format.probability(selected.p))
                            .font(Typography.captionMedium)
                            .foregroundStyle(theme.onField)
                        Text(Format.dateTime(selected.date))
                            .font(Typography.caption)
                            .foregroundStyle(theme.onField.opacity(0.68))
                    }
                    .padding(.horizontal, Layout.Space.s)
                    .padding(.vertical, Layout.Space.xs)
                    .glassEffect(.regular, in: .rect(cornerRadius: Layout.Radius.small))
                }
            }
        }
        .chartYScale(domain: range)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(theme.onField.opacity(0.18))
                AxisValueLabel {
                    if let probability = value.as(Double.self) {
                        Text(Format.probability(probability))
                            .font(Typography.caption)
                            .foregroundStyle(theme.onField.opacity(0.5))
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(theme.onField.opacity(0.18).opacity(0.5))
                AxisValueLabel()
                    .font(Typography.caption)
                    .foregroundStyle(theme.onField.opacity(0.5))
            }
        }
        .chartXSelection(value: $selectedDate)
        // Felt under the finger: a tick on touching down, a light detent at
        // each sample, and a firm one crossing the range's opening price, so
        // "up or down since then" can be felt without looking.
        .onChange(of: selected?.date) { old, new in
            guard let new, old != new else { return }
            let enabled = environment?.settings.hapticsEnabled ?? true
            guard let old else {
                Haptics.selection(enabled: enabled)
                return
            }
            if let open = points.first?.p,
               let before = points.first(where: { $0.date == old })?.p,
               let after = points.first(where: { $0.date == new })?.p,
               (before - open) * (after - open) < 0 {
                Haptics.detent(.major, enabled: enabled)
            } else {
                Haptics.detent(.minor, enabled: enabled)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilitySummary)
    }

    private func nearest(to date: Date) -> PricePoint? {
        points.min {
            abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
        }
    }

    private var accessibilitySummary: String {
        guard let first = points.first, let last = points.last else {
            return "Price chart, no data"
        }
        let direction = last.p >= first.p ? "rose" : "fell"
        return """
            Price chart. \(direction) from \(Format.probability(first.p)) \
            to \(Format.probability(last.p)) over the selected range.
            """
    }
}

// MARK: - Order book

struct OrderBookView: View {
    @HotReloadObserver private var hotReload
    let book: OrderBook
    let theme: Palette.Theme
    var isLoading: Bool = false
    /// The outcome this book trades, for column titles in plain words.
    var outcomeLabel: String = "Yes"
    /// Loading failed, so an empty book means "unknown", not "no orders".
    var failed: Bool = false
    var onRetry: (() -> Void)?
    var maxLevels: Int = 6

    /// Depth bars are scaled to the largest level in view, so the relative
    /// sizes are readable even when one side dwarfs the other.
    private var maxSize: Double {
        let sizes = (book.bids.prefix(maxLevels) + book.asks.prefix(maxLevels)).map(\.size)
        return sizes.max() ?? 1
    }

    var body: some View {
        VStack(spacing: Layout.Space.m) {
            if isLoading && book.bids.isEmpty && book.asks.isEmpty {
                ForEach(0..<4, id: \.self) { _ in SkeletonBlock(height: 18) }
            } else if failed {
                VStack(spacing: Layout.Space.s) {
                    Text("Couldn't load the order book.")
                        .font(Typography.subheadline)
                        .foregroundStyle(theme.onField.opacity(0.68))
                    if let onRetry {
                        Button("Try again", action: onRetry)
                            .buttonStyle(.text(Brand.accent))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, Layout.Space.s)
            } else if book.bids.isEmpty && book.asks.isEmpty {
                Text("No resting orders.")
                    .font(Typography.subheadline)
                    .foregroundStyle(theme.onField.opacity(0.68))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, Layout.Space.l)
            } else {
                HStack(alignment: .top, spacing: Layout.Space.l) {
                    column(
                        title: "Buying \(outcomeLabel)",
                        levels: Array(book.bids.prefix(maxLevels)),
                        tint: Palette.up,
                        alignment: .leading
                    )
                    column(
                        title: "Selling \(outcomeLabel)",
                        levels: Array(book.asks.prefix(maxLevels)),
                        tint: Palette.down,
                        alignment: .trailing
                    )
                }
            }
        }
        .padding(Layout.Space.l)
        .fieldPanel(theme, radius: Layout.Radius.large)
    }

    private func column(
        title: String,
        levels: [OrderBookLevel],
        tint: Color,
        alignment: HorizontalAlignment
    ) -> some View {
        VStack(alignment: alignment, spacing: Layout.Space.xs) {
            Text(title.uppercased())
                .overlineStyle()
                .foregroundStyle(theme.onField.opacity(0.5))
                .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)

            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                ZStack(alignment: alignment == .leading ? .leading : .trailing) {
                    // Depth bar behind the numbers.
                    GeometryReader { geometry in
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(tint == Palette.up ? Brand.yesTint : Brand.noTint)
                            .frame(width: geometry.size.width * (level.size / maxSize))
                            .frame(
                                maxWidth: .infinity,
                                alignment: alignment == .leading ? .leading : .trailing
                            )
                    }

                    HStack {
                        if alignment == .trailing { Spacer(minLength: 0) }
                        Text(Format.cents(level.price))
                            .font(Typography.tabularMedium)
                            .foregroundStyle(tint)
                        Spacer(minLength: Layout.Space.s)
                        Text(Format.shares(level.size))
                            .font(Typography.tabular)
                            .foregroundStyle(theme.onField.opacity(0.68))
                        if alignment == .leading { Spacer(minLength: 0) }
                    }
                    .padding(.horizontal, Layout.Space.xs)
                }
                .frame(height: 24)
                .animation(Motion.value, value: level.size)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Rules sheet

struct MarketRulesSheet: View {
    @HotReloadObserver private var hotReload
    private var theme: Palette.Theme { Palette.brand }
    let event: Event
    let market: Market?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    if let description = market?.description ?? event.description {
                        labelled("Resolution criteria", description)
                    }
                    if let source = market?.resolutionSource ?? event.resolutionSource,
                       !source.isEmpty {
                        labelled("Resolution source", source)
                    }
                    labelled("Closes", Format.dateTime(market?.resolvedEndDate ?? event.resolvedEndDate))

                    if market?.negRisk == true {
                        labelled(
                            "Negative risk",
                            """
                            This event's outcomes are mutually exclusive. Buying \
                            "No" across outcomes is capital-efficient because only \
                            one outcome can resolve true.
                            """
                        )
                    }

                    RiskNotice()
                }
                .padding(Layout.gutter)
            }
            .background(ColourField(market: event.id))
            .navigationTitle("Rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func labelled(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xs) {
            Text(title.uppercased())
                .overlineStyle()
                .foregroundStyle(theme.onField.opacity(0.5))
            Text(body)
                .font(Typography.callout)
                .foregroundStyle(theme.onField)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
