import SwiftUI
import PulseCore

/// The two colour bands under a market's chart. They keep their own colours
/// in both appearances, so everything on them uses these inks.
private enum Band {
    /// Ink on a light page; a step up from the canvas on a dark one.
    static let ink = Color.adaptive(light: "0B0B0D", dark: "17171B")
    static let onInk = Color.adaptive(light: "F4F4F6", dark: "F4F4F6")
    static let onInkQuiet = Color.adaptive(light: "B9B9C3", dark: "B9B9C3")
    static let inkControl = Color.adaptive(light: "26262C", dark: "2C2C33")
    static let lilac = Color.adaptive(light: "A797FF", dark: "A797FF")
    static let onLilac = Color.adaptive(light: "0B0B0D", dark: "0B0B0D")
}

// MARK: - What your money buys

/// The order book as one answer: the average price a sum really pays, and
/// the climb that gets it there.
struct MoneyBuysBand: View {
    let model: MarketDetailViewModel
    let hapticsEnabled: Bool
    let showAll: () -> Void

    @State private var side: Bool?
    @State private var budget: Double = 1_000
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let budgets: [Double] = [20, 100, 1_000, 10_000]

    /// Follows the side chosen at the top of the page until it's changed here.
    private var isYes: Bool { side ?? model.isViewingYes }
    private var labels: [String] { model.selectedMarket.outcomeLabels }
    private var label: String { labels.indices.contains(isYes ? 0 : 1) ? labels[isYes ? 0 : 1] : (isYes ? "Yes" : "No") }

    private var asks: [OrderBookLevel] { isYes == model.isViewingYes ? model.book.asks : model.book.mirroredAsks }

