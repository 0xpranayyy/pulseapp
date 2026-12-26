import SwiftUI
import Observation
import PulseCore

/// Buying or selling one combo: keeps a live price for whatever is on
/// screen, and follows the trade to its end.
@MainActor
@Observable
final class ComboTicket {
    enum Request: Hashable {
        case buy(legs: [ComboLeg], dollars: Double)
        case sell(ComboPosition)

        var isBuy: Bool { if case .buy = self { true } else { false } }
        var count: Int {
            switch self {
            case .buy(let legs, _): legs.count
            case .sell(let combo): combo.legs.count
            }
        }
        /// What a price is for: the picks and the amount, not their odds.
        var key: String {
            switch self {
            case .buy(let legs, let dollars): "buy \(dollars) " + legs.map(\.id).sorted().joined(separator: ",")
            case .sell(let combo): "sell \(combo.shares) \(combo.positionId)"
            }
        }
    }

    enum Phase: Equatable {
        /// Nothing to ask for: too few picks, or this account can't trade.
        case idle
        case asking
        case priced
        /// Left alone long enough that it stopped asking.
        case lapsed
        case sending
        case done
        /// Accepted, but its end wasn't seen.
        case unsure
        case failed(ScreenProblem, canRetry: Bool)
    }

    private(set) var request: Request?
    private(set) var phase: Phase = .idle
    /// The latest price, and what it was for.
    private(set) var quote: ComboQuote?
    private(set) var pricedKey: String?
    private(set) var transaction: String?
    /// The price got worse between agreeing and trading, so nothing was done.
    private(set) var hasMoved = false
    /// Picks Polymarket said can't go together.
    private(set) var flagged: Set<String> = []
    /// Bumped to start asking again.
    private(set) var round = 0
    /// A finger is on the button: the price it is agreeing to stays put.
    var isHeld = false

    /// The price for exactly what is on screen now, if there is one.
    var current: ComboQuote? { pricedKey != nil && pricedKey == request?.key ? quote : nil }
    var isTrading: Bool { [.sending, .done, .unsure].contains(phase) }

    /// Left untouched this long, it stops asking.
    private static let patience: TimeInterval = 30
    /// Lets a run of taps settle before asking.
    private static let settle: TimeInterval = 0.6

    @ObservationIgnored private var touched = Date()
    @ObservationIgnored private let combos: ComboService
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let draft: ComboDraftStore

    init(environment: AppEnvironment) {
        combos = environment.combos
        session = environment.session
        draft = environment.comboDraft
    }

    /// What to price from now on, or nil to stop.
    func update(_ next: Request?) {
        guard !isTrading else { return }
        let changed = next?.key != request?.key
        request = next
        guard changed else { return }
        hasMoved = false
        flagged = []
        restart()
    }

    func restart() {
        guard !isTrading else { return }
        touched = Date()
        phase = request == nil ? .idle : .asking
        round += 1
    }

    /// Leaving the app ends the wait.
    func pause() {
        if phase == .asking || phase == .priced { phase = .lapsed }
        round += 1
    }

    /// One task at a time, started over by `round`: an answer for picks that
    /// have changed since is thrown away with its task.
    func run() async {
        guard phase == .asking, let request else { return }
        do {
            if quote != nil { try await Task.sleep(for: .seconds(Self.settle)) }
            while true {
                phase = .asking
                let next = try await askInTurn()
                try Task.checkCancellation()
                guard phase == .asking, request.key == self.request?.key else { return }
                quote = next
                pricedKey = request.key
                phase = .priced
                try await Task.sleep(for: .seconds(max(0, next.expires.timeIntervalSinceNow)))
                while isHeld { try await Task.sleep(for: .seconds(0.1)) }
                guard phase == .priced else { return }
                if Date().timeIntervalSince(touched) > Self.patience { return phase = .lapsed }
            }
        } catch is CancellationError {
            // Left mid-price: coming back must not show it as still standing.
            if phase == .priced { phase = .lapsed }
        } catch {
            guard !Task.isCancelled, error as? APIError != .cancelled else { return }
            fail(error)
        }
    }

    /// Waits its turn under the wallet's limit, then asks. Being told to
    /// slow down is a wait, not a failure.
    private func askInTurn() async throws -> ComboQuote {
        for _ in 0..<3 {
            let wait = draft.pace.wait()
            if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
            draft.pace.record()
            do { return try await ask() } catch ComboProblem.tooManyRequests {
                try await Task.sleep(for: .seconds(8))
            }
        }
        throw ComboProblem.tooManyRequests
    }

