#if PERPS
import SwiftUI
import Observation
import PulseCore

/// One market and its live price. Each is its own object, so a price moving
/// four times a second redraws that market and nothing around it.
@MainActor
@Observable
final class PerpLive: Identifiable {
    nonisolated let id: Int
    fileprivate(set) var market: PerpMarket

    init(_ market: PerpMarket) {
        id = market.id
        self.market = market
    }
}

/// Perps prices for the whole app: the Home tab, a market's page and any
/// position being watched all read from here, over one connection.
@MainActor
@Observable
final class PerpsStore: HomeTopicModel {
    /// The list as last loaded. It decides order; live prices never do, so
    /// nothing moves under a finger.
    private(set) var board = PerpBoard()
    private(set) var state: TopicState = .loading
    /// The live line is up. A position on screen says so when it isn't.
    private(set) var isLive = false
    private(set) var pricedAt: Date?

    @ObservationIgnored private var lives: [Int: PerpLive] = [:]
    @ObservationIgnored private var watched: [String: Set<Int>] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?
    private let service: PerpsService
    private let socket: PerpsSocket

    init(service: PerpsService = PerpsService(), socket: PerpsSocket = PerpsSocket()) {
        self.service = service
        self.socket = socket
    }

    var isEmpty: Bool { board.isEmpty }

    subscript(id: Int) -> PerpLive? { lives[id] }

    func live(_ markets: [PerpMarket]) -> [PerpLive] { markets.compactMap { lives[$0.id] } }

    // MARK: Loading

    func load() async {
        if let loading { return await loading.value }
        let task = Task { await fetch() }
        loading = task
        await task.value
        loading = nil
    }

    private func fetch() async {
        do {
            let next = try await service.board()
            guard !next.isEmpty else { throw APIError.decoding("No perps markets") }
            for market in next.markets {
                if let live = lives[market.id] {
                    if live.market != market { live.market = market }
                } else {
                    lives[market.id] = PerpLive(market)
                }
            }
            board = next
            pricedAt = Date()
            if state != .loaded { state = .loaded }
        } catch {
            guard !Task.isCancelled, board.isEmpty else { return }
            state = .failed(ScreenProblem(error, fallback: "Perps markets didn’t load. Try again."))
        }
    }

    func refreshPrices() async {
        guard let prices = try? await service.tickers() else { return }
        apply(prices)
    }

    func candles(_ id: Int, _ range: PerpRange) async throws -> [PerpCandle] {
        try await service.candles(id, range: range)
    }

    private func apply(_ prices: [PerpTicker]) {
        for price in prices {
            guard let live = lives[price.id] else { continue }
            let next = live.market.ticker.updated(by: price)
            if next != live.market.ticker { live.market.ticker = next }
        }
        pricedAt = Date()
    }

    // MARK: Watching

    /// Streams these markets until `owner` asks for others or none.
    func watch(_ owner: String, _ ids: Set<Int>) {
        guard watched[owner, default: []] != ids else { return }
        watched[owner] = ids.isEmpty ? nil : ids
        let all = watched.values.reduce(into: Set<Int>()) { $0.formUnion($1) }
        let socket = self.socket
        Task { [weak self] in
            await socket.start { [weak self] event in
                Task { @MainActor [weak self] in self?.receive(event) }
            }
            await socket.watch(all)
        }
        if all.isEmpty { isLive = false }
    }

    private func receive(_ event: PerpsSocket.Event) {
        switch event {
        case .prices(let prices): apply(prices)
        case .connected: isLive = true
        case .disconnected: isLive = false
        }
    }
}
#endif
