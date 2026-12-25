import Foundation

/// An event whose outcomes are dates ("by 30 June", "by 31 December"): the
/// dates that have passed are history, and only the rest can be traded.
public struct DatedOutcomes: Equatable, Sendable {
    public struct Entry: Equatable, Sendable, Identifiable {
        public let market: Market
        public let date: Date
        public let isPast: Bool
        public var id: String { market.id }
    }

    /// Every date, in order.
    public let entries: [Entry]
    public var passed: [Entry] { entries.filter(\.isPast) }
    public var open: [Entry] { entries.filter { !$0.isPast } }

    /// Nil unless every outcome is a date and at least one is still open.
    public init?(_ event: Event) {
        let markets = event.markets ?? []
        guard markets.count > 1, !MarketBoard.isSports(event) else { return nil }
        var entries: [Entry] = []
        for market in markets {
            guard let title = market.groupItemTitle, let date = Self.date(title, ends: market.resolvedEndDate) else { return nil }
            entries.append(Entry(market: market, date: date, isPast: market.closed == true))
        }
        self.entries = entries.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        guard entries.contains(where: { !$0.isPast }) else { return nil }
    }

    /// How the passed dates all ended, or nil when they differ.
    public var passedAnswer: String? {
        let answers = Set(passed.map { entry -> String in
            guard let yes = entry.market.yesProbability else { return "?" }
            return yes > 0.99 ? "Yes" : yes < 0.01 ? "No" : "?"
        })
        guard answers.count == 1, let only = answers.first, only != "?" else { return nil }
        return only
    }

    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august",
                                 "september", "october", "november", "december"]

    /// Read from the name: Gamma's own end date is sometimes months out.
    /// "September 30" carries no year, so it is the last one before the
    /// market ends.
    static func date(_ title: String, ends: Date?) -> Date? {
        guard let match = title.trimmingCharacters(in: .whitespaces)
            .wholeMatch(of: /(?:[Bb]y )?([A-Za-z]+) (\d{1,2})(?:, (\d{4}))?\??/),
              let month = months.firstIndex(of: match.1.lowercased()), let day = Int(match.2), (1...31).contains(day)
        else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func make(_ year: Int) -> Date? { calendar.date(from: DateComponents(year: year, month: month + 1, day: day)) }
        if let year = match.3.flatMap({ Int($0) }) { return make(year) }
        guard let ends else { return nil }
        let year = calendar.component(.year, from: ends)
        guard let date = make(year) else { return nil }
        return date <= ends ? date : make(year - 1)
    }
}
