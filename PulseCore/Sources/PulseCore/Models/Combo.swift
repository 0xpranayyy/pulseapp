import Foundation

// Combos: several outcomes held as one position that pays only when every
// one of them comes true.
// https://docs.polymarket.com/trading/combos/overview

public extension Market {
    /// Can be a pick in a combo right now.
    var isComboReady: Bool {
        comboStatus == "enabled" && (positionIds?.count ?? 0) == 2
            && closed != true && active != false && acceptingOrders != false
    }
}

// MARK: - A pick

/// One outcome in a combo.
public struct ComboLeg: Identifiable, Hashable, Sendable {
    /// The outcome's position id, which is what a combo is made of.
    public let id: String
    /// "Texans beat Eagles", "Over 32.5", "No: Putin out by December 31".
    public let name: String
    /// The game or question it belongs to, when the name doesn't say.
    public let context: String?
    public let marketId: String
    public let outcomeIndex: Int
    /// The market's first outcome on the order book, for its live price.
    public let priceToken: String?
    /// Shared by every market of one game.
    public let gameKey: String
    public let decidesWinner: Bool
    public let start: Date?
    public let imageURL: URL?
    public var chance: Double

    public init(id: String, name: String, context: String? = nil, marketId: String, outcomeIndex: Int,
                priceToken: String? = nil, gameKey: String, decidesWinner: Bool = false,
                start: Date? = nil, imageURL: URL? = nil, chance: Double) {
        self.id = id
        self.name = name
        self.context = context
        self.marketId = marketId
        self.outcomeIndex = outcomeIndex
        self.priceToken = priceToken
        self.gameKey = gameKey
        self.decidesWinner = decidesWinner
        self.start = start
        self.imageURL = imageURL
        self.chance = chance
    }

    /// The pick that buys `outcomeIndex` of `market`, or nil when the market
    /// can't be in a combo or has no price.
    public init?(event: Event, market: Market, outcomeIndex: Int) {
        guard market.isComboReady, let ids = market.positionIds, ids.indices.contains(outcomeIndex),
              !ids[outcomeIndex].isEmpty, let yes = market.yesProbability else { return nil }
        let chance = outcomeIndex == 0 ? yes : 1 - yes
        guard chance > 0, chance < 1 else { return nil }
        let name = ComboLegName.make(
            question: market.question ?? market.displayTitle, outcomes: market.outcomeLabels,
            outcomeIndex: outcomeIndex, type: market.sportsMarketType, event: event.displayTitle
        )
        let game = event.gameId.map { "game-\($0.value)" } ?? "event-\(event.id)"
        self.init(
            id: ids[outcomeIndex], name: name.text, context: name.context,
            marketId: market.id, outcomeIndex: outcomeIndex, priceToken: market.yesTokenId,
            gameKey: game, decidesWinner: market.sportsMarketType == "moneyline",
            start: event.gameStart ?? market.resolvedEndDate,
            imageURL: event.imageURL, chance: chance
        )
    }

    public var isGame: Bool { decidesWinner || gameKey.hasPrefix("game-") }

    /// The same pick at the order book's current price.
    public func withLivePrices(_ prices: [String: Double]) -> ComboLeg {
        guard let priceToken, let yes = prices[priceToken], yes > 0, yes < 1 else { return self }
        var copy = self
        copy.chance = outcomeIndex == 0 ? yes : 1 - yes
        return copy
    }
}

/// How a pick reads as a plain statement, with the game it is from when the
/// statement doesn't say.
public enum ComboLegName {
    public static func make(question: String, outcomes: [String], outcomeIndex: Int, type: String?,
                            event: String?) -> (text: String, context: String?) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = outcomes[safe: outcomeIndex] ?? (outcomeIndex == 0 ? "Yes" : "No")
        let yesNo = ["yes", "no"].contains(label.lowercased())
        let yes = label.lowercased() == "yes"
        // "Bills vs. Rams - Player Props" is the game "Bills vs. Rams".
        let game = event.map(Self.game)
        let context = type == nil ? nil : game