    private func ask() async throws -> ComboQuote {
        #if DEBUG
        if DemoAccount.isOn { return try await demoQuote() }
        #endif
        guard let request else { throw ComboProblem.tooFewPicks }
        return switch request {
        case .buy(let legs, let dollars): try await combos.priceToBuy(legs: legs.map(\.id), dollars: dollars)
        case .sell(let combo): try await combos.priceToSell(combo, shares: combo.shares)
        }
    }

    /// Trades at the price on screen, or a better one, never a worse one.
    /// Not a child of the screen's task: once accepted, the trade goes on
    /// whatever happens to the screen.
    func trade() {
        guard phase == .priced, let agreed = current else { return }
        #if DEBUG
        if DemoAccount.isOn { return }
        #endif
        phase = .sending
        hasMoved = false
        Task {
            do {
                // Any Face ID prompt comes here, and can outlast the price.
                let key = try await session.signingContext()
                var price = agreed
                if price.hasExpired(at: Date().addingTimeInterval(0.4)) {
                    price = try await askInTurn()
                    guard price.isNoWorse(than: agreed) else {
                        quote = price
                        hasMoved = true
                        phase = .asking
                        touched = Date()
                        round += 1
                        return
                    }
                    quote = price
                }
                let accepted = try await combos.accept(price, signer: key.signer, account: key.account)
                await follow(price, accepted)
            } catch SignerError.cancelled {
                // Face ID was turned down. Nothing was sent.
                phase = .lapsed
            } catch SignerError.blocked(let reason) {
                phase = .failed(ScreenProblem(title: "Your key is locked", message: reason, icon: "lock"), canRetry: false)
            } catch {
                fail(error)
            }
        }
    }

    private func follow(_ quote: ComboQuote, _ accepted: ComboStatus) async {
        do {
            let end = try await combos.settle(quote, from: accepted)
            transaction = end.transaction
            finish(end.state == .done ? .done : .unsure)
        } catch let problem as ComboProblem {
            fail(problem)
        } catch {
            // It was accepted; not hearing the end isn't a failure.
            finish(.unsure)
        }
    }

    private func finish(_ end: Phase) {
        phase = end
        if request?.isBuy == true { draft.bought() } else { draft.sold() }
        Task { await session.refreshBalances() }
    }

    private func fail(_ error: Error) {
        if let problem = error as? ComboProblem {
            let calm = problem == .priceExpired || problem == .tooManyRequests || problem == .noPrice
            let isFinal = switch problem {
            case .cannotCombine, .unsupportedWallet, .tooFewPicks, .amountTooSmall, .notEnoughMoney: true
            default: false
            }
            if case .cannotCombine(let ids) = problem { flagged = Set(ids) }
            phase = .failed(ScreenProblem(title: problem.title, message: problem.message,
                                          icon: calm ? "hourglass" : "exclamationmark.triangle", isCalm: calm),
                            canRetry: !isFinal)
        } else {
            phase = .failed(ScreenProblem(error, fallback: "Nothing was traded. Try again."), canRetry: true)
        }
    }

    #if DEBUG
    /// Screenshots only: a price near the picks' own, since the demo
    /// account has no key to ask Polymarket with.
    private func demoQuote() async throws -> ComboQuote {
        try await Task.sleep(for: .seconds(0.5))
        guard let request else { throw ComboProblem.tooFewPicks }
        let units = { (value: Double) in UInt64((value * 1_000_000).rounded()) }
        let made: ComboQuote
        switch request {
        case .buy(let legs, let dollars):
            let shares = dollars * 0.97 / max(1 / ComboEstimate(legs: legs, dollars: 1).multiplier, 0.0001)
            made = ComboQuote(requestId: "demo", quoteId: UUID().uuidString, side: .buy, wallet: DemoAccount.wallet,
                              positionId: "1", legs: legs.map(\.id), makerAmount: units(dollars * 0.97),
                              takerAmount: units(shares), required: units(dollars), received: units(shares),
                              receivedAt: Date(), deadline: nil)
        case .sell(let combo):
            let gross = combo.roughValue * 0.97
            made = ComboQuote(requestId: "demo", quoteId: UUID().uuidString, side: .sell, wallet: DemoAccount.wallet,
                              positionId: combo.positionId, legs: combo.legs.map(\.id), makerAmount: units(combo.shares),
                              takerAmount: units(gross), required: units(combo.shares), received: units(gross * 0.97),
                              receivedAt: Date(), deadline: nil)
        }
        if ScreenshotRoute.is("combo-failed") { throw ComboProblem.noPrice }
        if ScreenshotRoute.is("combo-moved") { hasMoved = true }
        if ScreenshotRoute.is("combo-done") {
            quote = made
            pricedKey = request.key
            transaction = "0x" + String(repeating: "d3", count: 32)
            phase = .done
        }
        return made
    }
    #endif
}

