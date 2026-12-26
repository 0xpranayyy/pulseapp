import SwiftUI
import Observation
import PulseCore

@MainActor
@Observable
final class ExploreViewModel {
    /// The category tabs, in Polymarket's own order. Slugs match Gamma's
    /// `tag_slug`; every one was checked to have live markets.
    struct Category: Identifiable, Hashable {
        let id: String
        let title: String
        let icon: String
        /// `nil` means "everything".
        let slug: String?
        /// A tab that is really an ordering of everything (New), which
        /// overrides the sort sheet while it is selected.
        var sort: GammaService.Sort? = nil
        /// Offered in onboarding as something a person can be into.
        var isInterest = false

        static let all: [Category] = [
            Category(id: "all", title: "Trending", icon: "flame", slug: nil),
            Category(id: "new", title: "New", icon: "sparkles", slug: nil, sort: .startDate),
            Category(id: "politics", title: "Politics", icon: "building.columns", slug: "politics", isInterest: true),
            Category(id: "sports", title: "Sports", icon: "sportscourt", slug: "sports", isInterest: true),
            Category(id: "crypto", title: "Crypto", icon: "bitcoinsign.circle", slug: "crypto", isInterest: true),
            Category(id: "finance", title: "Finance", icon: "chart.bar", slug: "finance"),
            Category(id: "geopolitics", title: "Geopolitics", icon: "globe.europe.africa", slug: "geopolitics"),
            Category(id: "tech", title: "Tech", icon: "cpu", slug: "tech", isInterest: true),
            Category(id: "culture", title: "Culture", icon: "theatermasks", slug: "pop-culture", isInterest: true),
            Category(id: "world", title: "World", icon: "globe", slug: "world", isInterest: true),
            Category(id: "economy", title: "Economy", icon: "chart.line.uptrend.xyaxis", slug: "economy", isInterest: true),
            Category(id: "science", title: "Science", icon: "atom", slug: "science", isInterest: true),
            Category(id: "elections", title: "Elections", icon: "checkmark.seal", slug: "elections"),
            Category(id: "weather", title: "Weather", icon: "cloud.sun", slug: "weather")
        ]

        /// The categories a person can say they are into in onboarding.
        static var interests: [Category] { all.filter(\.isInterest) }

        /// The colour family this category draws in.
        var marketCategory: MarketCategory {
            switch id {
            case "politics", "elections": .politics
            case "sports": .sport
            case "crypto": .crypto
            case "economy", "finance": .economy
            case "tech", "science", "weather": .tech
            case "culture": .culture
            case "world", "geopolitics": .world
            default: .other
            }
        }
    }

    private(set) var events: [Event] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var problem: ScreenProblem?
    var errorMessage: String? { problem?.message }
    private(set) var hasMore = true

    /// The selected category's sub-topics (Fed rates under Economy), in
    /// Polymarket's order; empty for Trending and New.
    private(set) var subtopics: [Tag] = []
    /// One sub-topic narrowing the category, or nil for all of it.
    var subtopic: Tag?
    /// Under Sports, the sport and league picked instead of a sub-topic.
    private(set) var sport: SportFamily?
    private(set) var league: SportLeague?

    var query: String = ""
    var category: Category = Category.all[0] {
        didSet {
            guard category != oldValue else { return }
            generation += 1
            loadTask?.cancel()
            subtopic = nil
            (sport, league) = (nil, nil)
            subtopics = category.slug.flatMap { subtopicCache[$0] } ?? []
            events = firstPages[category.id]?[effectiveSort.displayName] ?? []
            problem = nil
            isLoading = true
            isLoadingMore = false
        }
    }
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var firstPages: [String: [String: [Event]]] = [:]
    var sort: GammaService.Sort = .volume24hr

    /// The order the list is in: New's own, otherwise the sort sheet's.
    var effectiveSort: GammaService.Sort { category.sort ?? sort }

    /// "Trending", "Newest", "Trending · Sports · Serie A".
    var listTitle: String {
        var parts = [effectiveSort.displayName]
        if category.slug != nil { parts.append(category.title) }
        if let title = league?.title ?? sport?.title ?? subtopic?.title { parts.append(title) }
        return parts.joined(separator: " · ")
    }

    private let gamma: GammaService
    private let clob: ClobService
    private var offset = 0
    private var searchTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var subtopicTask: Task<Void, Never>?
    private var subtopicCache: [String: [Tag]] = [:]

    private let pageSize = 20

    init(gamma: GammaService, clob: ClobService) {
        self.gamma = gamma
        self.clob = clob
    }

