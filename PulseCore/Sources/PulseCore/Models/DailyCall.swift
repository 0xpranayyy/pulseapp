import Foundation

// MARK: - Today's call

/// One free call a day: a real, open Yes/No market everyone gets on the same
/// day, called without money. Pip keeps score.
///
/// Nothing here rewards trading. Goals count calls, streaks, being right and
/// learning; never deposits, trade count or volume.
public struct DailyCall: Equatable, Sendable {
    /// The day it belongs to, as `CallDay.key` writes it.
    public let day: String
    public let event: Event
    public let market: Market

    public init(day: String, event: Event, market: Market) {
        self.day = day
        self.event = event
        self.market = market
    }

    /// The question as a person reads it: the market's own for a one-market
    /// event, which is the only kind picked.
    public var question: String { market.question ?? event.title ?? event.displayTitle }

    /// Today's call from the busiest markets.
    ///
    /// Only plain Yes/No questions about the world qualify: no games, no side
    /// listings, nothing with several outcomes. It has to end in 1 to 14
    /// days, so the answer comes while the call is still fresh, and sit
    /// between 15% and 85%, so the call isn't obvious. Of the ten busiest
    /// that qualify, the day picks one, so the choice is stable through the
    /// day and changes the next.
    public static func pick(
        from events: [Event],
        on date: Date = Date(),
        calendar: Calendar = .current,
        minimumVolume: Double = 5_000
    ) -> DailyCall? {
        var seen = Set<String>()
        let candidates: [(Event, Market, Double)] = events.compactMap { event in
            guard !event.isGame, !event.isSideListing, seen.insert(event.id).inserted else { return nil }
            let open = event.openMarkets
            guard open.count == 1, (event.markets ?? []).count == 1, let market = open.first else { return nil }
            guard market.outcomeLabels.map({ $0.lowercased() }) == ["yes", "no"],
                  market.yesTokenId != nil else { return nil }
            guard let end = market.resolvedEndDate ?? event.resolvedEndDate,
                  end >= date.addingTimeInterval(24 * 3600),
                  end <= date.addingTimeInterval(14 * 24 * 3600) else { return nil }
            guard let p = market.yesProbability, p >= 0.15, p <= 0.85 else { return nil }
            let volume = market.volume24hr?.value ?? event.volume24h ?? 0
            guard volume >= minimumVolume else { return nil }
            return (event, market, volume)
        }
        guard !candidates.isEmpty else { return nil }
        let ranked = candidates
            .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.0.id < $1.0.id }
            .prefix(10)
        let day = CallDay.key(date, calendar: calendar)
        let index = CallDay.seed(day) % ranked.count
        let chosen = ranked[ranked.startIndex + index]
        return DailyCall(day: day, event: chosen.0, market: chosen.1)
    }
}

/// Days as stable keys, in the person's own calendar.
public enum CallDay {
    public static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func date(_ key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// The key of the day `offset` days from `key`.
    public static func shifted(_ key: String, by offset: Int, calendar: Calendar = .current) -> String? {
        guard let d = date(key, calendar: calendar),
              let next = calendar.date(byAdding: .day, value: offset, to: d) else { return nil }
        return self.key(next, calendar: calendar)
    }

    /// A small, stable number from a day: the same on every device.
    static func seed(_ key: String) -> Int {
        key.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0x7fff_ffff }
    }
}

// MARK: - The journal

public enum CallSide: String, Codable, Sendable, Hashable {
    case yes, no
}

public enum CallResult: String, Codable, Sendable, Hashable {
    case right, wrong
    /// Resolved 50/50 or cancelled: neither right nor wrong.
    case void
}

/// One day's call.
public struct CallEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: String { day }
    public let day: String
    public let eventId: String
    public let eventSlug: String?
    public let marketId: String
    public let question: String
    public let imageURL: String?
    /// `MarketCategory.rawValue`.
    public let category: String
    public let side: CallSide
    /// The Yes price when the call was made, 0...1.
    public let yesPrice: Double
    public let madeAt: Date
    public let endsAt: Date?
    public var result: CallResult?
    public var resolvedAt: Date?

    public init(day: String, eventId: String, eventSlug: String?, marketId: String, question: String,
                imageURL: String?, category: String, side: CallSide, yesPrice: Double,
                madeAt: Date, endsAt: Date?, result: CallResult? = nil, resolvedAt: Date? = nil) {
        self.day = day; self.eventId = eventId; self.eventSlug = eventSlug; self.marketId = marketId
        self.question = question; self.imageURL = imageURL; self.category = category; self.side = side
        self.yesPrice = yesPrice; self.madeAt = madeAt; self.endsAt = endsAt
        self.result = result; self.resolvedAt = resolvedAt
    }

    public init(call: DailyCall, side: CallSide, at date: Date = Date()) {
        self.init(day: call.day, eventId: call.event.id, eventSlug: call.event.slug, marketId: call.market.id,
                  question: call.question, imageURL: call.market.image ?? call.event.image,
                  category: call.event.category.rawValue, side: side,
                  yesPrice: call.market.yesProbability ?? 0.5, madeAt: date,
                  endsAt: call.market.resolvedEndDate ?? call.event.resolvedEndDate)
    }

    /// The price of the side called: how much of the crowd agreed.
    public var sidePrice: Double { side == .yes ? yesPrice : 1 - yesPrice }
    public var marketCategory: MarketCategory { MarketCategory(rawValue: category) ?? .other }
}

