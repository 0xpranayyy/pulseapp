#if PERPS
import SwiftUI
import Observation
import PulseCore

/// The account's perps money and positions, kept current for the whole app:
/// a market's page, Portfolio and the strip above the tabs all read this.
///
/// While anything is open, Polymarket's figures are read every few seconds
/// and the market's price streams in between, so profit and the distance to
/// a forced close are never more than a moment old. A stop loss doesn't
/// depend on any of it: it waits at Polymarket.
@MainActor
@Observable
final class PerpsAccountStore {
    enum Phase: Equatable {
        case signedOut
        /// An older Polymarket account type, which can't hold perps in Pulse.
        case unsupported
        case loading
        /// No trading key on this phone. `hasAccount`: Polymarket already has
        /// perps money or positions for it.
        case off(hasAccount: Bool)
        case ready
        case failed(ScreenProblem)
    }

    private(set) var phase: Phase = .signedOut
    private(set) var account: PerpAccount?
    /// When Polymarket last answered. A page that shows money says so once
    /// it's old.
    private(set) var readAt: Date?
    /// Something is being sent: the buttons wait.
    private(set) var isWorking = false
    /// Pulse's fee on perps now, read from Polymarket.
    private(set) var pulseFee: PerpBuilderFee?
    private var hasReadFee = false
    /// The fee this account has signed for, which is what closing costs. A
    /// position opened elsewhere closes without one.
    private var agreedFee: PerpBuilderFee?
    /// The position that just became dangerous, for the banner.
    var alarm: PerpPosition?

    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let prices: PerpsStore
    @ObservationIgnored private var lastHealth: [Int: PerpPosition.Health] = [:]
    @ObservationIgnored private var generation = 0
    /// A refused key is replaced once, not over and over.
    @ObservationIgnored private var hasReplacedKey = false
    @ObservationIgnored private let service: PerpsTradingService

    init(session: SessionStore, prices: PerpsStore) {
        self.session = session
        self.prices = prices
        service = PerpsTradingService {
            guard let key = await session.perpsKey else { throw PerpProblem.notReady }
            return key
        }
    }

    // MARK: Reading

    var positions: [PerpPosition] { account?.portfolio.positions ?? [] }
    /// Free to put behind a new position.
    var available: Double { account?.portfolio.available ?? 0 }
    var isReady: Bool { phase == .ready }

    func position(in market: Int) -> PerpPosition? { positions.first { $0.instrumentId == market } }

    func mark(_ position: PerpPosition) -> Double { prices[position.instrumentId]?.market.price ?? position.entry }

    /// What the positions have made or lost so far, at the live price.
    var openProfit: Double { positions.reduce(0) { $0 + $1.profit(at: mark($1)) } }

    /// Everything in Perps at the live price. Polymarket's total already has
    /// its own mark in it; this moves it to the price on screen.
    var total: Double {
        guard let portfolio = account?.portfolio else { return 0 }
        return portfolio.total + positions.reduce(0) { $0 + $1.profit(at: mark($1)) - $1.reportedProfit }
    }

    var mostAtRisk: PerpPosition? {
        account?.portfolio.mostAtRisk { self.prices[$0]?.market.price }
    }

    /// Older than this and the figures are called out as old.
    func isStale(now: Date = Date()) -> Bool { readAt.map { now.timeIntervalSince($0) > 30 } ?? true }

    // MARK: Fees

    /// Polymarket's charge and Pulse's together, as a share of the size.
    var feeRate: Double { PerpPlan.standardFeeRate + (pulseFee?.rate ?? 0) }

    var closingFeeRate: Double { PerpPlan.standardFeeRate + (agreedFee?.rate ?? 0) }

    /// Reads Pulse's fee once an account. An order can't be priced without it.
    func readFee() async throws {
        guard !hasReadFee else { return }
        #if DEBUG
        if DemoAccount.isOn {
            pulseFee = try? await PerpsTradingService.pulseFee(for: "")
            hasReadFee = true
            return
        }
        #endif
        guard let owner = session.perpsOwner else { return }
        let fee = try await PerpsTradingService.pulseFee(for: owner)
        guard owner == session.perpsOwner else { return }
        pulseFee = fee
        hasReadFee = true
    }

