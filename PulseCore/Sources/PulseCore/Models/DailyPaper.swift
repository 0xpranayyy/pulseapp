import Foundation

// MARK: - The Pulse, a paper a day

/// One day's edition: what happened on Polymarket, made from its own numbers.
///
/// An edition is printed once and then kept, like a real paper, so what
/// someone read at breakfast still says the same thing at lunch. Prices in it
/// are the prices when it was printed; a story opens the live market.
///
/// Every sentence comes from a fixed pattern filled with data. Nothing here
/// says why something happened, because the data doesn't know.
public struct DailyPaper: Codable, Equatable, Sendable {
    /// Bumped when a saved edition can't be read by newer code.
    public static let currentFormat = 1
    public var format = DailyPaper.currentFormat

    /// The day it belongs to, as `CallDay.key` writes it.
    public let day: String
    public let printedAt: Date
    public let lead: Lead?
    public let briefs: [Move]
    /// Traded in a day across the `topics` busiest topics.
    public let traded: Double
    public let topics: Int
    public let rising: [Move]
    public let falling: [Move]
    public let busiest: [Busy]
    public let fresh: [Fresh]
    public let freshCount: Int
    public let games: [Game]
    public let results: [Result]
    public let forecasts: [Forecast]

    /// The market a story opens.
    /// The paper's day turns at five in the morning, so reading at one a.m.
    /// still shows the last edition, not a new one with nothing in it.
    public static func day(for now: Date, calendar: Calendar = .current) -> String {
        CallDay.key(now.addingTimeInterval(-5 * 3600), calendar: calendar)
    }

    public struct Link: Codable, Hashable, Sendable {
        public let eventId: String
        public init(eventId: String) { self.eventId = eventId }
    }

    /// A price that moved in the last day.
    public struct Move: Codable, Hashable, Sendable, Identifiable {
        public let id: String
        public let headline: String
        public let was: Double
        public let now: Double
        public let volume: Double
        public let link: Link
        public let tokenId: String?

        /// The change between the two whole percentages on the page, so the
        /// three numbers always agree.
        public var points: Int { Self.whole(now) - Self.whole(was) }
        static func whole(_ p: Double) -> Int { Int((p * 100).rounded()) }
    }