// MARK: - Around a trade

/// Wraps a screen that trades: keeps its price going while it is open, and
/// shows how it ended.
struct ComboTrading<Content: View>: View {
    let ticket: ComboTicket
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch ticket.phase {
            case .done:
                if let quote = ticket.quote, let request = ticket.request {
                    ComboReceipt(request: request, quote: quote, transaction: ticket.transaction) {
                        chrome?.go(to: .portfolio)
                        close()
                    } done: { close() }
                        .transition(.opacity)
                }
            case .unsure:
                StateView(icon: "clock", title: "Still going through",
                          message: "Polymarket has your order but hasn’t confirmed it yet. It shows in Portfolio when it’s final, so check there before trying again.",
                          actionTitle: "See Portfolio", action: { chrome?.go(to: .portfolio); close() }, mood: .hmm)
            default:
                content()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(ticket.isTrading)
        .toolbar(ticket.phase == .done ? .hidden : .automatic, for: .navigationBar)
        .interactiveDismissDisabled(ticket.phase == .sending)
        .task(id: ticket.round) { await ticket.run() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: ticket.pause()
            case .active: if ticket.phase == .lapsed { ticket.restart() }
            default: break
            }
        }
        .onChange(of: ticket.phase) { _, phase in
            let on = environment.settings.hapticsEnabled
            switch phase {
            case .failed: Haptics.error(enabled: on)
            case .unsure: Haptics.warning(enabled: on)
            default: break
            }
        }
        .onChange(of: ticket.hasMoved) { _, moved in
            if moved { Haptics.warning(enabled: environment.settings.hapticsEnabled) }
        }
    }
}

/// The button at the bottom, whatever the price is doing. Always the same
/// height, so nothing above it moves.
struct ComboTradeButton: View {
    let ticket: ComboTicket
    let isBuy: Bool

    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        switch ticket.phase {
        case .lapsed, .failed(_, canRetry: true):
            Button("Get a new price") { ticket.restart() }
                .buttonStyle(.prominent(Brand.lilacLine, ink: Brand.onLilacLine, height: 56))
        case .sending:
            Button {} label: {
                HStack(spacing: Layout.Space.s) {
                    ProgressView().tint(Brand.onLilacLine)
                    Text(isBuy ? "Buying" : "Selling")
                }
            }
            .buttonStyle(.prominent(Brand.lilacLine, ink: Brand.onLilacLine, height: 56))
            .disabled(true)
            .buttonLoading(true)
        default:
            let quote = ticket.phase == .priced ? ticket.current : nil
            // While the next price is on its way the button keeps its look
            // for a held finger, and waits for the rest.
            HoldButton(title: quote == nil && ticket.phase == .asking ? "Getting a price"
                       : isBuy ? "Hold to buy" : "Hold to sell",
                       token: quote?.id,
                       stands: quote.map { $0.receivedAt...max($0.receivedAt, $0.expires) },
                       hapticsEnabled: environment.settings.hapticsEnabled,
                       pressing: { ticket.isHeld = $0 }) {
                ticket.isHeld = false
                ticket.trade()
            }
        }
    }
}

// MARK: - Cashing out

/// Selling a held combo: what it brings in, against what it cost.
struct ComboSellView: View {
    let combo: ComboPosition
    let close: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var ticket: ComboTicket?

    var body: some View {
        Group {
            if let ticket {
                Observing { ComboTrading(ticket: ticket, close: close) { Observing { offer(ticket) } } }
            } else { Color.clear }
        }
        .navigationTitle("Cash out")
        .onAppear {
            guard ticket == nil else { return }
            let made = ComboTicket(environment: environment)
            made.update(.sell(combo))
            ticket = made
        }
    }

