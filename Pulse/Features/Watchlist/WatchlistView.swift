import SwiftUI
import PulseCore

/// The markets someone has starred, newest star first, with live odds.
@MainActor
@Observable
final class WatchlistViewModel {
    private(set) var events: [Event] = []
    private(set) var isLoading = false
    /// Why nothing could be shown, when nothing could.
    private(set) var problem: ScreenProblem?
    /// Starred markets Polymarket no longer lists.
    private(set) var delisted = 0

    private var revision = 0
    private let gamma: GammaService
    private let clob: ClobService
    /// Events fetched once and kept, so unstarring and re-starring, or the
    /// page opening again, never waits on the network twice.
    private var cache: [String: Event] = [:]

    init(gamma: GammaService, clob: ClobService) {
        self.gamma = gamma
        self.clob = clob
    }

    /// The events for these ids, in this order. Only ids not seen before
    /// are fetched; a removed star simply drops its row.
    func load(ids: [String]) async {
        revision += 1
        let request = revision
        let missing = ids.filter { cache[$0] == nil }
        if !missing.isEmpty {
            if events.isEmpty { isLoading = true }
            var firstError: Error?
            var gone = 0
            let gamma = gamma
            let results: [Result<Event?, Error>] = await concurrentMap(missing) { id in
                do { return .success(try await gamma.event(id: id)) } catch { return .failure(error) }
            }
            for result in results {
                switch result {
                case .success(let event?): cache[event.id] = event
                case .success(nil): gone += 1
                case .failure(let error): firstError = firstError ?? error
                }
            }
            guard revision == request else { return }
            delisted = gone
            let shown = ids.contains { cache[$0] != nil }
            problem = shown ? nil : firstError.map {
                ScreenProblem($0, fallback: "Couldn’t load your watchlist. Pull down to try again.")
            } ?? (gone > 0 ? ScreenProblem(
                title: "These markets are gone",
                message: "Polymarket no longer lists the markets you starred.",
                icon: "star.slash", isCalm: true) : nil)
        }
        let next = ids.compactMap { cache[$0] }
        if next != events { withAnimation(Motion.standard) { events = next } }
        isLoading = false
    }

    /// Odds straight from the order book.
    func refreshPrices() async {
        let prices = await clob.quotes(tokenIds: events.prefix(60).flatMap(\.displayedTokenIds))
        guard !prices.isEmpty, !Task.isCancelled else { return }
        let next = events.map { $0.withLivePrices(prices) }
        for event in next { cache[event.id] = event }
        if next != events { withAnimation(Motion.value) { events = next } }
    }
}

