import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import PulseCore

/// Vectors made with viem and @msgpack/msgpack from the order packing in
/// `@polymarket/client` 0.24.0.
final class PerpsSigningTests: XCTestCase {
    private let key = "0x0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
    private let coid = "7f9e4a2b6c8d0e1f1234567890abcdef"

    private func signature(_ command: PackedValue) async throws -> String {
        try await PrivateKeySigner(privateKeyHex: key)
            .signTypedData(PerpsTypedData.operation(command, salt: 234_567_890, timestamp: 1_767_000_010_000))
    }

    func testOrder() async throws {
        let order = PerpOrder(instrument: 1, buys: true, price: "65000", quantity: "0.01", timeInForce: "ioc", clientId: coid)
        let command = PackedValue.array([.string("createOrders"), .array([order.signed])])
        XCTAssertEqual(command.packed.hexString(prefixed: true),
                       "0x92ac6372656174654f7264657273919701c3a53635303030a4302e3031a3696f63c2d9203766396534613262366338643065316631323334353637383930616263646566")
        let signed = try await signature(command)
        XCTAssertEqual(signed, "0x3cbe0616dc9c12385132926bf6814f17591ce93008118cf63191c9ef84cc62372059823537e85cdbb924e5f4c1943886b129820c44d7d444055a8aa1871ad1d11b")
    }

    func testOrderWithStop() async throws {
        let entry = PerpOrder(instrument: 6, buys: true, price: "50250", quantity: "0.003", timeInForce: "fok", clientId: coid)
        let stop = PerpOrder(instrument: 6, buys: false, quantity: "0.003", reducesOnly: true, trigger: .stop("41666.7"))
        let signed = try await signature(.array([.string("createOrders"), .array([entry.signed, stop.signed]), .string("order")]))
        XCTAssertEqual(signed, "0xbe26c3ab6f08d3bb332ab2bb2059e5b496032f5f7eb9aeb523daf4b16a1c54ff2c4633f7072d211f3676e7269fc3bbb03f48a19c7c6263f91259ccb893a4505e1c")
    }

    func testPositionExit() {
        let take = PerpOrder(instrument: 6, buys: true, quantity: "0", reducesOnly: true, trigger: .take("70000"))
        XCTAssertEqual(PackedValue.array([.string("createOrders"), .array([take.signed]), .string("position")]).packed.hexString(prefixed: true),
                       "0x93ac6372656174654f7264657273919606c3a130c2c393c3a53730303030a27470a8706f736974696f6e")
    }

    func testLeverageMarginAndCancel() async throws {
        let leverage = try await signature(.array([.string("updateLeverage"), .array([.uint(1), .uint(5), .bool(false)])]))
        XCTAssertEqual(leverage, "0x67dbfd78c12167f65a609ab4bfe3fd7bcf779aca4c5eea372dadf83f8951a64d69988087fa80a9763c91b8bedad555ef5bc1100b353ac7818156ae1efffb145f1b")
        let margin = try await signature(.array([.string("updateMargin"), .array([.uint(42), .string("-25.00")])]))
        XCTAssertEqual(margin, "0x4c006fa439358c2f23538b7ae82cddfe229842b7f42082ea782463aa60086ec037c905ccfd891f1979fa54a6117c477d991781d5e1dbf66473050a1de20881f11c")
        let cancel = try await signature(.array([.string("cancelOrders"), .array([.uint(1_234_567_890), .uint(7)])]))
        XCTAssertEqual(cancel, "0x2b6b5f282b5b93e6899eb0d0246836d08f0ed405ccd4852046ff3ec9ad20ea1c6ef868081d1aea95bbc08ee920b050cc819db2cc86e7fb4dbd9580a3c038ddcd1c")
    }

    func testSessionAndWithdrawal() async throws {
        let signer = try PrivateKeySigner(privateKeyHex: key)
        let owner = try await signer.address
        let proxy = try await signer.signTypedData(PerpsTypedData.createProxy(
            address: "0x1111111111111111111111111111111111111111", expires: 1_767_225_600_000, salt: 123_456_789, timestamp: 1_767_000_000_000))
        XCTAssertEqual(proxy, "0xbcb57c9cd848dcf321c74d2e48e2f0f95f00cacdeb6e3e43f1ba2e97c95f8ab34597c9ee339a4599eb0b593d9cff27d3d50a5c33f9b69c3ec77ef0327d4416bb1b")
        let withdrawal = try await signer.signTypedData(PerpsTypedData.withdraw(
            account: owner, amount: 10_000_000, to: "0x2222222222222222222222222222222222222222", salt: 555_555_555, timestamp: 1_767_000_014))
        XCTAssertEqual(withdrawal, "0xf0d77cb85003419d25c5e7197ce35d35377a7f0352ef8dedf953387d786c67cb0213c982ad1c3e8d2685dc8bc8967fa37eb3b900efb5b203dc414beb83bd8d831c")
    }