    private func offer(_ ticket: ComboTicket) -> some View {
        let quote = ticket.current
        let profit = quote.map { $0.dollars - combo.paid }
        return ScrollView {
            VStack(spacing: Layout.Space.xxl) {
                VStack(spacing: Layout.Space.s) {
                    Text(quote == nil ? "Asking traders for an offer" : "You get")
                        .font(Typography.callout)
                        .foregroundStyle(Brand.inkSecondary)
                    Text(quote.map { Format.currency($0.dollars) } ?? "$00.00")
                        .font(Typography.amountHero)
                        .tracking(Typography.heroTracking)
                        .foregroundStyle(Brand.ink)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .opacity(quote == nil ? 0 : 1)
                        .overlay {
                            if quote == nil { SkeletonBlock(width: 200, height: 52, cornerRadius: Layout.Radius.medium) }
                        }
                    Text(profit.map { "\(Format.currency($0, showSign: true)) · \(Format.returnRate($0 / max(combo.paid, 0.01)))" } ?? " ")
                        .font(Typography.bodyMedium.monospacedDigit())
                        .foregroundStyle((profit ?? 0) >= 0 ? Brand.yesInk : Brand.noInk)
                        .contentTransition(.numericText())
                }
                .animation(Motion.value, value: quote?.id)
                .opacity(ticket.phase == .asking && quote != nil ? 0.55 : 1)
                .animation(Motion.quick, value: ticket.phase)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)

                VStack(spacing: 0) {
                    ComboLine(name: "You paid", value: Format.currency(combo.paid)).frame(minHeight: 44)
                    DottedRule()
                    ComboLine(name: "If you keep it, it could pay", value: Format.currency(combo.fullPayout)).frame(minHeight: 44)
                    DottedRule()
                    ComboLine(name: "Shares", value: Format.shares(combo.shares)).frame(minHeight: 44)
                    DottedRule()
                    ComboLine(name: "Polymarket fee, included", value: quote.map { Format.currency($0.fees) } ?? "—").frame(minHeight: 44)
                }
                if ticket.hasMoved { InlineNotice(message: "The offer dropped, so nothing was sold. Hold again if you still want it.", kind: .info) }
                if case .failed(let problem, _) = ticket.phase {
                    InlineNotice(message: "\(problem.title). \(problem.message)", kind: problem.isCalm ? .info : .error)
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.vertical, Layout.Space.xxl)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom) {
            ComboTradeButton(ticket: ticket, isBuy: false)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.s)
                .padding(.bottom, Layout.Space.m)
                .frame(maxWidth: 560)
        }
    }
}

// MARK: - The receipt

struct ComboReceipt: View {
    let request: ComboTicket.Request
    let quote: ComboQuote
    let transaction: String?
    let portfolio: () -> Void
    let done: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fed: CGFloat = 0
    @State private var paperHeight: CGFloat = 560
    private let palette = ReceiptPalette.fallback
    @State private var printedAt = Date()

