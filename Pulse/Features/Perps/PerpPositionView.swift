#if PERPS
import SwiftUI
import PulseCore

/// How far a position is from being closed by force, in words and as a bar
/// that empties. The colour is never the only sign.
struct PerpRoomBar: View {
    let position: PerpPosition
    let mark: Double

    var body: some View {
        let health = position.health(at: mark)
        VStack(alignment: .leading, spacing: Layout.Space.xs) {
            HStack(spacing: Layout.Space.xs) {
                if health != .fine { Image(systemName: "exclamationmark.triangle.fill").imageScale(.small) }
                Text(words)
                    .contentTransition(.numericText())
                Spacer(minLength: 0)
            }
            .font(Typography.subheadlineMedium)
            .foregroundStyle(health == .danger ? Brand.noInk : Brand.ink)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Brand.cardSunken)
                    Capsule().fill(health == .danger ? Brand.noInk : Brand.lilacLine)
                        .frame(width: max(8, geo.size.width * (position.roomLeft(at: mark) ?? 1)))
                }
            }
            .frame(height: 8)
        }
        .animation(Motion.value, value: mark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
    }

    private var words: String {
        guard let room = position.room(at: mark) else { return "Can’t be closed by force" }
        let move = "\(PerpTicketView.percent(room)) \(position.side == .long ? "fall" : "rise")"
        return position.health(at: mark) == .danger ? "Only a \(move) from being closed" : "\(move) before it’s closed"
    }
}

/// The position on its market's page: what it's made, and how safe it is.
struct PerpHoldingCard: View {
    let position: PerpPosition
    let market: PerpMarket

    var body: some View {
        let profit = position.profit(at: market.price)
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("You’re \(position.side.rawValue) · \(position.leverage)×").font(Typography.subheadlineMedium).foregroundStyle(Brand.inkSecondary)
                Spacer(minLength: Layout.Space.s)
                Text(Format.currency(profit, showSign: true))
                    .font(Typography.probability)
                    .foregroundStyle(profit >= 0 ? Brand.yesInk : Brand.noInk)
                    .contentTransition(.numericText(value: profit))
            }
            PerpRoomBar(position: position, mark: market.price)
        }
        .padding(Layout.Space.l)
        .background(Brand.card, in: .rect(cornerRadius: Layout.Radius.medium))
        .contentShape(.rect(cornerRadius: Layout.Radius.medium))
        .animation(Motion.value, value: profit)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Manages this position")
    }
}

/// Watching and changing an open position. Profit, room and the live line
/// stay at the top; the three things that change the outcome are at the
/// bottom, one tap away.
struct PerpPositionView: View {
    let id: Int

    enum Action: String, Identifiable { case stop, add, close; var id: String { rawValue } }

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var candles: [PerpCandle] = []
    @State private var range: PerpRange = .day
    @State private var scrubbed: PerpCandle?
    @State private var action: Action?
    /// Kept so the page has something to say once the position has gone.
    @State private var last: PerpPosition?

    private var store: PerpsStore { environment.perps }
    private var account: PerpsAccountStore { environment.perpsAccount }