    var body: some View {
        let curve = MoneyCurve(asks: asks, budget: budget)
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Layout.Space.m) { title; Spacer(minLength: Layout.Space.s); sides }
                VStack(alignment: .leading, spacing: Layout.Space.m) { title; sides }
            }
            if let curve {
                answer(curve)
                VStack(spacing: Layout.Space.s) {
                    MoneyCurveChart(curve: curve)
                        .padding(.horizontal, -Layout.gutter)
                    HStack {
                        Text("$0")
                        Spacer()
                        // Everything on sale, when that is less than the sum.
                        Text(money(curve.isFilled ? budget : curve.spent))
                    }
                    .font(Typography.caption.monospacedDigit())
                    .foregroundStyle(Band.onInkQuiet)
                }
                .accessibilityHidden(true)
                amounts
                Text(sentence(curve))
                    .font(Typography.callout)
                    .foregroundStyle(Band.onInkQuiet)
                    .fixedSize(horizontal: false, vertical: true)
            } else if model.isLoadingBook {
                SkeletonBlock(height: 220, cornerRadius: Layout.Radius.medium, ink: Band.onInk)
            } else {
                Text(emptyMessage)
                    .font(Typography.callout)
                    .foregroundStyle(Band.onInkQuiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Layout.Space.s) {
                if curve == nil, model.bookFailed, !model.isAwaitingResult {
                    control("Try again") { Task { await model.refresh() } }
                }
                control("See every price", action: showAll)
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.xl)
        .padding(.bottom, Layout.Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Band.ink)
        .onChange(of: model.selectedMarket.id) { side = nil }
    }

    private var title: some View {
        Text("What your money buys")
            .font(Typography.title2)
            .tracking(Typography.displayTracking)
            .foregroundStyle(Band.onInk)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var sides: some View {
        HStack(spacing: 0) {
            ForEach([true, false], id: \.self) { yes in
                let name = labels.indices.contains(yes ? 0 : 1) ? labels[yes ? 0 : 1] : (yes ? "Yes" : "No")
                Button {
                    guard yes != isYes else { return }
                    withAnimation(reduceMotion ? nil : Motion.quick) { side = yes }
                    Haptics.selection(enabled: hapticsEnabled)
                } label: {
                    Text(name)
                        .font(Typography.subheadlineMedium)
                        .lineLimit(1)
                        .foregroundStyle(yes == isYes ? Band.ink : Band.onInk)
                        .padding(.horizontal, Layout.Space.l)
                        .frame(minHeight: 36)
                        .background { if yes == isYes { Capsule().fill(Band.onInk) } }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(yes == isYes ? .isSelected : [])
            }
        }
        .padding(.horizontal, Layout.Space.xs)
        .background(Capsule().fill(Band.inkControl))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func answer(_ curve: MoneyCurve) -> some View {
        let number = Text(Format.preciseCents(curve.average))
            .font(Typography.probabilityHero)
            .tracking(-2)
            .foregroundStyle(Band.onInk)
            .contentTransition(.numericText())
            .animation(reduceMotion ? nil : Motion.value, value: curve.average)
            .lineLimit(1)
        let words = Text("average price\nfor \(money(min(curve.spent, budget))) of \(label)")
            .font(Typography.callout)
            .foregroundStyle(Band.onInkQuiet)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .lastTextBaseline, spacing: Layout.Space.m) { number; words.lineLimit(2) }
            VStack(alignment: .leading, spacing: Layout.Space.xs) { number; words }
        }
        .accessibilityElement(children: .combine)
    }

    private var amounts: some View {
        HStack(spacing: Layout.Space.s) {
            ForEach(Self.budgets, id: \.self) { amount in
                let on = amount == budget
                Button {
                    guard !on else { return }
                    withAnimation(reduceMotion ? nil : Motion.standard) { budget = amount }
                    Haptics.selection(enabled: hapticsEnabled)
                } label: {
                    Text(amount >= 10_000 ? "$10K" : money(amount))
                        .font(Typography.subheadlineMedium.monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(on ? Band.ink : Band.onInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().fill(on ? Band.onInk : Band.inkControl))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func control(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Typography.buttonSmall)
                .foregroundStyle(Band.onInk)
                .padding(.horizontal, Layout.Space.l)
                .frame(minHeight: 44)
                .background(Capsule().fill(Band.inkControl))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
    }

    private func sentence(_ curve: MoneyCurve) -> String {
        let best = Format.preciseCents(curve.best), sum = money(budget)
        let body = switch curve.verdict {
        case .steady: "\(sum) buys at about the best price, \(best)."
        case .climbs: "The best price is \(best). \(sum) pushes it up to \(Format.preciseCents(curve.highest))."
        case .steep(let times):
            "The first few dollars cost \(best). Few people are selling, so \(sum) pays about "
                + "\(times < 3 ? String(format: "%.1f", times) : String(times.whole)) times that."
        case .runsOut(let spent): "Only \(money(spent)) of \(label) is for sale right now."
        }
        return body + " Before fees."
    }

    private var emptyMessage: String {
        if model.isAwaitingResult { return "Trading has ended." }
        if model.bookFailed { return model.errorMessage ?? "Couldn’t load the prices." }
        return "Nobody is selling \(label) right now."
    }

    private func money(_ value: Double) -> String {
        value == value.rounded() ? "$\(Int(value).formatted())" : Format.currency(value)
    }
}

/// Price against money spent: each step is one offer being used up.
private struct MoneyCurveChart: View {
    let curve: MoneyCurve
    private let height: CGFloat = 170

    var body: some View {
        // Room above the last step, so a flat market reads as flat.
        let top = max(curve.highest * 1.18, 0.0001)
        GeometryReader { geometry in
            let size = geometry.size
            let averageY = size.height * (1 - curve.average / top)
            ZStack(alignment: .topLeading) {
                Steps(curve: curve, top: top).fill(Band.lilac)
                Path { path in
                    path.move(to: CGPoint(x: 0, y: averageY))
                    path.addLine(to: CGPoint(x: size.width, y: averageY))
                }
                .stroke(Band.onInk, style: StrokeStyle(lineWidth: 2, dash: [2, 6], dashPhase: 0))
                if curve.verdict != .steady {
                    Text("Average")
                        .font(Typography.caption)
                        .foregroundStyle(Band.onInk)
                        .padding(.leading, Layout.gutter)
                        .offset(y: max(0, averageY - 22))
                }
            }
        }
        .frame(height: height)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private struct Steps: Shape {
        let curve: MoneyCurve
        let top: Double

        func path(in rect: CGRect) -> Path {
            var path = Path()
            for step in curve.steps {
                let x = rect.width * step.from / curve.spent, end = rect.width * step.to / curve.spent
                let height = rect.height * step.price / top
                // Half a point of overlap: no hairlines between steps.
                path.addRect(CGRect(x: x, y: rect.height - height, width: end - x + 0.5, height: height))
            }
            return path
        }
    }
}

// MARK: - Latest trades

/// The last hundred trades: left is earlier, bigger is more money.
struct TradesBand: View {
    let trades: [MarketTrade]
    let labels: [String]
    let showAll: () -> Void

    @State private var width: CGFloat = 0
    @State private var cloud: TradeCloud?
    private let height: CGFloat = 230

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            ViewThatFits(in: .horizontal) {
                HStack { title; Spacer(minLength: Layout.Space.m); key }
                VStack(alignment: .leading, spacing: Layout.Space.s) { title; key }
            }
            if trades.count >= 5 {
                VStack(spacing: Layout.Space.xs) {
                    circles
                    HStack {
                        Text(cloud.map { Format.relative($0.oldest) } ?? " ")
                        Spacer()
                        Text(cloud.map { Date().timeIntervalSince($0.newest) < 120 ? "Now" : Format.relative($0.newest) } ?? " ")
                    }
                    .font(Typography.caption)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary)
                Text(caption)
                    .font(Typography.callout)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("\(trades.count) \(trades.count == 1 ? "trade" : "trades") so far.")
                    .font(Typography.callout)
            }
            Button(action: showAll) {
                Text("See each trade")
                    .font(Typography.buttonSmall)
                    .padding(.horizontal, Layout.Space.l)
                    .frame(minHeight: 44)
                    .background(Capsule().strokeBorder(Band.onLilac.opacity(0.35), lineWidth: 1))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
        }
        .foregroundStyle(Band.onLilac)
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.xl)
        .padding(.bottom, Layout.Space.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Band.lilac)
    }

    private var title: some View {
        Text("Latest trades")
            .font(Typography.title2)
            .tracking(Typography.displayTracking)
            .accessibilityAddTraits(.isHeader)
    }

    private var key: some View {
        HStack(spacing: Layout.Space.m) {
            ForEach(0..<min(2, labels.count), id: \.self) { index in
                HStack(spacing: Layout.Space.xs) {
                    Circle().fill(index == 0 ? Band.onInk : Band.onLilac).frame(width: 10, height: 10)
                    Text(labels[index]).font(Typography.footnote).lineLimit(1)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var circles: some View {
        Canvas { context, _ in
            guard let cloud else { return }
            for dot in cloud.dots where trades.indices.contains(dot.trade) {
                let box = CGRect(x: dot.x - dot.radius, y: dot.y - dot.radius, width: dot.radius * 2, height: dot.radius * 2)
                context.fill(Path(ellipseIn: box), with: .color(trades[dot.trade].outcomeIndex == 0 ? Band.onInk : Band.onLilac))
            }
        }
        .overlay {
            if let dot = cloud?.labelled, trades.indices.contains(dot.trade) {
                let trade = trades[dot.trade]
                VStack(spacing: 0) {
                    Text(Format.compactCurrency(trade.notional)).font(Typography.probability)
                    Text(action(trade)).font(Typography.caption)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(trade.outcomeIndex == 0 ? Band.onLilac : Band.onInk)
                .frame(width: dot.radius * 1.7)
                .position(x: dot.x, y: dot.y)
                .dynamicTypeSize(...DynamicTypeSize.large)
            }
        }
        .frame(height: height)
        .padding(.horizontal, -Layout.gutter)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Laid out once for these trades and this width, never on a redraw.
        .task(id: "\(trades.first?.id ?? "")|\(trades.count)|\(Int(width))") {
            guard width > 0 else { return }
            cloud = TradeCloud(trades: trades, width: width, height: height)
        }
    }

    private func action(_ trade: MarketTrade) -> String {
        let name = trade.outcome.flatMap { $0.isEmpty ? nil : $0 } ?? "Shares"
        return "\(name) \(trade.side == .sell ? "sold" : "bought")"
    }

    private var caption: String {
        let small = TradeCloud.small(trades)
        let note = "Bigger circle, more money."
        return small == 0 ? note : "\(note) \(small) of the last \(trades.count) trades \(small == 1 ? "was" : "were") under $20."
    }

    private var summary: String {
        guard let biggest = trades.max(by: { $0.notional < $1.notional }) else { return "Latest trades" }
        return "The biggest of the last \(trades.count) trades: \(Format.compactCurrency(biggest.notional)), "
            + "\(action(biggest)), \(Format.relative(biggest.date))"
    }
}

// MARK: - Who's holding

/// The biggest holders of each side, back to back on one scale.
struct HoldersSection: View {
    let sides: [[Holder]]
    let labels: [String]
    @Environment(\.dynamicTypeSize) private var typeSize

    private var largest: Double { max(1, sides.joined().map(\.amount).max() ?? 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text("Who’s holding")
                    .font(Typography.title2)
                    .tracking(Typography.displayTracking)
                    .foregroundStyle(Brand.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("The biggest holders of each side, in shares")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
            }
            .padding(.horizontal, Layout.gutter)
            if typeSize.isAccessibilitySize {
                // One side after the other: names need the whole width.
                ForEach(0..<2, id: \.self) { index in
                    VStack(alignment: .leading, spacing: Layout.Space.m) {
                        Text(name(index)).font(Typography.title3).foregroundStyle(Brand.ink)
                        ForEach(holders(index)) { holder in side(holder, index: 1, color: color(index)) }
                    }
                    .padding(.leading, Layout.gutter)
                }
            } else {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(0..<2, id: \.self) { index in
                        VStack(alignment: index == 0 ? .trailing : .leading, spacing: Layout.Space.l) {
                            Text(name(index))
                                .font(Typography.bodyMedium)
                                .foregroundStyle(Brand.ink)
                                .lineLimit(1)
                                .padding(index == 0 ? .trailing : .leading, Layout.Space.s)
                                .padding(index == 0 ? .leading : .trailing, Layout.gutter)
                            ForEach(holders(index)) { holder in side(holder, index: index, color: color(index)) }
                        }
                        .frame(maxWidth: .infinity, alignment: index == 0 ? .trailing : .leading)
                    }
                }
            }
        }
    }

    private func holders(_ index: Int) -> [Holder] { sides.indices.contains(index) ? Array(sides[index].prefix(5)) : [] }
    private func name(_ index: Int) -> String { labels.indices.contains(index) ? labels[index] : "" }
    private func color(_ index: Int) -> Color { index == 0 ? Brand.markLilac : Brand.ink }

    /// One holder. `index` 0 grows leftwards from the middle, 1 rightwards.
    private func side(_ holder: Holder, index: Int, color: Color) -> some View {
        let left = index == 0
        let name = Text(holder.displayName).foregroundStyle(Brand.inkSecondary)
        let amount = Text(Format.compactShares(holder.amount)).font(Typography.probabilitySmall).foregroundStyle(Brand.ink)
        return VStack(alignment: left ? .trailing : .leading, spacing: Layout.Space.xs) {
            GeometryReader { geometry in
                UnevenRoundedRectangle(topLeadingRadius: left ? 4 : 0, bottomLeadingRadius: left ? 4 : 0,
                                       bottomTrailingRadius: left ? 0 : 4, topTrailingRadius: left ? 0 : 4)
                    .fill(color)
                    .frame(width: max(3, geometry.size.width * holder.amount / largest))
                    .frame(maxWidth: .infinity, alignment: left ? .trailing : .leading)
            }
            .frame(height: 12)
            .accessibilityHidden(true)
            HStack(spacing: Layout.Space.s) {
                if left { amount.fixedSize(); name } else { name; amount.fixedSize() }
            }
            .font(Typography.footnote)
            .lineLimit(1)
            .padding(left ? .trailing : .leading, Layout.Space.s)
            .padding(left ? .leading : .trailing, Layout.gutter)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Dates

/// Where a "by when" market stands: the dates gone, and the ones left.
struct DateTimeline: View {
    let dated: DatedOutcomes
    /// The newest that fit: older ones are folded into the line's start.
    private var shown: [DatedOutcomes.Entry] {
        let entries = dated.entries
        guard entries.count > 6 else { return entries }
        // As much past as leaves every open date in view, up to six.
        let firstOpen = entries.firstIndex { !$0.isPast } ?? 0
        let start = max(0, min(firstOpen - 1, entries.count - 6))
        return Array(entries[start..<min(entries.count, start + 6)])
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, entry in
                VStack(spacing: Layout.Space.s) {
                    ZStack {
                        HStack(spacing: 0) {
                            Rectangle().fill(index == 0 ? .clear : Brand.ink).frame(height: 1.5)
                            Rectangle().fill(index == shown.count - 1 ? .clear : Brand.ink).frame(height: 1.5)
                        }
                        if !entry.isPast { Circle().fill(Brand.markLilac.opacity(0.35)).frame(width: 26, height: 26) }
                        Circle().fill(entry.isPast ? Brand.ink : Brand.markLilac).frame(width: 14, height: 14)
                    }
                    .frame(height: 26)
                    Text(label(entry))
                        .font(entry.isPast ? Typography.caption : Typography.captionMedium)
                        .foregroundStyle(entry.isPast ? Brand.inkSecondary : Brand.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // The rows below say the same in words.
        .accessibilityHidden(true)
    }

    private func label(_ entry: DatedOutcomes.Entry) -> String {
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        style.timeZone = TimeZone(identifier: "UTC") ?? .current
        // Another year shows it, so two Decembers don't look the same.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = style.timeZone
        let year = calendar.component(.year, from: entry.date)
        guard year != calendar.component(.year, from: Date()) else { return entry.date.formatted(style) }
        var month = Date.FormatStyle.dateTime.month(.abbreviated)
        month.timeZone = style.timeZone
        return "\(entry.date.formatted(month)) ’\(year % 100)"
    }
}

// MARK: - Sheets

/// Everything the page summarises, for people who want every figure.
struct MarketFiguresSheet: View {
    enum Kind: String, Identifiable {
        case prices, trades
        var id: String { rawValue }
    }
    let kind: Kind
    let model: MarketDetailViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.xl) {
                    switch kind {
                    case .prices: prices
                    case .trades: trades
                    }
                }
                .padding(Layout.gutter)
            }
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle(kind == .prices ? "Every price" : "Latest trades")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private var prices: some View {
        OrderBookView(book: model.book, theme: Palette.brand, isLoading: model.isLoadingBook,
                      outcomeLabel: model.outcomeLabel,
                      failed: model.bookFailed && !model.isAwaitingResult,
                      failureMessage: model.errorMessage,
                      ended: model.isAwaitingResult,
                      onRetry: { Task { await model.refresh() } },
                      maxLevels: 15)
        VStack(spacing: 0) {
            fact("Gap between buying and selling", model.book.spread.map { Format.preciseCents($0) } ?? "—")
            DottedRule()
            fact("Money waiting to trade", Format.compactCurrency(model.selectedMarket.liquidityTotal))
            DottedRule()
            fact("Smallest limit order",
                 (model.book.minimumOrderSize ?? model.selectedMarket.minimumOrderSize).map { "\(Format.shares($0)) shares" } ?? "—")
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Layout.Space.m) {
            Text(label).foregroundStyle(Brand.inkSecondary)
            Spacer(minLength: Layout.Space.m)
            Text(value).monospacedDigit().foregroundStyle(Brand.ink)
        }
        .font(Typography.callout)
        .padding(.vertical, Layout.Space.m)
        .accessibilityElement(children: .combine)
    }

    private var trades: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(model.recentTrades.enumerated()), id: \.offset) { index, trade in
                if index > 0 { DottedRule() }
                HStack(alignment: .firstTextBaseline, spacing: Layout.Space.m) {
                    VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                        Text("\(trade.side == .sell ? "Sold" : "Bought") \(trade.outcome ?? "")")
                            .font(Typography.bodyMedium)
                            .foregroundStyle(Brand.ink)
                        Text("\(Format.shares(trade.size)) at \(Format.cents(trade.price))")
                            .font(Typography.footnote.monospacedDigit())
                            .foregroundStyle(Brand.inkSecondary)
                    }
                    Spacer(minLength: Layout.Space.s)
                    VStack(alignment: .trailing, spacing: Layout.Space.xxs) {
                        Text(Format.currency(trade.notional))
                            .font(Typography.bodyMedium.monospacedDigit())
                            .foregroundStyle(Brand.ink)
                        Text(Format.relative(trade.date))
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.inkTertiary)
                    }
                }
                .padding(.vertical, Layout.Space.m)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
