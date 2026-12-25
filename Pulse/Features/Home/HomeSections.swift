import SwiftUI
import PulseCore

// The Home screen's building blocks. Every number on them comes from
// `HomeFeed` and the event itself; nothing here decides what is shown.

// MARK: - Jump bar

/// The sections on this page, as chips that scroll to each one.
struct SectionJumpBar: View {
    struct Item: Identifiable, Hashable {
        let id: String
        let title: String
        var count: Int? = nil
        var isLive = false
    }

    let items: [Item]
    let onSelect: (Item) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Layout.Space.s) {
                ForEach(items) { item in
                    Button { onSelect(item) } label: {
                        HStack(spacing: Layout.Space.s) {
                            if item.isLive { LiveDot() }
                            Text(item.title)
                                .font(Typography.subheadlineMedium)
                            if let count = item.count {
                                Text("\(count)")
                                    .font(Typography.captionMedium.monospacedDigit())
                                    .foregroundStyle(Brand.inkTertiary)
                            }
                        }
                        .foregroundStyle(Brand.ink)
                        .padding(.horizontal, Layout.Space.m)
                        .padding(.vertical, Layout.Space.s)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(Brand.card))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(item.count.map { "\(item.title), \($0)" } ?? item.title)
                    .accessibilityHint("Scrolls to this section")
                }
            }
        }
        .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
    }
}

// MARK: - Live

/// A small red dot that breathes, the universal sign for "happening now".
struct LiveDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(Brand.no)
            .frame(width: 7, height: 7)
            .opacity(dim ? 0.35 : 1)
            // Scoped to the dot: started with withAnimation in onAppear,
            // the repeat also animated the card's position in the scroll.
            .animation(dim ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : nil, value: dim)
            .onAppear {
                guard !reduceMotion else { return }
                dim = true
            }
            .accessibilityHidden(true)
    }
}

/// A game as a small card: the clock (or the start time) and the volume,
/// then each side with its logo, short name and score or chance.
struct LiveGameCard: View {
    let event: Event

    private var teams: [Team] { Array((event.teams ?? []).prefix(2)) }
    private var sides: [GameSide] { event.gameSides.filter { $0.kind != .draw } }

    var body: some View { zoomed.marketZoomSource("LiveGameCard/\(event.id)") }

