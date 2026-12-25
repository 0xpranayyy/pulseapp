import SwiftUI
import PulseCore

// The Home screen's building blocks. Every number on them comes from
// `HomeFeed` and the event itself; nothing here decides what is shown.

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
