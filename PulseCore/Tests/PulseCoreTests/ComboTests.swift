import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import PulseCore

final class ComboTests: XCTestCase {
    private let wallet = "0x4a9ba12ebef929353676e144ff8028eaeae093d8"
    private let token = "1387352370719369805246888493852725989714625604801006458511599757238615408640"
    private let condition = "0x031136af7767ff46d478a5c9d857cf1a370000000000000000000000000000"
    private let key = "0x" + String(repeating: "0", count: 63) + "1"

    private func leg(_ id: String, _ chance: Double, market: String? = nil, game: String? = nil,
                     winner: Bool = false) -> ComboLeg {
        ComboLeg(id: id, name: id, marketId: market ?? "m\(id)", outcomeIndex: 0, priceToken: "t\(id)",
                 gameKey: game ?? "g\(id)", decidesWinner: winner, chance: chance)
    }

    // MARK: Building

    func testChanceShrinksWithEveryPick() {
        let draft = ComboDraft(legs: [leg("1", 0.725), leg("2", 0.645), leg("3", 0.69)])
        XCTAssertEqual(draft.remaining[0], 0.725, accuracy: 1e-9)
        XCTAssertEqual(draft.remaining[1], 0.467625, accuracy: 1e-9)
        XCTAssertEqual(draft.chance, 0.32266, accuracy: 1e-5)
    }

    private func event(_ name: String) throws -> Event {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/combo_events", withExtension: "json"))
        return try XCTUnwrap(JSONDecoder().decode([String: Event].self, from: Data(contentsOf: url))[name])
    }

    private func pick(_ event: Event, _ market: Int, _ side: Int) throws -> ComboLeg {
        try XCTUnwrap(ComboLeg(event: event, market: try XCTUnwrap(event.markets)[market], outcomeIndex: side))
    }

    /// Polymarket's rule, on the ids it really gives these markets.
    func testPicksThatCannotBothHappenAreHeldBack() throws {
        let nba = try event("nba"), soccer = try event("soccer"), score = try event("score")
        // Both sides of one market.
        var draft = ComboDraft(legs: [try pick(nba, 0, 0)])
        XCTAssertEqual(draft.toggle(try pick(nba, 0, 1)), .conflict([try pick(nba, 0, 0)]))
        XCTAssertEqual(draft.legs, [try pick(nba, 0, 0)], "nothing changes until the person decides")
        // Two winners of one match, and two final scores.
        for e in [soccer, score] {
            var draft = ComboDraft(legs: [try pick(e, 0, 0)])
            XCTAssertEqual(draft.toggle(try pick(e, 1, 0)), .conflict([try pick(e, 0, 0)]))
            XCTAssertEqual(draft.toggle(try pick(e, 1, 1)), .added, "one wins and the other doesn't")
            XCTAssertEqual(draft.toggle(try pick(e, 2, 1)), .added, "several can fail to win")
        }
        // Related isn't contradictory: a winner with a total, two totals.
        let totals = (nba.markets ?? []).indices.filter { nba.markets?[$0].sportsMarketType == "totals" }
        XCTAssertEqual(draft.toggle(try pick(nba, totals[0], 0)), .added)
        XCTAssertEqual(draft.toggle(try pick(nba, totals[1], 0)), .added)
        XCTAssertEqual(draft.toggle(try pick(soccer, 0, 0)), .added)
    }

    func testReplacingTakesThePlaceOfWhatItRulesOut() throws {
        let soccer = try event("soccer"), nba = try event("nba")
        var draft = ComboDraft(legs: [try pick(soccer, 0, 0), try pick(nba, 0, 0)])
        draft.replace(with: try pick(soccer, 1, 0))
        XCTAssertEqual(draft.legs, [try pick(soccer, 1, 0), try pick(nba, 0, 0)])
        // Flipping a pick keeps its place too.
        draft.replace(try pick(nba, 0, 0).id, with: try pick(nba, 0, 1))
        XCTAssertEqual(draft.legs, [try pick(soccer, 1, 0), try pick(nba, 0, 1)])
    }