    /// Whether the selected category has sub-topics still on the way, so
    /// the chip row holds its place instead of popping in.
    var isLoadingSubtopics: Bool {
        guard let slug = category.slug else { return false }
        return subtopicCache[slug] == nil
    }

    /// Every category's sub-topics at once, in the background, so switching
    /// tabs shows its chips on the first frame.
    func prefetchSubtopics() async {
        // Sports has its own two rows: sports, then leagues.
        let slugs = Category.all.filter { $0.id != "sports" }.compactMap(\.slug).filter { subtopicCache[$0] == nil }
        let gamma = gamma
        let fetched: [[Tag]] = await concurrentMap(slugs) { slug in (try? await gamma.relatedTags(slug: slug)) ?? [] }
        for (slug, tags) in zip(slugs, fetched) {
            subtopicCache[slug] = tags
            if category.slug == slug, subtopics != tags { subtopics = tags }
        }
    }

    /// A new category: clear its sub-topic, show the cached chips at once
    /// (or none), fetch them in the background, and reload the list.
    func categoryChanged() async {
        subtopic = nil
        subtopicTask?.cancel()
        if let slug = category.slug, category.id != "sports" {
            subtopics = subtopicCache[slug] ?? []
            if subtopicCache[slug] == nil {
                subtopicTask = Task { [gamma] in
                    let tags = (try? await gamma.relatedTags(slug: slug)) ?? []
                    guard !Task.isCancelled else { return }
                    subtopicCache[slug] = tags
                    if category.slug == slug {
                        subtopics = tags
                    }
                }
            }
        } else {
            subtopics = []
        }
        await reload()
    }

    /// Re-reads the odds of every loaded row from the order book, so the
    /// list never shows Gamma's minutes-old listing price.
    func refreshPrices() async {
        let current = generation
        let prices = await clob.quotes(tokenIds: events.prefix(60).flatMap(\.displayedTokenIds))
        guard current == generation, !prices.isEmpty, !Task.isCancelled else { return }
        let next = events.map { $0.withLivePrices(prices) }
        if next != events { withAnimation(Motion.value) { events = next } }
    }

    func pick(_ sport: SportFamily?, _ league: SportLeague?) async {
        (self.sport, self.league) = (sport, league)
        await reload()
    }

    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Debounced search. Cancels the in-flight request on every keystroke so
    /// a fast typist issues one request, not ten.
    func queryChanged() {
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }
            await reload()
        }
    }

    func reload() async {
        generation += 1
        let current = generation
        loadTask?.cancel()
        isLoadingMore = false
        offset = 0
        hasMore = true
        problem = nil
        isLoading = true

        let task = Task { await fetch(replacing: true, revision: current) }
        loadTask = task
        await task.value
    }

    func loadMoreIfNeeded(currentItem: Event) async {
        guard !isLoading, !isLoadingMore, hasMore, !isSearching else { return }
        // Start fetching three rows from the end so the next page is usually
        // already there by the time the user reaches it.
        let threshold = max(0, events.count - 3)
        guard let index = events.firstIndex(where: { $0.id == currentItem.id }),
              index >= threshold else { return }

        isLoadingMore = true
        await fetch(replacing: false, revision: generation)
    }

    /// Browsing shows what is still news: no finished games waiting to
    /// resolve, no "More Markets" side listings of a game. A search shows
    /// everything that matched.
    private func isListed(_ event: Event) -> Bool {
        isSearching || (!event.isSideListing && !event.isSettled())
    }

    private func nextPage() async throws -> [Event] {
        if isSearching { return try await gamma.search(query, limit: pageSize) }
        let tags = league?.primaryTagId.map { [$0] } ?? sport?.tagIds ?? []
        return try await gamma.events(
            limit: pageSize, offset: offset, sort: effectiveSort,
            tagSlug: tags.isEmpty ? subtopic?.slug ?? category.slug : nil, tagIds: tags
        )
    }

    private func fetch(replacing: Bool, revision: Int) async {
        guard generation == revision, !Task.isCancelled else { return }
        defer {
            if generation == revision {
                isLoading = false
                isLoadingMore = false
            }
        }

        do {
            var page = try await nextPage()
            var shown = page.filter(isListed)
            guard revision == generation, !Task.isCancelled else { return }
            offset += page.count
            // One match can be ten side listings, so a page of a busy league
            // may hold a row or two. Read on until there is a screenful.
            var reads = 1
            while !isSearching, shown.count < 8, page.count == pageSize, reads < 4 {
                page = try await nextPage()
                guard revision == generation, !Task.isCancelled else { return }
                offset += page.count
                shown += page.filter(isListed)
                reads += 1
            }

            // Odds from the order book before the rows appear, so a price
            // never visibly jumps from Gamma's listing to the live one.
            // One batch, about 0.2s; on failure the listing price stands.
            let prices = await clob.quotes(tokenIds: shown.flatMap(\.displayedTokenIds))
            let priced = shown.map { $0.withLivePrices(prices) }
            guard revision == generation, !Task.isCancelled else { return }
            hasMore = !isSearching && page.count == pageSize

            if replacing {
                if !isSearching, subtopic == nil, sport == nil {
                    firstPages[category.id, default: [:]][effectiveSort.displayName] = priced
                }
                events = priced
            } else {
                // Guard against duplicates when a page boundary shifts under us.
                let existing = Set(events.map(\.id))
                events.append(contentsOf: priced.filter { !existing.contains($0.id) })
            }
            if events.isEmpty && isSearching { problem = nil }
        } catch let error as APIError {
            guard revision == generation, !Task.isCancelled, error != .cancelled else { return }
            if events.isEmpty { problem = ScreenProblem(error, fallback: "Couldn’t load markets.") }
        } catch {
            guard revision == generation, !Task.isCancelled else { return }
            if events.isEmpty { problem = ScreenProblem(error, fallback: "Couldn’t load markets. Try again.") }
        }
    }
}

