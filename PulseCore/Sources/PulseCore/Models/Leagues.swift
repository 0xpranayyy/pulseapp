import Foundation

// Polymarket lists about 500 leagues in one flat list. This sorts them into
// sports and decides which to offer first.

extension SportFamily {
    /// The tags that together hold a sport's markets. Most sports have one;
    /// American football, fighting and racing are only tagged by league.
    public var tagIds: [Int] {
        switch self {
        case .soccer: [100350]
        case .basketball: [28]
        case .football: [450, 100351]
        case .tennis: [864]
        case .hockey: [100088]
        case .baseball: [678]
        case .cricket: [517]
        case .esports: [64]
        case .fighting: [279, 683]
        case .rugby: [102193]
        case .golf: [100219]
        case .racing: [435, 102166]
        case .volleyball: [102883]
        case .handball: [102897]
        case .tableTennis: [103767]
        case .darts: [101437]
        case .other: [1]
        }
    }

    /// Sports with something open all year, the most followed first.
    public static let major: [SportFamily] = [.soccer, .basketball, .football, .tennis, .hockey, .baseball,
                                       .cricket, .esports, .fighting]
    /// Sports offered only while they have something open.
    public static let seasonal: [SportFamily] = [.rugby, .golf, .racing, .volleyball, .handball, .tableTennis, .darts]
}

extension SportLeague {
    /// The sport the league plays, from its tags; a few big leagues carry
    /// only their own tag and are listed here by code.
    public var family: SportFamily {
        if let known = Self.familyByCode[sport.lowercased()] { return known }
        let ids = Set((tags ?? "").split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) })
        return Self.familyByTag.first { ids.contains($0.tag) }?.family ?? .other
    }

    public var title: String {
        guard let name, !name.isEmpty else { return sport.uppercased() }
        return name
    }

    private static let familyByTag: [(tag: Int, family: SportFamily)] = [
        (64, .esports), (103767, .tableTennis), (864, .tennis), (100350, .soccer), (28, .basketball),
        (517, .cricket), (100088, .hockey), (678, .baseball), (102193, .rugby), (100219, .golf),
        (434, .racing), (102883, .volleyball), (102897, .handball), (101437, .darts),
    ]

    private static let familyByCode: [String: SportFamily] = [
        "nba": .basketball, "wnba": .basketball, "cbb": .basketball, "ncaab": .basketball,
        "nbasl": .basketball, "euroleague": .basketball,
        "nfl": .football, "cfb": .football, "cfl": .football, "ufl": .football,
        "nhl": .hockey, "mlb": .baseball, "wbc": .baseball, "acn": .soccer,
        "ufc": .fighting, "boxing": .fighting, "zuffa": .fighting, "powerslap": .fighting,
        "f1": .racing, "indycar": .racing, "formulae": .racing, "moto2": .racing, "moto3": .racing, "wsbk": .racing,
    ]

    /// The leagues people ask for by name, in the order a sport offers them.
    private static let popular: [SportFamily: [String]] = [
        .soccer: ["epl", "ucl", "lal", "sea", "bun", "fl1", "uel", "efa", "mls", "por", "ere", "bra", "mex",
                  "tur", "spl", "elc"],
        .basketball: ["nba", "cbb", "euroleague", "wnba", "bkligend", "bkseriea", "bkbbl", "bkfr1", "bkcba", "bknbl"],
        .football: ["nfl", "cfb", "cfl", "ufl"],
        .tennis: ["atp", "wta", "itf", "utr"],
        .hockey: ["nhl", "khl", "ahl", "shl", "liiga", "wjc"],
        .baseball: ["mlb", "kbo", "npb", "wbc"],
        .cricket: ["cricipl", "crint", "cricbbl", "cricpsl", "cricsa20"],
        .esports: ["cs2", "lol", "val", "dota2", "sc2", "hok", "r6siege"],
        .fighting: ["ufc", "boxing", "zuffa"],
        .rugby: ["ruprem", "rutopft", "ruurc", "rusixnat"],
        .golf: ["pga", "dpwt", "lpga"],
        .racing: ["f1", "nascar", "motogp", "indycar"],
        .darts: ["pdcdarts"],
    ]

    /// Where the league stands among its sport's popular ones, or nil.
    public var popularity: Int? { Self.popular[family]?.firstIndex(of: sport.lowercased()) }
}

