import Foundation
import Observation
import PulseCore

/// A game's live state on its market page: the score, period and clock
/// from Polymarket's sports feed, the scoring seen while the page is open,
/// and the trades streaming in.
///
/// The page opens with the event's own score, which is only as fresh as the
/// listing. The feed then keeps it current, so the scoreboard ticks and a
/// goal, basket, touchdown or break of serve can be shown the moment it's
/// reported.
@MainActor @Observable
final class LiveGame {
    let event: Event
    let family: SportFamily?
    let shape: GameProgress.Shape?

    private(set) var score: String?
    private(set) var period: String?
    private(set) var elapsed: String?
    private(set) var live: Bool
    private(set) var ended: Bool
    /// Tennis: who serves, and the points in the game ("30", "AD").
    private(set) var serving: MatchSide?
    private(set) var points: [String]?
    /// American football: the side with the ball.
    private(set) var possession: MatchSide?

    /// Scoring reported while the page was open, where it fell in the game.
    private(set) var marks: [ScoreMark] = []
    /// The latest scoring, while it's being shown.
    private(set) var moment: SceneMoment?
    /// The score when the page opened, so the game's flow can be drawn
    /// from there.
    private(set) var openingScore: MatchScore?

    /// Plays where they really happened (NHL, NBA, NFL), when the relay has
    /// the game: shots, hits and faceoffs at their spots, the ball on its
    /// yard line. Empty for every other game, whose scene is illustrated.
    private(set) var plays: [LivePlay] = []
    /// American football: the ball's spot, the line to gain and the down.
    private(set) var field: FieldSpot?
    /// Every score of the game, for its flow from the start.
    private(set) var scoring: [PlayScore] = []
    /// Who the plays come from, to credit ("NHL", "ESPN").
    private(set) var playsSource: String?

    /// When the clock was last reported, to carry it between reports.
    @ObservationIgnored private(set) var reportedAt = Date()
    /// Recent trades, read by the scene every frame. Not observed: the scene
    /// redraws on its own clock, and nothing else needs to.
    @ObservationIgnored private(set) var pulses: [TradePulse] = []
    @ObservationIgnored private var socket: SportsSocket?
    @ObservationIgnored private var playsTask: Task<Void, Never>?
    /// When each play was first seen, so the newest is drawn arriving and
    /// the ones already there when the page opened aren't.
    @ObservationIgnored private(set) var playSeen: [String: Date] = [:]
    /// Told the score after every report from the feed.
    @ObservationIgnored var onReport: ((SeenScore) -> Void)?
    @ObservationIgnored private var nextSeed: UInt64 = 1
    /// Basketball: the side on a run, and its unanswered points.
    @ObservationIgnored private var run: (side: MatchSide, points: Int)?

    init(event: Event) {
        self.event = event
        family = event.sportFamily
        shape = GameProgress.shape(for: event.sportFamily, league: event.leagueCode)
        score = event.score
        period = event.period
        elapsed = event.elapsed
        live = event.live == true
        ended = event.ended == true
        openingScore = MatchScore(event.score)
    }

    var isLive: Bool { live && !ended }
    var scores: [String]? { Event.figures(score: score) }
    var clock: String? { Event.clock(period: period, elapsed: elapsed) }
    var matchScore: MatchScore? { MatchScore(score) }
    var tennisScore: TennisScore? { TennisScore(score) }

    /// A soccer match's minute: the last report, carried forward while the
    /// clock runs, but never more than three minutes past it, so a quiet
    /// feed doesn't race the clock ahead of the match.
    func minute(at date: Date) -> Double? {
        guard let base = MatchClock.minute(period: period, elapsed: elapsed) else { return nil }
        guard isLive, MatchClock.isRunning(period: period) else { return base }
        return base + max(0, min(3, date.timeIntervalSince(reportedAt) / 60))
    }

    /// How far through regulation the game is, 0 to 1, carried forward the
    /// same way: a minute at most for sports whose clock stops often.
    func progress(at date: Date) -> Double? {
        guard let shape else { return nil }
        guard let base = GameProgress.fraction(period: period, elapsed: elapsed, shape: shape) else { return nil }
        guard isLive, GameProgress.isRunning(period: period) else { return base }
        let cap: Double = family == .soccer ? 3 : 1
        let carried = max(0, min(cap, date.timeIntervalSince(reportedAt) / 60))
        return min(1, base + carried / (shape.minutes * Double(shape.periods)))
    }

    // MARK: Feed

    func start() {
        guard socket == nil, event.isGame, !ended else { return }
        let socket = SportsSocket()
        self.socket = socket
        let slug = event.slug
        let gameId = event.gameId?.value
        Task {
            await socket.watch(eventSlug: slug, gameId: gameId) { [weak self] result in
                Task { @MainActor in self?.ingest(result) }
            }
        }
    }

