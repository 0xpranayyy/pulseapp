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

// MARK: - What an id says

/// What Polymarket packs into an outcome's position id: the kind of market
/// in the first byte, the side in the last (0 Yes, 1 No), and in between
/// the market, whose leading bytes name its group when only one of several
/// markets can win.
///
/// Two picks can't both be in a combo when they are from one market, or are
/// both Yes in one such group. Anything else goes together, however related.
public struct ComboPositionID: Hashable, Sendable {
    public let market: Data
    /// The group this Yes competes in, nil for a No or a lone market.
    public let winnerGroup: Data?

    public init?(_ decimal: String) {
        guard let bytes = EIP712.encodeUInt256(decimalString: decimal).map({ Data($0) }), bytes.count == 32,
              bytes[0] == 1 || bytes[0] == 2, bytes[31] < 2 else { return nil }
        market = bytes.prefix(31)
        winnerGroup = bytes[0] == 2 && bytes[31] == 0 ? bytes.prefix(29) : nil
    }

    public func rulesOut(_ other: ComboPositionID) -> Bool {
        market == other.market || (winnerGroup != nil && winnerGroup == other.winnerGroup)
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
    /// This outcome on the order book.
    public let token: String?
    /// What a share of it costs to buy, a little above `chance`. Multipliers
    /// come from this: it is what a trader has to pay too.
    public var price: Double

    public init(id: String, name: String, context: String? = nil, marketId: String, outcomeIndex: Int,
                priceToken: String? = nil, token: String? = nil, gameKey: String, decidesWinner: Bool = false,
                start: Date? = nil, imageURL: URL? = nil, chance: Double, price: Double? = nil) {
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
        self.token = token
        self.price = price ?? chance
    }

    /// The pick that buys `outcomeIndex` of `market`, or nil when the market
    /// can't be in a combo or has no price.
    public init?(event: Event, market: Market, outcomeIndex: Int) {
        guard market.isComboReady, let ids = market.positionIds, ids.indices.contains(outcomeIndex),
              !ids[outcomeIndex].isEmpty, let yes = market.yesProbability else { return nil }
        let chance = outcomeIndex == 0 ? yes : 1 - yes
        guard chance > 0, chance < 1 else { return nil }
        let asked = outcomeIndex == 0 ? market.bestAsk?.value : market.bestBid?.value.map { 1 - $0 }
        let name = ComboLegName.make(
            question: market.question ?? market.displayTitle, outcomes: market.outcomeLabels,
            outcomeIndex: outcomeIndex, type: market.sportsMarketType, event: event.displayTitle
        )
        let game = event.gameId.map { "game-\($0.value)" } ?? "event-\(event.id)"
        self.init(
            id: ids[outcomeIndex], name: name.text, context: name.context,
            marketId: market.id, outcomeIndex: outcomeIndex, priceToken: market.yesTokenId,
            token: outcomeIndex == 0 ? market.yesTokenId : market.noTokenId, gameKey: game, decidesWinner: market.sportsMarketType == "moneyline",
            start: event.gameStart ?? market.resolvedEndDate,
            imageURL: event.imageURL, chance: chance,
            // An empty side of the book reads 0, or 1 from the other side.
            price: asked.flatMap { $0 > 0 && $0 < 1 && $0 >= chance - 0.005 ? Self.buyPrice(ask: $0, chance: chance) : nil }
        )
    }

    public var isGame: Bool { decidesWinner || gameKey.hasPrefix("game-") }

    /// The same pick at the order book's current price.
    public func withLivePrices(_ prices: [String: Double]) -> ComboLeg {
        guard let priceToken, let yes = prices[priceToken], yes > 0, yes < 1 else { return self }
        var copy = self
        copy.chance = outcomeIndex == 0 ? yes : 1 - yes
        // The buying price moves with it until the book is read again.
        copy.price = min(max(price + copy.chance - chance, 0.001), 0.999)
        return copy
    }

    /// The same pick at what the order book asks for it now.
    public func withBuyPrices(_ asks: [String: Double]) -> ComboLeg {
        guard let token, let ask = asks[token], ask > 0, ask < 1 else { return self }
        var copy = self
        copy.price = Self.buyPrice(ask: ask, chance: chance)
        return copy
    }

    /// What buying costs, for an estimate. A quiet market may have nobody
    /// selling but one order at 98¢; that isn't a price, and a trader quoting
    /// the combo won't use it. There the pick's own chance is the better guess.
    static func buyPrice(ask: Double, chance: Double) -> Double {
        ask - chance > 0.05 ? chance : ask
    }

    /// "2.47x" on its own.
    public var multiplier: Double { price > 0 ? 1 / price : 0 }

    /// These two can't both happen, so Polymarket won't take them together.
    public func rulesOut(_ other: ComboLeg) -> Bool {
        if marketId == other.marketId { return true }
        guard let a = ComboPositionID(id), let b = ComboPositionID(other.id) else { return false }
        return a.rulesOut(b)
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
            // "George Kittle over 5.5 receptions".
            if let colon = subject.range(of: ": ") {
                return ("\(subject[..<colon.lowerBound]) \(word.lowercased()) \(number) \(subject[colon.upperBound...].lowercased())", context)
            }
            return (subject.isEmpty ? "\(word) \(number)" : "\(subject) \(word.lowercased()) \(number)", context)
        }
        // "Spread: Pistons (-18.5)" with "Hawks" is Hawks +18.5.
        if !yesNo, let type, type.contains("spread") || type.contains("handicap"),
           // The first bracket with a number in it: "Al Jazira (UAE) (-2.5)".
           let points = rest.firstMatch(of: /\(([+-]?[\d.]+)\)/).flatMap({ Double($0.1) }) {
            let signed = outcomeIndex == 0 ? points : -points
            let size = abs(signed) == abs(signed).rounded() ? String(abs(signed).whole) : String(abs(signed))
            // "2H Spread: Eagles (-1.5)" is about the second half only.
            let part = rest.firstMatch(of: /^(\d(?:H|Q|P))\b/).map { "\($0.1) " } ?? ""
            let unit = type.hasPrefix("map") ? " maps" : ""
            return ("\(part)\(label) \(signed < 0 ? "−" : "+")\(size)\(unit)", context)
        }

        // "2H Moneyline" and "Map 1 Winner" are won by someone.
        if !yesNo, type != nil, let part = rest.firstMatch(of: /^(.+?) (?:Moneyline|Winner)$/)?.1 {
            return ("\(label) win \(part.first?.isNumber == true ? String(part) : part.lowercased())", context)
        }
        rest = plain(rest, type: type)
        let asks = rest.hasSuffix("?")
        if asks { rest.removeLast() }
        // A statement ("Both Teams to Score") reads as itself when it's Yes.
        return (yes && (!asks || type != nil) ? rest : "\(label): \(rest)", context)
    }

