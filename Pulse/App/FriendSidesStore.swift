import Foundation
import Observation
import PulseCore

/// Picks made with friends: the links that arrive, the ones you send, and
/// who has been right. All of it stays on the phone. A link carries a first
/// name, a market and a side, and never an amount or a wallet.
@MainActor @Observable
final class FriendSidesStore {
    private(set) var journal: SideJournal
    /// Your first name, as friends will see it.
    var name: String {
        didSet { defaults.set(name, forKey: Key.name) }
    }
    /// A link just opened, until it's dealt with.
    var incoming: SideLink?
    /// Settled since you last looked.
    private(set) var fresh: Set<String> = []

    private let gamma: GammaService
    private let clob: ClobService
    private let defaults: UserDefaults
    private var resolving = false

    private enum Key {
        static let journal = "pulse.sides.journal"
        static let name = "pulse.sides.name"
    }

    init(gamma: GammaService, clob: ClobService, defaults: UserDefaults = .standard) {
        self.gamma = gamma
        self.clob = clob
        self.defaults = defaults
        name = defaults.string(forKey: Key.name) ?? ""
        journal = defaults.data(forKey: Key.journal)
            .flatMap { try? JSONDecoder().decode(SideJournal.self, from: $0) } ?? SideJournal()
    }

    var cleanName: String? { FriendName.clean(name) }

    /// Takes a link if it's one of ours, and says whether it was.
    func open(_ url: URL) -> Bool {
        guard let link = SideLink(url: url) else { return false }
        incoming = link
        return true
    }

    /// The market behind a link or a pick, at its live price. Nil when
    /// Polymarket no longer has it.
    func match(eventId: String, marketId: String) async throws -> SideMatch? {
        guard var event = try await gamma.event(id: eventId) else { return nil }
        if let token = event.markets?.first(where: { $0.id == marketId })?.yesTokenId {
            event = event.withLivePrices(await clob.quotes(tokenIds: [token]))
        }
        guard let market = event.markets?.first(where: { $0.id == marketId }) else { return nil }
        return SideMatch(event: event, market: market)
    }

    // MARK: Picks

    /// You took the other side of a friend's link.
    func take(_ link: SideLink, on match: SideMatch) {
        keep { $0.add(SidePick(event: match.event, market: match.market, side: link.side.other,
                               key: link.key, friend: link.name)) }
    }

    /// You're sending this one.
    func send(_ link: SideLink, on match: SideMatch) {
        keep { $0.add(SidePick(event: match.event, market: match.market, side: link.side, key: link.key, friend: nil)) }
    }

    /// A friend's "I'm in". Nil if it answers nothing you sent.
    func accept(_ reply: SideLink) -> SidePick? {
        var pick: SidePick?
        keep { pick = $0.accept(reply) }
        return pick
    }

    func remove(_ pick: SidePick) { keep { $0.remove(id: pick.id) } }

    func markSeen() { if !fresh.isEmpty { fresh = [] } }

    /// Asks how every pick that should have ended did.
    func resolvePending() async {
        guard !resolving else { return }
        let due = Set(journal.pending().map(\.marketId))
        guard !due.isEmpty else { return }
        resolving = true
        defer { resolving = false }
        for id in due {
            guard let market = try? await gamma.market(id: id) else { continue }
            keep { fresh.formUnion($0.resolve(with: market).map(\.id)) }
        }
    }

    private func keep(_ change: (inout SideJournal) -> Void) {
        var next = journal
        change(&next)
        guard next != journal else { return }
        journal = next
        if let data = try? JSONEncoder().encode(next) { defaults.set(data, forKey: Key.journal) }
    }

    #if DEBUG
    /// Screenshot runs: a real game, and a history with made-up friends.
    func prepare(_ route: String) async -> SideMatch? {
        name = "Alex"
        journal = SideJournal(picks: Self.demo)
        let events = (try? await gamma.events(limit: 60, sort: .volume24hr, tagSlug: "sports")) ?? []
        guard let game = events.first(where: { $0.gameSides.count == 2 && $0.teams?.count == 2 }),
              let market = game.gameSides.first?.market else { return nil }
        if let link = SideLink(eventId: game.id, marketId: market.id, side: .yes, name: "Sam", key: "demo234567") {
            if ["side-take", "side-taken"].contains(route) { incoming = link }
        }
        return SideMatch(event: game, market: market)
    }

    static var demo: [SidePick] {
        let rows: [(String, String, String, String, CallSide, String?, CallResult?, Double)] = [
            ("a", "Red Kites vs. Night Owls", "Night Owls", "Red Kites", .no, "Sam", .right, 1),
            ("b", "Will it snow in London on New Year’s Day?", "No", "Yes", .no, "Sam", .right, 2),
            ("c", "Lanterns vs. Foxes", "Lanterns", "Foxes", .yes, "Sam", .wrong, 4),
            ("d", "Foxes vs. Red Kites", "Red Kites", "Foxes", .no, "Sam", .right, 6),
            ("e", "Will the Fed cut rates in January?", "Yes", "No", .yes, "Sam", .wrong, 8),
            ("f", "Night Owls vs. Lanterns", "Night Owls", "Lanterns", .yes, "Priya", nil, 0.2),
            ("g", "Will the launch happen this month?", "No", "Yes", .no, nil, nil, 0.1),
        ]
        return rows.map { row in
            SidePick(key: "demo23456\(row.0)", eventId: "0", marketId: "0\(row.0)", title: row.1, side: row.4,
                     mine: row.2, theirs: row.3, friend: row.5, madeAt: Date().addingTimeInterval(-row.7 * 86_400),
                     endsAt: Date().addingTimeInterval(row.6 == nil ? 86_400 : -3600), result: row.6,
                     resolvedAt: row.6 == nil ? nil : Date())
        }
    }
    #endif
}
