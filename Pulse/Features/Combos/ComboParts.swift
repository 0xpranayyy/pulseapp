import SwiftUI
import PulseCore

// Pieces the combo screens share: the words, the cascade, and the button
// that has to be held.

enum ComboWords {
    private static let numbers = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]

    static func picks(_ count: Int) -> String { count == 1 ? "1 pick" : "\(count) picks" }
    static func name(_ count: Int) -> String { "\(count)-pick combo" }

    private static func all(_ count: Int) -> String {
        count == 2 ? "both" : "all \(numbers.indices.contains(count) ? numbers[count] : String(count))"
    }
    /// "if both are right", "if all three are right".
    static func ifAllRight(_ count: Int) -> String { "if \(all(count)) are right" }
    /// "Both right", "All three right".
    static func allRight(_ count: Int) -> String {
        let words = all(count)
        return words.prefix(1).uppercased() + words.dropFirst() + " right"
    }

    /// A long shot reads "under 1%", never "0%".
    static func about(_ chance: Double) -> String {
        chance < 0.01 ? "under 1%" : "about \(Format.probability(chance))"
    }

    /// The same, for money worked out from the picks' own prices.
    static func about(dollars: Double) -> String {
        dollars >= 100 ? "about \(Format.compactCurrency(dollars))" : "about \(Format.currency(dollars))"
    }

    static func when(_ leg: ComboLeg, now: Date = .now) -> String? {
        guard let start = leg.start else { return nil }
        if leg.isGame {
            if start <= now { return "Live now" }
            let soon = start.timeIntervalSince(now) < 6 * 86_400
            return soon
                ? start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
                : start.formatted(.dateTime.month(.abbreviated).day())
        }
        return "Ends \(start.formatted(.dateTime.month(.abbreviated).day()))"
    }

    static func detail(_ leg: ComboLeg) -> String {
        [leg.context, when(leg)].compactMap(\.self).joined(separator: " · ")
    }
}

// MARK: - The cascade

/// Picks stacked so each bar is what the one above it leaves: the last
/// bar's width is the chance that all of them are right.
struct ComboCascade: View {
    struct Row: Identifiable {
        let id: String
        let title: String
        let detail: String
        let chance: Double
        var outcome: ComboPosition.Leg.Outcome = .waiting
    }

    let rows: [Row]
    /// Shows a remove button in place of each chance.
    var remove: ((String) -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.oddsFormat) private var format
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 66

    var body: some View {
        if typeSize.isAccessibilitySize { list } else { cascade }
    }

