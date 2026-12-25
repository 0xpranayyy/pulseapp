import SwiftUI
import Observation
import PulseCore

/// The combo being put together. It lives as long as the app is open, so
/// picks can be gathered from several markets; prices move too fast for a
/// draft to be worth keeping longer.
@MainActor
@Observable
final class ComboDraftStore {
    /// Where a pick was tapped, so what follows shows on that screen.
    enum Place: Hashable { case builder, market }

    /// A pick held back because it can't happen together with others.
    struct Clash: Identifiable {
        let leg: ComboLeg
        let others: [ComboLeg]
        let ladder: ComboLadder?
        let place: Place
        var id: String { leg.id }
    }

    /// A pick on its way into the bar.
    struct Flight: Equatable {
        let id: Int
        let place: Place
        let from: CGPoint
        let text: String
    }

    private(set) var draft = ComboDraft()
    var dollars: Double = 10
    /// Counts finished trades, so Portfolio knows to look again.
    private(set) var trades = 0
    var clash: Clash?
    private(set) var flight: Flight?
    /// The middle of the bar on screen, where picks fly to.
    @ObservationIgnored var landing: [Place: CGPoint] = [:]
    /// The question each pick answers, with its other lines.
    private(set) var ladders: [String: ComboLadder] = [:]
    /// Shared by every screen that asks for prices: the limit is a wallet's.
    @ObservationIgnored var pace = ComboPace()

    /// Payout and return from the picks' own prices, at once.
    var estimate: ComboEstimate { ComboEstimate(legs: draft.legs, dollars: dollars) }

    /// Puts a pick in, takes it out, or asks when it can't go with the rest.
    func tap(_ leg: ComboLeg, in ladder: ComboLadder?, at place: Place, from: CGPoint? = nil, haptics: Bool) {
        switch draft.toggle(leg) {
        case .added:
            ladders[leg.id] = ladder
            Haptics.toggle(true, enabled: haptics)
            if let from {
                flight = Flight(id: (flight?.id ?? 0) + 1, place: place, from: from, text: Format.multiplier(leg.multiplier))
            }
        case .removed:
            Haptics.toggle(false, enabled: haptics)
        case .full:
            Haptics.reject(enabled: haptics)
        case .conflict(let others):
            Haptics.reject(enabled: haptics)
            clash = Clash(leg: leg, others: others, ladder: ladder, place: place)
        }
    }

    /// The person chose the new pick over what it rules out.
    func resolve(_ clash: Clash) {
        draft.replace(with: clash.leg)
        ladders[clash.leg.id] = clash.ladder
        self.clash = nil
    }

    /// Changes a pick's side or line. Returns what stops it, if anything.
    func swap(_ old: String, for leg: ComboLeg) -> [ComboLeg] {
        let blocking = draft.conflicts(with: leg).filter { $0.id != old }
        guard blocking.isEmpty else { return blocking }
        ladders[leg.id] = ladders[old]
        draft.replace(old, with: leg)
        return []
    }

    func remove(_ id: String) { draft.remove(id) }
    func clear() { draft = ComboDraft() }
    func landed(_ id: Int) { if flight?.id == id { flight = nil } }

    func bought() {
        draft = ComboDraft()
        ladders = [:]
        trades += 1
    }

    func sold() { trades += 1 }

    /// Every pick at the order book's price now: its chance, and what a
    /// share of it costs.
    func refreshPrices(clob: ClobService) async {
        let legs = draft.legs
        guard !legs.isEmpty else { return }
        async let chances = clob.quotes(tokenIds: legs.compactMap(\.priceToken))
        async let asks = clob.buyPrices(tokenIds: legs.compactMap(\.token))
        let (a, b) = await (chances, asks)
        guard !Task.isCancelled else { return }
        var next = draft
        next.reprice(a)
        next.reprice(buying: b)
        if next != draft { draft = next }
    }
}
