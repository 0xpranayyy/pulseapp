import Observation
import PulseCore

/// The combo being put together. It lives as long as the app is open, so
/// picks can be gathered from several markets; prices move too fast for a
/// draft to be worth keeping longer.
@MainActor
@Observable
final class ComboDraftStore {
    private(set) var draft = ComboDraft()
    var dollars: Double = 10
    /// Counts finished trades, so Portfolio knows to look again.
    private(set) var trades = 0

    @discardableResult
    func toggle(_ leg: ComboLeg) -> ComboDraft.Change { draft.toggle(leg) }
    func remove(_ id: String) { draft.remove(id) }

    func bought() {
        draft = ComboDraft()
        trades += 1
    }

    func sold() { trades += 1 }

    /// Every pick at the order book's price now.
    func refreshPrices(clob: ClobService) async {
        let tokens = draft.legs.compactMap(\.priceToken)
        guard !tokens.isEmpty else { return }
        let prices = await clob.quotes(tokenIds: tokens)
        guard !prices.isEmpty, !Task.isCancelled else { return }
        var next = draft
        next.reprice(prices)
        if next != draft { draft = next }
    }
}
