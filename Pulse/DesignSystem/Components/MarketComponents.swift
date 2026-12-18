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
        VStack(alignment: .trailing, spacing: 2) {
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
            HStack(spacing: 5) {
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
            isYes ? Brand.yes : Brand.no,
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

/// Market artwork. While loading, or when a market has no image, its
/// category tile stands in, so a row is never a grey hole.
struct MarketArt: View {
    let url: URL?
    var theme: Palette.Theme = Palette.brand
    var category: MarketCategory = .other
    var fallbackText: String?
    var size: CGFloat
    var cornerRadius: CGFloat = Layout.Radius.small

    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.18))) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: .fill)
            default:
                placeholder
            }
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
            Brand.panel(category).gradient
            Image(systemName: category.symbol)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

// MARK: - Feed row

/// One event in a list: a solid card with a hairline, artwork leading, the
/// live probability trailing, and the tug underneath so the odds read at a
/// glance before the number does. Precise rather than loud: one weight of
/// title, quiet metadata, and colour only where it means Yes, No or a
/// category.
struct EventRow: View {
    let event: Event
    var showsActions: Bool = true
    let onTapOutcome: ((Market, Bool) -> Void)?

    /// The legs shown inline, resolved once per row rather than on every
    /// body evaluation — a feed would otherwise re-sort every multi-outcome
    /// market on each frame of a scroll.
    private let topLegs: [Market]
    private let totalLegs: Int
    private let category: MarketCategory

    init(
        event: Event,
        showsActions: Bool = true,
        onTapOutcome: ((Market, Bool) -> Void)? = nil
    ) {
        self.event = event
        self.showsActions = showsActions
        self.onTapOutcome = onTapOutcome
        self.category = event.category

        let markets = event.markets ?? []
        self.totalLegs = markets.count
        self.topLegs = markets.count > 1
            ? Array(markets.sorted { ($0.yesProbability ?? 0) > ($1.yesProbability ?? 0) }.prefix(3))
            : []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(alignment: .center, spacing: Layout.Space.m) {
                MarketArt(
                    url: event.imageURL,
                    category: category,
                    fallbackText: event.displayTitle,
                    size: Layout.Size.rowArt,
                    cornerRadius: Layout.Radius.art
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(event.displayTitle)
                        .font(Typography.title3)
                        .foregroundStyle(Brand.ink)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    metadata
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !event.isMultiOutcome, let market = event.primaryMarket {
                    ProbabilityView(probability: market.yesProbability, change: market.dayChange)
                        .fixedSize()
                }
            }

            if !event.isMultiOutcome, let market = event.primaryMarket, let p = market.yesProbability {
                TugBar(probability: p, size: showsActions ? .card : .row)
            }

            if showsActions { actions }
        }
        .padding(Layout.Space.l)
        .surfaceCard()
    }

    private var metadata: some View {
        HStack(spacing: 6) {
            Circle().fill(Brand.fill(category)).frame(width: 6, height: 6)
            Text(category.title)
                .foregroundStyle(Brand.inkSecondary)
            if let volume = event.volume24h ?? event.volumeTotal {
                Text("·")
                Text(Format.compactCurrency(volume))
            }
            if let end = event.resolvedEndDate {
                Text("·")
                Text(Format.timeRemaining(until: end))
            }
        }
        .font(Typography.caption)
        .foregroundStyle(Brand.inkTertiary)
        .lineLimit(1)
    }