    func testDepositApprovesOnlyTheAmount() throws {
        let calls = try XCTUnwrap(PerpsTradingService.depositCalls(dollars: 10, owner: "0xFCAd0B19bB29D4674531d6f115237E16AfCE377c"))
        XCTAssertEqual(calls.map(\.data), [
            "0x095ea7b3000000000000000000000000dca4af75705dbb50f62437045aff9921947917d20000000000000000000000000000000000000000000000000000000000989680",
            "0xf45346dc000000000000000000000000c011a7e12a19f7b1f670d46f03b03f3342e82dfb0000000000000000000000000000000000000000000000000000000000989680000000000000000000000000fcad0b19bb29d4674531d6f115237e16afce377c"
        ])
        XCTAssertNil(PerpsTradingService.depositCalls(dollars: 0, owner: "0xFCAd0B19bB29D4674531d6f115237E16AfCE377c"))
    }

    func testPriceLimitNeverAllowsMoreThanAgreed() {
        XCTAssertEqual(PerpsTradingService.worstPrice(50_000, buying: true, allowance: 0.005, decimals: 1), "50250")
        XCTAssertEqual(PerpsTradingService.worstPrice(50_000, buying: false, allowance: 0.005, decimals: 1), "49750")
        XCTAssertLessThanOrEqual(Double(PerpsTradingService.worstPrice(0.0071234, buying: true, allowance: 0.005, decimals: 6))!, 0.0071234 * 1.005)
        XCTAssertGreaterThanOrEqual(Double(PerpsTradingService.worstPrice(0.0071234, buying: false, allowance: 0.005, decimals: 6))!, 0.0071234 * 0.995)
    }

    func testNumbersAreWrittenPlainly() {
        XCTAssertEqual(PerpDecimal.text(65_000, decimals: 1), "65000")
        XCTAssertEqual(PerpDecimal.text(0.0100, decimals: 5), "0.01")
        XCTAssertEqual(PerpDecimal.text(100, decimals: 0), "100")
        XCTAssertEqual(PerpDecimal.text(0.000012, decimals: 6), "0.000012")
    }

    func testMoneyMovesAreNeverRetried() {
        for (method, path) in [(HTTPRequest.Method.post, "/v1/trade/orders"), (.patch, "/v1/trade/margin"),
                               (.delete, "/v1/trade/orders"), (.post, "/v1/account/withdraw")] {
            XCTAssertFalse(HTTPRequest(method: method, path: path).allowsAutomaticRetry, path)
        }
        XCTAssertTrue(HTTPRequest(path: "/v1/account/portfolio").allowsAutomaticRetry)
    }
}

final class PerpsTradingTests: XCTestCase {
    private func bitcoin() throws -> PerpInstrument {
        struct Saved: Decodable { let instruments: [PerpInstrument] }
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/perps", withExtension: "json"))
        return try XCTUnwrap(try JSONDecoder().decode(Saved.self, from: Data(contentsOf: url)).instruments.first { $0.base == "BTC" })
    }