    private var cascade: some View {
        let left = ComboMath.remaining(rows.map(\.chance))
        return VStack(spacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                bar(row, before: index == 0 ? 1 : left[index - 1], after: left[index],
                    isFirst: index == 0, isLast: index == rows.count - 1)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
            }
        }
        .animation(Motion.standard, value: rows.map(\.id))
    }

    private func bar(_ row: Row, before: Double, after: Double, isFirst: Bool, isLast: Bool) -> some View {
        let top: CGFloat = isFirst ? Layout.Radius.medium : 6, bottom: CGFloat = isLast ? Layout.Radius.medium : 6
        return GeometryReader { geo in
            let width = geo.size.width
            let filled = after > 0 ? max(4, width * after) : 0
            ZStack(alignment: .leading) {
                UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                       bottomTrailingRadius: 6, topTrailingRadius: isFirst ? top : 6, style: .continuous)
                    .fill(Brand.cardSunken)
                    .frame(width: max(4, width * before))
                UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                       bottomTrailingRadius: 6, topTrailingRadius: 6, style: .continuous)
                    .fill(Brand.comboBar)
                    .frame(width: filled)
                // The same words twice, the light ones only as far as the
                // bar goes, so they read on it and beyond it.
                words(row, ink: Brand.ink, soft: Brand.inkSecondary)
                words(row, ink: .white, soft: .white.opacity(0.82))
                    .mask(alignment: .leading) { Rectangle().frame(width: filled) }
            }
            .animation(Motion.value, value: after)
        }
        .frame(height: rowHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(row))
        .overlay(alignment: .trailing) { removeButton(row) }
    }

    private func words(_ row: Row, ink: Color, soft: Color) -> some View {
        HStack(spacing: Layout.Space.m) {
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                HStack(spacing: Layout.Space.xs) {
                    if let symbol = Self.symbol(row.outcome) {
                        Image(systemName: symbol).font(Typography.captionMedium)
                    }
                    Text(row.title).font(Typography.bodyMedium).minimumScaleFactor(0.8)
                }
                Text(row.detail).font(Typography.footnote).foregroundStyle(soft)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Text(figure(row))
                .font(Typography.probability)
                .contentTransition(.numericText())
                .opacity(remove == nil ? 1 : 0)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, Layout.Space.l)
        .frame(height: rowHeight)
    }

    /// The largest text sizes: a plain list that can grow.
    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                if row.id != rows.first?.id { DottedRule() }
                HStack(alignment: .top, spacing: Layout.Space.m) {
                    VStack(alignment: .leading, spacing: Layout.Space.xs) {
                        Text(row.title).font(Typography.bodyMedium)
                        Text(row.detail).font(Typography.footnote).foregroundStyle(Brand.inkSecondary)
                        Text(figure(row)).font(Typography.probability)
                    }
                    .foregroundStyle(Brand.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spoken(row))
                    removeButton(row)
                }
                .padding(.vertical, Layout.Space.m)
            }
        }
    }

    @ViewBuilder private func removeButton(_ row: Row) -> some View {
        if let remove {
            Button { remove(row.id) } label: {
                Image(systemName: "minus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Brand.ink)
                    .frame(width: 30, height: 30)
                    .background(Brand.canvas, in: Circle())
                    .frame(width: 52, height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Remove \(row.title)")
            .transition(.opacity)
        }
    }

    private static func symbol(_ outcome: ComboPosition.Leg.Outcome) -> String? {
        switch outcome {
        case .won: "checkmark"
        case .lost: "xmark"
        case .waiting, .partial: nil
        }
    }

    private func figure(_ row: Row) -> String {
        switch row.outcome {
        case .won: "Right"
        case .lost: "Wrong"
        case .waiting, .partial: format.format(row.chance)
        }
    }

    private func spoken(_ row: Row) -> String {
        [row.title, row.detail, figure(row)].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

extension ComboCascade {
    init(legs: [ComboLeg], remove: ((String) -> Void)? = nil) {
        self.init(rows: legs.map { Row(id: $0.id, title: $0.name, detail: ComboWords.detail($0), chance: $0.chance) },
                  remove: remove)
    }

    init(combo: ComboPosition) {
        self.init(rows: combo.legs.map { leg in
            let state = switch leg.outcome {
            case .waiting: "Not settled yet"
            case .won, .lost: "Settled"
            case .partial: "Settled part way"
            }
            return Row(id: leg.id, title: leg.name,
                       detail: [leg.context, state].compactMap(\.self).joined(separator: " · "),
                       chance: leg.chance, outcome: leg.outcome)
        })
    }
}

// MARK: - A line of figures

struct ComboLine: View {
    let name: String
    let value: String
    var tint: Color = Brand.ink

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Layout.Space.m))
        layout {
            Text(name)
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text(value)
                .font(Typography.currencySmall)
                .foregroundStyle(tint)
                .contentTransition(.numericText())
                .multilineTextAlignment(.trailing)
        }
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Hold to trade

/// Fills while it is held and acts when it is full. Letting go early, or
/// the price changing underneath, starts it over.
struct HoldButton: View {
    let title: String
    /// What is being agreed to. A new one empties the button.
    let token: String?
    var hapticsEnabled = true
    let action: () -> Void

    static let duration = 0.7
    @State private var fill: CGFloat = 0
    @State private var held: String?

    var body: some View {
        Text(title)
            .font(Typography.button)
            .foregroundStyle(token == nil ? Brand.inkTertiary : Brand.onLilacLine)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, Layout.Space.l)
            .padding(.vertical, Layout.Space.s)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background {
                ZStack(alignment: .leading) {
                    if token == nil { Brand.cardSunken } else { Brand.lilacLine }
                    GeometryReader { geo in
                        Rectangle().fill(.black.opacity(0.22)).frame(width: geo.size.width * fill)
                    }
                }
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
            .scaleEffect(held == nil ? 1 : 0.98)
            .animation(Motion.press, value: held)
            .onLongPressGesture(minimumDuration: Self.duration, maximumDistance: 90) {
                guard let token, held == token else { return }
                action()
            } onPressingChanged: { pressing in
                if pressing, let token {
                    held = token
                    Haptics.step(enabled: hapticsEnabled)
                    withAnimation(.linear(duration: Self.duration)) { fill = 1 }
                } else {
                    release()
                }
            }
            .onChange(of: token) { _, _ in release() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
            .accessibilityRespondsToUserInteraction(token != nil)
            .accessibilityAction { if token != nil { action() } }
    }

    private func release() {
        held = nil
        withAnimation(Motion.quick) { fill = 0 }
    }
}

// MARK: - Ways in

/// The way into combos from Home: what they are, or what's in yours.
struct ComboEntryRow: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?

    var body: some View {
        let draft = environment.comboDraft.draft
        Button {
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
            chrome?.showsCombo = true
        } label: {
            HStack(spacing: Layout.Space.m) {
                ComboGlyph(chances: draft.legs.isEmpty ? [0.78, 0.7, 0.6] : draft.legs.prefix(4).map(\.chance))
                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text(draft.legs.isEmpty ? "Build a combo" : "\(ComboWords.picks(draft.legs.count)) in your combo")
                        .font(Typography.bodyMedium)
                        .foregroundStyle(Brand.ink)
                    Text(draft.isReady ? "\(ComboWords.allRight(draft.legs.count)): \(ComboWords.about(draft.chance))"
                         : draft.legs.isEmpty ? "Two or more picks, one price" : "Add one more")
                        .font(Typography.footnote)
                        .foregroundStyle(Brand.inkSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Layout.Space.s)
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
            }
            .padding(.vertical, Layout.Space.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("combo.entry")
    }
}

/// The cascade as a small picture.
struct ComboGlyph: View {
    let chances: [Double]
    var isLost = false

    var body: some View {
        let left = ComboMath.remaining(chances)
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(left.enumerated()), id: \.offset) { index, share in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(Brand.hairline)
                        .frame(width: 28 * max(0.08, index == 0 ? 1 : left[index - 1]))
                    RoundedRectangle(cornerRadius: 2).fill(isLost ? Brand.inkTertiary : Brand.lilacLine)
                        .frame(width: 28 * max(share, isLost ? 0 : 0.08))
                }
            }
        }
        .frame(width: 28, height: 28)
        .frame(width: 44, height: 44)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// On a market's page: puts the side on screen into the combo. Nothing at
/// all for a market Polymarket doesn't take in combos.
struct ComboAddRow: View {
    let event: Event
    let market: Market
    let outcomeIndex: Int
    let price: Double?

    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?

    /// The pick on screen, at the page's own live price.
    private var pick: ComboLeg? {
        var leg = ComboLeg(event: event, market: market, outcomeIndex: outcomeIndex)
        if let price, price > 0, price < 1 { leg?.chance = price }
        return leg
    }

    var body: some View {
        if let leg = pick {
            let store = environment.comboDraft
            let isIn = store.draft.contains(leg.id)
            HStack(spacing: Layout.Space.m) {
                Button {
                    let change = store.toggle(leg)
                    if change == .full { Haptics.reject(enabled: environment.settings.hapticsEnabled) }
                    else { Haptics.toggle(change != .removed, enabled: environment.settings.hapticsEnabled) }
                } label: {
                    HStack(spacing: Layout.Space.s) {
                        Image(systemName: isIn ? "checkmark" : "plus")
                            .font(.system(size: 13, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                        Text(isIn ? "In your combo" : store.draft.isFull ? "Your combo is full" : "Add to combo")
                            .font(Typography.buttonSmall)
                    }
                    .foregroundStyle(isIn ? Brand.onLilacLine : Brand.ink)
                    .padding(.horizontal, Layout.Space.l)
                    .frame(minHeight: Layout.Size.minimumTapTarget)
                    .background(isIn ? Brand.lilacLine : Brand.card, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(isIn ? "\(leg.name), in your combo" : "Add \(leg.name) to combo")
                Spacer(minLength: 0)
                if !store.draft.legs.isEmpty {
                    Button("See \(ComboWords.picks(store.draft.legs.count))") { chrome?.showsCombo = true }
                        .buttonStyle(.text)
                        .transition(.opacity)
                }
            }
            .animation(Motion.quick, value: store.draft.legs.count)
        }
    }
}
