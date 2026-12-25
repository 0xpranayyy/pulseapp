import SwiftUI
import PulseCore

/// Building and buying a combo: pick, look at what's left of your chance,
/// get a live price.
struct ComboFlow: View {
    enum Step: Hashable { case review, price(ComboTicket.Request) }

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step] = []
    @State private var games: SportsFeedModel?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let games {
                    ComboPickView(model: games) { path.append(.review) }
                } else {
                    Color.clear
                }
            }
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle("New combo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .review: ComboReviewView { path.append(.price(.buy(legs: $0, dollars: $1))) }
                case .price(let request): ComboPriceView(request: request) { dismiss() }
                }
            }
        }
        .task {
            if games == nil { games = SportsFeedModel(gamma: environment.gamma, clob: environment.clob) }
            await environment.session.refreshRegion()
        }
        .task {
            // The picks follow the order book while the flow is open.
            while !Task.isCancelled {
                await environment.comboDraft.refreshPrices(clob: environment.clob)
                try? await Task.sleep(for: .seconds(10))
            }
        }
        #if DEBUG
        .onChange(of: games?.state == .loaded) { _, ready in
            guard ready, ScreenshotRoute.opensCombo, environment.comboDraft.draft.legs.isEmpty, let games else { return }
            for event in (games.live + games.upcoming).prefix(6) {
                guard environment.comboDraft.draft.legs.count < 3,
                      let best = event.comboSides.compactMap(\.leg).max(by: { $0.chance < $1.chance }) else { continue }
                environment.comboDraft.toggle(best)
            }
            let legs = environment.comboDraft.draft.legs
            switch ScreenshotRoute.current {
            case "combo-review": path = [.review]
            case "combo-price", "combo-done", "combo-failed": path = [.review, .price(.buy(legs: legs, dollars: 10))]
            default: break
            }
        }
        #endif
    }
}

// MARK: - Picking

extension Event {
    struct ComboSide {
        let side: GameSide
        let leg: ComboLeg?
    }

    /// Each side of a game with the pick it makes, nil when closed to combos.
    var comboSides: [ComboSide] {
        gameSides.map { ComboSide(side: $0, leg: ComboLeg(event: self, market: $0.market,
                                                          outcomeIndex: $0.buysFirstOutcome ? 0 : 1)) }
    }
}

