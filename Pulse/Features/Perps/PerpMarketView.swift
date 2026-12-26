#if PERPS
import SwiftUI
import PulseCore

/// One perps market: its live price, the position held in it if there is
/// one, and what it costs to be in it.
struct PerpMarketView: View {
    let id: Int

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var range: PerpRange = ScreenshotRoute.is("perp-position") ? .week : .day
    @State private var candles: [PerpRange: [PerpCandle]] = [:]
    @State private var chartFailed = false
    @State private var scrubbed: PerpCandle?
    @State private var sheet: PerpSheet?
    @State private var showsSignIn = false

    private var store: PerpsStore { environment.perps }
    private var account: PerpsAccountStore { environment.perpsAccount }
    private var watcher: String { "market-\(id)" }

    var body: some View {
        Group {
            if let live = store[id] {
                Observing { page(live) }
            } else if case .failed(let problem) = store.state {
                StateView.problem(problem, ink: Brand.ink) { Task { await store.load() } }
                    .frame(maxHeight: .infinity)
            } else {
                TopicSkeleton().frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .background(Brand.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .hidesAppChrome()
        .task { if store.isEmpty { await store.load() } }
        .task(id: range) { await loadChart() }
        .onAppear { store.watch(watcher, [id]) }
        .onDisappear { store.watch(watcher, []) }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .ticket(let side): PerpTicketView(id: id, side: side) { self.sheet = .position }
            case .position: PerpPositionView(id: id)
            case .basics: PerpBasicsView()
            }
        }
        .sheet(isPresented: $showsSignIn) { SignInView() }
        #if DEBUG
        .task {
            guard let screen = ScreenshotRoute.current, screen.hasPrefix("perp-") else { return }
            while store[id] == nil || !account.isReady { try? await Task.sleep(for: .milliseconds(200)) }
            switch screen {
            case "perp-ticket", "perp-fee", "perp-keypad": sheet = .ticket(.long)
            case "perp-short", "perp-risky": sheet = .ticket(.short)
            case "perp-position", "perp-danger", "perp-stop", "perp-close", "perp-add": sheet = .position
            case "perp-basics": sheet = .basics
            default: break
            }
        }
        #endif
    }

    private func loadChart() async {
        while !Task.isCancelled {
            await readChart()
            // The live price moves the end of the line in between.
            try? await Task.sleep(for: .seconds(chartFailed ? 5 : 60))
        }
    }

    private func readChart() async {
        do {
            candles[range] = try await store.candles(id, range)
            chartFailed = false
        } catch {
            if !Task.isCancelled, candles[range] == nil { chartFailed = true }
        }
    }

    private func page(_ live: PerpLive) -> some View {
        let market = live.market, position = account.position(in: id)
        return ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                header(market).padding(.horizontal, Layout.gutter)
                if let position {
                    Button { sheet = .position } label: { PerpHoldingCard(position: position, market: market) }
                        .buttonStyle(PressableStyle())
                        .padding(.horizontal, Layout.gutter)
                        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                }
                VStack(spacing: Layout.Space.m) {
                    chart(market, position)
                    PerpRangePicker(selection: $range)
                }
                .padding(.horizontal, Layout.gutter)
                crowd(market).padding(.horizontal, Layout.gutter)
                facts(market).padding(.horizontal, Layout.gutter)
                Button { sheet = .basics } label: {
                    HStack {
                        Text("How perps work").font(Typography.bodyMedium).foregroundStyle(Brand.ink)
                        Spacer()
                        Image(systemName: "chevron.right").font(Typography.caption).foregroundStyle(Brand.inkTertiary)
                    }
                    .frame(minHeight: Layout.Size.minimumTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .padding(.horizontal, Layout.gutter)
            }
            .padding(.vertical, Layout.Space.s)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .animation(Motion.standard, value: position == nil)
        }
        .safeAreaBar(edge: .bottom) { dock(market, position).frame(maxWidth: 720) }
        .refreshable { await store.load(); await account.refresh() }
        .toolbar {
            ToolbarItem(placement: .principal) { Observing { PerpLiveDot(isLive: store.isLive) } }
        }
    }

    private func header(_ market: PerpMarket) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            HStack(spacing: Layout.Space.s) {
                PerpTile(base: market.instrument.base, category: market.category, size: 36)
                Text(market.name).font(Typography.title).tracking(Typography.displayTracking).foregroundStyle(Brand.ink)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(scrubbed.map { market.text(for: $0.close) } ?? market.priceText)
                .font(Typography.probabilityHero)
                .tracking(Typography.heroTracking)
                .foregroundStyle(Brand.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(scrubbed == nil ? .numericText(value: market.price) : .identity)
                .animation(scrubbed == nil ? Motion.value : nil, value: market.price)
            ZStack(alignment: .leading) {
                if let scrubbed {
                    Text(scrubbed.time, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(Typography.tabularMedium).foregroundStyle(Brand.inkSecondary)
                } else {
                    HStack(spacing: Layout.Space.s) {
                        PerpChange(change: market.change)
                        Text(market.priceNote.map { "today · \($0)" } ?? "today")
                            .font(Typography.subheadline).foregroundStyle(Brand.inkSecondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func chart(_ market: PerpMarket, _ position: PerpPosition?) -> some View {
        ZStack {
            if let saved = candles[range], saved.count > 1 {
                PerpChart(candles: saved, market: market, range: range, levels: levels(position), scrubbed: $scrubbed)
                    .transition(.opacity)
            } else if chartFailed {
                InlineNotice(message: "The chart didn’t load.", actionTitle: "Retry") { Task { await readChart() } }
            } else if candles[range] != nil {
                Text("Not enough prices for this range yet.").font(Typography.footnote).foregroundStyle(Brand.inkSecondary)
            } else {
                SkeletonBlock(height: 240, cornerRadius: Layout.Radius.medium)
            }
        }
        .frame(height: 240)
        .animation(Motion.quick, value: range)
    }

    private func levels(_ position: PerpPosition?) -> [PerpLevel] {
        guard let position else { return [] }
        return PerpLevel.of(position, exits: account.account)
    }

    /// Which way everyone else is, as Pulse's cut bar.
    @ViewBuilder
    private func crowd(_ market: PerpMarket) -> some View {
        if let share = market.longShare {
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                HStack {
                    Text("\(Format.probability(share)) long").foregroundStyle(Brand.ink)
                    Spacer()
                    Text("\(Format.complementProbability(share)) short").foregroundStyle(Brand.inkSecondary)
                }
                .font(Typography.subheadlineMedium)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                GeometryReader { geo in
                    HStack(spacing: 3) {
                        Capsule().fill(Brand.lilacLine).frame(width: max(4, (geo.size.width - 3) * share))
                        Capsule().fill(Brand.cardSunken)
                    }
                }
                .frame(height: 8)
                Text("Traders holding a position now").font(Typography.caption).foregroundStyle(Brand.inkTertiary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(Format.probability(share)) of traders are long, \(Format.complementProbability(share)) short")
        }
    }

    private func facts(_ market: PerpMarket) -> some View {
        VStack(spacing: 0) {
            PerpFact("Traded today", Format.compactCurrency(market.volume))
            if let open = market.openValue { DottedRule(); PerpFact("Held in open positions", Format.compactCurrency(open)) }
            if let hold = Self.holding(market) { DottedRule(); PerpFact("To hold $100 for an hour", hold.value, note: hold.note) }
            DottedRule()
            PerpFact("Highest leverage", "\(market.instrument.maxLeverage)×")
        }
    }

    /// The hourly payment between longs and shorts, in cents rather than as
    /// a rate.
    private static func holding(_ market: PerpMarket) -> (value: String, note: String)? {
        guard let rate = market.ticker.fundingRate else { return nil }
        let cents = abs(rate) * 10_000
        let amount = cents < 0.01 ? "Under 0.01¢" : String(format: cents < 1 ? "%.2f¢" : "%.1f¢", cents)
        guard rate != 0 else { return ("Free", "Right now") }
        return (amount, rate > 0 ? "Longs pay shorts" : "Shorts pay longs")
    }

    // MARK: The dock

    private func dock(_ market: PerpMarket, _ position: PerpPosition?) -> some View {
        GlassEffectContainer(spacing: Layout.Space.s) {
            HStack(spacing: Layout.Space.s) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Brand.ink)
                        .frame(width: 66, height: 66)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Back")
                HStack(spacing: Layout.Space.s) {
                    if position != nil {
                        Button { sheet = .position } label: { Text("Manage position") }
                            .buttonStyle(.prominent(Brand.lilacLine, ink: Brand.onLilacLine))
                    } else if let reason = closedReason(market) {
                        Text(reason)
                            .font(Typography.subheadlineMedium).foregroundStyle(Brand.inkSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, Layout.Space.m)
                            .frame(maxWidth: .infinity, minHeight: 54)
                    } else {
                        side(.long, "Long", "if it rises", market)
                        side(.short, "Short", "if it falls", market)
                    }
                }
                .padding(6)
                .glassEffect(.regular, in: .capsule)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .padding(.bottom, Layout.Space.xs)
    }

    private func side(_ side: PerpSide, _ title: String, _ note: String, _ market: PerpMarket) -> some View {
        Button {
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
            if environment.session.address == nil { showsSignIn = true } else { sheet = .ticket(side) }
        } label: {
            VStack(spacing: 0) {
                Text(title).font(Typography.button)
                if !typeSize.isAccessibilitySize {
                    Text("Earns \(note)").font(Typography.caption).foregroundStyle(Brand.inkSecondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .buttonStyle(side == .long ? .washYes : .washNo)
        .accessibilityLabel("\(title) \(market.name). Earns \(note).")
    }

    private func closedReason(_ market: PerpMarket) -> String? {
        switch market.availability() {
        case .open, .thin: nil
        case .paused: "Trading is paused"
        case .closeOnly: "Not taking new positions"
        case .opens(let date): "Opens \(date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))"
        }
    }
}

enum PerpSheet: Identifiable, Equatable {
    case ticket(PerpSide), position, basics
    var id: String { "\(self)" }
}

/// One line of a list of facts.
struct PerpFact: View {
    let title: String
    let value: String
    var note: String?
    var colour: Color = Brand.ink

    init(_ title: String, _ value: String, note: String? = nil, colour: Color = Brand.ink) {
        self.title = title; self.value = value; self.note = note; self.colour = colour
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.m) {
                label
                Spacer(minLength: Layout.Space.s)
                figure(.trailing)
            }
            VStack(alignment: .leading, spacing: Layout.Space.xxs) { label; figure(.leading) }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Layout.Space.m)
        .accessibilityElement(children: .combine)
    }

    private var label: some View {
        Text(title).font(Typography.body).foregroundStyle(Brand.inkSecondary)
    }

    private func figure(_ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(value).font(Typography.bodyMedium.monospacedDigit()).foregroundStyle(colour)
                .contentTransition(.numericText())
            if let note { Text(note).font(Typography.caption).foregroundStyle(Brand.inkTertiary) }
        }
    }
}

extension PerpLevel {
    static func of(_ position: PerpPosition, exits account: PerpAccount?) -> [PerpLevel] {
        var levels = [PerpLevel(kind: .entry, price: position.entry)]
        if let stop = account?.exit(.stop, for: position.id) { levels.append(PerpLevel(kind: .stop, price: stop.price)) }
        if let take = account?.exit(.take, for: position.id) { levels.append(PerpLevel(kind: .take, price: take.price)) }
        if let forced = position.liquidationPrice { levels.append(PerpLevel(kind: .forcedClose, price: forced)) }
        return levels
    }
}

// MARK: - The basics

/// What a perp is, in the order someone needs it.
struct PerpBasicsView: View {
    @Environment(\.dismiss) private var dismiss

    private let points: [(icon: String, title: String, text: String)] = [
        ("arrow.up.arrow.down", "Bet on a price, either way",
         "Go long if you think it rises, short if you think it falls. You don’t own the thing itself, and there’s no end date."),
        ("dial.medium", "Leverage makes every move bigger",
         "At 3×, $50 moves like $150. A 5% rise earns $7.50, and a 5% fall loses $7.50."),
        ("exclamationmark.octagon", "You can lose what you put in",
         "If the price moves too far against you, Polymarket closes the position and that money is gone. More leverage brings that point closer."),
        ("hand.raised", "A stop loss gets you out earlier",
         "Pulse sets one for you. It waits at Polymarket, so it works with the app closed. In a fast market it can close at a worse price than you set."),
        ("clock.arrow.circlepath", "Holding has a small hourly cost",
         "Every hour one side pays the other. Each market shows how much, and who pays."),
        ("percent", "Fees come off the full size",
         "Polymarket and Pulse each charge a small share of the position’s size, not only what you put in, when you open and when you close. You see the total first.")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.xl) {
                    ForEach(points, id: \.title) { point in
                        HStack(alignment: .top, spacing: Layout.Space.l) {
                            Image(systemName: point.icon)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(Brand.lilacLine)
                                .frame(width: 28, height: 24)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                                Text(point.title).font(Typography.bodyMedium).foregroundStyle(Brand.ink)
                                Text(point.text).font(Typography.callout).foregroundStyle(Brand.inkSecondary).lineSpacing(3)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(Layout.gutter)
            }
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle("How perps work")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}
#endif
