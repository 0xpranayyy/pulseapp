import SwiftUI
import PulseCore

// Picking: the buttons that are picks, the rows that hold them, and the
// line that moves.

// MARK: - One side

/// A side as a button: what it is, what it pays, and its chance. Lilac when
/// it is in the combo.
struct ComboSideButton: View {
    enum Look { case wide, small }

    let side: ComboOffer.Side
    let ladder: ComboLadder?
    let place: ComboDraftStore.Place
    var look: Look = .wide
    var alignment: HorizontalAlignment = .leading
    /// Overrides the label, where the row already says part of it.
    var label: String?
    /// Swaps this pick instead of adding to the combo.
    var choose: ((ComboLeg) -> Void)?

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.oddsFormat) private var format

    var body: some View {
        let store = environment.comboDraft
        let isPicked = side.leg.map { store.draft.contains($0.id) } ?? false
        let pays = side.leg.map { Format.multiplier($0.multiplier) } ?? "Closed"
        // The proxy is only read on a tap, so scrolling costs nothing.
        GeometryReader { geo in
            Button {
                guard let leg = side.leg else { return }
                if let choose { return choose(leg) }
                let frame = geo.frame(in: .global)
                store.tap(leg, in: ladder, at: place, from: CGPoint(x: frame.midX, y: frame.midY),
                          haptics: environment.settings.hapticsEnabled)
            } label: {
                content(isPicked: isPicked, pays: pays)
                    .frame(maxWidth: .infinity, maxHeight: .infinity,
                           alignment: Alignment(horizontal: alignment, vertical: .center))
                    .padding(.horizontal, look == .wide ? Layout.Space.m : Layout.Space.s)
                    .background(isPicked ? Brand.lilacLine : Brand.card)
                    .contentShape(Rectangle())
                    .animation(Motion.quick, value: isPicked)
            }
            .buttonStyle(PressableStyle())
            .disabled(side.leg == nil)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(side.leg?.name ?? side.label), pays \(pays), \(format.format(side.shownChance)) chance")
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            guard let leg = side.leg else { return }
            if let choose { choose(leg) }
            else { store.tap(leg, in: ladder, at: place, haptics: environment.settings.hapticsEnabled) }
        }
    }

    private func content(isPicked: Bool, pays: String) -> some View {
        let ink = isPicked ? Brand.onLilacLine : side.leg == nil ? Brand.inkTertiary : Brand.ink
        let soft = isPicked ? Brand.onLilacLine.opacity(0.78) : Brand.inkSecondary
        return HStack(spacing: Layout.Space.s) {
            if look == .wide, let logo = side.logo, alignment == .leading { crest(logo) }
            VStack(alignment: alignment, spacing: look == .wide ? Layout.Space.xxs : 0) {
                Text(label ?? side.label)
                    .font(look == .wide ? Typography.subheadlineMedium : Typography.caption)
                    .foregroundStyle(look == .wide ? ink : soft)
                    // One word shrinks to fit; it would break mid-word on two lines.
                    .lineLimit(look == .wide && (label ?? side.label).contains(" ") ? 2 : 1)
                    .multilineTextAlignment(alignment == .trailing ? .trailing : alignment == .center ? .center : .leading)
                    .minimumScaleFactor((label ?? side.label).contains(" ") ? 0.85 : 0.65)
                HStack(spacing: Layout.Space.xs) {
                    if look == .wide, alignment == .trailing { chance(soft) }
                    Text(pays)
                        .font(look == .wide ? Typography.button.monospacedDigit() : Typography.probabilitySmall)
                        .foregroundStyle(ink)
                        .contentTransition(.numericText())
                    if look == .wide, alignment != .trailing { chance(soft) }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            if look == .wide, let logo = side.logo, alignment == .trailing { crest(logo) }
        }
    }

    @ViewBuilder private func chance(_ ink: Color) -> some View {
        if side.leg != nil {
            Text(format.format(side.shownChance))
                .font(Typography.caption.monospacedDigit())
                .foregroundStyle(ink)
                .contentTransition(.numericText())
        }
    }

    private func crest(_ url: URL) -> some View {
        RemoteImage(url: url, size: CGSize(width: 28, height: 28), contentMode: .fit) { Color.clear }
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)
    }
}

// MARK: - A row of sides

