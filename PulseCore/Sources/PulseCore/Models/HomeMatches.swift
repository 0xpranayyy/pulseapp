import Foundation

// What the cards and tabs on Home show: matches, the schedule, new
// markets, price ladders and short up-or-down calls. Pure functions over
// what Gamma returned, like the rest of `HomeFeed`.

// MARK: - A match

public extension Event {
    /// When the game starts. `startDate` is when Polymarket listed it, so
    /// it never stands in here.
    var gameStart: Date? { PolyDate.parse(startTime) }

    /// Priced on both sides with neither side all but through.
    var isOpenMatch: Bool {
        let teams = gameSides.filter { $0.kind != .draw }
        guard teams.count == 2, ended != true else { return false }
        return gameSides.allSatisfy { $0.probability <= 0.95 }
    }

    /// The one figure a scoreboard would show: "1–0", or the games in the
    /// set being played, "4–5". Nil when the feed has no score.
    var matchScore: String? {
        if let sets = setScores, let a = sets.first?.last, let b = sets.last?.last { return "\(a)–\(b)" }
        guard let scores else { return nil }
        return scores.joined(separator: "–")
    }
}

/// How the start of a match reads: relative to today, in the reader's zone.
public enum MatchDay: Hashable, Sendable {
    case today, tonight, tomorrow, later

    public init(_ start: Date, now: Date = Date(), calendar: Calendar = .current) {
        if calendar.isDate(start, inSameDayAs: now) {
            self = calendar.component(.hour, from: start) >= 18 ? .tonight : .today
        } else if let next = calendar.date(byAdding: .day, value: 1, to: now),
                  calendar.isDate(start, inSameDayAs: next) {
            self = .tomorrow
        } else {
            self = .later
        }
    }
}

public extension HomeFeed {
    /// The cards at the top of Home: games in play whose result is still
    /// open, then the biggest games still to start, most traded first.
    /// A game that's all but over only shows when there's nothing else.
    public static func matches(live: [Event], upcoming: [Event], now: Date = Date(),
                        liveLimit: Int = 4, limit: Int = 8) -> [Event] {
        let playing = self.live(live, limit: 100).filter { $0.gameSides.count >= 2 }
        let current = playing.filter(\.isOpenMatch).prefix(liveLimit)
        let next = self.upcoming(upcoming, now: now)
            .filter(\.isOpenMatch)
            .sorted { ($0.volume24h ?? 0) > ($1.volume24h ?? 0) }
        let cards = Array((current + next).prefix(limit))
        return cards.isEmpty ? Array(playing.prefix(1)) : cards
    }

    /// The new values in the order already on screen, when the same events
    /// are still there: a refresh never shuffles cards under a thumb.
    public static func steady(_ shown: [Event], _ next: [Event]) -> [Event] {
        guard shown.count == next.count, Set(shown.map(\.id)) == Set(next.map(\.id)) else { return next }
        let byId = Dictionary(next.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return shown.compactMap { byId[$0.id] }
    }

    /// Games that haven't started, each once, soonest first.
    public static func upcoming(_ events: [Event], now: Date = Date()) -> [Event] {
        var seen = Set<Int>()
        return events
            .filter { !$0.isSideListing && !$0.isLiveGame && $0.ended != true && $0.gameSides.count >= 2 }
            .filter { ($0.gameStart ?? .distantPast) > now }
            .filter { event in
                guard let game = event.gameId?.value else { return true }
                return seen.insert(game).inserted
            }
            .sorted { ($0.gameStart ?? .distantFuture) < ($1.gameStart ?? .distantFuture) }
    }

    /// One day of games.
    public struct Fixtures: Identifiable, Hashable, Sendable {
        /// Midnight at the start of the day.
        public let day: Date
        public let games: [Event]
        public var id: Date { day }
    }

    /// Upcoming games by day, days in order and games by start time.
    public static func fixtures(_ events: [Event], now: Date = Date(), calendar: Calendar = .current) -> [Fixtures] {
        Dictionary(grouping: upcoming(events, now: now)) { calendar.startOfDay(for: $0.gameStart ?? now) }
            .map { Fixtures(day: $0.key, games: $0.value) }
            .sorted { $0.day < $1.day }
    }

    // MARK: New

    /// Markets listed lately that people are already trading, newest first.
    /// Games and the rounds that repeat every hour or day aren't news.
    public static func newest(_ events: [Event], now: Date = Date(),
                       minimumVolume: Double = 1_000, limit: Int = 30) -> [Event] {
        var seen = Set<String>()
        return events
            .filter { event in
                !event.isGame && !event.isSideListing && !event.openMarkets.isEmpty
                    && !event.isSettled(now: now) && !event.isRecurring
                    && (event.volumeTotal ?? 0) >= minimumVolume
            }
            .filter { seen.insert($0.id).inserted }
            .sorted { (PolyDate.parse($0.startDate) ?? .distantPast) > (PolyDate.parse($1.startDate) ?? .distantPast) }
            .prefix(limit).map { $0 }
    }

    /// The new Yes/No question to lead with: the most traded one whose
    /// answer is still open.
    public static func newLead(_ events: [Event]) -> Event? {
        events
            .filter { event in
                guard !event.isMultiOutcome, let p = event.primaryMarket?.yesProbability else { return false }
                return p >= 0.12 && p <= 0.88
            }
            .max { ($0.volumeTotal ?? 0) < ($1.volumeTotal ?? 0) }
    }

    // MARK: Crypto

    /// Polymarket lists the same price question by day, week, month and
    /// year. The busiest for each coin stands for the rest.
    public static func onePricePerCoin(_ events: [Event]) -> [Event] {
        var seen = Set<String>()
        return events.filter { event in
            guard (event.tags ?? []).contains(where: { $0.slug == "crypto-prices" }),
                  let coin = coins.first(where: { (event.title ?? "").contains($0) }) else { return true }
            return seen.insert(coin).inserted
        }
    }

    /// The price question to draw as a scale: this month's if there is one,
    /// or else the one with the most prices still open.
    public static func ladderEvent(_ events: [Event], now: Date = Date(), calendar: Calendar = .current) -> Event? {
        let month = months[calendar.component(.month, from: now) - 1]
        let ladders = events.filter { $0.ladder().count >= 3 }
        return ladders.first { ($0.title ?? "").hasSuffix("in \(month)?") }
            ?? ladders.enumerated().max {
                ($0.element.ladder().count, -$0.offset) < ($1.element.ladder().count, -$1.offset)
            }?.element
    }

    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August",
                                 "September", "October", "November", "December"]