    // MARK: The numbers

    func testMultiplierPayoutAndReturn() {
        // 1/0.50 × 1/0.80 = 2.5: $10 pays $25, up $15, +150%.
        let made = ComboEstimate(legs: [leg("1", 0.5), leg("2", 0.8)], dollars: 10)
        XCTAssertEqual(made.multiplier, 2.5, accuracy: 1e-9)
        XCTAssertEqual(made.payout, 25, accuracy: 1e-9)
        XCTAssertEqual(made.profit, 15, accuracy: 1e-9)
        XCTAssertEqual(made.returnRate, 1.5, accuracy: 1e-9)
        XCTAssertFalse(made.isExact)
        XCTAssertEqual(Format.multiplier(2.468), "2.47x")
        XCTAssertEqual(Format.multiplier(38.12), "38.1x")
        XCTAssertEqual(Format.multiplier(12_345), "12,345x")
        XCTAssertEqual(Format.returnRate(3.64), "+364%")
        XCTAssertEqual(Format.returnRate(-0.123), "−12%")
        XCTAssertEqual(Format.returnRate(122.45), "+12,245%")
    }

    /// One order at 98¢ in an empty market is not what a 51% pick costs.
    func testALonelyAskIsNotAPrice() {
        XCTAssertEqual(ComboLeg.buyPrice(ask: 0.98, chance: 0.51), 0.51)
        XCTAssertEqual(ComboLeg.buyPrice(ask: 0.53, chance: 0.51), 0.53)
        XCTAssertEqual(ComboLeg.buyPrice(ask: 0.49, chance: 0.51), 0.49)
    }

    /// The multiplier is what buying costs, not the middle of the book.
    func testPicksCostTheAskOnBothSides() throws {
        let nba = try event("nba"), market = try XCTUnwrap(nba.markets?.first)
        let bid = try XCTUnwrap(market.bestBid?.value), ask = try XCTUnwrap(market.bestAsk?.value)
        XCTAssertEqual(try pick(nba, 0, 0).price, ask, accuracy: 1e-9)
        XCTAssertEqual(try pick(nba, 0, 1).price, 1 - bid, accuracy: 1e-9)
        let token = try XCTUnwrap(market.noTokenId)
        XCTAssertEqual(try pick(nba, 0, 1).withBuyPrices([token: 0.25]).multiplier, 4, accuracy: 1e-9)
    }

    func testAQuoteGivesTheExactFigures() async throws {
        GatewayStub.script([(200, reply())])
        let quote = try await service().priceToBuy(legs: ["11", "22"], dollars: 10)
        let made = ComboEstimate(quote: quote)
        XCTAssertEqual(made.multiplier, 2.94, accuracy: 1e-9)
        XCTAssertEqual(made.returnRate, 1.94, accuracy: 1e-9)
        XCTAssertTrue(made.isExact)
    }

    func testOnlyTheSameOrABetterPriceStandsInForAnAgreedOne() {
        func quote(_ paid: UInt64, _ got: UInt64, side: OrderSide = .buy, position: String = "p") -> ComboQuote {
            ComboQuote(requestId: "r", quoteId: "\(paid)-\(got)", side: side, wallet: "w", positionId: position, legs: [],
                       makerAmount: paid, takerAmount: got, required: paid, received: got, receivedAt: Date(), deadline: nil)
        }
        let agreed = quote(10, 25)
        XCTAssertTrue(quote(10, 25).isNoWorse(than: agreed))
        XCTAssertTrue(quote(10, 26).isNoWorse(than: agreed))
        XCTAssertFalse(quote(10, 24).isNoWorse(than: agreed), "pays less")
        XCTAssertFalse(quote(11, 30).isNoWorse(than: agreed), "costs more")
        XCTAssertFalse(quote(10, 30, position: "q").isNoWorse(than: agreed), "another combo")
        XCTAssertFalse(quote(10, 30, side: .sell).isNoWorse(than: agreed))
    }