    @ViewBuilder private var zoomed: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(spacing: Layout.Space.xs + 2) {
                if event.isLiveGame {
                    LiveDot()
                    Text(event.liveStatus ?? "Live")
                        .foregroundStyle(Brand.noInk)
                        .monospacedDigit()
                        .lineLimit(1)
                } else if let start = PolyDate.parse(event.startTime) ?? PolyDate.parse(event.startDate) {
                    Text(start.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                        .foregroundStyle(Brand.inkTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: Layout.Space.xs)
                if let volume = event.volume24h ?? event.volumeTotal {
                    Text(Format.compactCurrency(volume))
                        .foregroundStyle(Brand.inkTertiary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .font(Typography.caption)

            if teams.count == 2 {
                VStack(spacing: Layout.Space.s) {
                    ForEach(Array(teams.enumerated()), id: \.offset) { index, team in
                        teamLine(team, index: index)
                    }
                }
                Spacer(minLength: 0)
                if sides.count == 2 { SideTug(left: sides[0].probability, right: sides[1].probability) }
            } else {
                Text(event.displayTitle)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
            }
        }
        .padding(Layout.Space.l)
        .railCardFrame(width: 220, height: 156)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                .fill(Brand.card)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func teamLine(_ team: Team, index: Int) -> some View {
        let short = (team.abbreviation?.uppercased()).flatMap { $0.count <= 4 ? $0 : nil } ?? team.displayName
        return HStack(spacing: Layout.Space.s + 2) {
            RemoteImage(url: team.logoURL, size: CGSize(width: 24, height: 24), contentMode: .fit) {
                Circle().fill(Brand.canvas)
            }
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)

            Text(short)
                .font(Typography.bodyMedium)
                .foregroundStyle(Brand.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            if event.isLiveGame, let scores = event.scores, index < scores.count {
                Text(scores[index])
                    .font(Typography.headline.monospacedDigit())
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.numericText())
            }
        }
    }
}

/// A game as a line in a list, the quiet way: when it is, then each team
/// on its own line with its score and its chance. The favourite is in full
/// ink and the other side recedes, so the line reads at a glance without a
/// bar or a box.
struct LiveGameRow: View {
    let event: Event

    private struct Line: Hashable {
        let name: String
        let logo: URL?
        let score: String?
        let probability: Double?
    }

    private let lines: [Line]
    private let leader: Int?
    /// Two sides and no draw.
    private let isPair: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    init(event: Event) {
        self.event = event
        let teams = Array((event.teams ?? []).prefix(2))
        let sides = event.gameSides
        let scores = event.isLiveGame ? event.scores : nil
        isPair = sides.count == 2 && !sides.contains { $0.kind == .draw }
        if teams.count == 2 {
            lines = teams.enumerated().map { index, team in
                let side = sides.first { side in
                    if case .team(let k) = side.kind { return k == index }
                    return false
                }
                return Line(name: team.displayName, logo: team.logoURL,
                            score: scores.flatMap { index < $0.count ? $0[index] : nil },
                            probability: side?.probability)
            }
        } else {
            lines = []
        }
        let chances = lines.map { $0.probability ?? -1 }
        leader = chances.max().flatMap { best in best >= 0 ? chances.firstIndex(of: best) : nil }
    }

    var body: some View { zoomed.marketZoomSource("LiveGameRow/\(event.id)") }

    @ViewBuilder private var zoomed: some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            kicker
            if lines.isEmpty {
                Text(event.displayTitle)
                    .font(Typography.body)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: Layout.Space.xs + 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        teamLine(line, leads: index == leader,
                                 opposite: isPair && index == 1 ? lines[0].probability : nil)
                    }
                }
            }
        }
        .padding(.vertical, Layout.Space.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var kicker: some View {
        let sport = event.sportFamily.flatMap { $0 == .other ? nil : $0.title }
        return HStack(spacing: Layout.Space.xs + 2) {
            if event.isLiveGame {
                LiveDot()
                Text([event.liveStatus ?? "Live", sport].compactMap { $0 }.joined(separator: " · "))
                    .monospacedDigit()
            } else if let start = PolyDate.parse(event.startTime) ?? PolyDate.parse(event.startDate) {
                Text([start.formatted(.dateTime.weekday(.abbreviated).hour().minute()), sport]
                    .compactMap { $0 }.joined(separator: " · "))
            } else if let sport {
                Text(sport)
            }
        }
        .font(Typography.caption)
        .foregroundStyle(Brand.inkTertiary)
        .lineLimit(1)
    }

    private func teamLine(_ line: Line, leads: Bool, opposite: Double?) -> some View {
        HStack(spacing: Layout.Space.s + 2) {
            RemoteImage(url: line.logo, size: CGSize(width: 20, height: 20), contentMode: .fit) {
                Circle().fill(Brand.card)
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)

            Text(line.name)
                .font(Typography.body)
                .foregroundStyle(leads ? Brand.ink : Brand.inkSecondary)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let score = line.score {
                Text(score)
                    .font(Typography.bodyMedium.monospacedDigit())
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.numericText())
                    .frame(minWidth: 22, alignment: .trailing)
            }
            if let p = line.probability {
                OddsText(probability: p, opposite: opposite)
                    .font(Typography.bodyMedium.monospacedDigit())
                    .foregroundStyle(leads ? Brand.ink : Brand.inkTertiary)
                    .frame(minWidth: 44, alignment: .trailing)
            }
        }
    }
}

