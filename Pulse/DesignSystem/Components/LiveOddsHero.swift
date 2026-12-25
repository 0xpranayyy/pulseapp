import SwiftUI
import PulseCore

/// The Pulse mark as a window on the market: large, split at the odds of a
/// real market trading now, turning to the next one every few seconds.
///
/// The mark is the data here, not decoration: the ink side is the leading
/// answer's chance, so the logo a person meets first already reads a price.
/// Under it, the chance, what it's the chance of, and the question.
///
/// Everything under the mark keeps its height whatever the market (two
/// reserved lines for the question), so nothing moves as markets turn.
/// Under Reduce Motion it holds on one market and never turns.
struct LiveOddsHero: View {
    let events: [Event]
    var markSize: CGFloat = 168
    var alignment: HorizontalAlignment = .center
    /// Seconds each market stays.
    var dwell: Double = 3.4

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0
    @State private var split: CGFloat = 0.5

    /// Markets whose lead is a real contest, so the mark reads as a split,
    /// not a sliver: long shots and foregone answers are left out, unless
    /// that leaves nothing.
    private var shown: [Event] {
        let contested = events.filter { event in
            guard let p = Self.lead(event)?.probability else { return false }
            return p >= 0.25 && p <= 0.85
        }
        return contested.isEmpty ? events : contested
    }

    private var current: Event? { shown.isEmpty ? nil : shown[index % shown.count] }
    private var lead: (label: String?, probability: Double)? { current.flatMap(Self.lead) }

    private var textAlignment: TextAlignment {
        switch alignment {
        case .leading: .leading
        case .trailing: .trailing
        default: .center
        }
    }

    private var frameAlignment: Alignment {
        switch alignment {
        case .leading: .leading
        case .trailing: .trailing
        default: .center
        }
    }

    var body: some View {
        VStack(alignment: alignment, spacing: Layout.Space.l) {
            PulseMark(size: markSize, beat: index, split: split)

            VStack(alignment: alignment, spacing: Layout.Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Layout.Space.s) {
                    Text(lead.map { Format.probability($0.probability) } ?? "––")
                        .font(Typography.probabilityHero)
                        .tracking(Typography.heroTracking)
                        .foregroundStyle(Brand.ink)
                        .contentTransition(.numericText(value: lead?.probability ?? 0))
                    Text(lead?.label ?? "chance")
                        .font(Typography.headline)
                        .foregroundStyle(Brand.ink)
                        .lineLimit(1)
                        .id(index)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                }
                Text(current?.displayTitle ?? "Loading today’s markets")
                    .font(Typography.subheadline)
                    .foregroundStyle(Brand.inkSecondary)
                    .multilineTextAlignment(textAlignment)
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: 300, alignment: frameAlignment)
                    .id(index)
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
            .animation(.spring(response: 0.5, dampingFraction: 0.86), value: index)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live market")
        .accessibilityValue(current.map { event in
            "\(event.displayTitle). \(lead?.label ?? "Yes") \(Format.probability(lead?.probability))"
        } ?? "Loading")
        .task(id: events.map(\.id)) { await turn() }
    }

    /// Settles on the first market, then turns to the next every `dwell`
    /// seconds. Splits are clamped so a 1% market still shows a sliver.
    private func turn() async {
        let count = shown.count
        guard count > 0 else { split = 0.5; return }
        index = 0
        try? await Task.sleep(for: .seconds(0.25))
        settle()
        guard !reduceMotion, count > 1 else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(dwell))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) {
                index = (index + 1) % count
            }
            settle()
        }
    }

    private func settle() {
        guard let probability = lead?.probability else { return }
        split = CGFloat(min(max(probability, 0.04), 0.96))
    }

    /// The answer worth showing: the favourite in a game, the front-runner
    /// in a field, or Yes in a plain question (shown as "chance").
    static func lead(_ event: Event) -> (label: String?, probability: Double)? {
        if let side = event.gameSides.filter({ $0.kind != .draw }).max(by: { $0.probability < $1.probability }) {
            return ("\(side.label) to win", side.probability)
        }
        if let top = event.topOutcomes(1).first {
            return (top.label == "Yes" ? "chance" : top.label, top.probability)
        }
        return nil
    }
}