extension Event {
    /// Whether the event is filed under a league. The league's own tag says
    /// so; the code its teams carry doesn't always match ("csgo" is CS2).
    public func belongs(to league: SportLeague) -> Bool {
        if let id = league.primaryTagId.map(String.init), (tags ?? []).contains(where: { $0.id == id }) { return true }
        return leagueCode == league.sport.lowercased()
    }
}

/// Polymarket's leagues, sorted into sports.
public struct LeagueCatalog: Sendable, Equatable {
    /// Each sport's leagues: the popular ones in their own order, then the
    /// rest by name. Polymarket files some leagues twice (singles and
    /// doubles, an old code and a new one) under one tag; those show once.
    public let byFamily: [SportFamily: [SportLeague]]
    /// The same leagues by the tag their markets carry, and by code.
    private let byTag: [String: SportLeague]
    private let byCode: [String: SportLeague]

    public init(_ leagues: [SportLeague]) {
        let byFamily = Dictionary(grouping: leagues.filter { $0.primaryTagId != nil }, by: \.family).mapValues { list in
            var seen = Set<Int>()
            return list.sorted { a, b in
                switch (a.popularity, b.popularity) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil):
                    let order = a.title.localizedCaseInsensitiveCompare(b.title)
                    return order == .orderedSame ? a.sport < b.sport : order == .orderedAscending
                }
            }
            .filter { league in league.primaryTagId.map { seen.insert($0).inserted } ?? false }
        }
        let kept = byFamily.values.joined()
        self.byFamily = byFamily
        byTag = Dictionary(kept.map { ($0.primaryTagId.map(String.init) ?? "", $0) }, uniquingKeysWith: { a, _ in a })
        byCode = Dictionary(kept.map { ($0.sport.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
    }

    public func leagues(in family: SportFamily) -> [SportLeague] { byFamily[family] ?? [] }

    public func popular(in family: SportFamily) -> [SportLeague] { leagues(in: family).filter { $0.popularity != nil } }

    /// The leagues to offer before a sport is picked: the biggest of each.
    public var headliners: [SportLeague] {
        let codes = ["nfl", "nba", "epl", "ucl", "cfb", "nhl", "lal", "sea", "bun", "ufc", "atp", "cs2"]
        return codes.compactMap { byCode[$0] }
    }

    /// The leagues to offer beside a sport: its popular ones with something
    /// open, then any other with a game in the list, busiest first.
    /// `closed` holds the tags known to have nothing.
    public func offered(in family: SportFamily, games: [Event], closed: Set<Int> = []) -> [SportLeague] {
        let playing = playing(in: family, games: games)
        let busy = Set(playing.compactMap(\.primaryTagId))
        let first = popular(in: family).filter { league in
            league.primaryTagId.map { busy.contains($0) || !closed.contains($0) } ?? false
        }
        return first + playing.filter { $0.popularity == nil }
    }

    /// The leagues with a game in the list, busiest first. Looks each game's
    /// own tags up, so it stays quick with hundreds of leagues.
    public func playing(in family: SportFamily, games: [Event]) -> [SportLeague] {
        var counts: [SportLeague: Int] = [:]
        for game in games {
            let tagged = Set((game.tags ?? []).compactMap { byTag[$0.id] })
            let leagues = tagged.isEmpty ? Set([game.leagueCode.flatMap { byCode[$0] }].compactMap { $0 }) : tagged
            for league in leagues where league.family == family { counts[league, default: 0] += 1 }
        }
        return counts
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.title < $1.key.title }
            .map(\.key)
    }
}