/// A market whose odds moved most today, as a line: its picture, the
/// outcome that moved, by how much, and where it stands now.
struct MoverRow: View {
    let mover: HomeFeed.Mover
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        EventRowLayout {
            MarketArt(url: mover.event.imageURL, category: mover.event.category,
                      fallbackText: mover.event.displayTitle, size: 44, cornerRadius: 12)
        } words: {
            Text(mover.label)
                .font(Typography.body)
                .foregroundStyle(Brand.ink)
                .lineLimit(typeSize.isAccessibilitySize ? 6 : 2)
                .multilineTextAlignment(.leading)
            if mover.event.isMultiOutcome {
                Text(mover.event.displayTitle)
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkTertiary)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    .multilineTextAlignment(.leading)
            }
        } trailing: {
            VStack(alignment: .trailing, spacing: Layout.Space.xxs) {
                PriceTick(probability: mover.probability, font: Typography.probabilitySmall)
                ChangeChip(change: mover.change)
            }
            .fixedSize()
        }
        .padding(.vertical, Layout.Space.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Two sides of a game pulling on one line: ink for the first, lilac for
/// the second, split where the market prices them, with each chance at its
/// own end. The mark's split, stretched into a bar.
struct SideTug: View {
    let left: Double
    let right: Double

    private var share: Double {
        let total = left + right
        return total > 0 ? min(max(left / total, 0.04), 0.96) : 0.5
    }

    var body: some View {
        VStack(spacing: Layout.Space.xs + 2) {
            GeometryReader { geo in
                let gap: CGFloat = 3
                let width = geo.size.width - gap
                HStack(spacing: gap) {
                    Capsule().fill(Brand.ink).frame(width: width * share)
                    Capsule().fill(Brand.markLilac)
                }
            }
            .frame(height: 6)
            HStack {
                OddsText(probability: left)
                    .foregroundStyle(Brand.ink)
                Spacer()
                OddsText(probability: right)
                    .foregroundStyle(Brand.inkSecondary)
            }
            .font(Typography.subheadlineMedium.monospacedDigit())
        }
        .animation(Motion.value, value: share)
    }
}

// MARK: - Most traded

/// A market as a small card drawn as the mark itself: the mark split at
/// its leading chance, that chance, then the question.
struct PopularCard: View {
    let event: Event

    private var lead: (label: String, probability: Double)? {
        guard let top = event.topOutcomes(1).first else { return nil }
        return (top.label, top.probability)
    }

    var body: some View { zoomed.marketZoomSource("PopularCard/\(event.id)") }

    @ViewBuilder private var zoomed: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(alignment: .center, spacing: Layout.Space.s + 2) {
                PulseMark(size: 30, split: CGFloat(min(max(lead?.probability ?? 0.5, 0.04), 0.96)))
                if let lead {
                    OddsText(probability: lead.probability)
                        .font(Typography.probabilityLarge)
                        .foregroundStyle(Brand.ink)
                    if lead.label != "Yes", !event.isLadder {
                        Text(lead.label)
                            .font(Typography.subheadline)
                            .foregroundStyle(Brand.inkTertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            Text(event.displayTitle)
                .font(Typography.bodyMedium)
                .foregroundStyle(Brand.ink)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Layout.Space.l)
        .railCardFrame(width: 220, height: 156)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                .fill(Brand.card)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Top story

/// The front page's lead: what the market is, and its top outcomes with
/// their odds and today's move. A plain Yes/No market ends on two keys to
/// buy either side, right there.
struct TopStoryCard: View {
    let event: Event
    var onOpen: () -> Void = {}
    var onBuy: ((Market, Bool) -> Void)? = nil

    private var outcomes: [OutcomeQuote] { event.topOutcomes(3) }
    private var isBinary: Bool { outcomes.count == 1 && outcomes.first?.label == "Yes" }

    var body: some View { zoomed.marketZoomSource("TopStoryCard/\(event.id)") }

    @ViewBuilder private var zoomed: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    HStack(spacing: Layout.Space.m) {
                        MarketArt(url: event.imageURL, category: event.category, fallbackText: event.displayTitle,
                                  size: 44, cornerRadius: 12)
                        VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                            Text(event.category.title)
                                .font(Typography.subheadlineMedium)
                                .foregroundStyle(Brand.inkSecondary)
                            if let volume = event.volume24h ?? event.volumeTotal {
                                Text("\(Format.compactCurrency(volume)) traded today")
                                    .font(Typography.footnote.monospacedDigit())
                                    .foregroundStyle(Brand.inkTertiary)
                            }
                        }
                        Spacer(minLength: 0)
                    }

                    Text(event.displayTitle)
                        .font(Typography.title2)
                        .foregroundStyle(Brand.ink)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if isBinary, let quote = outcomes.first {
                        chance(quote)
                    } else {
                        VStack(spacing: Layout.Space.m) {
                            ForEach(outcomes, id: \.market.id) { quote in
                                outcomeLine(quote)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.lead")

            if isBinary, let quote = outcomes.first {
                binaryKeys(quote)
            }
        }
        .padding(Layout.Space.xl - 4)
        .railCardFrame(width: nil, height: 300)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                .fill(Brand.card)
        )
        .accessibilityElement(children: .contain)
    }

    private func chance(_ quote: OutcomeQuote) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Layout.Space.s) {
            OddsText(probability: quote.probability)
                .font(Typography.probabilityLarge)
                .foregroundStyle(Brand.ink)
            Text("chance")
                .font(Typography.subheadline)
                .foregroundStyle(Brand.inkTertiary)
            Spacer(minLength: 0)
            if let change = quote.dayChange, abs(change) >= 0.01 {
                ChangeChip(change: change)
            }
        }
    }

    private func binaryKeys(_ quote: OutcomeQuote) -> some View {
        HStack(spacing: Layout.Space.m) {
            Button { buy(quote.market, true) } label: {
                HStack(spacing: Layout.Space.xs) {
                    Text("Yes").font(Typography.button)
                    OddsText(probability: quote.probability)
                }
            }
            .buttonStyle(OddsKeyStyle(probability: quote.probability, tone: .yes, height: 48))
            Button { buy(quote.market, false) } label: {
                HStack(spacing: Layout.Space.xs) {
                    Text("No").font(Typography.button)
                    OddsText(probability: 1 - quote.probability)
                }
            }
            .buttonStyle(OddsKeyStyle(probability: 1 - quote.probability, tone: .no, height: 48))
        }
    }

    private func buy(_ market: Market, _ yes: Bool) {
        if let onBuy { onBuy(market, yes) } else { onOpen() }
    }

    private func outcomeLine(_ quote: OutcomeQuote) -> some View {
        VStack(spacing: Layout.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.s) {
                Text(quote.label)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let change = quote.dayChange, abs(change) >= 0.01 {
                    ChangeChip(change: change)
                }
                OddsText(probability: quote.probability)
                    .font(Typography.probability)
                    .foregroundStyle(Brand.ink)
            }
            ProbabilityTrack(value: quote.probability, tint: Brand.ink)
        }
    }
}

/// A thin bar filled to a probability.
struct ProbabilityTrack: View {
    let value: Double
    var tint: Color = Brand.ink

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Brand.hairline.opacity(0.55))
                Capsule().fill(tint)
                    .frame(width: max(4, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: 4)
        .animation(Motion.value, value: value)
        .accessibilityHidden(true)
    }
}