    private var names: [String] {
        switch request {
        case .buy(let legs, _): legs.map(\.name)
        case .sell(let combo): combo.legs.map(\.name)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width - Layout.gutter * 2, 420)
            VStack(spacing: 0) {
                Label(request.isBuy ? "Combo bought" : "Combo sold", systemImage: "checkmark.circle.fill")
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(palette.deep)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .padding(.vertical, Layout.Space.l)
                    .accessibilityAddTraits(.isHeader)
                RoundedRectangle(cornerRadius: PrinterSlot.height / 2, style: .continuous)
                    .fill(palette.deep.opacity(0.62))
                    .overlay(alignment: .bottom) {
                        Capsule().fill(.black.opacity(0.42))
                            .frame(width: width + Layout.Space.xs, height: 3)
                            .padding(.bottom, PrinterSlot.lip - 2)
                    }
                    .frame(width: width + Layout.Space.l, height: PrinterSlot.height)
                    .overlay(alignment: .topTrailing) {
                        if environment.settings.showsPip && fed > 0.92 {
                            PipView(pose: .celebrate, size: 84)
                                .offset(x: -Layout.Space.xl, y: -84 * 0.8)
                                .transition(.opacity.combined(with: .scale(scale: 0.6, anchor: .bottom)))
                                .allowsHitTesting(false)
                        }
                    }
                    .animation(reduceMotion ? nil : Motion.expressive, value: fed > 0.92)
                    .zIndex(1)
                    .accessibilityHidden(true)
                ScrollView {
                    paper
                        .frame(width: width)
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { paperHeight = $0 }
                        .offset(y: -(1 - fed) * paperHeight)
                        .frame(height: paperHeight * fed, alignment: .bottom)
                        .clipped()
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, Layout.Space.xxl)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .mask {
                    VStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: Layout.Space.xxl)
                    }
                }
                .padding(.top, -PrinterSlot.lip)
                HStack(spacing: Layout.Space.s) {
                    Button("See Portfolio", action: portfolio)
                        .buttonStyle(.prominent(palette.deep.opacity(0.35), ink: palette.pill, height: PrinterSlot.control))
                    Button("Done", action: done)
                        .buttonStyle(.prominent(palette.pill, ink: palette.deep, height: PrinterSlot.control))
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, Layout.gutter)
                .padding(.bottom, Layout.Space.l)
                .opacity(fed > 0.92 ? 1 : 0)
                .animation(reduceMotion ? nil : Motion.expressive, value: fed > 0.92)
            }
        }
        .background {
            LinearGradient(stops: [.init(color: palette.top, location: 0.42), .init(color: palette.bottom, location: 0.78)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .task {
            guard fed == 0 else { return }
            printedAt = Date()
            let haptics = environment.settings.hapticsEnabled
            await ReceiptPrinting.run(haptics: haptics, sounds: environment.settings.soundsEnabled,
                                      reduceMotion: reduceMotion) { fed = $0 }
            Haptics.celebrate(enabled: haptics)
        }
        .onDisappear { SoundEffect.receiptPrinter.stop() }
    }

    private var paper: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Layout.Space.s) {
                PulseMark(size: 20)
                Text("Pulse").font(Typography.bodyMedium)
                Spacer(minLength: Layout.Space.m)
                Text(printedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(Typography.caption.monospacedDigit())
                    .foregroundStyle(Paper.secondary)
            }
            .padding(.bottom, Layout.Space.m)
            PerforatedRule()
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                Text(ComboWords.name(request.count))
                    .font(Typography.captionMedium)
                    .foregroundStyle(Paper.secondary)
                ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                    HStack(alignment: .firstTextBaseline, spacing: Layout.Space.m) {
                        Text("\(index + 1)").foregroundStyle(Paper.secondary).monospacedDigit()
                        Text(name).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(Typography.subheadlineMedium)
                }
            }
            .padding(.vertical, Layout.Space.l)
            PerforatedRule()
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text(request.isBuy ? "Pays \(ComboWords.ifAllRight(request.count))" : "You received")
                    .font(Typography.caption)
                    .foregroundStyle(Paper.secondary)
                Text(Format.currency(request.isBuy ? quote.shares : quote.dollars))
                    .font(Typography.amountHero)
                    .tracking(Typography.heroTracking)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .padding(.vertical, Layout.Space.l)
            .accessibilityElement(children: .combine)
            PerforatedRule()
            VStack(spacing: 0) {
                ForEach(Array(details.enumerated()), id: \.offset) { index, line in
                    if index > 0 { DottedRule(color: Paper.rule) }
                    HStack(alignment: .firstTextBaseline, spacing: Layout.Space.m) {
                        Text(line.0).foregroundStyle(Paper.secondary)
                        Spacer(minLength: 0)
                        Text(line.1).monospacedDigit()
                    }
                    .font(Typography.subheadline)
                    .frame(minHeight: 36)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, Layout.Space.m)
            PerforatedRule()
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                OrderPulse(seed: transaction ?? quote.quoteId).frame(height: 30)
                HStack {
                    Text("Traded on Polymarket · Polygon")
                    Spacer()
                    if let transaction { Text(EthereumAddress.short(transaction)).monospacedDigit() }
                }
                .font(Typography.caption)
                .foregroundStyle(Paper.secondary)
            }
            .padding(.top, Layout.Space.l)
        }
        .foregroundStyle(Paper.ink)
        .padding(.horizontal, Layout.Space.l)
        .padding(.top, Layout.Space.l)
        .padding(.bottom, Layout.Space.xl)
        .background { TornEdge().fill(Paper.fill).shadow(color: .black.opacity(0.18), radius: 18, y: 12) }
        .environment(\.colorScheme, .light)
    }

    private var details: [(String, String)] {
        switch request {
        case .buy:
            [("You paid", Format.currency(quote.dollars)),
             ("Multiplier", Format.multiplier(ComboEstimate(quote: quote).multiplier)),
             ("Return", Format.returnRate(ComboEstimate(quote: quote).returnRate)),
             ("Fee, included", Format.currency(quote.fees)),
             ("Price per share", Format.tradePrice(quote.pricePerShare)),
             ("If any one is wrong", "$0.00")]
        case .sell(let combo):
            [("Shares sold", Format.shares(quote.shares)),
             ("You had paid", Format.currency(combo.paid)),
             ("Result", "\(Format.currency(quote.dollars - combo.paid, showSign: true)) · \(Format.returnRate((quote.dollars - combo.paid) / max(combo.paid, 0.01)))"),
             ("Fee, included", Format.currency(quote.fees))]
        }
    }
}