    func testAsksStayUnderFifteenAMinute() {
        var pace = ComboPace(), now = Date(timeIntervalSince1970: 0), sent: [Date] = []
        for _ in 0..<60 {
            now += pace.wait(at: now)
            pace.record(at: now)
            sent.append(now)
            now += 0.5
        }
        for start in sent {
            let inWindow = sent.filter { $0 >= start && $0.timeIntervalSince(start) < 60 }.count
            XCTAssertLessThanOrEqual(inWindow, 14)
        }
    }

    // MARK: What a game offers

    func testAGameFoldsItsLinesIntoLadders() throws {
        let nba = try event("nba"), sections = ComboCatalog.sections(nba)
        let total = try XCTUnwrap(sections.first?.ladders.filter { $0.title == "Total" })
        XCTAssertEqual(total.count, 1, "one row for every total")
        XCTAssertEqual(total[0].title, "Total")
        let lines = total[0].offers.compactMap(\.line)
        XCTAssertEqual(lines.count, 8)
        XCTAssertEqual(total[0].offers[0].sides.map(\.label), ["Over", "Under"])
        let spread = try XCTUnwrap(sections.first?.ladders.filter { $0.title == "Spread" })
        XCTAssertEqual(spread.count, 1, "both teams' lines share a ladder")
        XCTAssertEqual(spread[0].title, "Spread")
        let handicaps = spread[0].offers.compactMap(\.line)
        XCTAssertEqual(handicaps.count, spread[0].offers.count)
        XCTAssertEqual(handicaps, handicaps.sorted(), "the line is the first team's, whoever is favoured")
        for offer in spread[0].offers {
            XCTAssertTrue(offer.sides[0].label.hasSuffix(ComboCatalog.signed(offer.line ?? 0)), offer.sides[0].label)
        }
        // Every rung reads from the same team.
        XCTAssertEqual(Set(spread[0].offers.map { $0.sides[0].label.split(separator: " ")[0] }).count, 1)
        let points = try XCTUnwrap(sections.first { $0.id == "points" }?.ladders)
        XCTAssertLessThan(points.count, 10)
        XCTAssertTrue(points.allSatisfy { $0.title.hasSuffix(" points") }, "\(points.map(\.title))")
        XCTAssertEqual(points[0].offers[0].sides.map(\.label), ["Over", "Under"], "Yes/No on a number is over/under")
        XCTAssertEqual(sections[0].ladders.map(\.title), ["Winner", "Spread", "Total"])
        XCTAssertEqual(sections[0].ladders[0].offers[0].sides.map(\.label), ["76ers", "Lakers"])
        XCTAssertEqual(ComboCatalog.game(nba)?.count, nba.markets?.count)
        // A match's three results are one row.
        let soccer = ComboCatalog.sections(try event("soccer"))
        XCTAssertEqual(soccer.flatMap(\.ladders).map { $0.offers[0].sides.count }, [3])
    }

    func testStopsAtTheMaximum() {
        var draft = ComboDraft(legs: (0..<ComboDraft.maximum).map { leg("\($0)", 0.9) })
        XCTAssertEqual(draft.toggle(leg("extra", 0.9)), .full)
        XCTAssertEqual(draft.legs.count, ComboDraft.maximum)
    }

    func testLivePricesReachBothSides() {
        var no = leg("1", 0.4)
        no = ComboLeg(id: "1", name: "", marketId: "m", outcomeIndex: 1, priceToken: "t", gameKey: "g", chance: 0.4)
        XCTAssertEqual(no.withLivePrices(["t": 0.7]).chance, 0.3, accuracy: 1e-9)
        XCTAssertEqual(no.withLivePrices(["other": 0.7]).chance, 0.4)
        XCTAssertEqual(no.withLivePrices(["t": 1]).chance, 0.4, "a settled price isn't a chance")
    }

    // MARK: Names, from questions Polymarket really asks

