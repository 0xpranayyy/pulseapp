#if PERPS
import XCTest
@testable import PulseCore

/// Against all 89 live markets, saved 2026-12-25 05:12 UTC.
final class PerpTests: XCTestCase {
    private struct Saved: Decodable {
        let instruments: [PerpInstrument]
        let tickers: [PerpTicker]
        let statistics: [PerpStatistics]
    }

    private let now = Date(timeIntervalSince1970: 1_798_175_565)

    private func saved() throws -> Saved {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/perps", withExtension: "json"))
        return try JSONDecoder().decode(Saved.self, from: Data(contentsOf: url))
    }

    private func board() throws -> PerpBoard {
        let saved = try saved()
        return PerpBoard(instruments: saved.instruments, tickers: saved.tickers, statistics: saved.statistics)
    }

    private func market(_ base: String) throws -> PerpMarket {
        try XCTUnwrap(try board().markets.first { $0.instrument.base == base })
    }

    // MARK: Markets

    func testEveryLiveMarketIsReadAndNamed() throws {
        let board = try board()
        XCTAssertEqual(board.markets.count, 89)
        for market in board.markets {
            XCTAssertNotNil(PerpNames.names[market.instrument.base], "\(market.instrument.base) has no name")
            XCTAssertGreaterThan(market.price, 0)
            XCTAssertNotEqual(market.priceText, "–")
        }
    }

    func testCategoriesCoverEverything() throws {
        let counts = Dictionary(uniqueKeysWithValues: try board().categories.map { ($0.category, $0.count) })
        XCTAssertEqual(counts, [.crypto: 28, .stocks: 38, .preIPO: 9, .indexes: 6, .commodities: 4, .compute: 4])
    }

    func testPreIPOPricesReadAsCompanyValue() throws {
        let openAI = try market("OPENAI")
        XCTAssertEqual(openAI.valuation ?? 0, openAI.price * 1e9, accuracy: 1)
        XCTAssertTrue(openAI.priceText.hasSuffix("T"), openAI.priceText)
        XCTAssertNil(try market("NVDA").valuation)
        XCTAssertEqual(PerpFormat.valuation(1_491_300_000_000), "$1.49T")
        XCTAssertEqual(PerpFormat.valuation(67_120_000_000), "$67.1B")
        // Rounds up into the next unit, never "$1,000B".
        XCTAssertEqual(PerpFormat.valuation(999_600_000_000), "$1.00T")
    }

    func testPrices() {
        XCTAssertEqual(PerpFormat.price(49_533.4, decimals: 1), "$49,533")
        XCTAssertEqual(PerpFormat.price(187.419, decimals: 2), "$187.42")
        XCTAssertEqual(PerpFormat.price(0.0071234, decimals: 6), "$0.00712")
        XCTAssertEqual(PerpFormat.price(0.21, decimals: 5), "$0.210")
        XCTAssertEqual(PerpFormat.change(0.139), "+13.9%")
        XCTAssertEqual(PerpFormat.change(-0.004), "−0.4%")
        XCTAssertEqual(PerpFormat.change(-0.0001), "0.0%")
        XCTAssertEqual(PerpFormat.change(nil), "–")
    }

    func testPopularIsByMoneyTraded() throws {
        let popular = try board().popular(4)
        XCTAssertEqual(popular.first?.name, "Bitcoin")
        XCTAssertEqual(popular.map(\.volume), popular.map(\.volume).sorted(by: >))
    }

    func testTrendingIgnoresQuietMarkets() throws {
        let trending = try board().trending(8)
        XCTAssertEqual(trending.count, 8)
        XCTAssertTrue(trending.allSatisfy { $0.volume >= 100_000 })
        let moves = trending.map { abs($0.change ?? 0) }
        XCTAssertEqual(moves, moves.sorted(by: >))
    }

    func testNewestAreRecentAndInOrder() throws {
        let newest = try board().newest(now: now)
        XCTAssertEqual(newest.first?.instrument.base, "H200")
        XCTAssertTrue(newest.contains { $0.instrument.base == "DEEPSEEK" })
        XCTAssertFalse(newest.contains { $0.instrument.base == "BTC" })
    }