        if type == "moneyline" {
            if !yesNo, outcomes.count == 2, !outcomes[1 - outcomeIndex].isEmpty {
                return ("\(label) beat \(outcomes[1 - outcomeIndex])", nil)
            }
            if !yesNo { return ("\(label) win", context) }
            // "Will Arsenal FC win on 2026-12-27?"
            if question.hasPrefix("Will "), let win = question.range(of: " win") {
                let team = question.dropFirst(5)[..<win.lowerBound]
                return (yes ? "\(team) win" : "\(team) don’t win", context)
            }
            if question.lowercased().contains("draw") { return (yes ? "It’s a draw" : "No draw", context) }
        }

        // What the question says beyond naming the game.
        var rest = question
        for prefix in [event, game].compactMap({ $0 }) where rest.hasPrefix(prefix) && rest.count > prefix.count {
            rest = rest.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: " :-–"))
        }
        if type == "child_moneyline", let dash = rest.range(of: " - ", options: .backwards) {
            rest = String(rest[dash.upperBound...])
        }

        // "George Kittle: Receptions O/U 5.5" with "Over", or with "Yes".
        if let line = rest.range(of: "O/U ") {
            let subject = rest[..<line.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " :"))
            let word = yesNo ? (yes ? "Over" : "Under") : label
            let number = rest[line.upperBound...]
            return (subject.isEmpty ? "\(word) \(number)" : "\(subject) \(word.lowercased()) \(number)", context)
        }
        // "Spread: Pistons (-18.5)" with "Hawks" is Hawks +18.5.
        if !yesNo, let type, type.contains("spread") || type.contains("handicap"),
           let open = rest.firstIndex(of: "("), let close = rest[open...].firstIndex(of: ")"),
           let points = Double(rest[rest.index(after: open)..<close]) {
            let signed = outcomeIndex == 0 ? points : -points
            let size = abs(signed) == abs(signed).rounded() ? String(Int(abs(signed))) : String(abs(signed))
            return ("\(label) \(signed < 0 ? "−" : "+")\(size)", context)
        }

        let asks = rest.hasSuffix("?")
        if asks { rest.removeLast() }
        // A statement ("Both Teams to Score") reads as itself when it's Yes.
        return (yes && !asks ? rest : "\(label): \(rest)", context)
    }

    private static func game(_ event: String) -> String {
        guard event.contains(" vs"), let dash = event.range(of: " - ", options: .backwards) else { return event }
        return String(event[..<dash.lowerBound])
    }
}

// MARK: - The combo being built

public struct ComboDraft: Hashable, Sendable {
    /// Polymarket takes up to 50. Past ten the chance rounds to nothing.
    public static let maximum = 10
    public static let minimum = 2

    public private(set) var legs: [ComboLeg]

    public init(legs: [ComboLeg] = []) { self.legs = legs }

    public var isReady: Bool { legs.count >= Self.minimum }
    public var isFull: Bool { legs.count >= Self.maximum }

    public enum Change: Hashable, Sendable { case added, removed, swapped, full }

    /// Adds a pick, takes it out if it was in, or swaps it for the pick it
    /// rules out: the other side of a market, or another winner of a game.
    @discardableResult
    public mutating func toggle(_ leg: ComboLeg) -> Change {
        if let index = legs.firstIndex(where: { $0.id == leg.id }) {
            legs.remove(at: index)
            return .removed
        }
        if let index = legs.firstIndex(where: { Self.excludes($0, leg) }) {
            legs[index] = leg
            legs = legs.enumerated().filter { $0.offset <= index || !Self.excludes($0.element, leg) }.map(\.element)
            return .swapped
        }
        guard !isFull else { return .full }
        legs.append(leg)
        return .added
    }

    public mutating func remove(_ id: String) { legs.removeAll { $0.id == id } }

    public mutating func reprice(_ prices: [String: Double]) { legs = legs.map { $0.withLivePrices(prices) } }