    private func service() -> PerpsTradingService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Exchange.self]
        let client = HTTPClient(baseURL: PolymarketHost.perps, session: URLSession(configuration: configuration))
        return PerpsTradingService(client: client) {
            PerpCredentials(privateKeyHex: "0x0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
                            address: "0xFCAd0B19bB29D4674531d6f115237E16AfCE377c", secret: "s", owner: "0x1", expires: .distantFuture)
        }
    }

    private func plan() throws -> PerpPlan { PerpPlan(instrument: try bitcoin(), side: .long, money: 50, leverage: 3, price: 50_000) }

    override func setUp() { Exchange.reset() }

    func testOpensAtTheChosenLeverageWithItsStop() async throws {
        let opened = try await service().open(try plan())
        XCTAssertTrue(opened.isStopOn)
        XCTAssertEqual(opened.position.quantity, 0.003, accuracy: 1e-9)
        let sent = Exchange.sent
        XCTAssertEqual(sent.map(\.type), ["updateLeverage", "createOrders"])
        XCTAssertEqual(sent[0].args["lev"] as? Int, 3)
        XCTAssertEqual(sent[0].args["cross"] as? Bool, false)
        let orders = sent[1].orders
        XCTAssertEqual(orders.count, 2)
        XCTAssertEqual(orders[0]["tif"] as? String, "fok")
        XCTAssertEqual(orders[0]["p"] as? String, "50250")
        XCTAssertEqual(orders[1]["ro"] as? Bool, true)
        XCTAssertEqual(orders[1]["buy"] as? Bool, false)
    }

    func testNothingIsBoughtIfLeverageCannotBeSet() async throws {
        Exchange.change { $0.leverageError = "invalid_leverage" }
        await expect(.tooMuchLeverage) { _ = try await self.service().open(try self.plan()) }
        XCTAssertFalse(Exchange.sent.contains { $0.type == "createOrders" })
    }

    func testMissingStopIsPutBack() async throws {
        Exchange.change { $0.dropsBracketStop = true }
        let opened = try await service().open(try plan())
        XCTAssertTrue(opened.isStopOn)
        XCTAssertEqual(Exchange.sent.last?.group, "position")
    }

    func testSaysSoWhenTheStopCannotBeSet() async throws {
        Exchange.change { $0.dropsBracketStop = true; $0.refusesExits = true }
        let opened = try await service().open(try plan())
        XCTAssertFalse(opened.isStopOn)
    }

    func testLostAnswerIsLookedUpNotSentAgain() async throws {
        Exchange.change { $0.losesOrderReply = true }
        let opened = try await service().open(try plan())
        XCTAssertEqual(opened.position.quantity, 0.003, accuracy: 1e-9)
        XCTAssertEqual(Exchange.sent.filter { $0.type == "createOrders" }.count, 1)
    }

    func testOrderThatCannotFillInFullBuysNothing() async throws {
        Exchange.change { $0.status = "fok_unfilled" }
        await expect(.priceMoved) { _ = try await self.service().open(try self.plan()) }
        XCTAssertEqual(Exchange.sent.filter { $0.type == "createOrders" }.count, 1)
    }

    func testRefusesASecondPositionAndTooLittleMoney() async throws {
        _ = try await service().open(try plan())
        await expect(.alreadyOpen) { _ = try await self.service().open(try self.plan()) }
        Exchange.reset()
        Exchange.change { $0.available = 50 }
        // Enough for the position but not the fee on top.
        await expect(.notEnoughMoney) { _ = try await self.service().open(try self.plan()) }
        XCTAssertTrue(Exchange.sent.isEmpty)
    }

    func testCloseOnlyEverReduces() async throws {
        let service = service()
        let opened = try await service.open(try plan())
        try await service.close(opened.position, instrument: try bitcoin(), price: 49_000)
        let order = try XCTUnwrap(Exchange.sent.last?.orders.first)
        XCTAssertEqual(order["ro"] as? Bool, true)
        XCTAssertEqual(order["buy"] as? Bool, false)
        XCTAssertEqual(order["qty"] as? String, "0.003")
        let after = try await service.account()
        XCTAssertTrue(after.portfolio.positions.isEmpty)
    }

    func testMovingAStopThatFailsKeepsTheOldOne() async throws {
        let service = service(), bitcoin = try bitcoin()
        let opened = try await service.open(try plan())
        let before = try await service.account()
        Exchange.change { $0.refusesExitAt = "60000" }
        await expect(.stopTooClose) {
            try await service.setExit(.stop, at: 60_000, on: opened.position, instrument: bitcoin, replacing: before.exits)
        }
        let after = try await service.account()
        XCTAssertEqual(after.exit(.stop, for: bitcoin.id)?.price ?? 0, before.exit(.stop, for: bitcoin.id)?.price ?? -1, accuracy: 0.1)
    }

    func testAddingMoneyIsSentOnceEvenIfTheAnswerIsLost() async throws {
        let service = service()
        let opened = try await service.open(try plan())
        Exchange.change { $0.losesMarginReply = true }
        await expect(.unknownOutcome) { try await service.addMoney(20, to: opened.position) }
        XCTAssertEqual(Exchange.sent.filter { $0.type == "updateMargin" }.count, 1)
        XCTAssertEqual(Exchange.sent.last?.args["amt"] as? String, "20")
    }

    private func expect(_ problem: PerpProblem, file: StaticString = #filePath, line: UInt = #line,
                        _ work: @escaping () async throws -> Void) async {
        do {
            try await work()
            XCTFail("Expected \(problem)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? PerpProblem, problem, file: file, line: line)
        }
    }
}

