import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A game's plays with real positions, from Pulse's relay, which reads the
/// NHL's and ESPN's public play-by-play (see `server/pulse-relay/src/plays.ts`).
///
/// Every spot is in the scene's own frame: `x` 0…1 along the surface with the
/// market's first team attacking x = 1, `y` 0…1 across it. `side` is in the
/// market's terms (`.home` is its first team), whatever the venue.
public struct LivePlays: Decodable, Sendable, Equatable {
    public enum State: String, Decodable, Sendable { case pre, live, final }

    public let league: PlaysLeague
    /// Who the data comes from, to credit: "NHL" or "ESPN".
    public let source: String
    public let gameId: String
    public let state: State
    public let period: Int?
    public let plays: [LivePlay]
    /// Every score of the game, oldest first, for its flow.
    public let scoring: [PlayScore]
    public let field: FieldSpot?

    public init(league: PlaysLeague, source: String, gameId: String, state: State, period: Int?,
                plays: [LivePlay], scoring: [PlayScore] = [], field: FieldSpot? = nil) {
        self.league = league
        self.source = source
        self.gameId = gameId
        self.state = state
        self.period = period
        self.plays = plays
        self.scoring = scoring
        self.field = field
    }

    enum CodingKeys: String, CodingKey { case league, source, gameId, state, period, plays, scoring, field }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        league = try c.decode(PlaysLeague.self, forKey: .league)
        source = try c.decode(String.self, forKey: .source)
        gameId = try c.decode(String.self, forKey: .gameId)
        state = try c.decode(State.self, forKey: .state)
        period = try c.decodeIfPresent(Int.self, forKey: .period)
        plays = try c.decodeIfPresent([LivePlay].self, forKey: .plays) ?? []
        scoring = try c.decodeIfPresent([PlayScore].self, forKey: .scoring) ?? []
        field = try c.decodeIfPresent(FieldSpot.self, forKey: .field)
    }
}

/// One score in a game, for its flow.
public struct PlayScore: Decodable, Sendable, Equatable {
    public let side: MatchSide
    public let points: Int
    public let period: Int
    /// Time left in the period, "MM:SS".
    public let clock: String?

    public init(side: MatchSide, points: Int, period: Int, clock: String? = nil) {
        self.side = side
        self.points = points
        self.period = period
        self.clock = clock
    }

    enum CodingKeys: String, CodingKey { case side, points, period, clock }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        side = try c.decode(String.self, forKey: .side) == "away" ? .away : .home
        points = try c.decode(Int.self, forKey: .points)
        period = try c.decodeIfPresent(Int.self, forKey: .period) ?? 1
        clock = try c.decodeIfPresent(String.self, forKey: .clock)
    }

    /// How far through regulation this score came, 0 to 1, for a game of
    /// `periods` periods of `minutes` each. Overtime sits at the end.
    public func progress(periods: Int, minutes: Double) -> Double {
        guard periods > 0, minutes > 0 else { return 0 }
        if period > periods { return 1 }
        let left = clock.flatMap(Self.seconds) ?? 0
        let done = 1 - min(1, max(0, left / (minutes * 60)))
        return min(1, max(0, (Double(period - 1) + done) / Double(periods)))
    }

    static func seconds(_ clock: String) -> Double? {
        let parts = clock.split(separator: ":").compactMap { Double($0) }
        switch parts.count {
        case 2: return parts[0] * 60 + parts[1]
        case 1: return parts[0]
        default: return nil
        }
    }
}

public struct LivePlay: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let side: MatchSide
    /// shot, miss, block, goal, hit, faceoff, giveaway, takeaway, penalty
    /// (hockey); shot, miss, free-throw (basketball); run, pass, kick, punt,
    /// score, turnover, other (American football).
    public let kind: String
    public let x: Double
    public let y: Double
    /// American football: where the play ended, on the same axis as `x`.
    public let toX: Double?
    public let period: Int
    public let clock: String?
    public let text: String
    public let points: Int?
    public let made: Bool?

    public init(id: String, side: MatchSide, kind: String, x: Double, y: Double, toX: Double? = nil,
                period: Int, clock: String? = nil, text: String, points: Int? = nil, made: Bool? = nil) {
        self.id = id
        self.side = side
        self.kind = kind
        self.x = x
        self.y = y
        self.toX = toX
        self.period = period
        self.clock = clock
        self.text = text
        self.points = points
        self.made = made
    }

    enum CodingKeys: String, CodingKey { case id, side, kind, x, y, toX, period, clock, text, points, made }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        side = try c.decode(String.self, forKey: .side) == "away" ? .away : .home
        kind = try c.decode(String.self, forKey: .kind)
        // Spots are clamped to the surface, whatever arrives.
        x = min(1, max(0, try c.decode(Double.self, forKey: .x)))
        y = min(1, max(0, try c.decode(Double.self, forKey: .y)))
        toX = try c.decodeIfPresent(Double.self, forKey: .toX).map { min(1, max(0, $0)) }
        period = try c.decodeIfPresent(Int.self, forKey: .period) ?? 0
        clock = try c.decodeIfPresent(String.self, forKey: .clock)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        points = try c.decodeIfPresent(Int.self, forKey: .points)
        made = try c.decodeIfPresent(Bool.self, forKey: .made)
    }

    /// Whether this play put points up.
    public var scored: Bool { made == true && (points ?? 0) > 0 }
}

