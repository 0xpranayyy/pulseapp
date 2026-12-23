import Foundation

// MARK: - Event facts for the front page

public extension Event {
    /// A sports or esports game, as opposed to a question about the world.
    var isGame: Bool { gameId?.value != nil || !(teams ?? []).isEmpty }

    /// "More Markets", "Exact Score" and other side listings of a game. They
    /// repeat the game, so feeds leave them out.
    var isSideListing: Bool { parentEventId?.value != nil }

    /// A game in progress right now.
    var isLiveGame: Bool { live == true && ended != true }

    /// Markets still trading.
    var openMarkets: [Market] { (markets ?? []).filter { $0.closed != true && $0.active != false } }

    /// "2H · 68′", "Q4 · 12:23", "End P1": the game clock as a scoreboard
    /// shows it. Nil when the feed has none.
    var gameClock: String? { Self.clock(period: period, elapsed: elapsed) }

    /// `gameClock` for any period and clock, such as a live feed's.
    public static func clock(period: String?, elapsed: String?) -> String? {
        let p = period?.trimmingCharacters(in: .whitespaces) ?? ""
        let e = elapsed?.trimmingCharacters(in: .whitespaces) ?? ""
        switch (p.isEmpty, e.isEmpty) {
        case (true, true): return nil
        case (false, true): return p
        case (true, false): return e.allSatisfy(\.isNumber) ? "\(e)′" : e
        case (false, false): return e.allSatisfy(\.isNumber) ? "\(p) · \(e)′" : "\(p) · \(e)"
        }
    }

    /// The running score, one figure per team in `teams` order.
    ///
    /// Plain scores arrive as "0-6". Esports send "25-12|1-0|Bo3": round
    /// score, then the series score, which is the one that matters. Anything
    /// else returns nil rather than a guess.
    var scores: [String]? { Self.figures(score: score) }

    /// `scores` for any score text, such as a live feed's.
    public static func figures(score: String?) -> [String]? {
        guard let score, !score.isEmpty else { return nil }
        let parts = score.split(separator: "|").map(String.init)
        let candidate = parts.count >= 2 ? parts[1] : parts[0]
        let figures = candidate.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard figures.count == 2, figures.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else {
            return nil
        }
        return figures
    }

    /// The outcomes worth showing, most likely first.
    ///
    /// - Binary market: just "Yes".
    /// - One market with named outcomes (a US game: "UConn" / "Florida
    ///   Atlantic"): each outcome at its own price.
    /// - Several markets (an election, or a football match's win/draw/win):
    ///   each open market's name at its Yes price. For games only the
    ///   moneyline counts — spreads and totals don't say who wins.
    func topOutcomes(_ limit: Int = 3) -> [OutcomeQuote] {
        var pool = openMarkets
        if isGame {
            let moneyline = pool.filter { $0.sportsMarketType == "moneyline" }
            if !moneyline.isEmpty { pool = moneyline }
        }
        if pool.isEmpty { pool = markets ?? [] }

        if pool.count == 1, let market = pool.first {
            let labels = market.outcomeLabels
            let prices = market.outcomePrices?.doubles ?? []
            let isYesNo = labels.count == 2 && labels[0].lowercased() == "yes"
            if !isYesNo, labels.count == prices.count, labels.count > 1 {
                return zip(labels, prices)
                    .map { OutcomeQuote(label: $0, probability: $1, dayChange: nil, market: market) }
                    .sorted { $0.probability > $1.probability }
                    .prefix(limit).map { $0 }
            }
            guard let p = market.yesProbability else { return [] }
            return [OutcomeQuote(label: "Yes", probability: p, dayChange: market.dayChange, market: market)]
        }

        let quotes = pool.compactMap { market in
            market.yesProbability.map {
                OutcomeQuote(label: market.displayTitle, probability: $0,
                             dayChange: market.dayChange, market: market)
            }
        }
        // On a strike ladder the likeliest strike is the lowest one, priced
        // near 100% and telling nobody anything. The strikes worth seeing
        // are the ones the market is unsure about.
        if isLadder {
            return quotes
                .sorted { abs($0.probability - 0.5) < abs($1.probability - 0.5) }
                .prefix(limit).map { $0 }
        }
        return quotes
            .sorted { $0.probability > $1.probability }
            .prefix(limit).map { $0 }
    }

