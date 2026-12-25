import SwiftUI
import PulseCore

/// The order entry sheet.
///
/// The system sheet — Liquid Glass at its edges, the market dimmed behind —
/// with content on solid surfaces and every control in glass. Green and red
/// appear only where they mean Yes and No; everything else is ink, and the
/// one action that sends money is the darkest thing on the sheet.
///
/// The ordering is deliberate: choose the outcome, choose the side, then the
/// amount, and only then see what it costs. The quote sits directly under
/// the amount so the consequence of a keystroke is visible without scrolling,
/// and the confirm step renders the very same `PreparedOrder` that gets
/// signed — nothing is recomputed between seeing it and sending it.
struct TradeSheet: View {
    @HotReloadObserver private var hotReload
    let request: TradeRequest

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var model: TradeViewModel?
    @State private var showsSignIn = false
    @FocusState private var focus: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var segments
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The sheet's height: on the smallest iPhones the same parts sit closer.
    @State private var sheetHeight: CGFloat = 0
    private var isShort: Bool { sheetHeight > 0 && sheetHeight < 700 }
    /// Short of room for everything at once: the risk line scrolls with the
    /// rest instead of standing in the bar.
    private var isTight: Bool { isShort || typeSize.isAccessibilitySize }

    private enum Field: Hashable { case amount, limitPrice, limitShares }

    private var theme: Palette.Theme { Palette.brand }
    private var ink: Color { theme.onField }
    private var isYes: Bool { request.isYes }
    /// The outcome's own colour: green for Yes, red for No.
    private var outcomeTint: Color { isYes ? Brand.yes : Brand.no }
    /// The other side of this market, for "If No, you lose…".
    private var otherLabel: String {
        let labels = request.market.outcomeLabels
        return isYes ? (labels.count > 1 ? labels[1] : "No") : (labels.first ?? "Yes")
    }

