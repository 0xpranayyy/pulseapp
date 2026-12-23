import Foundation
import Testing
@testable import PulseCore

@Suite("Live plays from the relay")
struct LivePlaysTests {
    /// The relay's response shape, as `server/pulse-relay/src/plays.ts` writes it.
    let json = """
    {"league":"nhl","source":"NHL","gameId":"2026020592","state":"live","period":2,
     "plays":[
       {"id":"69","side":"home","kind":"shot","x":0.905,"y":0.876,"period":1,"clock":"18:21","text":"Shot · Kreider"},
       {"id":"120","side":"away","kind":"goal","x":0.21,"y":-0.4,"period":2,"clock":"12:03","text":"Goal · Hughes","points":1,"made":true}
     ]}
    """

    @Test func decodesPlaysClampedToTheSurface() throws {
        let out = try JSONDecoder().decode(LivePlays.self, from: Data(json.utf8))
        #expect(out.league == .nhl)
        #expect(out.state == .live)
        #expect(out.plays.count == 2)
        #expect(out.plays[0].side == .home)
        #expect(out.plays[1].side == .away)
        #expect(out.plays[1].scored)
        #expect(!out.plays[0].scored)
        // A spot off the surface is held to its edge.
        #expect(out.plays[1].y == 0)
    }

    @Test func placesEachScoreInTheGame() throws {
        // Q3 with 6:00 left of 12: half of the third quarter, 62.5% of the game.
        #expect(PlayScore(side: .home, points: 2, period: 3, clock: "6:00").progress(periods: 4, minutes: 12) == 0.625)
        #expect(PlayScore(side: .away, points: 3, period: 1, clock: "12:00").progress(periods: 4, minutes: 12) == 0)
        // Overtime sits at the end.
        #expect(PlayScore(side: .home, points: 1, period: 4, clock: "0:00").progress(periods: 3, minutes: 20) == 1)
        let decoded = try JSONDecoder().decode(LivePlays.self, from: Data(json.utf8))
        #expect(decoded.scoring.isEmpty)
    }

    @Test func readsTheFieldForAmericanFootball() throws {
        let data = Data("""
        {"league":"nfl","source":"ESPN","gameId":"1","state":"live","plays":[],
         "field":{"side":"away","ball":0.6,"firstDown":0.52,"driveStart":0.75,"down":3,"distance":4,"text":"3rd & 4 at KC 38"}}
        """.utf8)
        let out = try JSONDecoder().decode(LivePlays.self, from: data)
        #expect(out.field?.side == .away)
        #expect(out.field?.downAndDistance == "3rd & 4")
        let goal = FieldSpot(side: .home, ball: 0.9, down: 1, distance: 8, text: "1st & Goal at NE 8")
        #expect(goal.downAndDistance == "1st & Goal")
    }

    @Test func asksForTheGameByTeamsAndDay() throws {
        let client = PlaysClient(base: URL(string: "https://relay.example")!)
        let request = client.request(league: .nba, home: Team(name: "San Antonio Spurs", abbreviation: "SAS"),
                                     away: Team(name: "Brooklyn Nets", abbreviation: "BKN"),
                                     start: ISO8601DateFormatter().date(from: "2026-12-23T00:30:00Z"))
        let url = try #require(request?.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(url.path == "/sports/plays")
        #expect(items.first { $0.name == "league" }?.value == "nba")
        #expect(items.first { $0.name == "home" }?.value == "SAS|San Antonio Spurs")
        #expect(items.first { $0.name == "away" }?.value == "BKN|Brooklyn Nets")
        #expect(items.first { $0.name == "start" }?.value?.hasPrefix("2026-12-23") == true)
    }
}
