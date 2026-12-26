#if PERPS
import SwiftUI
import PulseCore

/// Home's Perps tab: the most traded market first, then what's moving, what's
/// new and companies before they list, then every market to sort and filter.
struct PerpsTopic: View {
    let store: PerpsStore
    let open: (Int) -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var category: PerpCategory?
    @State private var sort: PerpSort = .volume
    @State private var query = ""
    @FocusState private var isSearching: Bool

    private var isBrowsing: Bool { category == nil && query.isEmpty && !isSearching }

    var body: some View {
        TopicPage(model: store, emptyTitle: "No perps markets", emptyMessage: "They show up here when Polymarket opens them.") {
            let board = store.board
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                search(board)
                chips(board)
            }
            if isBrowsing {
                if let lead = store.live(board.popular(1)).first {
                    Button { open(lead.id) } label: { PerpLead(live: lead, store: store) }
                        .buttonStyle(PressableStyle())
                        .padding(.horizontal, Layout.gutter)
                }
                rail("Moving today", note: "Last 24 hours", store.live(board.trending(8)))
                rail("New", note: nil, store.live(board.newest())) { live in
                    live.market.instrument.listed.map { Format.relative($0).lowercased() }
                }
                rail("Before they list", note: "Company value", store.live(board.list(.preIPO)))
            }
            markets(board)
        }
        .scrollDismissesKeyboard(.immediately)
        .onAppear(perform: stream)
        .onChange(of: store.board) { _, _ in stream() }
        .onDisappear { store.watch("home", []) }
    }

    /// The markets at the top move live. The rest are refreshed every ten
    /// seconds, which costs a fraction of the data.
    private func stream() {
        let board = store.board
        store.watch("home", Set((board.popular(6) + board.trending(4)).map(\.id)))
    }

    private func search(_ board: PerpBoard) -> some View {
        HStack(spacing: Layout.Space.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(Brand.inkTertiary)
            TextField("Search \(board.markets.count) markets", text: $query)
                .font(Typography.body)
                .foregroundStyle(Brand.ink)
                .focused($isSearching)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.inkTertiary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, Layout.Space.l)
        .frame(minHeight: Layout.Size.minimumTapTarget)
        .background(Brand.cardSunken, in: .capsule)
        .padding(.horizontal, Layout.gutter)
    }

    private func chips(_ board: PerpBoard) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Layout.Space.xs) {
                chip("All", nil)
                ForEach(board.categories, id: \.category) { item in
                    chip("\(item.category.title) \(item.count)", item.category)
                }
            }
        }
        .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
        .scrollClipDisabled()
    }

    private func chip(_ title: String, _ value: PerpCategory?) -> some View {
        FilterChip(title: title, isSelected: category == value) {
            guard category != value else { return }
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
            withAnimation(Motion.standard) { category = value }
        }
    }

    @ViewBuilder
    private func rail(_ title: String, note: String?, _ items: [PerpLive],
                      cardNote: @escaping (PerpLive) -> String? = { _ in nil }) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Layout.Space.m) {
                TopicHeading(title: title, note: note)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: Layout.Space.s) {
                        ForEach(items) { live in
                            Button { open(live.id) } label: { PerpCard(live: live, note: cardNote(live)) }
                                .buttonStyle(PressableStyle())
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
    }

    private func markets(_ board: PerpBoard) -> some View {
        let shown = store.live(board.list(category, sort: sort, query: query))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(category?.title ?? "All markets")
                    .font(Typography.title)
                    .tracking(Typography.displayTracking)
                    .foregroundStyle(Brand.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Layout.Space.s)
                Menu {
                    Picker("Sort by", selection: $sort) {
                        ForEach(PerpSort.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    HStack(spacing: Layout.Space.xs) {
                        Text(sort.title)
                        Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                    }
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.inkSecondary)
                    .frame(minHeight: Layout.Size.minimumTapTarget)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Sort by, \(sort.title)")
            }
            if let note = categoryNote {
                Text(note).font(Typography.footnote).foregroundStyle(Brand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, Layout.Space.s)
            }
            if shown.isEmpty {
                StateView(icon: "magnifyingglass", title: "No match", message: "Try a name or ticker, like Nvidia or BTC.", mood: .hmm)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Layout.Space.xl)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { live in
                        if live.id != shown.first?.id { DottedRule() }
                        Button { open(live.id) } label: { PerpRow(live: live, showsAge: sort == .newest) }
                            .buttonStyle(PressableStyle())
                    }
                }
            }
        }
        .padding(.horizontal, Layout.gutter)
    }

    /// What the prices are prices of, where it isn't plain.
    private var categoryNote: String? {
        switch category {
        case .preIPO: "Prices are what the whole company is worth. You don’t own shares."
        case .compute: "Prices are what it costs to rent one chip for an hour."
        default: nil
        }
    }
}

/// The most traded market, large.
private struct PerpLead: View {
    let live: PerpLive
    let store: PerpsStore

    var body: some View {
        let market = live.market
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(spacing: Layout.Space.s) {
                PerpTile(base: market.instrument.base, category: market.category, size: 32)
                Text(market.name).font(Typography.bodyMedium).foregroundStyle(Brand.ink)
                Spacer(minLength: Layout.Space.s)
                Observing { PerpLiveDot(isLive: store.isLive) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Layout.Space.s) { price(market); PerpChange(change: market.change) }
                VStack(alignment: .leading, spacing: 2) { price(market); PerpChange(change: market.change) }
            }
            PerpSpark(values: market.dayLine, change: market.change, isFilled: true).frame(height: 108)
            HStack {
                Text("\(Format.compactCurrency(market.volume)) traded today")
                Spacer(minLength: Layout.Space.s)
                Text("Up to \(market.instrument.maxLeverage)×")
            }
            .font(Typography.footnote)
            .foregroundStyle(Brand.inkSecondary)
        }
        .padding(Layout.Space.l)
        .background(Brand.card, in: .rect(cornerRadius: Layout.Radius.card))
        .contentShape(.rect(cornerRadius: Layout.Radius.card))
        .animation(Motion.value, value: market.price)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func price(_ market: PerpMarket) -> some View {
        Text(market.priceText)
            .font(Typography.probabilityLarge)
            .tracking(Typography.displayTracking)
            .foregroundStyle(Brand.ink)
            .lineLimit(1)
            .contentTransition(.numericText(value: market.price))
    }
}
#endif