    /// The single most likely outcome: the headline number for a row.
    var favourite: OutcomeQuote? { topOutcomes(1).first }

    /// Past its end date, or priced as all but certain: still listed by
    /// Gamma while it waits to resolve, but no longer news.
    func isSettled(now: Date = Date()) -> Bool {
        if let end = resolvedEndDate, end <= now { return true }
        if let p = favourite?.probability, p >= 0.985 { return true }
        return false
    }
}

/// An outcome and where it trades.
public struct OutcomeQuote: Hashable, Sendable {
    public let label: String
    /// Price of the outcome, 0–1.
    public let probability: Double
    /// Change over 24 hours, 0–1 scale; nil when unknown.
    public let dayChange: Double?
    public let market: Market
}

// MARK: - Front page curation

/// Picks what the Home screen shows. Pure functions over what Gamma
/// returned, so the rules are tested rather than eyeballed.
public enum HomeFeed {
    /// Games in progress, one card per game, busiest first.
    public static func live(_ events: [Event], limit: Int = 10) -> [Event] {
        var seen = Set<Int>()
        return events
            .filter { $0.isLiveGame && !$0.isSideListing }
            .filter { event in
                guard let game = event.gameId?.value else { return true }
                return seen.insert(game).inserted
            }
            .prefix(limit).map { $0 }
    }

    /// Editorial picks first, then the busiest markets, never a game.
    public static func topStories(featured: [Event], fallback: [Event], now: Date = Date(), limit: Int = 5) -> [Event] {
        var seen = Set<String>()
        return (featured + fallback)
            .filter { !$0.isGame && !$0.isSideListing && !$0.openMarkets.isEmpty && !$0.isSettled(now: now) }
            .filter { seen.insert($0.id).inserted }
            .prefix(limit).map { $0 }
    }

    /// The most traded markets in 24 hours. Live games have their own
    /// section, and side listings would repeat their game.
    public static func trending(_ events: [Event], excluding: Set<String> = [], now: Date = Date(), limit: Int = 8) -> [Event] {
        events
            .filter { !$0.isSideListing && !$0.isLiveGame && !excluding.contains($0.id) && !$0.isSettled(now: now) }
            .prefix(limit).map { $0 }
    }

    /// A market that moved, and by how much.
    public struct Mover: Identifiable, Hashable, Sendable {
        public let event: Event
        public let market: Market
        /// The outcome's name, or the event's title for a plain Yes/No.
        public let label: String
        public let probability: Double
        public let change: Double
        public var id: String { market.id }

        /// The same swing, priced live from the CLOB where it can be.
        public func withLivePrices(_ prices: [String: Double]) -> Mover {
            guard let token = market.yesTokenId, let price = prices[token] else { return self }
            var live = market
            live.livePrice = price
            return Mover(event: event.withLivePrices(prices), market: live, label: label,
                         probability: price, change: change)
        }
    }

    /// The biggest 24-hour swings that mean something.
    ///
    /// Raw swings are dominated by games: an over/under flips 90 points the
    /// moment a goal goes in. So games and side listings are out, a market
    /// needs real money behind it today, and prices pinned near 0 or 100
    /// are left out because they are all but settled. One mover per event.
    public static func movers(
        _ events: [Event],
        minimumVolume: Double = 20_000,
        minimumChange: Double = 0.03,
        limit: Int = 10
    ) -> [Mover] {
        var best: [String: Mover] = [:]
        for event in events where !event.isGame && !event.isSideListing {
            for market in event.openMarkets {
                guard let change = market.dayChange, abs(change) >= minimumChange,
                      let p = market.yesProbability, p >= 0.04, p <= 0.96,
                      (market.volume24hr?.value ?? 0) >= minimumVolume else { continue }
                let label = event.isMultiOutcome ? market.displayTitle : event.displayTitle
                let mover = Mover(event: event, market: market, label: label, probability: p, change: change)
                if let current = best[event.id], abs(current.change) >= abs(change) { continue }
                best[event.id] = mover
            }
        }
        return best.values
            .sorted { abs($0.change) > abs($1.change) }
            .prefix(limit).map { $0 }
    }

