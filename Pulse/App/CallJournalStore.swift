import Foundation
import Observation
import PulseCore

/// Your free daily calls, kept on the phone, plus the stickers you've seen
/// unlock. Calls resolve themselves: once a call's market ends, the store
/// asks Gamma how it closed and marks it right or wrong.
@MainActor
@Observable
final class CallJournalStore {
    private(set) var journal: CallJournal
    /// Today's question, once Home has found one.
    private(set) var today: DailyCall?
    /// Stickers already shown with their unlock moment.
    private(set) var seenStickers: Set<PipSticker>
    /// "How prices work" was read in onboarding or the lesson.
    private(set) var learnedPrices: Bool
    /// Calls that resolved since the person last looked, newest first.
    private(set) var freshlyResolved: [CallEntry] = []

    private let defaults: UserDefaults
    private let gamma: GammaService
    private var resolving = false

    private enum Key {
        static let journal = "pulse.calls.journal"
        static let seen = "pulse.calls.seenStickers"
        static let learned = "pulse.calls.learnedPrices"
    }

    init(gamma: GammaService, defaults: UserDefaults = .standard) {
        self.gamma = gamma
        self.defaults = defaults
        if let data = defaults.data(forKey: Key.journal),
           let stored = try? JSONDecoder().decode(CallJournal.self, from: data) {
            journal = stored
        } else {
            journal = CallJournal()
        }
        seenStickers = Set((defaults.stringArray(forKey: Key.seen) ?? []).compactMap(PipSticker.init(rawValue:)))
        learnedPrices = defaults.bool(forKey: Key.learned)
        #if DEBUG
        if let demo = Self.demoJournal() { journal = demo }
        #endif
    }

    var todayKey: String { CallDay.key(Date()) }
    var todaysEntry: CallEntry? { journal.entry(on: todayKey) }
    var streak: Int { journal.streak(today: todayKey) }

    /// Picks today's question from the markets Home already fetched.
    func offer(from events: [Event]) {
        let key = todayKey
        if let entry = journal.entry(on: key), today?.day == key, today?.event.id == entry.eventId { return }
        guard let next = DailyCall.pick(from: events) else { return }
        // Once called, today's card stays on the market called, even if the
        // busiest list reshuffles.
        if let entry = journal.entry(on: key), let called = events.first(where: { $0.id == entry.eventId }),
           let market = called.markets?.first(where: { $0.id == entry.marketId }) {
            today = DailyCall(day: key, event: called, market: market)
        } else if today?.event.id != next.event.id || today?.day != key {
            today = next
        }
        #if DEBUG
        // Screenshot runs show the card after a call.
        if ScreenshotRoute.is("home-called"), journal.entry(on: key) == nil { call(.yes) }
        #endif
    }

    /// Updates today's card with a live price, without changing the pick.
    func reprice(_ events: [Event]) {
        guard let today, let fresh = events.first(where: { $0.id == today.event.id }),
              let market = fresh.markets?.first(where: { $0.id == today.market.id }) else { return }
        if market != today.market { self.today = DailyCall(day: today.day, event: fresh, market: market) }
    }

    /// Today's chance straight from the order book.
    func refreshPrice(clob: ClobService) async {
        guard let today, let token = today.market.yesTokenId else { return }
        let prices = await clob.quotes(tokenIds: [token])
        guard !prices.isEmpty, let current = self.today, current.market.id == today.market.id else { return }
        let fresh = current.event.withLivePrices(prices)
        if let market = fresh.markets?.first(where: { $0.id == current.market.id }), market != current.market {
            self.today = DailyCall(day: current.day, event: fresh, market: market)
        }
    }

    /// Records today's call. One a day.
    @discardableResult
    func call(_ side: CallSide) -> Bool {
        guard let today, today.day == todayKey else { return false }
        guard journal.record(CallEntry(call: today, side: side)) else { return false }
        save()
        return true
    }

    func markLearnedPrices() {
        guard !learnedPrices else { return }
        learnedPrices = true
        defaults.set(true, forKey: Key.learned)
    }

    func goals(starred: Int, faceID: Bool) -> [Goal] {
        Goals.all(journal: journal, facts: GoalFacts(starredMarkets: starred, learnedPrices: learnedPrices,
                                                     faceIDForTrades: faceID))
    }

    /// Stickers earned but not yet opened, oldest goal first.
    func unopened(starred: Int, faceID: Bool) -> [PipSticker] {
        goals(starred: starred, faceID: faceID).filter(\.isDone).map(\.sticker).filter { !seenStickers.contains($0) }
    }

    func markOpened(_ sticker: PipSticker) {
        guard seenStickers.insert(sticker).inserted else { return }
        defaults.set(seenStickers.map(\.rawValue), forKey: Key.seen)
    }

    func clearFreshlyResolved() { freshlyResolved = [] }

    /// Asks Gamma about every call whose market should have ended.
    func resolvePending() async {
        guard !resolving else { return }
        let due = journal.pending()
        guard !due.isEmpty else { return }
        resolving = true
        defer { resolving = false }
        var changed: [CallEntry] = []
        for marketId in Set(due.map(\.marketId)) {
            guard let market = try? await gamma.market(id: marketId) else { continue }
            changed += journal.resolve(marketId: marketId, with: market)
        }
        guard !changed.isEmpty else { return }
        freshlyResolved = changed.sorted { $0.day > $1.day } + freshlyResolved
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(journal) { defaults.set(data, forKey: Key.journal) }
    }

    #if DEBUG
    /// Screenshot runs show a journal with history: a 5-day streak, some
    /// right and wrong, so goals, stickers and the recap have something to
    /// show. Only with the `-PulseDemoCalls YES` launch argument.
    private static func demoJournal() -> CallJournal? {
        guard UserDefaults.standard.bool(forKey: "PulseDemoCalls") else { return nil }
        let calendar = Calendar.current
        let today = CallDay.key(Date())
        let picks: [(Int, CallSide, Double, CallResult?, String, String)] = [
            (-1, .yes, 0.44, nil, "politics", "Will the Senate pass the funding bill this week?"),
            (-2, .no, 0.71, .right, "politics", "Will the government shut down by Friday?"),
            (-3, .yes, 0.38, .right, "crypto", "Will Bitcoin close above $100k on Sunday?"),
            (-4, .yes, 0.62, .wrong, "economy", "Will the Fed cut rates in December?"),
            (-5, .no, 0.55, .right, "tech", "Will OpenAI release a new model this week?"),
            (-9, .yes, 0.30, .right, "politics", "Will the ceasefire hold through the weekend?"),
            (-10, .no, 0.48, .wrong, "sport", "Will the Lakers make the play-in?"),
            (-14, .yes, 0.52, .right, "culture", "Will the film top the box office?"),
        ]
        let entries: [CallEntry] = picks.compactMap { offset, side, yes, result, category, question in
            guard let day = CallDay.shifted(today, by: offset, calendar: calendar) else { return nil }
            return CallEntry(day: day, eventId: "demo\(offset)", eventSlug: nil, marketId: "demo\(offset)",
                             question: question, imageURL: nil, category: category, side: side, yesPrice: yes,
                             madeAt: Date(), endsAt: Date().addingTimeInterval(result == nil ? 86_400 * 3 : -3600),
                             result: result, resolvedAt: result == nil ? nil : Date())
        }
        return CallJournal(entries: entries)
    }
    #endif
}