    public func contains(_ id: String) -> Bool { legs.contains { $0.id == id } }

    /// Two picks from one game move together, so multiplying their chances
    /// is further from the real price.
    public var sharesAGame: Bool { Set(legs.map(\.gameKey)).count < legs.count }

    private static func excludes(_ a: ComboLeg, _ b: ComboLeg) -> Bool {
        a.marketId == b.marketId || (a.gameKey == b.gameKey && a.decidesWinner && b.decidesWinner)
    }

    /// The chance left after each pick, treating them as independent. Only
    /// a guide: picks from one game move together, and the price that counts
    /// is the one a trader quotes.
    public var remaining: [Double] { ComboMath.remaining(legs.map(\.chance)) }
    public var chance: Double { remaining.last ?? 1 }

    /// About what `dollars` pays if every pick is right, before fees.
    public func roughPayout(_ dollars: Double) -> Double? {
        guard isReady, chance > 0 else { return nil }
        return dollars / chance
    }
}

public enum ComboMath {
    public static func remaining(_ chances: [Double]) -> [Double] {
        var left = 1.0
        return chances.map { left *= min(max($0, 0), 1); return left }
    }
}

// MARK: - A combo held

/// A combo in a wallet, from `GET /v2/positions/combos`.
public struct ComboPosition: Decodable, Identifiable, Hashable, Sendable {
    public enum Status: String, Sendable, Hashable, CaseIterable {
        case open = "OPEN", partial = "PARTIAL", redeemable = "REDEEMABLE"
        case won = "RESOLVED_WIN", lost = "RESOLVED_LOSS", settled = "RESOLVED_PARTIAL"
    }

    public struct Leg: Decodable, Identifiable, Hashable, Sendable {
        public let index: Int
        public let positionId: String
        public let outcomeIndex: Int
        public let outcomeLabel: String?
        public let status: Status?
        public let resolvedAt: String?
        public let currentPrice: Double?
        public let market: LegMarket?
        public var id: String { positionId }

        enum CodingKeys: String, CodingKey {
            case index = "leg_index", positionId = "leg_position_id", outcomeIndex = "leg_outcome_index"
            case outcomeLabel = "leg_outcome_label", status = "leg_status", resolvedAt = "leg_resolved_at"
            case currentPrice = "leg_current_price", market
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            index = try c.decodeIfPresent(Int.self, forKey: .index) ?? 0
            positionId = try c.decode(String.self, forKey: .positionId)
            outcomeIndex = try c.decodeIfPresent(Int.self, forKey: .outcomeIndex) ?? 0
            outcomeLabel = try c.decodeIfPresent(String.self, forKey: .outcomeLabel)
            // A status added later must not hide the whole portfolio.
            status = try c.decodeIfPresent(String.self, forKey: .status).flatMap(Status.init(rawValue:))
            resolvedAt = try c.decodeIfPresent(String.self, forKey: .resolvedAt)
            currentPrice = try c.decodeIfPresent(LenientDouble.self, forKey: .currentPrice)?.value
            market = try c.decodeIfPresent(LegMarket.self, forKey: .market)
        }

        public enum Outcome: Hashable, Sendable { case waiting, won, lost, partial }

        public var outcome: Outcome {
            switch status {
            case .won: .won
            case .lost: .lost
            case .settled: .partial
            case .redeemable: (currentPrice ?? 1) >= 1 ? .won : (currentPrice == 0 ? .lost : .partial)
            case .open, .partial, nil: .waiting
            }
        }

        /// What this pick still leaves: its price, or its result.
        public var chance: Double {
            switch outcome {
            case .won: 1
            case .lost: 0
            case .waiting, .partial: min(max(currentPrice ?? 0, 0), 1)
            }
        }

        public var name: String { title.text }
        public var context: String? { title.context }