    public struct Busy: Codable, Hashable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let traded: Double
        public var link: Link { Link(eventId: id) }
    }

    /// A question listed in the last couple of days.
    public struct Fresh: Codable, Hashable, Sendable, Identifiable {
        public let id: String
        public let question: String
        public let chance: Double
        public let listedAt: Date
        public var link: Link { Link(eventId: id) }
    }

    public struct Game: Codable, Hashable, Sendable, Identifiable {
        public let id: String
        public let home: String
        public let away: String
        public let homeChance: Double
        public let awayChance: Double
        public let drawChance: Double?
        public let startsAt: Date
        public var link: Link { Link(eventId: id) }
    }

    /// A market that settled, with what it cost a day before.
    public struct Result: Codable, Hashable, Sendable, Identifiable {
        public let id: String
        /// The side the market favoured a day before.
        public let favourite: String
        public let other: String
        public let favouriteChance: Double
        public let favouriteWon: Bool
        /// Who-wins, as against a Yes/No question.
        public let isGame: Bool
        public let question: String
        public let volume: Double
        public let settledAt: Date
        public let link: Link
        public let favouriteTokenId: String?

        public var winner: String { favouriteWon ? favourite : other }
        public var loser: String { favouriteWon ? other : favourite }
        /// The underdog's chance, as the other half of the printed number.
        public var underdogChance: Double { 1 - (favouriteChance * 100).rounded() / 100 }

        /// What the market believed: "Paul to beat Doumbé", "Bitcoin to
        /// reach $50,000 today".
        public var belief: String {
            if isGame { return "\(favourite) to beat \(other)" }
            return PaperHeadline.line(question)
        }
        /// What a wrong Yes/No favourite turned into.
        public var correction: String {
            if isGame { return "\(other) won" }
            return favourite.lowercased() == "yes" ? "It didn’t happen" : "It happened"
        }
    }

    /// Something the market expects by a date.
    public struct Forecast: Codable, Hashable, Sendable, Identifiable {
        public let id: String
        public let headline: String
        public let chance: Double
        public let due: Date
        public let link: Link
    }

    /// The front page's story.
    public struct Lead: Codable, Equatable, Sendable {
        public enum Story: Codable, Equatable, Sendable {
            case upset(Result)
            case move(Move)
        }
        public let story: Story
        /// The odds the story is about, oldest first.
        public let chart: [PricePoint]

        public var link: Link {
            switch story {
            case .upset(let result): result.link
            case .move(let move): move.link
            }
        }

        public var headline: String {
            switch story {
            case .upset(let result) where result.isGame:
                return "Money on \(result.favourite). \(result.winner) won."
            case .upset(let result):
                return "\(result.belief)? \(result.correction)."
            case .move(let move):
                if move.was < 0.5, move.now >= 0.5 { return "\(move.headline), the market now thinks" }
                if move.was >= 0.5, move.now < 0.5 { return "\(move.headline)? Now unlikely" }
                return move.headline
            }
        }

        /// The favourite's last high and the moment its chance was gone.
        public var collapse: (from: PricePoint, to: PricePoint)? {
            guard case .upset = story else { return nil }
            return Self.collapse(in: chart)
        }

        static func collapse(in chart: [PricePoint]) -> (from: PricePoint, to: PricePoint)? {
            // The end is the last time it fell under 1% and stayed there.
            guard let last = chart.last, last.p < 0.01 else { return nil }
            let end = (chart.lastIndex { $0.p >= 0.01 } ?? -1) + 1
            guard end > 0, end < chart.count else { return nil }
            let window = chart[..<end].filter { chart[end].t - $0.t <= 3 * 3600 }
            guard let peak = window.max(by: { ($0.p, $0.t) < ($1.p, $1.t) }), peak.p >= 0.5 else { return nil }
            return (peak, chart[end])
        }

        /// Two short sentences of numbers.
        public var summary: String {
            switch story {
            case .upset(let result):
                let traded = "\(Format.compactCurrency(result.volume)) was traded."
                guard result.isGame else {
                    let said = Format.probability(result.favourite.lowercased() == "yes"
                                                  ? result.favouriteChance : result.underdogChance)
                    return "The market gave it \(said) a day before. \(traded)"
                }
                if let fall = collapse {
                    let minutes = max(1, (fall.to.t - fall.from.t) / 60)
                    let span = minutes < 100 ? "\(minutes) \(minutes == 1 ? "minute" : "minutes")"
                                             : "\(Int((Double(minutes) / 60).rounded())) hours"
                    return "\(result.favourite) went from \(Format.probability(fall.from.p)) to nothing in \(span). \(traded)"
                }
                return "\(result.favourite) had a \(Format.probability(result.favouriteChance)) chance a day before. \(traded)"
            case .move(let move):
                return "The chance went from \(Format.probability(move.was)) to \(Format.probability(move.now)) in a day. "
                    + "\(Format.compactCurrency(move.volume)) was traded."
            }
        }
    }
}

// MARK: - Pages

public extension DailyPaper {
    enum Page: String, CaseIterable, Sendable {
        case front, markets, new, sport, corrections, tomorrow
    }

    /// Only the pages with something on them: a quiet day has a thin paper,
    /// not an empty page.
    var pages: [Page] {
        Page.allCases.filter { page in
            switch page {
            case .front: true
            case .markets: !rising.isEmpty || !falling.isEmpty || !busiest.isEmpty
            case .new: !fresh.isEmpty
            case .sport: !games.isEmpty || !upsets.isEmpty
            case .corrections: results.count >= 5
            case .tomorrow: !forecastDays.isEmpty
            }
        }
    }

    /// Enough to be worth printing.
    var isWorthReading: Bool { lead != nil && pages.count >= 3 }

    var favouritesRight: Int { results.count { $0.favouriteWon } }

    /// Games the underdog won, least expected first.
    var upsets: [Result] {
        Array(results.filter { $0.isGame && !$0.favouriteWon && $0.favouriteChance >= 0.6 }
            .sorted { $0.favouriteChance > $1.favouriteChance }.prefix(3))
    }