    @ViewBuilder private var actions: some View {
        if event.isMultiOutcome {
            VStack(spacing: Layout.Space.m) {
                ForEach(topLegs, id: \.id) { market in
                    VStack(spacing: 6) {
                        HStack(spacing: Layout.Space.s) {
                            Text(market.displayTitle)
                                .font(Typography.subheadlineMedium)
                                .foregroundStyle(Brand.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: Layout.Space.xs)
                            if let p = market.yesProbability {
                                PriceTick(probability: p, font: Typography.probabilitySmall)
                                    .fixedSize()
                            }
                        }
                        HStack(spacing: Layout.Space.s) {
                            TugBar(probability: market.yesProbability ?? 0.5, size: .row)
                            if let onTapOutcome {
                                OutcomePills(
                                    yesLabel: "Yes",
                                    noLabel: "No",
                                    yesProbability: market.yesProbability,
                                    compact: true
                                ) { isYes in onTapOutcome(market, isYes) }
                                .frame(width: 170)
                            }
                        }
                    }
                }

                if totalLegs > 3 {
                    HStack(spacing: 4) {
                        Text("\(totalLegs - 3) more outcomes")
                        Image(systemName: "arrow.right")
                        Spacer()
                    }
                    .font(Typography.captionMedium)
                    .foregroundStyle(Brand.accent)
                }
            }
        } else if let market = event.primaryMarket, market.isTradable, let onTapOutcome {
            OutcomePills(
                yesLabel: market.outcomeLabels.first ?? "Yes",
                noLabel: market.outcomeLabels.count > 1 ? market.outcomeLabels[1] : "No",
                yesProbability: market.yesProbability
            ) { isYes in onTapOutcome(market, isYes) }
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
    enum Detail { case volume, closing }

    let event: Event
    var rank: Int?
    var detail: Detail = .volume

    private var category: MarketCategory { event.category }

    var body: some View {
        HStack(spacing: Layout.Space.m) {
            if let rank {
                Text("\(rank)")
                    .font(Typography.tabularMedium)
                    .foregroundStyle(Brand.inkTertiary)
                    .frame(minWidth: 18, alignment: .leading)
            }

            MarketArt(url: event.imageURL, category: category, fallbackText: event.displayTitle,
                      size: 44, cornerRadius: 12)

            VStack(alignment: .leading, spacing: 3) {
                Text(event.displayTitle)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 5) {
                    Circle().fill(Brand.fill(category)).frame(width: 6, height: 6)
                    Text(metadata)
                        .lineLimit(1)
                }
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailing
        }
        .padding(.horizontal, Layout.Space.l)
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
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var trailing: some View {
        if !event.isMultiOutcome, let market = event.primaryMarket, let p = market.yesProbability {
            VStack(alignment: .trailing, spacing: 1) {
                PriceTick(probability: p, font: Typography.probabilitySmall)
                if let change = market.dayChange, abs(change) >= 0.005 {
                    ChangeChip(change: change)
                }
            }
            .fixedSize()
        } else {
            Text("\(event.markets?.count ?? 0) outcomes")
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
                .fixedSize()
        }
    }
}

/// Rows sharing one surface, separated by hairlines inset past the
/// artwork — the grouped-list form, so a section reads as one object.
struct RowGroup<Item: Identifiable, Row: View>: View {
    let items: [Item]
    /// Where the separators start, measured from the leading edge.
    var separatorInset: CGFloat = 76
    @ViewBuilder let row: (Int, Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(index, item)
                if index < items.count - 1 {
                    Rectangle()
                        .fill(Brand.hairline)
                        .frame(height: 1)
                        .padding(.leading, separatorInset)
                }
            }
        }
        .surfaceCard(radius: Layout.Radius.large, clips: true)
    }
}

// MARK: - Featured card

/// A large card led by the market's own artwork, bleeding into its category
/// colour.
///
/// The way a music app lets an album's art set the colour of its page: the
/// picture comes first, and the colour beneath is drawn from what the
/// market is about, so a carousel of them is varied without the interface
/// adding colour of its own. Only a handful are on screen and they scroll
/// sideways; the same treatment on every row would be noise.
struct FeaturedEventCard: View {
    let event: Event
    /// Nil fills whatever width the container offers.
    var width: CGFloat? = 300
    var onTapOutcome: ((Market, Bool) -> Void)? = nil

    private var category: MarketCategory { event.category }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            footer
        }
        // Grows to the height its row offers, so cards in a carousel line
        // up; the coloured panel takes the extra space.
        .frame(width: width)
        .frame(maxWidth: width == nil ? .infinity : nil, maxHeight: .infinity, alignment: .top)
        .surfaceCard(clips: true)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            HStack(spacing: 6) {
                Image(systemName: category.symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(category.title.uppercased())
                    .overlineStyle()
                Spacer(minLength: 0)
                if let volume = event.volume24h ?? event.volumeTotal {
                    Text(Format.compactCurrency(volume))
                        .font(Typography.captionMedium.monospacedDigit())
                }
            }
            .opacity(0.9)

            Spacer(minLength: Layout.Space.xl)

            Text(event.displayTitle)
                .font(Typography.title2)
                .tracking(Typography.displayTracking)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            // The headline number. A multi-outcome event leads with its
            // front-runner, named, so the card still says where it stands.
            if let market = event.primaryMarket {
                HStack(alignment: .firstTextBaseline, spacing: Layout.Space.s) {
                    Text(Format.probability(market.yesProbability))
                        .font(Typography.probabilityLarge)
                        .tracking(Typography.displayTracking)
                        .numericValue(market.yesProbability)
                    if event.isMultiOutcome {
                        Text(market.displayTitle)
                            .font(Typography.subheadlineMedium)
                            .lineLimit(1)
                            .opacity(0.85)
                    } else if let change = market.dayChange, abs(change) >= 0.005 {
                        ChangeChip(change: change, suffix: "today", filled: true)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(Layout.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(minHeight: 200)
        .background { artwork }
    }

    /// The market's image, fading into its category's deep shade so white
    /// type always has a dark ground, whatever the picture is.
    private var artwork: some View {
        ZStack {
            Brand.panel(category)
            AsyncImage(url: event.imageURL, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                if case .success(let image) = phase {
                    image.resizable().aspectRatio(contentMode: .fill)
                        .opacity(0.75)
                }
            }
            LinearGradient(
                stops: [
                    .init(color: Brand.panel(category).opacity(0.15), location: 0),
                    .init(color: Brand.panel(category).opacity(0.7), location: 0.45),
                    .init(color: Brand.panel(category), location: 0.85)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipped()
        .accessibilityHidden(true)
    }

    @ViewBuilder private var footer: some View {
        if let market = event.primaryMarket, !event.isMultiOutcome {
            VStack(spacing: Layout.Space.m) {
                TugBar(probability: market.yesProbability ?? 0.5)
                if market.isTradable, let onTapOutcome {
                    OutcomePills(
                        yesLabel: market.outcomeLabels.first ?? "Yes",
                        noLabel: market.outcomeLabels.count > 1 ? market.outcomeLabels[1] : "No",
                        yesProbability: market.yesProbability
                    ) { isYes in onTapOutcome(market, isYes) }
                }
            }
            .padding(Layout.Space.l)
        } else {
            HStack {
                Text("\(event.markets?.count ?? 0) outcomes")
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.inkSecondary)
                Spacer()
                Image(systemName: "arrow.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Brand.accent)
            }
            .padding(Layout.Space.l)
        }
    }
}
