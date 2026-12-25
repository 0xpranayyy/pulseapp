import SwiftUI
import PulseCore

/// A held combo in Portfolio's list.
struct ComboRow: View {
    let combo: ComboPosition

    private var result: Double { combo.roughValue - combo.paid }

    var body: some View {
        HStack(spacing: Layout.Space.m) {
            ComboGlyph(chances: combo.legs.prefix(4).map(\.chance), isLost: combo.hasLost)
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text("\(ComboWords.name(combo.legs.count)) · \(Format.multiplier(combo.multiplier))")
                    .font(Typography.body)
                    .foregroundStyle(Brand.ink)
                Text(line)
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkTertiary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: Layout.Space.xxs) {
                Text(Format.currency(isSettled ? combo.payout : combo.roughValue))
                    .font(Typography.bodyMedium.monospacedDigit())
                    .foregroundStyle(Brand.ink)
                if combo.redeemable || isSettled {
                    Text(combo.hasLost ? "Lost" : "Won")
                        .font(Typography.footnote)
                        .foregroundStyle(combo.hasLost ? Brand.inkTertiary : Brand.yesInk)
                } else {
                    Text("\(Format.currency(result, showSign: true)) · \(Format.returnRate(combo.returnRate))")
                        .font(Typography.footnote.monospacedDigit())
                        .foregroundStyle(result >= 0 ? Brand.yesInk : Brand.noInk)
                }
            }
            .fixedSize()
        }
        .padding(.vertical, Layout.Space.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens this combo")
    }

    /// Paid out already, or never going to.
    private var isSettled: Bool {
        !combo.redeemable && (combo.status == .won || combo.status == .lost || combo.status == .settled)
    }

    private var line: String {
        guard let first = combo.legs.first else { return "" }
        let progress = combo.picksRight > 0 && !combo.hasLost ? "\(combo.picksRight) of \(combo.legs.count) right · " : ""
        return "\(progress)\(first.name)\(combo.legs.count > 1 ? " + \(combo.legs.count - 1) more" : "")"
    }
}

/// One held combo: what it's worth, each pick as it settles, and the way
/// out early.
struct ComboDetailView: View {
    @State private var combo: ComboPosition
    let changed: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var isSelling = false
    @State private var isRedeeming = false
    @State private var isRedeemed = false
    @State private var note: String?

    init(combo: ComboPosition, changed: @escaping () -> Void) {
        _combo = State(initialValue: combo)
        self.changed = changed
    }