    /// One "up or down" call: a coin and the short window it's about.
    public struct UpDown: Identifiable, Hashable, Sendable {
        public let event: Event
        public let market: Market
        public let coin: String
        public let opens: Date
        public let closes: Date
        public var up: Double { market.yesProbability ?? 0.5 }
        public var id: String { event.id }

        public func withLivePrices(_ prices: [String: Double]) -> UpDown {
            let live = event.withLivePrices(prices)
            guard let market = live.primaryMarket else { return self }
            return UpDown(event: live, market: market, coin: coin, opens: opens, closes: closes)
        }
    }

    private static let coins = ["Bitcoin", "Ethereum", "Solana", "XRP", "Dogecoin", "BNB"]

    /// The next call for each big coin, Bitcoin first. A window with less
    /// than `runway` left is too close to closing to trade, so the one
    /// after it takes its place.
    public static func upDown(_ events: [Event], now: Date = Date(), runway: TimeInterval = 120) -> [UpDown] {
        let calls = events.compactMap { event -> UpDown? in
            guard let title = event.title, let cut = title.range(of: " Up or Down"),
                  let market = event.openMarkets.first,
                  market.outcomeLabels.first?.lowercased() == "up",
                  let opens = event.gameStart, let closes = event.resolvedEndDate,
                  closes > opens, closes > now.addingTimeInterval(runway) else { return nil }
            return UpDown(event: event, market: market, coin: String(title[..<cut.lowerBound]),
                          opens: opens, closes: closes)
        }
        return coins.compactMap { coin in
            calls.filter { $0.coin == coin }.min { $0.closes < $1.closes }
        }
    }
}

public extension Event {
    /// Listed over and over (hourly prices, daily temperatures).
    var isRecurring: Bool {
        (tags ?? []).contains { ["recurring", "hide-from-new"].contains($0.slug?.lowercased() ?? "") }
    }

    /// Polymarket keeps these off its own "New" page: hourly and daily
    /// prices, today's temperature, this week's post count. A Fed decision
    /// also recurs, but it is news.
    var isRoutine: Bool {
        (tags ?? []).contains {
            ["hide-from-new", "tweets-markets", "daily-temperature"].contains($0.slug?.lowercased() ?? "")
        }
    }

    /// "What price will Bitcoin hit in December?" as a heading: "Bitcoin in
    /// December". Any other title is left as it is.
    var ladderTitle: String {
        let start = "What price will "
        guard let title, title.hasPrefix(start), let hit = title.range(of: " hit ") else { return displayTitle }
        let coin = title[title.index(title.startIndex, offsetBy: start.count)..<hit.lowerBound]
        return "\(coin) \(title[hit.upperBound...])".trimmingCharacters(in: CharacterSet(charactersIn: "? "))
    }

    /// One price a coin or stock could reach.
    struct Rung: Identifiable, Hashable, Sendable {
        public let market: Market
        /// "52,500", as Polymarket writes it.
        public let strike: String
        public let rises: Bool
        public let probability: Double
        public var id: String { market.id }
    }

    /// "What price will Bitcoin hit in December?" lists dozens of strikes,
    /// each marked ↑ or ↓. The ones worth seeing are the nearest that
    /// aren't settled: highest first, so it reads like a price scale.
    /// Empty for any other market.
    func ladder(above: Int = 3, below: Int = 2) -> [Rung] {
        func value(_ rung: Rung) -> Double {
            Double(rung.strike.filter { $0.isNumber || $0 == "." }) ?? 0
        }
        let rungs = openMarkets.compactMap { market -> Rung? in
            let title = (market.groupItemTitle ?? "").trimmingCharacters(in: .whitespaces)
            guard let arrow = title.first, arrow == "↑" || arrow == "↓",
                  let p = market.yesProbability else { return nil }
            let strike = title.dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: " $"))
            guard !strike.isEmpty else { return nil }
            return Rung(market: market, strike: strike, rises: arrow == "↑", probability: p)
        }
        guard rungs.count >= 4 else { return [] }
        let open = rungs.filter { $0.probability > 0.02 && $0.probability < 0.985 }
        let up = open.filter(\.rises).sorted { value($0) < value($1) }.prefix(above).reversed()
        let down = open.filter { !$0.rises }.sorted { value($0) > value($1) }.prefix(below)
        return Array(up) + Array(down)
    }
}