    /// What the market was surest of and got wrong.
    var misses: [Result] {
        Array(results.filter { !$0.favouriteWon && $0.favouriteChance >= 0.55 }
            .sorted { $0.favouriteChance > $1.favouriteChance }.prefix(5))
    }

    /// The dates the last page can be turned to: each one a date some story
    /// is due by.
    var forecastDays: [Date] {
        var seen = Set<Date>()
        return forecasts.map(\.due).sorted().filter { seen.insert($0).inserted }
    }

    /// The front page for a date: stories due by then, the latest to be
    /// settled first in line, biggest headline to the likeliest.
    func forecasts(by date: Date, limit: Int = 4) -> [Forecast] {
        let due = forecasts.filter { $0.due <= date }.sorted { ($0.due, $0.chance) > ($1.due, $1.chance) }
        return due.prefix(limit).sorted { $0.chance > $1.chance }
    }
}

// MARK: - Editing

/// A settled market, read from the small `/markets` answer.
public struct SettledMarket: Decodable, Sendable {
    struct Parent: Decodable, Sendable { let id: String }
    let id: String
    let question: String?
    let outcomes: JSONStringArray?
    let outcomePrices: JSONStringArray?
    let clobTokenIds: JSONStringArray?
    let volumeNum: LenientDouble?
    let closedTime: String?
    let sportsMarketType: String?
    let events: [Parent]?

    var tokenIds: [String] { clobTokenIds?.values ?? [] }
    var settledAt: Date? { closedTime.flatMap(PaperEditor.settledDate) }
}

/// Chooses and orders the stories. Pure, so a day can be tested.
public enum PaperEditor {
    /// "2026-12-25 01:06:19.911291+00", or the ordinary ISO form.
    static func settledDate(_ text: String) -> Date? {
        if let date = PolyDate.parse(text) { return date }
        let seconds = text.replacingOccurrences(of: " ", with: "T").prefix(19)
        return PolyDate.parse(seconds + "Z")
    }

    // MARK: Prices that moved

    static func moves(_ events: [Event], minimumVolume: Double = 25_000) -> [DailyPaper.Move] {
        var best: [String: DailyPaper.Move] = [:]
        for event in events where !event.isGame && !event.isSideListing && !event.isRoutine {
            for market in event.openMarkets {
                guard let question = market.question, !PaperHeadline.isPlaceholder(question),
                      market.outcomeLabels.map({ $0.lowercased() }) == ["yes", "no"],
                      let now = market.yesProbability, let change = market.oneDayPriceChange?.value,
                      let volume = market.volume24hr?.value, volume >= minimumVolume,
                      abs(change) >= 0.03 else { continue }
                let was = now - change
                guard was >= 0, was <= 1 else { continue }
                let move = DailyPaper.Move(
                    id: market.id, headline: PaperHeadline.line(question), was: was, now: now, volume: volume,
                    link: .init(eventId: event.id), tokenId: market.yesTokenId)
                // One line a subject: Bitcoin alone lists dozens of prices.
                let subject = PaperHeadline.subject(question)
                if let other = best[subject], weight(other) >= weight(move) { continue }
                best[subject] = move
            }
        }
        // One line an event too: a race's candidates move against each other.
        var events = Set<String>()
        return best.values.sorted { (weight($0), $0.id) > (weight($1), $1.id) }
            .filter { events.insert($0.link.eventId).inserted }
    }

    /// How much of a story a change is: its size, and how many cared.
    private static func weight(_ move: DailyPaper.Move) -> Double {
        abs(move.now - move.was) * log10(max(10, move.volume))
    }

    private static func weight(_ result: DailyPaper.Result) -> Double {
        result.favouriteChance * log10(max(10, result.volume))
    }

    // MARK: Results