/// Sides side by side in one rounded shape, as wide as their chances or all
/// the same. The largest text sizes stack them.
struct ComboSides: View {
    let offer: ComboOffer
    let ladder: ComboLadder?
    let place: ComboDraftStore.Place
    var byChance = false
    var look: ComboSideButton.Look = .wide
    var label: ((ComboOffer.Side) -> String)?
    var choose: ((ComboLeg) -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var wide: CGFloat = 66
    @ScaledMetric(relativeTo: .body) private var small: CGFloat = 46

    var body: some View {
        let height = look == .wide ? wide : small
        let stacked = typeSize.isAccessibilitySize
        Group {
            if stacked {
                VStack(spacing: 3) {
                    ForEach(Array(offer.sides.enumerated()), id: \.offset) { _, side in
                        button(side, .leading).frame(height: height)
                    }
                }
            } else {
                GeometryReader { geo in
                    let count = offer.sides.count
                    let shares = byChance ? Self.shares(offer.sides.map(\.shownChance))
                        : Array(repeating: 1 / CGFloat(max(1, count)), count: count)
                    let room = geo.size.width - 3 * CGFloat(count - 1)
                    HStack(spacing: 3) {
                        ForEach(Array(offer.sides.enumerated()), id: \.offset) { index, side in
                            button(side, look == .small ? .center : index == 0 ? .leading : index == count - 1 ? .trailing : .center)
                                .frame(width: max(0, room * shares[index]))
                        }
                    }
                }
                .frame(height: height)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: look == .wide ? Layout.Radius.medium : Layout.Radius.small,
                                    style: .continuous))
    }

    private func button(_ side: ComboOffer.Side, _ alignment: HorizontalAlignment) -> some View {
        ComboSideButton(side: side, ladder: ladder, place: place, look: look, alignment: alignment,
                        label: label?(side), choose: choose)
    }

    /// Chances as widths, none too narrow to read or to tap.
    static func shares(_ chances: [Double]) -> [CGFloat] {
        let least = chances.count > 2 ? 0.29 : 0.37
        let floored = chances.map { max($0, least) }
        // What the floor added comes off the sides that can spare it.
        let extra = floored.reduce(0, +) - 1
        let spare = floored.map { $0 - least }.reduce(0, +)
        guard spare > 0 else { return chances.map { _ in 1 / CGFloat(chances.count) } }
        return floored.map { CGFloat($0 - ($0 - least) / spare * extra) }
    }
}

// MARK: - One question

/// A question and its sides, at whichever line is chosen.
struct ComboLadderRow: View {
    let ladder: ComboLadder
    let place: ComboDraftStore.Place
    /// Shows the slider from the start, for the game's main lines.
    var isOpen = false
    /// The pick being changed, when this sits in its editor.
    var editing: String?
    var choose: ((ComboLeg) -> Void)?

    @Environment(AppEnvironment.self) private var environment
    @State private var index: Int?
    @State private var showsLines = false

    private var current: Int {
        if let index, ladder.offers.indices.contains(index) { return index }
        // Open on the line that is already picked.
        let draft = environment.comboDraft.draft
        let picked = { (leg: ComboLeg) in editing == nil ? draft.contains(leg.id) : leg.id == editing }
        return ladder.offers.firstIndex { $0.legs.contains(where: picked) } ?? ladder.main
    }

    var body: some View {
        if ladder.offers.indices.contains(current) {
            let offer = ladder.offers[current]
            let hasLines = ladder.offers.count > 1
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                HStack(spacing: Layout.Space.s) {
                    Text(ladder.title)
                        .font(Typography.bodyMedium)
                        .foregroundStyle(Brand.ink)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if hasLines, let line = offer.line { lineButton(line) }
                }
                .frame(minHeight: hasLines ? Layout.Size.minimumTapTarget : 0)
                ComboSides(offer: offer, ladder: ladder, place: place, choose: choose)
                if hasLines, isOpen || showsLines { slider(offer) }
            }
            .animation(Motion.standard, value: showsLines)
        }
    }

