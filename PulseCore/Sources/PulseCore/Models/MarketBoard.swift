import Foundation

/// One section of a market page: the rows a person compares side by side.
public struct MarketGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    /// In reading order: the most likely outcome first, or for betting
    /// lines the most balanced ("main") line first.
    public let markets: [Market]

    public init(id: String, title: String, markets: [Market]) {
        self.id = id
        self.title = title
        self.markets = markets
    }
}

/// How a market page lays out an event.
///
/// Polymarket gives an event anywhere from one market to several hundred:
/// an NBA game carries the moneyline, every spread and total, halves,
/// quarters and player props, around 500 in all. Sorted by probability
/// they read as noise, and the page opened on whichever line sat near
/// 99%. The board picks the market a person means (who wins), and sorts
/// the rest into sections in the order a sportsbook would.
public enum MarketBoard {

    /// How many markets the odds chart draws at most.
    public static let chartLimit = 4

    /// True for a game: any of its markets is typed as a sports line.
    public static func isSports(_ event: Event) -> Bool {
        (event.markets ?? []).contains { $0.sportsMarketType?.isEmpty == false }
    }

    /// The market the page opens on.
    ///
    /// A game opens on who wins, the moneyline, and a soccer match on its
    /// most likely result. Anything else opens on its most likely open
    /// outcome, as `Event.primaryMarket` does.
    public static func headline(for event: Event) -> Market? {
        event.primaryMarket
    }

    /// The page's sections, in order. Empty for a single-market event,
    /// which has nothing to choose between.
    public static func groups(for event: Event) -> [MarketGroup] {
        let markets = event.markets ?? []
        guard markets.count > 1 else { return [] }
        return isSports(event) ? sportsGroups(markets) : [outcomeGroup(markets)]
    }

    /// The markets the odds chart draws, the selected one included.
    ///
    /// Competing outcomes (who wins an election, a soccer result) are
    /// drawn together, the likeliest few, so the race is visible. A line
    /// with two named sides (a spread, a total, a two-team game) is drawn
    /// alone: its two sides mirror each other, and the view draws both.
    /// Player props share a type but don't compete, so they are drawn alone.
    public static func chartMarkets(for event: Event, selected: Market) -> [Market] {
        guard !selected.isTwoSided else { return [selected] }
        let type = selected.sportsMarketType
        guard type == nil || type == "moneyline" else { return [selected] }

        let rivals = (event.markets ?? []).filter {
            $0.closed != true && !$0.isTwoSided && $0.sportsMarketType == type
        }
        guard rivals.count > 1 else { return [selected] }

        var chosen = Array(byLikelihood(rivals).prefix(chartLimit))
        if !chosen.contains(where: { $0.id == selected.id }) {
            chosen[chosen.count - 1] = selected
        }
        return chosen
    }

    /// A row's name, without the event's title repeated in front of it:
    /// "Spread -1.5" rather than "Lakers vs. Timberwolves: Spread -1.5",
    /// and "Draw" rather than "Draw (Arsenal vs. Chelsea)".
    public static func rowTitle(_ market: Market, in event: Event) -> String {
        let eventTitle = event.title ?? ""
        // A spread says whose it is: Gamma's "Spread -1.5" leaves the team
        // out, its question ("1H Spread: Timberwolves (-1.5)") doesn't.
        if market.sportsMarketType?.hasSuffix("spreads") == true,
           let question = market.question,
           let match = question.firstMatch(of: /^(.*?)Spread: (.+) \(([-+]?[\d.]+)\)$/) {
            let period = String(match.1).trimmingCharacters(in: .whitespaces)
            let line = "\(match.2) \(match.3)"
            return period.isEmpty ? line : "\(period) \(line)"
        }
        if var title = market.groupItemTitle?.trimmingCharacters(in: .whitespaces), !title.isEmpty {
            let suffix = " (\(eventTitle))"
            if !eventTitle.isEmpty, title.hasSuffix(suffix) {
                title.removeLast(suffix.count)
            }
            return title
        }
        if market.sportsMarketType == "moneyline" { return "Winner" }
        let question = market.question ?? market.displayTitle
        let prefix = "\(eventTitle): "
        if !eventTitle.isEmpty, question.hasPrefix(prefix) {
            return String(question.dropFirst(prefix.count))
        }
        return question
    }

