import SwiftUI
import PulseCore

/// The paper's own colours: warm-free paper by day, ink by night.
enum PaperInk {
    static let sheet = Color.adaptive(light: "F4F4F6", dark: "0B0B0D")
    static let rule = Brand.ink
    static let hairline = Brand.hairline
    /// Violet on paper, lilac on ink: links and notes, never a direction.
    static let note = Color.adaptive(light: "5B3FD6", dark: "A797FF")
}

struct PaperRule: View {
    var heavy = false
    var body: some View {
        Rectangle()
            .fill(heavy ? PaperInk.rule : PaperInk.hairline)
            .frame(height: heavy ? 2 : 1)
            .accessibilityHidden(true)
    }
}

/// "The Pulse   Markets   2" across the top of every inside page.
struct PaperFolio: View {
    let title: String
    let number: Int

    var body: some View {
        VStack(spacing: Layout.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("The Pulse")
                    .font(Typography.title3)
                    .accessibilityHidden(true)
                Spacer(minLength: Layout.Space.s)
                Text(title)
                    .font(Typography.subheadline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Layout.Space.s)
                Text("\(number)")
                    .font(Typography.tabular)
                    .accessibilityLabel("Page \(number)")
            }
            .foregroundStyle(Brand.ink)
            .lineLimit(1)
            PaperRule(heavy: true)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// A table heading with its columns: "Going up   Then   Now".
struct PaperTableHead: View {
    let title: String
    var trailing: String?

    var body: some View {
        VStack(spacing: Layout.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(Typography.title3)
                    .foregroundStyle(Brand.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Layout.Space.s)
                if let trailing {
                    Text(trailing)
                        .font(Typography.footnote)
                        .foregroundStyle(Brand.inkSecondary)
                }
            }
            Rectangle().fill(PaperInk.rule).frame(height: 1).accessibilityHidden(true)
        }
    }
}

/// The lead story's odds, drawn as one solid shape with the fall marked.
struct PaperChart: View {
    let points: [PricePoint]
    let fall: (from: PricePoint, to: PricePoint)?

    private let plotHeight: CGFloat = 150

    var body: some View {
        VStack(spacing: Layout.Space.xs) {
            GeometryReader { geometry in
                let size = geometry.size
                ZStack(alignment: .topLeading) {
                    OddsArea(points: points, closed: true)
                        .fill(Brand.markLilac)
                    OddsArea(points: points, closed: false)
                        .stroke(Brand.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    if let fall {
                        let x = OddsArea.x(fall.from.t, in: points) * size.width
                        Text(Format.probability(fall.from.p))
                            .font(Typography.probability)
                            .foregroundStyle(Brand.ink)
                            .fixedSize()
                            .position(x: min(max(x - 14, 26), size.width - 26),
                                      y: (1 - fall.from.p) * size.height - 16)
                    }
                }
            }
            .frame(height: plotHeight)
            .padding(.top, 28)

            if let fall {
                GeometryReader { geometry in
                    let from = OddsArea.x(fall.from.t, in: points) * geometry.size.width
                    let to = OddsArea.x(fall.to.t, in: points) * geometry.size.width
                    // The two times never touch, however fast the fall was.
                    let second = min(max(to, from + 58), geometry.size.width - 24)
                    let first = min(from, second - 58)
                    time(fall.from).position(x: max(first, 24), y: 9)
                    time(fall.to).position(x: second, y: 9)
                }
                .frame(height: 18)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
    }

    private func time(_ point: PricePoint) -> some View {
        Text(point.date, format: .dateTime.hour().minute())
            .font(Typography.caption)
            .foregroundStyle(Brand.inkSecondary)
            .fixedSize()
    }
}

struct OddsArea: Shape {
    let points: [PricePoint]
    let closed: Bool

    static func x(_ t: Int, in points: [PricePoint]) -> CGFloat {
        guard let first = points.first?.t, let last = points.last?.t, last > first else { return 0 }
        return CGFloat(t - first) / CGFloat(last - first)
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count > 1 else { return path }
        for (index, point) in points.enumerated() {
            let place = CGPoint(x: rect.minX + Self.x(point.t, in: points) * rect.width,
                                y: rect.maxY - CGFloat(min(max(point.p, 0.01), 1)) * rect.height)
            if index == 0 { path.move(to: place) } else { path.addLine(to: place) }
        }
        if closed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

/// The front page in miniature, on Home.
struct PaperCard: View {
    let paper: DailyPaper
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: Layout.Space.m) {
                HStack(alignment: .firstTextBaseline) {
                    Text("The Pulse")
                        .font(Typography.title3)
                    Spacer(minLength: Layout.Space.s)
                    Text(PaperWords.shortDay(paper))
                        .font(Typography.footnote)
                        .foregroundStyle(Brand.inkSecondary)
                }
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                PaperRule(heavy: true)
                Text(paper.lead?.headline ?? "Today’s paper")
                    .font(Typography.title2)
                    .tracking(Typography.displayTracking)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(PaperWords.inside(paper))
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
                    .lineLimit(2)
            }
            .foregroundStyle(Brand.ink)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Layout.Space.l)
            .background(RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous).fill(Brand.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens today’s paper")
        .accessibilityIdentifier("home.paper")
    }
}

/// Holds the card's place on the first open of the day, while it prints.
struct PaperCardSkeleton: View {
    var body: some View {
        SkeletonBlock(height: 168, cornerRadius: Layout.Radius.card)
            .accessibilityLabel("Printing today’s paper")
    }
}

enum PaperWords {
    static func title(_ page: DailyPaper.Page) -> String {
        switch page {
        case .front: "Front page"
        case .markets: "Markets"
        case .new: "New"
        case .sport: "Sport"
        case .corrections: "Corrections"
        case .tomorrow: "Tomorrow"
        }
    }

    static func longDay(_ paper: DailyPaper) -> String {
        (CallDay.date(paper.day) ?? paper.printedAt)
            .formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }

    static func shortDay(_ paper: DailyPaper) -> String {
        (CallDay.date(paper.day) ?? paper.printedAt).formatted(.dateTime.weekday(.wide).day().month())
    }

    static func inside(_ paper: DailyPaper) -> String {
        let names = paper.pages.filter { $0 != .front }.map { title($0) }
        return names.isEmpty ? "One page today" : "Inside: " + names.map { $0.lowercased() }.joined(separator: ", ")
    }
}