    var body: some View {
        NavigationStack {
            Observing {
                if let live = store[id], let position = account.position(in: id) {
                    page(position, live.market).onAppear { last = position }
                } else if last != nil {
                    StateView(icon: "checkmark", title: "Position closed", message: "What’s left is back in your Perps balance.",
                              actionTitle: "Done", action: { dismiss() })
                        .frame(maxHeight: .infinity)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Brand.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
                ToolbarItem(placement: .principal) { Observing { PerpLiveDot(isLive: store.isLive) } }
            }
        }
        .presentationDetents([.large])
        .onAppear { store.watch("position", [id]) }
        .onDisappear { store.watch("position", []) }
        .task(id: range) { candles = (try? await store.candles(id, range)) ?? [] }
        .sheet(item: $action) { action in
            switch action {
            case .stop: PerpExitEditor(id: id)
            case .add: PerpAddMoneyView(id: id)
            case .close: PerpCloseView(id: id)
            }
        }
        #if DEBUG
        .task {
            try? await Task.sleep(for: .seconds(1))
            switch ScreenshotRoute.current {
            case "perp-stop": action = .stop
            case "perp-add": action = .add
            case "perp-close": action = .close
            default: break
            }
        }
        #endif
    }

    private func page(_ position: PerpPosition, _ market: PerpMarket) -> some View {
        let profit = position.profit(at: market.price), exits = account.account
        let stop = exits?.exit(.stop, for: id), take = exits?.exit(.take, for: id)
        return ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                if account.isStale() {
                    InlineNotice(message: "These figures are old. Pulse can’t reach Polymarket right now. A stop loss still works.", kind: .caution)
                }
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    HStack(spacing: Layout.Space.s) {
                        PerpTile(base: market.instrument.base, category: market.category, size: 28)
                        Text("\(position.side == .long ? "Long" : "Short") \(market.name) · \(position.leverage)×")
                            .font(Typography.bodyMedium).foregroundStyle(Brand.ink)
                    }
                    Text(Format.currency(profit, showSign: true))
                        .font(Typography.probabilityHero).tracking(Typography.heroTracking)
                        .foregroundStyle(profit >= 0 ? Brand.yesInk : Brand.noInk)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .contentTransition(.numericText(value: profit))
                    if let share = position.returnShare(at: market.price) {
                        Text("\(PerpFormat.change(share)) on the \(Format.currency(position.putIn)) you put in")
                            .font(Typography.subheadline).foregroundStyle(Brand.inkSecondary)
                            .contentTransition(.numericText())
                    }
                }
                PerpRoomBar(position: position, mark: market.price)
                if stop == nil {
                    InlineNotice(message: "No stop loss. Nothing gets you out early if the price turns.", kind: .caution, actionTitle: "Set one") { action = .stop }
                }
                VStack(spacing: Layout.Space.m) {
                    Group {
                        if candles.count > 1 {
                            PerpChart(candles: candles, market: market, range: range,
                                      levels: PerpLevel.of(position, exits: exits), scrubbed: $scrubbed)
                        } else {
                            SkeletonBlock(height: 200, cornerRadius: Layout.Radius.medium)
                        }
                    }
                    .frame(height: 200)
                    PerpRangePicker(selection: $range)
                }
                VStack(spacing: 0) {
                    PerpFact("Price now", market.priceText)
                    DottedRule()
                    PerpFact("Opened at", market.text(for: position.entry))
                    DottedRule()
                    PerpFact("Stop loss", stop.map { market.text(for: $0.price) } ?? "Off",
                             note: stop.map { "\(Format.currency(position.profit(at: $0.price), showSign: true)) if it’s hit" })
                    if let take {
                        DottedRule()
                        PerpFact("Take profit", market.text(for: take.price),
                                 note: "\(Format.currency(position.profit(at: take.price), showSign: true)) if it’s hit")
                    }
                    if let forced = position.liquidationPrice {
                        DottedRule()
                        PerpFact("Forced close", market.text(for: forced), colour: Brand.noInk)
                    }
                    if abs(position.funding) >= 0.005 {
                        DottedRule()
                        PerpFact("Hourly payments so far", Format.currency(position.funding, showSign: true))
                    }
                    DottedRule()
                    PerpFact("Position size", Format.currency(position.quantity * market.price))
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.vertical, Layout.Space.s)
            .animation(Motion.value, value: market.price)
        }
        .refreshable { await account.refresh() }
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: Layout.Space.s) {
                HStack(spacing: Layout.Space.s) {
                    Button(stop == nil ? "Set stop" : "Move stop") { action = .stop }
                    if !position.sharesAccount { Button("Add money") { action = .add } }
                }
                .buttonStyle(.clearGlass(height: 48))
                Button("Close position") { action = .close }
                    .buttonStyle(.prominent(Brand.lilacLine, ink: Brand.onLilacLine))
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .padding(.horizontal, Layout.gutter)
            .padding(.vertical, Layout.Space.s)
        }
    }
}

// MARK: - Changing it

/// A short sheet with one job: its content, a problem if there was one, and
/// a button that says what it does.
private struct PerpActionSheet<Content: View>: View {
    let title: String
    let button: String
    var isHeld = false
    var isReady = true
    let run: () async throws -> Void
    @ViewBuilder let content: () -> Content

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var failure: PerpFailure?
    @State private var isRunning = false