/// American football: where the ball is and what's needed.
public struct FieldSpot: Decodable, Sendable, Equatable {
    public let side: MatchSide
    public let ball: Double
    public let firstDown: Double?
    public let driveStart: Double?
    public let down: Int?
    public let distance: Int?
    public let text: String?

    public init(side: MatchSide, ball: Double, firstDown: Double? = nil, driveStart: Double? = nil,
                down: Int? = nil, distance: Int? = nil, text: String? = nil) {
        self.side = side
        self.ball = ball
        self.firstDown = firstDown
        self.driveStart = driveStart
        self.down = down
        self.distance = distance
        self.text = text
    }

    enum CodingKeys: String, CodingKey { case side, ball, firstDown, driveStart, down, distance, text }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        side = try c.decode(String.self, forKey: .side) == "away" ? .away : .home
        ball = min(1, max(0, try c.decode(Double.self, forKey: .ball)))
        firstDown = try c.decodeIfPresent(Double.self, forKey: .firstDown).map { min(1, max(0, $0)) }
        driveStart = try c.decodeIfPresent(Double.self, forKey: .driveStart).map { min(1, max(0, $0)) }
        down = try c.decodeIfPresent(Int.self, forKey: .down)
        distance = try c.decodeIfPresent(Int.self, forKey: .distance)
        text = try c.decodeIfPresent(String.self, forKey: .text)
    }

    /// "3rd & 4", or "3rd & Goal" when the line to gain is the goal line.
    public var downAndDistance: String? {
        guard let down, (1...4).contains(down), let distance else { return nil }
        let ordinal = ["1st", "2nd", "3rd", "4th"][down - 1]
        return text?.localizedCaseInsensitiveContains("goal") == true
            ? "\(ordinal) & Goal" : "\(ordinal) & \(distance)"
    }
}

/// The leagues the relay has plays for.
public enum PlaysLeague: String, Decodable, Sendable, CaseIterable {
    case nhl, nba, nfl

    /// The league of an event, when it's one of these.
    public init?(event: Event) {
        switch (event.sportFamily, event.leagueCode?.lowercased()) {
        case (.hockey?, "nhl"?): self = .nhl
        case (.basketball?, "nba"?): self = .nba
        case (.football?, "nfl"?): self = .nfl
        default: return nil
        }
    }
}

/// Reads a game's plays from the relay.
public struct PlaysClient: Sendable {
    public let base: URL
    private let session: URLSession

    public init(base: URL, session: URLSession = .shared) {
        self.base = base
        self.session = session
    }

    /// The request for a market's game. The relay finds the game by the two
    /// teams and the day it starts.
    public func request(league: PlaysLeague, home: Team, away: Team, start: Date?) -> URLRequest? {
        guard var parts = URLComponents(url: base.appendingPathComponent("sports/plays"), resolvingAgainstBaseURL: false)
        else { return nil }
        func team(_ t: Team) -> String { "\(t.abbreviation ?? "")|\(t.name ?? t.alias ?? "")" }
        var items = [URLQueryItem(name: "league", value: league.rawValue),
                     URLQueryItem(name: "home", value: team(home)),
                     URLQueryItem(name: "away", value: team(away))]
        if let start { items.append(URLQueryItem(name: "start", value: ISO8601DateFormatter().string(from: start))) }
        parts.queryItems = items
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// The game's plays, or nil when the relay has no such game.
    public func plays(league: PlaysLeague, home: Team, away: Team, start: Date?) async throws -> LivePlays? {
        guard let request = request(league: league, home: home, away: away, start: start) else { return nil }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 404 { return nil }
        guard (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(LivePlays.self, from: data)
    }
}