struct WatchlistView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: WatchlistViewModel?
    @State private var removal: WatchlistStore.Removal?
    @State private var route: MarketRoute?

    private var ids: [String] { environment.watchlist.orderedIds }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let model, !ids.isEmpty, !model.events.isEmpty || model.isLoading {
                    Text(summary)
                        .font(Typography.caption.monospacedDigit())
                        .foregroundStyle(Brand.inkTertiary)
                        .contentTransition(.numericText())
                        .padding(.bottom, Layout.Space.xs)
                }
                content
            }
            .animation(Motion.standard, value: phase)
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.s)
            .frame(maxWidth: 840)
            .padding(.bottom, Layout.Size.tabBarClearance)
        }
        .refreshable { await model?.load(ids: ids); await model?.refreshPrices() }
        .background(ColourField())
        .watchlistUndo($removal)
        .navigationTitle("Watchlist")
        .navigationBarTitleDisplayMode(.large)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .marketZoomScope("watchlist")
        .navigationDestination(item: $route) { route in
            MarketDetailView(event: route.event, initialMarket: route.market, autoOpenOutcome: route.autoOpenOutcome)
                .marketZoomDestination(fallback: route.event.id)
        }
        .task {
            // The screenshot run stars a few busy markets so the page has rows.
            if ScreenshotRoute.is("watchlist"), environment.watchlist.count == 0 {
                let events = (try? await environment.gamma.events(limit: 5, sort: .volume24hr, tagSlug: nil)) ?? []
                for event in events.reversed() { environment.watchlist.toggle(event.id) }
            }
            if model == nil { model = WatchlistViewModel(gamma: environment.gamma, clob: environment.clob) }
            await model?.load(ids: ids)
            await model?.refreshPrices()
        }
        .task(id: model == nil) {
            // Odds every 10 seconds while the page is on screen and no
            // market is open over it.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, route == nil else { continue }
                await model?.refreshPrices()
            }
        }
        .onChange(of: ids) { _, ids in Task { await model?.load(ids: ids) } }
    }

    private var summary: String {
        let count = model?.events.count ?? ids.count
        return count == 1 ? "1 market · newest first" : "\(count) markets · newest first"
    }

    private var phase: Int {
        if ids.isEmpty { return 0 }
        if let model, model.problem != nil, model.events.isEmpty { return 1 }
        return model == nil || model?.isLoading == true ? 2 : 3
    }

    @ViewBuilder
    private var content: some View {
        if ids.isEmpty {
            StateView(
                icon: "star",
                title: "Nothing starred yet",
                message: "Tap the star on any market to keep it here.",
                mood: .star
            )
            .padding(.top, Layout.Space.xxxl)
            .swapsIn()
        } else if let model, let problem = model.problem, model.events.isEmpty {
            StateView.problem(problem) {
                Task { await model.load(ids: ids) }
            }
            .padding(.top, Layout.Space.xxxl)
            .swapsIn()
        } else if model == nil || model?.isLoading == true {
            // The shape of the rows, as many as there are stars.
            ForEach(0..<min(max(ids.count, 1), 6), id: \.self) { index in
                if index > 0 { DottedRule() }
                EventRowSkeleton()
            }
            .swapsIn()
        } else if let model {
            ForEach(model.events) { event in
                if event.id != model.events.first?.id { DottedRule() }
                EventRow(event: event, onOpen: { selected in
                    route = MarketRoute(event: event, market: selected)
                }) { market, isYes in
                    route = MarketRoute(event: event, market: market, autoOpenOutcome: isYes)
                }
                .contextMenu {
                    Button(role: .destructive) {
                        unstar(event)
                    } label: {
                        Label("Remove from watchlist", systemImage: "star.slash")
                    }
                }
                .transition(.asymmetric(
                    insertion: .opacity,
                    removal: .move(edge: .leading).combined(with: .opacity)
                ))
            }
        }
    }

    private func unstar(_ event: Event) {
        guard environment.watchlist.contains(event.id) else { return }
        removal = environment.watchlist.toggle(event.id)
        Haptics.toggle(false, enabled: environment.settings.hapticsEnabled)
    }
}

extension View {
    func watchlistUndo(_ removal: Binding<WatchlistStore.Removal?>) -> some View {
        modifier(WatchlistUndo(removal: removal))
    }
}

private struct WatchlistUndo: ViewModifier {
    @Binding var removal: WatchlistStore.Removal?
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom) {
                if let item = removal, !environment.watchlist.contains(item.eventID) {
                    HStack(spacing: Layout.Space.m) {
                        Text("Removed from watchlist")
                            .font(Typography.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Undo") {
                            environment.watchlist.restore(item)
                            Haptics.toggle(true, enabled: environment.settings.hapticsEnabled)
                            removal = nil
                        }
                        .font(Typography.button)
                        .frame(minHeight: Layout.Size.minimumTapTarget)
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel("Undo removal from watchlist")
                    }
                    .foregroundStyle(Brand.ink)
                    .padding(.horizontal, Layout.Space.l)
                    .padding(.vertical, Layout.Space.s)
                    .background(Brand.card, in: RoundedRectangle(cornerRadius: Layout.Radius.medium))
                    .padding(.horizontal, Layout.gutter)
                    .padding(.bottom, Layout.Space.s)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .task(id: item.id) {
                        do { try await Task.sleep(for: .seconds(voiceOver ? 30 : 8)) }
                        catch { return }
                        if removal?.id == item.id { removal = nil }
                    }
                }
            }
            .animation(reduceMotion ? nil : Motion.quick, value: removal?.id)
    }
}
