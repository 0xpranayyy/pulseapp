import Foundation
import Observation
import PulseCore

/// A game's live state on its market page: the score, period and clock
/// from Polymarket's sports feed, the goals seen while the page is open,
/// and the trades streaming in.
///
/// The page opens with the event's own score, which is only as fresh as the
/// listing. The feed then keeps it current, so the scoreboard ticks and a
/// goal can be shown the moment it's reported.
@MainActor @Observable
final class LiveGame {
    let event: Event

    private(set) var score: String?
    private(set) var period: String?
    private(set) var elapsed: String?
    private(set) var live: Bool
    private(set) var ended: Bool

    /// Goals reported while the page was open, with the minute they came in.
    private(set) var goals: [GoalMark] = []
    /// The latest goal, while it's being shown.
    private(set) var moment: GoalMoment?

    /// When the clock was last reported, to carry the minute between reports.
    @ObservationIgnored private(set) var reportedAt = Date()
    /// Recent trades, read by the scene every frame. Not observed: the scene
    /// redraws on its own clock, and nothing else needs to.
    @ObservationIgnored private(set) var pulses: [TradePulse] = []
    @ObservationIgnored private var socket: SportsSocket?
    @ObservationIgnored private var nextSeed: UInt64 = 1

    init(event: Event) {
        self.event = event
        score = event.score
        period = event.period
        elapsed = event.elapsed
        live = event.live == true
        ended = event.ended == true
    }

    var isLive: Bool { live && !ended }
    var scores: [String]? { Event.figures(score: score) }
    var clock: String? { Event.clock(period: period, elapsed: elapsed) }
    var matchScore: MatchScore? { MatchScore(score) }

    /// The minute of play now: the last report, carried forward while the
    /// clock runs, but never more than three minutes past it, so a quiet
    /// feed doesn't race the clock ahead of the match.
    func minute(at date: Date) -> Double? {
        guard let base = MatchClock.minute(period: period, elapsed: elapsed) else { return nil }
        guard isLive, MatchClock.isRunning(period: period) else { return base }
        let carried = max(0, min(3, date.timeIntervalSince(reportedAt) / 60))
        return base + carried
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
        guard let socket else { return }
        self.socket = nil
        Task { await socket.stop() }
    }

    /// Applies one report. The clock goes first, so a goal in the same
    /// report is stamped with its own minute.
    func ingest(_ result: SportResult, at now: Date = Date()) {
        if let value = result.period, value != period { period = value }
        if let value = result.elapsed, value != elapsed { elapsed = value }
        if let value = result.live, value != live { live = value }
        if let value = result.ended, value != ended { ended = value }
        reportedAt = now

        guard let next = result.score, next != score else { return }
        let before = MatchScore(score)
        score = next
        guard let after = MatchScore(next) else { return }
        let minute = self.minute(at: now)
        let scored = MatchScore.goals(from: before, to: after)
        for side in scored {
            goals.append(GoalMark(side: side, minute: minute))
        }
        if let side = scored.last {
            moment = GoalMoment(side: side, minute: minute, at: now)
        }
        // A goal ruled out: its marker goes with it.
        if let before {
            if after.home < before.home { removeLast(.home, count: before.home - after.home) }
            if after.away < before.away { removeLast(.away, count: before.away - after.away) }
        }
    }

    private func removeLast(_ side: MatchSide, count: Int) {
        for _ in 0..<count {
            if let index = goals.lastIndex(where: { $0.side == side }) { goals.remove(at: index) }
        }
        if let moment, moment.side == side { self.moment = nil }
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
    /// For the scripted match the screenshots use.
    func replace(score: String?, period: String?, elapsed: String?, live: Bool) {
        self.score = score
        self.period = period
        self.elapsed = elapsed
        self.live = live
        ended = false
        reportedAt = Date()
    }
    #endif
}

struct GoalMark: Hashable {
    let side: MatchSide
    let minute: Double?
}

struct GoalMoment: Hashable {
    let id = UUID()
    let side: MatchSide
    let minute: Double?
    let at: Date
}

struct TradePulse {
    static let lifetime: TimeInterval = 1.5
    let side: MatchSide
    let dollars: Double
    let born: Date
    let seed: UInt64
}
