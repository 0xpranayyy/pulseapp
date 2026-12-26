#if PERPS
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Live perps prices, pushed as they change.
///
/// Watching a position means knowing when the prices have gone quiet, so
/// this also reports whether the line is up: a screen must never show an old
/// price as if it were live.
///
/// Only the markets asked for are streamed. All 89 at once came to 47 KB a
/// second (measured 2026-12-25), about 170 MB an hour of someone's mobile
/// data. Updates are handed over four times a second at most, since each
/// market sends about two a second and every one would redraw the screen.
public actor PerpsSocket {
    public enum Event: Sendable {
        case prices([PerpTicker])
        case connected
        case disconnected
    }

    private let url: URL
    private let session: URLSession
    private var task: URLSessionWebSocketTask?
    private var receiveLoop: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var attempt = 0
    private var requestId = 0
    private var isUp = false
    private var lastHeard = Date.distantPast
    private var handler: (@Sendable (Event) -> Void)?
    private var wanted: Set<Int> = []
    private var subscribed: Set<Int> = []
    private var pending: [Int: PerpTicker] = [:]
    private var flush: Task<Void, Never>?

    public init(url: URL = PolymarketHost.perpsSocket, session: URLSession = NetworkCache.session) {
        self.url = url
        self.session = session
    }

    public func start(_ handler: @escaping @Sendable (Event) -> Void) {
        self.handler = handler
        if task == nil, retry == nil { connect() }
    }

    /// Changes which markets are streamed. Nothing to watch closes the line.
    public func watch(_ markets: Set<Int>) {
        guard markets != wanted else { return }
        wanted = markets
        if markets.isEmpty {
            close()
        } else if task != nil {
            sync()
        } else if retry == nil {
            connect()
        }
    }

    private func sync() {
        send("unsub", subscribed.subtracting(wanted))
        send("sub", wanted.subtracting(subscribed))
        subscribed = wanted
        pending = pending.filter { wanted.contains($0.key) }
    }

    private func send(_ request: String, _ markets: Set<Int>) {
        guard !markets.isEmpty, let task else { return }
        requestId += 1
        task.send(.string(Self.message(id: requestId, request, markets))) { _ in }
    }

    static func message(id: Int, _ request: String, _ markets: Set<Int>) -> String {
        let channels = markets.sorted().map { "\"tickers::\($0)\"" }.joined(separator: ",")
        return "{\"id\":\(id),\"req\":\"\(request)\",\"chs\":[\(channels)]}"
    }

    public func stop() {
        handler = nil
        wanted = []
        close()
    }

    private func close() {
        flush?.cancel(); flush = nil
        pending = [:]
        subscribed = []
        retry?.cancel(); retry = nil
        watchdog?.cancel(); watchdog = nil
        receiveLoop?.cancel(); receiveLoop = nil
        task?.cancel(with: .goingAway, reason: nil); task = nil
        attempt = 0
        isUp = false
    }

    private func connect() {
        guard handler != nil, !wanted.isEmpty, task == nil else { return }
        let task = session.webSocketTask(with: url)
        self.task = task
        lastHeard = Date()
        task.resume()
        subscribed = []
        sync()
        receiveLoop = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    await self?.handle(message, from: task)
                } catch {
                    await self?.dropped(task)
                    return
                }
            }
        }
        // Every market sends about two updates a second, day and night.
        // Silence is a dead line that hasn't been noticed yet, which phones
        // changing network do a lot.
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                await self?.checkQuiet(task)
            }
        }
    }

    private func checkQuiet(_ source: URLSessionWebSocketTask) {
        guard source === task, Date().timeIntervalSince(lastHeard) > 15 else { return }
        source.cancel(with: .goingAway, reason: nil)
        dropped(source)
    }

    private func handle(_ message: URLSessionWebSocketTask.Message, from source: URLSessionWebSocketTask) {
        guard source === task else { return }
        let data: Data
        switch message {
        case .string(let text): data = Data(text.utf8)
        case .data(let bytes): data = bytes
        @unknown default: return
        }
        let prices = Self.parse(data)
        guard !prices.isEmpty else { return }
        lastHeard = Date()
        attempt = 0
        if !isUp { isUp = true; handler?(.connected) }
        for price in prices where wanted.contains(price.id) { pending[price.id] = price }
        guard flush == nil, !pending.isEmpty else { return }
        flush = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            await self?.handOver()
        }
    }

    private func handOver() {
        flush = nil
        guard !pending.isEmpty else { return }
        let prices = Array(pending.values)
        pending = [:]
        handler?(.prices(prices))
    }

    private func dropped(_ source: URLSessionWebSocketTask) {
        guard source === task else { return }
        task = nil
        subscribed = []
        watchdog?.cancel(); watchdog = nil
        receiveLoop?.cancel(); receiveLoop = nil
        if isUp { isUp = false; handler?(.disconnected) }
        guard handler != nil, !wanted.isEmpty else { return }
        attempt += 1
        let delay = min(20, pow(2, Double(min(attempt, 6))) * 0.4) + Double.random(in: 0...0.4)
        retry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            await self?.reconnect()
        }
    }

    private func reconnect() {
        retry = nil
        connect()
    }

    private struct Frame: Decodable {
        let ch: String
        let data: Payload

        /// One market, or a list of them.
        enum Payload: Decodable {
            case tickers([PerpTicker])
            private struct Maybe: Decodable { let value: PerpTicker?
                init(from decoder: Decoder) throws { value = try? PerpTicker(from: decoder) } }
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let one = try? c.decode(PerpTicker.self) { self = .tickers([one]); return }
                self = .tickers(try c.decode([Maybe].self).compactMap(\.value))
            }
        }
    }

    static func parse(_ data: Data) -> [PerpTicker] {
        guard let frame = try? JSONDecoder().decode(Frame.self, from: data), frame.ch.hasPrefix("tickers::"),
              case .tickers(let prices) = frame.data else { return [] }
        return prices
    }
}
#endif
