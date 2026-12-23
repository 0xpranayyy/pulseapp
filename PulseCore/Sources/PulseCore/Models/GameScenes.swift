import Foundation

// MARK: - A two-sided game's market

/// A game with no draw (basketball, tennis, American football, hockey):
/// one moneyline market whose two outcomes are the sides. Verified against
/// live events on 2026-12-23, e.g. "Spurs vs. Nets" with outcomes
/// ["Spurs", "Nets"] and teams in the same order.
public struct TwoWayLines: Sendable, Hashable {
    public let market: Market
    /// Whether the market's first outcome (its Yes token) is the first team.
    public let yesIsHome: Bool

    public init?(event: Event) {
        guard let teams = event.teams, teams.count == 2 else { return nil }
        let lines = (event.markets ?? []).filter {
            $0.sportsMarketType == "moneyline" && $0.outcomeLabels.count == 2 && $0.closed != true
        }
        guard lines.count == 1, let market = lines.first else { return nil }
        let first = market.outcomeLabels[0].lowercased()
        func names(_ team: Team) -> [String] {
            [team.name, team.alias, team.abbreviation].compactMap { $0?.lowercased() }.filter { !$0.isEmpty }
        }
        let isHome = names(teams[0]).contains { first == $0 || first.contains($0) }
        let isAway = names(teams[1]).contains { first == $0 || first.contains($0) }
        // The usual case is the teams' own order; an unmatched label keeps it.
        self.market = market
        self.yesIsHome = isHome || !isAway
    }

    public var yesTokens: [String] { [market.yesTokenId].compactMap { $0 } }

    /// The home side's chance from the market's Yes price.
    public func homeChance(yes: Double) -> Double { yesIsHome ? yes : 1 - yes }

    /// Which side a trade backed: buying the Yes token backs the first
    /// outcome; selling it, or buying the No token, backs the other.
    public func backing(token: String, side: OrderSide?) -> MatchSide? {
        let isYes: Bool
        if token == market.yesTokenId { isYes = true } else if token == market.noTokenId { isYes = false } else { return nil }
        let backsFirst = isYes == (side != .sell)
        return backsFirst == yesIsHome ? .home : .away
    }
}

// MARK: - Points

/// What changed between two scores of a points game: each side's new
/// points, home first. Nothing on the first reading or a correction down.
public enum ScoreChange {
    public static func scored(from old: MatchScore?, to new: MatchScore) -> [(side: MatchSide, points: Int)] {
        guard let old, new.home >= old.home, new.away >= old.away else { return [] }
        var changes: [(side: MatchSide, points: Int)] = []
        if new.home > old.home { changes.append((.home, new.home - old.home)) }
        if new.away > old.away { changes.append((.away, new.away - old.away)) }
        return changes
    }
}

// MARK: - Tennis

/// A tennis score as the feed sends it: games per set, home first,
/// "6-4, 7-6(7-3), 2-1". The last set is the one in play.
public struct TennisScore: Sendable, Hashable {
    public var sets: [[Int]]

    public init(sets: [[Int]]) { self.sets = sets }

    public init?(_ text: String?) {
        guard let text, !text.isEmpty else { return nil }
        var sets: [[Int]] = []
        for part in text.split(separator: ",") {
            // A tiebreak's points ride along in brackets: "7-6(7-3)".
            let games = part.split(separator: "(").first ?? part
            let sides = games.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard sides.count == 2 else { return nil }
            sets.append(sides)
        }
        guard !sets.isEmpty else { return nil }
        self.sets = sets
    }

    /// Sets each side has won, not counting the one in play.
    public func setsWon(includingLast: Bool = false) -> (home: Int, away: Int) {
        let done = includingLast ? sets[...] : sets.dropLast()
        var home = 0, away = 0
        for set in done where set[0] != set[1] {
            if set[0] > set[1] { home += 1 } else { away += 1 }
        }
        return (home, away)
    }

    public enum Change: Hashable, Sendable {
        /// A game, and whether it went against the serve.
        case game(MatchSide, isBreak: Bool)
        /// A set, with its final games, home first.
        case set(MatchSide, games: [Int])
    }

    /// What happened between two readings, given who was serving before.
    public static func change(from old: TennisScore?, to new: TennisScore, server: MatchSide?) -> Change? {
        guard let old else { return nil }
        if new.sets.count == old.sets.count + 1, let finished = new.sets.dropLast().last {
            let winner: MatchSide = finished[0] > finished[1] ? .home : .away
            return .set(winner, games: finished)
        }
        guard new.sets.count == old.sets.count, let before = old.sets.last, let after = new.sets.last else { return nil }
        let side: MatchSide
        if after[0] == before[0] + 1, after[1] == before[1] { side = .home }
        else if after[1] == before[1] + 1, after[0] == before[0] { side = .away }
        else { return nil }
        return .game(side, isBreak: server.map { $0 != side } ?? false)
    }
}

// MARK: - Game clock

/// How far through regulation a game is, from the feed's period and clock.
/// Periods per the feed's documentation: basketball and American football
/// "Q1"–"Q4", "HT", "OT"; hockey "P1"–"P3", "OT"; soccer "1H", "2H".
public enum GameProgress {
    public struct Shape: Sendable, Hashable {
        public let periods: Int
        public let minutes: Double
        public init(periods: Int, minutes: Double) {
            self.periods = periods
            self.minutes = minutes
        }
    }

    /// The shape of a game in this league.
    public static func shape(for family: SportFamily?, league: String?) -> Shape? {
        switch family {
        case .basketball?: league == "nba" ? Shape(periods: 4, minutes: 12) : Shape(periods: 4, minutes: 10)
        case .football?: Shape(periods: 4, minutes: 15)
        case .hockey?: Shape(periods: 3, minutes: 20)
        case .soccer?: Shape(periods: 2, minutes: 45)
        default: nil
        }
    }

    /// The period in play: 1-based, with half time as the end of the
    /// first half. Nil before the start or when unknown.
    public static func periodIndex(_ text: String?, shape: Shape) -> (index: Int, atEnd: Bool)? {
        let p = (text ?? "").uppercased().trimmingCharacters(in: .whitespaces)
        if p == "HT" { return (shape.periods / 2, true) }
        if p == "FT" || p == "END" { return (shape.periods, true) }
        if p.hasPrefix("OT") { return (shape.periods, true) }
        if p == "1H" { return (1, false) }
        if p == "2H" { return (2, false) }
        if let first = p.first, first == "Q" || first == "P", let n = Int(p.dropFirst()), n >= 1 {
            return (min(n, shape.periods), n > shape.periods)
        }
        return nil
    }

    /// 0 at the start, 1 at the end of regulation; overtime stays at 1.
    public static func fraction(period: String?, elapsed: String?, shape: Shape) -> Double? {
        guard let (index, atEnd) = periodIndex(period, shape: shape) else { return nil }
        let done = Double(index - 1)
        if atEnd { return min(1, Double(index) / Double(shape.periods)) }
        var clock = MatchClock.parse(elapsed) ?? 0
        // Soccer's second half can count on from 45.
        if shape.periods == 2, index == 2, clock >= shape.minutes { clock -= shape.minutes }
        let within = min(1, max(0, clock / shape.minutes))
        return min(1, (done + within) / Double(shape.periods))
    }

    /// Whether the clock runs in this period, so it can be carried forward.
    public static func isRunning(period: String?) -> Bool {
        let p = (period ?? "").uppercased()
        return ["Q1", "Q2", "Q3", "Q4", "P1", "P2", "P3", "1H", "2H"].contains(p) || p.hasPrefix("OT") || p.contains("ET") && p != "AET"
    }
}