    private var result: Double { combo.roughValue - combo.paid }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    Text(combo.redeemable ? "Won" : combo.hasLost ? "One pick was wrong" : "Worth about")
                        .font(Typography.callout)
                        .foregroundStyle(Brand.inkSecondary)
                    Text(Format.currency(combo.roughValue))
                        .font(Typography.amountHero)
                        .tracking(Typography.heroTracking)
                        .foregroundStyle(Brand.ink)
                        .contentTransition(.numericText())
                        .animation(Motion.value, value: combo.roughValue)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    HStack(spacing: Layout.Space.xs) {
                        Image(systemName: result >= 0 ? "arrow.up.right" : "arrow.down.right").font(Typography.caption)
                        Text("\(Format.currency(result, showSign: true)) · \(Format.returnRate(combo.returnRate)) since you bought")
                    }
                    .font(Typography.subheadlineMedium.monospacedDigit())
                    .foregroundStyle(result >= 0 ? Brand.yesInk : Brand.noInk)
                }
                .accessibilityElement(children: .combine)

                if combo.isYes {
                    ComboCascade(combo: combo)
                } else {
                    InlineNotice(message: "You hold the other side of this combo: it pays if any pick is wrong.", kind: .info)
                    ComboCascade(combo: combo)
                }

                VStack(spacing: 0) {
                    ComboLine(name: "You paid", value: Format.currency(combo.paid)).frame(minHeight: 44)
                    DottedRule()
                    ComboLine(name: combo.isYes ? "Pays \(ComboWords.ifAllRight(combo.legs.count))" : "Pays if any is wrong",
                              value: "\(Format.currency(combo.fullPayout)) · \(Format.multiplier(combo.multiplier))").frame(minHeight: 44)
                    DottedRule()
                    ComboLine(name: "Shares", value: Format.shares(combo.shares)).frame(minHeight: 44)
                }

                if let note { InlineNotice(message: note, kind: .error) }
                if !combo.hasLost, !combo.redeemable {
                    Text("Worked out from each pick’s price now. A trader’s offer can be higher or lower.")
                        .font(Typography.footnote)
                        .foregroundStyle(Brand.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.vertical, Layout.Space.l)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Brand.canvas.ignoresSafeArea())
        .navigationTitle(ComboWords.name(combo.legs.count))
        .navigationBarTitleDisplayMode(.inline)
        .hidesAppChrome()
        .safeAreaBar(edge: .bottom) { action }
        .refreshable { await reload() }
        .task {
            // Picks settle one by one; look again while it's on screen.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                await reload()
            }
        }
        .fullScreenCover(isPresented: $isSelling, onDismiss: changed) {
            NavigationStack {
                ComboSellView(combo: combo) {
                    isSelling = false
                    dismiss()
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { isSelling = false } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("Close")
                    }
                }
            }
            .environment(\.oddsFormat, environment.settings.oddsFormat)
        }
    }

    @ViewBuilder private var action: some View {
        let session = environment.session
        Group {
            if combo.redeemable, combo.roughValue > 0 {
                if session.canWithdraw {
                    Button { Task { await redeem() } } label: {
                        if isRedeeming {
                            HStack(spacing: Layout.Space.s) { ProgressView().tint(Brand.onLilacLine); Text("Redeeming") }
                        } else {
                            Text(isRedeemed ? "Redeemed" : "Redeem \(Format.currency(combo.roughValue))")
                        }
                    }
                    .buttonStyle(.prominent(Brand.lilacLine, ink: Brand.onLilacLine, height: 56))
                    .disabled(isRedeeming || isRedeemed)
                    .buttonLoading(isRedeeming)
                } else {
                    Link("Redeem on Polymarket", destination: URL(string: "https://polymarket.com/portfolio")!)
                        .buttonStyle(.prominent(Brand.cardSunken, ink: Brand.ink, height: 56))
                }
            } else if combo.canSell {
                Button("Cash out · about \(ComboWords.money(combo.roughValue))") { isSelling = true }
                    .buttonStyle(.prominent(Brand.cardSunken, ink: Brand.ink, height: 56))
                    .disabled(!session.canTrade)
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .padding(.bottom, Layout.Space.m)
        .frame(maxWidth: 560)
    }

    private func reload() async {
        guard !isSelling, !isRedeeming, !isRedeemed, let wallet = environment.session.address else { return }
        let statuses: [ComboPosition.Status] = combo.redeemable ? [.redeemable] : [.open, .partial]
        let data = environment.data
        var all = (try? await data.combos(user: wallet, statuses: statuses)) ?? []
        // Gone from the open ones: it has settled, perhaps as a win.
        if !combo.redeemable, !all.contains(where: { $0.id == combo.id }) {
            all = (try? await data.combos(user: wallet, statuses: [.redeemable])) ?? []
        }
        guard !Task.isCancelled else { return }
        if let next = all.first(where: { $0.id == combo.id }), next != combo {
            withAnimation(Motion.standard) { combo = next }
        }
    }

    private func redeem() async {
        let haptics = environment.settings.hapticsEnabled
        note = nil
        isRedeeming = true
        defer { isRedeeming = false }
        do {
            try await environment.session.redeem(combo)
            isRedeemed = true
            Haptics.celebrate(enabled: haptics)
            environment.comboDraft.sold()
        } catch let error as SessionStore.WithdrawError {
            Haptics.error(enabled: haptics)
            note = error.message
        } catch RelayerClient.RelayerError.timedOut {
            note = "Confirmation is pending. Check your balance before trying again."
            changed()
        } catch {
            Haptics.error(enabled: haptics)
            note = "Couldn’t confirm it. Check your balance and activity before trying again."
        }
    }
}
