import XCTest
@testable import PulseCore

/// Fitting fetched price history to the range on screen.
final class PriceSeriesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private var end: Int { 1_000_000 }

    private func point(_ secondsAgo: Int, _ p: Double) -> PricePoint {
        PricePoint(t: end - secondsAgo, p: p)
    }

    func testClipsToTheSpanAndCarriesThePriorPriceIn() {
        let points = [point(7_200, 0.40), point(5_000, 0.45), point(1_800, 0.50), point(600, 0.55)]
        let fitted = PriceSeries.fitted(points, span: 3_600, now: now, current: nil)

        XCTAssertEqual(fitted.map(\.t), [end - 3_600, end - 1_800, end - 600])
        XCTAssertEqual(fitted.first?.p, 0.45, "the last price before the window opens it")
    }

    func testAQuietWindowStillDrawsALine() {
        // Nothing inside the last hour: the price stood all hour, then the
        // live price ends the line.
        let points = [point(9_000, 0.30), point(7_000, 0.32)]
        let fitted = PriceSeries.fitted(points, span: 3_600, now: now, current: 0.33)

        XCTAssertEqual(fitted, [PricePoint(t: end - 3_600, p: 0.32), PricePoint(t: end, p: 0.33)])
    }

    func testDoesNotCarryInWhenAPointSitsOnTheStart() {
        let points = [point(5_000, 0.2), point(3_600, 0.25), point(100, 0.3)]
        let fitted = PriceSeries.fitted(points, span: 3_600, now: now, current: nil)
        XCTAssertEqual(fitted.map(\.p), [0.25, 0.3])
    }

    func testEndsAtNowWithTheLivePrice() {
        let points = [point(3_000, 0.6), point(2_000, 0.62)]
        let fitted = PriceSeries.fitted(points, span: 3_600, now: now, current: 0.7)
        XCTAssertEqual(fitted.last, PricePoint(t: end, p: 0.7))
        XCTAssertEqual(fitted.count, 3)
    }

    func testReplacesRatherThanDuplicatesAPointAtNow() {
        let points = [point(3_000, 0.6), point(0, 0.62)]
        let fitted = PriceSeries.fitted(points, span: 3_600, now: now, current: 0.64)
        XCTAssertEqual(fitted.map(\.t), [end - 3_000, end])
        XCTAssertEqual(fitted.last?.p, 0.64)
    }

    func testNoHistoryStaysEmptyEvenWithALivePrice() {
        // One live price is not a history; the chart says so instead of
        // drawing a dot.
        XCTAssertTrue(PriceSeries.fitted([], span: 3_600, now: now, current: 0.5).isEmpty)
    }

    func testWholeHistoryKeepsEverythingAndSortsIt() {
        let points = [point(100, 0.3), point(90_000, 0.1), point(50_000, 0.2)]
        let fitted = PriceSeries.fitted(points, span: nil, now: now, current: nil)
        XCTAssertEqual(fitted.map(\.t), fitted.map(\.t).sorted())
        XCTAssertEqual(fitted.count, 3)
    }

    func testDropsImpossiblePrices() {
        let points = [point(500, 1.5), point(400, -0.1), point(300, 0.4), PricePoint(t: 0, p: 0.4)]
        let fitted = PriceSeries.fitted(points, span: 3_600, now: now, current: nil)
        XCTAssertEqual(fitted, [point(300, 0.4)])
    }

    // MARK: Request

    func testRequestsTheDataAPIParameters() {
        let query = DataService.priceHistoryQuery(tokenId: "123", interval: .oneHour)
        XCTAssertEqual(query["token_id"], "123")
        XCTAssertEqual(query["interval"], "6h", "short ranges widen to find the opening price")
        XCTAssertEqual(query["bucket_seconds"], "60")
        XCTAssertNil(query["market"] ?? nil, "the retired CLOB parameter name")
    }

    /// The documented floors: 300s for 1w, 600s for 1m and max, and 60s
    /// to 86400s overall.
    func testBucketsRespectTheDocumentedFloors() {
        for interval in PriceHistoryInterval.allCases {
            XCTAssertTrue((60...86_400).contains(interval.bucketSeconds))
        }
        XCTAssertGreaterThanOrEqual(PriceHistoryInterval.oneWeek.bucketSeconds, 300)
        XCTAssertGreaterThanOrEqual(PriceHistoryInterval.oneMonth.bucketSeconds, 600)
        XCTAssertGreaterThanOrEqual(PriceHistoryInterval.max.bucketSeconds, 600)
    }

    func testEveryRangeRequestsAtLeastItsOwnSpan() {
        for interval in PriceHistoryInterval.allCases {
            let requested = interval.requestInterval.span ?? .max
            XCTAssertGreaterThanOrEqual(requested, interval.span ?? .max)
        }
    }
}