    var body: some View {
        let haptics = environment.settings.hapticsEnabled
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.xl) { content() }
                    .padding(.horizontal, Layout.gutter)
                    .padding(.vertical, Layout.Space.s)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Cancel").disabled(isRunning)
                }
            }
            .safeAreaBar(edge: .bottom) {
                VStack(spacing: Layout.Space.m) {
                    if let failure {
                        InlineNotice(message: "\(failure.title). \(failure.message)", kind: .error)
                    }
                    if isHeld {
                        HoldButton(title: isRunning ? "Sending" : button, token: isReady && !isRunning ? "go" : nil,
                                   hapticsEnabled: haptics, action: start)
                    } else {
                        Button(button, action: start).buttonStyle(.primary).buttonLoading(isRunning).disabled(isRunning || !isReady)
                    }
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.vertical, Layout.Space.s)
                .animation(Motion.standard, value: failure)
            }
        }
        .interactiveDismissDisabled(isRunning)
    }

    private func start() {
        guard !isRunning else { return }
        isRunning = true
        failure = nil
        Task {
            defer { isRunning = false }
            do {
                try await run()
                Haptics.success(enabled: environment.settings.hapticsEnabled)
                dismiss()
            } catch {
                failure = PerpFailure(error)
                if failure != nil { Haptics.error(enabled: environment.settings.hapticsEnabled) }
            }
        }
    }
}

/// Closes some or all of a position, saying what comes back.
struct PerpCloseView: View {
    let id: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var share = 1.0
    /// The position goes before the sheet does; its figures stay until then.
    @State private var closing: PerpPosition?