    func testEverySortKeepsEveryMarket() throws {
        let board = try board()
        for sort in PerpSort.allCases {
            XCTAssertEqual(Set(board.list(sort: sort).map(\.id)), Set(board.markets.map(\.id)), sort.title)
        }
        XCTAssertEqual(board.list(sort: .leverage).first?.instrument.maxLeverage, 50)
        XCTAssertGreaterThan(board.list(sort: .gainers).first?.change ?? 0, 0)
        XCTAssertLessThan(board.list(sort: .fallers).first?.change ?? 0, 0)
        XCTAssertEqual(board.list(.preIPO).count, 9)
    }

    func testSearchFindsNameTickerAndCategory() throws {
        let board = try board()
        XCTAssertEqual(board.list(query: "bitc").map(\.instrument.base), ["BTC"])
        XCTAssertEqual(board.list(query: "nvda").map(\.name), ["Nvidia"])
        XCTAssertEqual(board.list(query: "pre-ipo").count, 9)
        XCTAssertTrue(board.list(query: "zzzz").isEmpty)
    }

    func testDayLineEndsOnTheLivePrice() throws {
        for market in try board().markets where !market.dayLine.isEmpty {
            XCTAssertEqual(market.dayLine.last, market.price)
            XCTAssertGreaterThanOrEqual(market.dayLine.count, 2)
            XCTAssertLessThanOrEqual(market.dayLine.count, 27, market.name)
        }
    }

    // MARK: Live updates