struct ComboPickView: View {
    let model: SportsFeedModel
    let review: () -> Void

    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        TopicPage(model: model, reloadTicks: 3, emptyTitle: "No games to pick from",
                  emptyMessage: "Games show here two days before they start. You can also add picks from any market’s page.") {
            if model.sports.count > 1 {
                ChipRow(items: [.init(family: nil, title: "All sports")]
                            + model.sports.map { .init(family: $0, title: $0.title) },
                        selection: model.family) { family in
                    Haptics.selection(enabled: environment.settings.hapticsEnabled)
                    withAnimation(Motion.quick) { model.family = family }
                }
                .padding(.vertical, -Layout.Space.s)
            }
            let playing = open(model.live), days = HomeFeed.fixtures(open(model.upcoming))
            if playing.isEmpty && days.isEmpty {
                StateView(icon: "tray", title: "No games to pick from",
                          message: "None of these games take combos right now. Try another sport.", mood: .zzz)
                    .frame(maxWidth: .infinity)
            }
            if !playing.isEmpty { section("Live now", playing) }
            ForEach(days) { day in
                section(day.games.first?.gameStart.map(MatchFace.day) ?? "Soon", day.games)
            }
        }
        .safeAreaBar(edge: .bottom) { tray }
        .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
    }

    private func open(_ games: [Event]) -> [Event] {
        model.games(games).filter { $0.comboSides.contains { $0.leg != nil } }
    }

    private func section(_ title: String, _ games: [Event]) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            TopicHeading(title: title)
            LazyVStack(spacing: Layout.Space.l) {
                ForEach(games) { ComboGameRow(event: $0) }
            }
            .padding(.horizontal, Layout.gutter)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var tray: some View {
        let draft = environment.comboDraft.draft
        if !draft.legs.isEmpty {
            HStack(spacing: Layout.Space.m) {
                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text(ComboWords.picks(draft.legs.count))
                        .font(Typography.bodyMedium)
                        .foregroundStyle(Brand.ink)
                    Text(draft.isReady ? "\(ComboWords.allRight(draft.legs.count)): \(ComboWords.about(draft.chance))"
                         : "Add one more")
                        .font(Typography.footnote.monospacedDigit())
                        .foregroundStyle(Brand.inkSecondary)
                        .contentTransition(.numericText())
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Button("See combo", action: review)
                    .buttonStyle(.prominent(Brand.lilacLine, ink: Brand.onLilacLine, height: 48, fullWidth: false,
                                            font: Typography.buttonSmall))
                    .disabled(!draft.isReady)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.leading, Layout.Space.xl)
            .padding(.trailing, Layout.Space.s)
            .padding(.vertical, Layout.Space.s)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, Layout.Space.l)
            .padding(.bottom, Layout.Space.s)
            .frame(maxWidth: 560)
            .animation(Motion.quick, value: draft.legs.count)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// One game: its sides as wide as their chances. The picked one is lilac.
struct ComboGameRow: View {
    let event: Event

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.oddsFormat) private var format
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 58

    var body: some View {
        let sides = event.comboSides
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            Text(caption)
                .font(Typography.footnote.monospacedDigit())
                .foregroundStyle(Brand.inkTertiary)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            if typeSize.isAccessibilitySize {
                VStack(spacing: 4) {
                    ForEach(sides, id: \.side.label) { side($0, .leading).frame(minHeight: height) }
                }
                .clipShape(RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous))
            } else {
                GeometryReader { geo in
                    let shares = Self.shares(sides.map(\.side.probability))
                    let room = geo.size.width - 4 * CGFloat(sides.count - 1)
                    HStack(spacing: 4) {
                        ForEach(Array(sides.enumerated()), id: \.offset) { index, item in
                            side(item, index == 0 ? .leading : index == sides.count - 1 ? .trailing : .center)
                                .frame(width: max(0, room * shares[index]))
                        }
                    }
                }
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous))
            }
        }
    }

    /// Chances as widths, none too narrow to read or to tap.
    static func shares(_ chances: [Double]) -> [CGFloat] {
        let least = chances.count > 2 ? 0.27 : 0.3
        let floored = chances.map { max($0, least) }
        // What the floor added comes off the sides that can spare it.
        let extra = floored.reduce(0, +) - 1
        let spare = floored.map { $0 - least }.reduce(0, +)
        guard spare > 0 else { return chances.map { _ in 1 / CGFloat(chances.count) } }
        return floored.map { CGFloat($0 - ($0 - least) / spare * extra) }
    }

    private var caption: String {
        guard let face = MatchFace(event: event) else { return event.displayTitle }
        let league = environment.leagues.short(face)
        return [league, face.isLive ? "Live" : nil, face.headline, face.isLive ? face.caption : nil]
            .compactMap(\.self).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .joined(separator: " · ")
    }

    private func side(_ item: Event.ComboSide, _ alignment: HorizontalAlignment) -> some View {
        let store = environment.comboDraft
        let isPicked = item.leg.map { store.draft.contains($0.id) } ?? false
        let odds = format.format(item.side.probability)
        return Button {
            guard let leg = item.leg else { return }
            let change = store.toggle(leg)
            if change == .full { Haptics.reject(enabled: environment.settings.hapticsEnabled) }
            else { Haptics.toggle(change != .removed, enabled: environment.settings.hapticsEnabled) }
        } label: {
            VStack(alignment: alignment, spacing: 0) {
                HStack(spacing: Layout.Space.xs) {
                    if isPicked { Image(systemName: "checkmark").font(Typography.captionMedium) }
                    Text(item.side.label).font(Typography.subheadlineMedium).minimumScaleFactor(0.75)
                }
                Text(odds).font(Typography.button.monospacedDigit())
                    .contentTransition(.numericText())
            }
            .lineLimit(1)
            .foregroundStyle(isPicked ? Brand.onLilacLine : item.leg == nil ? Brand.inkTertiary : Brand.ink)
            .padding(.horizontal, Layout.Space.m)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
            .background(isPicked ? Brand.lilacLine : Brand.card)
            .contentShape(Rectangle())
            .animation(Motion.quick, value: isPicked)
        }
        .buttonStyle(PressableStyle())
        .disabled(item.leg == nil)
        .accessibilityLabel("\(item.leg?.name ?? item.side.label), \(odds)")
        .accessibilityAddTraits(isPicked ? [.isSelected] : [])
    }
}

// MARK: - Your combo

/// The picks and what is left of the chance after each, then what it costs
/// and pays, near enough. The exact price comes next.
struct ComboReviewView: View {
    let price: ([ComboLeg], Double) -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var isEditing = false
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable { case amount, signIn, deposit; var id: String { rawValue } }

