import SwiftUI
import Observation
import PulseCore

/// One attempt to buy or sell a combo: gets a price, keeps it fresh while
/// the person looks at it, and follows the trade to its end.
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
    }

    enum Phase: Equatable {
        case asking
        case priced
        /// The screen was left alone long enough that it stopped asking.
        case lapsed
        case sending
        case done
        /// Accepted, but its end wasn't seen.
        case unsure
        case failed(ScreenProblem, canRetry: Bool)
    }

    let request: Request
    private(set) var phase: Phase = .asking
    /// The latest price. Stays through the next one's wait, dimmed.
    private(set) var quote: ComboQuote?
    private(set) var transaction: String?
    /// Bumped to start asking again.
    private(set) var round = 0

    /// Prices asked for before it waits to be told to go on: about half a
    /// minute. Polymarket allows fifteen a minute.
    private static let limit = 6

    @ObservationIgnored private let combos: ComboService
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let draft: ComboDraftStore
    @ObservationIgnored private var key: (signer: EthereumSigner, account: TradingAccount)?

    init(request: Request, environment: AppEnvironment) {
        self.request = request
        combos = environment.combos
        session = environment.session
        draft = environment.comboDraft
    }

    func restart() {
        phase = .asking
        round += 1
    }

    /// Leaving the app ends the wait and puts the key away.
    func pause() {
        guard phase == .asking || phase == .priced else { return }
        key = nil
        phase = .lapsed
    }

    func run() async {
        guard phase == .asking else { return }
        do {
            // Any Face ID prompt comes now: a price lasts five seconds.
            if key == nil { key = try await unlock() }
            for _ in 0..<Self.limit {
                phase = .asking
                let next = try await ask()
                guard !Task.isCancelled, phase == .asking else { return }
                quote = next
                phase = .priced
                try await Task.sleep(for: .seconds(max(0, next.expires.timeIntervalSinceNow)))
                guard phase == .priced else { return }
            }
            phase = .lapsed
        } catch is CancellationError {
            // Left mid-price: coming back must not show it as still standing.
            if phase == .priced { phase = .lapsed }
        } catch SignerError.signingFailed {
            // Face ID was turned down. Nothing went wrong.
            phase = .lapsed
        } catch {
            guard !Task.isCancelled, error as? APIError != .cancelled else { return }
            fail(error)
        }
    }

    private func unlock() async throws -> (signer: EthereumSigner, account: TradingAccount)? {
        #if DEBUG
        if DemoAccount.isOn { return nil }
        #endif
        return try await session.signingContext()
    }

    private func ask() async throws -> ComboQuote {
        #if DEBUG
        if DemoAccount.isOn { return try await demoQuote() }
        #endif
        return switch request {
        case .buy(let legs, let dollars): try await combos.priceToBuy(legs: legs.map(\.id), dollars: dollars)
        case .sell(let combo): try await combos.priceToSell(combo, shares: combo.shares)
        }
    }

    /// Not a child of the screen's task: once accepted, the trade goes on
    /// whatever happens to the screen.
    func accept(_ quote: ComboQuote) {
        guard phase == .priced, quote == self.quote, !quote.hasExpired(at: Date().addingTimeInterval(0.2)),
              let key else { return }
        phase = .sending
        Task {
            do {
                let accepted = try await combos.accept(quote, signer: key.signer, account: key.account)
                await follow(quote, accepted)
            } catch SignerError.signingFailed {
                // Face ID turned down at the last step. Nothing was sent.
                phase = .lapsed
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
        if request.isBuy { draft.bought() } else { draft.sold() }
        Task { await session.refreshBalances() }
    }

    private func fail(_ error: Error) {
        if let problem = error as? ComboProblem {
            let calm = problem == .priceExpired || problem == .tooManyRequests || problem == .noPrice
            let isFinal = switch problem {
            case .cannotCombine, .unsupportedWallet, .tooFewPicks, .amountTooSmall, .notEnoughMoney: true
            default: false
            }
            phase = .failed(ScreenProblem(title: problem.title, message: message(problem),
                                          icon: calm ? "hourglass" : "exclamationmark.triangle", isCalm: calm),
                            canRetry: !isFinal)
        } else {
            phase = .failed(ScreenProblem(error, fallback: "Nothing was traded. Try again."), canRetry: true)
        }
    }

    /// Names the picks that clash when Polymarket says which they are.
    private func message(_ problem: ComboProblem) -> String {
        guard case .cannotCombine(let ids) = problem, case .buy(let legs, _) = request else { return problem.message }
        let names = legs.filter { ids.contains($0.id) }.map(\.name)
        guard names.count >= 2 else { return problem.message }
        return "“\(names[0])” and “\(names[1])” rule each other out. Remove one to carry on."
    }

    #if DEBUG
    /// Screenshots only: a price near the picks' own, since the demo
    /// account has no key to ask Polymarket with.
    private func demoQuote() async throws -> ComboQuote {
        try await Task.sleep(for: .seconds(0.5))
        let units = { (value: Double) in UInt64((value * 1_000_000).rounded()) }
        let made: ComboQuote
        switch request {
        case .buy(let legs, let dollars):
            let shares = dollars * 0.97 / max(ComboDraft(legs: legs).chance * 1.02, 0.001)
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
        if ScreenshotRoute.is("combo-done") {
            quote = made
            transaction = "0x" + String(repeating: "d3", count: 32)
            phase = .done
        }
        return made
    }
    #endif
}

// MARK: - The screen

struct ComboPriceView: View {
    let request: ComboTicket.Request
    /// Closes the whole flow, after a trade.
    let close: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var ticket: ComboTicket?

    var body: some View {
        Group {
            if let ticket { Observing { content(ticket) } } else { Color.clear }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.canvas.ignoresSafeArea())
        .navigationTitle("Live price")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(ticket.map { isBusy($0.phase) } ?? false)
        .toolbar(ticket?.phase == .done ? .hidden : .automatic, for: .navigationBar)
        .interactiveDismissDisabled(ticket?.phase == .sending)
        .onAppear { if ticket == nil { ticket = ComboTicket(request: request, environment: environment) } }
        .task(id: "\(ticket != nil)\(ticket?.round ?? 0)") { await ticket?.run() }
        .onChange(of: scenePhase) { _, phase in if phase == .background { ticket?.pause() } }
        .onChange(of: ticket?.phase) { _, phase in
            let on = environment.settings.hapticsEnabled
            switch phase {
            case .failed: Haptics.error(enabled: on)
            case .unsure: Haptics.warning(enabled: on)
            default: break
            }
        }
    }

    private func isBusy(_ phase: ComboTicket.Phase) -> Bool {
        phase == .sending || phase == .done || phase == .unsure
    }

    @ViewBuilder private func content(_ ticket: ComboTicket) -> some View {
        switch ticket.phase {
        case .done:
            if let quote = ticket.quote {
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
        case let .failed(problem, canRetry):
            StateView.problem(problem, actionTitle: canRetry ? "Get a new price" : "Go back") {
                if canRetry { ticket.restart() } else { dismiss() }
            }
        case .asking, .priced, .lapsed, .sending:
            pricing(ticket)
        }
    }

    private func pricing(_ ticket: ComboTicket) -> some View {
        let isFresh = ticket.phase == .priced || ticket.phase == .sending
        return ScrollView {
            VStack(spacing: Layout.Space.xxl) {
                headline(ticket.quote)
                    .opacity(isFresh || ticket.quote == nil ? 1 : 0.35)
                    .animation(Motion.quick, value: isFresh)
                VStack(spacing: 0) {
                    ForEach(Array(lines(ticket.quote).enumerated()), id: \.offset) { index, line in
                        if index > 0 { DottedRule() }
                        ComboLine(name: line.name, value: line.value)
                            .frame(minHeight: 40)
                    }
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.xxl)
            .padding(.bottom, Layout.Space.l)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom) { controls(ticket) }
    }

    private func headline(_ quote: ComboQuote?) -> some View {
        VStack(spacing: Layout.Space.s) {
            Text(quote.map { request.isBuy ? "\(Format.currency($0.dollars)) pays" : "You get" }
                 ?? (request.isBuy ? "Asking traders" : "Asking traders for an offer"))
            Text(quote.map { Format.currency(request.isBuy ? $0.shares : $0.dollars) } ?? "$00.00")
                .font(Typography.amountHero)
                .tracking(Typography.heroTracking)
                .foregroundStyle(Brand.ink)
                .contentTransition(.numericText())
                .animation(Motion.value, value: quote?.id)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .opacity(quote == nil ? 0 : 1)
                .overlay {
                    if quote == nil { SkeletonBlock(width: 200, height: 52, cornerRadius: Layout.Radius.medium) }
                }
            Text(request.isBuy ? ComboWords.ifAllRight(request.count) : "for all your shares, after fees")
        }
        .font(Typography.callout)
        .foregroundStyle(Brand.inkSecondary)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private struct Line { let name: String; let value: String }

    private func lines(_ quote: ComboQuote?) -> [Line] {
        let dash = "—"
        switch request {
        case .buy(let legs, _):
            return legs.map { Line(name: $0.name, value: Format.probability($0.chance)) } + [
                Line(name: "Price per share", value: quote.map { Format.tradePrice($0.pricePerShare) } ?? dash),
                Line(name: "Polymarket fee, included", value: quote.map { Format.currency($0.fees) } ?? dash)
            ]
        case .sell(let combo):
            return [
                Line(name: "Shares", value: Format.shares(combo.shares)),
                Line(name: "You paid", value: Format.currency(combo.paid)),
                Line(name: "Result", value: quote.map { Format.currency($0.dollars - combo.paid, showSign: true) } ?? dash),
                Line(name: "Polymarket fee, included", value: quote.map { Format.currency($0.fees) } ?? dash)
            ]
        }
    }

    // MARK: Controls

    private func controls(_ ticket: ComboTicket) -> some View {
        VStack(spacing: Layout.Space.m) {
            countdown(ticket)
            if ticket.phase == .lapsed {
                Button("Get a new price") { ticket.restart() }
                    .buttonStyle(.prominent(Brand.lilacLine, ink: Brand.onLilacLine, height: 56))
            } else if ticket.phase == .sending {
                Button {} label: {
                    HStack(spacing: Layout.Space.s) {
                        ProgressView().tint(Brand.onLilacLine)
                        Text(request.isBuy ? "Buying" : "Selling")
                    }
                }
                .buttonStyle(.prominent(Brand.lilacLine, ink: Brand.onLilacLine, height: 56))
                .disabled(true)
                .buttonLoading(true)
            } else {
                HoldButton(title: request.isBuy ? "Hold to buy" : "Hold to sell",
                           token: ticket.phase == .priced ? ticket.quote?.id : nil,
                           hapticsEnabled: environment.settings.hapticsEnabled) {
                    if let quote = ticket.quote { ticket.accept(quote) }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .padding(.bottom, Layout.Space.m)
        .frame(maxWidth: 560)
    }

    /// How long the price still stands, always in the same space.
    private func countdown(_ ticket: ComboTicket) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: ticket.phase != .priced)) { context in
            let quote = ticket.phase == .priced ? ticket.quote : nil
            let left = quote.map { max(0, $0.expires.timeIntervalSince(context.date)) } ?? 0
            let whole = quote.map { max(0.1, $0.expires.timeIntervalSince($0.receivedAt)) } ?? 1
            VStack(spacing: Layout.Space.s) {
                HStack {
                    Text(caption(ticket.phase))
                    Spacer(minLength: Layout.Space.s)
                    if quote != nil {
                        let seconds = Int(left.rounded(.up))
                        Text(seconds == 1 ? "1 second" : "\(seconds) seconds")
                            .foregroundStyle(Brand.ink)
                            .monospacedDigit()
                    }
                }
                .font(Typography.footnote)
                .foregroundStyle(Brand.inkSecondary)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Brand.cardSunken)
                        Capsule().fill(Brand.lilacLine).frame(width: geo.size.width * left / whole)
                    }
                }
                .frame(height: 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption(ticket.phase))
    }

    private func caption(_ phase: ComboTicket.Phase) -> String {
        switch phase {
        case .asking: "Getting the best price"
        case .priced: "Price held for"
        case .sending: "Waiting for Polymarket to confirm"
        default: "This price has run out"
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
             ("Fee, included", Format.currency(quote.fees)),
             ("Price per share", Format.tradePrice(quote.pricePerShare)),
             ("If any one is wrong", "$0.00")]
        case .sell(let combo):
            [("Shares sold", Format.shares(quote.shares)),
             ("You had paid", Format.currency(combo.paid)),
             ("Result", Format.currency(quote.dollars - combo.paid, showSign: true)),
             ("Fee, included", Format.currency(quote.fees))]
        }
    }
}
