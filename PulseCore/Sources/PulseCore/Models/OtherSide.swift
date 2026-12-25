import Foundation

// Take the other side: you say one thing about a market, a friend says the
// other, and the market settles it.
//
// Nothing here holds money or needs a server. A link carries the market,
// the side and a first name; each phone keeps its own score. The score
// counts who was right, never what anyone traded, and a friend can take the
// other side without trading at all.

// MARK: - Names

/// The first name on a link. Links come from anyone, so a name is letters,
/// digits and the marks names use, short, and never something that reads as
/// a web address.
public enum FriendName {
    public static let limit = 20

    public static func clean(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars.prefix(80) {
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .nonspacingMark, .spacingMark, .decimalNumber:
                scalars.append(scalar)
            default:
                if "'’-".unicodeScalars.contains(scalar) {
                    scalars.append(scalar)
                } else if scalar.properties.isWhitespace {
                    scalars.append(" ")
                }
            }
        }
        let words = String(scalars).split(separator: " ").joined(separator: " ")
        // A letter carries at most a few marks; a pile of them is a prank.
        guard words.unicodeScalars.count <= max(words.count * 3, 3) else { return nil }
        let name = String(words.prefix(limit)).trimmingCharacters(in: .whitespaces)
        return name.contains { $0.isLetter } ? name : nil
    }
}

// MARK: - The link

/// What a shared link says. Prices, names of outcomes and the question are
/// always read from Polymarket, never from the link, so a link can't put
/// words or numbers on the screen beyond a first name.
public struct SideLink: Equatable, Hashable, Sendable {
    public static let site = "https://www.pulseswipe.online/side"
    private static let hosts: Set<String> = ["www.pulseswipe.online", "pulseswipe.online"]

    public let eventId: String
    public let marketId: String
    /// The side of whoever sent it: `.yes` is the market's first outcome.
    public let side: CallSide
    public let name: String
    /// Ties a reply to the pick it answers.
    public let key: String
    /// "I'm in", sent back by the friend who took the other side.
    public let isReply: Bool

    public init?(eventId: String, marketId: String, side: CallSide, name: String, key: String = SideLink.newKey(), isReply: Bool = false) {
        guard Self.isNumber(eventId), Self.isNumber(marketId), Self.isKey(key),
              let name = FriendName.clean(name) else { return nil }
        self.eventId = eventId
        self.marketId = marketId
        self.side = side
        self.name = name
        self.key = key
        self.isReply = isReply
    }

    /// Reads `https://www.pulseswipe.online/side#…` and `pulse://side?…`.
    public init?(url: URL) {
        guard url.absoluteString.count <= 500,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        switch parts.scheme?.lowercased() {
        case "pulse":
            guard parts.host?.lowercased() == "side" else { return nil }
        case "https":
            guard let host = parts.host?.lowercased(), Self.hosts.contains(host),
                  parts.path == "/side" || parts.path == "/side/" else { return nil }
        default:
            return nil
        }
        var values: [String: String] = [:]
        var said = URLComponents()
        said.percentEncodedQuery = parts.percentEncodedFragment ?? parts.percentEncodedQuery
        for item in said.queryItems ?? [] {
            // The same value twice is a link someone has played with.
            guard values.updateValue(item.value ?? "", forKey: item.name) == nil else { return nil }
        }
        let side: CallSide
        switch values["s"] {
        case "0": side = .yes
        case "1": side = .no
        default: return nil
        }
        self.init(eventId: values["e"] ?? "", marketId: values["m"] ?? "", side: side,
                  name: values["n"] ?? "", key: values["k"] ?? "", isReply: values["r"] == "1")
    }

    /// The link to send. It opens a page that hands over to the app. What it
    /// says follows a `#`, which browsers keep to themselves: the friend's
    /// name never reaches the website's server.
    public var url: URL {
        var parts = URLComponents(string: Self.site)!
        var said = URLComponents()
        said.queryItems = [
            URLQueryItem(name: "e", value: eventId), URLQueryItem(name: "m", value: marketId),
            URLQueryItem(name: "s", value: side == .yes ? "0" : "1"), URLQueryItem(name: "n", value: name),
            URLQueryItem(name: "k", value: key)
        ] + (isReply ? [URLQueryItem(name: "r", value: "1")] : [])
        parts.percentEncodedFragment = said.percentEncodedQuery
        return parts.url!
    }

    /// The answer to this link, from the friend who took the other side.
    public func reply(from name: String) -> SideLink? {
        guard !isReply else { return nil }
        return SideLink(eventId: eventId, marketId: marketId, side: side.other, name: name, key: key, isReply: true)
    }

