import SwiftUI
import PulseCore

// MARK: - Probability

/// The probability figure plus its movement.
struct ProbabilityView: View {
    let probability: Double?
    var change: Double?
    var ink: Color = Brand.ink
    var size: Size = .regular

    enum Size { case small, regular, large, hero }

    private var font: Font {
        switch size {
        case .small: Typography.probabilitySmall
        case .regular: Typography.probability
        case .large: Typography.probabilityLarge
        case .hero: Typography.probabilityHero
        }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: Layout.Space.xxs) {
            if size == .regular || size == .small, let probability {
                PriceTick(probability: probability, font: font, ink: ink)
            } else {
                Text(Format.probability(probability))
                    .font(font)
                    .foregroundStyle(ink)
                    .numericValue(probability)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }

            if let change, abs(change) >= 0.005 {
                ChangeChip(change: change)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
    }

    private var accessibilityDescription: String {
        var text = "\(Format.probability(probability)) chance"
        if let change, abs(change) >= 0.005 {
            let direction = change > 0 ? "up" : "down"
            text += ", \(direction) \(String(Format.probabilityChange(change).dropFirst())) points today"
        }
        return text
    }
}

// MARK: - Outcome pills

/// Yes / No buying buttons: green and red glass, white text.
///
/// The only place on a card where green and red appear as fills, and they
/// mean exactly Yes and No — the mapping is learned once and reused
/// everywhere, including the tug. Both sit in one `GlassEffectContainer`,
/// so the pair renders as one piece of glass that the system can blend and
/// light together, as Apple asks for adjacent glass controls.
struct OutcomePills: View {
    let yesLabel: String
    let noLabel: String
    let yesProbability: Double?
    var compact: Bool = false
    let onSelect: (Bool) -> Void

    /// Named sides take the chart's ink and violet; Yes and No keep green
    /// and red.
    private var twoSided: Bool {
        [yesLabel.lowercased(), noLabel.lowercased()] != ["yes", "no"]
    }

    var body: some View {
        GlassEffectContainer(spacing: Layout.Space.s) {
            HStack(spacing: Layout.Space.s) {
                pill(label: yesLabel, price: yesProbability, isYes: true)
                pill(label: noLabel, price: yesProbability.map { 1 - $0 }, isYes: false)
            }
        }
    }

    private func pill(label: String, price: Double?, isYes: Bool) -> some View {
        Button { onSelect(isYes) } label: {
            HStack(spacing: Layout.Space.xs) {
                Text(label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                // The price never wraps or truncates; the label yields first.
                Text(Format.cents(price))
                    .monospacedDigit()
                    .opacity(0.85)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .buttonStyle(.prominent(
            twoSided ? (isYes ? Brand.series[0] : Brand.series[1]) : (isYes ? Brand.yes : Brand.no),
            ink: twoSided ? Brand.onAccent : .white,
            height: compact ? 36 : 44,
            font: compact ? Typography.captionMedium : Typography.buttonSmall
        ))
        .accessibilityLabel("Buy \(label) at \(Format.cents(price))")
    }
}

/// The press for tappable content: cards and rows that are not glass.
///
/// Down is immediate and small; release springs back with a little
/// overshoot, so a tap feels like it landed on something physical. A
/// trading control that bounces on the way *down* feels slow, so the bounce
/// is only ever on the way back.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
            .brightness(pressed ? -0.02 : 0)
            .animation(pressed ? Motion.press : Motion.release, value: pressed)
    }
}

// MARK: - Artwork

/// Market artwork. While loading, or when a market has no image, the
/// category's symbol stands in on a grey tone, so a row is never a hole
/// and the page gains no colour the market didn't bring.
struct MarketArt: View {
    let url: URL?
    var theme: Palette.Theme = Palette.brand
    var category: MarketCategory = .other
    var fallbackText: String?
    var size: CGFloat
    var cornerRadius: CGFloat = Layout.Radius.small

    var body: some View {
        RemoteImage(url: url, size: CGSize(width: size, height: size)) {
            placeholder
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Brand.hairline, lineWidth: 1)
        }
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        ZStack {
            Brand.card
            Image(systemName: category.symbol)
                .font(.system(size: size * 0.38, weight: .regular))
                .foregroundStyle(Brand.inkTertiary)
        }
    }
}

// MARK: - Feed row

/// One market as a line in a list, the quiet way: its picture, the
/// question, one line of what matters (the leading outcome, how much is
/// trading, how long is left) and one number at the trailing edge, where
/// the eye ends the line. Tapping opens the market; buying happens there,
/// with the whole picture in view.
struct EventRow: View {
    let event: Event
    @Environment(\.dynamicTypeSize) private var typeSize
    let onOpen: (Market?) -> Void
    /// Kept for callers that pass a quick-buy handler; rows no longer
    /// show buy buttons.
    let onTapOutcome: ((Market, Bool) -> Void)?

    private let category: MarketCategory
    /// The leading outcome of a race, resolved once rather than on every
    /// body evaluation of a scrolling feed.
    private let favourite: (label: String, probability: Double)?

