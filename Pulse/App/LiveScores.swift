import Foundation
import Observation
import PulseCore

/// The last score each open game reported, so the lists behind a market
/// page never show an older one than the page just did.
@MainActor @Observable
final class LiveScores {
    private var seen: [String: SeenScore] = [:]

    func note(_ score: SeenScore, for event: Event) {
        seen[event.id] = score
    }

    /// The event as it last stood, whoever heard it later.
    func latest(_ event: Event) -> Event {
        event.withSeenScore(seen[event.id])
    }
}