    // MARK: Outcomes

    private static func outcomeGroup(_ markets: [Market]) -> MarketGroup {
        MarketGroup(id: "outcomes", title: "Outcomes", markets: byLikelihood(markets))
    }

    /// Most likely first; resolved and closed outcomes sink to the end.
    static func byLikelihood(_ markets: [Market]) -> [Market] {
        markets.enumerated().sorted { a, b in
            let aClosed = a.element.closed == true
            let bClosed = b.element.closed == true
            if aClosed != bClosed { return !aClosed }
            let pa = a.element.yesProbability ?? 0
            let pb = b.element.yesProbability ?? 0
            if pa != pb { return pa > pb }
            return a.offset < b.offset
        }.map(\.element)
    }

    // MARK: Games

    private struct Section: Sendable {
        let id: String
        let title: String
        let order: Order
        let matches: @Sendable (String) -> Bool

        enum Order: Sendable { case asListed, mainLineFirst, byVolume, byLikelihood }
    }

    /// Sportsbook order. Types not named here fall into "More".
    private static let sections: [Section] = [
        Section(id: "spreads", title: "Spread", order: .mainLineFirst) { $0 == "spreads" },
        Section(id: "totals", title: "Total", order: .mainLineFirst) { $0 == "totals" },
        Section(id: "btts", title: "Both teams to score", order: .asListed) {
            $0.hasPrefix("both_teams_to_score")
        },
        Section(id: "team_totals", title: "Team totals", order: .mainLineFirst) {
            $0 == "team_totals" || $0 == "soccer_team_totals"
        },
        Section(id: "halftime", title: "Halftime result", order: .asListed) { $0 == "soccer_halftime_result" },
        Section(id: "first_half", title: "First half", order: .mainLineFirst) {
            ($0.hasPrefix("first_half") || $0.hasPrefix("soccer_first_half")) && !$0.contains("corners")
        },
        Section(id: "second_half", title: "Second half", order: .mainLineFirst) { $0.hasPrefix("second_half") },
        Section(id: "quarters", title: "Quarters", order: .mainLineFirst) {
            $0.range(of: #"^q\d_"#, options: .regularExpression) != nil
        },
        Section(id: "periods", title: "Periods", order: .mainLineFirst) {
            $0.range(of: #"^p\d_"#, options: .regularExpression) != nil
        },
        Section(id: "points", title: "Points", order: .byVolume) { $0 == "points" },
        Section(id: "rebounds", title: "Rebounds", order: .byVolume) { $0 == "rebounds" },
        Section(id: "assists", title: "Assists", order: .byVolume) { $0 == "assists" },
        Section(id: "threes", title: "Threes", order: .byVolume) { $0 == "threes" },
        Section(id: "blocks", title: "Blocks", order: .byVolume) { $0 == "blocks" },
        Section(id: "steals", title: "Steals", order: .byVolume) { $0 == "steals" },
        Section(id: "touchdowns", title: "Touchdowns", order: .byVolume) { $0.contains("touchdown") },
        Section(id: "passing", title: "Passing", order: .byVolume) { $0.hasPrefix("passing") },
        Section(id: "rushing", title: "Rushing", order: .byVolume) { $0.hasPrefix("rushing") },
        Section(id: "receiving", title: "Receiving", order: .byVolume) {
            $0.hasPrefix("receiving") || $0.hasPrefix("recept") || $0 == "longest_reception"
        },
        Section(id: "margin", title: "Winning margin", order: .byLikelihood) { $0 == "exact_margin" },
        Section(id: "exact_score", title: "Exact score", order: .byLikelihood) { $0 == "soccer_exact_score" },
        Section(id: "first_to_score", title: "First to score", order: .asListed) { $0 == "soccer_first_to_score" },
        Section(id: "corners", title: "Corners", order: .mainLineFirst) { $0.contains("corners") },
    ]

    private static func sportsGroups(_ markets: [Market]) -> [MarketGroup] {
        let open = markets.filter { $0.closed != true }
        let pool = open.isEmpty ? markets : open

        var groups: [MarketGroup] = []
        var used = Set<String>()

        // The game at a glance: who wins, then the main spread and total.
        let moneylines = pool.filter { $0.sportsMarketType == "moneyline" }
        // Gamma lists a match home, draw, away; that order is kept.
        var game = moneylines
        for type in ["spreads", "totals"] {
            if let main = mainLineFirst(pool.filter { $0.sportsMarketType == type }).first {
                game.append(main)
            }
        }
        if !game.isEmpty {
            groups.append(MarketGroup(id: "game", title: "Game", markets: game))
            used.formUnion(moneylines.map(\.id))
        }

        for section in sections {
            let members = pool.filter { market in
                guard let type = market.sportsMarketType, !used.contains(market.id) else { return false }
                return section.matches(type)
            }
            guard !members.isEmpty else { continue }
            used.formUnion(members.map(\.id))
            groups.append(MarketGroup(id: section.id, title: section.title, markets: ordered(members, section.order)))
        }

        let rest = pool.filter { !used.contains($0.id) }
        if !rest.isEmpty {
            groups.append(MarketGroup(id: "more", title: "More", markets: rest))
        }

        // A game with only its result (a soccer match's three outcomes)
        // reads as one list, not a "Game" section of one.
        if groups.count == 1, let only = groups.first, only.id == "game" {
            return [MarketGroup(id: "game", title: "Result", markets: only.markets)]
        }
        return groups
    }

    private static func ordered(_ markets: [Market], _ order: Section.Order) -> [Market] {
        switch order {
        case .asListed: markets
        case .mainLineFirst: mainLineFirst(markets)
        case .byLikelihood: byLikelihood(markets)
        case .byVolume:
            markets.enumerated().sorted { a, b in
                let va = a.element.volumeTotal ?? 0
                let vb = b.element.volumeTotal ?? 0
                return va != vb ? va > vb : a.offset < b.offset
            }.map(\.element)
        }
    }

    /// The line priced closest to even first: that is the main line, the
    /// one a sportsbook shows. Within a mixed section (a half's winner,
    /// spread and total) winners lead.
    static func mainLineFirst(_ markets: [Market]) -> [Market] {
        markets.enumerated().sorted { a, b in
            let aWinner = a.element.sportsMarketType?.hasSuffix("moneyline") == true
            let bWinner = b.element.sportsMarketType?.hasSuffix("moneyline") == true
            if aWinner != bWinner { return aWinner }
            let ta = a.element.sportsMarketType ?? ""
            let tb = b.element.sportsMarketType ?? ""
            // Quarters in order: 1Q lines before 2Q lines.
            if ta.first == "q" || ta.first == "p", ta.prefix(2) != tb.prefix(2) { return ta < tb }
            let da = abs((a.element.yesProbability ?? 0) - 0.5)
            let db = abs((b.element.yesProbability ?? 0) - 0.5)
            return da != db ? da < db : a.offset < b.offset
        }.map(\.element)
    }
}

public extension Market {
    /// Two named sides, such as Lakers / Timberwolves or Over / Under,
    /// rather than Yes / No.
    var isTwoSided: Bool {
        let labels = outcomeLabels.map { $0.lowercased() }
        return labels.count == 2 && labels != ["yes", "no"]
    }
}
