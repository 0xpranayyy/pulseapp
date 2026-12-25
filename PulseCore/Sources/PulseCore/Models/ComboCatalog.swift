import Foundation

// What an event offers a combo, arranged for picking. A big game has three
// hundred markets, but most are one question asked at many lines ("Luka
// Dončić points over 24.5, 25.5, 26.5"). Those become one row whose line
// can be moved.

/// One market's sides, each a pick.
public struct ComboOffer: Identifiable, Hashable, Sendable {
    public struct Side: Identifiable, Hashable, Sendable {
        /// "Texans", "Over", "Lakers −7.5".
        public let label: String
        public let logo: URL?
        /// Nil when this side can't be picked right now.
        public var leg: ComboLeg?
        public let chance: Double
        public var id: String { leg?.id ?? label }

        public init(label: String, logo: URL? = nil, leg: ComboLeg?, chance: Double) {
            self.label = label
            self.logo = logo
            self.leg = leg
            self.chance = chance
        }

        public var shownChance: Double { leg?.chance ?? chance }
    }

    public let id: String
    public internal(set) var line: Double?
    public var sides: [Side]

    public init(id: String, line: Double? = nil, sides: [Side]) {
        self.id = id
        self.line = line
        self.sides = sides
    }

    public var legs: [ComboLeg] { sides.compactMap(\.leg) }
    /// How far from an even call it is. The main line is the smallest.
    var tilt: Double { abs((sides.first?.shownChance ?? 0) - 0.5) }

    func mapLegs(_ change: (ComboLeg) -> ComboLeg) -> ComboOffer {
        var copy = self
        copy.sides = sides.map { side in var s = side; s.leg = side.leg.map(change); return s }
        return copy
    }
}

/// One question, at one line or at several.
public struct ComboLadder: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    /// Low line to high.
    public var offers: [ComboOffer]
    /// The most even one, where a person starts.
    public let main: Int

    public init(id: String, title: String, offers: [ComboOffer]) {
        self.id = id
        self.title = title
        self.offers = offers
        main = offers.indices.min { offers[$0].tilt < offers[$1].tilt } ?? 0
    }
}

public struct ComboSection: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public var ladders: [ComboLadder]
}

/// An event in the list: who wins, the main lines, and how much more there is.
public struct ComboGame: Identifiable, Hashable, Sendable {
    public let event: Event
    public var winner: ComboOffer?
    public var spread: ComboOffer?
    public var total: ComboOffer?
    /// For a question that isn't a game: its likeliest answers.
    public var answers: [ComboLadder]
    public let count: Int
    public var id: String { event.id }

    /// Something here could still go either way. A question that is all but
    /// answered adds nothing to a combo, so it goes after the open ones.
    public var isOpen: Bool {
        ([winner].compactMap(\.self) + answers.flatMap(\.offers)).contains { $0.tilt < 0.45 }
    }

    public var legs: [ComboLeg] {
        [winner, spread, total].compactMap(\.self).flatMap(\.legs) + answers.flatMap { $0.offers.flatMap(\.legs) }
    }

    public func repriced(chances: [String: Double], asks: [String: Double]) -> ComboGame {
        let change: (ComboLeg) -> ComboLeg = { $0.withLivePrices(chances).withBuyPrices(asks) }
        var copy = self
        copy.winner = winner?.mapLegs(change)
        copy.spread = spread?.mapLegs(change)
        copy.total = total?.mapLegs(change)
        copy.answers = answers.map { $0.mapLegs(change) }
        return copy
    }
}

extension ComboLadder {
    func mapLegs(_ change: (ComboLeg) -> ComboLeg) -> ComboLadder {
        var copy = self
        copy.offers = offers.map { $0.mapLegs(change) }
        return copy
    }

    public func repriced(chances: [String: Double], asks: [String: Double]) -> ComboLadder {
        mapLegs { $0.withLivePrices(chances).withBuyPrices(asks) }
    }
}