    private func lineButton(_ line: Double) -> some View {
        Button {
            guard !isOpen else { return }
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
            showsLines.toggle()
        } label: {
            HStack(spacing: Layout.Space.xs) {
                Text(text(line)).contentTransition(.numericText())
                if !isOpen {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(showsLines ? 180 : 0))
                }
            }
            .font(Typography.tabularMedium)
            .foregroundStyle(Brand.inkSecondary)
            .frame(minHeight: Layout.Size.minimumTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Line \(text(line))")
        .accessibilityHint(isOpen ? "" : "Shows the other lines")
    }

    private func slider(_ offer: ComboOffer) -> some View {
        let last = ladder.offers.count - 1
        return HStack(spacing: Layout.Space.m) {
            Text(ladder.offers[0].line.map(text) ?? "")
            Slider(value: Binding(get: { Double(current) }, set: { value in
                let next = min(max(Int(value.rounded()), 0), last)
                guard next != current else { return }
                Haptics.selection(enabled: environment.settings.hapticsEnabled)
                index = next
            }), in: 0...Double(last), step: 1)
            .tint(Brand.lilacLine)
            .accessibilityLabel("\(ladder.title) line")
            .accessibilityValue(offer.line.map(text) ?? "")
            Text(ladder.offers[last].line.map(text) ?? "")
        }
        .font(Typography.caption.monospacedDigit())
        .foregroundStyle(Brand.inkTertiary)
        .transition(.opacity)
    }

    /// A spread runs through zero, so its lines carry their sign: "+26.5".
    private func text(_ line: Double) -> String {
        let runsThroughZero = ladder.offers.contains { ($0.line ?? 0) < 0 }
        return (runsThroughZero && line > 0 ? "+" : "") + Self.plain(line)
    }

    static func plain(_ line: Double) -> String {
        let size = abs(line) == abs(line).rounded() ? String(Int(abs(line))) : String(abs(line))
        return line < 0 ? "−" + size : size
    }
}

// MARK: - A pick on its way

/// Carries a tapped side into the bar as a small lilac chip. Off with
/// Reduce Motion, where the bar's own change is enough.
struct ComboFlightLayer: View {
    let place: ComboDraftStore.Place

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let store = environment.comboDraft
            if let flight = store.flight, flight.place == place, !reduceMotion {
                let origin = geo.frame(in: .global).origin
                let end = store.landing[place]
                    ?? CGPoint(x: origin.x + geo.size.width / 2, y: origin.y + geo.size.height - 60)
                Flyer(text: flight.text,
                      from: CGPoint(x: flight.from.x - origin.x, y: flight.from.y - origin.y),
                      to: CGPoint(x: end.x - origin.x, y: end.y - origin.y)) { store.landed(flight.id) }
                    .id(flight.id)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Flyer: View {
        let text: String
        let from: CGPoint
        let to: CGPoint
        let landed: () -> Void
        @State private var progress: CGFloat = 0

        var body: some View {
            Text(text)
                .font(Typography.buttonSmall.monospacedDigit())
                .foregroundStyle(Brand.onLilacLine)
                .padding(.horizontal, Layout.Space.m)
                .padding(.vertical, Layout.Space.xs)
                .background(Brand.lilacLine, in: Capsule())
                .modifier(Arc(progress: progress, from: from, to: to))
                .onAppear {
                    withAnimation(.timingCurve(0.35, 0, 0.25, 1, duration: 0.42)) { progress = 1 } completion: { landed() }
                }
        }
    }

    /// Up a little, then down into the bar, shrinking as it lands.
    private struct Arc: ViewModifier, Animatable {
        var progress: CGFloat
        let from: CGPoint
        let to: CGPoint
        nonisolated var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }

        func body(content: Content) -> some View {
            let rest = 1 - progress
            let bend = CGPoint(x: (from.x + to.x) / 2, y: min(from.y, to.y) - 36)
            return content
                .scaleEffect(1 - 0.35 * progress)
                .opacity(progress > 0.85 ? Double((1 - progress) / 0.15) : 1)
                .position(x: rest * rest * from.x + 2 * rest * progress * bend.x + progress * progress * to.x,
                          y: rest * rest * from.y + 2 * rest * progress * bend.y + progress * progress * to.y)
        }
    }
}

// MARK: - The bar

/// The combo so far, under everything it can be added to from: what it
/// pays, and the way on.
struct ComboBar: View {
    let place: ComboDraftStore.Place
    let next: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let store = environment.comboDraft
        let draft = store.draft, estimate = store.estimate
        HStack(spacing: Layout.Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Format.multiplier(estimate.multiplier))
                    .font(Typography.title2.monospacedDigit())
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.numericText(value: estimate.multiplier))
                ViewThatFits(in: .horizontal) {
                    Text(note(draft, estimate))
                    Text(draft.isReady ? money(estimate) : "Add one more")
                }
                .font(Typography.footnote.monospacedDigit())
                .foregroundStyle(Brand.inkSecondary)
                .contentTransition(.numericText())
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .phaseAnimator([1.0, 1.05, 1.0], trigger: draft.legs.count) { view, scale in
                view.scaleEffect(reduceMotion ? 1 : scale, anchor: .leading)
            } animation: { _ in .snappy(duration: 0.18) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(draft.isReady
                ? "\(ComboWords.picks(draft.legs.count)), pays \(Format.multiplier(estimate.multiplier)), \(Format.currency(estimate.dollars)) becomes about \(Format.currency(estimate.payout))"
                : "1 pick, add one more")
            Button("Continue") {
                Haptics.selection(enabled: environment.settings.hapticsEnabled)
                next()
            }
            .buttonStyle(.prominent(Brand.lilacLine, ink: Brand.onLilacLine, height: 48, fullWidth: false,
                                    font: Typography.buttonSmall))
            .disabled(!draft.isReady)
            .accessibilityIdentifier("combo.continue")
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.leading, Layout.Space.xl)
        .padding(.trailing, Layout.Space.s)
        .padding(.vertical, Layout.Space.s)
        // Enough of the page's own colour that text sliding under it never
        // tangles with the figures.
        .glassEffect(.regular.tint(Brand.canvas.opacity(0.72)), in: .capsule)
        .onGeometryChange(for: CGPoint.self) { geo in
            let frame = geo.frame(in: .global)
            return CGPoint(x: frame.minX + 64, y: frame.midY)
        } action: { store.landing[place] = $0 }
        .onDisappear { store.landing[place] = nil }
        .animation(Motion.value, value: estimate.multiplier)
    }

    private func note(_ draft: ComboDraft, _ estimate: ComboEstimate) -> String {
        draft.isReady ? "\(ComboWords.picks(draft.legs.count)) · \(money(estimate))" : "1 pick · add one more"
    }

    private func money(_ estimate: ComboEstimate) -> String {
        "\(ComboWords.money(estimate.dollars)) → \(ComboWords.money(estimate.payout))"
    }
}

