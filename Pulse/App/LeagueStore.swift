import Foundation
import Observation
import PulseCore

/// League names and icons, from Polymarket's `/sports`, keyed by the code a
/// game's teams carry ("nba", "jap", "itf"). Loaded once, in the background;
/// until it lands, games show their sport's symbol and no league name.
@MainActor
@Observable
final class LeagueStore {
    private(set) var byCode: [String: SportLeague] = [:]
    /// The same leagues sorted into sports.
    private(set) var catalog = LeagueCatalog([])
    private(set) var hasFailed = false
    /// League tags with nothing open to trade, and the ones with something.
    private(set) var closed: Set<Int> = []
    private(set) var open: Set<Int> = []
    /// Sports whose popular leagues have been looked up.
    private(set) var checked: Set<SportFamily> = []
    /// The sports to choose from: the big ones, then any other in season.
    private(set) var sports = SportFamily.major

    private let gamma: GammaService
    private var loading: Task<Void, Never>?
    private var hasCheckedSeasonal = false

    init(gamma: GammaService) {
        self.gamma = gamma
    }

    func load() {
        guard byCode.isEmpty, loading == nil else { return }
        loading = Task {
            defer { loading = nil }
            guard let leagues = try? await gamma.sports() else { hasFailed = true; return }
            hasFailed = false
            catalog = LeagueCatalog(leagues)
            byCode = Dictionary(leagues.map { ($0.sport.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        }
    }

    // MARK: What's open

    /// Finds which of a sport's popular leagues have something open, so a
    /// league between seasons isn't offered. One small request a league,
    /// once a launch. A failed one counts as open: its page says the rest.
    func check(_ family: SportFamily) async {
        guard !checked.contains(family), !catalog.byFamily.isEmpty else { return }
        await look(up: catalog.popular(in: family).compactMap(\.primaryTagId))
        guard !Task.isCancelled else { return }
        checked.insert(family)
    }

    func check(_ league: SportLeague) async {
        guard let tag = league.primaryTagId else { return }
        await look(up: [tag])
    }

    /// Adds the smaller sports that have something open right now.
    func checkSeasonalSports() async {
        guard !hasCheckedSeasonal else { return }
        let gamma = gamma
        let found = await concurrentMap(SportFamily.seasonal) { (try? await gamma.hasOpenMarkets(tagIds: $0.tagIds)) ?? false }
        guard !Task.isCancelled else { return }
        hasCheckedSeasonal = true
        sports = SportFamily.major + zip(SportFamily.seasonal, found).filter(\.1).map(\.0)
    }

    private func look(up tags: [Int]) async {
        let unknown = tags.filter { !closed.contains($0) && !open.contains($0) }
        guard !unknown.isEmpty else { return }
        let gamma = gamma
        let found: [Bool?] = await concurrentMap(unknown) { try? await gamma.hasOpenMarkets(tagIds: [$0]) }
        guard !Task.isCancelled else { return }
        closed.formUnion(zip(unknown, found).filter { $0.1 == false }.map(\.0))
        open.formUnion(zip(unknown, found).filter { $0.1 == true }.map(\.0))
    }

    func league(_ code: String?) -> SportLeague? {
        // Teams still carry Counter-Strike's old code.
        code.flatMap { byCode[$0.lowercased() == "csgo" ? "cs2" : $0.lowercased()] }
    }

    /// "J1 League", or the code in capitals when the league isn't listed.
    func name(_ code: String?) -> String? {
        guard let code else { return nil }
        return league(code)?.name ?? (code.count <= 4 ? code.uppercased() : nil)
    }

    // MARK: Front-page leagues

    /// The leagues Home offers as circles: a tag to browse and the league
    /// code its icon is filed under.
    struct Shortcut: Identifiable, Hashable {
        let id: String
        let title: String
        /// Gamma `tag_slug` for the league's markets.
        let tagSlug: String
        /// The `/sports` code holding its icon.
        let iconCode: String
        let symbol: String
    }

    static let shortcuts: [Shortcut] = [
        Shortcut(id: "nfl", title: "NFL", tagSlug: "nfl", iconCode: "nfl", symbol: "football"),
        Shortcut(id: "nba", title: "NBA", tagSlug: "nba", iconCode: "nba", symbol: "basketball"),
        Shortcut(id: "cfb", title: "CFB", tagSlug: "cfb", iconCode: "cfb", symbol: "football"),
        Shortcut(id: "epl", title: "EPL", tagSlug: "epl", iconCode: "epl", symbol: "soccerball"),
        Shortcut(id: "ucl", title: "UCL", tagSlug: "ucl", iconCode: "ucl", symbol: "soccerball"),
        Shortcut(id: "nhl", title: "NHL", tagSlug: "nhl", iconCode: "nhl", symbol: "hockey.puck"),
        Shortcut(id: "tennis", title: "Tennis", tagSlug: "tennis", iconCode: "atp", symbol: "tennisball"),
        Shortcut(id: "ufc", title: "UFC", tagSlug: "ufc", iconCode: "ufc", symbol: "figure.boxing"),
        Shortcut(id: "cricket", title: "Cricket", tagSlug: "cricket", iconCode: "cricipl", symbol: "cricket.ball"),
        Shortcut(id: "esports", title: "Esports", tagSlug: "esports", iconCode: "dota2", symbol: "gamecontroller"),
    ]
}

extension SportFamily {
    /// An SF Symbol for the sport, for when a league has no icon.
    var symbol: String {
        switch self {
        case .soccer: "soccerball"
        case .basketball: "basketball"
        case .football: "football"
        case .tennis: "tennisball"
        case .hockey: "hockey.puck"
        case .baseball: "baseball"
        case .cricket: "cricket.ball"
        case .esports: "gamecontroller"
        case .fighting: "figure.boxing"
        case .rugby: "figure.rugby"
        case .golf: "figure.golf"
        case .racing: "flag.checkered"
        case .volleyball: "volleyball"
        case .handball: "figure.handball"
        case .tableTennis: "figure.table.tennis"
        case .darts: "target"
        case .other: "sportscourt"
        }
    }
}
