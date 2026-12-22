import XCTest
@testable import PulseCore

final class ConcurrentMapTests: XCTestCase {
    func testKeepsOrderWhateverFinishesFirst() async {
        let out = await concurrentMap([3, 1, 2]) { n -> Int in
            try? await Task.sleep(nanoseconds: UInt64(n) * 20_000_000)
            return n * 10
        }
        XCTAssertEqual(out, [30, 10, 20])
    }

    func testRunsAtOnce() async {
        let start = Date()
        _ = await concurrentMap(Array(0..<8)) { _ in try? await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
    }

    func testCancellingTheCallerCancelsTheWork() async {
        let outer = Task {
            await concurrentMap([1, 2]) { _ -> Bool in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                return Task.isCancelled
            }
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        outer.cancel()
        let cancelled = await outer.value
        XCTAssertEqual(cancelled, [true, true])
    }
}