        private var title: (text: String, context: String?) {
            var outcomes = market?.outcomes ?? []
            if outcomes.count != 2, let outcomeLabel {
                outcomes = outcomeIndex == 0 ? [outcomeLabel, ""] : ["", outcomeLabel]
            }
            return ComboLegName.make(question: market?.question ?? market?.title ?? "Pick \(index + 1)",
                                     outcomes: outcomes, outcomeIndex: outcomeIndex,
                                     type: market?.sportsMarketType, event: market?.event?.title)
        }
    }

    public struct LegMarket: Decodable, Hashable, Sendable {
        public let slug: String?
        public let title: String?
        public let question: String?
        public let sportsMarketType: String?
        public let outcomes: [String]?
        public let endDate: String?
        public let event: LegEvent?

        enum CodingKeys: String, CodingKey {
            case slug, title, question, outcomes, event
            case sportsMarketType = "sports_market_type", endDate = "end_date"
        }
    }

    public struct LegEvent: Decodable, Hashable, Sendable {
        public let slug: String?
        public let title: String?
        public let image: String?
        enum CodingKeys: String, CodingKey { case slug = "event_slug", title = "event_title", image = "event_image" }
    }

    public let conditionId: String
    public let positionId: String
    public let outcomeIndex: Int
    public let wallet: String
    public let shares: Double
    /// Everything paid, fees included.
    public let paid: Double
    public let payout: Double
    public let status: Status?
    public let redeemable: Bool
    public let boughtAt: String?
    public let resolvedAt: String?
    public let legs: [Leg]

    public var id: String { positionId }

    enum CodingKeys: String, CodingKey {
        case conditionId = "combo_condition_id", positionId = "combo_position_id", outcomeIndex = "outcome_index"
        case wallet = "proxy_wallet", shares = "current_size", paid = "gross_entry_cost_usdc"
        case entryCost = "entry_cost_usdc", payout = "realized_payout_usdc", status, redeemable
        case boughtAt = "first_entry_at", resolvedAt = "resolved_at", legs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        conditionId = try c.decode(String.self, forKey: .conditionId)
        positionId = try c.decode(String.self, forKey: .positionId)
        outcomeIndex = try c.decodeIfPresent(Int.self, forKey: .outcomeIndex) ?? 0
        wallet = try c.decodeIfPresent(String.self, forKey: .wallet) ?? ""
        shares = try c.decodeIfPresent(LenientDouble.self, forKey: .shares)?.value ?? 0
        paid = try c.decodeIfPresent(LenientDouble.self, forKey: .paid)?.value
            ?? c.decodeIfPresent(LenientDouble.self, forKey: .entryCost)?.value ?? 0
        payout = try c.decodeIfPresent(LenientDouble.self, forKey: .payout)?.value ?? 0
        status = try c.decodeIfPresent(String.self, forKey: .status).flatMap(Status.init(rawValue:))
        redeemable = try c.decodeIfPresent(Bool.self, forKey: .redeemable) ?? false
        boughtAt = try c.decodeIfPresent(String.self, forKey: .boughtAt)
        resolvedAt = try c.decodeIfPresent(String.self, forKey: .resolvedAt)
        legs = (try c.decodeIfPresent([Leg].self, forKey: .legs) ?? []).sorted { $0.index < $1.index }
    }

    /// A combo bought as "Yes, all of these". Pulse only sells that side;
    /// a "No" held from elsewhere is shown but its picks read the other way.
    public var isYes: Bool { outcomeIndex == 0 }

    public var remaining: [Double] { ComboMath.remaining(legs.map(\.chance)) }

    /// The chance it pays, from the picks' own prices.
    public var chance: Double {
        let all = remaining.last ?? 0
        return isYes ? all : 1 - all
    }

    /// About what it's worth. The real figure is what a trader offers.
    public var roughValue: Double { shares * chance }
    /// What it pays if every pick is right.
    public var fullPayout: Double { shares }
    public var hasLost: Bool { status == .lost || (isYes && legs.contains { $0.outcome == .lost }) }
    public var canSell: Bool { (status == .open || status == .partial) && isYes && !hasLost && shares > 0 }
    public var picksRight: Int { legs.filter { $0.outcome == .won }.count }
}
