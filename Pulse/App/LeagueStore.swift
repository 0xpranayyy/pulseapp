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

    private let gamma: GammaService
    private var loading: Task<Void, Never>?

    init(gamma: GammaService) {
        self.gamma = gamma
    }

    func load() {
        guard byCode.isEmpty, loading == nil else { return }
        loading = Task {
            defer { loading = nil }
            guard let leagues = try? await gamma.sports() else { return }
            byCode = Dictionary(leagues.map { ($0.sport.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        }
    }

    func league(_ code: String?) -> SportLeague? {
        code.flatMap { byCode[$0.lowercased()] }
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
        case .other: "sportscourt"
        }
    }
}