    private func name(_ q: String, _ outcomes: [String], _ i: Int, _ type: String?, _ event: String?) -> String {
        let made = ComboLegName.make(question: q, outcomes: outcomes, outcomeIndex: i, type: type, event: event)
        return made.context.map { "\(made.text) | \($0)" } ?? made.text
    }

    func testNames() {
        let ou = ["Over", "Under"], yn = ["Yes", "No"]
        XCTAssertEqual(name("Texans vs. Eagles", ["Texans", "Eagles"], 1, "moneyline", "Texans vs. Eagles"), "Eagles beat Texans")
        XCTAssertEqual(name("Will Arsenal FC win on 2026-12-27?", yn, 0, "moneyline", "Crystal Palace FC vs. Arsenal FC"),
                       "Arsenal FC win | Crystal Palace FC vs. Arsenal FC")
        XCTAssertEqual(name("Will Arsenal FC win on 2026-12-27?", yn, 1, "moneyline", "A vs. B"), "Arsenal FC don’t win | A vs. B")
        XCTAssertEqual(name("Will A vs. B end in a draw?", yn, 0, "moneyline", "A vs. B"), "It’s a draw | A vs. B")
        XCTAssertEqual(name("Texans vs. Eagles: O/U 32.5", ou, 0, "totals", "Texans vs. Eagles"), "Over 32.5 | Texans vs. Eagles")
        XCTAssertEqual(name("A vs. B: O/U 5.5", ou, 1, "totals", "A vs. B - More Markets"), "Under 5.5 | A vs. B")
        XCTAssertEqual(name("Pelicans vs. Thunder: 1H O/U 129.5", ou, 1, "first_half_totals", "Pelicans vs. Thunder"),
                       "1H under 129.5 | Pelicans vs. Thunder")
        XCTAssertEqual(name("George Kittle: Receptions O/U 5.5", ou, 0, "receptions", "Commanders vs. 49ers - Player Props"),
                       "George Kittle over 5.5 receptions | Commanders vs. 49ers")
        XCTAssertEqual(name("Cade Cunningham: Points O/U 14.5", yn, 1, "points", "Pistons vs. Spurs"),
                       "Cade Cunningham under 14.5 points | Pistons vs. Spurs")
        // A second-half line says so, and brackets in a name don't confuse it.
        XCTAssertEqual(name("2H Spread: Eagles (-1.5)", ["Eagles", "Texans"], 1, "second_half_spreads", "Texans vs. Eagles"),
                       "2H Texans +1.5 | Texans vs. Eagles")
        XCTAssertEqual(name("Spread: Al Jazira (UAE) (-2.5)", ["Al Jazira (UAE)", "Al Dhafra SSC"], 0, "spreads", nil),
                       "Al Jazira (UAE) −2.5")
        XCTAssertEqual(name("Texans vs. Eagles: 2H Moneyline", ["Texans", "Eagles"], 0, "second_half_moneyline", "Texans vs. Eagles"),
                       "Texans win 2H | Texans vs. Eagles")
        XCTAssertEqual(name("Spread: Pistons (-18.5)", ["Pistons", "Hawks"], 1, "spreads", "Pistons vs. Hawks"),
                       "Hawks +18.5 | Pistons vs. Hawks")
        XCTAssertEqual(name("Game Handicap: TY (-1.5) vs Astra Invicta (+1.5)", ["Team Yandex", "Astra Invicta"], 0,
                            "map_handicap", "Dota 2: Team Yandex vs Astra Invicta (BO3) - Playoffs"),
                       "Team Yandex −1.5 maps | Dota 2: Team Yandex vs Astra Invicta (BO3)")
        XCTAssertEqual(name("Dota 2: Zero Tenacity vs PuckChamp - Game 2 Winner", ["Zero Tenacity", "PuckChamp"], 0,
                            "child_moneyline", "Dota 2: Zero Tenacity vs PuckChamp (BO3) - League"),
                       "Zero Tenacity win game 2 | Dota 2: Zero Tenacity vs PuckChamp (BO3)")
        XCTAssertEqual(name("A vs. B: Both Teams to Score", yn, 0, "both_teams_to_score", "A vs. B - More Markets"),
                       "Both Teams to Score | A vs. B")
        XCTAssertEqual(name("Putin out as President of Russia by December 31?", yn, 1, nil, "Putin out by…?"),
                       "No: Putin out as President of Russia by December 31")
    }

