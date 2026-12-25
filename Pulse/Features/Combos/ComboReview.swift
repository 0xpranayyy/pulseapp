import SwiftUI
import PulseCore

/// The combo on one screen: what it pays, the picks it rests on, the
/// amount, and the button that buys it at a live price.
struct ComboReviewView: View {
    /// Closes the whole flow.
    let close: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var ticket: ComboTicket?
    @State private var isEditing = false
    @State private var sheet: Sheet?

    private enum Sheet: Identifiable {
        case amount, signIn, deposit, pick(String)
        var id: String {
            switch self {
            case .amount: "amount"
            case .signIn: "signIn"
            case .deposit: "deposit"
            case .pick(let id): id
            }
        }
    }

    /// What stands between this combo and a live price.
    private enum Block: Equatable { case region(String), settingUp, signedOut, notReady(String), unsupported, short(Double) }

    var body: some View {
        Group {
            if let ticket {
                Observing { ComboTrading(ticket: ticket, close: close) { Observing { combo(ticket) } } }
            } else { Color.clear }
        }
        .navigationTitle("Your combo")
        .onAppear { if ticket == nil { ticket = ComboTicket(environment: environment) } }
        .onChange(of: request, initial: true) { _, next in ticket?.update(next) }
        .onChange(of: ticket == nil) { _, _ in ticket?.update(request) }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .amount: ComboAmountSheet().presentationDetents([.height(520), .large]).presentationDragIndicator(.visible)
            case .signIn: SignInView()
            case .deposit: if let address = environment.session.address { DepositSheet(address: address) }
            case .pick(let id): ComboPickSheet(id: id)
            }
        }
    }

    /// Nil while there is nothing to price.
    private var request: ComboTicket.Request? {
        let store = environment.comboDraft
        guard store.draft.isReady, block == nil else { return nil }
        return .buy(legs: store.draft.legs, dollars: store.dollars)
    }

    private var block: Block? {
        let session = environment.session
        if session.regionBlocked { return .region(session.region?.notice ?? "Trading isn’t available here.") }
        if session.isSettingUp { return .settingUp }
        guard let account = session.account else { return .signedOut }
        if !session.canTrade { return .notReady(session.lastError ?? "Finish setup from Account, then come back.") }
        if account.type == .eoa { return .unsupported }
        if let cash = session.availableBalance, cash < environment.comboDraft.dollars { return .short(cash) }
        return nil
    }

    // MARK: The screen

    private func combo(_ ticket: ComboTicket) -> some View {
        let store = environment.comboDraft
        let draft = store.draft
        return ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                if draft.isReady {
                    headline(ticket)
                    amount(store)
                }
                notices(ticket, draft)
                ComboCascade(legs: draft.legs, flagged: ticket.flagged, isEditing: isEditing) { id in
                    Haptics.toggle(false, enabled: environment.settings.hapticsEnabled)
                    withAnimation(Motion.standard) { store.remove(id) }
                } open: { id in
                    guard !ticket.isTrading else { return }
                    Haptics.selection(enabled: environment.settings.hapticsEnabled)
                    sheet = .pick(id)
                }
                if draft.isReady { smallPrint(draft, dollars: store.dollars, quote: ticket.current) }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.vertical, Layout.Space.l)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(ticket.phase != .sending)
        }
        .safeAreaBar(edge: .bottom) { Observing { action(ticket, draft) } }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isEditing ? "Done" : "Edit") { withAnimation(Motion.quick) { isEditing.toggle() } }
                    .disabled(draft.legs.isEmpty || ticket.isTrading)
            }
        }
    }

    private func headline(_ ticket: ComboTicket) -> some View {
        let exact = ticket.current.map(ComboEstimate.init(quote:))
        let shown = exact ?? environment.comboDraft.estimate
        return VStack(alignment: .leading, spacing: Layout.Space.xs) {
            HStack(spacing: Layout.Space.s) {
                if !typeSize.isAccessibilitySize {
                    Circle()
                        .fill(ticket.phase == .priced && exact != nil ? Brand.lilacLine : Brand.inkTertiary)
                        .frame(width: 7, height: 7)
                }
                Text(status(ticket, isExact: exact != nil))
                    .contentTransition(.opacity)
            }
            .font(Typography.footnote)
            .foregroundStyle(Brand.inkSecondary)
            .animation(Motion.quick, value: ticket.phase)
            Text(Format.multiplier(shown.multiplier))
                .font(Typography.probabilityHero)
                .tracking(Typography.heroTracking)
                .foregroundStyle(Brand.ink)
                .contentTransition(.numericText(value: shown.multiplier))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("\(ComboWords.money(shown.dollars)) pays \(ComboWords.money(shown.payout))")
                .font(Typography.bodyMedium.monospacedDigit())
                .foregroundStyle(Brand.ink)
                .contentTransition(.numericText())
            Text("\(Format.currency(shown.profit, showSign: true)) · \(Format.returnRate(shown.returnRate))")
                .font(Typography.bodyMedium.monospacedDigit())
                .foregroundStyle(shown.profit >= 0 ? Brand.yesInk : Brand.noInk)
                .contentTransition(.numericText())
        }
        .animation(Motion.value, value: shown)
        // The last figure stays put, dimmed, while the next is on its way.
        .opacity(exact != nil && ticket.phase == .asking ? 0.6 : 1)
        .animation(Motion.quick, value: ticket.phase)
        .accessibilityElement(children: .combine)
    }

    private func status(_ ticket: ComboTicket, isExact: Bool) -> String {
        switch ticket.phase {
        case .priced, .sending: "Live price, fees included"
        case .asking: isExact ? "Updating the price" : "About · getting a live price"
        case .lapsed: "This price has run out"
        default: "About, from each pick’s own price"
        }
    }

    private func amount(_ store: ComboDraftStore) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Layout.Space.s) { amountButton(store); Spacer(minLength: 0); steps(store) }
            VStack(alignment: .leading, spacing: Layout.Space.s) { amountButton(store); HStack(spacing: Layout.Space.s) { steps(store) } }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func amountButton(_ store: ComboDraftStore) -> some View {
        Button { sheet = .amount } label: {
            HStack(spacing: Layout.Space.s) {
                Text("You pay").foregroundStyle(Brand.inkSecondary)
                Text(ComboWords.money(store.dollars))
                    .font(Typography.probability)
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.numericText(value: store.dollars))
            }
            .font(Typography.callout)
            .fixedSize()
            .frame(minHeight: Layout.Size.minimumTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Changes the amount")
    }

    private func steps(_ store: ComboDraftStore) -> some View {
        ForEach([5, 25, 75], id: \.self) { step in
            Button("+$\(step)") {
                Haptics.selection(enabled: environment.settings.hapticsEnabled)
                withAnimation(Motion.value) { store.dollars = min(store.dollars + Double(step), 100_000) }
            }
            .font(Typography.buttonSmall.monospacedDigit())
            .foregroundStyle(Brand.ink)
            .fixedSize()
            .padding(.horizontal, Layout.Space.m)
            .frame(minHeight: Layout.Size.minimumTapTarget)
            .background(Brand.card, in: Capsule())
            .contentShape(Capsule())
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Add \(step) dollars")
        }
    }

    @ViewBuilder private func notices(_ ticket: ComboTicket, _ draft: ComboDraft) -> some View {
        if !draft.isReady {
            InlineNotice(message: draft.legs.isEmpty ? "Your combo is empty." : "A combo needs at least two picks.",
                         kind: .info, actionTitle: "Add a pick") { dismiss() }
        }
        if ticket.hasMoved {
            InlineNotice(message: "The price moved, so nothing was bought. Hold again if you still want it.", kind: .info)
        }
        if case .failed(let problem, _) = ticket.phase {
            let clashing = draft.legs.filter { ticket.flagged.contains($0.id) }
            if clashing.count > 1 {
                InlineNotice(message: "Polymarket won’t take these together: \(clashing.map(\.name).formatted(.list(type: .and))).",
                             kind: .error, actionTitle: "Remove conflicts") {
                    withAnimation(Motion.standard) { clashing.dropFirst().forEach { environment.comboDraft.remove($0.id) } }
                }
            } else {
                InlineNotice(message: "\(problem.title). \(problem.message)", kind: problem.isCalm ? .info : .error)
            }
        }
    }

    private func smallPrint(_ draft: ComboDraft, dollars: Double, quote: ComboQuote?) -> some View {
        Text([
            "One wrong pick loses the whole \(ComboWords.money(dollars)).",
            quote.map { "Polymarket’s fee, \(Format.currency($0.fees)), is in the price." },
            quote == nil && draft.sharesAGame ? "Picks from the same game affect each other, so the live price can be quite different." : nil
        ].compactMap(\.self).joined(separator: " "))
            .font(Typography.footnote)
            .foregroundStyle(Brand.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: The button

    private func action(_ ticket: ComboTicket, _ draft: ComboDraft) -> some View {
        VStack(spacing: Layout.Space.s) {
            switch block {
            case .region(let words):
                note(words)
                button("Trading isn’t available here", enabled: false) {}
            case .settingUp:
                note("One-time setup in progress. This takes under a minute.")
                button("Setting up your wallet", enabled: false) {}
            case .signedOut:
                button("Sign in to trade") { sheet = .signIn }
            case .notReady(let words):
                note(words)
                button("Your wallet isn’t ready yet", enabled: false) {}
            case .unsupported:
                note(ComboProblem.unsupportedWallet.message)
                button("This account can’t trade combos", enabled: false) {}
            case .short(let cash):
                note("You have \(Format.currency(cash)). Lower the amount or add money.")
                button("Add money") { sheet = .deposit }
            case nil:
                ComboTradeButton(ticket: ticket, isBuy: true)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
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

// MARK: - Changing a pick

/// The other side, another line, or out.
struct ComboPickSheet: View {
    @State private var id: String
    @State private var blocking: [ComboLeg] = []
    @State private var height: CGFloat = 320

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    init(id: String) { _id = State(initialValue: id) }

    var body: some View {
        let store = environment.comboDraft
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                if let leg = store.draft.legs.first(where: { $0.id == id }) {
                    VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                        Text(leg.name).font(Typography.title2).foregroundStyle(Brand.ink)
                        Text(ComboWords.detail(leg)).font(Typography.footnote).foregroundStyle(Brand.inkSecondary)
                    }
                    if let ladder = store.ladders[id] {
                        ComboLadderRow(ladder: ladder, place: .builder, isOpen: true, editing: id) { swap(to: $0) }
                    }
                    if let first = blocking.first {
                        InlineNotice(message: "That can’t happen together with “\(first.name)”. Remove one of them first.", kind: .info)
                    }
                    Button("Remove this pick") {
                        Haptics.toggle(false, enabled: environment.settings.hapticsEnabled)
                        dismiss()
                        withAnimation(Motion.standard) { store.remove(id) }
                    }
                    .buttonStyle(.prominent(Brand.cardSunken, ink: Brand.noInk, height: 56))
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.xxl)
            .padding(.bottom, Layout.Space.l)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = max(200, $0) }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Brand.canvas)
    }

    private func swap(to leg: ComboLeg) {
        guard leg.id != id else { return }
        let stopped = environment.comboDraft.swap(id, for: leg)
        blocking = stopped
        if stopped.isEmpty {
            id = leg.id
            Haptics.toggle(true, enabled: environment.settings.hapticsEnabled)
        } else {
            Haptics.reject(enabled: environment.settings.hapticsEnabled)
        }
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
            text = value == value.rounded() ? String(value.whole) : String(format: "%.2f", value)
        }
    }
}