    var body: some View {
        let store = environment.comboDraft
        let draft = store.draft
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                ComboCascade(legs: draft.legs, remove: isEditing ? { id in
                    Haptics.toggle(false, enabled: environment.settings.hapticsEnabled)
                    withAnimation(Motion.standard) { store.remove(id) }
                } : nil)

                if draft.isReady { figures(draft, dollars: store.dollars) }
                else {
                    InlineNotice(message: "A combo needs at least two picks.", kind: .info,
                                 actionTitle: "Add a pick") { dismiss() }
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.vertical, Layout.Space.l)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Brand.canvas.ignoresSafeArea())
        .safeAreaBar(edge: .bottom) { action(draft, dollars: store.dollars) }
        .navigationTitle("Your combo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isEditing ? "Done" : "Edit") { withAnimation(Motion.quick) { isEditing.toggle() } }
                    .disabled(draft.legs.isEmpty)
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .amount:
                ComboAmountSheet().presentationDetents([.height(520), .large]).presentationDragIndicator(.visible)
            case .signIn: SignInView()
            case .deposit:
                if let address = environment.session.address { DepositSheet(address: address) }
            }
        }
    }

    @ViewBuilder private func figures(_ draft: ComboDraft, dollars: Double) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xs) {
            GeometryReader { geo in
                Capsule().fill(Brand.lilacLine).frame(width: max(5, geo.size.width * draft.chance))
                    .animation(Motion.value, value: draft.chance)
            }
            .frame(height: 5)
            .accessibilityHidden(true)
            Text(ComboWords.allRight(draft.legs.count))
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
                .padding(.top, Layout.Space.s)
            Text(ComboWords.about(draft.chance))
                .font(Typography.probabilityHero)
                .tracking(Typography.heroTracking)
                .foregroundStyle(Brand.ink)
                .contentTransition(.numericText())
                .animation(Motion.value, value: draft.chance)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .combine)

        VStack(spacing: 0) {
            Button { sheet = .amount } label: {
                HStack(spacing: Layout.Space.s) {
                    ComboLine(name: "You pay", value: Format.currency(dollars))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                }
                .frame(minHeight: Layout.Size.minimumTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint("Changes the amount")
            DottedRule()
            if let payout = draft.roughPayout(dollars) {
                ComboLine(name: "Pays \(ComboWords.ifAllRight(draft.legs.count))",
                          value: ComboWords.about(dollars: payout), tint: Brand.yesInk)
                    .frame(minHeight: Layout.Size.minimumTapTarget)
                DottedRule()
            }
            ComboLine(name: "If any one is wrong", value: "−" + Format.currency(dollars), tint: Brand.noInk)
                .frame(minHeight: Layout.Size.minimumTapTarget)
        }

        Text(draft.sharesAGame
             ? "One wrong pick loses the whole \(Format.currency(dollars)). Picks from the same game affect each other, so the live price can be quite different."
             : "One wrong pick loses the whole \(Format.currency(dollars)). The exact price comes from traders, live.")
            .font(Typography.footnote)
            .foregroundStyle(Brand.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: What stands in the way

    @ViewBuilder private func action(_ draft: ComboDraft, dollars: Double) -> some View {
        let session = environment.session
        VStack(spacing: Layout.Space.s) {
            if session.regionBlocked {
                note(session.region?.notice ?? "Trading isn’t available here.")
                button("Trading isn’t available here", enabled: false) {}
            } else if session.isSettingUp {
                note("One-time setup in progress. This takes under a minute.")
                button("Setting up your wallet", enabled: false) {}
            } else if session.account == nil {
                button("Sign in to trade") { sheet = .signIn }
            } else if !session.canTrade {
                note(session.lastError ?? "Finish setup from Account, then come back.")
                button("Your wallet isn’t ready yet", enabled: false) {}
            } else if session.account?.type == .eoa {
                note(ComboProblem.unsupportedWallet.message)
                button("Get a live price", enabled: false) {}
            } else if let cash = session.availableBalance, cash < dollars {
                note("You have \(Format.currency(cash)). Lower the amount or add money.")
                button("Add money") { sheet = .deposit }
            } else {
                button("Get a live price", enabled: draft.isReady && !isEditing) { price(draft.legs, dollars) }
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .padding(.bottom, Layout.Space.m)
        .frame(maxWidth: 560)
    }

    private func button(_ title: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(title) {
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
            action()
        }
        .buttonStyle(.prominent(Brand.lilacLine, ink: Brand.onLilacLine, height: 56))
        .disabled(!enabled)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Typography.footnote)
            .foregroundStyle(Brand.inkSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Amount

private struct ComboAmountSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var amount: Double { Double(text) ?? 0 }

    var body: some View {
        ScrollView {
            VStack(spacing: Layout.Space.l) {
                VStack(spacing: Layout.Space.xs) {
                    Text("You pay").font(Typography.footnote).foregroundStyle(Brand.inkTertiary)
                    Text("$\(text.isEmpty ? "0" : text)")
                        .font(TradeSheet.amountFont(characters: text.count + 1))
                        .tracking(Typography.heroTracking)
                        .foregroundStyle(text.isEmpty ? Brand.inkTertiary : Brand.ink)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if let cash = environment.session.availableBalance {
                        Text("\(Format.currency(cash)) available")
                            .font(Typography.footnote.monospacedDigit())
                            .foregroundStyle(amount > cash ? Brand.noInk : Brand.inkTertiary)
                    }
                }
                .accessibilityElement(children: .combine)
                HStack(spacing: Layout.Space.s) {
                    ForEach([5, 10, 25, 50], id: \.self) { value in
                        FilterChip(title: "$\(value)", isSelected: amount == Double(value)) { text = String(value) }
                    }
                }
                AmountKeypad(text: $text, haptics: environment.settings.hapticsEnabled)
                Button("Done") {
                    environment.comboDraft.dollars = amount
                    dismiss()
                }
                .buttonStyle(.primary)
                .disabled(amount < 1)
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.xl)
            .padding(.bottom, Layout.Space.l)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Brand.canvas.ignoresSafeArea())
        .onAppear {
            let value = environment.comboDraft.dollars
            text = value == value.rounded() ? String(Int(value)) : String(format: "%.2f", value)
        }
    }
}
