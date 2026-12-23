#if DEBUG
import Foundation
import PulseCore

/// A scripted match for the screenshot runs, which can't wait for a real
/// one: the score and clock move as a feed would report them, trades
/// stream in, and a goal lands on cue. Debug builds only.
///
/// `-PulseScreen match` opens the busiest football match with this replay;
/// `match-goal` goes straight to the goal.
@MainActor
enum MatchReplay {
    static func start(game: LiveGame, lines: ThreeWayLines, model: MarketDetailViewModel) {
        let goalSoon = ScreenshotRoute.is("match-goal")
        game.replace(score: "0-0", period: "2H", elapsed: goalSoon ? "66:40" : "61:05", live: true)
        Task { @MainActor [weak game] in
            var tick = 0
            var generator = SplitMix(seed: 7)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(450))
                // Ends with the page.
                guard let game else { return }
                tick += 1
                // A handful of trades every beat, leaning to the favourite.
                let count = Int(generator.next() % 4)
                var trades: [(side: MatchSide, dollars: Double)] = []
                for _ in 0..<count {
                    let roll = Double(generator.next() % 1000) / 1000
                    let side: MatchSide = roll < 0.52 ? .home : roll < 0.7 ? .draw : .away
                    let dollars = 20 * pow(10, Double(generator.next() % 1000) / 1000 * 2.4)
                    trades.append((side, dollars))
                }
                game.add(trades: trades)
                // The goal: a few seconds in for match-goal, later otherwise.
                if tick == (goalSoon ? 6 : 30) {
                    game.ingest(SportResult(slug: game.event.slug, live: true, score: "1-0",
                                            period: "2H", elapsed: goalSoon ? "67:12" : "64:20"))
                }
            }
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
