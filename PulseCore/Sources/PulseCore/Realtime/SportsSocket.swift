import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Live results

/// One live game as Polymarket's sports channel reports it.
/// Shape from https://docs.polymarket.com/api-reference/wss/sports, checked
/// against the live feed on 2026-12-23: most games carry a `slug`; some
/// (esports) carry only a `gameId`, the same id an event lists.
public struct SportResult: Sendable, Hashable, Decodable {
    public let slug: String?
    public let gameId: Int?
    public let live: Bool?
    public let ended: Bool?
    /// "2-1", in the order of the event's `teams`.
    public let score: String?
    /// Soccer: "1H", "HT", "2H", "ET", "PEN", "FT".
    public let period: String?
    /// "32:15" or "68": the match clock.
    public let elapsed: String?
    public let lastUpdate: String?
    /// Tennis: who serves, and the points in the current game ("15", "AD").
    public let serving: MatchSide?
    public let points: [String]?
    /// American football: the team with the ball, by abbreviation.
    public let turn: String?

    public init(slug: String? = nil, gameId: Int? = nil, live: Bool? = nil, ended: Bool? = nil, score: String? = nil,
                period: String? = nil, elapsed: String? = nil, lastUpdate: String? = nil,
                serving: MatchSide? = nil, points: [String]? = nil, turn: String? = nil) {
        self.slug = slug
        self.gameId = gameId
        self.live = live
        self.ended = ended
        self.score = score
        self.period = period
        self.elapsed = elapsed
        self.lastUpdate = lastUpdate
        self.serving = serving
        self.points = points
        self.turn = turn
    }

    enum CodingKeys: String, CodingKey {
        case slug, gameId, live, ended, score, period, elapsed, turn, liveState
        case lastUpdate = "last_update"
    }

    /// `liveState`, as the feed sent it for tennis on 2026-12-23:
    /// `{"sport":"tennis","tennis":{"homePoints":"15","awayPoints":"40","serving":"away","tiebreak":false}}`.
    private struct LiveState: Decodable {
        struct Tennis: Decodable {
            let homePoints: String?
            let awayPoints: String?
            let serving: String?
        }
        let tennis: Tennis?
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slug = try? c.decodeIfPresent(String.self, forKey: .slug)
        gameId = (try? c.decodeIfPresent(LenientInt.self, forKey: .gameId))??.value
        guard slug != nil || gameId != nil else {
            throw DecodingError.dataCorruptedError(forKey: .slug, in: c, debugDescription: "No game")
        }
        live = (try? c.decodeIfPresent(LenientBool.self, forKey: .live))??.value
        ended = (try? c.decodeIfPresent(LenientBool.self, forKey: .ended))??.value
        score = try? c.decodeIfPresent(String.self, forKey: .score)
        period = try? c.decodeIfPresent(String.self, forKey: .period)
        elapsed = try? c.decodeIfPresent(String.self, forKey: .elapsed)
        lastUpdate = try? c.decodeIfPresent(String.self, forKey: .lastUpdate)
        turn = try? c.decodeIfPresent(String.self, forKey: .turn)
        let tennis = (try? c.decodeIfPresent(LiveState.self, forKey: .liveState))??.tennis
        serving = tennis?.serving.flatMap { MatchSide(rawValue: $0.lowercased()) }.flatMap { $0 == .draw ? nil : $0 }
        if let home = tennis?.homePoints, let away = tennis?.awayPoints {
            points = [home, away]
        } else {
            points = nil
        }
    }

    /// Reads one frame: a single update or a list of them. Anything else,
    /// including the server's "ping", is nothing.
    public static func parse(_ data: Data) -> [SportResult] {
        let decoder = JSONDecoder()
        if let one = try? decoder.decode(SportResult.self, from: data) { return [one] }
        if let many = try? decoder.decode([Lenient].self, from: data) { return many.compactMap(\.value) }
        return []
    }

    private struct Lenient: Decodable {
        let value: SportResult?
        init(from decoder: Decoder) throws { value = try? SportResult(from: decoder) }
    }