    var body: some View {
        let account = environment.perpsAccount
        if let position = closing ?? account.position(in: id), let market = environment.perps[id]?.market {
            let profit = position.profit(at: market.price) * share
            let fee = position.quantity * share * market.price * account.closingFeeRate
            PerpActionSheet(title: "Close position", button: share == 1 ? "Hold to close" : "Hold to close \(PerpTicketView.percent(share))",
                            isHeld: true, run: {
                                closing = position
                                do { try await account.close(position, share: share) } catch { closing = nil; throw error }
                            }) {
                VStack(spacing: Layout.Space.xs) {
                    Text(Format.currency(profit, showSign: true))
                        .font(Typography.amountHero).tracking(Typography.heroTracking)
                        .foregroundStyle(profit >= 0 ? Brand.yesInk : Brand.noInk)
                        .contentTransition(.numericText(value: profit))
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(profit >= 0 ? "Profit at the price now" : "Loss at the price now")
                        .font(Typography.subheadline).foregroundStyle(Brand.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                HStack(spacing: Layout.Space.xs) {
                    ForEach([0.25, 0.5, 1], id: \.self) { value in
                        FilterChip(title: value == 1 ? "All" : PerpTicketView.percent(value), isSelected: share == value) {
                            Haptics.selection(enabled: environment.settings.hapticsEnabled)
                            withAnimation(Motion.value) { share = value }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 0) {
                    PerpFact("Back to Perps", "About \(Format.currency(max(0, position.putIn * share + profit - fee)))")
                    DottedRule()
                    PerpFact("Fee to close", Format.currency(fee))
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

/// Sets, moves or removes the stop loss and take profit.
struct PerpExitEditor: View {
    let id: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var stop: Double?
    @State private var take: Double?
    @State private var hasStarted = false

    var body: some View {
        let account = environment.perpsAccount
        if let position = account.position(in: id), let market = environment.perps[id]?.market {
            let oldStop = account.account?.exit(.stop, for: id)?.price, oldTake = account.account?.exit(.take, for: id)?.price
            PerpActionSheet(title: "Stop loss and take profit", button: "Save", isReady: stop != oldStop || take != oldTake, run: {
                if stop != oldStop { try await account.setExit(.stop, at: stop, on: position) }
                if take != oldTake { try await account.setExit(.take, at: take, on: position) }
            }) {
                section("Stop loss", price: stop, position, market, options: stopOptions(position, market)) { stop = $0 }
                if stop == nil {
                    InlineNotice(message: "Without one, a big enough move takes everything you put in.", kind: .caution)
                }
                section("Take profit", price: take, position, market, options: takeOptions(position, market)) { take = $0 }
                Text("Both wait at Polymarket, so they work with Pulse closed. In a fast market they can close at a worse price than shown.")
                    .font(Typography.caption).foregroundStyle(Brand.inkTertiary).lineSpacing(2)
            }
            .presentationDetents([.large])
            .onAppear {
                guard !hasStarted else { return }
                hasStarted = true
                stop = oldStop
                take = oldTake
            }
        }
    }

    private struct Option: Hashable { let title: String; let price: Double? }

    private func section(_ title: String, price: Double?, _ position: PerpPosition, _ market: PerpMarket,
                         options: [Option], pick: @escaping (Double?) -> Void) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(Typography.bodyMedium).foregroundStyle(Brand.ink)
                Spacer(minLength: Layout.Space.s)
                Text(price.map { "\(market.text(for: $0)) · \(Format.currency(position.profit(at: $0), showSign: true))" } ?? "Off")
                    .font(Typography.tabularMedium).foregroundStyle(Brand.inkSecondary).contentTransition(.numericText())
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Layout.Space.xs) {
                    ForEach(options, id: \.self) { option in
                        FilterChip(title: option.title, isSelected: option.price == price) {
                            Haptics.selection(enabled: environment.settings.hapticsEnabled)
                            withAnimation(Motion.quick) { pick(option.price) }
                        }
                    }
                }
            }
            .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
            .padding(.horizontal, -Layout.gutter)
        }
    }

    /// Losses that are still possible from here: the price hasn't passed
    /// them, and they come before the forced close.
    private func stopOptions(_ position: PerpPosition, _ market: PerpMarket) -> [Option] {
        var options = [0.25, 0.5, 0.75].compactMap { share -> Option? in
            price(position, market, gaining: -share).map { Option(title: "Lose \(PerpTicketView.percent(share))", price: $0) }
        }
        // In profit, a stop at the price it opened at risks nothing more.
        if position.side.sign * (market.price - position.entry) / position.entry > 0.003 {
            options.insert(Option(title: "Break even", price: PerpMathText.round(position.entry, market)), at: 0)
        }
        options = options.filter { option in
            guard let price = option.price else { return true }
            let beforeForced = position.liquidationPrice.map { position.side.sign * (price - $0) > 0 } ?? true
            return position.side.sign * (market.price - price) > 0 && beforeForced
        }
        return with(environment.perpsAccount.account?.exit(.stop, for: id)?.price, options) + [Option(title: "Off", price: nil)]
    }

    private func takeOptions(_ position: PerpPosition, _ market: PerpMarket) -> [Option] {
        let options = [0.5, 1, 2].compactMap { share in
            price(position, market, gaining: share).map { Option(title: "Gain \(PerpTicketView.percent(share))", price: $0) }
        }.filter { position.side.sign * (($0.price ?? 0) - market.price) > 0 }
        return [Option(title: "Off", price: nil)] + with(environment.perpsAccount.account?.exit(.take, for: id)?.price, options)
    }

    /// The one set now stays on offer even if it isn't a round figure.
    private func with(_ current: Double?, _ options: [Option]) -> [Option] {
        guard let current, !options.contains(where: { $0.price == current }) else { return options }
        return [Option(title: "Now", price: current)] + options
    }

    private func price(_ position: PerpPosition, _ market: PerpMarket, gaining share: Double) -> Double? {
        guard position.quantity > 0, position.putIn > 0 else { return nil }
        let price = PerpMathText.round(position.entry + position.side.sign * share * position.putIn / position.quantity, market)
        return price > 0 ? price : nil
    }
}

private enum PerpMathText {
    static func round(_ price: Double, _ market: PerpMarket) -> Double {
        let scale = pow(10, Double(market.instrument.priceDecimals))
        return (price * scale).rounded() / scale
    }
}

/// Puts more behind a position, showing where the forced close moves to.
struct PerpAddMoneyView: View {
    let id: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var text = ""
    @State private var showsMoney = false

    var body: some View {
        let account = environment.perpsAccount
        if let position = account.position(in: id), let market = environment.perps[id]?.market {
            let dollars = Double(text) ?? 0, isShort = dollars > account.available + 0.005
            let next = PerpMath.liquidationPrice(side: position.side, entry: position.entry, quantity: position.quantity,
                                                 margin: position.putIn + dollars, maintenanceRate: market.instrument.maintenanceRate)
            PerpActionSheet(title: "Add money", button: "Add \(Format.currency(dollars))", isReady: dollars >= 1 && !isShort,
                            run: { try await account.addMoney(dollars, to: position) }) {
                VStack(spacing: Layout.Space.xs) {
                    Text("$\(text.isEmpty ? "0" : text)")
                        .font(Typography.amountHero).tracking(Typography.heroTracking)
                        .foregroundStyle(text.isEmpty ? Brand.inkTertiary : Brand.ink)
                        .contentTransition(.numericText())
                    Text("\(Format.currency(account.available)) free in Perps")
                        .font(Typography.subheadline).foregroundStyle(isShort ? Brand.noInk : Brand.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 0) {
                    PerpFact("Forced close now", position.liquidationPrice.map { market.text(for: $0) } ?? "None")
                    DottedRule()
                    PerpFact("After adding", next.map { market.text(for: $0) } ?? "Can’t be closed by force", colour: Brand.lilacLine)
                }
                Text("This is also at risk. If the price keeps going, you can lose it too.")
                    .font(Typography.caption).foregroundStyle(Brand.inkTertiary)
                if isShort {
                    Button("Move money to Perps") { showsMoney = true }.buttonStyle(.clearGlass(height: 48))
                }
                AmountKeypad(text: $text, haptics: environment.settings.hapticsEnabled)
            }
            .presentationDetents([.large])
            .sheet(isPresented: $showsMoney) { PerpMoneyView(direction: .into, suggested: dollars - account.available) }
        }
    }
}

// MARK: - Money in and out

/// Moves cash between the wallet and Perps, which Polymarket keeps apart.
struct PerpMoneyView: View {
    enum Direction: String, CaseIterable, Identifiable { case into, out; var id: String { rawValue } }

    /// Polymarket's smallest deposit.
    static let minimum = 10.0

    @State var direction: Direction
    var suggested = 0.0

    @Environment(AppEnvironment.self) private var environment
    @State private var text = ""

    var body: some View {
        let account = environment.perpsAccount, wallet = environment.session.availableBalance
        let limit = direction == .into ? wallet : account.account?.portfolio.withdrawable
        let dollars = Double(text) ?? 0
        let problem = amountProblem(dollars, limit)
        PerpActionSheet(title: direction == .into ? "Move to Perps" : "Move to wallet",
                        button: dollars > 0 ? "Move \(Format.currency(dollars))" : "Enter an amount", isReady: dollars > 0 && problem == nil, run: {
            if direction == .into { try await account.deposit(dollars) } else { try await account.withdraw(dollars) }
        }) {
            Picker("Direction", selection: $direction) {
                Text("Into Perps").tag(Direction.into)
                Text("Back to wallet").tag(Direction.out)
            }
            .pickerStyle(.segmented)
            VStack(spacing: Layout.Space.xs) {
                Text("$\(text.isEmpty ? "0" : text)")
                    .font(Typography.amountHero).tracking(Typography.heroTracking)
                    .foregroundStyle(text.isEmpty ? Brand.inkTertiary : Brand.ink)
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(problem ?? limit.map { "\(Format.currency($0)) \(direction == .into ? "in your wallet" : "free to move")" } ?? "Balance not loaded yet")
                    .font(Typography.subheadline).foregroundStyle(problem == nil ? Brand.inkSecondary : Brand.noInk)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            if let limit, limit >= 1 {
                HStack(spacing: Layout.Space.xs) {
                    ForEach([0.25, 0.5, 1], id: \.self) { share in
                        let value = PerpMoneyView.typed(limit * share)
                        FilterChip(title: share == 1 ? "All" : PerpTicketView.percent(share), isSelected: text == value) {
                            Haptics.selection(enabled: environment.settings.hapticsEnabled)
                            withAnimation(Motion.value) { text = value }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            AmountKeypad(text: $text, haptics: environment.settings.hapticsEnabled)
            Text(direction == .into ? "Perps has its own balance. Moving money in usually takes under a minute, and you can move it back any time."
                 : "It goes back to your own wallet and nowhere else. This can take a few minutes.")
                .font(Typography.caption).foregroundStyle(Brand.inkTertiary).lineSpacing(2)
        }
        .presentationDetents([.large])
        .onAppear {
            guard text.isEmpty, direction == .into, suggested > 0 else { return }
            let wanted = max(Self.minimum, suggested.rounded(.up))
            text = Self.typed(min(wanted, max(wallet ?? wanted, Self.minimum)))
        }
        .onChange(of: direction) { _, _ in withAnimation(Motion.value) { text = "" } }
        .task { await environment.session.refreshBalances() }
    }

    private func amountProblem(_ dollars: Double, _ limit: Double?) -> String? {
        guard dollars > 0 else { return nil }
        if direction == .into, dollars < Self.minimum { return "The least you can move in is \(Format.currency(Self.minimum))" }
        if let limit, dollars > limit + 0.000_001 { return "You have \(Format.currency(limit)) to move" }
        return nil
    }

    /// Whole cents, rounded down, as the keypad would type it.
    private static func typed(_ dollars: Double) -> String {
        let cents = (dollars * 100 + 1e-6).rounded(.down) / 100
        return cents == cents.rounded() ? String(cents.whole) : String(format: "%.2f", cents)
    }
}

// MARK: - Elsewhere in the app

/// The riskiest open position, in the strip above the tabs.
struct PerpAccessory: View {
    let position: PerpPosition
    var open: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        let mark = environment.perpsAccount.mark(position), profit = position.profit(at: mark)
        let market = environment.perps[position.id]?.market, health = position.health(at: mark)
        Button(action: open) {
            HStack(spacing: Layout.Space.s) {
                if let market { PerpTile(base: market.instrument.base, category: market.category, size: placement == .inline ? 24 : 32) }
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(market?.name ?? position.symbol) \(position.side.rawValue) \(position.leverage)×")
                        .font(Typography.subheadlineMedium).foregroundStyle(Brand.ink)
                    if placement != .inline {
                        Text(note(health, mark)).font(Typography.caption)
                            .foregroundStyle(health == .danger ? Brand.noInk : Brand.inkSecondary)
                            .contentTransition(.numericText())
                    }
                }
                Spacer(minLength: Layout.Space.xs)
                Text(Format.currency(profit, showSign: true))
                    .font(Typography.subheadlineMedium.monospacedDigit())
                    .foregroundStyle(profit >= 0 ? Brand.yesInk : Brand.noInk)
                    .contentTransition(.numericText(value: profit))
            }
            .lineLimit(1)
            .padding(.leading, Layout.Space.s)
            .padding(.trailing, Layout.Space.l)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .animation(Motion.value, value: mark)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens your position")
    }

    private func note(_ health: PerpPosition.Health, _ mark: Double) -> String {
        guard let room = position.room(at: mark) else { return "Can’t be closed by force" }
        let move = "\(PerpTicketView.percent(room)) \(position.side == .long ? "fall" : "rise")"
        return health == .danger ? "Only a \(move) from being closed" : "\(move) before it’s closed"
    }
}

/// Drops from the top once when a position gets close to being closed,
/// whatever screen is showing.
struct PerpAlarm: View {
    let position: PerpPosition
    let open: () -> Void
    let dismiss: () -> Void

    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let mark = environment.perpsAccount.mark(position), name = environment.perps[position.id]?.market.name ?? position.symbol
        HStack(spacing: Layout.Space.m) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 20)).foregroundStyle(Brand.noInk)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(name) is close to being closed").font(Typography.subheadlineMedium).foregroundStyle(Brand.ink)
                if let room = position.room(at: mark) {
                    Text("A \(PerpTicketView.percent(room)) \(position.side == .long ? "fall" : "rise") would do it")
                        .font(Typography.footnote).foregroundStyle(Brand.inkSecondary).contentTransition(.numericText())
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Look", action: open).buttonStyle(.pill(.primary))
        }
        .padding(Layout.Space.m)
        .padding(.leading, Layout.Space.xs)
        .glassEffect(.regular, in: .rect(cornerRadius: Layout.Radius.medium))
        .padding(.horizontal, Layout.Space.m)
        .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height < -8 { dismiss() } })
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, dismiss)
        .onAppear {
            Haptics.warning(enabled: environment.settings.hapticsEnabled)
            AccessibilityNotification.Announcement("\(name) is close to being closed").post()
        }
    }
}

/// Perps in Portfolio: its own balance, and each position with how safe it
/// is.
struct PerpHoldings: View {
    let open: (Int) -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var money: PerpMoneyView.Direction? = ScreenshotRoute.is("portfolio-money") ? .into : nil
    @State private var failure: PerpFailure?
    @State private var isConnecting = false

    var body: some View {
        let account = environment.perpsAccount
        Group {
            switch account.phase {
            case .ready where account.total >= 0.01 || !account.positions.isEmpty: held(account)
            case .off(hasAccount: true): connect(account)
            case .failed(let problem):
                InlineNotice(message: "Your perps didn’t load. \(problem.message)", actionTitle: "Retry") { Task { await account.refresh() } }
            default: EmptyView()
            }
        }
        .sheet(item: $money) { PerpMoneyView(direction: $0) }
    }

    private func held(_ account: PerpsAccountStore) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Perps").font(Typography.title).tracking(Typography.displayTracking).foregroundStyle(Brand.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Layout.Space.s)
                Text(Format.currency(account.total)).font(Typography.probability).foregroundStyle(Brand.ink)
                    .contentTransition(.numericText(value: account.total))
            }
            HStack(spacing: Layout.Space.s) {
                Text("\(Format.currency(account.available)) free").font(Typography.subheadline).foregroundStyle(Brand.inkSecondary)
                Spacer(minLength: Layout.Space.s)
                Button("Move money") { money = .into }.buttonStyle(.text(Brand.ink))
            }
            .frame(minHeight: Layout.Size.minimumTapTarget)
            if account.isStale(), !account.positions.isEmpty {
                InlineNotice(message: "These figures are old. Pulse can’t reach Polymarket right now.").padding(.bottom, Layout.Space.s)
            }
            ForEach(account.positions) { position in
                if let market = environment.perps[position.id]?.market {
                    if position.id != account.positions.first?.id { DottedRule() }
                    Button { open(position.id) } label: { row(position, market) }.buttonStyle(PressableStyle())
                }
            }
        }
        .animation(Motion.value, value: account.total)
    }

    private func row(_ position: PerpPosition, _ market: PerpMarket) -> some View {
        let profit = position.profit(at: market.price)
        return VStack(spacing: Layout.Space.m) {
            HStack(spacing: Layout.Space.m) {
                PerpTile(base: market.instrument.base, category: market.category)
                VStack(alignment: .leading, spacing: 0) {
                    Text(market.name).font(Typography.bodyMedium).foregroundStyle(Brand.ink)
                    Text("\(position.side == .long ? "Long" : "Short") \(position.leverage)× · \(market.priceText)")
                        .font(Typography.footnote).foregroundStyle(Brand.inkSecondary).contentTransition(.numericText())
                }
                Spacer(minLength: Layout.Space.s)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Format.currency(profit, showSign: true)).font(Typography.bodyMedium.monospacedDigit())
                        .foregroundStyle(profit >= 0 ? Brand.yesInk : Brand.noInk).contentTransition(.numericText(value: profit))
                    if let share = position.returnShare(at: market.price) {
                        Text(PerpFormat.change(share)).font(Typography.footnote.monospacedDigit()).foregroundStyle(Brand.inkSecondary)
                    }
                }
            }
            .lineLimit(1)
            PerpRoomBar(position: position, mark: market.price)
        }
        .padding(.vertical, Layout.Space.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func connect(_ account: PerpsAccountStore) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            Text("You have perps on Polymarket").font(Typography.bodyMedium).foregroundStyle(Brand.ink)
            Text("Show them here with one Face ID. It lasts a week.").font(Typography.footnote).foregroundStyle(Brand.inkSecondary)
            Button("Show my perps") {
                isConnecting = true
                Task {
                    do { try await account.connect() } catch { failure = PerpFailure(error) }
                    isConnecting = false
                }
            }
            .buttonStyle(.pill(.primary))
            .buttonLoading(isConnecting)
            .disabled(isConnecting)
            if let failure { InlineNotice(message: failure.message, kind: .error) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Layout.Space.l)
        .background(Brand.card, in: .rect(cornerRadius: Layout.Radius.medium))
    }
}
#endif
