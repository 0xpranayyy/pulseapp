#if PERPS
import SwiftUI
import Charts
import PulseCore

/// A price drawn across the chart: where a position opened, its stop, or
/// where it would be closed by force.
struct PerpLevel: Identifiable, Equatable {
    enum Kind { case entry, stop, take, forcedClose }
    let kind: Kind
    let price: Double
    var id: String { "\(kind)" }

    var title: String {
        switch kind {
        case .entry: "Opened"
        case .stop: "Stop"
        case .take: "Take profit"
        case .forcedClose: "Forced close"
        }
    }

    var colour: Color {
        switch kind {
        case .entry: Brand.ink
        case .stop: Brand.inkSecondary
        case .take: Brand.yesInk
        case .forcedClose: Brand.noInk
        }
    }
}

struct PerpChart: View {
    let candles: [PerpCandle]
    let market: PerpMarket
    let range: PerpRange
    var levels: [PerpLevel] = []
    @Binding var scrubbed: PerpCandle?

    @State private var selected: Date?
    @Environment(\.colorScheme) private var scheme
    @Environment(AppEnvironment.self) private var environment

    /// The saved bars, ending on the live price.
    private var points: [(time: Date, price: Double)] {
        candles.map { ($0.time, $0.close) } + [(max(Date(), candles.last?.time ?? .distantPast), market.price)]
    }

    /// The scale follows the price. A level far away is left off rather than
    /// flattening the line into nothing; the page says where it is in words.
    private var domain: ClosedRange<Double> {
        let prices = points.map(\.price).filter(\.isFinite)
        guard var low = prices.min(), var high = prices.max() else { return 0...1 }
        let span = max(high - low, high * 0.002)
        for level in levels where level.price > low - span * 1.6 && level.price < high + span * 1.6 {
            low = min(low, level.price)
            high = max(high, level.price)
        }
        let pad = max(high - low, high * 0.002) * 0.1
        return max(0, low - pad)...(high + pad)
    }

    var body: some View {
        let points = self.points, domain = self.domain
        let anchor = selected.flatMap { date in
            candles.min { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }
        }
        Chart {
            if let first = points.first {
                RuleMark(y: .value("Start", first.price))
                    .foregroundStyle(Brand.hairline)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.01, 4]))
            }
            ForEach(points, id: \.time) { point in
                AreaMark(x: .value("Time", point.time), yStart: .value("Floor", domain.lowerBound),
                         yEnd: .value("Price", point.price))
                    .foregroundStyle(LinearGradient(colors: [Brand.lilacLine.opacity(scheme == .dark ? 0.24 : 0.14), Brand.lilacLine.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", point.time), y: .value("Price", point.price))
                    .foregroundStyle(Brand.lilacLine)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            ForEach(levels.filter { domain.contains($0.price) }) { level in
                RuleMark(y: .value(level.title, level.price))
                    .foregroundStyle(level.colour.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: level.kind == .entry ? [] : [4, 3]))
                    .annotation(position: .overlay, alignment: .leading) {
                        Text(level.title)
                            .font(Typography.caption)
                            .foregroundStyle(level.colour)
                            .padding(.trailing, Layout.Space.xs)
                            // Over the start of its line, not beside a stub of it.
                            .background { Brand.canvas.padding(.leading, -8) }
                    }
            }
            if let anchor {
                RuleMark(x: .value("Time", anchor.time))
                    .foregroundStyle(Brand.inkTertiary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                PointMark(x: .value("Time", anchor.time), y: .value("Price", anchor.close))
                    .foregroundStyle(Brand.lilacLine).symbolSize(70)
            } else if let last = points.last {
                PointMark(x: .value("Time", last.time), y: .value("Price", last.price))
                    .symbol {
                        ZStack {
                            Circle().fill(Brand.lilacLine.opacity(0.2)).frame(width: 18, height: 18)
                            Circle().fill(Brand.lilacLine).frame(width: 8, height: 8)
                        }
                    }
            }
        }
        .chartYScale(domain: domain, range: .plotDimension(padding: 8))
        .chartXScale(range: .plotDimension(startPadding: 0, endPadding: 10))
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 4])).foregroundStyle(Brand.hairline.opacity(0.7))
                AxisValueLabel {
                    if let price = value.as(Double.self) {
                        Text(market.text(for: price)).font(Typography.caption).foregroundStyle(Brand.inkTertiary)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(date, format: dateFormat).font(Typography.caption).foregroundStyle(Brand.inkTertiary)
                    }
                }
            }
        }
        // The axes need room for the line; larger text only crowds them.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .chartXSelection(value: $selected)
        .onChange(of: anchor) { _, new in
            scrubbed = new
            if new != nil { Haptics.selection(enabled: environment.settings.hapticsEnabled) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Price chart, \(range.title)")
        .accessibilityValue(spoken(points.map(\.price)))
    }

    private var dateFormat: Date.FormatStyle {
        switch range {
        case .hour, .day: .dateTime.hour().minute()
        case .week: .dateTime.weekday(.abbreviated)
        case .month: .dateTime.month(.abbreviated).day()
        case .all: .dateTime.month(.abbreviated).year(.twoDigits)
        }
    }

    private func spoken(_ prices: [Double]) -> String {
        guard let first = prices.first, let last = prices.last, let low = prices.min(), let high = prices.max() else { return "" }
        return "\(market.text(for: last)), \(last >= first ? "up" : "down") from \(market.text(for: first)), between \(market.text(for: low)) and \(market.text(for: high))."
    }
}

struct PerpRangePicker: View {
    @Binding var selection: PerpRange
    @Namespace private var thumb
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PerpRange.allCases) { range in
                let isOn = range == selection
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82)) { selection = range }
                } label: {
                    Text(range.title)
                        .font(isOn ? Typography.captionMedium : Typography.caption)
                        .foregroundStyle(isOn ? Brand.onLilacLine : Brand.inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if isOn { Capsule().fill(Brand.lilacLine).matchedGeometryEffect(id: "thumb", in: thumb) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(Brand.card, in: .capsule)
    }
}
#endif
