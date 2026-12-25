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
    /// "$10", "$24.69", "$1.2K".
    static func money(_ dollars: Double) -> String {
        if dollars >= 100_000 { return Format.compactCurrency(dollars) }
        return dollars == dollars.rounded() ? "$\(dollars.whole.formatted(.number.locale(Locale(identifier: "en_US"))))" : Format.currency(dollars)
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
        /// Shown instead of the chance: a pick's own "2.00x".
        var figure: String?
        var outcome: ComboPosition.Leg.Outcome = .waiting
        /// Polymarket won't take it with the others.
        var isFlagged = false
    }

    let rows: [Row]
    /// Shows a remove button in place of each figure.
    var isEditing = false
    /// Also a swipe to the left.
    var remove: ((String) -> Void)?
    var open: ((String) -> Void)?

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
                    .contentShape(Rectangle())
                    .onTapGesture { if !isEditing { open?(row.id) } }
                    .modifier(SwipeAway(isOn: remove != nil && !isEditing) { remove?(row.id) })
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
        .accessibilityAddTraits(open == nil ? [] : .isButton)
        .accessibilityHint(open == nil ? "" : "Changes this pick")
        .accessibilityAction { open?(row.id) }
        .accessibilityActions { if let remove { Button("Remove") { remove(row.id) } } }
        .overlay(alignment: .trailing) { removeButton(row) }
    }

    private func words(_ row: Row, ink: Color, soft: Color) -> some View {
        HStack(spacing: Layout.Space.m) {
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                HStack(spacing: Layout.Space.xs) {
                    if let symbol = row.isFlagged ? "exclamationmark.triangle.fill" : Self.symbol(row.outcome) {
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
                .opacity(isEditing ? 0 : 1)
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
                    .contentShape(Rectangle())
                    .onTapGesture { if !isEditing { open?(row.id) } }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spoken(row))
                    .accessibilityAddTraits(open == nil ? [] : .isButton)
                    .accessibilityAction { open?(row.id) }
                    removeButton(row)
                }
                .padding(.vertical, Layout.Space.m)
            }
        }
    }

    @ViewBuilder private func removeButton(_ row: Row) -> some View {
        if isEditing, let remove {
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
        case .waiting, .partial: row.figure ?? format.format(row.chance)
        }
    }

    private func spoken(_ row: Row) -> String {
        [row.title, row.detail, figure(row), row.isFlagged ? "can’t go with the others" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

extension ComboCascade {
    /// Picks from one game sit together, whichever order they came in.
    init(legs: [ComboLeg], flagged: Set<String> = [], isEditing: Bool,
         remove: @escaping (String) -> Void, open: @escaping (String) -> Void) {
        var order: [String] = []
        for leg in legs where !order.contains(leg.gameKey) { order.append(leg.gameKey) }
        let sorted = order.flatMap { key in legs.filter { $0.gameKey == key } }
        self.init(rows: sorted.enumerated().map { index, leg in
            let isSame = index > 0 && sorted[index - 1].gameKey == leg.gameKey
            return Row(id: leg.id, title: leg.name, detail: isSame ? "Same game" : ComboWords.detail(leg), chance: leg.chance,
                       figure: Format.multiplier(leg.multiplier), isFlagged: flagged.contains(leg.id))
        }, isEditing: isEditing, remove: remove, open: open)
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

/// Drags a row left to take it out. Lets go and it springs back unless it
/// went far enough, which a tick says.
private struct SwipeAway: ViewModifier {
    let isOn: Bool
    let action: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var offset: CGFloat = 0
    private let reach: CGFloat = 96

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .trailing) {
                if offset < 0 {
                    Text("Remove")
                        .font(Typography.buttonSmall)
                        .foregroundStyle(-offset >= reach ? Brand.noInk : Brand.inkTertiary)
                        .opacity(Double(min(1, -offset / 56)))
                        .padding(.trailing, Layout.Space.s)
                        .accessibilityHidden(true)
                }
            }
            .gesture(DragGesture(minimumDistance: 24)
                .onChanged { drag in
                    guard abs(drag.translation.width) > abs(drag.translation.height) || offset != 0 else { return }
                    let next = min(0, drag.translation.width + 24)
                    if (-next >= reach) != (-offset >= reach) { Haptics.selection(enabled: environment.settings.hapticsEnabled) }
                    offset = next
                }
                .onEnded { _ in
                    if -offset >= reach { action() }
                    withAnimation(Motion.quick) { offset = 0 }
                }, isEnabled: isOn)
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

/// Fills while it is held and acts when it is full. What was on screen when
/// the finger went down is what is agreed to, even if its time runs out
/// before the finger lifts.
struct HoldButton: View {
    let title: String
    /// What is being agreed to. Nothing to press without one.
    let token: String?
    /// How long it stands, drawn as a line running out around the button.
    var stands: ClosedRange<Date>?
    var hapticsEnabled = true
    var pressing: (Bool) -> Void = { _ in }
    let action: () -> Void

    static let duration = 0.7
    @State private var fill: CGFloat = 0
    @State private var isHeld = false

    var body: some View {
        Text(title)
            .font(Typography.button)
            .foregroundStyle(token == nil ? Brand.inkTertiary : Brand.onLilacLine)
            .contentTransition(.opacity)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, Layout.Space.l)
            .padding(.vertical, Layout.Space.s)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background {
                ZStack(alignment: .leading) {
                    Brand.cardSunken
                    Brand.lilacLine.opacity(token == nil ? 0 : 1)
                    GeometryReader { geo in
                        Rectangle().fill(.black.opacity(0.22)).frame(width: geo.size.width * fill)
                    }
                }
                .animation(Motion.quick, value: token == nil)
            }
            .clipShape(Capsule())
            .overlay { if let stands { ring(stands) } }
            .contentShape(Capsule())
            .scaleEffect(isHeld ? 0.98 : 1)
            .animation(Motion.press, value: isHeld)
            .onLongPressGesture(minimumDuration: Self.duration, maximumDistance: 90) {
                guard isHeld else { return }
                action()
            } onPressingChanged: { down in
                if down, token != nil {
                    isHeld = true
                    pressing(true)
                    Haptics.step(enabled: hapticsEnabled)
                    withAnimation(.linear(duration: Self.duration)) { fill = 1 }
                } else if isHeld {
                    release()
                }
            }
            .onChange(of: token == nil) { _, isGone in if isGone, isHeld { release() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
            .accessibilityRespondsToUserInteraction(token != nil)
            .accessibilityAction { if token != nil { action() } }
    }

    private func ring(_ stands: ClosedRange<Date>) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let whole = max(0.1, stands.upperBound.timeIntervalSince(stands.lowerBound))
            let left = min(1, max(0, stands.upperBound.timeIntervalSince(context.date) / whole))
            Capsule().inset(by: 3.5)
                .trim(from: 0, to: left)
                .stroke(Brand.onLilacLine.opacity(0.55), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func release() {
        isHeld = false
        pressing(false)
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
            chrome?.combo = .pick
        } label: {
            HStack(spacing: Layout.Space.m) {
                ComboGlyph(chances: draft.legs.isEmpty ? [0.78, 0.7, 0.6] : draft.legs.prefix(4).map(\.chance))
                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text(draft.legs.isEmpty ? "Build a combo" : "\(ComboWords.picks(draft.legs.count)) in your combo")
                        .font(Typography.bodyMedium)
                        .foregroundStyle(Brand.ink)
                    let estimate = environment.comboDraft.estimate
                    Text(draft.isReady ? "Pays \(Format.multiplier(estimate.multiplier)) \(ComboWords.ifAllRight(draft.legs.count))"
                         : draft.legs.isEmpty ? "Two or more picks, one bigger payout" : "Add one more")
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
    /// Without its tile, on glass.
    var isBare = false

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
        .background(isBare ? .clear : Brand.card, in: RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous))
        .accessibilityHidden(true)
    }
}