// MARK: - When two picks can't both happen

extension View {
    /// Asks what to keep when a pick tapped here rules another out.
    func comboConflicts(_ place: ComboDraftStore.Place) -> some View { modifier(ComboConflicts(place: place)) }
}

private struct ComboConflicts: ViewModifier {
    let place: ComboDraftStore.Place
    @Environment(AppEnvironment.self) private var environment

    func body(content: Content) -> some View {
        let store = environment.comboDraft
        content.sheet(item: Binding(get: { store.clash.flatMap { $0.place == place ? $0 : nil } },
                                    set: { if $0 == nil { store.clash = nil } })) { ComboConflictSheet(clash: $0) }
    }
}

struct ComboConflictSheet: View {
    let clash: ComboDraftStore.Clash

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var height: CGFloat = 400

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    Text(clash.others.count == 1 ? "These can’t both happen" : "These can’t all happen")
                        .font(Typography.title2)
                        .foregroundStyle(Brand.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("A combo only pays when every pick is right.")
                        .font(Typography.callout)
                        .foregroundStyle(Brand.inkSecondary)
                }
                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    group("In your combo", clash.others, isNew: false)
                    group("New pick", [clash.leg], isNew: true)
                }
                VStack(spacing: Layout.Space.s) {
                    Button("Replace \(ComboWords.picks(clash.others.count))") {
                        Haptics.toggle(true, enabled: environment.settings.hapticsEnabled)
                        withAnimation(Motion.standard) { environment.comboDraft.resolve(clash) }
                    }
                    .buttonStyle(.prominent(Brand.lilacLine, ink: Brand.onLilacLine, height: 56))
                    Button("Keep current") { dismiss() }
                        .buttonStyle(.prominent(Brand.cardSunken, ink: Brand.ink, height: 56))
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.xxl)
            .padding(.bottom, Layout.Space.l)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Brand.canvas)
    }

    private func group(_ title: String, _ legs: [ComboLeg], isNew: Bool) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            Text(title).font(Typography.footnote).foregroundStyle(Brand.inkTertiary)
            ForEach(legs) { leg in
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.xs))
                    : AnyLayout(HStackLayout(spacing: Layout.Space.m))
                layout {
                    VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                        Text(leg.name).font(Typography.bodyMedium).foregroundStyle(Brand.ink)
                        let detail = ComboWords.detail(leg)
                        if !detail.isEmpty {
                            Text(detail).font(Typography.footnote).foregroundStyle(Brand.inkSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Format.multiplier(leg.multiplier))
                        .font(Typography.probability)
                        .foregroundStyle(Brand.ink)
                }
                .padding(.leading, Layout.Space.m)
                .overlay(alignment: .leading) {
                    Capsule().fill(isNew ? Brand.lilacLine : Brand.inkTertiary).frame(width: 3)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