/// A tiny exchange that remembers what it was told.
private final class Exchange: URLProtocol, @unchecked Sendable {
    struct Sent {
        let type: String
        let group: String?
        let args: [String: Any]
        let orders: [[String: Any]]
    }

    struct State {
        var available = 1_000.0
        var size = 0.0
        var exits: [(id: Int, kind: String, price: String)] = []
        var nextId = 100
        var status = "filled"
        var leverageError: String?
        var dropsBracketStop = false
        var refusesExits = false
        var refusesExitAt: String?
        var losesOrderReply = false
        var losesMarginReply = false
        var sent: [Sent] = []
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var state = State()

    static func reset() { lock.withLock { state = State() } }
    static func change(_ edit: (inout State) -> Void) { lock.withLock { edit(&state) } }
    static var sent: [Sent] { lock.withLock { state.sent } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while case let n = stream.read(&buffer, maxLength: buffer.count), n > 0 { data += buffer[0..<n] }
            stream.close()
        }
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let path = request.url!.path, op = body?["op"] as? [String: Any]
        guard let reply = Self.lock.withLock({ Self.answer(path, op, &Self.state) }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            return
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// `nil` is a connection that drops after the work was done.
    private static func answer(_ path: String, _ op: [String: Any]?, _ s: inout State) -> String? {
        if let op, let type = op["type"] as? String {
            s.sent.append(Sent(type: type, group: op["grp"] as? String, args: op["args"] as? [String: Any] ?? [:],
                               orders: op["args"] as? [[String: Any]] ?? []))
        }
        let ok = #"{"status":"ok"}"#
        switch path {
        case "/v1/account/portfolio":
            let position = #"{"instrument_id":6,"symbol":"BTC-USD","size":"\#(s.size)","entry_price":"50000","leverage":3,"cross":false,"initial_margin":"50","position_value":"150","liquidation_price":"33670","unrealized_pnl":"0","cumulative_funding":"0"}"#
            return #"{"positions":[\#(s.size == 0 ? "" : position)],"margin":{"total_account_value":"1000","available_order_margin":"\#(s.available)"},"withdrawable":"900","in_liquidation":false}"#
        case "/v1/account/open-orders":
            return "[" + s.exits.map { #"{"order_id":\#($0.id),"instrument_id":6,"tpsl":{"kind":"\#($0.kind)","scope":"position","trp":"\#($0.price)"}}"# }.joined(separator: ",") + "]"
        case "/v1/account/orders":
            return #"[{"status":"\#(s.status)"}]"#
        case "/v1/trade/leverage":
            return s.leverageError.map { #"{"status":"err","error":"\#($0)"}"# } ?? ok
        case "/v1/trade/margin":
            return s.losesMarginReply ? nil : ok
        case "/v1/trade/orders":
            if op?["type"] as? String == "cancelOrders" {
                let ids = op?["args"] as? [Int] ?? []
                s.exits.removeAll { ids.contains($0.id) }
                return "[" + ids.map { _ in ok }.joined(separator: ",") + "]"
            }
            let orders = op?["args"] as? [[String: Any]] ?? [], group = op?["grp"] as? String
            var acks: [String] = []
            for order in orders {
                if let trigger = order["tr"] as? [String: Any], let price = trigger["trp"] as? String {
                    if s.refusesExits || price == s.refusesExitAt {
                        acks.append(#"{"status":"err","error":"tp_sl_trigger_past_liquidation"}"#)
                        continue
                    }
                    if !(group == "order" && s.dropsBracketStop) {
                        s.nextId += 1
                        s.exits.append((s.nextId, trigger["tpsl"] as? String ?? "", price))
                    }
                } else if s.status == "filled" {
                    let quantity = Double(order["qty"] as? String ?? "") ?? 0
                    s.size += (order["buy"] as? Bool == true ? 1 : -1) * quantity
                    if abs(s.size) < 1e-9 { s.size = 0; s.exits = [] }
                }
                acks.append(ok)
            }
            return s.losesOrderReply ? nil : "[" + acks.joined(separator: ",") + "]"
        default:
            return "{}"
        }
    }
}