// MARK: - View

/// Search: browse by category, sort in a sheet, or type to search; the
/// field is pinned at the top, since the whole tab is search.
///
/// The structure of the best browse-and-filter apps:
///
/// * **Categories as a strip of icons**, pinned under the title, each with
///   its name and a line under the selected one. Scannable without reading.
/// * **Sorting lives in a sheet**, opened from one button, where each option
///   says what it does. A second row of chips competed with the first.
/// * **Search is the search tab's own field**, in the Liquid Glass tab bar
///   at the bottom of the screen, where a thumb already is.
struct ExploreView: View {
    @HotReloadObserver private var hotReload
    private var theme: Palette.Theme { Palette.Tabs.explore }
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?
    @State private var model: ExploreViewModel?
    @State private var route: MarketRoute?
    @State private var showsFilters = ScreenshotRoute.is("filters")

    private static let topID = "explore.top"

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    content(model)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .tabScreen("Search")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsFilters = true
                    } label: {
                        Label("Sort", systemImage: "line.3.horizontal.decrease")
                    }
                    .accessibilityLabel("Sort markets")
                }
            }
            .navigationDestination(item: $route) { route in
                MarketDetailView(
                    event: route.event,
                    initialMarket: route.market,
                    autoOpenOutcome: route.autoOpenOutcome
                )
                .marketZoomDestination(fallback: route.event.id)
            }
            .sheet(isPresented: $showsFilters) {
                if let model {
                    SortSheet(selection: model.sort) { sort in
                        guard model.sort != sort else { return }
                        model.sort = sort
                        Task { await model.reload() }
                    }
                    // Tall enough for all six; it scrolls at larger text.
                    .presentationDetents([.height(470), .large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(Brand.canvas)
                }
            }
        }
        .marketZoomHost()
        .task {
            if model == nil {
                model = ExploreViewModel(gamma: environment.gamma, clob: environment.clob)
                async let chips: () = model?.prefetchSubtopics() ?? ()
                await model?.reload()
                await chips
            }
            if ScreenshotRoute.is("search-results") { model?.query = "bitcoin" }
            if ScreenshotRoute.sportsPick != nil, let model, model.category.id != "sports",
               let sports = ExploreViewModel.Category.all.first(where: { $0.id == "sports" }) {
                model.category = sports
                await model.categoryChanged()
            }
            if ScreenshotRoute.is("search-empty") { model?.query = "zzqqxx" }
            // The audit run switches categories the way a thumb would, so
            // its frames show whether anything above the list moves.
            if ScreenshotRoute.is("search-switch"), let model {
                let order = [5, 1, 3, 2, 7, 0].map { ExploreViewModel.Category.all[$0] }
                for category in order {
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation(Motion.standard) { model.category = category }
                    await model.categoryChanged()
                }
            }
        }
        // Back from a market: catch up now, not at the next tick.
        .onChange(of: route == nil) { _, isBack in
            if isBack { Task { await model?.refreshPrices() } }
        }
        .task(id: model == nil) {
            // Odds every 10 seconds from the order book while Search is on
            // screen and no market is open over it.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, route == nil else { continue }
                await model?.refreshPrices()
            }
        }
    }

    @ViewBuilder
    private func content(_ model: ExploreViewModel) -> some View {
        @Bindable var model = model

        // The list redraws on its own as prices refresh; the search field,
        // tabs and toolbar around it stay still.
        Observing { results(model) }
            // Search is an ordinary tab now, so its field sits at the top
            // of the screen, always showing: this whole tab is search.
            .searchable(text: $model.query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search markets")
            .onChange(of: model.query) { _, _ in model.queryChanged() }
            .safeAreaBar(edge: .top) {
                if !model.isSearching {
                    VStack(spacing: 0) {
                        CategoryTabs(
                            items: ExploreViewModel.Category.all,
                            selection: $model.category,
                            title: \.title,
                            icon: \.icon
                        ) { _ in
                            Haptics.selection(enabled: environment.settings.hapticsEnabled)
                            Task { await model.categoryChanged() }
                        }
                    }
                    .padding(.top, Layout.Space.xs)
                    .transition(.opacity)
                }
            }
            .animation(Motion.standard, value: model.isSearching)
    }

    /// One scroll view for every state. Swapping between a loading, an empty
    /// and a loaded scroll view re-attaches the large title each time, and
    /// the whole header jumps; here only the content inside changes.
    private func results(_ model: ExploreViewModel) -> some View {
        @Bindable var model = model
        return ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 0).id(Self.topID)

                // The chips scroll with the list, so the bar above never
                // changes height; while they load, placeholders hold the row.
                if !model.isSearching, model.category.id == "sports" {
                    SportPicker(family: model.sport, league: model.league, games: model.league == nil ? model.events : []) {
                        family, league in Task { await model.pick(family, league) }
                    }
                    .padding(.top, Layout.Space.m)
                } else if !model.isSearching, model.category.slug != nil,
                   !model.subtopics.isEmpty || model.isLoadingSubtopics {
                    Group {
                        if model.subtopics.isEmpty {
                            SubtopicChips(tags: Self.placeholderTags, selection: .constant(nil)) {}
                                .redacted(reason: .placeholder)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        } else {
                            SubtopicChips(tags: model.subtopics, selection: $model.subtopic) {
                                Haptics.selection(enabled: environment.settings.hapticsEnabled)
                                Task { await model.reload() }
                            }
                        }
                    }
                    .padding(.top, Layout.Space.s)
                }

                LazyVStack(alignment: .leading, spacing: 0) {
                    Group { stateContent(model) }.swapsIn()
                }
                .animation(Motion.standard, value: Self.phase(model))
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.m)
                .padding(.bottom, Layout.Size.tabBarClearance)
            }
        }
        .transaction(value: model.category) { $0.animation = nil }
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await model.reload() }
        // A new category, sort or tab re-tap starts at the top, not wherever
        // the last list was scrolled to.
        .onChange(of: model.category) { _, _ in proxy.scrollTo(Self.topID, anchor: .top) }
        .onChange(of: model.sort) { _, _ in proxy.scrollTo(Self.topID, anchor: .top) }
        .onChange(of: model.league) { _, _ in proxy.scrollTo(Self.topID, anchor: .top) }
        .onChange(of: model.sport) { _, _ in proxy.scrollTo(Self.topID, anchor: .top) }
        .onChange(of: model.subtopic) { _, _ in proxy.scrollTo(Self.topID, anchor: .top) }
        .onChange(of: chrome?.reselections[.explore]) { _, _ in
            withAnimation(Motion.standard) { proxy.scrollTo(Self.topID, anchor: .top) }
        }
        }
    }

    private static let placeholderTags: [Tag] = ["Placeholder", "Topic", "Another one", "More"].enumerated().map {
        Tag(id: "placeholder-\($0.offset)", label: $0.element, slug: "placeholder-\($0.offset)")
    }

    private static func phase(_ model: ExploreViewModel) -> Int {
        if model.isLoading && model.events.isEmpty { return 0 }
        if model.problem != nil && model.events.isEmpty { return 1 }
        return model.events.isEmpty ? 2 : 3
    }

    @ViewBuilder
    private func stateContent(_ model: ExploreViewModel) -> some View {
        if model.isLoading && model.events.isEmpty {
            ForEach(0..<6, id: \.self) { index in
                if index > 0 { DottedRule() }
                EventRowSkeleton()
            }
        } else if let problem = model.problem, model.events.isEmpty {
            StateView.problem(problem) { Task { await model.reload() } }
                .padding(.top, Layout.Space.xxxl)
                .frame(maxWidth: .infinity)
        } else if model.events.isEmpty && model.isSearching {
            StateView.noResults(query: model.query)
                .padding(.top, Layout.Space.xxxl)
                .frame(maxWidth: .infinity)
        } else if model.events.isEmpty {
            StateView(
                icon: "tray",
                title: "Nothing here yet",
                message: "No open markets in this category right now."
            )
            .padding(.top, Layout.Space.xxxl)
            .frame(maxWidth: .infinity)
        } else {
            // Only when the order was changed: the tab above already says
            // "Trending" or "Sports".
            if !model.isSearching, model.category.sort == nil, model.sort != .volume24hr {
                Text(model.listTitle)
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
                    .contentTransition(.opacity)
            }

            RowGroup(items: model.events, minimumColumnWidth: 372) { _, event in
                EventRow(event: event, onOpen: { selected in
                    route = MarketRoute(event: event, market: selected)
                }) { market, isYes in
                    route = MarketRoute(event: event, market: market, autoOpenOutcome: isYes)
                }
                .task { await model.loadMoreIfNeeded(currentItem: event) }
            }

            if model.isLoadingMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Layout.Space.l)
            }
        }
    }
}