    func stop() {
        playsTask?.cancel()
        playsTask = nil
        guard let socket else { return }
        self.socket = nil
        Task { await socket.stop() }
    }

    // MARK: Plays

    /// Follows the game's plays: every few seconds while it's on, once for a
    /// finished game (its shot map still tells the story), and not at all
    /// for a league the relay doesn't cover.
    func startPlays(_ client: PlaysClient?, query: (league: PlaysLeague, home: Team, away: Team, start: Date?)? = nil) {
        guard playsTask == nil, let client else { return }
        let league: PlaysLeague, home: Team, away: Team, start: Date?
        if let query {
            (league, home, away, start) = query
        } else {
            guard let found = PlaysLeague(event: event), let teams = event.teams, teams.count == 2 else { return }
            (league, home, away, start) = (found, teams[0], teams[1], PolyDate.parse(event.startTime))
        }
        playsTask = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                let wait: Duration
                do {
                    let result = try await client.plays(league: league, home: home, away: away, start: start)
                    guard let self, !Task.isCancelled else { return }
                    guard let result else { return }   // No such game: nothing to follow.
                    self.apply(result)
                    if result.state == .final { return }
                    failures = 0
                    wait = result.state == .pre ? .seconds(60) : .seconds(6)
                } catch {
                    // A source hiccup: back off, then try again.
                    failures += 1
                    if failures > 8 { return }
                    wait = .seconds(min(60, 6 * failures))
                }
                try? await Task.sleep(for: wait)
            }
        }
    }

    /// Takes a fresh read of the plays. Plays already there when the page
    /// opened count as old; anything after is new and is drawn arriving.
    func apply(_ result: LivePlays, at now: Date = Date()) {
        let first = playSeen.isEmpty
        for play in result.plays where playSeen[play.id] == nil {
            playSeen[play.id] = first ? .distantPast : now
        }
        if result.plays != plays { plays = result.plays }
        if result.field != field { field = result.field }
        if result.scoring != scoring { scoring = result.scoring }
        if playsSource != result.source { playsSource = result.source }
    }

    /// The plays of the period being played (or the last one, once it's
    /// over), oldest first.
    var currentPlays: [LivePlay] {
        guard let period = plays.map(\.period).max() else { return [] }
        return plays.filter { $0.period == period }
    }

    /// How long ago a play was first seen; nil for plays already there
    /// when the page opened.
    func age(of play: LivePlay, at now: Date) -> Double? {
        guard let seen = playSeen[play.id], seen != .distantPast else { return nil }
        return now.timeIntervalSince(seen)
    }

    /// Applies one report. The clock goes first, so scoring in the same
    /// report is placed at its own moment.
    func ingest(_ result: SportResult, at now: Date = Date()) {
        defer {
            if let score {
                onReport?(SeenScore(score: score, period: period, elapsed: elapsed, live: live, ended: ended, at: now))
            }
        }
        if let value = result.period, value != period { period = value }
        if let value = result.elapsed, value != elapsed { elapsed = value }
        if let value = result.live, value != live { live = value }
        if let value = result.ended, value != ended { ended = value }
        if let value = result.points, value != points { points = value }
        if let turn = result.turn?.lowercased(), let teams = event.teams, teams.count == 2 {
            let side: MatchSide? = teams[0].abbreviation?.lowercased() == turn ? .home
                : teams[1].abbreviation?.lowercased() == turn ? .away : nil
            if side != possession { possession = side }
        }
        reportedAt = now
        let serverBefore = serving
        if let value = result.serving, value != serving { serving = value }

        guard let next = result.score, next != score else { return }
        let before = score
        score = next
        if family == .tennis {
            scoreTennis(from: TennisScore(before), to: TennisScore(next), server: serverBefore, at: now)
        } else {
            scorePoints(from: MatchScore(before), to: MatchScore(next), at: now)
        }
    }

    private func scoreTennis(from old: TennisScore?, to new: TennisScore?, server: MatchSide?, at now: Date) {
        guard let new, let change = TennisScore.change(from: old, to: new, server: server) else { return }
        switch change {
        case let .game(side, isBreak):
            moment = SceneMoment(side: side, kind: isBreak ? .breakOfServe : .hold, points: 1,
                                 progress: nil, minute: nil, at: now)
        case let .set(side, games):
            moment = SceneMoment(side: side, kind: .set, points: 1, progress: nil, minute: nil,
                                 games: games, at: now)
        }
    }

    private func scorePoints(from old: MatchScore?, to new: MatchScore?, at now: Date) {
        guard let new else { return }
        if openingScore == nil { openingScore = new }
        guard let old else { return }
        // A score ruled out: its marks go with it.
        if new.home < old.home || new.away < old.away {
            trimMarks(to: new)
            if let moment, moment.at > now.addingTimeInterval(-10) { self.moment = nil }
            return
        }
        let at = progress(at: now)
        let minute = family == .soccer ? self.minute(at: now) : nil
        let wasLeading = old.home == old.away ? nil : (old.home > old.away ? MatchSide.home : .away)
        let leading = new.home == new.away ? nil : (new.home > new.away ? MatchSide.home : .away)
        for change in ScoreChange.scored(from: old, to: new) {
            let units = family == .soccer || family == .hockey ? change.points : 1
            for _ in 0..<max(units, 0) {
                marks.append(ScoreMark(side: change.side, points: units == 1 ? change.points : 1,
                                       progress: at, minute: minute, margin: new.home - new.away))
            }
            if run?.side == change.side {
                run?.points += change.points
            } else {
                run = (change.side, change.points)
            }
            moment = SceneMoment(side: change.side, kind: kind(points: change.points), points: change.points,
                                 progress: at, minute: minute, run: run?.points ?? change.points,
                                 leadChange: leading == change.side && wasLeading != nil && wasLeading != leading,
                                 at: now)
        }
        if marks.count > 120 { marks.removeFirst(marks.count - 120) }
    }

    private func kind(points: Int) -> SceneMoment.Kind {
        switch family {
        case .soccer?, .hockey?: return .goal
        case .football?:
            switch points {
            case 6...: return .touchdown
            case 3: return .fieldGoal
            case 2: return .safety
            default: return .extraPoint
            }
        default: return .basket
        }
    }

    private func trimMarks(to score: MatchScore) {
        func total(_ side: MatchSide) -> Int { marks.filter { $0.side == side }.reduce(0) { $0 + $1.points } }
        for side in [MatchSide.home, .away] {
            let target = side == .home ? score.home : score.away
            let opening = side == .home ? (openingScore?.home ?? 0) : (openingScore?.away ?? 0)
            while total(side) > max(0, target - opening), let index = marks.lastIndex(where: { $0.side == side }) {
                marks.remove(at: index)
            }
        }
        run = nil
    }

    // MARK: Trades

    /// Trades from one socket batch. A busy market can fill dozens at once,
    /// so only the largest few are drawn, staggered so they don't land as
    /// one clump.
    func add(trades: [(side: MatchSide, dollars: Double)], at now: Date = Date()) {
        guard !trades.isEmpty else { return }
        let kept = trades.sorted { $0.dollars > $1.dollars }.prefix(6)
        for (index, trade) in kept.enumerated() {
            pulses.append(TradePulse(side: trade.side, dollars: trade.dollars,
                                     born: now.addingTimeInterval(Double(index) * 0.07), seed: nextSeed))
            nextSeed &+= 0x9E37_79B9
        }
        let cutoff = now.addingTimeInterval(-TradePulse.lifetime)
        pulses.removeAll { $0.born < cutoff }
        if pulses.count > 40 { pulses.removeFirst(pulses.count - 40) }
    }

    #if DEBUG
    /// For the scripted games the screenshots use.
    func replace(score: String?, period: String?, elapsed: String?, live: Bool,
                 serving: MatchSide? = nil, points: [String]? = nil, possession: MatchSide? = nil) {
        self.score = score
        self.period = period
        self.elapsed = elapsed
        self.live = live
        self.serving = serving
        self.points = points
        self.possession = possession
        ended = false
        openingScore = MatchScore(score)
        reportedAt = Date()
    }
    #endif
}