    var body: some View {
        ZStack {
            if let model {
                content(model)
                    // Edit → review → result move as steps, not cuts.
                    .animation(reduceMotion ? nil : Motion.phase, value: step(model))
            } else {
                ProgressView()
                    .tint(ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .interactiveDismissDisabled(model?.phase == .submitting)
        .background(Brand.canvas.ignoresSafeArea())
        .interactiveDismissDisabled(model?.phase == .submitting)
        .onChange(of: environment.session.canTrade) { _, _ in model?.recalculate() }
        .onChange(of: environment.session.availableBalance) { _, _ in model?.recalculate() }
        .task(id: model?.phase == .editing) {
            // The quote follows the book every 2 seconds while editing.
            guard model?.phase == .editing else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                await model?.refreshBook()
            }
        }
        .task(id: environment.session.address) {
            if model == nil || model?.phase == .editing || model?.phase == .confirming {
                model = TradeViewModel(
                    request: request,
                    clob: environment.clob,
                    data: environment.data,
                    trading: environment.trading,
                    session: environment.session,
                    settings: environment.settings
                )
                guard let current = model else { return }
                await current.load()
                guard !Task.isCancelled, current === model else { return }
                #if DEBUG
                if let amount = ScreenshotRoute.amount, ScreenshotRoute.result == nil {
                    model?.amountText = amount
                    model?.recalculate()
                    return
                }
                if let result = ScreenshotRoute.result {
                    try? await Task.sleep(for: .seconds(1))
                    if result == "bought" || result == "sold" {
                        model?.showScreenshotResult(result == "sold" ? "selling" : "processing")
                        do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    }
                    model?.showScreenshotResult(result)
                    return
                }
                #endif
            }
        }
    }

    /// The visible step, for animating between them.
    private func step(_ model: TradeViewModel) -> Int {
        switch model.phase {
        case .editing: 0
        case .submitting: 2
        case .confirming: 1
        case .succeeded, .failed, .uncertain: 3
        }
    }

    private var stepTransition: AnyTransition {
        // Reduce Motion: a cross-fade, no sideways travel.
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 28)),
            removal: .opacity.combined(with: .offset(x: -28))
        )
    }

    @ViewBuilder
    private func content(_ model: TradeViewModel) -> some View {
        switch model.phase {
        case .submitting, .succeeded, .failed, .uncertain:
            OrderResultView(phase: model.phase, market: identityLine,
                            request: request, side: model.side,
                            order: model.prepared) {
                if case .failed = model.phase { model.reset() }
                else { dismiss() }
            }
            .id(step(model))
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
        case .confirming:
            confirmation(model)
                .transition(stepTransition)
        case .editing:
            editor(model)
                .transition(stepTransition)
        }
    }

    // MARK: Editor

    private func editor(_ model: TradeViewModel) -> some View {
        @Bindable var model = model

        return VStack(spacing: 0) {
            handle

            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: isShort ? Layout.Space.s : Layout.Space.l) {
                    marketCard(model)
                    sideSelector(model)
                    amountField(model).id("amount")
                    if model.sharePrecisionInvalid {
                        Text("Enter shares with up to two decimal places.")
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.noInk)
                    }
                    quotePanel(model)
                    Text(model.mode == .market
                         ? "Fills now at the best prices. Anything that can’t fill is cancelled."
                         : "Fills at your price or better. Stays open until it fills or you cancel.")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if model.side == .sell, model.canTrade, model.holdingsUnavailable, !model.isLoadingBook {
                        InlineNotice(message: "Couldn’t verify your shares. Check Portfolio before selling.",
                                     actionTitle: "Retry") {
                            Task { await model.load() }
                        }
                    }
                    if let issue = model.blockingIssue, model.mode == .limit || !model.amountText.isEmpty {
                        issueBanner(issue)
                    }

                    // Signed out, the action bar itself offers sign-in; this
                    // panel is for a wallet that exists but isn't ready.
                    if !model.canTrade, !isSignedOut { connectPrompt }
                    if isTight { riskLine }
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.bottom, Layout.Space.xl)
            }
            // At the largest text sizes the question fills the page: the
            // first key brings the amount being typed into view.
            .onChange(of: model.amountText) { _, _ in
                guard typeSize.isAccessibilitySize else { return }
                withAnimation(reduceMotion ? nil : Motion.standard) { proxy.scrollTo("amount", anchor: .top) }
            }
            }
            .scrollDismissesKeyboard(.interactively)
            // At accessibility sizes the sheet's text fills the space
            // under the action bar; a hard edge keeps the two from reading
            // through each other.
            .scrollEdgeEffectStyle(typeSize.isAccessibilitySize ? .hard : .soft, for: .bottom)
            // The keys stand in the bar with the button, so all twelve are
            // always on screen, whatever the phone or the text size.
            .safeAreaBar(edge: .bottom) {
                VStack(spacing: 0) {
                    if model.mode == .market {
                        AmountKeypad(text: $model.amountText, haptics: environment.settings.hapticsEnabled,
                                     rowHeight: isShort || isSignedOut ? 40 : 44)
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .padding(.horizontal, Layout.gutter)
                            .padding(.top, Layout.Space.xs)
                    }
                    actionBar(model)
                }
                // Solid: a figure sliding under the keys read as part of them.
                .background(Brand.canvas)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
            // The tallest it has been: a keyboard rising doesn't make the phone small.
            sheetHeight = max(sheetHeight, $0)
        }
    }

    /// A glass close button and the sheet's title, the way system sheets
    /// lay out their own bar.
    private var handle: some View {
        ZStack {
            Text(sheetTitle)
                .font(Typography.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 48)
                .tracking(Typography.displayTracking / 2)
                .foregroundStyle(ink)
            HStack {
                CircleIconButton(systemName: "xmark", accessibilityLabel: "Cancel") { dismiss() }
                    .disabled(model?.phase == .submitting)
                Spacer()
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.m)
        .padding(.bottom, Layout.Space.s)
    }

    private var sheetTitle: String {
        guard let model else { return "Trade" }
        if model.isReviewing || model.phase == .confirming { return "Review" }
        return model.side == .buy ? "Buy \(request.outcomeLabel)" : "Sell \(request.outcomeLabel)"
    }

    private func marketCard(_ model: TradeViewModel) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            identity
            DottedRule()
            if model.bookUnavailable {
                Label("Prices unavailable · Retrying…", systemImage: "arrow.clockwise")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
            } else if model.mode == .market {
                priceLine(model)
            } else {
                // Setting your own price is where the book helps.
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.s))
                    : AnyLayout(HStackLayout(spacing: Layout.Space.s))
                layout {
                    priceCell("Best bid", model.book.bestBid, active: model.side == .sell)
                    priceCell("Best ask", model.book.bestAsk, active: model.side == .buy)
                    priceCell("Spread", model.book.spread, active: false)
                }
            }
        }
        .padding(.bottom, Layout.Space.s)
        .overlay(alignment: .bottom) { DottedRule() }
    }

    /// What a market order pays, said the way people say it: the price per
    /// share and the chance it stands for. Bid, ask and spread are for
    /// setting your own price, so they live under Limit.
    private func priceLine(_ model: TradeViewModel) -> some View {
        let isBuy = model.side == .buy
        let price = isBuy ? model.book.bestAsk : model.book.bestBid
        // One under the other at the accessibility sizes, where "chance"
        // broke across two lines.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Layout.Space.s))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.s) {
            Text(isBuy ? "Buy at" : "Sell at")
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
            Text(Format.tradePrice(price))
                .font(Typography.bodyMedium.monospacedDigit())
                .foregroundStyle(ink)
                .numericValue(price ?? 0)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: Layout.Space.s) }
            if let price, price > 0, price < 1 {
                Text("\(Int((price * 100).rounded()))% chance")
                    .font(Typography.callout.monospacedDigit())
                    .foregroundStyle(isYes ? Brand.yesInk : Brand.noInk)
            }
        }
        .frame(minHeight: 28)
        .accessibilityElement(children: .combine)
    }

    private func priceCell(_ title: String, _ price: Double?, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xxs) {
            Text(title).font(Typography.caption).foregroundStyle(Brand.inkSecondary)
            Text(Format.tradePrice(price))
                .font(Typography.bodyMedium.monospacedDigit())
                .foregroundStyle(active ? Brand.ink : Brand.inkSecondary)
                .numericValue(price ?? 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Layout.Space.s)
        .background(Brand.canvas.opacity(active ? 0.88 : 0), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var identity: some View {
        // At the accessibility text sizes the question goes under its picture
        // and gets the full width instead of a word per line. The price is on
        // the next line, once: "Buy at 17.8¢".
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.s))
            : AnyLayout(HStackLayout(spacing: Layout.Space.m))
        return layout {
            MarketArt(
                url: request.event.imageURL,
                category: request.event.category,
                fallbackText: request.event.displayTitle,
                size: 40,
                cornerRadius: 12
            )
            // The question, then which outcome: two lines that each end
            // cleanly, never one line cut in the middle of a word.
            VStack(alignment: .leading, spacing: 0) {
                Text(identityQuestion)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(Brand.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let identityOutcome {
                    Text(identityOutcome)
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(identityLine), \(request.outcomeLabel)")
    }

    private var identityQuestion: String {
        request.event.isLadder
            ? request.event.title(filling: request.market.displayTitle)
            : request.event.displayTitle
    }

    /// The outcome inside a multi-outcome event; a ladder's strike is
    /// already in its question.
    private var identityOutcome: String? {
        guard request.event.isMultiOutcome, !request.event.isLadder else { return nil }
        let outcome = request.market.displayTitle
        // A game's winner market is often titled as the game itself: saying
        // "Mavericks vs. Warriors" twice tells you nothing.
        let same = outcome.trimmingCharacters(in: .whitespaces)
            .caseInsensitiveCompare(identityQuestion.trimmingCharacters(in: .whitespaces)) == .orderedSame
        return same ? nil : outcome
    }

    private var identityLine: String {
        [identityQuestion, identityOutcome].compactMap { $0 }.joined(separator: ", ")
    }

    /// Side and order type, on one line.
    ///
    /// Buy and sell is a filled ink segment — consequential enough for a
    /// target you cannot miss. Market and limit is a pair of words with a
    /// line under the chosen one: a setting, not an action.
    private func sideSelector(_ model: TradeViewModel) -> some View {
        @Bindable var model = model

        // One line; at accessibility sizes, two, so neither control is
        // squeezed to nothing.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.m))
            : AnyLayout(HStackLayout(spacing: Layout.Space.l))

        return layout {
            HStack(spacing: 0) {
                sidePill("Buy", side: .buy, model: model)
                sidePill("Sell", side: .sell, model: model)
            }
            .padding(Layout.Space.xxs)
            .background(Capsule().fill(Brand.card))
            .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 190)

            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }

            HStack(spacing: Layout.Space.l) {
                ForEach(TradeViewModel.Mode.allCases) { mode in
                    let selected = model.mode == mode
                    Button {
                        withAnimation(Motion.quick) {
                            model.mode = mode
                            model.recalculate()
                        }
                        Haptics.selection(enabled: environment.settings.hapticsEnabled)
                    } label: {
                        VStack(spacing: Layout.Space.xs) {
                            Text(mode.rawValue)
                                .font(Typography.subheadlineMedium)
                                .foregroundStyle(selected ? ink : Brand.inkTertiary)
                            ZStack {
                                Capsule().fill(Color.clear).frame(height: 2)
                                if selected {
                                    Capsule()
                                        .fill(ink)
                                        .frame(height: 2)
                                        .matchedGeometryEffect(id: "mode", in: segments)
                                }
                            }
                        }
                        .fixedSize()
                        .frame(minHeight: Layout.Size.minimumTapTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }
        }
    }

    private func sidePill(
        _ title: String, side: OrderSide, model: TradeViewModel
    ) -> some View {
        let selected = model.side == side

        // Ink, not green and red: buy and sell are not Yes and No.
        return Button {
            withAnimation(Motion.quick) {
                guard model.side != side else { return }
                model.amountText = ""
                model.limitSharesText = ""
                model.side = side
                model.recalculate()
            }
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
        } label: {
            Label(title, systemImage: side == .buy ? "arrow.down.left" : "arrow.up.right")
                .font(Typography.subheadlineMedium)
                .foregroundStyle(selected ? Brand.onAccent : Brand.inkSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Layout.Space.s)
                .frame(minHeight: 44)
                .background {
                    if selected {
                        Capsule()
                            .fill(Brand.ink)
                            .matchedGeometryEffect(id: "side", in: segments)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    // MARK: Amount

    /// The amount's size: full until it would crowd the sheet, then a step
    /// smaller for every few more characters.
    static func amountFont(characters: Int) -> Font {
        let size: CGFloat = switch characters {
        case ...6: Typography.Size.figure
        case 7...8: Typography.Size.figure * 0.8
        case 9...10: Typography.Size.figure * 0.65
        default: Typography.Size.figure * 0.5
        }
        return BrandFont.display(.semibold, size: size, relativeTo: .largeTitle).monospacedDigit()
    }

    /// The amount is the sheet: one large figure in the middle, what you
    /// have under it, and a row of round numbers to reach for.
    private func amountField(_ model: TradeViewModel) -> some View {
        @Bindable var model = model
        let isBuy = model.side == .buy

        return VStack(spacing: Layout.Space.s) {
            if model.mode == .market {
                if !isShort {
                    Text(isBuy ? "You spend" : "You sell")
                        .font(Typography.footnote)
                        .foregroundStyle(Brand.inkTertiary)
                }

                // The "$" and the digits share one size, stepped down only
                // as the number grows. The field sits over a hidden copy of
                // its own text, so it is exactly as wide as what's typed and
                // never shrinks its digits to fit (a scale factor on a text
                // field does, which left "$" large and "5" small).
                let amountFont = Self.amountFont(characters: model.amountText.count + (isBuy ? 1 : 0))
                HStack(alignment: .firstTextBaseline, spacing: isBuy ? Layout.Space.xxs : Layout.Space.s) {
                    if isBuy {
                        Text("$")
                            .font(amountFont)
                            .foregroundStyle(model.amountText.isEmpty ? Brand.inkTertiary : ink)
                    }
                    Text(model.amountText.isEmpty ? "0" : model.amountText)
                        .font(amountFont)
                        .tracking(Typography.heroTracking)
                        .foregroundStyle(model.amountText.isEmpty ? Brand.inkTertiary : ink)
                        .contentTransition(.numericText())
                        .onChange(of: model.amountText) { _, _ in model.recalculate() }
                        .accessibilityLabel(isBuy ? "Amount to spend, in dollars" : "Shares to sell")
                        .accessibilityValue(model.amountText.isEmpty ? "0" : model.amountText)
                    if !isBuy {
                        Text(model.amount == 1 ? "share" : "shares")
                            .font(Typography.title2)
                            .foregroundStyle(Brand.inkTertiary)
                    }
                }
                .lineLimit(1)
                .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: model.amountText.count)
                .frame(maxWidth: .infinity)

                // On the smallest iPhones the two lines share one place: the
                // balance until there's an amount, then what it wins.
                if !isShort || model.prepared != nil { outcomePreview(model) }
                if !isShort || model.prepared == nil {
                    Text(isShort ? "\(availabilityText(model)) · $1 minimum" : availabilityText(model))
                        .font(Typography.footnote.monospacedDigit())
                        .foregroundStyle(Brand.inkTertiary)
                }

            } else {
                HStack {
                    Text(isBuy ? "Limit buy" : "Limit sell")
                        .font(Typography.subheadlineMedium)
                        .foregroundStyle(ink)
                    Spacer()
                    Text(availabilityText(model))
                        .font(Typography.footnote.monospacedDigit())
                        .foregroundStyle(Brand.inkTertiary)
                }
                limitFields(model)
            }
            if model.mode == .market || !isBuy {
                // Two columns at accessibility sizes, so the chips stay legible.
                let columns = typeSize.isAccessibilitySize ? 2 : 4
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Layout.Space.s), count: columns)) {
                    ForEach(chips(model), id: \.self) { preset in
                        let isMax = preset == Self.maxChip
                        let text = isMax
                            ? (model.maxSpend ?? "")
                            : isBuy
                            ? String(Int(preset))
                            : OrderValidator.sellPreset(held: model.heldShares, percent: Int(preset)) ?? ""
                        let unavailable = isMax
                            ? text.isEmpty
                            : isBuy ? (model.availableBalance.map { preset > $0 } ?? false) : text.isEmpty
                        let input = model.mode == .market ? model.amountText : model.limitSharesText
                        let selected = !text.isEmpty && input == text
                        Button {
                            if model.mode == .market {
                                model.amountText = text
                            } else {
                                model.limitSharesText = text
                            }
                            Haptics.selection(enabled: environment.settings.hapticsEnabled)
                        } label: {
                            Text(isMax ? "Max" : isBuy ? "$\(Int(preset))" : preset == 100 ? "All" : "\(Int(preset))%")
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .font(Typography.subheadlineMedium.monospacedDigit())
                                .foregroundStyle(selected ? Brand.onAccent : ink)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(Capsule().fill(selected ? Brand.ink : Brand.card))
                                .padding(.vertical, Layout.Space.xs)
                                .contentShape(Capsule())
                                .animation(Motion.quick, value: selected)
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(unavailable)
                        .opacity(unavailable ? 0.4 : 1)
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                }
                .padding(.top, Layout.Space.s)
            }
        }
        .padding(.vertical, isShort ? Layout.Space.xs : Layout.Space.m)
    }

    /// Stands for the Max chip in the row of amounts.
    private static let maxChip: Double = -1

    /// Dollar amounts and Max for a buy; shares as a share of what you hold
    /// for a sell, ending in All.
    private func chips(_ model: TradeViewModel) -> [Double] {
        model.side == .buy && model.mode == .market ? model.presets + [Self.maxChip] : model.presets
    }

    /// The line under the amount: what this buys if you're right, or what a
    /// sale brings in. Before an amount, the minimum, so the first number
    /// typed is a valid one.
    @ViewBuilder
    private func outcomePreview(_ model: TradeViewModel) -> some View {
        let isBuy = model.side == .buy
        if let order = model.prepared, isBuy, order.totalCost > 0 {
            let profit = order.payoutIfWon - order.totalCost
            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.xs) {
                Text("To win")
                    .foregroundStyle(Brand.inkSecondary)
                Text(Format.currency(order.payoutIfWon))
                    .foregroundStyle(ink)
                    .numericValue(order.payoutIfWon)
                Text(Format.currency(profit, showSign: true))
                    .foregroundStyle(profit >= 0 ? Brand.yesInk : Brand.noInk)
            }
            .font(Typography.subheadlineMedium.monospacedDigit())
            .accessibilityElement(children: .combine)
        } else if let order = model.prepared, !isBuy {
            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.xs) {
                Text("You get about")
                    .foregroundStyle(Brand.inkSecondary)
                Text(Format.currency(order.netProceeds))
                    .foregroundStyle(ink)
                    .numericValue(order.netProceeds)
            }
            .font(Typography.subheadlineMedium.monospacedDigit())
            .accessibilityElement(children: .combine)
        } else {
            Text("$1 minimum")
                .font(Typography.caption)
                .foregroundStyle(Brand.inkSecondary)
        }
    }

    private func availabilityText(_ model: TradeViewModel) -> String {
        if model.side == .buy {
            if let balance = model.availableBalance { return "\(Format.currency(balance)) available" }
            if environment.session.account == nil { return "Sign in to use your balance" }
            return environment.session.isSettingUp ? "Setting up your wallet" : "Checking your balance"
        }
        if isSignedOut { return "Sign in to see your shares" }
        if model.isLoadingBook { return "Checking your shares…" }
        if model.holdingsUnavailable { return "Shares unavailable" }
        return model.heldShares.map { "\(Format.shares($0)) held" } ?? "No position"
    }

    private func limitFields(_ model: TradeViewModel) -> some View {
        @Bindable var model = model

        return VStack(spacing: Layout.Space.m) {
            HStack(spacing: Layout.Space.m) {
                labelledField("Price", suffix: "¢") {
                    TextField("0", text: $model.limitPriceText)
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .limitPrice)
                        .onChange(of: model.limitPriceText) { _, _ in model.recalculate() }
                }
                labelledField("Shares", suffix: nil) {
                    TextField("0", text: $model.limitSharesText)
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .limitShares)
                        .onChange(of: model.limitSharesText) { _, _ in model.recalculate() }
                }
            }
            HStack {
                Text("Tick \(Format.tradePrice(model.book.tickSize ?? request.market.tickSize))")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
                if let minimum = model.minimumShares {
                    Text("Min \(Format.shares(minimum)) shares")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                }
                Spacer()
            }
        }
    }

    private func labelledField<Field: View>(
        _ label: String, suffix: String?, @ViewBuilder field: () -> Field
    ) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            Text(label)
                .font(Typography.footnote)
                .foregroundStyle(Brand.inkTertiary)
            HStack(spacing: Layout.Space.xxs) {
                field()
                    .font(Typography.currency)
                    .foregroundStyle(ink)
                    .tint(ink)
                if let suffix {
                    Text(suffix)
                        .font(Typography.currency)
                        .foregroundStyle(Brand.inkTertiary)
                }
            }
            .padding(.horizontal, Layout.Space.m)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: Layout.Radius.small + 2, style: .continuous)
                    .fill(Brand.card)
            )
        }
    }

    // MARK: Quote

    /// One line of the quote.
    private struct QuoteLine: Identifiable {
        let label: String
        let value: String
        var detail: String? = nil
        var detailTint: Color? = nil
        var tint: Color? = nil
        var emphasised = false
        var id: String { label }
    }

    /// What the order actually does, directly under the amount: a receipt
    /// set as rows on the page, a dotted rule between each.
    ///
    /// Shares and payout lead because they are what the trade is for. Fees
    /// and price impact are present but quiet — they matter, and hiding them
    /// behind a disclosure would be the dishonest choice. Before there is a
    /// quote the same rows show dashes, so nothing jumps when one arrives.
    private func quotePanel(_ model: TradeViewModel) -> some View {
        let lines = quoteLines(model)
        return VStack(spacing: 0) {
            ForEach(lines) { line in
                if line.id != lines.first?.id { DottedRule() }
                HStack(alignment: .firstTextBaseline) {
                    Text(line.label)
                        .font(Typography.callout)
                        .foregroundStyle(Brand.inkSecondary)
                    Spacer(minLength: Layout.Space.m)
                    if model.isLoadingBook && line.value == "—" {
                        SkeletonBlock(width: 56, height: 14)
                            .accessibilityHidden(true)
                    } else {
                        Text(line.value)
                            .font(line.emphasised ? Typography.currency : Typography.callout.monospacedDigit())
                            .foregroundStyle(line.tint ?? ink)
                            .numericValue(line.value)
                    }
                    if let detail = line.detail {
                        Text(detail)
                            .font(Typography.callout.monospacedDigit())
                            .foregroundStyle(line.detailTint ?? Brand.inkTertiary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, Layout.Space.m)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, Layout.Space.m)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous))
        .animation(Motion.value, value: model.prepared?.totalCost)
    }

    private func quoteLines(_ model: TradeViewModel) -> [QuoteLine] {
        let isBuy = model.side == .buy
        guard let order = model.prepared else {
            if let quote = model.blockedEstimate {
                // Blocked (too small, more than held): still show what it
                // would come to, so the reason reads against real numbers.
                return [
                    QuoteLine(label: isBuy ? "Shares" : "Shares to sell", value: Format.shares(quote.shares)),
                    QuoteLine(label: "Average price", value: Format.tradePrice(quote.averagePrice)),
                    QuoteLine(label: isBuy ? "Total cost" : "You get about",
                              value: Format.currency(quote.notional), emphasised: true)
                ]
            }
            return [
                QuoteLine(label: isBuy ? "Shares" : "Shares to sell", value: "—"),
                QuoteLine(label: model.mode == .market ? "Average price" : "Your price", value: "—"),
                QuoteLine(label: isBuy ? "Total cost" : "You get about", value: "—", emphasised: true)
            ]
        }
        var lines: [QuoteLine] = []
        if isBuy, order.totalCost > 0 {
            let profit = order.payoutIfWon - order.totalCost
            lines.append(QuoteLine(
                label: "If \(request.outcomeLabel), you get",
                value: Format.currency(order.payoutIfWon),
                detail: Format.currency(profit, showSign: true),
                detailTint: profit >= 0 ? Brand.yesInk : Brand.noInk
            ))
            // Said plainly, beside the payout rather than in a footnote:
            // what happens if the other side wins.
            lines.append(QuoteLine(
                label: "If \(otherLabel)",
                value: "−" + Format.currency(order.totalCost),
                tint: Brand.noInk
            ))
        }
        lines.append(QuoteLine(label: isBuy ? "Shares" : "Shares to sell", value: Format.shares(order.shares)))
        if let quote = order.quote {
            lines.append(QuoteLine(label: "Average price", value: Format.tradePrice(quote.averagePrice)))
        } else if !order.isMarketOrder {
            lines.append(QuoteLine(label: "Your price", value: Format.tradePrice(order.price)))
        }
        if !isBuy, let held = model.heldShares {
            lines.append(QuoteLine(label: "Shares left", value: Format.shares(max(0, held - order.shares))))
        }
        // Shown apart: Polymarket's fee, then Pulse's own.
        if order.fees.platformFee > 0 {
            lines.append(QuoteLine(label: "Polymarket fee (est.)", value: Format.currency(order.fees.platformFee)))
        }
        if order.fees.builderFee > 0 {
            lines.append(QuoteLine(label: "Pulse fee (est.)", value: Format.currency(order.fees.builderFee)))
        }
        if let quote = order.quote, let slippage = quote.slippage, slippage > 0.005 {
            lines.append(QuoteLine(
                label: "Price impact",
                value: Format.percentChange(slippage),
                tint: slippage > 0.03 ? Palette.caution : nil
            ))
        }
        lines.append(QuoteLine(
            label: isBuy ? "Total cost" : "You get about",
            value: Format.currency(isBuy ? order.totalCost : order.netProceeds),
            emphasised: true
        ))
        return lines
    }

    // MARK: Supporting

    private func issueBanner(_ issue: OrderValidator.Issue) -> some View {
        HStack(alignment: .top, spacing: Layout.Space.s) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(Palette.caution)
                .accessibilityHidden(true)
            Text(issue.message)
                .font(Typography.footnote)
                .foregroundStyle(ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(Layout.Space.m)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                .fill(Palette.caution.opacity(0.14))
        )
        .transition(.opacity)
    }

    /// Signed out, or signed in with a wallet that isn't trading-ready yet.
    private var promptTitle: String {
        let session = environment.session
        if session.regionBlocked { return "Trading isn’t available here" }
        if session.isSettingUp { return "Setting up your wallet" }
        return session.account == nil ? "Sign in to trade" : "Your wallet isn’t ready yet"
    }

    private var promptMessage: String {
        let session = environment.session
        if let region = session.region, region.blocked { return region.notice }
        if session.isSettingUp { return "One-time setup in progress. This takes under a minute." }
        if session.account != nil {
            return session.lastError ?? "Finish setup from Account (the button at the top right), then come back to trade."
        }
        return "Browsing needs no account. Placing orders does — a wallet is created for you."
    }

    private var connectPrompt: some View {
        VStack(spacing: Layout.Space.xs) {
            Text(promptTitle)
                .font(Typography.headline)
                .foregroundStyle(ink)
            Text(promptMessage)
                .font(Typography.caption)
                .foregroundStyle(Brand.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(Layout.Space.l)
        .fieldPanel(theme, radius: Layout.Radius.large)
    }

    /// No account at all, as opposed to one still being set up.
    private var isSignedOut: Bool {
        environment.session.account == nil && !environment.session.isSettingUp
    }

    @ViewBuilder
    private func actionBar(_ model: TradeViewModel) -> some View {
        if isSignedOut {
            // The one thing standing between this person and the order,
            // offered as the button itself rather than a disabled "Review".
            VStack(spacing: Layout.Space.s) {
                Button("Sign in to trade") { showsSignIn = true }
                    .buttonStyle(.primary)
                // The smallest iPhones need this line's room for the amounts.
                if !isShort {
                    Text("Browsing needs no account. A wallet is created for you.")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : nil)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                if !isTight { riskLine }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.s)
            .padding(.bottom, Layout.Space.m)
            .sheet(isPresented: $showsSignIn) { SignInView() }
        } else {
            reviewBar(model)
        }
    }

    /// The short risk line, in the bar with the button so it is always on
    /// screen, whole, at the moment of trading. In the scroll it ended up
    /// half under the bar.
    private var riskLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: Layout.Space.xs) {
            Image(systemName: "info.circle")
                .font(.system(size: 11, weight: .medium))
                .accessibilityHidden(true)
            Text(RiskNotice.shortText)
        }
        .font(Typography.caption)
        .foregroundStyle(Brand.inkTertiary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func reviewBar(_ model: TradeViewModel) -> some View {
        VStack(spacing: Layout.Space.s) {
            Button {
                focus = nil
                Haptics.impact(enabled: environment.settings.hapticsEnabled)
                model.requestConfirmation()
            } label: {
                if model.phase == .submitting {
                    ProgressView().tint(model.side == .buy ? Color.white : Brand.onAccent)
                } else {
                    Text(reviewTitle(model))
                }
            }
            .buttonStyle(primaryStyle(model))
            .disabled(!model.isReady || model.phase == .submitting)
            .buttonLoading(model.phase == .submitting)
            if !isTight { riskLine }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .padding(.bottom, Layout.Space.m)
    }

    /// Buying is tinted in the outcome's own colour, so the button you press
    /// says which side you are on; selling is the plain ink "go".
    private func primaryStyle(_ model: TradeViewModel) -> PulseButtonStyle {
        model.side == .buy ? .prominent(outcomeTint) : .primary
    }

    private func reviewTitle(_ model: TradeViewModel) -> String {
        if model.isLoadingBook { return "Checking order…" }
        let verb = model.side == .buy ? "Buy \(request.outcomeLabel)" : "Sell \(request.outcomeLabel)"
        guard let order = model.prepared else {
            if model.mode == .limit { return "Set a price and shares" }
            let typed = !model.amountText.isEmpty
            if typed { return verb }
            return model.side == .buy ? "Enter an amount" : "Choose shares to sell"
        }
        return model.side == .buy
            ? "\(verb) · \(Format.currency(order.totalCost))"
            : "\(verb) · \(Format.shares(order.shares)) \(order.shares == 1 ? "share" : "shares")"
    }

    // MARK: Confirmation

    private func confirmation(_ model: TradeViewModel) -> some View {
        VStack(spacing: 0) {
            handle

            ScrollView {
                VStack(spacing: Layout.Space.l) {
                    // The money first: what leaves, and for what.
                    VStack(spacing: Layout.Space.s) {
                        if let prepared = model.prepared {
                            Label(prepared.side == .buy ? "Estimated cost" : "Estimated proceeds",
                                  systemImage: prepared.side == .buy ? "arrow.down.left" : "arrow.up.right")
                                .font(Typography.subheadlineMedium)
                                .foregroundStyle(Brand.inkSecondary)
                            Text(Format.currency(prepared.side == .buy ? prepared.totalCost : prepared.netProceeds))
                                .font(Typography.currencyLarge)
                                .tracking(Typography.heroTracking)
                                .foregroundStyle(ink)
                            Text(prepared.side == .buy
                                 ? "for about \(Format.shares(prepared.shares)) \(request.outcomeLabel) shares"
                                 : "for \(Format.shares(prepared.shares)) \(request.outcomeLabel) shares")
                                .font(Typography.callout)
                                .foregroundStyle(Brand.inkSecondary)
                        }
                        Text("Confirm to sign on this device and send to Polymarket.")
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.inkTertiary)
                            .multilineTextAlignment(.center)
                            .padding(.top, Layout.Space.xs)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, Layout.Space.l)
                    .accessibilityElement(children: .combine)

                    identity

                    if let prepared = model.prepared {
                        OrderSummaryCard(order: prepared, theme: theme, expanded: true)
                            .padding(Layout.Space.l)
                            .background(Brand.card, in: RoundedRectangle(cornerRadius: 24))
                    }

                    RiskNotice(ink: ink)
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.bottom, Layout.Space.xl)
            }

            VStack(spacing: Layout.Space.s) {
                Button {
                    Haptics.impact(enabled: environment.settings.hapticsEnabled)
                    model.submit()
                } label: {
                    if model.phase == .submitting {
                        ProgressView().tint(model.side == .buy ? Color.white : Brand.onAccent)
                    } else {
                        Text(model.side == .buy ? "Confirm purchase" : "Confirm sale")
                    }
                }
                .buttonStyle(primaryStyle(model))
                .disabled(model.phase == .submitting || !model.isReady)
                .buttonLoading(model.phase == .submitting)

                Button("Back") { model.cancelConfirmation() }
                    .buttonStyle(.clearGlass(ink: ink, height: 48))
                    .disabled(model.phase == .submitting)
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.m)
            .padding(.bottom, Layout.Space.l)
        }
    }
}

// MARK: - Order summary

/// Renders a prepared order.
///
/// Every figure is labelled as exact or estimated. On a market order only
/// the amount spent is certain — shares and price move with the book — and
/// a confirmation screen that implies otherwise is lying about money.
struct OrderSummaryCard: View {
    let order: TradingService.PreparedOrder
    var theme: Palette.Theme
    var expanded: Bool = false

    private var ink: Color { theme.onField }

    var body: some View {
        VStack(spacing: 0) {
            row("Outcome", order.outcomeLabel, emphasised: true)
            if let quote = order.quote {
                row("Est. average price", Format.tradePrice(quote.averagePrice))
            }
            row(order.isMarketOrder ? (order.side == .buy ? "Max buy price" : "Min sell price") : "Limit price",
                Format.tradePrice(order.price))
            row(
                order.isMarketOrder ? "Est. shares" : "Shares",
                Format.shares(order.shares)
            )

            divider

            row(
                order.side == .buy ? "Amount" : "Proceeds",
                Format.currency(order.notional)
            )

            if order.fees.total > 0 {
                if order.fees.platformFee > 0 {
                    row("Polymarket fee (est.)", Format.currency(order.fees.platformFee))
                }
                if order.fees.builderFee > 0 {
                    row("Pulse fee (est.)", Format.currency(order.fees.builderFee))
                }
            }

            row(
                order.side == .buy ? "Total cost" : "You receive",
                Format.currency(order.side == .buy ? order.totalCost : order.netProceeds),
                emphasised: true
            )

            if order.side == .buy, order.notional > 0 {
                divider
                row("If \(order.outcomeLabel), you get", Format.currency(order.payoutIfWon), tint: Brand.yesInk)
                let profit = order.payoutIfWon - order.totalCost
                row(
                    "Profit if right",
                    Format.currency(profit, showSign: true),
                    tint: profit >= 0 ? Brand.yesInk : Brand.noInk
                )
                row("If wrong, you lose", Format.currency(order.totalCost), tint: Brand.noInk)
            }

            if expanded {
                divider
                row("Order type", orderTypeDescription)

                if let quote = order.quote {
                    if let slippage = quote.slippage, slippage > 0.001 {
                        row(
                            "Price impact",
                            Format.percentChange(slippage),
                            tint: slippage > 0.03 ? Palette.caution : nil
                        )
                    }
                    if quote.isPartial {
                        row("Fill", "Only part of it", tint: Palette.caution)
                    }
                }

                Text(footnote)
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, Layout.Space.m)
            }
        }
    }

    private var divider: some View {
        DottedRule().padding(.vertical, Layout.Space.xs)
    }

    private var orderTypeDescription: String {
        switch order.orderType {
        case .fak: "Now, at the best price"
        case .fok: "Now, all of it or nothing"
        case .gtc: "Until you cancel it"
        case .gtd: "Until its end date"
        }
    }

    private var footnote: String {
        order.isMarketOrder
            ? """
              Shares and price are estimated from the order book right now and \
              can move before the order fills. Every winning share settles at \
              $1. Fees are estimated; the exchange charges the final amount at \
              fill time.
              """
            : """
              This order rests on the book until it fills or you cancel it. \
              Every winning share settles at $1.
              """
    }

    private func row(
        _ label: String, _ value: String, tint: Color? = nil, emphasised: Bool = false
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
            Spacer(minLength: Layout.Space.m)
            Text(value)
                .font(emphasised ? Typography.currency : Typography.callout.monospacedDigit())
                .foregroundStyle(tint ?? ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, Layout.Space.s)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Order progress and receipt

private struct OrderResultView: View {
    let phase: TradeViewModel.Phase
    let market: String
    let request: TradeRequest
    let side: OrderSide
    let order: TradingService.PreparedOrder?
    let close: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var shown = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var result: TradeResult? {
        if case .succeeded(let value) = phase { return value }
        return nil
    }

    /// The average price of the fill, or the order's own price.
    private var sharePrice: Double? {
        if let shares = result?.shares, shares > 0, let dollars = result?.dollars, dollars > 0 {
            return min(max(dollars / shares, 0), 1)
        }
        return order?.price
    }

    private var processing: Bool { phase == .submitting }
    private var rejected: Bool {
        if case .failed = phase { return true }
        return false
    }
    private var waiting: Bool { processing || result?.fill == .delayed || result?.fill == .resting }
    private var matched: Bool { result?.fill == .filled || result?.fill == .partial }

    @State private var sharing = false

    private var symbol: String {
        if rejected { return "exclamationmark" }
        if result?.fill == .filled { return "checkmark" }
        if result?.fill == .partial { return "circle.lefthalf.filled" }
        if waiting { return "clock" }
        return result?.fill == .unmatched ? "minus" : "questionmark"
    }

    private var title: String {
        if rejected { return "Order not placed" }
        if processing { return side == .buy ? "Buying shares…" : "Selling shares…" }
        switch result?.fill {
        case .filled: return side == .buy ? "Shares bought" : "Shares sold"
        case .partial: return "Partially filled"
        case .resting: return "Order placed"
        case .delayed: return "Order received"
        case .unmatched: return "No match"
        case .unconfirmed, nil: return "Status unconfirmed"
        }
    }

    private var detail: String? {
        if case .failed(let reason) = phase { return reason }
        if processing { return "Waiting for Polymarket to confirm your order." }
        switch result?.fill {
        case .filled: return nil
        case .partial:
            return order?.isMarketOrder == true
                ? "The rest of your order was cancelled."
                : "Check Activity for the remaining order."
        case .resting: return "Track your limit order in Activity."
        case .delayed: return "Matching is delayed. Check Activity for the final result."
        case .unmatched: return "No shares changed hands. Check the latest price before trading again."
        case .unconfirmed, nil:
            return "Your order may have gone through. Check Activity and your balance before placing another order."
        }
    }

    var body: some View {
        // A matched or placed order prints its receipt; waiting, refused
        // and unknown outcomes keep the plain status screen.
        if let result, matched || result.fill == .resting {
            TradeReceiptScreen(result: result, market: market, request: request, order: order, close: close)
        } else {
            statusScreen
        }
    }

    private var statusScreen: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: Layout.Space.xxl) {
                        VStack(spacing: Layout.Space.m) {
                            TradeSeal(symbol: symbol, busy: processing, warning: rejected)
                            if result?.fill == .filled {
                                Text("Trade completed")
                                    .font(Typography.subheadlineMedium)
                                    .foregroundStyle(Brand.inkSecondary)
                            }
                            headline
                                .font(Typography.display)
                                .tracking(Typography.displayTracking)
                                .accessibilityAddTraits(.isHeader)
                                .stepIn(1, shown: shown)
                            if let detail {
                                Text(detail)
                                    .font(Typography.body)
                                    .foregroundStyle(Brand.inkSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .stepIn(2, shown: shown)
                            }
                        }
                        .multilineTextAlignment(.center)
                        receipt
                            .padding(Layout.Space.l)
                            .background(Brand.card, in: RoundedRectangle(cornerRadius: 26))
                            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Brand.hairline, lineWidth: 0.5))
                            .stepIn(3, shown: shown)
                        if matched {
                            Button { sharing = true } label: {
                                Label("Share trade", systemImage: "square.and.arrow.up")
                                    .font(Typography.bodyMedium)
                                    .frame(minHeight: 44)
                            }
                        }
                    }
                    .foregroundStyle(Brand.ink)
                    .padding(.horizontal, Layout.gutter)
                    .padding(.vertical, Layout.Space.xl)
                    .frame(minHeight: geometry.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            if !processing {
                Button(rejected ? "Edit order" : "Done", action: close)
                    .buttonStyle(.primary)
                    .padding(.horizontal, Layout.gutter)
                    .padding(.vertical, Layout.Space.m)
            }
        }
        .sheet(isPresented: $sharing) {
            PulseSharePage(
                moment: result?.fill == .resting ? .placed : (side == .buy ? .bought : .sold),
                market: market, outcome: request.outcomeLabel,
                price: sharePrice, shares: result?.shares,
                dollars: side == .sell ? result?.dollars : nil,
                imageURL: request.event.imageURL
            )
        }
        .onAppear {
            guard !shown else { return }
            shown = true
            let enabled = environment.settings.hapticsEnabled
            if rejected { Haptics.reject(enabled: enabled) }
            else if result?.fill == .filled { Haptics.success(enabled: enabled) }
            else if waiting || matched { Haptics.selection(enabled: enabled) }
            else { Haptics.warning(enabled: enabled) }
        }
    }

    @ViewBuilder private var headline: some View {
        if result?.fill == .filled, let shares = result?.shares {
            CountUp(value: shares) { value in
                let verb = side == .buy ? "Bought" : "Sold"
                let unit = shares == 1 ? "share" : "shares"
                return "\(verb) \(Format.shares(value)) \(unit)"
            }
            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            .minimumScaleFactor(0.82)
        } else {
            Text(title)
        }
    }

    private var receipt: some View {
        VStack(spacing: 0) {
            HStack(spacing: Layout.Space.m) {
                MarketArt(url: request.event.imageURL, category: request.event.category,
                          fallbackText: market, size: 44, cornerRadius: Layout.Radius.small)
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    Text(market)
                        .font(Typography.bodyMedium)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: Layout.Space.xs) {
                        Text(side == .buy ? "Buy" : "Sell").foregroundStyle(Brand.inkSecondary)
                        Text(request.outcomeLabel).foregroundStyle(request.isYes ? Brand.yesInk : Brand.noInk)
                    }
                    .font(Typography.subheadlineMedium)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.bottom, Layout.Space.l)
            .accessibilityElement(children: .combine)

            if matched, let result {
                if result.fill == .partial, let shares = result.shares {
                    let requested = order?.isMarketOrder == false ? order?.requestedFillAmount : nil
                    let total = requested.map { " of " + Format.shares($0) } ?? ""
                    metric("Shares filled", Format.shares(shares) + total)
                }
                if let shares = result.shares, let dollars = result.dollars, shares > 0 {
                    metric("Average price", Format.tradePrice(dollars / shares))
                    metric(side == .buy ? "Purchase value" : "Sale value", Format.currency(dollars))
                    if side == .buy {
                        metric("If \(request.outcomeLabel) wins", Format.currency(shares))
                    }
                } else {
                    Text("Check Activity for final amounts.")
                        .font(Typography.callout).foregroundStyle(Brand.inkSecondary)
                }
            } else if let order, result?.fill == .resting || rejected {
                if !order.isMarketOrder { metric("Limit price", Format.tradePrice(order.price)) }
                if order.isMarketOrder && side == .buy {
                    metric("Requested amount", Format.currency(order.totalCost))
                } else {
                    metric("Requested shares", Format.shares(order.shares))
                }
            }
        }
    }

    private func metric(_ name: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            DottedRule()
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.xs))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Layout.Space.m))
            layout {
                Text(name)
                    .font(Typography.subheadline)
                    .foregroundStyle(Brand.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(value).font(Typography.bodyMedium.monospacedDigit())
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Layout.Space.m)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Settlement and sharing

private struct TradeSeal: View {
    let symbol: String
    var busy = false
    var warning = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @State private var settled = false

    /// Pip acts the moment out: waiting while it sends, oops when it fails,
    /// cheering when it fills.
    private var pose: PipPose {
        if busy || symbol == "clock" { return .waiting }
        if warning { return .oops }
        if symbol == "checkmark" { return .celebrate }
        return .thinking
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle().stroke(Brand.markLilac.opacity(0.38 - Double(i) * 0.1), lineWidth: 1)
                        .frame(width: 88 + CGFloat(i) * 18, height: 88 + CGFloat(i) * 18)
                        .scaleEffect(settled || reduced ? 1 : 0.58)
                        .animation(reduced ? nil : .spring(duration: 0.55).delay(Double(i) * 0.055), value: settled)
                }
                if environment?.settings.showsPip ?? true {
                    PipView(pose: pose, size: 104)
                        .frame(width: 88, height: 88)
                } else {
                    PulseMark(size: 72, split: settled || reduced ? PulseMark.restingSplit : 0.5)
                }
            }
            Group {
                if busy { ProgressView().tint(Brand.ink) }
                else {
                    Image(systemName: symbol).font(.system(size: 17, weight: .bold))
                        .foregroundStyle(warning ? Brand.noInk : Brand.ink)
                }
            }
            .frame(width: 38, height: 38)
            .background(Brand.card, in: Circle())
            .overlay(Circle().stroke(Brand.hairline))
            .padding(9)
        }
        .accessibilityHidden(true)
        .onAppear { withAnimation(reduced ? nil : .spring(duration: 0.45)) { settled = true } }
    }
}

