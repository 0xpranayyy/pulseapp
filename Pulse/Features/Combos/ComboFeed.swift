import SwiftUI
import Observation
import PulseCore

/// What the builder lists.
enum ComboTopic: Hashable {
    case all, sport(SportFamily), world

    var title: String {
        switch self {
        case .all: "All"
        case .sport(let family): family.title
        case .world: "World"
        }
    }
}

/// Every game and question Polymarket takes in combos right now.
@MainActor
@Observable
final class ComboFeedModel: HomeTopicModel {
    private(set) var live: [ComboGame] = []
    private(set) var upcoming: [ComboGame] = []
    private(set) var world: [ComboGame] = []
    private(set) var state: TopicState = .loading
    var topic: ComboTopic = .all

    private(set) var results: [ComboGame] = []
    private(set) var searched = ""

    var isEmpty: Bool { live.isEmpty && upcoming.isEmpty && world.isEmpty }

    /// The sports with games now, the busiest first, then the world.
    var topics: [ComboTopic] {
        let counts = Dictionary(grouping: live + upcoming) { $0.event.sportFamily ?? .other }.mapValues(\.count)
        let sports = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.rawValue < $1.key.rawValue }
        return [.all] + sports.map { .sport($0.key) } + (world.isEmpty ? [] : [.world])
    }

    @ObservationIgnored private let gamma: GammaService
    @ObservationIgnored private let clob: ClobService

    init(gamma: GammaService, clob: ClobService) {
        self.gamma = gamma
        self.clob = clob
    }

    func shown(_ games: [ComboGame]) -> [ComboGame] {
        switch topic {
        case .all: games
        case .sport(let family): games.filter { ($0.event.sportFamily ?? .other) == family }
        case .world: []
        }
    }

    func load() async {
        async let playing = try? gamma.events(limit: 40, sort: .volume24hr, live: true)
        async let politics = try? gamma.events(limit: 40, sort: .volume24hr, tagSlug: "politics")
        async let abroad = try? gamma.events(limit: 40, sort: .volume24hr, tagSlug: "geopolitics")
        let next: Result<[Event], Error>
        do { next = .success(try await gamma.upcomingGames(within: 48 * 3600, limit: 80)) } catch { next = .failure(error) }
        let (now, home, away) = await (playing, politics, abroad)
        guard !Task.isCancelled else { return }

        // A big game has three hundred markets: sort them off the main thread.
        typealias Made = (live: [ComboGame]?, soon: [ComboGame]?, world: [ComboGame]?)
        let made = await Task.detached(priority: .userInitiated) { () -> Made in
            func games(_ events: [Event]?) -> [ComboGame]? { events.map { $0.compactMap(ComboCatalog.game) } }
            var seen = Set<String>()
            let questions = home == nil && away == nil ? nil
                : ((home ?? []) + (away ?? [])).filter { !$0.isGame && !$0.isSettled() && seen.insert($0.id).inserted }
            return (live: games(now.map { HomeFeed.live($0, limit: 30).filter { !$0.gameSides.isEmpty } }),
                    soon: games((try? next.get()).map { HomeFeed.upcoming($0) }), world: games(questions).map { all in
                        all.filter(\.isOpen) + all.filter { !$0.isOpen }
                    })
        }.value
        guard !Task.isCancelled else { return }

        let playingIds = Set((made.live ?? live).map(\.id))
        live = made.live ?? live
        upcoming = (made.soon ?? upcoming).filter { !playingIds.contains($0.id) }
        world = made.world ?? world
        if !topics.contains(topic) { topic = .all }
        if case .failure(let error) = next, isEmpty {
            if case .cancelled? = error as? APIError { return }
            state = .failed(ScreenProblem(error, fallback: "Couldn’t load games. Pull down to try again."))
        } else {
            state = .loaded
        }
        await refreshPrices()
    }

    func refreshPrices() async {
        let legs = (live + upcoming + world + results).flatMap(\.legs)
        let priced = await Self.prices(legs, clob: clob)
        guard let priced, !Task.isCancelled else { return }
        func fresh(_ games: [ComboGame]) -> [ComboGame] {
            games.map { $0.repriced(chances: priced.chances, asks: priced.asks) }
        }
        let next = (fresh(live), fresh(upcoming), fresh(world), fresh(results))
        if next.0 != live { live = next.0 }
        if next.1 != upcoming { upcoming = next.1 }
        if next.2 != world { world = next.2 }
        if next.3 != results { results = next.3 }
    }

    static func prices(_ legs: [ComboLeg], clob: ClobService) async -> (chances: [String: Double], asks: [String: Double])? {
        guard !legs.isEmpty else { return nil }
        async let chances = clob.quotes(tokenIds: Array(Set(legs.compactMap(\.priceToken))))
        async let asks = clob.buyPrices(tokenIds: legs.compactMap(\.token))
        let found = await (chances, asks)
        return found.0.isEmpty && found.1.isEmpty ? nil : found
    }

    func search(_ text: String) async {
        let term = text.trimmingCharacters(in: .whitespaces)
        guard term.count > 1 else {
            results = []
            searched = ""
            return
        }
        try? await Task.sleep(for: .seconds(0.3))
        guard !Task.isCancelled, let events = try? await gamma.search(term, limit: 40), !Task.isCancelled else { return }
        results = await Task.detached(priority: .userInitiated) { events.compactMap(ComboCatalog.game) }.value
        searched = term
    }
}

/// Everything one game offers, its players' lines included.
@MainActor
@Observable
final class ComboGameModel {
    private(set) var event: Event
    private(set) var sections: [ComboSection] = []
    private(set) var isLoading = true
    var section: String?

    var current: ComboSection? { sections.first { $0.id == section } ?? sections.first }

    @ObservationIgnored private let gamma: GammaService
    @ObservationIgnored private let clob: ClobService

    init(event: Event, gamma: GammaService, clob: ClobService) {
        self.event = event
        self.gamma = gamma
        self.clob = clob
    }

    func run() async {
        await arrange()
        if event.mayHaveLinkedMarkets, let linked = try? await gamma.linkedEvents(parentId: event.id),
           !linked.isEmpty, !Task.isCancelled {
            event = event.mergingLinked(linked)
            await arrange()
        }
        isLoading = false
        while !Task.isCancelled {
            await refreshPrices()
            try? await Task.sleep(for: .seconds(10))
        }
    }

    private func arrange() async {
        let event = event
        let made = await Task.detached(priority: .userInitiated) { ComboCatalog.sections(event) }.value
        guard !Task.isCancelled else { return }
        sections = made
    }

    /// Only the section on screen.
    func refreshPrices() async {
        guard let current else { return }
        let legs = current.ladders.flatMap { $0.offers.flatMap(\.legs) }
        guard let priced = await ComboFeedModel.prices(legs, clob: clob), !Task.isCancelled,
              let place = sections.firstIndex(where: { $0.id == current.id }) else { return }
        let next = sections[place].ladders.map { $0.repriced(chances: priced.chances, asks: priced.asks) }
        if next != sections[place].ladders { sections[place].ladders = next }
    }
}
