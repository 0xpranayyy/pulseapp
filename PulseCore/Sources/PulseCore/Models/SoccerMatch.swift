import Foundation

// MARK: - A football match's three-way market

/// Which way a soccer result goes.
public enum MatchSide: String, Sendable, Hashable {
    case home, draw, away
}

/// A soccer game's moneyline: one market each for home win, draw and
/// away win. Verified against live events on 2026-12-23: three markets with
/// `sportsMarketType` "moneyline", titled with the team names and
/// "Draw (Home vs. Away)".
public struct ThreeWayLines: Sendable, Hashable {
    public let home: Market
    public let draw: Market
    public let away: Market

    public init?(event: Event) {
        guard let teams = event.teams, teams.count == 2 else { return nil }
        let lines = (event.markets ?? []).filter { $0.sportsMarketType == "moneyline" }
        guard lines.count == 3 else { return nil }
        func title(_ m: Market) -> String { (m.groupItemTitle ?? m.question ?? "").lowercased() }
        guard let draw = lines.first(where: { title($0).hasPrefix("draw") || title($0).contains("end in a draw") }) else {
            return nil
        }
        let rest = lines.filter { $0.id != draw.id }
        func pick(_ team: Team) -> Market? {
            let names = [team.name, team.alias, team.abbreviation].compactMap { $0?.lowercased() }.filter { !$0.isEmpty }
            return rest.first { m in names.contains { title(m) == $0 } }
                ?? rest.first { m in names.contains { title(m).contains($0) } }
        }
        guard let home = pick(teams[0]), let away = pick(teams[1]), home.id != away.id else { return nil }
        self.home = home
        self.draw = draw
        self.away = away
    }

    public var markets: [Market] { [home, draw, away] }
    public var yesTokens: [String] { markets.compactMap(\.yesTokenId) }

    /// Which result a trade backed. Buying a team's Yes backs that team;
    /// selling it backs the other side of the match. Draw trades are draws.
    public func backing(token: String, side: OrderSide?) -> MatchSide? {
        for (market, result) in [(home, MatchSide.home), (draw, .draw), (away, .away)] {
            let isYes: Bool
            if token == market.yesTokenId { isYes = true } else if token == market.noTokenId { isYes = false } else { continue }
            if result == .draw { return .draw }
            let backsIt = isYes == (side != .sell)
            return backsIt ? result : (result == .home ? .away : .home)
        }
        return nil
    }
}

// MARK: - Score and clock

/// A soccer score, home first, as the feed sends it ("2-1").
public struct MatchScore: Sendable, Hashable {
    public var home: Int
    public var away: Int

    public init(home: Int, away: Int) {
        self.home = home
        self.away = away
    }

    public init?(_ text: String?) {
        guard let text else { return nil }
        let parts = text.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let h = Int(parts[0]), let a = Int(parts[1]), h >= 0, a >= 0 else { return nil }
        self.init(home: h, away: a)
    }

    /// Goals scored between two readings, in order. A score that goes down
    /// (a goal ruled out) gives nothing; the caller takes the new score as is.
    public static func goals(from old: MatchScore?, to new: MatchScore) -> [MatchSide] {
        guard let old else { return [] }
        return Array(repeating: MatchSide.home, count: max(0, new.home - old.home))
            + Array(repeating: MatchSide.away, count: max(0, new.away - old.away))
    }
}

public enum MatchClock {
    /// The minute of play, from the period ("1H", "HT", "2H", "ET", "FT")
    /// and the clock ("32:15", "68", "45+2"). Nil before kick-off or when the
    /// feed sends nothing usable.
    public static func minute(period: String?, elapsed: String?) -> Double? {
        let p = (period ?? "").uppercased().trimmingCharacters(in: .whitespaces)
        switch p {
        case "HT": return 45
        case "FT", "AET": return 90
        case "PEN": return 120
        default: break
        }
        guard let clock = parse(elapsed) else { return nil }
        // Some feeds count each half from zero.
        if p == "2H", clock < 45 { return clock + 45 }
        if p.contains("ET"), clock < 30 { return clock + 90 }
        return clock
    }

    /// Whether the clock is running in this period, so the minute can be
    /// carried forward between updates.
    public static func isRunning(period: String?) -> Bool {
        let p = (period ?? "").uppercased()
        return p == "1H" || p == "2H" || p.contains("ET") && p != "AET"
    }

    static func parse(_ elapsed: String?) -> Double? {
        let text = (elapsed ?? "").trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "′", with: "").replacingOccurrences(of: "'", with: "")
        guard !text.isEmpty else { return nil }
        if text.contains("+") {
            let parts = text.split(separator: "+").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            return parts.count == 2 ? parts[0] + parts[1] : nil
        }
        if text.contains(":") {
            let parts = text.split(separator: ":").compactMap { Double($0) }
            return parts.count == 2 ? parts[0] + parts[1] / 60 : nil
        }
        return Double(text)
    }
}
