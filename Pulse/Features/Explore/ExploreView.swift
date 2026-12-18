import SwiftUI
import Observation
import PulseCore

@MainActor
@Observable
final class ExploreViewModel {
    /// Categories shown as chips. Slugs match Gamma's `tag_slug`.
    struct Category: Identifiable, Hashable {
        let id: String
        let title: String
        let icon: String
        /// `nil` means "everything".
        let slug: String?

        static let all: [Category] = [
            Category(id: "all", title: "All", icon: "square.grid.2x2", slug: nil),
            Category(id: "politics", title: "Politics", icon: "building.columns", slug: "politics"),
            Category(id: "sports", title: "Sports", icon: "sportscourt", slug: "sports"),
            Category(id: "crypto", title: "Crypto", icon: "bitcoinsign.circle", slug: "crypto"),
            Category(id: "economy", title: "Economy", icon: "chart.line.uptrend.xyaxis", slug: "economy"),
            Category(id: "tech", title: "Tech", icon: "cpu", slug: "tech"),
            Category(id: "culture", title: "Culture", icon: "theatermasks", slug: "pop-culture"),
            Category(id: "science", title: "Science", icon: "atom", slug: "science"),
            Category(id: "world", title: "World", icon: "globe", slug: "world")
        ]

        /// The categories a person can say they are into: everything but "All".
        static var interests: [Category] { all.filter { $0.slug != nil } }

        /// The colour family this category draws in.
        var marketCategory: MarketCategory {
            switch id {
            case "politics": .politics
            case "sports": .sport
            case "crypto": .crypto
            case "economy": .economy
            case "tech", "science": .tech
            case "culture": .culture
            case "world": .world
            default: .other
            }
        }
    }

    private(set) var events: [Event] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var errorMessage: String?
    private(set) var hasMore = true

    var query: String = ""
    var category: Category = Category.all[0]
    var sort: GammaService.Sort = .volume24hr

    private let gamma: GammaService
    private var offset = 0
    private var searchTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?

    private let pageSize = 20

    init(gamma: GammaService) {
        self.gamma = gamma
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
        loadTask?.cancel()
        offset = 0
        hasMore = true
        errorMessage = nil
        isLoading = true

        let task = Task { await fetch(replacing: true) }
        loadTask = task
        await task.value
    }

    func loadMoreIfNeeded(currentItem: Event) async {
        guard !isLoadingMore, hasMore, !isSearching else { return }
        // Start fetching three rows from the end so the next page is usually
        // already there by the time the user reaches it.
        let threshold = max(0, events.count - 3)
        guard let index = events.firstIndex(where: { $0.id == currentItem.id }),
              index >= threshold else { return }

        isLoadingMore = true
        await fetch(replacing: false)
    }

