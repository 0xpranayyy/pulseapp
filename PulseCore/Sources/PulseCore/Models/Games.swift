import Foundation

// MARK: - Leagues

/// A league as Polymarket lists it at `/sports`: its code (the `league` a
/// game's teams carry, such as "nba" or "jap"), its full name and its icon.
public struct SportLeague: Decodable, Hashable, Sendable {
    public let sport: String
    public let name: String?
    public let image: String?
    /// The tag every market in the league carries.
    public let primaryTagId: Int?
    /// The ids of all its tags: "1,100639,101962,100350,100618".
    public let tags: String?

    public init(sport: String, name: String? = nil, image: String? = nil,
                primaryTagId: Int? = nil, tags: String? = nil) {
        self.sport = sport
        self.name = name
        self.image = image
        self.primaryTagId = primaryTagId
        self.tags = tags
    }

    public var imageURL: URL? { image.flatMap(URL.init(string:)) }
}

// MARK: - Sport families

/// The sport a game belongs to, for grouping live games into tabs.
public enum SportFamily: String, CaseIterable, Hashable, Sendable {
    case soccer, basketball, football, tennis, hockey, baseball, cricket, esports, fighting
    case rugby, golf, racing, volleyball, handball, tableTennis, darts, other

    public var title: String {
        switch self {
        case .soccer: "Soccer"
        case .basketball: "Basketball"
        case .football: "Football"
        case .tennis: "Tennis"
        case .hockey: "Hockey"
        case .baseball: "Baseball"
        case .cricket: "Cricket"
        case .esports: "Esports"
        case .fighting: "Fighting"
        case .rugby: "Rugby"
        case .golf: "Golf"
        case .racing: "Racing"
        case .volleyball: "Volleyball"
        case .handball: "Handball"
        case .tableTennis: "Table tennis"
        case .darts: "Darts"
        case .other: "Other"
        }
    }

    /// Tag slugs that mark each family, checked in this order: an esports
    /// game is also tagged "sports", a college game "ncaa".
    static let markers: [(SportFamily, Set<String>)] = [
        (.esports, ["esports"]),
        (.tennis, ["tennis"]),
        (.soccer, ["soccer"]),
        (.basketball, ["basketball", "nba", "wnba", "cbb", "cwbb", "ncaab"]),
        (.football, ["nfl", "cfb", "american-football", "football"]),
        (.hockey, ["hockey", "nhl"]),
        (.baseball, ["baseball", "mlb", "kbo", "npb"]),
        (.cricket, ["cricket"]),
        (.fighting, ["ufc", "mma", "boxing"]),
        (.rugby, ["rugby"]),
        (.golf, ["golf"]),
        (.racing, ["formula1", "f1", "racing", "nascar"]),
        (.volleyball, ["volleyball"]),
        (.handball, ["handball"]),
        (.tableTennis, ["table-tennis"]),
        (.darts, ["darts"]),
    ]
}

public extension Event {
    /// The sport this game is, from its tags; nil for anything that isn't
    /// a game.
    var sportFamily: SportFamily? {
        guard isGame else { return nil }
        let slugs = Set((tags ?? []).compactMap { $0.slug?.lowercased() })
        for (family, marks) in SportFamily.markers where !slugs.isDisjoint(with: marks) {
            return family
        }
        return .other
    }

    /// The league code the teams carry ("nba", "jap", "atp"): the key into
    /// Polymarket's `/sports` list for the league's name and icon.
    var leagueCode: String? {
        (teams ?? []).lazy.compactMap { $0.league?.lowercased() }.first { !$0.isEmpty }
    }

    /// The live status the way a scoreboard says it: "58′", "Half time",
    /// "Set 3", "Q2 · 5:12", "Map 2 of 3". Nil when the feed has nothing.
    var liveStatus: String? {
        let p = (period ?? "").trimmingCharacters(in: .whitespaces)
        let e = (elapsed ?? "").trimmingCharacters(in: .whitespaces)
        let upper = p.uppercased()
        if upper == "HT" { return "Half time" }
        if upper == "FT" { return "Full time" }
        if upper == "SUS" { return "Suspended" }

        switch sportFamily {
        case .soccer?:
            if !e.isEmpty { return e.allSatisfy(\.isNumber) ? "\(e)′" : e }
            if upper == "1H" { return "1st half" }
            if upper == "2H" { return "2nd half" }
        case .tennis?:
            // "S3"
            if upper.hasPrefix("S"), let n = Int(upper.dropFirst()) { return "Set \(n)" }
        case .esports?:
            // "2/3": the map being played, of a best-of-three.
            let parts = p.split(separator: "/")
            if parts.count == 2, let n = Int(parts[0]), let of = Int(parts[1]), of > 1 {
                return "Map \(n) of \(of)"
            }
        default:
            break
        }
        if p.isEmpty && e.isEmpty { return nil }
        return gameClock
    }