/// Every call made, newest last.
public struct CallJournal: Codable, Equatable, Sendable {
    public private(set) var entries: [CallEntry]

    public init(entries: [CallEntry] = []) {
        self.entries = entries.sorted { $0.day < $1.day }
    }

    public func entry(on day: String) -> CallEntry? { entries.last { $0.day == day } }

    /// Adds a call. One a day: a second call the same day is refused.
    @discardableResult
    public mutating func record(_ entry: CallEntry) -> Bool {
        guard self.entry(on: entry.day) == nil else { return false }
        entries.append(entry)
        entries.sort { $0.day < $1.day }
        return true
    }

    /// Days in a row with a call, up to today. A streak survives until the
    /// day after a missed one: before today's call it counts from yesterday.
    public func streak(today: String, calendar: Calendar = .current) -> Int {
        let days = Set(entries.map(\.day))
        var cursor = days.contains(today) ? today : (CallDay.shifted(today, by: -1, calendar: calendar) ?? today)
        var count = 0
        while days.contains(cursor) {
            count += 1
            guard let previous = CallDay.shifted(cursor, by: -1, calendar: calendar) else { break }
            cursor = previous
        }
        return count
    }

    /// The longest run of days in a row, ever.
    public func bestStreak(calendar: Calendar = .current) -> Int {
        let days = Array(Set(entries.map(\.day))).sorted()
        var best = 0, run = 0
        var previous: String?
        for day in days {
            run = (previous.flatMap { CallDay.shifted($0, by: 1, calendar: calendar) } == day) ? run + 1 : 1
            best = max(best, run)
            previous = day
        }
        return best
    }

    public var resolved: [CallEntry] { entries.filter { $0.result == .right || $0.result == .wrong } }
    public var rightCount: Int { entries.filter { $0.result == .right }.count }
    public var wrongCount: Int { entries.filter { $0.result == .wrong }.count }

    /// Share of resolved calls that were right; nil before any resolve.
    public var accuracy: Double? {
        let n = resolved.count
        return n == 0 ? nil : Double(rightCount) / Double(n)
    }

    /// Calls still waiting for their market, and due to be checked.
    public func pending(now: Date = Date()) -> [CallEntry] {
        entries.filter { $0.result == nil && ($0.endsAt.map { $0 <= now } ?? true) }
    }

    /// Records how a market resolved for every call on it. Returns the calls
    /// that just resolved.
    @discardableResult
    public mutating func resolve(marketId: String, with market: Market, at date: Date = Date()) -> [CallEntry] {
        var changed: [CallEntry] = []
        for i in entries.indices where entries[i].marketId == marketId && entries[i].result == nil {
            guard let result = Self.result(for: entries[i].side, market: market) else { continue }
            entries[i].result = result
            entries[i].resolvedAt = date
            changed.append(entries[i])
        }
        return changed
    }

    /// Right or wrong once a market has closed with a clear winner; void for
    /// a 50/50 close; nil while it is open or its prices aren't final yet.
    public static func result(for side: CallSide, market: Market) -> CallResult? {
        guard market.closed == true, let prices = market.outcomePrices?.doubles, prices.count >= 2 else { return nil }
        let yes = prices[0]
        if yes >= 0.99 { return side == .yes ? .right : .wrong }
        if yes <= 0.01 { return side == .no ? .right : .wrong }
        if abs(yes - 0.5) < 0.01 { return .void }
        return nil
    }
}

// MARK: - Goals and stickers

/// The Pip stickers, one per goal.
public enum PipSticker: String, CaseIterable, Codable, Sendable, Identifiable {
    case hello, call, reading, starry, heart, celebrate, thinking, trophy,
         jumping, watching, waiting, pointing, shrug, sleeping, peeking, perch

    public var id: String { rawValue }

    /// The sticker's name in the album.
    public var name: String {
        switch self {
        case .hello: "Hello"
        case .call: "First call"
        case .reading: "Learner"
        case .starry: "Starred"
        case .heart: "Safe"
        case .celebrate: "Right!"
        case .thinking: "Ten calls"
        case .trophy: "Seven days"
        case .jumping: "Five right"
        case .watching: "Explorer"
        case .waiting: "Patient"
        case .pointing: "Against the crowd"
        case .shrug: "Next time"
        case .sleeping: "Thirty days"
        case .peeking: "Fifty calls"
        case .perch: "Regular"
        }
    }
}

/// What the goals need to know besides the journal.
public struct GoalFacts: Equatable, Sendable {
    public var starredMarkets: Int
    public var learnedPrices: Bool
    public var faceIDForTrades: Bool

    public init(starredMarkets: Int = 0, learnedPrices: Bool = false, faceIDForTrades: Bool = false) {
        self.starredMarkets = starredMarkets
        self.learnedPrices = learnedPrices
        self.faceIDForTrades = faceIDForTrades
    }
}

