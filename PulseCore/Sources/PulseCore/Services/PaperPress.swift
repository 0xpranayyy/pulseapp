import Foundation

/// Prints the day's edition from public Polymarket data, on the phone. No
/// account, no server of ours, and nothing about the reader is sent.
public struct PaperPress: Sendable {
    private let gamma: GammaService
    private let data: DataService

    public init(gamma: GammaService, data: DataService) {
        self.gamma = gamma
        self.data = data
    }

    /// One edition. Throws only when the busiest markets can't be read: a
    /// page whose data is missing is left out instead.
    public func print(now: Date = Date(), calendar: Calendar = .current) async throws -> DailyPaper {
        async let first = gamma.events(limit: 50)
        async let second = try? gamma.events(limit: 50, offset: 50)
        // The biggest of all time, which are about months ahead, not today.
        async let lasting = try? gamma.events(limit: 50, sort: .volume)
        async let new = try? gamma.newEvents(days: 2.5)
        async let upcoming = try? gamma.upcomingGames(within: 24 * 3600)
        async let settled = settledMarkets(now: now)

        let head = try await first
        var seen = Set<String>()
        let busy = (head + (await second ?? [])).filter { seen.insert($0.id).inserted }
        let results = await settled
        let story = PaperEditor.leadStory(results: results, moves: PaperEditor.moves(busy))
        return PaperEditor.edition(
            day: DailyPaper.day(for: now, calendar: calendar), now: now, busy: busy, lasting: await lasting ?? [],
            new: await new ?? [], upcoming: await upcoming ?? [], results: results,
            leadChart: await chart(for: story), lead: story, calendar: calendar)
    }

    private func settledMarkets(now: Date) async -> [DailyPaper.Result] {
        async let all = try? gamma.settledMarkets(since: now.addingTimeInterval(-48 * 3600))
        async let games = try? gamma.settledMarkets(since: now.addingTimeInterval(-48 * 3600), moneylines: true)
        let markets = PaperEditor.worthChecking((await all ?? []) + (await games ?? []), now: now)
        let data = data
        let before = await concurrentMap(markets) { market -> (String, Double)? in
            guard let token = market.tokenIds.first, let settled = market.settledAt,
                  let history = try? await data.priceHistory(tokenId: token, interval: .oneWeek) else { return nil }
            let cutoff = Int(settled.timeIntervalSince1970) - 24 * 3600
            // Listed less than a day before it settled: there's no "day before".
            return history.last { $0.t <= cutoff }.map { (market.id, $0.p) }
        }
        return PaperEditor.results(markets, chanceBefore: Dictionary(before.compactMap { $0 }, uniquingKeysWith: { a, _ in a }))
    }

    private func chart(for story: DailyPaper.Lead.Story?) async -> [PricePoint] {
        switch story {
        case .upset(let result)?:
            guard let token = result.favouriteTokenId else { return [] }
            let day = (try? await data.priceHistory(tokenId: token, interval: .oneDay)) ?? []
            guard let fall = DailyPaper.Lead.collapse(in: day) else { return day }
            // The hour and a half before the fall, and a little after.
            return day.filter { $0.t >= fall.from.t - 5_400 && $0.t <= fall.to.t + 1_500 }
        case .move(let move)?:
            guard let token = move.tokenId else { return [] }
            return (try? await data.priceHistory(tokenId: token, interval: .oneDay)) ?? []
        case nil:
            return []
        }
    }
}

extension GammaService {
    /// The most traded markets that were due since `since` and have settled.
    func settledMarkets(since: Date, moneylines: Bool = false, limit: Int = 60) async throws -> [SettledMarket] {
        let dates = ISO8601DateFormatter()
        var query: [String: String?] = [
            "closed": "true", "order": "volumeNum", "ascending": "false", "limit": String(limit),
            "end_date_min": dates.string(from: since), "end_date_max": dates.string(from: Date().addingTimeInterval(12 * 3600)),
        ]
        if moneylines { query["sports_market_types"] = "moneyline" }
        return try await settled(query)
    }
}