// MARK: - Sub-topic chips

/// The selected category's sub-topics as a row of chips: "All" first, then
/// Polymarket's own order. The selected chip fills with ink and slides
/// there, the others stay outlined, so the row reads as one control.
private struct SubtopicChips: View {
    let tags: [Tag]
    @Binding var selection: Tag?
    var onChange: () -> Void

    @Namespace private var fill

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Layout.Space.s) {
                    chip(title: "All", isSelected: selection == nil, id: "all") {
                        selection = nil
                    }
                    ForEach(tags) { tag in
                        chip(title: tag.title ?? "", isSelected: selection?.slug == tag.slug, id: tag.id) {
                            selection = tag
                        }
                    }
                }
                .padding(.horizontal, Layout.gutter)
            }
            .onChange(of: selection) { _, tag in
                withAnimation(Motion.standard) { proxy.scrollTo(tag?.id ?? "all", anchor: .center) }
            }
        }
    }

    private func chip(title: String, isSelected: Bool, id: String, select: @escaping () -> Void) -> some View {
        Button {
            guard !isSelected else { return }
            withAnimation(Motion.standard) { select() }
            onChange()
        } label: {
            Text(title)
                .font(Typography.captionMedium)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, Layout.Space.m)
                .frame(minHeight: 32)
                .foregroundStyle(isSelected ? Brand.onAccent : Brand.inkSecondary)
                .background {
                    if isSelected {
                        Capsule().fill(Brand.ink).matchedGeometryEffect(id: "fill", in: fill)
                    } else {
                        Capsule().strokeBorder(Brand.hairline, lineWidth: 1)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .id(id)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
    }
}

// MARK: - Sort sheet

/// Every sort, each saying what it does. One tap picks it and closes the
/// sheet: six choices, no second button to find.
private struct SortSheet: View {
    let selection: GammaService.Sort
    let onApply: (GammaService.Sort) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    RowGroup(items: GammaService.Sort.allCases.map(SortOption.init), separatorInset: 40, maximumColumns: 1) { _, option in
                        Button {
                            onApply(option.sort)
                            dismiss()
                        } label: {
                            row(option)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.s)
            }
            .navigationTitle("Sort by")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
        }
    }

    private func row(_ option: SortOption) -> some View {
        let isSelected = option.sort == selection
        return HStack(spacing: Layout.Space.m) {
            Image(systemName: option.icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(isSelected ? Brand.accent : Brand.inkSecondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text(option.sort.displayName)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(Brand.ink)
                Text(option.detail)
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
            }
            Spacer()
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(isSelected ? Brand.accent : Brand.hairline)
                .contentTransition(.symbolEffect(.replace))
        }
        .padding(.vertical, Layout.Space.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
    }
}

private struct SortOption: Identifiable {
    let sort: GammaService.Sort
    var id: String { sort.rawValue }

    var icon: String {
        switch sort {
        case .volume24hr: "flame"
        case .volume: "chart.bar"
        case .liquidity: "drop"
        case .startDate: "sparkle"
        case .endDate: "hourglass"
        case .competitive: "scalemass"
        }
    }

    var detail: String {
        switch sort {
        case .volume24hr: "Most traded in the last 24 hours"
        case .volume: "Most traded since they opened"
        case .liquidity: "Easiest to trade without moving the price"
        case .startDate: "Recently opened"
        case .endDate: "Resolving soonest"
        case .competitive: "Odds closest to 50/50"
        }
    }
}
