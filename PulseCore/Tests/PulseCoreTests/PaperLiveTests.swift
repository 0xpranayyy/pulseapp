import XCTest
@testable import PulseCore

/// Prints a real edition and real headlines, to be read by a person.
/// `PULSE_LIVE_TESTS=1 swift test --filter PaperLiveTests`
final class PaperLiveTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PULSE_LIVE_TESTS"] == "1", "set PULSE_LIVE_TESTS=1")
    }

    func testHeadlinesFromRealQuestions() throws {
        guard let path = ProcessInfo.processInfo.environment["PULSE_QUESTIONS"] else { throw XCTSkip("no questions file") }
        let all = try JSONDecoder().decode([String].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        let real = all.filter { !PaperHeadline.isPlaceholder($0) }
        var shapes = Set<String>()
        var missed = 0
        for q in real {
            guard let line = PaperHeadline.statement(q) else { missed += 1; Swift.print("KEPT  \(q)"); continue }
            let shape = line.components(separatedBy: " to ").dropFirst().joined(separator: " to ")
                .replacingOccurrences(of: "[0-9,.$]+", with: "#", options: .regularExpression)
            if shapes.insert(shape).inserted { Swift.print("LINE  \(line)") }
        }
        Swift.print("TOTAL \(all.count), placeholders \(all.count - real.count), kept as questions \(missed)")
    }

    func testTodaysEdition() async throws {
        let started = Date()
        let paper = try await PaperPress(gamma: GammaService(), data: DataService()).print()
        Swift.print("PRINTED in \(Date().timeIntervalSince(started))s, pages \(paper.pages.map(\.rawValue)), \(try JSONEncoder().encode(paper).count) bytes")
        if let lead = paper.lead { Swift.print("LEAD  \(lead.headline)\n      \(lead.summary) [\(lead.chart.count) points]") }
        for m in paper.briefs { Swift.print("BRIEF \(m.headline) \(m.was) -> \(m.now)") }
        Swift.print("MONEY \(paper.traded) in \(paper.topics)")
        for m in paper.rising + paper.falling { Swift.print("MOVE  \(m.points) \(m.headline)") }
        for b in paper.busiest { Swift.print("BUSY  \(b.title) \(b.traded)") }
        for f in paper.fresh { Swift.print("NEW   \(f.question) \(f.chance)") }
        for g in paper.games { Swift.print("GAME  \(g.home) \(g.homeChance) \(g.away) \(g.awayChance) draw \(g.drawChance ?? -1) \(g.startsAt)") }
        Swift.print("RIGHT \(paper.favouritesRight) of \(paper.results.count)")
        for r in paper.upsets { Swift.print("UPSET \(r.winner) beat \(r.loser), given \(r.underdogChance)") }
        for r in paper.misses { Swift.print("WRONG \(r.belief) \(r.favouriteChance): \(r.correction)") }
        for day in paper.forecastDays { Swift.print("BY \(day)"); for f in paper.forecasts(by: day) { Swift.print("   \(Int(f.chance * 100))% \(f.headline)") } }
        XCTAssertTrue(paper.isWorthReading)
    }
}