/// Scoring seen live, for the timeline.
struct ScoreMark: Hashable {
    let side: MatchSide
    let points: Int
    /// 0 to 1 through regulation.
    let progress: Double?
    /// Soccer's minute.
    let minute: Double?
    /// Home minus away, after it.
    let margin: Int
}

/// A moment worth showing: a goal, a basket, a touchdown, a break of serve.
struct SceneMoment: Hashable {
    enum Kind: Hashable {
        case goal, basket, touchdown, fieldGoal, extraPoint, safety, hold, breakOfServe, set
    }

    let id = UUID()
    let side: MatchSide
    let kind: Kind
    let points: Int
    let progress: Double?
    let minute: Double?
    /// Basketball: the scorer's unanswered points, this basket included.
    let run: Int
    let leadChange: Bool
    /// Tennis: a finished set's games, home first.
    let games: [Int]
    let at: Date

    init(side: MatchSide, kind: Kind, points: Int, progress: Double?, minute: Double?,
         run: Int = 0, leadChange: Bool = false, games: [Int] = [], at: Date) {
        self.side = side
        self.kind = kind
        self.points = points
        self.progress = progress
        self.minute = minute
        self.run = run
        self.leadChange = leadChange
        self.games = games
        self.at = at
    }
}

struct TradePulse {
    static let lifetime: TimeInterval = 1.5
    let side: MatchSide
    let dollars: Double
    let born: Date
    let seed: UInt64
}