    /// "Tank Dell: Anytime Touchdown" is "Tank Dell anytime touchdown", and
    /// "Exact Margin: Texans by 1-6" is just "Texans by 1-6".
    static func plain(_ title: String, type: String?) -> String {
        guard let type, let colon = title.range(of: ": ") else { return title }
        if type == "exact_margin" || type.hasSuffix("exact_score") { return String(title[colon.upperBound...]) }
        guard type.hasSuffix("touchdowns") else { return title }
        return "\(title[..<colon.lowerBound]) \(title[colon.upperBound...].lowercased())"
    }

    private static func game(_ event: String) -> String {
        guard event.contains(" vs"), let dash = event.range(of: " - ", options: .backwards) else { return event }
        return String(event[..<dash.lowerBound])
    }
}

// MARK: - The combo being built

public struct ComboDraft: Hashable, Sendable {
    /// Polymarket's own builder stops here (its exchange takes 50).
    public static let maximum = 32
    public static let minimum = 2

    public private(set) var legs: [ComboLeg]

    public init(legs: [ComboLeg] = []) { self.legs = legs }

    public var isReady: Bool { legs.count >= Self.minimum }
    public var isFull: Bool { legs.count >= Self.maximum }

    public enum Change: Hashable, Sendable {
        case added, removed, full
        /// Nothing changed: these picks can't happen together with it.
        case conflict([ComboLeg])
    }

    /// Adds a pick, or takes it out if it was in. A pick that can't happen
    /// together with others is held back for the person to decide.
    @discardableResult
    public mutating func toggle(_ leg: ComboLeg) -> Change {
        if let index = legs.firstIndex(where: { $0.id == leg.id }) {
            legs.remove(at: index)
            return .removed
        }
        let clashing = conflicts(with: leg)
        guard clashing.isEmpty else { return .conflict(clashing) }
        guard !isFull else { return .full }
        legs.append(leg)
        return .added
    }

    /// The picks that can't happen together with `leg`.
    public func conflicts(with leg: ComboLeg) -> [ComboLeg] {
        legs.filter { $0.id != leg.id && $0.rulesOut(leg) }
    }

    /// Puts `leg` in the place of everything it rules out, and of `old`.
    public mutating func replace(_ old: String? = nil, with leg: ComboLeg) {
        let gone = Set(conflicts(with: leg).map(\.id) + [old, leg.id].compactMap(\.self))
        let place = legs.firstIndex { gone.contains($0.id) } ?? legs.count
        legs.removeAll { gone.contains($0.id) }
        legs.insert(leg, at: min(place, legs.count))
    }

    public mutating func remove(_ id: String) { legs.removeAll { $0.id == id } }

    public mutating func reprice(_ prices: [String: Double]) { legs = legs.map { $0.withLivePrices(prices) } }
    public mutating func reprice(buying asks: [String: Double]) { legs = legs.map { $0.withBuyPrices(asks) } }

    public func contains(_ id: String) -> Bool { legs.contains { $0.id == id } }

    /// Two picks from one game move together, so multiplying their chances
    /// is further from the real price.
    public var sharesAGame: Bool { Set(legs.map(\.gameKey)).count < legs.count }

    /// The chance left after each pick, treating them as independent. Only
    /// a guide: picks from one game move together, and the price that counts
    /// is the one a trader quotes.
    public var remaining: [Double] { ComboMath.remaining(legs.map(\.chance)) }
    public var chance: Double { remaining.last ?? 1 }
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
