#if PERPS
import SwiftUI
import PulseCore

/// Opening a position. Everything that can go wrong is on the screen before
/// the button: how far the price can move, and the most that can be lost.
struct PerpTicketView: View {
    let id: Int
    @State var side: PerpSide
    /// Opens the position that was just made, to set the stop it's missing.
    var manage: () -> Void = {}

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var amount = "50"
    @State private var leverage = PerpPlan.startingLeverage
    @State private var stop: Double? = PerpPlan.startingStop
    @State private var take: Double?
    @State private var isTyping = false
    @State private var isHeld = false
    @State private var frozenPrice: Double?
    @State private var failure: PerpFailure?
    @State private var regionProblem: String?
    @State private var showsMoney = false
    @State private var opened: PerpOpened?

    private var store: PerpsStore { environment.perps }
    private var account: PerpsAccountStore { environment.perpsAccount }
    private var haptics: Bool { environment.settings.hapticsEnabled }

    var body: some View {
        NavigationStack {
            Group {
                if let opened, let market = store[id]?.market {
                    PerpOpenedView(opened: opened, market: market) { opened.isStopOn ? dismiss() : manage() }
                        .transition(.opacity)
                } else if let live = store[id] {
                    Observing { form(live.market) }
                }
            }
            .background(Brand.canvas.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
                ToolbarItem(placement: .principal) {
                    if opened == nil { Observing { PerpLiveDot(isLive: store.isLive) } }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(account.isWorking)
        .sheet(isPresented: $showsMoney) { PerpMoneyView(direction: .into, suggested: shortfall) }
        .task { try? await account.readFee() }
        .task { regionProblem = await account.regionProblem() }
        .onAppear {
            // Never more than is there to spend, when that's known.
            if account.isReady, account.available >= 5, account.available < 50 { amount = String(Int(account.available * 0.95)) }
            #if DEBUG
            if ScreenshotRoute.is("perp-keypad") { isTyping = true }
            if ScreenshotRoute.is("perp-risky") { leverage = 20; stop = nil }
            #endif
        }
    }

    private func makePlan(_ market: PerpMarket) -> PerpPlan {
        PerpPlan(instrument: market.instrument, side: side, money: Double(amount) ?? 0, leverage: leverage,
                 // Held still while the button is, so nothing changes under it.
                 price: isHeld ? frozenPrice ?? market.price : market.price, stopAtLoss: stop, takeAtGain: take,
                 feeRate: account.feeRate)
    }

    /// Dollars missing in Perps for this position and its fee.
    private var shortfall: Double {
        guard let market = store[id]?.market else { return 0 }
        let plan = makePlan(market)
        return max(0, plan.money + plan.openingFee - account.available)
    }

    // MARK: The form

    private func form(_ market: PerpMarket) -> some View {
        let plan = makePlan(market)
        return ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                title(market)
                sides
                money(plan, market)
                if !isTyping {
                    leveragePicker(plan, market)
                    PerpRiskPicture(plan: plan, market: market)
                    results(plan)
                    exits(plan, market)
                    Text("Your position opens within 0.5% of the price shown, or not at all. A stop loss closes at the best price available once it’s reached. In a fast market that can be worse than the price shown.")
                        .font(Typography.caption).foregroundStyle(Brand.inkTertiary).lineSpacing(2)
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.bottom, Layout.Space.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
        // Screenshot route: the figures and exits further down.
        .defaultScrollAnchor(ScreenshotRoute.is("perp-fee") ? .bottom : .top, for: .initialOffset)
        .safeAreaBar(edge: .bottom) { footer(plan, market) }
        .animation(Motion.standard, value: isTyping)
        .animation(Motion.standard, value: failure)
    }

    private func title(_ market: PerpMarket) -> some View {
        HStack(spacing: Layout.Space.m) {
            PerpTile(base: market.instrument.base, category: market.category, size: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text(market.name).font(Typography.bodyMedium).foregroundStyle(Brand.ink)
                let price = Text(market.priceText).font(Typography.tabularMedium).foregroundStyle(Brand.inkSecondary)
                    .contentTransition(.numericText(value: market.price))
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Layout.Space.s) { price; PerpChange(change: market.change) }
                    VStack(alignment: .leading, spacing: 0) { price; PerpChange(change: market.change) }
                }
            }
        }
        .animation(Motion.value, value: market.price)
        .accessibilityElement(children: .combine)
    }

    private var sides: some View {
        HStack(spacing: Layout.Space.xs) {
            sideButton(.long, "Long", "Earns if it rises")
            sideButton(.short, "Short", "Earns if it falls")
        }
        .padding(4)
        .background(Brand.card, in: .rect(cornerRadius: Layout.Radius.medium))
    }

    private func sideButton(_ value: PerpSide, _ title: String, _ note: String) -> some View {
        let isOn = side == value
        return Button {
            guard !isOn else { return }
            Haptics.selection(enabled: haptics)
            withAnimation(Motion.quick) { side = value; failure = nil }
        } label: {
            VStack(spacing: 0) {
                Text(title).font(Typography.button)
                    .foregroundStyle(isOn ? (value == .long ? Brand.yesInk : Brand.noInk) : Brand.inkSecondary)
                if !typeSize.isAccessibilitySize {
                    Text(note).font(Typography.caption).foregroundStyle(isOn ? Brand.ink : Brand.inkTertiary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(isOn ? (value == .long ? Brand.yesTint : Brand.noTint) : .clear, in: .rect(cornerRadius: Layout.Radius.medium - 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(title). \(note)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func money(_ plan: PerpPlan, _ market: PerpMarket) -> some View {
        VStack(spacing: Layout.Space.s) {
            Button {
                Haptics.selection(enabled: haptics)
                isTyping.toggle()
            } label: {
                Text("$\(amount.isEmpty ? "0" : amount)")
                    .font(Typography.amountHero)
                    .tracking(Typography.heroTracking)
                    .foregroundStyle(amount.isEmpty ? Brand.inkTertiary : Brand.ink)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("You put in \(amount.isEmpty ? "nothing" : "$\(amount)")")
            .accessibilityHint("Changes the amount")
            Text(plan.controls > 0 ? "Moves like \(Format.currency(plan.controls)) of \(market.name)" : "How much to put in")
                .font(Typography.subheadline)
                .foregroundStyle(Brand.inkSecondary)
                .contentTransition(.numericText())
                .multilineTextAlignment(.center)
            HStack(spacing: Layout.Space.xs) {
                ForEach([25, 50, 100, 250], id: \.self) { value in
                    FilterChip(title: "$\(value)", isSelected: amount == String(value)) { set(String(value)) }
                }
            }
            .padding(.top, Layout.Space.xs)
        }
        .animation(Motion.value, value: amount)
        .animation(Motion.value, value: leverage)
    }

    private func set(_ value: String) {
        Haptics.selection(enabled: haptics)
        amount = value
        failure = nil
    }

    private func leveragePicker(_ plan: PerpPlan, _ market: PerpMarket) -> some View {
        let highest = min(market.instrument.maxLeverage, market.instrument.maxLeverage(forNotional: plan.controls))
        return VStack(alignment: .leading, spacing: Layout.Space.m) {
            row("Leverage", "\(leverage)×")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Layout.Space.xs) {
                    ForEach(PerpPlan.leverageSteps(upTo: highest), id: \.self) { step in
                        FilterChip(title: "\(step)×", isSelected: leverage == step) {
                            Haptics.selection(enabled: haptics)
                            withAnimation(Motion.value) { leverage = step; failure = nil }
                        }
                    }
                }
            }
            .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
            .padding(.horizontal, -Layout.gutter)
            if leverage > 5, let room = plan.roomBeforeClose {
                InlineNotice(message: "At \(leverage)×, a \(Self.percent(room)) \(side == .long ? "fall" : "rise") closes this and you lose what you put in.", kind: .caution)
            }
        }
    }

    private func results(_ plan: PerpPlan) -> some View {
        let word = side == .long ? ("rises", "falls") : ("falls", "rises")
        let gain = plan.profit(ifPriceMoves: side.sign * 0.05), loss = plan.profit(ifPriceMoves: -side.sign * 0.05)
        let stopLoss = plan.stopPrice.map { -plan.profit(at: $0) }
        return VStack(spacing: 0) {
            PerpFact("If it \(word.0) 5%", Format.currency(gain, showSign: true), colour: Brand.yesInk)
            DottedRule()
            // With a stop nearer than 5%, the stop is what happens.
            PerpFact("If it \(word.1) 5%", Format.currency(max(loss, -(stopLoss ?? .infinity)), showSign: true), colour: Brand.noInk)
            DottedRule()
            PerpFact(stopLoss == nil ? "Most you can lose" : "Lost if your stop is hit", Format.currency(stopLoss ?? plan.money),
                     note: stopLoss == nil ? "Everything you put in" : "At most \(Format.currency(plan.money))")
            DottedRule()
            PerpFact("Fee to open", Format.currency(plan.openingFee), note: account.pulseFee.map {
                "\(Format.currency(plan.controls * PerpPlan.standardFeeRate)) to Polymarket, \(Format.currency(plan.controls * $0.rate)) to Pulse"
            })
        }
    }

    private func exits(_ plan: PerpPlan, _ market: PerpMarket) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            VStack(alignment: .leading, spacing: Layout.Space.m) {
                row("Stop loss", plan.stopPrice.map { "Closes at \(market.text(for: $0))" } ?? "Off")
                chips([0.25, 0.5, 0.75, nil], selected: stop, title: { $0.map { "Lose \(Self.percent($0))" } ?? "Off" }) { stop = $0 }
                if stop == nil {
                    InlineNotice(message: "Nothing gets you out early. If it moves too far against you, you lose everything you put in.", kind: .caution)
                } else if plan.problem == .stopTooFar {
                    InlineNotice(message: "At \(leverage)× this is past the point where Polymarket closes it. Pick a smaller loss or less leverage.", kind: .caution)
                }
            }
            VStack(alignment: .leading, spacing: Layout.Space.m) {
                row("Take profit", plan.takePrice.map { "Closes at \(market.text(for: $0))" } ?? "Off")
                chips([nil, 0.5, 1, 2], selected: take, title: { $0.map { "Gain \(Self.percent($0))" } ?? "Off" }) { take = $0 }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Typography.bodyMedium).foregroundStyle(Brand.ink)
            Spacer(minLength: Layout.Space.s)
            Text(value).font(Typography.tabularMedium).foregroundStyle(Brand.inkSecondary).contentTransition(.numericText())
        }
        .accessibilityElement(children: .combine)
    }

    private func chips(_ values: [Double?], selected: Double?, title: @escaping (Double?) -> String,
                       pick: @escaping (Double?) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Layout.Space.xs) {
                ForEach(values, id: \.self) { value in
                    FilterChip(title: title(value), isSelected: selected == value) {
                        Haptics.selection(enabled: haptics)
                        withAnimation(Motion.quick) { pick(value); failure = nil }
                    }
                }
            }
        }
        .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
        .padding(.horizontal, -Layout.gutter)
    }

    /// "0.1%", "0.05%".
    static func rate(_ share: Double) -> String {
        "\((share * 100).formatted(.number.precision(.fractionLength(0...3))))%"
    }

    static func percent(_ share: Double) -> String {
        let value = share * 100
        return value < 10 && abs(value - value.rounded()) > 0.05 ? String(format: "%.1f%%", value) : "\(value.whole)%"
    }

    // MARK: The button

    @ViewBuilder
    private func footer(_ plan: PerpPlan, _ market: PerpMarket) -> some View {
        VStack(spacing: Layout.Space.m) {
            if let failure {
                InlineNotice(message: "\(failure.title). \(failure.message)", kind: .error)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if isTyping {
                AmountKeypad(text: $amount, haptics: haptics)
                Button("Done") { isTyping = false }.buttonStyle(.primary)
            } else {
                action(plan, market)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, Layout.gutter)
        .padding(.vertical, Layout.Space.s)
    }

    @ViewBuilder
    private func action(_ plan: PerpPlan, _ market: PerpMarket) -> some View {
        if let regionProblem {
            InlineNotice(message: regionProblem, kind: .info)
        } else if account.phase == .unsupported {
            InlineNotice(message: "This is an older Polymarket account type, which can’t hold perps in Pulse.", kind: .info)
        } else if case .failed(let problem) = account.phase {
            InlineNotice(message: "Your perps balance didn’t load. \(problem.message)", actionTitle: "Retry") { Task { await account.refresh() } }
        } else if account.phase == .off(hasAccount: true) || account.phase == .loading {
            // Money is already there. Read it before asking for more.
            Button("Show my Perps balance") {
                Task {
                    do { try await account.connect() } catch { failure = PerpFailure(error) }
                }
            }
            .buttonStyle(.primary)
            .buttonLoading(account.phase == .loading)
            .disabled(account.phase == .loading)
        } else if let reason = problemText(plan) {
            Text(reason).font(Typography.subheadlineMedium).foregroundStyle(Brand.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 56)
        } else if !account.isStale() || !account.isReady, shortfall > 0.005 {
            Button("Move money to Perps") { showsMoney = true }.buttonStyle(.primary)
            Text(account.isReady ? "You have \(Format.currency(account.available)) there. This needs \(Format.currency(plan.money + plan.openingFee))."
                 : "Perps uses its own balance, apart from your predictions.")
                .font(Typography.caption).foregroundStyle(Brand.inkSecondary)
        } else {
            HoldButton(title: account.isWorking ? "Opening" : "Hold to go \(side.rawValue)",
                       token: store.isLive && !account.isWorking ? "open" : nil, hapticsEnabled: haptics,
                       pressing: { down in
                           frozenPrice = down ? market.price : frozenPrice
                           isHeld = down
                       }) { open(plan) }
            Text(store.isLive ? terms(plan) : "Waiting for live prices")
                .font(Typography.caption).foregroundStyle(Brand.inkSecondary)
                .multilineTextAlignment(.center)
        }
    }

    /// What holding the button agrees to, right under it.
    private func terms(_ plan: PerpPlan) -> String {
        let risk = "Up to \(Format.currency(plan.money)) at risk, plus \(Format.currency(plan.openingFee)) in fees."
        guard let fee = account.pulseFee else { return risk }
        return risk + "\nYou agree to Pulse’s \(Self.rate(fee.rate)) fee to open and to close."
    }

    private func problemText(_ plan: PerpPlan) -> String? {
        switch plan.problem {
        case nil: nil
        case .noAmount: "Enter an amount"
        case .tooSmall(let minimum): "Put in at least \(Format.currency(minimum)) at \(leverage)×"
        case .tooLarge(let maximum): "The most here is \(Format.currency(maximum)) at \(leverage)×"
        case .tooMuchLeverage(let highest): "At this size the most is \(highest)×"
        case .stopTooFar: "Your stop is too far away for \(leverage)×"
        }
    }

    private func open(_ plan: PerpPlan) {
        isHeld = false
        failure = nil
        Task {
            do {
                let result = try await account.open(plan)
                if result.isStopOn { Haptics.success(enabled: haptics) } else { Haptics.warning(enabled: haptics) }
                withAnimation(Motion.standard) { opened = result }
            } catch {
                failure = PerpFailure(error)
                if failure != nil { Haptics.error(enabled: haptics) }
            }
        }
    }
}

// MARK: - The risk, drawn

/// The price now, and how far away the stop and the forced close are, on one
/// line. The dead end is on the side the price has to go to reach it.
struct PerpRiskPicture: View {
    let plan: PerpPlan
    let market: PerpMarket

    var body: some View {
        let forced = plan.liquidationPrice, room = plan.roomBeforeClose
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Text(room.map { "\(PerpTicketView.percent($0)) \(plan.side == .long ? "fall" : "rise") to forced close" } ?? "Can’t be closed by force")
                    .font(Typography.bodyMedium).foregroundStyle(Brand.ink)
                    .contentTransition(.numericText())
                Spacer(minLength: 0)
            }
            GeometryReader { geo in
                let width = geo.size.width, now = width - 9
                // The track is the room itself, so its length means nothing;
                // the stop's place along it does.
                let stop = stopShare.map { now * (1 - $0) + 9 * $0 }
                ZStack(alignment: .leading) {
                    Capsule().fill(Brand.noInk.opacity(0.85)).frame(width: max(8, (stop ?? 26) - 2), height: 8)
                    Capsule().fill(Brand.lilacLine).frame(width: max(0, now - (stop ?? 28)), height: 8)
                        .offset(x: stop.map { $0 + 2 } ?? 28)
                    if let stop {
                        RoundedRectangle(cornerRadius: 1.5).fill(Brand.ink).frame(width: 3, height: 22).offset(x: stop - 1.5)
                    }
                    Circle().fill(Brand.ink).frame(width: 18, height: 18).offset(x: width - 18)
                }
                // The full width, so a short's mirror image stays on the card.
                .frame(width: width, height: 22, alignment: .leading)
                .scaleEffect(x: plan.side == .long ? 1 : -1)
            }
            .frame(height: 22)
            HStack(alignment: .top) {
                let marks = [mark("Forced close", forced, Brand.noInk), mark("Your stop", plan.stopPrice, Brand.ink), mark("Now", plan.price, Brand.ink)]
                ForEach(Array((plan.side == .long ? marks : marks.reversed()).enumerated()), id: \.offset) { index, item in
                    item.frame(maxWidth: .infinity, alignment: index == 0 ? .leading : index == 1 ? .center : .trailing)
                }
            }
        }
        .padding(Layout.Space.l)
        .background(Brand.card, in: .rect(cornerRadius: Layout.Radius.medium))
        .animation(Motion.value, value: plan.leverage)
        .animation(Motion.value, value: plan.stopAtLoss)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    /// How far along the room the stop sits, 0 at the price now.
    private var stopShare: Double? {
        guard plan.stopWorks, let stop = plan.stopPrice else { return nil }
        guard let forced = plan.liquidationPrice else { return 0.5 }
        return min(0.96, max(0.04, abs(stop - plan.price) / abs(forced - plan.price)))
    }

    private func mark(_ title: String, _ price: Double?, _ colour: Color) -> some View {
        VStack(spacing: 0) {
            Text(title).font(Typography.caption).foregroundStyle(Brand.inkSecondary)
            Text(price.map { market.text(for: $0) } ?? "None").font(Typography.tabularMedium).foregroundStyle(price == nil ? Brand.inkTertiary : colour)
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var spoken: String {
        var parts = ["Price now \(market.text(for: plan.price))"]
        if let stop = plan.stopPrice { parts.append("your stop at \(market.text(for: stop))") }
        if let forced = plan.liquidationPrice, let room = plan.roomBeforeClose {
            parts.append("closed by force at \(market.text(for: forced)), \(PerpTicketView.percent(room)) away")
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Opened

private struct PerpOpenedView: View {
    let opened: PerpOpened
    let market: PerpMarket
    let done: () -> Void

    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let position = opened.position, exits = environment.perpsAccount.account
        ScrollView {
            VStack(spacing: Layout.Space.xl) {
                PipView(pose: opened.isStopOn ? .watching : .oops, size: 148)
                VStack(spacing: Layout.Space.xs) {
                    Text(position.side == .long ? "You’re long \(market.name)" : "You’re short \(market.name)")
                        .font(Typography.title).tracking(Typography.displayTracking).foregroundStyle(Brand.ink)
                    Text("\(Format.currency(position.putIn)) at \(position.leverage)×")
                        .font(Typography.body).foregroundStyle(Brand.inkSecondary)
                }
                .multilineTextAlignment(.center)
                if !opened.isStopOn {
                    InlineNotice(message: "Your position is open, but Polymarket didn’t take the stop loss. Set it now.", kind: .error)
                }
                VStack(spacing: 0) {
                    PerpFact("Opened at", market.text(for: position.entry))
                    if let stop = exits?.exit(.stop, for: position.id) { DottedRule(); PerpFact("Stop loss", market.text(for: stop.price)) }
                    if let take = exits?.exit(.take, for: position.id) { DottedRule(); PerpFact("Take profit", market.text(for: take.price)) }
                    if let forced = position.liquidationPrice { DottedRule(); PerpFact("Forced close", market.text(for: forced), colour: Brand.noInk) }
                }
            }
            .padding(.horizontal, Layout.gutter)
        }
        .safeAreaBar(edge: .bottom) {
            Button(opened.isStopOn ? "Done" : "Set a stop loss", action: done)
                .buttonStyle(.primary)
                .padding(.horizontal, Layout.gutter)
                .padding(.vertical, Layout.Space.s)
        }
    }
}
#endif