    public static func newKey() -> String {
        let letters = Array("abcdefghijkmnpqrstuvwxyz23456789")
        return String((0..<10).map { _ in letters.randomElement()! })
    }

    private static func isNumber(_ text: String) -> Bool {
        (1...12).contains(text.count) && text.allSatisfy { ("0"..."9").contains($0) }
    }

    private static func isKey(_ text: String) -> Bool {
        (8...16).contains(text.count) && text.allSatisfy { ("0"..."9").contains($0) || ("a"..."z").contains($0) }
    }
}

public extension CallSide {
    var other: CallSide { self == .yes ? .no : .yes }
    /// Its place in a market's outcomes.
    var index: Int { self == .yes ? 0 : 1 }
}

// MARK: - A pick between two people

public struct SidePick: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let key: String
    public let eventId: String
    public let marketId: String
    /// "76ers vs. Lakers", or the question.
    public let title: String
    /// Your side, and its name and theirs, as the market writes them.
    public let side: CallSide
    public let mine: String
    public let theirs: String
    /// Nil until someone answers a pick you sent.
    public internal(set) var friend: String?
    public let madeAt: Date
    public let endsAt: Date?
    public internal(set) var result: CallResult?
    public internal(set) var resolvedAt: Date?

    /// Both of you are in.
    public var isOn: Bool { friend != nil }

    /// The outcome that came in, once it has.
    public var winner: String? {
        switch result {
        case .right: mine
        case .wrong: theirs
        case .void, nil: nil
        }
    }

    public init(key: String, eventId: String, marketId: String, title: String, side: CallSide,
                mine: String, theirs: String, friend: String?, madeAt: Date = Date(), endsAt: Date?,
                result: CallResult? = nil, resolvedAt: Date? = nil) {
        id = Self.id(key: key, friend: friend)
        self.key = key; self.eventId = eventId; self.marketId = marketId; self.title = title
        self.side = side; self.mine = mine; self.theirs = theirs; self.friend = friend
        self.madeAt = madeAt; self.endsAt = endsAt; self.result = result; self.resolvedAt = resolvedAt
    }

    /// Your side of a market. `friend` is whoever sent the link, or nil for
    /// a pick you are about to send.
    public init(event: Event, market: Market, side: CallSide, key: String, friend: String?, at date: Date = Date()) {
        let labels = market.outcomeLabels
        let isGame = event.isGame && labels.first?.lowercased() != "yes"
        self.init(key: key, eventId: event.id, marketId: market.id,
                  title: isGame ? event.displayTitle : (market.question ?? event.displayTitle),
                  side: side, mine: labels[side.index], theirs: labels[side.other.index], friend: friend,
                  madeAt: date, endsAt: market.resolvedEndDate ?? event.resolvedEndDate)
    }

    fileprivate func with(friend: String) -> SidePick {
        SidePick(key: key, eventId: eventId, marketId: marketId, title: title, side: side, mine: mine,
                 theirs: theirs, friend: friend, madeAt: madeAt, endsAt: endsAt, result: result, resolvedAt: resolvedAt)
    }

    fileprivate static func id(key: String, friend: String?) -> String {
        friend.map { "\(key)/\(SideJournal.person($0))" } ?? key
    }
}

/// You and one friend.
public struct FriendScore: Identifiable, Hashable, Sendable {
    public let name: String
    public let you: Int
    public let them: Int
    public let open: Int
    public var id: String { SideJournal.person(name) }
}

// MARK: - The journal

/// Every pick with a friend, newest first. Kept on the phone.
public struct SideJournal: Codable, Equatable, Sendable {
    public private(set) var picks: [SidePick]
    static let limit = 200

    public init(picks: [SidePick] = []) {
        self.picks = Array(picks.sorted { $0.madeAt > $1.madeAt }.prefix(Self.limit))
    }