// MARK: - Movers

/// A market that moved today: the move first, because the move is the news.
struct MoverCard: View {
    let mover: HomeFeed.Mover

    private var isMulti: Bool { mover.event.isMultiOutcome }

    var body: some View { zoomed.marketZoomSource("MoverCard/\(mover.event.id)") }

    @ViewBuilder private var zoomed: some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            HStack(alignment: .center) {
                MarketArt(url: mover.event.imageURL, category: mover.event.category,
                          fallbackText: mover.event.displayTitle, size: 30, cornerRadius: 9)
                Spacer(minLength: 0)
                ChangeChip(change: mover.change, filled: true)
            }
            .padding(.bottom, Layout.Space.xxs)

            Text(mover.label)
                .font(Typography.headline)
                .foregroundStyle(Brand.ink)
                .lineLimit(isMulti ? 1 : 3)
                .multilineTextAlignment(.leading)
            if isMulti {
                Text(mover.event.title(filling: mover.market.displayTitle))
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkTertiary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.xs) {
                Text(Format.probability(mover.probability))
                    .font(Typography.title2.monospacedDigit())
                    .foregroundStyle(Brand.ink)
                Text("chance")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkTertiary)
            }
        }
        .padding(Layout.Space.l)
        .railCardFrame(width: 190, height: 180)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.medium + 2, style: .continuous)
                .fill(Brand.card)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Card sizing

extension View {
    /// A card in a horizontal rail: a fixed size, so a rail reads as one
    /// even row, until the reader's text size outgrows it. At accessibility
    /// sizes the card takes the screen's width and grows to fit, rather than
    /// clipping or spilling its text over the next section.
    ///
    /// `width` nil leaves the width to the rail (the top stories set it).
    func railCardFrame(width: CGFloat?, height: CGFloat) -> some View {
        modifier(RailCardFrame(width: width, height: height))
    }
}

private struct RailCardFrame: ViewModifier {
    let width: CGFloat?
    let height: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        if typeSize.isAccessibilitySize {
            if width == nil {
                content.frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
            } else {
                content
                    .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
                    .containerRelativeFrame(.horizontal) { length, _ in length - Layout.gutter * 2 }
            }
        } else {
            content.frame(width: width, height: height, alignment: .topLeading)
        }
    }
}