struct RedemptionReceipt: View {
    let market: String
    let outcome: String
    let shares: Double
    @Environment(\.dismiss) private var dismiss
    @State private var sharing = false

    var body: some View {
        ScrollView {
            VStack(spacing: Layout.Space.l) {
                TradeSeal(symbol: "checkmark")
                Text("Position redeemed").font(Typography.display)
                Text("Redemption confirmed").foregroundStyle(Brand.inkSecondary)
                VStack(spacing: Layout.Space.m) {
                    Text(market).font(Typography.bodyMedium)
                    DottedRule()
                    Text(outcome)
                    Text("\(Format.shares(shares)) shares").font(Typography.title.monospacedDigit())
                }
                .padding(Layout.Space.l)
                .background(Brand.card, in: RoundedRectangle(cornerRadius: 26))
                Button { sharing = true } label: {
                    Label("Share redemption", systemImage: "square.and.arrow.up").frame(minHeight: 44)
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(Brand.ink)
            .padding(Layout.gutter)
            .padding(.top, 36)
        }
        .background(Brand.canvas)
        .safeAreaInset(edge: .bottom) {
            Button("Done") { dismiss() }.buttonStyle(.primary).padding(Layout.gutter)
        }
        .sheet(isPresented: $sharing) {
            PulseSharePage(moment: .redeemed, market: market, outcome: outcome,
                           shares: shares, dollars: shares)
        }
    }
}

// MARK: - Keypad

/// Digits, a point and delete, drawn on the sheet: the amount is the one
/// thing to type, so it gets its own keys rather than the system keyboard
/// covering the price and the button. Two decimal places at most, no
/// leading zeros, seven characters.
struct AmountKeypad: View {
    @Binding var text: String
    let haptics: Bool
    var rowHeight: CGFloat = 44

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "delete"]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 3), spacing: 0) {
            ForEach(keys, id: \.self) { key in
                Button { press(key) } label: {
                    Group {
                        if key == "delete" {
                            Image(systemName: "delete.left")
                                .font(.system(size: 20, weight: .regular))
                        } else {
                            Text(key)
                                .font(BrandFont.display(.medium, size: 26, relativeTo: .title2))
                        }
                    }
                    .foregroundStyle(Brand.ink)
                    .frame(maxWidth: .infinity, minHeight: rowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(key == "delete" ? "Delete" : key == "." ? "Point" : key)
            }
        }
    }

    private func press(_ key: String) {
        var next = text
        switch key {
        case "delete":
            guard !next.isEmpty else { return }
            next.removeLast()
        case ".":
            guard !next.contains(".") else { return reject() }
            next = next.isEmpty ? "0." : next + "."
        default:
            if next == "0" { next = "" }
            if let dot = next.firstIndex(of: "."), next.distance(from: dot, to: next.endIndex) > 2 {
                return reject()
            }
            next += key
        }
        guard next.count <= 7 else { return reject() }
        text = next
        Haptics.selection(enabled: haptics)
    }

    private func reject() {
        Haptics.reject(enabled: haptics)
    }
}