    /// The same friend, however they capitalise it today.
    static func person(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    public func contains(key: String) -> Bool { picks.contains { $0.key == key } }

    /// Adds a pick you sent or took. The same one twice changes nothing.
    @discardableResult
    public mutating func add(_ pick: SidePick) -> Bool {
        guard !picks.contains(where: { $0.id == pick.id }) else { return false }
        self = SideJournal(picks: picks + [pick])
        return true
    }

    /// Whether this link is one you sent yourself.
    public func isMine(_ link: SideLink) -> Bool {
        !link.isReply && picks.contains { $0.key == link.key && $0.side == link.side }
    }

    /// Whether you already took the other side of this link.
    public func hasTaken(_ link: SideLink) -> Bool {
        !link.isReply && picks.contains { $0.key == link.key && $0.side == link.side.other }
    }

    /// A friend's "I'm in". It has to answer a pick you sent, on the same
    /// market, from the other side. A link shared with a group can bring
    /// several friends: each gets their own.
    @discardableResult
    public mutating func accept(_ reply: SideLink) -> SidePick? {
        guard reply.isReply,
              let sent = picks.first(where: { $0.key == reply.key }),
              sent.marketId == reply.marketId, sent.side == reply.side.other else { return nil }
        let pick = sent.with(friend: reply.name)
        if let known = picks.first(where: { $0.id == pick.id }) { return known }
        picks.removeAll { $0.id == sent.key }
        add(pick)
        return pick
    }

    public mutating func remove(id: String) { picks.removeAll { $0.id == id } }

    /// Picks waiting on a market that should have ended.
    public func pending(now: Date = Date()) -> [SidePick] {
        picks.filter { $0.isOn && $0.result == nil && ($0.endsAt.map { $0 <= now } ?? true) }
    }

    /// Marks every pick on a market once it has closed with a clear result.
    /// Returns the ones that just settled.
    @discardableResult
    public mutating func resolve(with market: Market, at date: Date = Date()) -> [SidePick] {
        var changed: [SidePick] = []
        for i in picks.indices where picks[i].marketId == market.id && picks[i].result == nil {
            guard let result = CallJournal.result(for: picks[i].side, market: market) else { continue }
            picks[i].result = result
            picks[i].resolvedAt = date
            if picks[i].isOn { changed.append(picks[i]) }
        }
        return changed
    }

    public func score(with friend: String) -> FriendScore {
        let shared = picks.filter { $0.friend.map(Self.person) == Self.person(friend) }
        return FriendScore(name: shared.first?.friend ?? friend,
                           you: shared.filter { $0.result == .right }.count,
                           them: shared.filter { $0.result == .wrong }.count,
                           open: shared.filter { $0.result == nil }.count)
    }

    /// Friends, whoever you last picked with first.
    public var friends: [FriendScore] {
        var seen = Set<String>()
        return picks.compactMap(\.friend).filter { seen.insert(Self.person($0)).inserted }.map(score(with:))
    }

    /// Sent, and nobody has answered yet.
    public var waiting: [SidePick] { picks.filter { !$0.isOn && $0.result == nil } }
}

// MARK: - Words

/// What the screens say, in one place so it is always the same.
public enum SideWords {
    private static func isPlain(_ label: String) -> Bool { ["yes", "no"].contains(label.lowercased()) }

    /// "Sam says 76ers." or "Sam says yes."
    public static func says(_ name: String, _ label: String) -> String {
        "\(name) says \(isPlain(label) ? label.lowercased() : label)."
    }

    /// "Take Lakers" or "Say no". No article: some names want one, some don't.
    public static func take(_ label: String) -> String {
        isPlain(label) ? "Say \(label.lowercased())" : "Take \(label)"
    }

    /// "It’s Lakers." then "You called it.", or who did.
    public static func outcome(_ pick: SidePick) -> (headline: String, line: String) {
        guard let winner = pick.winner else { return ("No winner.", "It settled level, so nobody scores.") }
        let came = isPlain(winner) ? "It’s a \(winner.lowercased())." : "It’s \(winner)."
        return (came, pick.result == .right ? "You called it." : "\(pick.friend ?? "Your friend") called it.")
    }

    /// The message the link goes out with.
    public static func invite(mine: String, title: String) -> String {
        "\(lead(title)) I say \(isPlain(mine) ? mine.lowercased() : mine). Take the other side?"
    }

    public static func reply(mine: String, title: String) -> String {
        "I’m in. \(lead(title)) I say \(isPlain(mine) ? mine.lowercased() : mine)."
    }

    /// Sent to the friend, so "you" is them. Nil until there's a result.
    public static func result(_ pick: SidePick, score: FriendScore) -> String? {
        guard pick.result != nil else { return nil }
        guard let winner = pick.winner else { return "\(lead(pick.title)) no winner. Nobody scores." }
        let who = pick.result == .right ? "I called it." : "You called it."
        let high = max(score.you, score.them), low = min(score.you, score.them)
        let tally = score.you == score.them ? "\(high)–\(low)." : "\(high)–\(low) to \(score.you > score.them ? "me" : "you")."
        return "\(lead(pick.title)) \(isPlain(winner) ? "it’s a \(winner.lowercased())" : "it’s \(winner)"). \(who) \(tally)"
    }

    /// A question leads into what follows by itself; a match needs a colon.
    private static func lead(_ title: String) -> String {
        title.last.map { "?!.".contains($0) } == true ? title : title + ":"
    }
}