    /// - Parameter chanceBefore: the first outcome's price a day before it
    ///   settled, by market id.
    static func results(_ markets: [SettledMarket], chanceBefore: [String: Double]) -> [DailyPaper.Result] {
        var games = Set<String>()
        return markets.compactMap { market -> DailyPaper.Result? in
            guard isWhole(market), let settled = market.settledAt, let event = market.events?.first,
                  let labels = market.outcomes?.values, let won = market.outcomePrices?.values.first,
                  let before = chanceBefore[market.id], before != 0.5, let question = market.question,
                  !PaperHeadline.isPlaceholder(question) else { return nil }
            let first = before > 0.5
            let isGame = labels[0].lowercased() != "yes"
            // A soccer match has a Yes/No for each team and the draw; count
            // the match once.
            if market.sportsMarketType == "moneyline", !games.insert(event.id).inserted { return nil }
            return DailyPaper.Result(
                id: market.id, favourite: labels[first ? 0 : 1], other: labels[first ? 1 : 0],
                favouriteChance: first ? before : 1 - before,
                favouriteWon: (won == "1") == first, isGame: isGame, question: question,
                volume: market.volumeNum?.value ?? 0, settledAt: settled, link: .init(eventId: event.id),
                favouriteTokenId: market.tokenIds.count == 2 ? market.tokenIds[first ? 0 : 1] : nil)
        }
    }

    /// Settled all the way to one side: not cancelled or split.
    static func isWhole(_ market: SettledMarket) -> Bool {
        guard let labels = market.outcomes?.values, labels.count == 2,
              let prices = market.outcomePrices?.values else { return false }
        return prices == ["1", "0"] || prices == ["0", "1"]
    }

    /// Who-wins and ordinary questions, settled inside the window. Spreads
    /// and totals repeat their game, and minute-by-minute rounds are noise.
    static func worthChecking(_ markets: [SettledMarket], now: Date, window: TimeInterval = 36 * 3600,
                              limit: Int = 40) -> [SettledMarket] {
        var seen = Set<String>()
        return markets
            .filter { market in
                guard seen.insert(market.id).inserted, isWhole(market), let settled = market.settledAt,
                      settled <= now, now.timeIntervalSince(settled) <= window else { return false }
                let kind = market.sportsMarketType ?? ""
                return (kind.isEmpty || kind == "moneyline")
                    && !(market.question ?? "").contains("Up or Down")
            }
            .sorted { ($0.volumeNum?.value ?? 0) > ($1.volumeNum?.value ?? 0) }
            .prefix(limit).map { $0 }
    }

    // MARK: Other pages

    static func fresh(_ events: [Event], now: Date) -> [DailyPaper.Fresh] {
        let stories = events.compactMap { event -> DailyPaper.Fresh? in
            guard !event.isGame, !event.isSideListing, !event.isRecurring, !event.isSettled(now: now),
                  let listed = PolyDate.parse(event.startDate), now.timeIntervalSince(listed) <= 60 * 3600,
                  let market = event.openMarkets.filter({ ($0.yesProbability ?? 0) <= 0.97 })
                    .max(by: { ($0.yesProbability ?? 0) < ($1.yesProbability ?? 0) }),
                  let chance = market.yesProbability, chance >= 0.03,
                  let question = market.question, !PaperHeadline.isPlaceholder(question) else { return nil }
            return DailyPaper.Fresh(id: event.id, question: question, chance: chance, listedAt: listed)
        }
        let traded = Dictionary(events.map { ($0.id, $0.volumeTotal ?? 0) }, uniquingKeysWith: max)
        var seen = Set<String>()
        return stories.filter { seen.insert($0.id).inserted }
            .sorted { (traded[$0.id] ?? 0, $0.id) > (traded[$1.id] ?? 0, $1.id) }
    }

    /// The short name the market itself uses, "Spurs", as the results do. A
    /// soccer side's own market only says Yes, so it keeps the team's name.
    private static func name(_ side: GameSide) -> String {
        let labels = side.market.outcomeLabels
        guard labels.count == 2, labels[0].lowercased() != "yes" else { return side.label }
        return labels[side.buysFirstOutcome ? 0 : 1]
    }

