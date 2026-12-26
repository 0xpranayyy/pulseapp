import XCTest
@testable import PulseCore

/// Covers order preparation — the step between what the user types and what
/// gets signed. The trade sheet renders exactly the `PreparedOrder` these
/// produce, so an error here is an error shown to the user as fact.
final class PreparationTests: XCTestCase {

    private func service() -> TradingService {
        TradingService(
            clob: ClobService(authenticator: ClobAuthenticator()),
            configuration: PulseConfiguration(
                builderCode: "0x" + String(repeating: "ab", count: 32)
            )
        ) {
            throw TradingService.TradingError.notAuthenticated
        }
    }

    private func market(tick: Double = 0.01, minSize: Double = 5, fees: Bool = false) -> Market {
        Market(
            id: "1",
            question: "Test?",
            conditionId: "0xabc",
            outcomes: JSONStringArray(["Yes", "No"]),
            clobTokenIds: JSONStringArray(["111", "222"]),
            active: true, closed: false, archived: false,
            acceptingOrders: true, enableOrderBook: true,
            orderPriceMinTickSize: LenientDouble(tick),
            orderMinSize: LenientDouble(minSize),
            feesEnabled: fees
        )
    }

    private var book: OrderBook {
        OrderBook(
            bids: [
                OrderBookLevel(price: 0.48, size: 100),
                OrderBookLevel(price: 0.40, size: 100)
            ],
            asks: [
                OrderBookLevel(price: 0.50, size: 100),
                OrderBookLevel(price: 0.60, size: 100)
            ]
        )
    }

    // MARK: Market orders

    private func prepareBuy(_ amount: Double, book: OrderBook) throws -> TradingService.PreparedOrder {
        try service().prepareMarketOrder(
            market: market(), tokenId: "111", outcomeLabel: "Yes", side: .buy,
            amount: amount, book: book, availableBalance: 100, heldShares: nil,
            slippageLimit: nil, isAuthenticated: true
        )
    }

    func testDocumentedMarketBuyAmounts() throws {
        let json = #"{"min_order_size":"5","tick_size":"0.01","asks":[{"price":"0.52","size":"100"}]}"#
        let book = try JSONDecoder().decode(OrderBook.self, from: Data(json.utf8))
        let amounts = try prepareBuy(10, book: book).signingAmounts()
        XCTAssertEqual(amounts.makerAmount, "10000000")
        XCTAssertEqual(amounts.takerAmount, "19230700")
    }

