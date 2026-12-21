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
                if let result = ScreenshotRoute.result {
                    try? await Task.sleep(for: .seconds(1))
                    model?.showScreenshotResult(result)
                    return
                }
                #endif
                // A market buy is one number away from a quote: open with
                // the keyboard up, the way every trading app does.
                if model?.mode == .market, model?.side == .buy, model?.canTrade == true {
                    focus = .amount
                }
            }
        }
    }

    /// The visible step, for animating between them.
    private func step(_ model: TradeViewModel) -> Int {
        switch model.phase {
        case .editing: 0
        case .submitting: model.isReviewing ? 1 : 0
        case .confirming: 1
        case .succeeded, .failed: 2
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
        case .succeeded(let result):
            OrderResultView(
                outcome: .accepted(result),
                summary: model.prepared,
                outcomeLabel: request.outcomeLabel,
                otherLabel: otherLabel,
                tint: outcomeTint,
                theme: theme
            ) { dismiss() }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))

        case .failed(let message):
            OrderResultView(
                outcome: .failure(message: message),
                summary: model.prepared,
                outcomeLabel: request.outcomeLabel,
                otherLabel: otherLabel,
                tint: outcomeTint,
                theme: theme
            ) { model.reset() }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))

        case .confirming:
            confirmation(model)
                .transition(stepTransition)

        case .submitting where model.isReviewing:
            confirmation(model)
                .transition(stepTransition)

        case .editing, .submitting:
            editor(model)
                .transition(stepTransition)
        }
    }

    // MARK: Editor

    private func editor(_ model: TradeViewModel) -> some View {
        @Bindable var model = model

        return VStack(spacing: 0) {
            handle

            ScrollView {
                VStack(spacing: Layout.Space.l) {
                    marketCard(model)
                    sideSelector(model)
                    amountField(model)
                    if model.sharePrecisionInvalid {
                        Text("Enter shares with up to two decimal places.")
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.noInk)
                    }
                    if model.side == .sell, model.canTrade, model.heldShares == nil, !model.isLoadingBook {
                        Button("Couldn’t verify shares · Retry") { Task { await model.load() } }
                            .font(Typography.subheadlineMedium)
                            .foregroundStyle(Brand.ink)
                    }
                    quotePanel(model)
                    Text(model.mode == .market
                         ? "Fills immediately at the available prices within your limit. Any unfilled amount is cancelled."
                         : "Can fill immediately or stay open until filled or cancelled.")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let issue = model.blockingIssue, model.mode == .limit || !model.amountText.isEmpty {
                        issueBanner(issue)
                    }

                    // Signed out, the action bar itself offers sign-in; this
                    // panel is for a wallet that exists but isn't ready.
                    if !model.canTrade, !isSignedOut { connectPrompt }

                    RiskNotice(compact: true, ink: ink)
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.bottom, Layout.Space.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            // At accessibility sizes the sheet's text fills the space
            // under the action bar; a hard edge keeps the two from reading
            // through each other.
            .scrollEdgeEffectStyle(typeSize.isAccessibilitySize ? .hard : .soft, for: .bottom)
            .safeAreaBar(edge: .bottom) { actionBar(model) }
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
            } else {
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
        .padding(Layout.Space.m)
        .background(
            LinearGradient(colors: [isYes ? Brand.yesTint : Brand.noTint, Brand.card],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous)
        )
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
        HStack(spacing: Layout.Space.m) {
            MarketArt(
                url: request.event.imageURL,
                category: request.event.category,
                fallbackText: request.event.displayTitle,
                size: 42,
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
            Text(request.outcomeLabel)
                .font(Typography.subheadlineMedium)
                .foregroundStyle(isYes ? Brand.yesInk : Brand.noInk)
                .padding(.horizontal, Layout.Space.s)
                .padding(.vertical, Layout.Space.xs)
                .background(Brand.canvas, in: Capsule())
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
        request.event.isMultiOutcome && !request.event.isLadder ? request.market.displayTitle : nil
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
            Text(title)
                .font(Typography.subheadlineMedium)
                .foregroundStyle(selected ? Brand.onAccent : Brand.inkSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Layout.Space.s)
                .frame(minHeight: 38)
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

    /// The amount is the sheet: one large figure in the middle, what you
    /// have under it, and a row of round numbers to reach for.
    private func amountField(_ model: TradeViewModel) -> some View {
        @Bindable var model = model
        let isBuy = model.side == .buy

        return VStack(spacing: Layout.Space.s) {
            if model.mode == .market {
                Text(isBuy ? "You spend" : "You sell")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkTertiary)

                HStack(alignment: .firstTextBaseline, spacing: Layout.Space.xxs) {
                    if isBuy {
                        Text("$")
                            .font(Typography.amountHero)
                            .foregroundStyle(model.amountText.isEmpty ? Brand.inkTertiary : ink)
                    }
                    TextField("0", text: $model.amountText)
                        .font(Typography.amountHero)
                        .tracking(Typography.heroTracking)
                        .foregroundStyle(ink)
                        .tint(ink)
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .amount)
                        .fixedSize()
                        .onChange(of: model.amountText) { _, _ in model.recalculate() }
                        .accessibilityLabel(isBuy ? "Amount to spend, in dollars" : "Shares to sell")
                    if !isBuy {
                        Text("sh")
                            .font(Typography.title2)
                            .foregroundStyle(Brand.inkTertiary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { focus = .amount }

                if isBuy {
                    Text("Market buy · $1 minimum before fees")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                } else if let minimum = model.minimumShares, minimum > 0 {
                    Text("Market minimum · \(Format.shares(minimum)) shares")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                }
                Text(availabilityText(model))
                    .font(Typography.footnote.monospacedDigit())
                    .foregroundStyle(Brand.inkTertiary)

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
                HStack(spacing: Layout.Space.s) {
                    ForEach(model.presets, id: \.self) { preset in
                        let text = isBuy
                            ? String(Int(preset))
                            : OrderValidator.sellPreset(held: model.heldShares, percent: Int(preset)) ?? ""
                        let unavailable = isBuy ? (model.availableBalance.map { preset > $0 } ?? false) : text.isEmpty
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
                            Text(isBuy ? "$\(Int(preset))" : "\(Int(preset))%")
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
        .padding(.vertical, Layout.Space.m)
    }

    private func availabilityText(_ model: TradeViewModel) -> String {
        if model.side == .buy {
            if let balance = model.availableBalance { return "\(Format.currency(balance)) available" }
            if environment.session.account == nil { return "Sign in to use your balance" }
            return environment.session.isSettingUp ? "Setting up your wallet" : "Checking your balance"
        }
        if let held = model.heldShares { return "\(Format.shares(held)) held" }
        return model.isLoadingBook ? "Checking shares…" : "Shares unavailable"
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
                    Text(line.value)
                        .font(line.emphasised ? Typography.currency : Typography.callout.monospacedDigit())
                        .foregroundStyle(line.tint ?? ink)
                        .numericValue(line.value)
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
            return [
                QuoteLine(label: isBuy ? "Shares" : "Shares to sell", value: "—"),
                QuoteLine(label: model.mode == .market ? "Est. average price" : "Limit price", value: "—"),
                QuoteLine(label: isBuy ? "Total cost" : "Net proceeds", value: "—", emphasised: true)
            ]
        }
        var lines = [QuoteLine(label: isBuy ? "Shares" : "Shares to sell", value: Format.shares(order.shares))]
        if let quote = order.quote {
            lines.append(QuoteLine(label: "Est. average price", value: Format.tradePrice(quote.averagePrice)))
        }
        lines.append(QuoteLine(
            label: order.isMarketOrder ? (isBuy ? "Max buy price" : "Min sell price") : "Limit price",
            value: Format.tradePrice(order.price)
        ))
        if !isBuy, let held = model.heldShares {
            lines.append(QuoteLine(label: "Shares left if filled", value: Format.shares(max(0, held - order.shares))))
        }
        if isBuy, order.totalCost > 0 {
            let profit = order.payoutIfWon - order.totalCost
            lines.append(QuoteLine(label: "Payout if right", value: Format.currency(order.payoutIfWon),
                                   detail: Format.currency(profit, showSign: true),
                                   detailTint: profit >= 0 ? Brand.yesInk : Brand.noInk))
            // Said plainly, beside the payout rather than in a footnote:
            // what happens if the other side wins.
            lines.append(QuoteLine(
                label: "If \(otherLabel)",
                value: "−" + Format.currency(order.totalCost),
                tint: Brand.noInk
            ))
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
            label: isBuy ? "Total cost" : "Est. net proceeds",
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
        if session.isSettingUp { return "Setting up your wallet" }
        return session.account == nil ? "Sign in to trade" : "Your wallet isn't ready yet"
    }

    private var promptMessage: String {
        let session = environment.session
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
                Text("Browsing needs no account. A wallet is created for you.")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.s)
            .padding(.bottom, Layout.Space.m)
            .sheet(isPresented: $showsSignIn) { SignInView() }
        } else {
            reviewBar(model)
        }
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
            // A light tick the moment the order becomes valid: the button
            // has just woken up.
            .haptic({ enabled in
                if model.isReady { Haptics.selection(enabled: enabled) }
            }, on: model.isReady)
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
        let verb = model.side == .buy ? "Buy" : "Sell"
        guard let order = model.prepared else { return verb }
        if !environment.settings.confirmBeforeTrading {
            return "Sign & submit " + verb.lowercased()
        }
        return model.side == .buy
            ? "Review · \(Format.currency(order.totalCost))"
            : "Review · \(Format.shares(order.shares)) shares"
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
                        Text("Signed on this iPhone and sent to Polymarket.")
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
                        Text("Sign & submit")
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
                        row("Fill", "Partial — book is thin", tint: Palette.caution)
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
        case .fak: "Market · fill and kill"
        case .fok: "Market · fill or kill"
        case .gtc: "Limit · good 'til cancelled"
        case .gtd: "Limit · good 'til date"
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

// MARK: - Result

/// The screen after submitting, one per thing that can happen.
///
/// Each says exactly what the exchange did, never what it will become:
/// bought and sold are matched trades, "placed" is an order waiting on the
/// book, "received" is one held for a live game's matching delay, and "not
/// filled" means nothing was spent. A failure shows the exchange's reason
/// verbatim and the way back. Each has its own movement and haptic, so the
/// hand knows what happened before the eye reads it:
///
/// * **Bought:** the mark swings up, a ring and confetti in the outcome's
///   colour, the shares roll up, and a short rising celebration.
/// * **Sold:** the mark swings up, one ring, the dollars roll up, a
///   success tap.
/// * **Placed / received:** a quiet beacon ring that keeps going while
///   the order waits, one firm tap.
/// * **Not filled:** the mark leans unsure, a warning tap.
/// * **Failed:** the mark drops and shakes its head, with taps timed to it.
struct OrderResultView: View {
    @HotReloadObserver private var hotReload
    enum Outcome {
        case accepted(TradeResult)
        case failure(message: String)
    }

    let outcome: Outcome
    let summary: TradingService.PreparedOrder?
    let outcomeLabel: String
    let otherLabel: String
    let tint: Color
    var theme: Palette.Theme
    let onDismiss: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var shown = false

    private var ink: Color { theme.onField }

    private enum Kind { case bought, sold, placed, received, unfilled, failed }

    private var kind: Kind {
        guard case .accepted(let result) = outcome else { return .failed }
        switch result.fill {
        case .filled: return result.side == .buy ? .bought : .sold
        case .resting: return .placed
        case .delayed: return .received
        case .unmatched: return .unfilled
        }
    }

    private var result: TradeResult? {
        if case .accepted(let result) = outcome { return result }
        return nil
    }

    var body: some View {
        VStack(spacing: Layout.Space.l) {
            Spacer()

            ZStack {
                switch kind {
                case .bought, .sold: Ripple(tint: tint)
                case .placed, .received: Ripple(tint: Brand.ink, style: .waiting)
                default: EmptyView()
                }
                MoodGlyph(mood: mood, size: 112)
            }
            .frame(height: 140)
            .overlay { if kind == .bought { ConfettiBurst(tint: tint).frame(width: 360, height: 520) } }

            VStack(spacing: Layout.Space.xs) {
                Text(title)
                    .font(Typography.title)
                    .foregroundStyle(ink)
                    .stepIn(1, shown: shown)
                Text(subtitle)
                    .font(Typography.callout)
                    .foregroundStyle(Brand.inkSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .stepIn(2, shown: shown)
            }

            if let result, kind != .unfilled {
                receipt(result)
                    .stepIn(3, shown: shown)
            }

            Spacer()

            Button(kind == .failed ? "Try again" : "Done", action: onDismiss)
                .buttonStyle(.primary)
                .stepIn(4, shown: shown)
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.bottom, Layout.Space.l)
        .onAppear {
            shown = true
            playHaptic()
        }
        .accessibilityElement(children: .contain)
    }

    /// One figure and its label, set on the panel: what you now hold, or
    /// what you got, or what is waiting.
    private func receipt(_ result: TradeResult) -> some View {
        VStack(spacing: Layout.Space.xs) {
            switch kind {
            case .bought:
                CountUp(value: result.shares) { "\(Format.shares($0)) \(outcomeLabel)" }
                    .font(Typography.probability)
                    .foregroundStyle(ink)
                Text("For \(Format.currency(result.dollars)) · pays \(Format.currency(result.shares)) if \(outcomeLabel) wins")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
                    .multilineTextAlignment(.center)
            case .sold:
                CountUp(value: result.dollars) { Format.currency($0) }
                    .font(Typography.probability)
                    .foregroundStyle(Brand.yesInk)
                Text("For \(Format.shares(result.shares)) \(outcomeLabel)")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
            default:
                Text("\(Format.shares(result.shares)) \(outcomeLabel) at \(Format.tradePrice(result.price))")
                    .font(Typography.headline)
                    .foregroundStyle(ink)
                Text(result.side == .buy ? "Buy order · \(Format.currency(result.shares * result.price))" : "Sell order")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
            }
        }
        .padding(Layout.Space.l)
        .frame(maxWidth: .infinity)
        .fieldPanel(theme, radius: Layout.Radius.large, strength: 0.07)
    }

    private var mood: Mood {
        switch kind {
        case .bought, .sold: .yay
        case .placed, .received: .hello
        case .unfilled: .hmm
        case .failed: .oops
        }
    }

    private var title: String {
        switch kind {
        case .bought: "Bought"
        case .sold: "Sold"
        case .placed: "Order placed"
        case .received: "Order received"
        case .unfilled: "Not filled"
        case .failed: "Order not placed"
        }
    }

    private var subtitle: String {
        switch outcome {
        case .failure(let message):
            return message
        case .accepted(let result):
            switch kind {
            case .bought: return "You're in on \(outcomeLabel)."
            case .sold: return "Cash is back in your balance."
            case .placed: return "Waiting on the book at \(Format.tradePrice(result.price)). Track it in Activity."
            case .received: return "Live games match after a short delay. Track it in Activity."
            default: return "Nobody matched in time. Nothing was spent."
            }
        }
    }

    private func playHaptic() {
        let enabled = environment.settings.hapticsEnabled
        switch kind {
        case .bought: Haptics.celebrate(enabled: enabled)
        case .sold: Haptics.success(enabled: enabled)
        case .placed, .received: Haptics.impact(enabled: enabled)
        case .unfilled: Haptics.warning(enabled: enabled)
        case .failed: Haptics.reject(enabled: enabled)
        }
    }
}