    /// Markets with real interest that settle within `window`, soonest first.
    ///
    /// Sorting all of Gamma by end date gives a wall of five-minute crypto
    /// rounds with no volume; drawing from the busiest markets instead keeps
    /// the list to things people are actually waiting on.
    public static func endingSoon(
        _ events: [Event],
        now: Date = Date(),
        window: TimeInterval = 7 * 24 * 3600,
        minimumVolume: Double = 10_000,
        limit: Int = 6
    ) -> [Event] {
        var seen = Set<String>()
        return events
            .filter { !$0.isGame && !$0.isSideListing && ($0.volume24h ?? 0) >= minimumVolume }
            .filter { event in
                guard let end = event.resolvedEndDate else { return false }
                return end > now && end <= now.addingTimeInterval(window)
            }
            .filter { seen.insert($0.id).inserted }
            .sorted { ($0.resolvedEndDate ?? .distantFuture) < ($1.resolvedEndDate ?? .distantFuture) }
            .prefix(limit).map { $0 }
    }
}

// MARK: - Welcome stories

/// One moment the first screen shows, from what is trading right now.
public struct WelcomeStory: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// A game being played now.
        case live
        /// A market that settles within the day.
        case endingToday
        /// A game that starts later today.
        case tonight
        /// One of the busiest markets, when the day has nothing else.
        case trending
    }

    public let kind: Kind
    public let event: Event
    public var id: String { event.id }

    public init(kind: Kind, event: Event) {
        self.kind = kind
        self.event = event
    }
}

public extension HomeFeed {
    /// Up to three moments for the welcome, one of each kind where the day
    /// has one: a live game, a market ending within `endingWindow`, and a
    /// game starting within `tonightWindow`. Busiest markets fill the rest.
    /// Only games with prices on both sides, and questions still in play
    /// (a lead between 8% and 92%), qualify: a foregone answer says nothing.
    public static func welcomeStories(
        _ events: [Event],
        now: Date = Date(),
        endingWindow: TimeInterval = 24 * 3600,
        tonightWindow: TimeInterval = 16 * 3600,
        limit: Int = 3
    ) -> [WelcomeStory] {
        let usable = events.filter { !$0.isSideListing && !$0.openMarkets.isEmpty }
        func inPlay(_ event: Event) -> Bool {
            guard let p = event.topOutcomes(1).first?.probability else { return false }
            return p >= 0.08 && p <= 0.92
        }
        var stories: [WelcomeStory] = []
        var used = Set<String>()
        func add(_ kind: WelcomeStory.Kind, _ event: Event?) {
            guard let event, stories.count < limit, used.insert(event.id).inserted else { return }
            stories.append(WelcomeStory(kind: kind, event: event))
        }

        // A live game only while its result is still open: a 5-2 in the
        // 90th minute is over in all but name.
        add(.live, live(usable, limit: 20).first { event in
            let sides = event.gameSides
            guard sides.count >= 2, event.scores != nil,
                  let top = sides.map(\.probability).max() else { return false }
            return top <= 0.92
        })
        add(.endingToday, endingSoon(usable, now: now, window: endingWindow, limit: 10).first(where: inPlay))
        add(.tonight, usable.first { event in
            guard event.isGame, !event.isLiveGame, event.ended != true, event.gameSides.count >= 2,
                  let start = PolyDate.parse(event.startTime) ?? PolyDate.parse(event.startDate)
            else { return false }
            return start > now && start <= now.addingTimeInterval(tonightWindow)
        })
        for event in usable where !event.isGame && !event.isSettled(now: now) && inPlay(event) {
            add(.trending, event)
        }
        return stories
    }
}