    // MARK: Following

    /// Runs while the app is on screen with this account.
    func follow() async {
        generation += 1
        hasReplacedKey = false
        let mine = generation
        account = nil
        pulseFee = nil
        agreedFee = nil
        hasReadFee = false
        lastHealth = [:]
        readAt = nil
        await begin()
        while !Task.isCancelled, mine == generation {
            try? await Task.sleep(for: .seconds(positions.isEmpty ? 30 : 4))
            guard !Task.isCancelled, mine == generation else { break }
            if isReady || (phase != .signedOut && session.perpsKey != nil) { await refresh() }
        }
        if mine == generation { prices.watch("held", []) }
    }

    private func begin() async {
        guard session.address != nil else { phase = .signedOut; return }
        #if DEBUG
        if DemoAccount.isOn { return await beginDemo() }
        #endif
        guard let owner = session.perpsOwner else { phase = .unsupported; return }
        if let key = session.perpsKey {
            phase = .loading
            if key.needsRenewal(), !session.isLinked { try? await session.authorizePerps() }
            return await refresh()
        }
        phase = .off(hasAccount: false)
        guard (try? await PerpsTradingService.isRegistered(owner)) == true, session.perpsOwner == owner else { return }
        // A Pulse wallet signs silently, so show what's there. A linked
        // account needs Face ID, so its owner chooses when.
        if session.isLinked { phase = .off(hasAccount: true) } else { try? await connect() }
    }

    func refresh() async {
        #if DEBUG
        if DemoAccount.isOn { return }
        #endif
        let owner = session.perpsOwner
        do {
            let next = try await service.account()
            guard owner == session.perpsOwner else { return }
            if prices.isEmpty { await prices.load() }
            readAt = Date()
            agreedFee = session.perpsKey?.pulseFee
            if next != account { withAnimation(Motion.value) { account = next } }
            if phase != .ready { phase = .ready }
            prices.watch("held", Set(positions.map(\.instrumentId)))
            checkHealth()
        } catch PerpProblem.signInAgain {
            session.forgetPerpsKey()
            phase = .off(hasAccount: true)
            if !session.isLinked, !hasReplacedKey {
                hasReplacedKey = true
                try? await connect()
            }
        } catch {
            // With figures on screen they stay, marked as old.
            guard account == nil, owner == session.perpsOwner, !Task.isCancelled else { return }
            phase = .failed(ScreenProblem(error, fallback: "Your perps didn’t load. Try again."))
        }
    }

    /// Gets a trading key and reads the account.
    func connect() async throws {
        #if DEBUG
        if DemoAccount.isOn { return }
        #endif
        if session.perpsKey == nil { try await session.authorizePerps() }
        phase = .loading
        await refresh()
    }

    /// Speaks up once when a position first gets close to being closed.
    private func checkHealth() {
        for position in positions {
            let health = position.health(at: mark(position)), before = lastHealth[position.id]
            if health == .danger, before != .danger { alarm = position }
            lastHealth[position.id] = health
        }
        lastHealth = lastHealth.filter { id, _ in positions.contains { $0.id == id } }
        if let alarm, !positions.contains(where: { $0.id == alarm.id }) { self.alarm = nil }
    }

    // MARK: Trading

    /// Why a new position can't be opened from here. Closing always can.
    func regionProblem() async -> String? {
        #if DEBUG
        if DemoAccount.isOn { return nil }
        #endif
        await session.refreshRegion(force: session.region == nil)
        guard let region = session.region else {
            return "Pulse couldn’t confirm that perps are offered where you are. Check your connection and try again."
        }
        return region.blocksPerps ? region.perpsNotice : nil
    }

    func open(_ plan: PerpPlan) async throws -> PerpOpened {
        try await working {
            #if DEBUG
            if DemoAccount.isOn { return try await self.openDemo(plan) }
            #endif
            if self.session.region?.blocksPerps != false { throw PerpProblem.restricted }
            try await self.session.confirmPerpsOrder()
            // The fee that was on the ticket, and no other.
            try await self.readFee()
            guard abs(plan.feeRate - self.feeRate) < 1e-9 else { throw PerpProblem.feeChanged }
            if self.session.perpsKey == nil { try await self.session.authorizePerps() }
            try await self.session.approvePerpsFee(self.pulseFee)
            return try await self.service.open(plan)
        }
    }

