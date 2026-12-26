#if PERPS
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Perps market data. All public: no account, no signature.
public actor PerpsService {
    private let client: HTTPClient

    public init(client: HTTPClient = HTTPClient(baseURL: PolymarketHost.perps)) { self.client = client }

    /// A market Pulse can't read is left out rather than failing all of them.
    private struct Lossy<Item: Decodable & Sendable>: Decodable, Sendable {
        let items: [Item]
        private struct Maybe: Decodable { let value: Item?
            init(from decoder: Decoder) throws { value = try? Item(from: decoder) } }
        init(from decoder: Decoder) throws {
            items = try decoder.singleValueContainer().decode([Maybe].self).compactMap(\.value)
        }
    }

    public func board() async throws -> PerpBoard {
        async let instruments: Lossy<PerpInstrument> = client.get("/v1/info/instruments")
        async let tickers: Lossy<PerpTicker> = client.get("/v1/info/tickers")
        async let statistics: Lossy<PerpStatistics> = client.get("/v1/info/statistics")
        // Prices are the point; without the day's figures the list still works.
        let day = (try? await statistics)?.items ?? []
        return PerpBoard(instruments: try await instruments.items, tickers: try await tickers.items, statistics: day)
    }

    public func tickers() async throws -> [PerpTicker] {
        let reply: Lossy<PerpTicker> = try await client.get("/v1/info/tickers")
        return reply.items
    }

    private struct Page: Decodable, Sendable {
        let data: [PerpCandle]
    }

    public func candles(_ instrument: Int, range: PerpRange, now: Date = Date()) async throws -> [PerpCandle] {
        let start = Int((now.timeIntervalSince1970 - range.seconds) * 1000)
        let page: Page = try await client.get("/v1/info/klines", query: [
            "instrument_id": String(instrument), "interval": range.interval, "start_timestamp": String(start)
        ])
        return page.data.sorted { $0.time < $1.time }
    }
}

public enum PerpRange: String, Sendable, Hashable, CaseIterable, Identifiable {
    case hour, day, week, month, all

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .hour: "1H"
        case .day: "1D"
        case .week: "1W"
        case .month: "1M"
        case .all: "All"
        }
    }

    var seconds: Double {
        switch self {
        case .hour: 3_600
        case .day: 86_400
        case .week: 7 * 86_400
        case .month: 30 * 86_400
        case .all: 900 * 86_400
        }
    }

    /// Fine enough to look smooth, and always under the 1,000-bar page.
    var interval: String {
        switch self {
        case .hour: "1m"
        case .day: "5m"
        case .week: "1h"
        case .month: "4h"
        case .all: "1d"
        }
    }
}
#endif
