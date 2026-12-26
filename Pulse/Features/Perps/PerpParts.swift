#if PERPS
import SwiftUI
import Charts
import PulseCore

// MARK: - Mark

/// A market's ticker on a tile in its own colour. Pulse draws these itself.
struct PerpTile: View {
    let base: String
    let category: PerpCategory
    var size: CGFloat = 40

    var body: some View {
        let tone = PerpTone.tone(base, category)
        Group {
            if let symbol = PerpTone.symbols[base] ?? (category == .compute ? "cpu.fill" : nil) {
                Image(systemName: symbol).font(.system(size: size * 0.42, weight: .semibold))
            } else {
                Text(base.prefix(4))
                    .font(.system(size: size * (base.count > 3 ? 0.26 : 0.31), weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .padding(.horizontal, 3)
            }
        }
        .foregroundStyle(tone.isLight ? Color.black.opacity(0.85) : .white)
        .frame(width: size, height: size)
        .background(tone.colour, in: .rect(cornerRadius: size * 0.3))
        .accessibilityHidden(true)
    }
}

private enum PerpTone {
    static let symbols = ["WTIOIL": "drop.fill", "BRENTOIL": "drop.fill", "GOLD": "circle.hexagongrid.fill",
                          "SILVER": "circle.hexagongrid.fill", "SP500": "chart.bar.fill", "NAS100": "chart.bar.fill"]

    private static let known: [String: UInt32] = [
        "BTC": 0xF7931A, "ETH": 0x5B74DB, "SOL": 0x7A3FF2, "HYPE": 0x9BE8D8, "PUMP": 0x6FD79A, "ZEC": 0xF4B728,
        "XRP": 0x2A2E36, "DOGE": 0xC9A93B, "BNB": 0xF0B90B, "AVAX": 0xD93B3C, "LINK": 0x2B55C4, "XMR": 0xF26822,
        "UNI": 0xE5398C, "AAVE": 0x8B74C9, "KPEPE": 0x4C9540, "NEAR": 0x24272D, "WLD": 0x24272D,
        "NVDA": 0x76B900, "TSLA": 0xCC2B34, "AAPL": 0x55585F, "MSFT": 0x2A78C8, "GOOGL": 0x3F7DE8,
        "AMZN": 0xF29A2E, "META": 0x2167DE, "AMD": 0x23705A, "INTC": 0x1E63B5, "COIN": 0x2458E6,
        "HOOD": 0xB6E03A, "SPCX": 0x1D2530, "PLTR": 0x2A2E36, "SAMSUNG": 0x2A3FA8, "ANT": 0xD07A56,
        "OPENAI": 0x1F7A64, "STRIPE": 0x635BFF, "DATABRICKS": 0xE24A33, "PERPLEXITY": 0x247F8A,
        "DEEPSEEK": 0x4664F0, "RAMP": 0xDDEB57, "REVOLUT": 0x1F2430,
        "GOLD": 0xD9A938, "SILVER": 0x9AA3AF, "WTIOIL": 0x30343C, "BRENTOIL": 0x4A5B70,
        "SP500": 0xB4383F, "NAS100": 0x1D6FA8
    ]

    static func tone(_ base: String, _ category: PerpCategory) -> (colour: Color, isLight: Bool) {
        let fallback: UInt32 = switch category {
        case .crypto: 0x4B4F7A
        case .stocks: 0x3E5C76
        case .preIPO: 0x6A4FB3
        case .indexes: 0x8A4B5E
        case .commodities: 0x7A6440
        case .compute: 0x4F7F1F
        }
        let hex = known[base] ?? fallback
        let red = Double(hex >> 16 & 255) / 255, green = Double(hex >> 8 & 255) / 255, blue = Double(hex & 255) / 255
        return (Color(red: red, green: green, blue: blue), 0.299 * red + 0.587 * green + 0.114 * blue > 0.6)
    }
}

// MARK: - Figures

/// "+2.1%" in the colour of its direction, with an arrow so the direction
/// never rests on colour alone.
struct PerpChange: View {
    let change: Double?
    var font: Font = Typography.tabularMedium

    var body: some View {
        let text = PerpFormat.change(change), isFlat = text == "0.0%" || change == nil
        HStack(spacing: 3) {
            if !isFlat {
                Image(systemName: (change ?? 0) > 0 ? "arrow.up.right" : "arrow.down.right")
                    .imageScale(.small)
            }
            Text(text).contentTransition(.numericText(value: change ?? 0))
        }
        .font(font)
        .lineLimit(1)
        .foregroundStyle(isFlat ? Brand.inkSecondary : (change ?? 0) > 0 ? Brand.yesInk : Brand.noInk)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isFlat ? "Unchanged today" : "\((change ?? 0) > 0 ? "Up" : "Down") \(text.dropFirst()) today")
    }
}

/// The last day as a bare line.
struct PerpSpark: View {
    let values: [Double]
    let change: Double?
    var isFilled = false