    func close(_ position: PerpPosition, share: Double) async throws {
        try await working {
            #if DEBUG
            if DemoAccount.isOn { return self.closeDemo(position, share: share) }
            #endif
            // Priced now, not at whatever the screen last showed.
            await self.prices.refreshPrices()
            guard let market = self.prices[position.instrumentId]?.market else { throw PerpProblem.notReady }
            try await self.service.close(position, share: share, instrument: market.instrument, price: market.price)
            await self.waitForChange(from: position)
        }
    }

    func setExit(_ kind: PerpExit.Kind, at price: Double?, on position: PerpPosition) async throws {
        try await working {
            #if DEBUG
            if DemoAccount.isOn { return self.setExitDemo(kind, at: price, on: position) }
            #endif
            guard let market = self.prices[position.instrumentId]?.market, let account = self.account else { throw PerpProblem.notReady }
            try await self.service.setExit(kind, at: price, on: position, instrument: market.instrument, replacing: account.exits)
        }
    }

    func addMoney(_ dollars: Double, to position: PerpPosition) async throws {
        try await working {
            #if DEBUG
            if DemoAccount.isOn { return }
            #endif
            try await self.service.addMoney(dollars, to: position)
        }
    }

    /// Moves cash from the wallet and waits for it to arrive in Perps.
    func deposit(_ dollars: Double) async throws {
        try await working {
            #if DEBUG
            if DemoAccount.isOn { return self.depositDemo(dollars) }
            #endif
            // The key first: if that fails, no money has moved.
            if self.session.perpsKey == nil { try await self.session.authorizePerps() }
            let before = (try? await self.service.account())?.portfolio.total ?? 0
            try await self.session.depositToPerps(dollars: dollars)
            for _ in 0..<30 {
                if let now = try? await self.service.account(), now.portfolio.total > before + dollars * 0.5 { return }
                try? await Task.sleep(for: .seconds(2))
            }
            throw PerpMoneyDelay()
        }
    }

    func withdraw(_ dollars: Double) async throws {
        try await working {
            #if DEBUG
            if DemoAccount.isOn { return self.depositDemo(-dollars) }
            #endif
            try await self.session.withdrawFromPerps(dollars: dollars)
        }
        await session.refreshBalances()
    }

    private func working<T>(_ work: @escaping () async throws -> T) async throws -> T {
        guard !isWorking else { throw PerpProblem.refused("busy") }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await work()
            await refresh()
            return result
        } catch {
            // Whatever went wrong, show what's true now.
            await refresh()
            throw error
        }
    }

    /// Polymarket answers a close before the position list catches up.
    private func waitForChange(from old: PerpPosition) async {
        for _ in 0..<8 {
            guard let now = try? await service.account() else { continue }
            if now.portfolio.positions.first(where: { $0.id == old.id })?.size != old.size { return }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }
}

/// The money left the wallet and hasn't shown up in Perps yet.
struct PerpMoneyDelay: Error {
    static let message = "Your money is on its way to Perps. It can take a few minutes, and there’s no need to send it again."
}

/// What to tell someone when a perps action fails.
struct PerpFailure: Equatable {
    let title: String
    let message: String

    init?(_ error: Error) {
        switch error {
        case let problem as PerpProblem:
            title = problem.title
            message = problem.message
        case is PerpMoneyDelay:
            title = "On its way"
            message = PerpMoneyDelay.message
        case let problem as SessionStore.WithdrawError:
            title = "That didn’t go through"
            message = problem.message
        case RelayerClient.RelayerError.timedOut:
            title = "Still going through"
            message = PerpMoneyDelay.message
        case SignerError.cancelled, is CancellationError:
            return nil
        case SignerError.blocked(let reason):
            title = "Your key is locked"
            message = reason
        default:
            let screen = ScreenProblem(error, fallback: "Check your positions, then try again.")
            title = screen.title
            message = screen.message
        }
    }
}

