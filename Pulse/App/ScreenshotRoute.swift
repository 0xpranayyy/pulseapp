import Foundation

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
/// `withdrawn` (a withdrawal receipt, from a made-up withdrawal),
/// `match` and `match-goal` (the busiest football match, with a scripted
/// replay driving its pitch).
enum ScreenshotRoute {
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
        guard let current, current.hasPrefix("home-") else { return nil }
        return String(current.dropFirst("home-".count))
    }

    /// The trade result to show, for `result-…`.
    static var result: String? {
        guard let current, current.hasPrefix("result-") else { return nil }
        return String(current.dropFirst("result-".count))
    }

    /// Whether the market page draws its football pitch from the replay.
    static var forcesMatchScene: Bool { current == "match" || current == "match-goal" }

    /// The tab a screen lives on.
    static var tab: AppTab? {
        switch current {
        case "home", "market", "game", "game-lines", "trade", "match", "match-goal",
             "home-lower", "home-bottom", "market-lower", "market-bottom": .home
        case let screen? where screen.hasPrefix("result-"): .home
        case "search", "search-switch": .explore
        case "tabmotion": .home
        case let screen? where screen.hasPrefix("portfolio"): .portfolio
        case let screen? where screen.hasPrefix("activity"): .activity
        case "live": .live
        case "profile", "signin", "keysafety", "legal", "watchlist", "drawer", "link", "avatars", "withdrawn": .home
        default: nil
        }
    }
}