    /// Per-set games for tennis, one array per player in `teams` order:
    /// "3-6, 6-4, 5-5" is [[3, 6, 5], [6, 4, 5]]. Nil for anything else.
    var setScores: [[String]]? {
        guard sportFamily == .tennis, let score, score.contains("-") else { return nil }
        var first: [String] = []
        var second: [String] = []
        for set in score.split(separator: ",") {
            let games = set.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
            guard games.count == 2, games.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else {
                return nil
            }
            first.append(games[0])
            second.append(games[1])
        }
        return first.isEmpty ? nil : [first, second]
    }
}

// MARK: - Sides of a game

/// One way a game can end, at its price: a team winning, or a draw.
public struct GameSide: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// A team, by its index in `teams`.
        case team(Int)
        case draw
    }

    public let kind: Kind
    public let label: String
    public let team: Team?
    public let probability: Double
    public let market: Market
    /// Buying this side buys the market's first outcome (its Yes, or the
    /// first named team); false buys the second.
    public let buysFirstOutcome: Bool
}

public extension Event {
    /// Who can win, in scoreboard order (home and away as Polymarket lists
    /// the teams, with a draw between them where there is one), each at
    /// its live price.
    ///
    /// Two shapes arrive. A US game, a tennis or esports match: one
    /// moneyline whose outcomes are the two sides. A football match: three
    /// Yes/No moneylines, one per team and one for the draw. Anything that
    /// fits neither returns an empty list rather than a guess.
    var gameSides: [GameSide] {
        let teams = Array((self.teams ?? []).prefix(2))
        let all = markets ?? []
        let open = all.filter { $0.closed != true }
        let moneylines = (open.isEmpty ? all : open).filter { $0.sportsMarketType == "moneyline" }
        guard !moneylines.isEmpty else { return [] }

        // One market, two named outcomes.
        if moneylines.count == 1, let market = moneylines.first {
            let labels = market.outcomeLabels
            guard labels.count == 2, labels[0].lowercased() != "yes",
                  let first = market.yesProbability else { return [] }
            let prices = [first, 1 - first]
            var sides = (0..<2).map { index in
                let team = Self.team(named: labels[index], in: teams) ?? (teams.count == 2 ? teams[index] : nil)
                return GameSide(
                    kind: .team(team.flatMap { teams.firstIndex(of: $0) } ?? index),
                    label: team?.displayName ?? labels[index],
                    team: team,
                    probability: prices[index],
                    market: market,
                    buysFirstOutcome: index == 0
                )
            }
            sides.sort { Self.order($0.kind) < Self.order($1.kind) }
            return sides
        }

        // A market per team, and one for the draw.
        var sides: [GameSide] = []
        for market in moneylines {
            guard let p = market.yesProbability else { continue }
            let title = (market.groupItemTitle ?? "").trimmingCharacters(in: .whitespaces)
            let question = (market.question ?? "").lowercased()
            if title.lowercased().hasPrefix("draw") || title.lowercased().hasPrefix("tie")
                || question.contains("end in a draw") {
                sides.append(GameSide(kind: .draw, label: "Draw", team: nil, probability: p,
                                      market: market, buysFirstOutcome: true))
            } else if let index = teams.firstIndex(where: { Self.matches($0, title) || Self.mentions($0, question) }) {
                sides.append(GameSide(kind: .team(index), label: teams[index].displayName, team: teams[index],
                                      probability: p, market: market, buysFirstOutcome: true))
            }
        }
        guard sides.filter({ if case .team = $0.kind { true } else { false } }).count == 2 else { return [] }
        sides.sort { Self.order($0.kind) < Self.order($1.kind) }
        return sides
    }

    private static func order(_ kind: GameSide.Kind) -> Int {
        switch kind {
        case .team(let index): index == 0 ? 0 : 2
        case .draw: 1
        }
    }

    private static func team(named label: String, in teams: [Team]) -> Team? {
        teams.first { matches($0, label) }
    }

    private static func matches(_ team: Team, _ label: String) -> Bool {
        let wanted = label.lowercased()
        guard !wanted.isEmpty else { return false }
        return [team.name, team.alias, team.abbreviation]
            .compactMap { $0?.lowercased() }
            .contains(wanted)
    }

    private static func mentions(_ team: Team, _ question: String) -> Bool {
        guard let name = (team.name ?? team.alias)?.lowercased(), !name.isEmpty else { return false }
        return question.contains("will \(name) win")
    }
}

// MARK: - Odds formats

/// How a price is written on an outcome: as a chance, as a price in cents,
/// or as what a dollar pays back.
public enum OddsFormat: String, CaseIterable, Hashable, Sendable, Codable {
    case percent, cents, payout

    public var displayName: String {
        switch self {
        case .percent: "Percent"
        case .cents: "Price"
        case .payout: "Payout"
        }
    }

    /// The same price, written each way: "27%", "27¢", "3.70x".
    public func format(_ probability: Double?) -> String {
        switch self {
        case .percent: Format.probability(probability)
        case .cents: Format.cents(probability)
        case .payout: Format.payout(probability)
        }
    }
}