public enum ComboCatalog {
    /// How an event looks in the list, or nil when it has nothing to pick.
    public static func game(_ event: Event) -> ComboGame? {
        let ready = (event.markets ?? []).filter(\.isComboReady)
        guard !ready.isEmpty else { return nil }
        let winner = winner(event)
        func main(_ type: String) -> ComboOffer? {
            let ladder = ladders(ready.filter { $0.sportsMarketType == type }, in: event).first
            return ladder.map { $0.offers[$0.main] }
        }
        let answers = MarketBoard.isSports(event) ? [] : ladders(ready, in: event)
            .sorted { ($0.offers.first?.sides.first?.shownChance ?? 0) > ($1.offers.first?.sides.first?.shownChance ?? 0) }
        return ComboGame(event: event, winner: winner, spread: main("spreads"), total: main("totals"),
                         answers: Array(answers.prefix(3)), count: ready.count)
    }

    /// Who wins, two sides or three, in the order the game lists them.
    public static func winner(_ event: Event) -> ComboOffer? {
        let sides = event.gameSides.map { side in
            ComboOffer.Side(label: name(side), logo: side.team?.logo.flatMap(URL.init(string:)),
                            leg: ComboLeg(event: event, market: side.market, outcomeIndex: side.buysFirstOutcome ? 0 : 1),
                            chance: side.probability)
        }
        guard sides.contains(where: { $0.leg != nil }) else { return nil }
        return ComboOffer(id: "winner-\(event.id)", sides: sides)
    }

    /// "76ers", as the market says it, over the feed's "Philadelphia 76ers".
    private static func name(_ side: GameSide) -> String {
        let labels = side.market.outcomeLabels, label = labels[side.buysFirstOutcome ? 0 : 1]
        return ["yes", "no"].contains(label.lowercased()) ? side.label : label
    }

    /// Everything the event offers, in a sportsbook's order.
    public static func sections(_ event: Event) -> [ComboSection] {
        let ready = event.keepingMarkets(\.isComboReady)
        let groups = MarketBoard.groups(for: ready)
        guard !groups.isEmpty else {
            let only = ladders(ready.markets ?? [], in: event)
            return only.isEmpty ? [] : [ComboSection(id: "all", title: "Market", ladders: only)]
        }
        let winner = winner(event)
        // The winner, the spread and the total lead together, each once and
        // with all its lines. The three-way result is one row, not three.
        var lead = winner.map { [ComboLadder(id: $0.id, title: "Winner", offers: [$0])] } ?? []
        lead += ladders((ready.markets ?? []).filter { ["spreads", "totals"].contains($0.sportsMarketType) }, in: event)
            .sorted { $0.title < $1.title }
        let rest = groups.compactMap { group -> ComboSection? in
            let markets = group.markets.filter {
                !["spreads", "totals"].contains($0.sportsMarketType) && (winner == nil || $0.sportsMarketType != "moneyline")
            }
            let rows = ladders(markets, in: event)
            return rows.isEmpty ? nil : ComboSection(id: group.id == "game" ? "result" : group.id, title: group.title, ladders: rows)
        }
        return (lead.isEmpty ? [] : [ComboSection(id: "game", title: "Game", ladders: lead)]) + rest
    }

    /// One market as a row of its own, for a page that already lists its lines.
    public static func row(_ market: Market, in event: Event) -> ComboLadder? {
        guard let offer = offer(market, in: event) else { return nil }
        var title = MarketBoard.rowTitle(market, in: event)
        if let line = offer.line, let folded = ladders([market], in: event).first?.title {
            title = isSpread(market) ? folded : "\(folded) \(line.formatted(.number.grouping(.never)))"
        }
        return ComboLadder(id: market.id, title: title, offers: [offer])
    }