#if DEBUG
/// Made-up positions on real markets at real prices, for the screenshot runs.
extension PerpsAccountStore {
    private func beginDemo() async {
        if prices.isEmpty { await prices.load() }
        func held(_ base: String, _ side: PerpSide, _ money: Double, _ leverage: Int, bought: Double, stop: Double?) -> (PerpPosition, PerpExit?)? {
            guard let market = prices.board.markets.first(where: { $0.instrument.base == base }) else { return nil }
            let entry = market.price * bought
            let plan = PerpPlan(instrument: market.instrument, side: side, money: money, leverage: leverage, price: entry, stopAtLoss: stop)
            return (Self.position(plan, mark: market.price),
                    plan.stopPrice.map { PerpExit(id: market.id, instrument: market.id, kind: .stop, price: $0) })
        }
        try? await readFee()
        agreedFee = pulseFee
        let risky = ScreenshotRoute.is("perp-danger")
        var all = [held("BTC", .long, 50, risky ? 20 : 3, bought: risky ? 1.036 : 0.985, stop: risky ? nil : 0.5)]
        if !risky { all.append(held("NVDA", .short, 40, 2, bought: 0.982, stop: 0.5)) }
        if ["perp-ticket", "perp-fee", "perp-market"].contains(ScreenshotRoute.current) { all = [] }
        let found = all.compactMap(\.self)
        setDemo(PerpAccount(portfolio: Self.portfolio(found.map(\.0), cash: 120), exits: found.compactMap(\.1)))
    }

    private static func position(_ plan: PerpPlan, mark: Double) -> PerpPosition {
        let profit = plan.profit(at: mark)
        return PerpPosition(instrumentId: plan.instrument.id, symbol: plan.instrument.symbol, size: plan.side.sign * plan.quantity,
                            entry: plan.price, leverage: plan.leverage, margin: plan.money + profit,
                            liquidationPrice: plan.liquidationPrice, reportedProfit: profit, value: plan.quantity * mark)
    }

    private static func portfolio(_ positions: [PerpPosition], cash: Double) -> PerpPortfolio {
        PerpPortfolio(positions: positions, total: cash + positions.reduce(0) { $0 + $1.margin }, available: cash, withdrawable: cash)
    }

    fileprivate func setDemo(_ next: PerpAccount) {
        account = next
        readAt = .distantFuture
        phase = .ready
        prices.watch("held", Set(positions.map(\.instrumentId)))
        checkHealth()
    }

    fileprivate func openDemo(_ plan: PerpPlan) async throws -> PerpOpened {
        try await Task.sleep(for: .seconds(0.8))
        guard let account else { throw PerpProblem.notReady }
        let position = Self.position(plan, mark: plan.price)
        setDemo(PerpAccount(portfolio: Self.portfolio(positions + [position], cash: account.portfolio.available - plan.money),
                            exits: account.exits + (plan.stopPrice.map { [PerpExit(id: position.id, instrument: position.id, kind: .stop, price: $0)] } ?? [])))
        return PerpOpened(position: position, isStopOn: true)
    }

    fileprivate func closeDemo(_ position: PerpPosition, share: Double) {
        guard let account else { return }
        setDemo(PerpAccount(portfolio: Self.portfolio(positions.filter { $0.id != position.id }, cash: account.portfolio.available + position.margin),
                            exits: account.exits.filter { $0.instrument != position.id }))
    }

    fileprivate func setExitDemo(_ kind: PerpExit.Kind, at price: Double?, on position: PerpPosition) {
        guard let account else { return }
        var exits = account.exits.filter { !($0.instrument == position.id && $0.kind == kind) }
        if let price { exits.append(PerpExit(id: position.id * 10, instrument: position.id, kind: kind, price: price)) }
        setDemo(PerpAccount(portfolio: account.portfolio, exits: exits))
    }

    fileprivate func depositDemo(_ dollars: Double) {
        guard let account else { return }
        setDemo(PerpAccount(portfolio: Self.portfolio(positions, cash: account.portfolio.available + dollars), exits: account.exits))
    }
}
#endif
#endif