    init(
        event: Event,
        onOpen: @escaping (Market?) -> Void,
        onTapOutcome: ((Market, Bool) -> Void)? = nil
    ) {
        self.event = event
        self.onOpen = onOpen
        self.onTapOutcome = onTapOutcome
        self.category = event.category
        self.favourite = event.isMultiOutcome
            ? event.favourite.map { ($0.label, $0.probability) }
            : nil
    }

    var body: some View { zoomed.marketZoomSource("EventRow/\(event.id)") }

    @ViewBuilder private var zoomed: some View {
        Button(action: { onOpen(event.primaryMarket) }) {
            EventRowLayout {
                MarketArt(url: event.imageURL, category: category, fallbackText: event.displayTitle,
                          size: 44, cornerRadius: 12)
            } words: {
                Text(event.displayTitle)
                    .font(Typography.body)
                    .foregroundStyle(Brand.ink)
                    // Three lines: two cut the date off "…on December 25?".
                    .lineLimit(typeSize.isAccessibilitySize ? 6 : 3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                metadata
            } trailing: {
                trailing
            }
            .padding(.vertical, Layout.Space.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
    }

    /// The leader (a ladder's strike is already in its title), volume and
    /// time left. When they don't fit, whole pieces drop from the end
    /// rather than each one being cut short.
    private var metadata: some View {
        let parts = [
            event.isLadder ? nil : favourite?.label,
            (event.volume24h ?? event.volumeTotal).map { "\(Format.compactCurrency($0)) vol" },
            event.resolvedEndDate.map { Format.timeRemaining(until: $0) },
        ].compactMap { $0 }
        return ViewThatFits(in: .horizontal) {
            ForEach((1...max(parts.count, 1)).reversed(), id: \.self) { count in
                Text(parts.prefix(count).joined(separator: " · "))
                    .fixedSize()
            }
            Text(parts.first ?? category.title).lineLimit(1)
        }
        .font(Typography.footnote)
        .foregroundStyle(Brand.inkTertiary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var trailing: some View {
        if let favourite {
            PriceTick(probability: favourite.probability, font: Typography.probabilitySmall)
                .fixedSize()
        } else if let market = event.primaryMarket, let p = market.yesProbability {
            VStack(alignment: .trailing, spacing: Layout.Space.xxs) {
                PriceTick(probability: p, font: Typography.probabilitySmall)
                if let change = market.dayChange, abs(change) >= 0.005 {
                    ChangeChip(change: change)
                }
            }
            .fixedSize()
        }
    }
}

// MARK: - Row layout

/// A list row: picture, words, figure. At the accessibility text sizes the
/// words take a full line under the other two, instead of a narrow column
/// between them that broke "December" in half.
struct EventRowLayout<Art: View, Words: View, Trailing: View>: View {
    @ViewBuilder let art: Art
    @ViewBuilder let words: Words
    @ViewBuilder let trailing: Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                HStack(spacing: Layout.Space.m) {
                    art
                    Spacer(minLength: 0)
                    trailing
                }
                VStack(alignment: .leading, spacing: Layout.Space.xxs) { words }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: Layout.Space.m) {
                art
                VStack(alignment: .leading, spacing: Layout.Space.xxs) { words }
                    .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
        }
    }
}

// MARK: - Compact row

/// One event as a line in a list: the dense form, for ranked lists and
/// sections where many markets share one surface.
///
/// A chart, not a feed: an optional rank leads in tabular figures, the
/// artwork is small, one line of metadata says the one thing that matters
/// for that list (how much is trading, or how long is left), and the price
/// sits at the trailing edge where the eye ends the line.
struct CompactEventRow: View {
    enum Detail { case volume, closing, added }

    let event: Event
    @Environment(\.dynamicTypeSize) private var typeSize
    var rank: Int?
    var detail: Detail = .volume

    private var category: MarketCategory { event.category }

    var body: some View { zoomed.marketZoomSource("CompactEventRow/\(event.id)") }

    @ViewBuilder private var zoomed: some View {
        EventRowLayout {
            if let rank {
                Text("\(rank)")
                    .font(Typography.tabularMedium)
                    .foregroundStyle(Brand.inkTertiary)
                    .frame(minWidth: 18, alignment: .leading)
            }

            MarketArt(url: event.imageURL, category: category, fallbackText: event.displayTitle,
                      size: 44, cornerRadius: 12)
        } words: {
            Text(event.displayTitle)
                .font(Typography.body)
                .foregroundStyle(Brand.ink)
                .lineLimit(typeSize.isAccessibilitySize ? 6 : 3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(metadata)
                .lineLimit(1)
                .font(Typography.footnote)
                .foregroundStyle(Brand.inkTertiary)
        } trailing: {
            trailing
        }
        .padding(.vertical, Layout.Space.m)
        .contentShape(Rectangle())
    }

    private var metadata: String {
        var parts = [category.title]
        switch detail {
        case .volume:
            if let volume = event.volume24h ?? event.volumeTotal {
                parts.append("\(Format.compactCurrency(volume)) vol")
            }
        case .closing:
            if let end = event.resolvedEndDate {
                parts.append(Format.timeRemaining(until: end))
            }
        case .added:
            if let listed = PolyDate.parse(event.startDate) {
                parts.append("Added \(Format.relative(listed).lowercased())")
            }
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var trailing: some View {
        if !event.isMultiOutcome, let market = event.primaryMarket, let p = market.yesProbability {
            VStack(alignment: .trailing, spacing: Layout.Space.xxs) {
                PriceTick(probability: p, font: Typography.probabilitySmall)
                if let change = market.dayChange, abs(change) >= 0.005 {
                    ChangeChip(change: change)
                }
            }
            .fixedSize()
        } else if let favourite = event.favourite {
            // The leader and its odds: "Jon Ossoff 23%" says more than
            // "30 outcomes".
            VStack(alignment: .trailing, spacing: Layout.Space.xxs) {
                PriceTick(probability: favourite.probability, font: Typography.probabilitySmall)
                // A ladder's strike is already in its title.
                if !event.isLadder {
                    Text(favourite.label)
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: 112, alignment: .trailing)
        }
    }
}

/// Rows on the page, a dotted rule between each — the Quiet list: no box
/// around the group, so the rows line up with the headings above them.
struct RowGroup<Item: Identifiable, Row: View>: View {
    let items: [Item]
    /// Where the rules start, measured from the leading edge.
    var separatorInset: CGFloat = 0

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var columns = 1
    var minimumColumnWidth: CGFloat = 352
    var maximumColumns = 3
    @ViewBuilder let row: (Int, Item) -> Row

    var body: some View {
        let count = typeSize.isAccessibilitySize ? 1 : min(columns, max(1, items.count))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0),
                                                     spacing: 24, alignment: .topLeading),
                                 count: count), spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                VStack(alignment: .leading, spacing: 0) {
                    if index >= count {
                        DottedRule().padding(.leading, separatorInset)
                    }
                    row(index, item)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // Measure the usable width inside the current window, after safe
        // areas, sidebar and gutters. Update only when a column fits or drops.
        .onGeometryChange(for: Int.self) { proxy in
            min(maximumColumns, max(1, Int((proxy.size.width + 24) / (minimumColumnWidth + 24))))
        } action: { columns = $0 }
    }
}

// MARK: - Featured card

/// The market of the moment: its own picture, large, and the facts set
/// underneath in type.
///
/// The picture is the only colour; the words sit on the page, not over the
/// image, so they never need a scrim and the photo is never darkened to
/// make them legible. The title and its number share a line — the question
/// on the left, where it stands on the right — and one line of metadata
/// says how much is trading.
struct FeaturedEventCard: View {
    let event: Event
    /// Nil fills whatever width the container offers.
    var width: CGFloat? = 300

    private var category: MarketCategory { event.category }
    /// The market the number belongs to. A question with a blank is titled
    /// with one of its answers, so the number has to be that answer's.
    private var lead: Market? { event.isLadder ? event.favourite?.market ?? event.primaryMarket : event.primaryMarket }

    var body: some View { zoomed.marketZoomSource("FeaturedEventCard/\(event.id)") }

    @ViewBuilder private var zoomed: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            picture
            caption
        }
        .frame(width: width)
        .frame(maxWidth: width == nil ? .infinity : nil, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
    }

    private var picture: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                // At most the width of a large phone, 16:9.
                RemoteImage(url: event.imageURL, size: CGSize(width: width ?? 440, height: (width ?? 440) * 9 / 16)) {
                    ZStack {
                        Brand.card
                        Image(systemName: category.symbol)
                            .font(.system(size: 34, weight: .medium))
                            .foregroundStyle(Brand.inkTertiary)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Layout.Radius.medium + 2, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Layout.Radius.medium + 2, style: .continuous)
                    .strokeBorder(Brand.hairline.opacity(0.6), lineWidth: 1)
            }
            .accessibilityHidden(true)
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: Layout.Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.m) {
                Text(event.displayTitle)
                    .font(Typography.title3)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let market = lead {
                    Text(Format.probability(market.yesProbability))
                        .font(Typography.title3.monospacedDigit())
                        .foregroundStyle(Brand.ink)
                        .numericValue(market.yesProbability)
                        .fixedSize()
                }
            }
            HStack(spacing: Layout.Space.s) {
                if let market = lead {
                    Text(event.isMultiOutcome && !event.isLadder ? market.displayTitle : "Yes")
                        .lineLimit(1)
                    if !event.isMultiOutcome, let change = market.dayChange, abs(change) >= 0.005 {
                        ChangeChip(change: change)
                    }
                }
                if let volume = event.volume24h ?? event.volumeTotal {
                    Text("·")
                    Text("\(Format.compactCurrency(volume)) today")
                        .monospacedDigit()
                }
            }
            .font(Typography.subheadline)
            .foregroundStyle(Brand.inkTertiary)
        }
    }
}