    /// One market's two sides.
    public static func offer(_ market: Market, in event: Event) -> ComboOffer? {
        let legs = [0, 1].map { ComboLeg(event: event, market: market, outcomeIndex: $0) }
        guard legs.contains(where: { $0 != nil }), let yes = market.yesProbability else { return nil }
        let labels = market.outcomeLabels
        let spread = isSpread(market)
        let counts = market.line?.value != nil && !spread
        let sides = [0, 1].map { i in
            var label = labels[i]
            if counts { label = label == "Yes" ? "Over" : label == "No" ? "Under" : label }
            if spread, let line = market.line?.value { label += " " + signed(i == 0 ? line : -line) }
            return ComboOffer.Side(label: label, leg: legs[i], chance: i == 0 ? yes : 1 - yes)
        }
        return ComboOffer(id: market.id, line: market.line?.value, sides: sides)
    }

    /// Markets that ask one thing at different lines, folded together. The
    /// order they came in is kept.
    static func ladders(_ markets: [Market], in event: Event) -> [ComboLadder] {
        var order: [String] = [], found: [String: (title: String, offers: [Double: (ComboOffer, Double)])] = [:]
        // A spread is given from whichever side is favoured; both sides'
        // lines go on one ladder, read from the first team.
        var firstTeam: [String: String] = [:]
        for (index, market) in markets.enumerated() {
            guard var offer = offer(market, in: event) else { continue }
            var title = MarketBoard.rowTitle(market, in: event)
            var key = "\(market.sportsMarketType ?? "")|", place = Double(index)
            if var line = market.line?.value {
                if isSpread(market) {
                    let teams = market.outcomeLabels
                    key += teams.sorted().joined(separator: "|") + (period(title) ?? "")
                    title = [period(title), "Spread"].compactMap(\.self).joined(separator: " ")
                    let first = firstTeam[key] ?? teams[0]
                    firstTeam[key] = first
                    if teams[0] != first {
                        offer.sides.reverse()
                        line = -line
                        offer.line = line
                    }
                } else {
                    title = subject(title, type: market.sportsMarketType)
                    key += title
                }
                place = line
            } else {
                title = ComboLegName.plain(title, type: market.sportsMarketType)
                    .replacing("Moneyline", with: "winner").replacing("Winner", with: "winner")
                key += market.id
            }
            if found[key] == nil {
                order.append(key)
                found[key] = (title, [:])
            }
            // The same line twice: the busier market.
            let volume = market.volume24hr?.value ?? 0
            if let old = found[key]?.offers[place], old.1 >= volume { continue }
            found[key]?.offers[place] = (offer, volume)
        }
        return order.compactMap { key in
            guard let entry = found[key] else { return nil }
            return ComboLadder(id: key, title: entry.title,
                               offers: entry.offers.sorted { $0.key < $1.key }.map(\.value.0))
        }
    }

    private static func isSpread(_ market: Market) -> Bool {
        let type = market.sportsMarketType ?? ""
        return type.contains("spread") || type.contains("handicap")
    }

    /// "1H" from "1H Lakers -4.5".
    private static func period(_ title: String) -> String? {
        title.firstMatch(of: /^(\d(?:H|Q|P))\b/).map { String($0.1) }
    }

    /// "Luka Dončić: Points O/U 33.5" is "Luka Dončić points"; a bare
    /// "O/U 226.5" is "Total".
    private static func subject(_ title: String, type: String?) -> String {
        var rest = title.replacing(/O\/U\s*[\d.]+/, with: "").replacing(/\s{2,}/, with: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " :-–"))
        if let colon = rest.range(of: ": ") {
            rest = "\(rest[..<colon.lowerBound]) \(rest[colon.upperBound...].lowercased())"
        }
        if rest.isEmpty { return "Total" }
        // Points and yards name themselves; "1H", "Games" and a team don't.
        if type?.hasSuffix("totals") == true, !rest.lowercased().contains("total") { return "\(rest) total" }
        return rest
    }

    static func signed(_ line: Double) -> String {
        let size = abs(line) == abs(line).rounded() ? String(abs(line).whole) : String(abs(line))
        return (line < 0 ? "−" : "+") + size
    }
}