    func testLiveUpdateMovesThePriceAndKeepsWhatItLeavesOut() throws {
        // A real frame, 2026-12-25.
        let frame = #"{"ch":"tickers::1","ts":1798175565504,"ets":1798175565500,"sq":149978729664,"data":{"iid":1,"idx":"7419.53504","mark":"7420","last":"7417.1","mid":"7419.8","oi":"141.76529","fr":"0.00000625","nxf":1798178400000}}"#
        let prices = PerpsSocket.parse(Data(frame.utf8))
        XCTAssertEqual(prices.first?.mark, 7420)
        var board = try board()
        let before = try XCTUnwrap(board[1])
        XCTAssertNotNil(before.ticker.longs)
        let order = board.markets.map(\.id)
        board.apply(prices)
        XCTAssertEqual(board[1]?.price, 7420)
        XCTAssertEqual(board[1]?.ticker.longs, before.ticker.longs)
        XCTAssertEqual(board.markets.map(\.id), order)
        XCTAssertTrue(PerpsSocket.parse(Data(#"{"id":1,"data":[{"status":"ok"}]}"#.utf8)).isEmpty)
    }

    func testSubscribesToTheNamedMarketsOnly() {
        XCTAssertEqual(PerpsSocket.message(id: 3, "sub", [6, 1]),
                       #"{"id":3,"req":"sub","chs":["tickers::1","tickers::6"]}"#)
    }

    // MARK: Risk

    private func plan(_ base: String = "BTC", side: PerpSide = .long, money: Double = 50, leverage: Int = 3,
                      price: Double = 50_000, stop: Double? = 0.5) throws -> PerpPlan {
        PerpPlan(instrument: try market(base).instrument, side: side, money: money, leverage: leverage,
                 price: price, stopAtLoss: stop)
    }

    func testForcedCloseIsWhereEquityMeetsMaintenance() throws {
        for side in PerpSide.allCases {
            for leverage in [2, 3, 10, 50] {
                let plan = try plan(side: side, leverage: leverage)
                let close = try XCTUnwrap(plan.liquidationPrice)
                let equity = plan.money + plan.profit(at: close)
                XCTAssertEqual(equity, plan.quantity * close * plan.instrument.maintenanceRate, accuracy: 1e-6)
                XCTAssertEqual(close < plan.price, side == .long)
            }
        }
    }

    func testForcedCloseWorkedExample() throws {
        // $50 at 3× on a 50× market: 1% stays behind it, so (1 − ⅓) ÷ 0.99.
        let plan = try plan()
        XCTAssertEqual(plan.liquidationPrice ?? 0, 50_000 * (2.0 / 3) / 0.99, accuracy: 1)
        XCTAssertEqual(plan.controls, 150, accuracy: 0.01)
    }

    func testFullyBackedLongCannotBeForcedClosed() throws {
        XCTAssertNil(try plan(leverage: 1).liquidationPrice)
        XCTAssertNotNil(try plan(side: .short, leverage: 1).liquidationPrice)
    }

    func testStopLosesTheShareChosen() throws {
        for side in PerpSide.allCases {
            let plan = try plan(side: side, leverage: 5, stop: 0.5)
            XCTAssertEqual(plan.profit(at: try XCTUnwrap(plan.stopPrice)), -25, accuracy: 0.01)
            XCTAssertTrue(plan.stopWorks)
            XCTAssertNil(plan.problem)
        }
    }

    func testStopPastTheForcedCloseIsRefused() throws {
        // At 50× the forced close comes at half the money gone.
        var plan = try plan(leverage: 50, stop: 0.8)
        XCTAssertFalse(plan.stopWorks)
        XCTAssertEqual(plan.problem, .stopTooFar)
        plan.stopAtLoss = plan.deepestStop
        XCTAssertTrue(plan.stopWorks)
        XCTAssertNil(plan.problem)
    }

    func testDeepestStopAlwaysWorks() throws {
        for market in try board().markets {
            for leverage in PerpPlan.leverageSteps(upTo: market.instrument.maxLeverage) {
                for side in PerpSide.allCases {
                    var plan = PerpPlan(instrument: market.instrument, side: side, money: 200, leverage: leverage,
                                        price: market.price)
                    plan.stopAtLoss = plan.deepestStop
                    XCTAssertTrue(plan.stopWorks, "\(market.name) \(side) \(leverage)×")
                }
            }
        }
    }

    func testStartsGentlyOnEveryMarket() throws {
        for market in try board().markets {
            for side in PerpSide.allCases {
                let plan = PerpPlan(instrument: market.instrument, side: side, money: 100, price: market.price)
                XCTAssertEqual(plan.leverage, 2)
                XCTAssertEqual(plan.stopAtLoss, 0.5)
                XCTAssertNil(plan.problem, "\(market.name) \(side)")
            }
        }
    }

    func testNeverLosesMoreThanWasPutIn() throws {
        let plan = try plan(leverage: 10)
        XCTAssertEqual(plan.profit(ifPriceMoves: -0.5), -50)
        XCTAssertEqual(plan.profit(ifPriceMoves: 0.05), 25, accuracy: 0.01)
    }

    func testSizeRoundsDown() throws {
        let plan = try plan("DOGE", money: 7, leverage: 2, price: 0.13)
        XCTAssertEqual(plan.quantity, 107)
        XCTAssertLessThanOrEqual(plan.controls, 14)
    }

    func testAmountLimits() throws {
        XCTAssertEqual(try plan(money: 0).problem, .noAmount)
        guard case .tooSmall(let minimum) = try plan(money: 2, leverage: 2).problem else { return XCTFail() }
        XCTAssertNil(try plan(money: minimum, leverage: 2).problem)
        guard case .tooLarge = try plan(money: 900_000, leverage: 5).problem else { return XCTFail() }
        guard case .tooMuchLeverage(let highest) = try plan(money: 15_000, leverage: 50, stop: nil).problem else { return XCTFail() }
        XCTAssertLessThan(highest, 50)
    }

    // MARK: Watching a position

    private func position(size: Double = 0.003, close: Double? = 33_670) -> PerpPosition {
        PerpPosition(instrumentId: 6, symbol: "BTC-USD", size: size, entry: 50_000, leverage: 3, margin: 50,
                     liquidationPrice: close, reportedProfit: 0, value: 150)
    }

    func testHealthFollowsThePrice() {
        let long = position()
        XCTAssertEqual(long.health(at: 50_000), .fine)
        XCTAssertEqual(long.health(at: 41_000), .watch)
        XCTAssertEqual(long.health(at: 36_000), .danger)
        XCTAssertEqual(long.room(at: 33_000), 0)
        let short = position(size: -0.003, close: 66_000)
        XCTAssertEqual(short.health(at: 45_000), .fine)
        XCTAssertEqual(short.health(at: 63_000), .danger)
        // Backed in full: nothing to watch for.
        XCTAssertEqual(position(close: nil).health(at: 20_000), .fine)
    }

    func testNearestToAForcedCloseComesFirst() {
        func held(_ id: Int, entry: Double, close: Double?) -> PerpPosition {
            PerpPosition(instrumentId: id, symbol: "", size: 1, entry: entry, leverage: 3, margin: 30, liquidationPrice: close,
                         reportedProfit: 0, value: 100)
        }
        let near = held(1, entry: 98, close: 66), far = held(2, entry: 102, close: 60), backed = held(3, entry: 100, close: nil)
        let portfolio = PerpPortfolio(positions: [backed, far, near], total: 0, available: 0, withdrawable: 0)
        XCTAssertEqual(portfolio.mostAtRisk { _ in 100 }?.instrumentId, 1)
        // Trouble outranks a smaller move.
        let sinking = held(4, entry: 200, close: 70)
        XCTAssertEqual(PerpPortfolio(positions: [near, sinking], total: 0, available: 0, withdrawable: 0).mostAtRisk { _ in 100 }?.instrumentId, 4)
    }

    func testHighLeverageStartsAsAWarning() {
        // 50×: 1% of room from the first second.
        let tight = position(close: 49_500)
        XCTAssertEqual(tight.health(at: 50_000), .danger)
    }

    func testAddingMoneyMovesTheForcedClose() throws {
        let rate = try market("BTC").instrument.maintenanceRate
        let mark = 36_000.0
        for size in [0.003, -0.003] {
            let entry = 50_000.0, side: PerpSide = size > 0 ? .long : .short
            let at = size > 0 ? mark : 64_000
            let close = try XCTUnwrap(PerpMath.liquidationPrice(side: side, entry: entry, quantity: 0.003, margin: 50, maintenanceRate: rate))
            let held = position(size: size, close: close)
            let extra = held.moneyToRestore(room: 0.25, at: at, maintenanceRate: rate)
            XCTAssertGreaterThan(extra, 0)
            let moved = try XCTUnwrap(PerpMath.liquidationPrice(side: side, entry: entry, quantity: 0.003, margin: 50 + extra, maintenanceRate: rate))
            XCTAssertEqual(abs(at - moved) / at, 0.25, accuracy: 0.001)
        }
    }

    func testPortfolioFromTheDocs() throws {
        let json = #"{"positions":[{"instrument_id":1,"symbol":"BTC-PERP","size":"-0.01","entry_price":"65000","leverage":5,"cross":false,"initial_margin":"140","maintenance_margin":"65","position_value":"640","liquidation_price":"77000","unrealized_pnl":"10","return_on_equity":"0.07","cumulative_funding":"0"}],"margin":{"total_account_value":"1000","available_order_margin":"870","total_initial_margin":"130","total_maintenance_margin":"65","total_position_value":"650"},"withdrawable":"870","in_liquidation":false,"fee_tier":0,"timestamp":1767000000000}"#
        let portfolio = try JSONDecoder().decode(PerpPortfolio.self, from: Data(json.utf8))
        let position = try XCTUnwrap(portfolio.positions.first)
        XCTAssertEqual(position.side, .short)
        XCTAssertEqual(position.putIn, 130)
        XCTAssertEqual(position.profit(at: 64_000), 10)
        XCTAssertEqual(portfolio.available, 870)
        // A position that can't be read must not quietly disappear.
        let broken = json.replacingOccurrences(of: #""size":"-0.01""#, with: #""size":null"#)
        XCTAssertThrowsError(try JSONDecoder().decode(PerpPortfolio.self, from: Data(broken.utf8)))
    }
}
#endif