    func testSmallBuysFollowLiveBookRules() throws {
        let json = #"{"min_order_size":"1","tick_size":"0.001","asks":[{"price":"0.523","size":"100"}]}"#
        let book = try JSONDecoder().decode(OrderBook.self, from: Data(json.utf8))
        for amount in [1.0, 2.0, 2.29] {
            let signed = try prepareBuy(amount, book: book).signingAmounts()
            XCTAssertEqual(signed.usdcAmount, amount)
            XCTAssertEqual(signed.price, 0.523, accuracy: 1e-12)
            XCTAssertTrue(signed.makerAmount.hasSuffix("0000"))
            XCTAssertTrue(signed.takerAmount.hasSuffix("0"))
        }
        XCTAssertNoThrow(try prepareBuy(1, book: self.book))
        XCTAssertNoThrow(try prepareBuy(2, book: self.book))
        XCTAssertThrowsError(try prepareBuy(0.99, book: self.book))
        let fiveShares = try JSONDecoder().decode(OrderBook.self, from: Data(
            #"{"min_order_size":"5","tick_size":"0.01","asks":[{"price":"0.90","size":"100"}]}"#.utf8))
        XCTAssertEqual(try prepareBuy(1, book: fiveShares).signingAmounts().makerAmount, "1000000")
        XCTAssertNoThrow(try prepareBuy(2.50, book: self.book))
    }

    func testSignedBuyNeverMultipliesAllFillsByWorstAsk() throws {
        let signed = try prepareBuy(80, book: book).signingAmounts()
        XCTAssertEqual(signed.makerAmount, "80000000")
        XCTAssertEqual(signed.takerAmount, "133333300")
    }

    func testSmallCoarseTickBuyCannotCrossNextPrice() {
        XCTAssertThrowsError(try OrderAmounts.marketBuy(budget: 1, price: 0.7, tickSize: 0.1))
    }

    func testMarketBuyMatchesTheQuote() throws {
        let order = try service().prepareMarketOrder(
            market: market(), tokenId: "111", outcomeLabel: "Yes",
            side: .buy, amount: 10, book: book,
            availableBalance: 100, heldShares: nil,
            slippageLimit: nil, isAuthenticated: true
        )

        // $10 at 0.50 fills entirely on the first level.
        XCTAssertEqual(order.shares, 20, accuracy: 1e-9)
        XCTAssertEqual(order.notional, 10, accuracy: 1e-9)
        XCTAssertTrue(order.isMarketOrder)
        XCTAssertEqual(order.orderType, .fak, "market orders must not silently rest on the book")
        XCTAssertEqual(order.payoutIfWon, 20, accuracy: 1e-9)
    }

    /// A market order is signed at the worst price it touches, so the order
    /// stays marketable if the book ticks against us between quote and submit.
    func testMarketBuySignsAtTheWorstTouchedPrice() throws {
        let order = try service().prepareMarketOrder(
            market: market(), tokenId: "111", outcomeLabel: "Yes",
            side: .buy, amount: 80, book: book,
            availableBalance: 1000, heldShares: nil,
            slippageLimit: nil, isAuthenticated: true
        )
        // $80 consumes all of 0.50 ($50) and part of 0.60.
        XCTAssertEqual(order.price, 0.60, accuracy: 1e-9)
        XCTAssertGreaterThan(order.price, order.quote?.averagePrice ?? 0)
    }

    func testMarketSellUsesBids() throws {
        let order = try service().prepareMarketOrder(
            market: market(), tokenId: "111", outcomeLabel: "Yes",
            side: .sell, amount: 50, book: book,
            availableBalance: nil, heldShares: 100,
            slippageLimit: nil, isAuthenticated: true
        )
        XCTAssertEqual(order.shares, 50, accuracy: 1e-9)
        XCTAssertEqual(order.notional, 50 * 0.48, accuracy: 1e-9)
        XCTAssertEqual(order.netProceeds, order.notional - order.fees.total, accuracy: 1e-9)
    }

    func testPreparationRejectsInvalidOrders() {
        let service = self.service()

        // Unauthenticated.
        XCTAssertThrowsError(try service.prepareMarketOrder(
            market: market(), tokenId: "111", outcomeLabel: "Yes",
            side: .buy, amount: 10, book: book,
            availableBalance: 100, heldShares: nil,
            slippageLimit: nil, isAuthenticated: false
        ))

        // Over balance.
        XCTAssertThrowsError(try service.prepareMarketOrder(
            market: market(), tokenId: "111", outcomeLabel: "Yes",
            side: .buy, amount: 500, book: book,
            availableBalance: 10, heldShares: nil,
            slippageLimit: nil, isAuthenticated: true
        ))

        // Selling more than is held.
        XCTAssertThrowsError(try service.prepareMarketOrder(
            market: market(), tokenId: "111", outcomeLabel: "Yes",
            side: .sell, amount: 500, book: book,
            availableBalance: nil, heldShares: 10,
            slippageLimit: nil, isAuthenticated: true
        ))
    }

    func testSlippageLimitBlocksAThinBook() {
        let thin = OrderBook(
            bids: [],
            asks: [OrderBookLevel(price: 0.50, size: 1), OrderBookLevel(price: 0.95, size: 1000)]
        )
        XCTAssertThrowsError(try service().prepareMarketOrder(
            market: market(), tokenId: "111", outcomeLabel: "Yes",
            side: .buy, amount: 200, book: thin,
            availableBalance: 1000, heldShares: nil,
            slippageLimit: 0.05, isAuthenticated: true
        )) { error in
            guard case TradingService.TradingError.validation(let issues) = error else {
                return XCTFail("expected a validation failure, got \(error)")
            }
            XCTAssertTrue(issues.contains { if case .excessiveSlippage = $0 { true } else { false } })
        }
    }

    // MARK: Limit orders

    func testLimitOrderRestsAndSnapsToTick() throws {
        let order = try service().prepareLimitOrder(
            market: market(tick: 0.01), tokenId: "111", outcomeLabel: "Yes",
            side: .buy, price: 0.5049, shares: 10, book: book,
            availableBalance: 100, heldShares: nil, isAuthenticated: true
        )
        XCTAssertEqual(order.price, 0.50, accuracy: 1e-9, "price must land on a valid tick")
        XCTAssertEqual(order.orderType, .gtc)
        XCTAssertFalse(order.isMarketOrder)
        XCTAssertNil(order.quote, "a resting order has no book walk")
        XCTAssertEqual(order.notional, 5, accuracy: 1e-9)
    }

    func testLimitOrderRejectsBelowMinimumSize() {
        XCTAssertThrowsError(try service().prepareLimitOrder(
            market: market(minSize: 5), tokenId: "111", outcomeLabel: "Yes",
            side: .buy, price: 0.50, shares: 2, book: book,
            availableBalance: 100, heldShares: nil, isAuthenticated: true
        ))
    }

    // MARK: Fees

    private let fees = FeeSchedule(platformRate: 0.05, platformExponent: 1, builderTakerBps: 100, builderMakerBps: 50)

    /// A resting limit order is a maker order, so it carries no platform fee.
    func testPlatformFeeIsTakerOnly() throws {
        let taker = try service().prepareMarketOrder(
            market: market(fees: true), tokenId: "111", outcomeLabel: "Yes",
            side: .buy, amount: 10, book: book,
            availableBalance: 100, heldShares: nil,
            slippageLimit: nil, isAuthenticated: true, fees: fees
        )
        XCTAssertGreaterThan(taker.fees.platformFee, 0)

        let maker = try service().prepareLimitOrder(
            market: market(tick: 0.01, fees: true), tokenId: "111", outcomeLabel: "Yes",
            side: .buy, price: 0.49, shares: 10, book: book,
            availableBalance: 100, heldShares: nil, isAuthenticated: true, fees: fees
        )
        XCTAssertEqual(maker.fees.platformFee, 0)
        XCTAssertEqual(maker.fees.builderFee, 0.0245, accuracy: 1e-9, "50 bps maker on $4.90")
    }

    /// A limit priced to meet the book fills at once and pays taker fees, so
    /// its cost has to say so.
    func testALimitThatMeetsTheBookPaysTakerFees() throws {
        func fee(_ side: OrderSide, _ price: Double) throws -> Double {
            try service().prepareLimitOrder(
                market: market(tick: 0.01, fees: true), tokenId: "111", outcomeLabel: "Yes",
                side: side, price: price, shares: 10, book: book,
                availableBalance: 100, heldShares: 50, isAuthenticated: true, fees: fees
            ).fees.platformFee
        }
        let ask = try XCTUnwrap(book.bestAsk), bid = try XCTUnwrap(book.bestBid)
        XCTAssertGreaterThan(try fee(.buy, ask), 0)
        XCTAssertEqual(try fee(.buy, ask - 0.01), 0)
        XCTAssertGreaterThan(try fee(.sell, bid), 0)
        XCTAssertEqual(try fee(.sell, bid + 0.01), 0)
    }

    /// A market buy's amount is all-in: trade plus fees equals what was
    /// typed, so spending the whole balance doesn't fail the exchange's
    /// balance check.
    func testMarketBuyIsAllIn() throws {
        let order = try service().prepareMarketOrder(
            market: market(), tokenId: "111", outcomeLabel: "Yes",
            side: .buy, amount: 10, book: book,
            availableBalance: 10, heldShares: nil,
            slippageLimit: nil, isAuthenticated: true, fees: fees
        )
        let signed = try order.signingAmounts()
        XCTAssertTrue(signed.makerAmount.hasSuffix("0000"))
        XCTAssertEqual(signed.usdcAmount, order.notional)
        XCTAssertGreaterThan(order.fees.total, 0)
        XCTAssertLessThan(order.notional, 10)
        XCTAssertLessThanOrEqual(order.totalCost, 10 + 1e-6)
        XCTAssertGreaterThan(order.totalCost, 9.9, "the budget is used, not left idle")
    }

    func testTotalCostAndProceedsDirections() throws {
        let service = self.service()

        let buy = try service.prepareMarketOrder(
            market: market(), tokenId: "111", outcomeLabel: "Yes",
            side: .buy, amount: 10, book: book,
            availableBalance: 100, heldShares: nil,
            slippageLimit: nil, isAuthenticated: true, fees: fees
        )
        // Fees increase what a buyer pays…
        XCTAssertGreaterThan(buy.totalCost, buy.notional)

        let sell = try service.prepareMarketOrder(
            market: market(), tokenId: "111", outcomeLabel: "Yes",
            side: .sell, amount: 50, book: book,
            availableBalance: nil, heldShares: 100,
            slippageLimit: nil, isAuthenticated: true, fees: fees
        )
        // …and reduce what a seller receives.
        XCTAssertLessThan(sell.netProceeds, sell.notional)
    }
}
