import Foundation
import PulseCore

/// Opens a named screen at launch, for the screenshot workflow.
///
/// `xcrun simctl launch … -PulseScreen market` puts `PulseScreen` in the
/// launch arguments' defaults domain, which is read here and never stored.
/// Debug builds only: in Release `current` is always nil, so none of the
/// hooks that read it can fire on a real user's phone.
///
/// Screens: `splash` (the opening, held on its settled frame), `opening`
/// (the opening, played over Home),
/// `onboarding-1` … `onboarding-5`, `home`, `search`, `portfolio`,
/// `search-switch` (Search, changing category every 2 seconds),
/// `tabmotion` (stepping through the tabs, for their icon effects),
/// `watchlist` (Profile's watchlist page, seeded with busy markets),
/// `activity`, `live`, `drawer` (Home with the account drawer open),
/// `profile` (Settings), `signin`, `keysafety`, `legal`, `market`, `game`
/// (the busiest game), `game-lines` (the same, scrolled to its markets),
/// `trade`, `result-bought`, `result-sold`, `result-placed`, `result-failed`
/// (the trade sheet showing that result, from a made-up order),
/// `deposit`, `withdraw`, `delete`, `portfolio-money` (into Perps), `rules`,
/// `filters`, `search-results`, `search-empty`, `most-traded`, `league`,
/// `profile-lower`,
/// `withdrawn` (a withdrawal receipt, from a made-up withdrawal),
/// `logos` (team logos that need redrawing in dark mode, and ones that don't),
/// `scene-soccer`, `scene-basketball`, `scene-tennis`, `scene-football`,
/// `scene-hockey` (a big game of that sport, with a scripted replay driving
/// its live scene), and `match`, `match-goal` (soccer's).
enum ScreenshotRoute {
    /// An amount typed into the trade sheet once it opens, for captures
    /// of the quote (`-PulseAmount 10`).
    static var amount: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "PulseAmount")
        #else
        nil
        #endif
    }

    static var current: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "PulseScreen")
        #else
        nil
        #endif
    }

    static func `is`(_ name: String) -> Bool { current == name }

    /// The onboarding step to open on, 0-based, for `onboarding-N`.
    static var onboardingStep: Int? {
        guard let current, current.hasPrefix("onboarding-"),
              let number = Int(current.dropFirst("onboarding-".count)) else { return nil }
        return number - 1
    }

    /// How far down Home to scroll: "lower" (movers) or "bottom" (ending
    /// soon), for `home-lower` and `home-bottom`.
    static var homeScroll: String? {
        guard let current, current.hasPrefix("home-"), homeTopic == nil else { return nil }
        return String(current.dropFirst("home-".count))
    }

    /// The tab of Home to open on, for `home-new`, `home-live`,
    /// `home-sports`, `home-crypto` and `home-politics`.
    static var homeTopic: String? {
        if sportsPick != nil, !(current ?? "").hasPrefix("search-") { return "sports" }
        guard let current, current.hasPrefix("home-") else { return nil }
        let id = String(current.dropFirst("home-".count))
        #if PERPS
        if id == "perps" { return id }
        #endif
        return ["new", "live", "sports", "crypto", "politics"].contains(id) ? id : nil
    }

    /// The sport or league to pick, by its code: `sports-soccer`,
    /// `sports-epl`; `sports-list` opens soccer's full list of leagues.
    /// `search-sports-nba` picks one in Search.
    static var sportsPick: String? {
        guard let current, let range = current.range(of: "sports-") else { return nil }
        return String(current[range.upperBound...])
    }

    /// `combo` (picking), `combo-world`, `combo-game`, `combo-props`,
    /// `combo-conflict`, `combo-review`, `combo-moved`, `combo-failed`,
    /// `combo-done`: the combo flow with three picks made. Run these with
    /// `-PulseData demo`. `combo-held` is a held one, in Portfolio, and
    /// `combo-market` a game's page with combo mode on.
    static var opensCombo: Bool {
        guard let current else { return false }
        return current == "combo" || (current.hasPrefix("combo-") && !["combo-held", "combo-market"].contains(current))
    }

    /// `perp-market`, `perp-company`, `perp-ticket`, `perp-keypad`,
    /// `perp-fee` (the ticket scrolled down), `perp-short`, `perp-risky` (20× and no stop), `perp-held`,
    /// `perp-position`, `perp-danger`, `perp-stop`, `perp-add`, `perp-close`
    /// and `perp-basics`: perps on the demo account, with `-PulseData demo`.
    /// `home-perps` is the list.

    /// The page of the daily paper to open on, for `paper-1` … `paper-6`.
    static var paperPage: Int? {
        guard let current, current.hasPrefix("paper-") else { return nil }
        return Int(current.dropFirst("paper-".count))
    }

    /// The trade result to show, for `result-…`.
    static var result: String? {
        guard let current, current.hasPrefix("result-") else { return nil }
        return String(current.dropFirst("result-".count))
    }

    /// The sport whose scene a scripted replay drives, for `scene-…`.
    static var sceneReplay: SceneKind? {
        guard let current else { return nil }
        if current == "match" || current == "match-goal" { return .soccer }
        for prefix in ["scene-", "plays-"] where current.hasPrefix(prefix) {
            return SceneKind(rawValue: String(current.dropFirst(prefix.count)))
        }
        return nil
    }

    /// `plays-hockey`, `plays-basketball`, `plays-football`: a real game
    /// from last night, read through the live relay, its plays fed in one
    /// by one so the scene draws them arriving. The scene's teams are
    /// whichever big game opened; the plays are this one's.
    static var realPlays: (league: PlaysLeague, home: Team, away: Team, start: Date?)? {
        let start = { (text: String) in ISO8601DateFormatter().date(from: text) }
        switch current {
        case "plays-hockey":
            return (.nhl, Team(name: "New York Rangers", abbreviation: "NYR"),
                    Team(name: "New Jersey Devils", abbreviation: "NJD"), start("2026-12-23T00:00:00Z"))
        case "plays-basketball":
            return (.nba, Team(name: "Oklahoma City Thunder", abbreviation: "OKC"),
                    Team(name: "Detroit Pistons", abbreviation: "DET"), start("2026-12-23T01:00:00Z"))
        case "plays-football":
            return (.nfl, Team(name: "Kansas City Chiefs", abbreviation: "KC"),
                    Team(name: "New England Patriots", abbreviation: "NE"), start("2026-12-22T01:15:00Z"))
        default:
            return nil
        }
    }

    /// The tab a screen lives on.
    static var tab: AppTab? {
        switch current {
        case "home", "market", "game", "game-lines", "trade", "match", "match-goal",
             "scene-soccer", "scene-basketball", "scene-tennis", "scene-football", "scene-hockey",
             "plays-hockey", "plays-basketball", "plays-football",
             "home-lower", "home-bottom", "home-folded", "home-new", "home-live", "home-sports", "home-crypto",
             "home-politics", "market-lower", "market-trades", "market-holders", "market-dates", "market-bottom": .home
        case let screen? where screen.hasPrefix("result-") || screen.hasPrefix("paper-"): .home
        case "search", "search-switch", "search-results", "search-empty", "filters": .explore
        case "tabmotion": .home
        case "combo-held": .portfolio
        case let screen? where screen.hasPrefix("combo"): .home
        #if PERPS
        case let screen? where screen.hasPrefix("perp-") || screen == "home-perps": .home
        #endif
        case let screen? where screen.hasPrefix("portfolio"): .portfolio
        case let screen? where screen.hasPrefix("activity"): .activity
        case let screen? where screen.hasPrefix("search-sports-"): .explore
        case let screen? where screen.hasPrefix("sports-"): .home
        case let screen? where screen.hasPrefix("live"): .live
        case "profile", "signin", "keysafety", "legal", "watchlist", "drawer", "link", "avatars", "withdrawn",
             "call-made", "goals", "logos": .home
        case let screen? where screen.hasPrefix("unlock") || screen.hasPrefix("recap"): .home
        default: nil
        }
    }
}