    /// Whether this result is the game an event lists.
    ///
    /// The feed's slugs ("mci-liv-2025-02-03") can lack the league prefix
    /// an event's has ("epl-mci-liv-2025-02-03"), and side listings add a
    /// suffix ("-exact-score"). Both are cut back to "teams-date" and
    /// compared whole, so one game never matches another.
    public func matches(eventSlug: String?, gameId: Int? = nil) -> Bool {
        if let gameId, let mineId = self.gameId { return gameId == mineId }
        guard let slug, let eventSlug, let mine = Self.core(slug), let theirs = Self.core(eventSlug) else { return false }
        return mine == theirs || mine.hasSuffix("-" + theirs) || theirs.hasSuffix("-" + mine)
    }

    /// The slug up to and including its date ("yyyy-mm-dd"), lowercased.
    static func core(_ slug: String) -> String? {
        let parts = slug.lowercased().split(separator: "-").map(String.init)
        // At least two team codes, then the date.
        guard parts.count >= 5 else { return nil }
        for i in 4..<parts.count {
            let date = [parts[i - 2], parts[i - 1], parts[i]]
            if date.map(\.count) == [4, 2, 2], date.allSatisfy({ $0.allSatisfy(\.isNumber) }) {
                return parts[0...i].joined(separator: "-")
            }
        }
        return nil
    }
}

// MARK: - Connection

/// Polymarket's public sports channel: every live game's score, period and
/// clock, pushed as it changes. There's nothing to subscribe to; the
/// server sends every game, so this keeps only the one being watched.
///
/// Like `MarketSocket`: one connection, a reply to the server's ping, and
/// reconnecting with capped backoff when it drops.
public actor SportsSocket {
    private let url: URL
    private let session: URLSession
    private var task: URLSessionWebSocketTask?
    private var receiveLoop: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var reconnectAttempt = 0
    private var slug: String?
    private var gameId: Int?
    private var handler: (@Sendable (SportResult) -> Void)?
    private let maxBackoff: TimeInterval = 30

    public init(url: URL = PolymarketHost.sportsSocket, session: URLSession = NetworkCache.session) {
        self.url = url
        self.session = session
    }

    /// Starts watching one game; updates for it go to `handler`.
    public func watch(eventSlug: String?, gameId: Int?, _ handler: @escaping @Sendable (SportResult) -> Void) {
        self.handler = handler
        slug = eventSlug
        self.gameId = gameId
        if task == nil { connect() }
    }

    public func stop() {
        slug = nil
        gameId = nil
        handler = nil
        retry?.cancel()
        retry = nil
        receiveLoop?.cancel()
        receiveLoop = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        reconnectAttempt = 0
    }

    private func connect() {
        guard slug != nil || gameId != nil, task == nil else { return }
        let task = session.webSocketTask(with: url)
        self.task = task
        task.resume()
        receiveLoop?.cancel()
        receiveLoop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let task = await self.currentTask() else { return }
                do {
                    let message = try await task.receive()
                    await self.handle(message, from: task)
                } catch {
                    await self.dropped(task)
                    return
                }
            }
        }
    }

    private func currentTask() -> URLSessionWebSocketTask? { task }

    private func handle(_ message: URLSessionWebSocketTask.Message, from source: URLSessionWebSocketTask) {
        guard source === task, slug != nil || gameId != nil else { return }
        reconnectAttempt = 0
        let data: Data
        switch message {
        case .string(let text):
            // The server pings every 5 seconds and drops a client that
            // hasn't answered within 10.
            if text == "ping" || text == "PING" {
                source.send(.string("pong")) { _ in }
                return
            }
            guard let bytes = text.data(using: .utf8) else { return }
            data = bytes
        case .data(let bytes):
            data = bytes
        @unknown default:
            return
        }
        for result in SportResult.parse(data) where result.matches(eventSlug: slug, gameId: gameId) {
            handler?(result)
        }
    }

    private func dropped(_ source: URLSessionWebSocketTask) {
        guard source === task, slug != nil || gameId != nil else { return }
        task = nil
        reconnectAttempt += 1
        let delay = min(maxBackoff, pow(2.0, Double(min(reconnectAttempt, 6))) * 0.5) + Double.random(in: 0...0.5)
        retry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            await self?.reconnect()
        }
    }

    private func reconnect() {
        retry = nil
        connect()
    }
}