    var body: some View {
        let colour = (change ?? 0) >= 0 ? Brand.yesInk : Brand.noInk
        Canvas { context, size in
            guard values.count > 1, let low = values.min(), let high = values.max() else { return }
            let inset: CGFloat = 2, span = max(high - low, high * 0.0005)
            let points = values.enumerated().map { index, value in
                CGPoint(x: size.width * CGFloat(index) / CGFloat(values.count - 1),
                        y: inset + (size.height - inset * 2) * CGFloat(1 - (value - low) / span))
            }
            var line = Path()
            line.addLines(points)
            if isFilled {
                var area = line
                area.addLine(to: CGPoint(x: size.width, y: size.height))
                area.addLine(to: CGPoint(x: 0, y: size.height))
                area.closeSubpath()
                context.fill(area, with: .linearGradient(Gradient(colors: [colour.opacity(0.18), colour.opacity(0)]),
                                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            context.stroke(line, with: .color(colour), style: StrokeStyle(lineWidth: isFilled ? 2 : 1.6, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// The state of the live line, in words when it's down.
struct PerpLiveDot: View {
    let isLive: Bool

    var body: some View {
        HStack(spacing: Layout.Space.xs) {
            Circle().fill(isLive ? Brand.yesInk : Brand.inkTertiary).frame(width: 7, height: 7)
            Text(isLive ? "Live" : "Reconnecting")
                .font(Typography.subheadline)
                .foregroundStyle(Brand.inkSecondary)
        }
        .animation(Motion.quick, value: isLive)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isLive ? "Live prices" : "Reconnecting to live prices")
    }
}

// MARK: - Rows

struct PerpRow: View {
    let live: PerpLive
    /// Shows when it was added rather than the day's line.
    var showsAge = false

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let market = live.market
        HStack(spacing: Layout.Space.m) {
            PerpTile(base: market.instrument.base, category: market.category)
            VStack(alignment: .leading, spacing: 2) {
                Text(market.name).font(Typography.bodyMedium).foregroundStyle(Brand.ink)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                Text(detail(market)).font(Typography.footnote).foregroundStyle(Brand.inkSecondary).lineLimit(1)
            }
            Spacer(minLength: Layout.Space.xs)
            if !typeSize.isAccessibilitySize, !market.dayLine.isEmpty {
                PerpSpark(values: market.dayLine, change: market.change).frame(width: 52, height: 26)
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(market.priceText)
                    .font(Typography.bodyMedium.monospacedDigit())
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.numericText(value: market.price))
                PerpChange(change: market.change)
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            // One width for every row, so the lines beside them stay in a column.
            .frame(minWidth: 84, alignment: .trailing)
        }
        .padding(.vertical, Layout.Space.m)
        .contentShape(Rectangle())
        .animation(Motion.value, value: market.price)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func detail(_ market: PerpMarket) -> String {
        switch market.availability() {
        case .opens(let date): return "Opens \(date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))"
        case .paused: return "Paused"
        case .closeOnly: return "Closing only"
        case .thin: return "Few traders now"
        case .open: break
        }
        if showsAge, let listed = market.instrument.listed { return "Added \(Format.relative(listed).lowercased())" }
        return "Up to \(market.instrument.maxLeverage)×"
    }
}

/// A market as a card for the sideways rows.
struct PerpCard: View {
    let live: PerpLive
    var note: String?

    static let width: CGFloat = 156
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 158

    var body: some View {
        let market = live.market
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Layout.Space.s) {
                PerpTile(base: market.instrument.base, category: market.category, size: 28)
                Text(market.name).font(Typography.subheadlineMedium).foregroundStyle(Brand.ink).lineLimit(1)
            }
            PerpSpark(values: market.dayLine, change: market.change)
                .frame(maxHeight: .infinity)
                .padding(.vertical, Layout.Space.m)
            Text(market.priceText)
                .font(Typography.probability)
                .foregroundStyle(Brand.ink)
                .contentTransition(.numericText(value: market.price))
            HStack(spacing: Layout.Space.xs) {
                PerpChange(change: market.change)
                Spacer(minLength: 0)
                if let note { Text(note).font(Typography.caption).foregroundStyle(Brand.inkTertiary) }
            }
            .padding(.top, 2)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(Layout.Space.m)
        .frame(width: Self.width, height: height)
        .background(Brand.card, in: .rect(cornerRadius: Layout.Radius.medium))
        .contentShape(.rect(cornerRadius: Layout.Radius.medium))
        .animation(Motion.value, value: market.price)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
#endif
