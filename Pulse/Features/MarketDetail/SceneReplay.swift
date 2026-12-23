#if DEBUG
import Foundation
import PulseCore

/// Scripted games for the screenshot runs, which can't wait for a real one:
/// the score, clock, serve and possession move as the sports feed would
/// report them, trades stream in, and scoring lands on cue. Debug builds
/// only.
///
/// `-PulseScreen scene-soccer` (or `-basketball`, `-tennis`, `-football`,
/// `-hockey`) opens a big game of that sport with its script; `match` and
/// `match-goal` are soccer's.
@MainActor
enum SceneReplay {
    /// One step of a script: after `wait` seconds, this report.
    /// A real game's plays, read once through the relay, then fed in one
    /// at a time: what was there before, then the last few arriving every
    /// couple of seconds, as they would during the game.
    static func replay(plays client: PlaysClient?, query: (league: PlaysLeague, home: Team, away: Team, start: Date?),
                       game: LiveGame) {
        guard let client else { return }
        Task { @MainActor [weak game] in
            guard let all = try? await client.plays(league: query.league, home: query.home, away: query.away,
                                                    start: query.start) else { return }
            let plays = all.plays
            let held = min(10, plays.count)
            func upTo(_ count: Int) -> LivePlays {
                let shown = Array(plays.prefix(count))
                // The ball follows the plays for American football; the
                // whole field arrives with the last one.
                var field: FieldSpot? = all.field
                if count < plays.count, let last = shown.last, all.league == .nfl {
                    field = FieldSpot(side: last.side, ball: last.toX ?? last.x)
                }
                return LivePlays(league: all.league, source: all.source, gameId: all.gameId, state: .live,
                                 period: all.period, plays: shown, field: field)
            }
            game?.apply(upTo(plays.count - held))
            for count in (plays.count - held + 1)...max(plays.count - held + 1, plays.count) {
                try? await Task.sleep(for: .milliseconds(2300))
                guard let game, !Task.isCancelled else { return }
                game.apply(upTo(count))
            }
        }
    }

    private struct Step {
        let wait: Double
        let result: SportResult
    }

    static func start(kind: SceneKind, game: LiveGame, quiet: Bool = false) {
        let slug = game.event.slug
        let (opening, script) = script(kind, slug: slug, game: game)
        // With real plays, the game stays live but nothing is scripted.
        let steps = quiet ? [] : script
        opening(game)
        Task { @MainActor [weak game] in
            var generator = SplitMix(seed: 7)
            var clock = 0.0
            var next = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(450))
                guard let game else { return }
                clock += 0.45
                game.add(trades: trades(&generator))
                while next < steps.count, clock >= steps[next].wait {
                    game.ingest(steps[next].result)
                    next += 1
                }
            }
        }
    }

    /// A handful of trades every beat, leaning to the first side.
    private static func trades(_ generator: inout SplitMix) -> [(side: MatchSide, dollars: Double)] {
        let count = Int(generator.next() % 4)
        return (0..<count).map { _ in
            let roll = Double(generator.next() % 1000) / 1000
            let side: MatchSide = roll < 0.55 ? .home : .away
            return (side, 20 * pow(10, Double(generator.next() % 1000) / 1000 * 2.4))
        }
    }

    private static func script(_ kind: SceneKind, slug: String?, game: LiveGame)
        -> (opening: (LiveGame) -> Void, steps: [Step]) {
        func at(_ wait: Double, score: String? = nil, period: String? = nil, elapsed: String? = nil,
                serving: MatchSide? = nil, points: [String]? = nil, turn: String? = nil) -> Step {
            Step(wait: wait, result: SportResult(slug: slug, live: true, score: score, period: period, elapsed: elapsed,
                                                 serving: serving, points: points, turn: turn))
        }
        switch kind {
        case .soccer:
            let soon = ScreenshotRoute.is("match-goal") || ScreenshotRoute.is("scene-soccer")
            return ({ $0.replace(score: "0-0", period: "2H", elapsed: soon ? "66:40" : "61:05", live: true) },
                    [at(soon ? 2.7 : 13.5, score: "1-0", period: "2H", elapsed: soon ? "67:12" : "64:20")])
        case .hockey:
            return ({ $0.replace(score: "1-1", period: "P2", elapsed: "11:20", live: true) },
                    [at(3, score: "2-1", period: "P2", elapsed: "11:58"),
                     at(14, score: "2-2", period: "P2", elapsed: "15:02")])
        case .basketball:
            // A 9–0 run turns the game, then the lead changes hands.
            var steps: [Step] = []
            var home = 61, away = 66, minute = 4.0
            let sequence: [(MatchSide, Int)] = [(.home, 2), (.home, 3), (.away, 0), (.home, 2), (.home, 2),
                                                (.away, 2), (.away, 3), (.home, 3), (.away, 2), (.home, 1), (.home, 1)]
            for (index, (side, points)) in sequence.enumerated() where points > 0 {
                if side == .home { home += points } else { away += points }
                minute += 0.6
                steps.append(at(1.4 + Double(index) * 1.6, score: "\(home)-\(away)", period: "Q3",
                                elapsed: String(format: "%02d:%02d", Int(minute), Int(minute * 60) % 60)))
            }
            return ({ $0.replace(score: "61-66", period: "Q3", elapsed: "04:00", live: true) }, steps)
        case .football:
            let teams = game.event.teams ?? []
            let homeTurn = teams.first?.abbreviation, awayTurn = teams.last?.abbreviation
            return ({ $0.replace(score: "14-10", period: "Q3", elapsed: "06:12", live: true, possession: .home) },
                    [at(3, score: "20-10", period: "Q3", elapsed: "06:40", turn: homeTurn),
                     at(7, score: "21-10", period: "Q3", elapsed: "06:44", turn: homeTurn),
                     at(9, period: "Q3", elapsed: "06:50", turn: awayTurn),
                     at(15, score: "21-13", period: "Q3", elapsed: "09:30", turn: awayTurn)])
        case .tennis:
            // A hold, then a break, then the set.
            return ({ $0.replace(score: "6-4, 3-3", period: "S2", elapsed: nil, live: true,
                                 serving: .home, points: ["15", "0"]) },
                    [at(1.2, points: ["30", "0"]),
                     at(2.4, points: ["40", "0"]),
                     at(3.4, score: "6-4, 4-3", serving: .away, points: ["0", "0"]),
                     at(6.2, points: ["0", "15"]),
                     at(7.2, points: ["0", "30"]),
                     at(8.2, points: ["15", "30"]),
                     at(9.2, points: ["15", "40"]),
                     at(10.2, points: ["30", "40"]),
                     at(11.2, score: "6-4, 5-3", serving: .home, points: ["0", "0"]),
                     at(13.4, points: ["15", "0"]),
                     at(14.4, points: ["40", "15"]),
                     at(15.6, score: "6-4, 6-3, 0-0", serving: .away, points: ["0", "0"])])
        }
    }
}

/// A small, repeatable random sequence.
private struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
#endif