public struct Goal: Identifiable, Equatable, Sendable {
    public let sticker: PipSticker
    public let title: String
    public let current: Int
    public let target: Int
    public var id: String { sticker.rawValue }
    public var isDone: Bool { current >= target }
    public var fraction: Double { target == 0 ? 1 : min(1, Double(current) / Double(target)) }
    /// "3 of 7", or "Done".
    public var progressText: String { isDone ? "Done" : "\(min(current, target)) of \(target)" }
}

public enum Goals {
    /// Every goal, in the order the album shows them. None counts money:
    /// only calls, days, being right, and getting set up safely.
    public static func all(journal: CallJournal, facts: GoalFacts, calendar: Calendar = .current) -> [Goal] {
        let calls = journal.entries.count
        let right = journal.rightCount
        let best = journal.bestStreak(calendar: calendar)
        let categories = Set(journal.entries.map(\.category)).count
        let contrarian = journal.entries.contains { $0.result == .right && $0.sidePrice < 0.4 } ? 1 : 0
        return [
            Goal(sticker: .hello, title: "Meet Pip", current: 1, target: 1),
            Goal(sticker: .call, title: "Make your first call", current: calls, target: 1),
            Goal(sticker: .reading, title: "Learn how prices work", current: facts.learnedPrices ? 1 : 0, target: 1),
            Goal(sticker: .starry, title: "Star 3 markets", current: facts.starredMarkets, target: 3),
            Goal(sticker: .heart, title: "Turn on Face ID for trades", current: facts.faceIDForTrades ? 1 : 0, target: 1),
            Goal(sticker: .celebrate, title: "Get a call right", current: right, target: 1),
            Goal(sticker: .thinking, title: "Make 10 calls", current: calls, target: 10),
            Goal(sticker: .trophy, title: "Call 7 days in a row", current: best, target: 7),
            Goal(sticker: .jumping, title: "Get 5 calls right", current: right, target: 5),
            Goal(sticker: .watching, title: "Call in 3 different topics", current: categories, target: 3),
            Goal(sticker: .waiting, title: "See 3 calls resolve", current: journal.resolved.count, target: 3),
            Goal(sticker: .pointing, title: "Be right when most disagreed", current: contrarian, target: 1),
            Goal(sticker: .shrug, title: "Miss one and keep going", current: journal.wrongCount, target: 1),
            Goal(sticker: .sleeping, title: "Call 30 days in a row", current: best, target: 30),
            Goal(sticker: .peeking, title: "Make 50 calls", current: calls, target: 50),
            Goal(sticker: .perch, title: "Get 25 calls right", current: right, target: 25),
        ]
    }

    public static func unlocked(journal: CallJournal, facts: GoalFacts, calendar: Calendar = .current) -> Set<PipSticker> {
        Set(all(journal: journal, facts: facts, calendar: calendar).filter(\.isDone).map(\.sticker))
    }
}

// MARK: - The year in review

public struct Recap: Equatable, Sendable {
    public let year: Int
    public let calls: Int
    public let markets: Int
    public let right: Int
    public let resolved: Int
    public let bestStreak: Int
    /// The right call the fewest people agreed with.
    public let bestCall: CallEntry?
    public let topCategory: MarketCategory?
    /// Share right within the top category, when any resolved there.
    public let topCategoryAccuracy: Double?

    public var accuracy: Double? { resolved == 0 ? nil : Double(right) / Double(resolved) }

    /// The year's recap, or nil with no calls that year.
    public static func make(journal: CallJournal, year: Int, calendar: Calendar = .current) -> Recap? {
        let entries = journal.entries.filter { $0.day.hasPrefix(String(format: "%04d-", year)) }
        guard !entries.isEmpty else { return nil }
        let yearJournal = CallJournal(entries: entries)
        let counts = Dictionary(grouping: entries, by: \.category).mapValues(\.count)
        let top = counts.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key
        let inTop = entries.filter { $0.category == top }
        let topResolved = inTop.filter { $0.result == .right || $0.result == .wrong }
        return Recap(
            year: year,
            calls: entries.count,
            markets: Set(entries.map(\.marketId)).count,
            right: yearJournal.rightCount,
            resolved: yearJournal.resolved.count,
            bestStreak: yearJournal.bestStreak(calendar: calendar),
            bestCall: entries.filter { $0.result == .right }.min { $0.sidePrice < $1.sidePrice },
            topCategory: top.flatMap(MarketCategory.init(rawValue:)),
            topCategoryAccuracy: topResolved.isEmpty ? nil
                : Double(topResolved.filter { $0.result == .right }.count) / Double(topResolved.count)
        )
    }

    /// "The politics caller": a title from the top category.
    public var title: String {
        switch topCategory {
        case .politics: "The politics caller"
        case .sport: "The sports caller"
        case .crypto: "The crypto caller"
        case .economy: "The economy caller"
        case .tech: "The tech caller"
        case .culture: "The culture caller"
        case .world: "The world caller"
        case .other, nil: "The all-rounder"
        }
    }
}
