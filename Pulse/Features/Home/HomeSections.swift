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

/// A game in progress: who is playing, the score, the clock, and who the
/// market says wins.
struct LiveGameCard: View {
    let event: Event

    private var teams: [Team] { Array((event.teams ?? []).prefix(2)) }
    private var scores: [String]? { event.scores }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(spacing: Layout.Space.s) {
                LiveDot()
                Text("Live")
                    .font(Typography.captionMedium)
                    .foregroundStyle(Brand.noInk)
                if let clock = event.gameClock {
                    Text(clock)
                        .font(Typography.caption.monospacedDigit())
                        .foregroundStyle(Brand.inkTertiary)
                }
                Spacer(minLength: 0)
            }

            if teams.count == 2 {
                VStack(spacing: Layout.Space.m) {
                    ForEach(Array(teams.enumerated()), id: \.offset) { index, team in
                        teamLine(team, score: scores?[index], leading: isLeading(index))
                    }
                }
            } else {
                Text(event.displayTitle)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(2)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
            }

            DottedRule()

            if let favourite = event.favourite {
                HStack(spacing: Layout.Space.s) {
                    Text("\(shortName(favourite.label)) to win")
                        .lineLimit(1)
                        .foregroundStyle(Brand.inkSecondary)
                    Spacer(minLength: 4)
                    Text(Format.probability(favourite.probability))
                        .font(Typography.subheadlineMedium.monospacedDigit())
                        .foregroundStyle(Brand.ink)
                        .contentTransition(.numericText(value: favourite.probability))
                }
                .font(Typography.footnote)
            }
        }
        .padding(Layout.Space.l)
        .railCardFrame(width: 272, height: 172)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.medium + 2, style: .continuous)
                .fill(Brand.card)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The scoreboard's name for a team the market calls by its full
    /// name: "SS Lazio" reads as "Lazio", as it does above.
    private func shortName(_ label: String) -> String {
        teams.first { $0.name == label || $0.alias == label }?.displayName ?? label
    }

    private func isLeading(_ index: Int) -> Bool {
        guard let scores, let a = Int(scores[0]), let b = Int(scores[1]), a != b else { return true }
        return index == 0 ? a > b : b > a
    }

    private func teamLine(_ team: Team, score: String?, leading: Bool) -> some View {
        HStack(spacing: Layout.Space.m) {
            RemoteImage(url: team.logoURL, size: CGSize(width: 24, height: 24), contentMode: .fit) {
                Circle().fill(Brand.hairline.opacity(0.5))
            }
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)

            Text(team.displayName)
                .font(Typography.bodyMedium)
                .foregroundStyle(leading ? Brand.ink : Brand.inkSecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let score {
                Text(score)
                    .font(Typography.title3.monospacedDigit())
                    .foregroundStyle(leading ? Brand.ink : Brand.inkTertiary)
                    .contentTransition(.numericText())
            }
        }
    }
}

// MARK: - Top story

/// The front page's lead: what the market is, and its top outcomes with
/// their odds and today's move — the answer, not a picture of a logo.
struct TopStoryCard: View {
    let event: Event

    private var outcomes: [OutcomeQuote] { event.topOutcomes(3) }
    private var isBinary: Bool { outcomes.count == 1 && outcomes.first?.label == "Yes" }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            HStack(spacing: Layout.Space.m) {
                MarketArt(url: event.imageURL, category: event.category, fallbackText: event.displayTitle,
                          size: 40, cornerRadius: 11)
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

            VStack(spacing: Layout.Space.m) {
                ForEach(outcomes, id: \.market.id) { quote in
                    outcomeLine(quote)
                }
            }
        }
        .padding(Layout.Space.xl - 4)
        .railCardFrame(width: nil, height: 300)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                .fill(Brand.card)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func outcomeLine(_ quote: OutcomeQuote) -> some View {
        VStack(spacing: Layout.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.s) {
                Text(isBinary ? "Yes" : quote.label)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let change = quote.dayChange, abs(change) >= 0.01 {
                    ChangeChip(change: change)
                }
                Text(Format.probability(quote.probability))
                    .font(Typography.probability)
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.numericText(value: quote.probability))
            }
            ProbabilityTrack(value: quote.probability, tint: isBinary ? Brand.yes : Brand.ink)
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

    var body: some View {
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
                Text(mover.event.displayTitle)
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