    private func fetch(replacing: Bool) async {
        defer {
            isLoading = false
            isLoadingMore = false
        }

        do {
            let page: [Event]
            if isSearching {
                page = try await gamma.search(query, limit: pageSize)
                hasMore = false
            } else {
                page = try await gamma.events(
                    limit: pageSize,
                    offset: offset,
                    sort: sort,
                    tagSlug: category.slug
                )
                hasMore = page.count == pageSize
                offset += page.count
            }

            guard !Task.isCancelled else { return }

            if replacing {
                events = page
            } else {
                // Guard against duplicates when a page boundary shifts under us.
                let existing = Set(events.map(\.id))
                events.append(contentsOf: page.filter { !existing.contains($0.id) })
            }
            errorMessage = events.isEmpty && isSearching ? nil : errorMessage
        } catch let error as APIError {
            guard !Task.isCancelled, error != .cancelled else { return }
            if events.isEmpty { errorMessage = error.userMessage }
        } catch {
            if events.isEmpty { errorMessage = "Couldn't load markets." }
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
    @State private var showsFilters = false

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
            }
            .sheet(isPresented: $showsFilters) {
                if let model {
                    SortSheet(selection: model.sort) { sort in
                        guard model.sort != sort else { return }
                        model.sort = sort
                        Task { await model.reload() }
                    }
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                }
            }
        }
        .task {
            if model == nil {
                model = ExploreViewModel(gamma: environment.gamma)
                await model?.reload()
            }
        }
    }

    @ViewBuilder
    private func content(_ model: ExploreViewModel) -> some View {
        @Bindable var model = model

        results(model)
            // Search is an ordinary tab now, so its field sits at the top
            // of the screen, always showing: this whole tab is search.
            .searchable(text: $model.query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search markets")
            .onChange(of: model.query) { _, _ in model.queryChanged() }
            .safeAreaBar(edge: .top) {
                if !model.isSearching {
                    CategoryTabs(
                        items: ExploreViewModel.Category.all,
                        selection: $model.category,
                        title: \.title,
                        icon: \.icon
                    ) { _ in
                        Haptics.selection(enabled: environment.settings.hapticsEnabled)
                        Task { await model.reload() }
                    }
                    .padding(.top, Layout.Space.xs)
                    .transition(.opacity)
                }
            }
            .animation(Motion.standard, value: model.isSearching)
    }

    @ViewBuilder
    private func results(_ model: ExploreViewModel) -> some View {
        if model.isLoading && model.events.isEmpty {
            FieldScroll {
                ForEach(0..<6, id: \.self) { _ in EventRowSkeleton() }
            }
        } else if let error = model.errorMessage, model.events.isEmpty {
            ScrollView {
                StateView.error(error) { Task { await model.reload() } }
                    .padding(.top, Layout.Space.xxxl)
            }
        } else if model.events.isEmpty && model.isSearching {
            ScrollView {
                StateView.noResults(query: model.query).padding(.top, Layout.Space.xxxl)
            }
        } else if model.events.isEmpty {
            ScrollView {
                StateView(
                    icon: "tray",
                    title: "Nothing here yet",
                    message: "No open markets in this category right now."
                )
                .padding(.top, Layout.Space.xxxl)
            }
        } else {
            list(model)
        }
    }

    private func list(_ model: ExploreViewModel) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 0).id(Self.topID)

                if !model.isSearching {
                    Text("\(model.sort.displayName) · \(model.category.title)")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                        .contentTransition(.opacity)
                }

                ForEach(model.events) { event in
                    if event.id != model.events.first?.id { DottedRule() }
                    Button {
                        route = MarketRoute(event: event, market: event.primaryMarket)
                    } label: {
                        EventRow(event: event) { market, isYes in
                            route = MarketRoute(event: event, market: market, autoOpenOutcome: isYes)
                        }
                    }
                    .buttonStyle(PressableStyle())
                    .task { await model.loadMoreIfNeeded(currentItem: event) }
                }

                if model.isLoadingMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Layout.Space.l)
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.m)
            .padding(.bottom, Layout.Size.tabBarClearance)
        }
        .refreshable { await model.reload() }
        // A new category, sort or tab re-tap starts at the top, not wherever
        // the last list was scrolled to.
        .onChange(of: model.category) { _, _ in proxy.scrollTo(Self.topID, anchor: .top) }
        .onChange(of: model.sort) { _, _ in proxy.scrollTo(Self.topID, anchor: .top) }
        .onChange(of: chrome?.reselections[.explore]) { _, _ in
            withAnimation(Motion.standard) { proxy.scrollTo(Self.topID, anchor: .top) }
        }
        }
    }
}

// MARK: - Sort sheet

/// Every sort, each saying what it does, with one button to apply.
///
/// The choice is held in the sheet until "Show markets", so trying options
/// does not reload the list behind it on every tap.
private struct SortSheet: View {
    @State var selection: GammaService.Sort
    let onApply: (GammaService.Sort) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    RowGroup(items: GammaService.Sort.allCases.map(SortOption.init), separatorInset: 40) { _, option in
                        Button {
                            withAnimation(Motion.quick) { selection = option.sort }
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
                ToolbarItem(placement: .topBarLeading) {
                    Button("Reset") {
                        withAnimation(Motion.quick) { selection = .volume24hr }
                    }
                    .disabled(selection == .volume24hr)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button("Show markets") {
                    onApply(selection)
                    dismiss()
                }
                .buttonStyle(.primary)
                .padding(.horizontal, Layout.gutter)
                .padding(.bottom, Layout.Space.s)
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
        case .liquidity: "Deepest order books, smallest price impact"
        case .startDate: "Recently opened"
        case .endDate: "Resolving soonest"
        case .competitive: "Odds closest to 50/50"
        }
    }
}
