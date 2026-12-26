import SwiftUI
import Observation
import PulseCore

/// The position the glass strip above the tab bar follows: the account's
/// largest open holding, re-marked at the order book's price.
@MainActor
@Observable
final class HeldPositionWatcher {
    private(set) var top: Position?

    /// Loads the open positions for `address` and keeps the largest one
    /// priced while the task runs. Without an address the strip goes away.
    func follow(address: String?, data: DataService, clob: ClobService) async {
        guard let address else {
            if top != nil { withAnimation(Motion.standard) { top = nil } }
            return
        }
        while !Task.isCancelled {
            if let page = try? await data.positions(user: address, status: .open, limit: 50, cursor: nil) {
                let held = page.items
                    .filter { $0.currentSize > 0 && !$0.redeemable }
                    .max { $0.currentValue < $1.currentValue }
                var next = held
                if let position = held,
                   let price = await clob.quotes(tokenIds: [position.tokenId])[position.tokenId] {
                    next = position.repriced(at: price)
                }
                if next != top {
                    withAnimation(top == nil || next == nil ? Motion.standard : nil) { top = next }
                }
            }
            try? await Task.sleep(for: .seconds(15))
        }
    }
}

/// D · the live strip: what you hold, riding above the tabs. It shrinks to
/// one line beside the minimised bar while a screen scrolls.
struct PositionAccessory: View {
    let position: Position
    var open: () -> Void

    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    private var isInline: Bool { placement == .inline }
    private var pnl: Double { position.unrealizedPnl }
    private var pnlColour: Color { pnl >= 0 ? Brand.yesInk : Brand.noInk }

    private var title: String {
        let event = position.eventTitle ?? position.title ?? "Your position"
        if let option = position.groupItemTitle, !option.isEmpty, option != event {
            return "\(event) · \(option)"
        }
        return event
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: Layout.Space.s) {
                MarketArt(
                    url: position.icon.flatMap(URL.init(string:)),
                    fallbackText: title,
                    size: isInline ? 26 : 32,
                    cornerRadius: isInline ? 13 : 16
                )
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(Typography.subheadlineMedium)
                        .foregroundStyle(Brand.ink)
                        .lineLimit(1)
                    if !isInline {
                        Text("You hold \(position.outcome ?? "Yes") · \(Format.probability(position.currentPrice)) now")
                            .font(Typography.caption)
                            .foregroundStyle(Brand.inkSecondary)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                    }
                }
                Spacer(minLength: Layout.Space.xs)
                Text(Format.currency(pnl, showSign: true))
                    .font(Typography.subheadlineMedium.monospacedDigit())
                    .foregroundStyle(pnlColour)
                    .contentTransition(.numericText(value: pnl))
            }
            .padding(.leading, Layout.Space.xs)
            .padding(.trailing, Layout.Space.m)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A one-line strip: past this size the title would be a word.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .animation(Motion.quick, value: position.currentPrice)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). You hold \(position.outcome ?? "Yes"), \(Format.probability(position.currentPrice)) now, \(Format.currency(pnl, showSign: true)).")
        .accessibilityHint("Opens Portfolio")
    }
}

/// The combo being built, in the same place: it comes first, because it
/// was started a moment ago and its prices are moving.
struct ComboAccessory: View {
    var open: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        let store = environment.comboDraft, draft = store.draft, estimate = store.estimate
        Button(action: open) {
            HStack(spacing: Layout.Space.s) {
                ComboGlyph(chances: draft.legs.prefix(4).map(\.chance), isBare: true)
                Text(ComboWords.picks(draft.legs.count))
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.ink)
                if placement != .inline {
                    Text(draft.isReady ? "\(ComboWords.money(estimate.dollars)) → \(ComboWords.money(estimate.payout))" : "Add one more")
                        .font(Typography.footnote.monospacedDigit())
                        .foregroundStyle(Brand.inkSecondary)
                }
                Spacer(minLength: Layout.Space.xs)
                Text(Format.multiplier(estimate.multiplier))
                    .font(Typography.probability)
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.numericText(value: estimate.multiplier))
            }
            .lineLimit(1)
            .padding(.leading, Layout.Space.s)
            .padding(.trailing, Layout.Space.l)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .contextMenu {
            Button("Clear combo", systemImage: "trash", role: .destructive) { store.clear() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your combo, \(ComboWords.picks(draft.legs.count)), pays \(Format.multiplier(estimate.multiplier))")
        .accessibilityAddTraits(.isButton)
        .task {
            while !Task.isCancelled {
                await store.refreshPrices(clob: environment.clob)
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }
}

/// What rides above the tabs. One thing at a time, most urgent first.
enum HeldStrip {
    /// Just started, and its prices are moving.
    case combo
    #if PERPS
    /// Ahead of a prediction: this one can be closed by force.
    case perp(PerpPosition)
    #endif
    case position(Position)
}

extension View {
    /// The strip shows only while there's something in it. Hiding it needs
    /// iOS 26.1; on 26.0 the bar goes without it rather than show an empty pill.
    @ViewBuilder
    func heldAccessory(_ held: HeldStrip?, open: @escaping (HeldStrip) -> Void) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: held != nil) {
                if let held {
                    switch held {
                    case .combo: ComboAccessory { open(held) }
                    #if PERPS
                    case .perp(let position): PerpAccessory(position: position) { open(held) }
                    #endif
                    case .position(let position): PositionAccessory(position: position) { open(held) }
                    }
                }
            }
        } else {
            self
        }
    }
}
