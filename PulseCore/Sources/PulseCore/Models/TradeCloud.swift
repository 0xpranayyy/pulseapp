import Foundation

/// Recent trades as circles: time runs left to right, and a circle's area
/// is the money in it, so one big trade stands out from a hundred small.
public struct TradeCloud: Equatable, Sendable {
    public struct Dot: Equatable, Sendable {
        public let x: Double
        public let y: Double
        public let radius: Double
        /// Index into the trades given.
        public let trade: Int
    }

    public let dots: [Dot]
    /// The biggest trade, when its circle has room for its amount.
    public let labelled: Dot?
    public let oldest: Date
    public let newest: Date

    static let largest = 80.0, smallest = 2.5
    /// Below this the biggest trade isn't drawn as if it were a big one.
    static let fullScale = 1_000.0

    /// The same trades in the same space always land in the same places.
    public init?(trades: [MarketTrade], width: Double, height: Double) {
        guard trades.count >= 5, width > 120, height > 80,
              let first = trades.map(\.timestamp).min(), let last = trades.map(\.timestamp).max() else { return nil }
        oldest = Date(timeIntervalSince1970: TimeInterval(first))
        newest = Date(timeIntervalSince1970: TimeInterval(last))
        let span = Double(max(1, last - first))
        let peak = max(Self.fullScale, trades.map(\.notional).max() ?? 0)
        let largest = min(Self.largest, height * 0.42, width * 0.24)

        var place: [(x: Double, y: Double, r: Double, trade: Int)] = trades.enumerated().map { index, trade in
            let r = max(Self.smallest, (max(0, trade.notional) / peak).squareRoot() * largest)
            let time = Double(trade.timestamp - first) / span
            // Stable, but with no pattern the eye can find.
            let seed = trade.id.unicodeScalars.reduce(UInt64(1_469_598_103_934_665_603)) { ($0 ^ UInt64($1.value)) &* 1_099_511_628_211 }
            let drift = Double((seed >> 20) % 10_000) / 10_000
            return (time * width, r + drift * max(0, height - 2 * r), r, index)
        }
        // Biggest first: they hold their place and the small ones move aside.
        place.sort { ($0.r, $1.trade) > ($1.r, $0.trade) }
        func contain(_ i: Int) {
            place[i].x = min(max(place[i].x, place[i].r), width - place[i].r)
            place[i].y = min(max(place[i].y, place[i].r), height - place[i].r)
        }
        for i in place.indices { contain(i) }
        for _ in 0..<80 {
            var moved = false
            for i in place.indices {
                for j in place.indices where j > i {
                    var dx = place[j].x - place[i].x, dy = place[j].y - place[i].y
                    var distance = (dx * dx + dy * dy).squareRoot()
                    let apart = place[i].r + place[j].r + 1.5
                    guard distance < apart - 0.01 else { continue }
                    if distance < 0.001 {
                        let angle = Double(j) * 2.4
                        dx = cos(angle); dy = sin(angle); distance = 1
                    }
                    moved = true
                    // The heavier circle barely moves.
                    let push = apart - min(distance, apart)
                    let share = place[i].r * place[i].r / (place[i].r * place[i].r + place[j].r * place[j].r)
                    place[j].x += dx / distance * push * share
                    place[j].y += dy / distance * push * share
                    place[i].x -= dx / distance * push * (1 - share)
                    place[i].y -= dy / distance * push * (1 - share)
                    contain(i); contain(j)
                }
            }
            if !moved { break }
        }
        dots = place.map { Dot(x: $0.x, y: $0.y, radius: $0.r, trade: $0.trade) }
        labelled = dots.first.flatMap { $0.radius >= 40 ? $0 : nil }
    }

    /// How many of these trades were small change.
    public static func small(_ trades: [MarketTrade], under limit: Double = 20) -> Int {
        trades.count { $0.notional < limit }
    }
}