    static func games(_ events: [Event], now: Date, limit: Int = 5) -> [DailyPaper.Game] {
        let soon: [Event] = HomeFeed.upcoming(events, now: now)
            .filter { ($0.gameStart ?? .distantFuture) <= now.addingTimeInterval(24 * 3600) }
        let busiest = soon.sorted { ($0.volumeTotal ?? 0) > ($1.volumeTotal ?? 0) }.prefix(limit)
        let games: [DailyPaper.Game] = busiest.compactMap { event in
            let sides = event.gameSides
            let teams = sides.filter { $0.kind != .draw }
            guard teams.count == 2, let start = event.gameStart else { return nil }
            return DailyPaper.Game(
                id: event.id, home: name(teams[0]), away: name(teams[1]),
                homeChance: teams[0].probability, awayChance: teams[1].probability,
                drawChance: sides.first { $0.kind == .draw }?.probability, startsAt: start)
        }
        return games.sorted { $0.startsAt < $1.startsAt }
    }

    /// Things the market thinks will happen. Likelier than not, not already
    /// certain, and only questions that make a proper headline.
    static func forecasts(_ events: [Event], now: Date, calendar: Calendar = .current) -> [DailyPaper.Forecast] {
        var subjects = Set<String>()
        return events
            .filter { !$0.isGame && !$0.isSideListing && !$0.isRoutine }
            .compactMap { event -> DailyPaper.Forecast? in
                event.openMarkets.compactMap { market -> DailyPaper.Forecast? in
                    guard let question = market.question, !PaperHeadline.isPlaceholder(question),
                          let chance = market.yesProbability, chance >= 0.5, chance <= 0.97,
                          let headline = PaperHeadline.statement(question, dated: false),
                          let due = market.resolvedEndDate ?? event.resolvedEndDate,
                          due > now.addingTimeInterval(24 * 3600),
                          due < now.addingTimeInterval(550 * 24 * 3600) else { return nil }
                    return DailyPaper.Forecast(id: market.id, headline: headline, chance: chance,
                                               due: calendar.startOfDay(for: due), link: .init(eventId: event.id))
                }
                .max { $0.chance < $1.chance }
            }
            // One story a subject: Bitcoin alone has dozens.
            // Two words, so "Average Ornn H100" and "Average Ornn B200" are one.
            .filter { story in
                let subject = story.headline.components(separatedBy: " to ")[0].lowercased()
                return subjects.insert(subject.split(separator: " ").prefix(2).joined(separator: " ")).inserted
            }
            .sorted { $0.due < $1.due }
    }

    // MARK: Front page

    static func leadStory(results: [DailyPaper.Result], moves: [DailyPaper.Move]) -> DailyPaper.Lead.Story? {
        let upset = results.filter { !$0.favouriteWon && $0.favouriteChance >= 0.6 && $0.volume >= 250_000 }
            .max { weight($0) < weight($1) }
        let move = moves.first { abs($0.points) >= 10 }
        switch (upset, move) {
        case let (upset?, move?): return weight(upset) >= weight(move) ? .upset(upset) : .move(move)
        case let (upset?, nil): return .upset(upset)
        case let (nil, move?): return .move(move)
        case (nil, nil): return moves.first.map { .move($0) }
        }
    }

    static func edition(day: String, now: Date, busy: [Event], lasting: [Event] = [], new: [Event], upcoming: [Event],
                        results: [DailyPaper.Result], leadChart: [PricePoint],
                        lead story: DailyPaper.Lead.Story?, calendar: Calendar = .current) -> DailyPaper {
        let moves = moves(busy)
        let leadMove: String? = if case .move(let move)? = story { move.id } else { nil }
        let fresh = fresh(new, now: now)
        return DailyPaper(
            day: day, printedAt: now,
            lead: story.map { DailyPaper.Lead(story: $0, chart: leadChart) },
            briefs: Array(moves.filter { $0.id != leadMove }.prefix(2)),
            traded: busy.reduce(0) { $0 + ($1.volume24h ?? 0) }, topics: busy.count,
            rising: Array(moves.filter { $0.points > 0 }.prefix(5)),
            falling: Array(moves.filter { $0.points < 0 }.prefix(4)),
            busiest: busy.filter { !$0.isGame && !$0.isSideListing }.prefix(3).map {
                .init(id: $0.id, title: $0.ladderTitle, traded: $0.volume24h ?? 0)
            },
            fresh: Array(fresh.prefix(5)), freshCount: fresh.count,
            games: games(upcoming, now: now), results: results,
            forecasts: forecasts(lasting + busy, now: now, calendar: calendar))
    }
}