    // MARK: Held

    func testReadsRealHeldCombos() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/combo_positions", withExtension: "json"))
        let held = try JSONDecoder().decode(DataEnvelope<[ComboPosition]>.self, from: Data(contentsOf: url)).data ?? []
        XCTAssertEqual(held.count, 2)

        let open = held[0]
        XCTAssertEqual(open.legs.map(\.name), ["Texans beat Eagles", "Over 32.5"])
        XCTAssertEqual(open.legs[1].context, "Texans vs. Eagles")
        XCTAssertEqual(open.paid, 25)
        XCTAssertEqual(open.fullPayout, 53.142246)
        XCTAssertEqual(open.roughValue, 53.142246 * 0.725 * 0.61, accuracy: 1e-6)
        XCTAssertTrue(open.canSell)
        XCTAssertTrue(ComboQuote.isCombo(positionId: open.positionId, condition: open.conditionId))

        let lost = held[1]
        XCTAssertTrue(lost.hasLost)
        XCTAssertFalse(lost.canSell)
        XCTAssertEqual(lost.legs[0].outcome, .lost)
        XCTAssertEqual(lost.chance, 0)

        // Winnings go through the router Pulse already redeems V2 markets with.
        let route = try XCTUnwrap(RedemptionRoute(conditionId: open.conditionId, tokenId: open.positionId, outcomeIndex: 0))
        guard case .router(_, let outcome) = route else { return XCTFail("combos redeem on the router") }
        XCTAssertEqual(outcome, 0)
    }

    func testAnUnknownStatusDoesNotHideTheList() throws {
        let json = #"{"combo_condition_id":"0x03","combo_position_id":"1","status":"SOMETHING_NEW","current_size":"2.5","legs":[{"leg_position_id":"9","leg_status":"NEW"}]}"#
        let position = try JSONDecoder().decode(ComboPosition.self, from: Data(json.utf8))
        XCTAssertNil(position.status)
        XCTAssertEqual(position.shares, 2.5)
        XCTAssertFalse(position.canSell)
    }

    // MARK: Signing, against the code in Polymarket's docs run with viem

    func testSignsExactlyWhatTheDocsSign() async throws {
        let signer = try PrivateKeySigner(privateKeyHex: key)
        let owner = try await signer.address
        func order(_ account: TradingAccount, side: OrderSide) -> PolymarketOrder {
            PolymarketOrder(salt: 123_456_789, maker: account.maker, signer: account.orderSigner, tokenId: token,
                            makerAmount: "966191", takerAmount: "1932381", side: side,
                            signatureType: account.type, timestamp: "1773890758")
        }
        let deposit = TradingAccount(signer: owner, wallet: wallet, type: .depositWallet)
        let wrapped = try await deposit.sign(order(deposit, side: .buy), exchange: .protocolV2, with: signer)
        XCTAssertEqual(Keccak256.hash(try XCTUnwrap(Data(hexString: wrapped))).hexString(prefixed: true),
                       "0x004864cd5411a28e79bf0e80c134f6e16be87fe89fdd1997f51bba0259081741")
        let proxy = TradingAccount(signer: owner, wallet: wallet, type: .polyProxy)
        let plain = try await proxy.sign(order(proxy, side: .sell), exchange: .protocolV2, with: signer)
        XCTAssertEqual(plain, "0x8ac44d3e3636e6e429393ab941be8fcabe2581e83345bd021ec03e16b6a330c6244901821815625a6a896d56c2a1c56cc92dd8b6106d6588a9954f546fc34fa41c")
    }

    // MARK: The exchange with the gateway

    private func trader(_ type: SignatureType = .depositWallet) async throws -> (signer: PrivateKeySigner, account: TradingAccount) {
        let signer = try PrivateKeySigner(privateKeyHex: key)
        return (signer, TradingAccount(signer: try await signer.address, wallet: wallet, type: type))
    }

    private func accept(_ service: ComboService, _ quote: ComboQuote) async throws -> ComboStatus {
        let trader = try await trader()
        return try await service.accept(quote, signer: trader.signer, account: trader.account)
    }

    private func service(_ type: SignatureType = .depositWallet) async throws -> ComboService {
        let account = try await trader(type).account
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GatewayStub.self]
        let credentials = ClobCredentials(apiKey: "k", secret: "c2VjcmV0", passphrase: "p")
        let client = HTTPClient(baseURL: PolymarketHost.combos, session: URLSession(configuration: configuration),
                                authorizer: ClobAuthenticator(credentials: credentials, signerAddress: account.signer))
        return ComboService(client: client, account: { account })
    }

    private func reply(legs: String = #""11","22""#, position: String? = nil, required: String = "10000000",
                       maker: String = "9700000", taker: String = "29400000", direction: String = "BUY",
                       received: String = "29400000", expires: Int? = nil) -> String {
        let expires = expires ?? Int(Date().timeIntervalSince1970 * 1000) + 5_000
        return """
        {"rfq_id":"r1","status":"AWAITING_REQUESTER_ACCEPTANCE","expires_at":\(expires),
         "request":{"leg_position_ids":[\(legs)],"condition_id":"\(condition)","yes_position_id":"\(position ?? token)",
         "no_position_id":"0","direction":"\(direction)"},
         "quote":{"quote_id":"q1","blended_price_e6":"329932","maker_amount_e6":"\(maker)","taker_amount_e6":"\(taker)",
         "total_required_e6":"\(required)","net_receive_e6":"\(received)"}}
        """
    }

    func testBuysACombo() async throws {
        GatewayStub.script([(200, reply()), (200, #"{"rfq_id":"r1","status":"EXECUTING"}"#),
                            (200, #"{"rfq_id":"r1","status":"MINED"}"#),
                            (200, #"{"rfq_id":"r1","status":"FILLED","tx_hash":"0xabc"}"#)])
        let service = try await service()
        let quote = try await service.priceToBuy(legs: ["11", "22"], dollars: 10)
        XCTAssertEqual(quote.dollars, 10)
        XCTAssertEqual(quote.shares, 29.4)
        XCTAssertEqual(quote.fees, 0.3, accuracy: 1e-9)
        let accepted = try await accept(service, quote)
        XCTAssertEqual(accepted.state, .working, "executing isn't a fill")
        let final = try await service.settle(quote, from: accepted, every: 0.01)
        XCTAssertEqual(final, ComboStatus(state: .done, transaction: "0xabc", problem: nil))

        let sent = GatewayStub.requests
        XCTAssertEqual(sent.map(\.path), ["/v1/requester/rfq/requests", "/v1/requester/rfq/requests/r1/accept",
                                          "/v1/requester/rfq/requests/r1", "/v1/requester/rfq/requests/r1"])
        XCTAssertTrue(sent.allSatisfy { $0.signature != nil }, "every call is authenticated")
        XCTAssertEqual(sent[0].body?["requested_size"] as? [String: String], ["unit": "notional", "value_e6": "10000000"])
        XCTAssertEqual(sent[0].body?["signature_type"] as? Int, 3)
        XCTAssertEqual(sent[0].body?["signer_address"] as? String, wallet)
        let order = try XCTUnwrap(sent[1].body?["signed_order"] as? [String: Any])
        XCTAssertEqual(order["tokenId"] as? String, token)
        XCTAssertEqual(order["makerAmount"] as? String, "9700000")
        XCTAssertEqual(order["side"] as? Int, 0)
        XCTAssertEqual(order["builder"] as? String, PolymarketOrder.zeroBytes32, "this gateway refuses builder codes")
        XCTAssertEqual((order["timestamp"] as? String)?.count, 10, "seconds, not milliseconds")
    }

    func testRefusesAQuoteThatIsNotWhatWasAsked() async throws {
        let bad = [
            reply(legs: #""11","33""#),                              // other picks
            reply(required: "10000001"),                             // more than offered
            reply(maker: "11000000"),                                // signs away more than it says
            reply(taker: "29400000", received: "31000000"),          // promises more than it signs
            reply(direction: "SELL"),
            reply(position: "11")                                    // not a combo at all
        ]
        for body in bad {
            GatewayStub.script([(200, body)])
            do {
                _ = try await service().priceToBuy(legs: ["11", "22"], dollars: 10)
                XCTFail("accepted \(body)")
            } catch { XCTAssertEqual(error as? ComboProblem, .unexpectedQuote) }
        }
    }

    func testAnExpiredPriceIsNeverSigned() async throws {
        let now = Date()
        let quote = ComboQuote(requestId: "r", quoteId: "q", side: .buy, wallet: wallet, positionId: token, legs: ["1", "2"],
                               makerAmount: 1, takerAmount: 2, required: 1, received: 2,
                               receivedAt: now.addingTimeInterval(-10), deadline: now.addingTimeInterval(-5))
        GatewayStub.script([])
        do { _ = try await accept(try await service(), quote); XCTFail() } catch { XCTAssertEqual(error as? ComboProblem, .priceExpired) }
        XCTAssertTrue(GatewayStub.requests.isEmpty)
    }

    func testAPhoneWithTheWrongClockStillGetsItsFiveSeconds() {
        let now = Date()
        func quote(_ deadline: Date?) -> ComboQuote {
            ComboQuote(requestId: "", quoteId: "", side: .buy, wallet: "", positionId: "", legs: [], makerAmount: 1,
                       takerAmount: 1, required: 1, received: 1, receivedAt: now, deadline: deadline)
        }
        XCTAssertEqual(quote(now.addingTimeInterval(4)).expires, now.addingTimeInterval(4))
        XCTAssertEqual(quote(now.addingTimeInterval(-90)).expires, now.addingTimeInterval(5))
        XCTAssertEqual(quote(now.addingTimeInterval(600)).expires, now.addingTimeInterval(5))
        XCTAssertEqual(quote(nil).expires, now.addingTimeInterval(5))
    }

    func testProblemsSayWhatHappened() async throws {
        let cases: [(Int, String, ComboProblem)] = [
            (200, #"{"rfq_id":"r","status":"FAILED","error":{"code":"NO_QUOTES","message":"no quotes"}}"#, .noPrice),
            (400, #"{"error":"x","code":"CONTRADICTORY_LEGS","conflict":{"legs":["11"],"conflicts_with":["22"]}}"#, .cannotCombine(["11", "22"])),
            (400, #"{"error":"x","code":"UNSUPPORTED_REQUESTER_SIGNATURE_TYPE"}"#, .unsupportedWallet),
            (429, #"{"error":"x","code":"RATE_LIMITED"}"#, .tooManyRequests),
            (503, #"{"error":"x","code":"PRE_EXECUTION_BALANCE_RESERVATION_FAILED"}"#, .notEnoughMoney)
        ]
        for (status, body, expected) in cases {
            GatewayStub.script([(status, body)])
            do {
                _ = try await service().priceToBuy(legs: ["11", "22"], dollars: 10)
                XCTFail("no error for \(body)")
            } catch { XCTAssertEqual(error as? ComboProblem, expected) }
            XCTAssertEqual(GatewayStub.requests.count, 1, "a price request is never repeated on its own")
        }
    }

    func testAPlainWalletIsTurnedAwayBeforeAsking() async throws {
        GatewayStub.script([])
        do { _ = try await service(.eoa).priceToBuy(legs: ["11", "22"], dollars: 10); XCTFail() }
        catch { XCTAssertEqual(error as? ComboProblem, .unsupportedWallet) }
        XCTAssertTrue(GatewayStub.requests.isEmpty)
    }

    func testAMakerWhoPullsOutIsAFailureNotAFill() async throws {
        GatewayStub.script([(200, reply()), (200, #"{"rfq_id":"r1","status":"AWAITING_MAKER_CONFIRMATION"}"#),
                            (200, #"{"rfq_id":"r1","status":"FAILED","error":{"code":"MAKER_DECLINED"}}"#)])
        let service = try await service()
        let quote = try await service.priceToBuy(legs: ["11", "22"], dollars: 10)
        let accepted = try await accept(service, quote)
        do { _ = try await service.settle(quote, from: accepted, every: 0.01); XCTFail() }
        catch { XCTAssertEqual(error as? ComboProblem, .declined) }
    }

    func testAServerFaultOnAcceptIsFollowedNotCalledAFailure() async throws {
        GatewayStub.script([(200, reply())] + Array(repeating: (503, #"{"error":"x","code":"TRADE_SUBMISSION_FAILED"}"#), count: 3)
                           + [(200, #"{"rfq_id":"r1","status":"CONFIRMED"}"#)])
        let service = try await service()
        let quote = try await service.priceToBuy(legs: ["11", "22"], dollars: 10)
        let accepted = try await accept(service, quote)
        XCTAssertEqual(accepted.state, .working)
        let final = try await service.settle(quote, from: accepted, every: 0.01)
        XCTAssertEqual(final.state, .done)
    }

    func testTroubleCheckingIsNeverCalledAFailedTrade() async throws {
        GatewayStub.script([(200, reply()), (200, #"{"rfq_id":"r1","status":"EXECUTING"}"#),
                            (403, #"{"error":"x","code":"SOMETHING_NEW"}"#), (400, "not json"),
                            (200, #"{"rfq_id":"r1","status":"CONFIRMED","tx_hash":"0xabc"}"#)])
        let service = try await service()
        let quote = try await service.priceToBuy(legs: ["11", "22"], dollars: 10)
        let final = try await service.settle(quote, from: try await accept(service, quote), every: 0.01)
        XCTAssertEqual(final.state, .done)
    }

    func testSellsOnlyWhatIsHeld() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/combo_positions", withExtension: "json"))
        let held = try XCTUnwrap(JSONDecoder().decode(DataEnvelope<[ComboPosition]>.self, from: Data(contentsOf: url)).data?.first)
        let legs = held.legs.map { "\"\($0.positionId)\"" }.joined(separator: ",")
        GatewayStub.script([(200, reply(legs: legs, required: "53142246", maker: "53142246", taker: "24000000",
                                        direction: "SELL", received: "23500000"))])
        let quote = try await service().priceToSell(held, shares: 999)
        XCTAssertEqual(GatewayStub.requests[0].body?["requested_size"] as? [String: String], ["unit": "shares", "value_e6": "53142246"])
        XCTAssertEqual(quote.dollars, 23.5)
        XCTAssertEqual(quote.fees, 0.5, accuracy: 1e-9)
    }
}

/// Answers in order, and remembers what it was asked.
private final class GatewayStub: URLProtocol, @unchecked Sendable {
    struct Seen { let path: String; let body: [String: Any]?; let signature: String? }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var replies: [(Int, String)] = []
    nonisolated(unsafe) private static var seen: [Seen] = []

    static func script(_ next: [(Int, String)]) { lock.withLock { replies = next; seen = [] } }
    static var requests: [Seen] { lock.withLock { seen } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65_536), all = Data()
            while case let n = stream.read(&buffer, maxLength: buffer.count), n > 0 { all += buffer[0..<n] }
            stream.close()
            data = all
        }
        let body = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let (status, text) = Self.lock.withLock { () -> (Int, String) in
            Self.seen.append(Seen(path: request.url!.path, body: body, signature: request.value(forHTTPHeaderField: "POLY_SIGNATURE")))
            return Self.replies.isEmpty ? (500, "{}") : Self.replies.removeFirst()
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
