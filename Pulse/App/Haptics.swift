import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if canImport(CoreHaptics)
import CoreHaptics
#endif

// MARK: - Vocabulary

/// Pulse's haptic language: a small set of feelings, each with one meaning,
/// used the same way on every screen.
///
/// Apple's guidance is that haptics should be consistent (the same event
/// always feels the same), complementary (they land with something you
/// can see or hear), and sparing (overuse teaches people to ignore them,
/// or to switch them off). So:
///
/// | Feeling | Means | Example |
/// |---|---|---|
/// | `selection` | moved between choices | a filter chip, a tab, a range |
/// | `toggle(on:)` | switched something on or off | an interest, the watchlist star |
/// | `detent(_:)` | dragged a value past a mark | the price dial, the chart |
/// | `step` / `back` | moved through a flow | onboarding pages |
/// | `impact` | committed to an action | Review, Sign & submit |
/// | `success` / `warning` / `error` | how it turned out | order placed, rejected |
/// | `heartbeat` | the brand, once | the wordmark's first beat |
/// | `celebrate` | a first win, once | the first call in onboarding |
/// | `reject` | "no", in time with a shake | a wrong sign-in code |
/// | `arrive` | the end of a journey | finishing onboarding |
/// | `open` | the app opening, once per launch | the opening animation |
///
/// Never on scroll, on loading, or on a price ticking past: passive
/// changes are seen, not felt.
///
/// Every call takes `enabled`, the Profile setting, so switching haptics
/// off silences all of them — including the signature patterns, which
/// Core Haptics would otherwise play regardless.
@MainActor
enum Haptics {

    // MARK: Outcomes

    static func success(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.notify(.success)
    }

    static func warning(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.notify(.warning)
    }

    static func error(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.notify(.error)
    }

    // MARK: Choice

    static func selection(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.select()
    }

    /// Crisp when something switches on, softer when it switches off, so
    /// the two read differently without looking.
    static func toggle(_ isOn: Bool, enabled: Bool) {
        guard enabled else { return }
        isOn
            ? HapticDriver.shared.impact(.rigid, intensity: 0.75)
            : HapticDriver.shared.impact(.soft, intensity: 0.5)
    }

    // MARK: Direct manipulation

    enum Detent {
        /// Every small mark: one cent, one sample.
        case minor
        /// A round number: every ten cents, the midpoint.
        case major
        /// The end of the travel.
        case stop
    }

    /// A value dragged past a mark. Minor detents are rate-limited, so a
    /// fast drag feels like texture rather than a buzz.
    static func detent(_ kind: Detent, enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.detent(kind)
    }

    // MARK: Flow

    /// Forward through a flow. Firmer as the end nears, so progress is
    /// felt as well as seen.
    static func step(progress: Double = 0.5, enabled: Bool) {
        guard enabled else { return }
        let clamped = min(1, max(0, progress))
        HapticDriver.shared.impact(.soft, intensity: 0.55 + 0.4 * clamped)
    }

    /// Back through a flow: lighter than forward.
    static func back(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.impact(.soft, intensity: 0.35)
    }

    /// A firm tap for committing to an action: Review, Sign & submit.
    static func impact(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.impact(.medium, intensity: 1)
    }

    // MARK: Signatures

    /// Lub-dub: the wordmark's pulse, felt once when the app first opens.
    static func heartbeat(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.play(.heartbeat)
    }

    /// Three rising taps and a swell that fades: a small win.
    static func celebrate(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.play(.celebrate)
    }

    /// Five taps, fading, on the beats of the on-screen shake.
    static func reject(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.play(.reject)
    }

    /// The opening: a crisp tick as the mark's split lands on its price,
    /// then a soft breath as the halves part and the app comes through.
    static func open(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.play(.open)
    }

    /// The opening's price discovery: a ratchet of fine ticks as the price
    /// searches, a firm tap as it locks, a breath as the app opens.
    static func discover(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.play(.discover)
    }

    /// A rising swell that lands on one crisp tap: you're in.
    static func arrive(enabled: Bool) {
        guard enabled else { return }
        HapticDriver.shared.play(.arrive)
    }
}

// MARK: - SwiftUI

extension View {
    /// Plays a haptic when `value` changes, if haptics are on in Profile.
    ///
    /// Use in place of `sensoryFeedback`, which cannot see the setting.
    func haptic<V: Equatable>(
        _ feeling: @escaping @MainActor (_ enabled: Bool) -> Void,
        on value: V
    ) -> some View {
        modifier(HapticOnChange(value: value, feeling: feeling))
    }
}

private struct HapticOnChange<V: Equatable>: ViewModifier {
    let value: V
    let feeling: @MainActor (Bool) -> Void
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?

    func body(content: Content) -> some View {
        content.onChange(of: value) { _, _ in
            feeling(environment?.settings.hapticsEnabled ?? true)
        }
    }
}

// MARK: - Driver

/// Holds prepared generators, so the first tap after a pause isn't late,
/// and one Core Haptics engine for the signature patterns.
@MainActor
private final class HapticDriver {
    static let shared = HapticDriver()

    enum ImpactWeight { case soft, light, medium, rigid }
    enum Note { case success, warning, error }

    enum Signature {
        case heartbeat, celebrate, reject, arrive, open, discover
    }

    #if canImport(UIKit)
    private let selectionGenerator = UISelectionFeedbackGenerator()
    private let notificationGenerator = UINotificationFeedbackGenerator()
    private let softGenerator = UIImpactFeedbackGenerator(style: .soft)
    private let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private let mediumGenerator = UIImpactFeedbackGenerator(style: .medium)
    private let rigidGenerator = UIImpactFeedbackGenerator(style: .rigid)
    #endif

    /// When the last minor detent played, to keep fast drags from buzzing.
    private var lastMinorDetent: TimeInterval = 0

    private init() {}

    // MARK: Simple feedback

    func select() {
        #if canImport(UIKit)
        selectionGenerator.selectionChanged()
        selectionGenerator.prepare()
        #endif
    }

    func notify(_ note: Note) {
        #if canImport(UIKit)
        switch note {
        case .success: notificationGenerator.notificationOccurred(.success)
        case .warning: notificationGenerator.notificationOccurred(.warning)
        case .error: notificationGenerator.notificationOccurred(.error)
        }
        notificationGenerator.prepare()
        #endif
    }

    func impact(_ weight: ImpactWeight, intensity: CGFloat) {
        #if canImport(UIKit)
        let generator: UIImpactFeedbackGenerator = switch weight {
        case .soft: softGenerator
        case .light: lightGenerator
        case .medium: mediumGenerator
        case .rigid: rigidGenerator
        }
        generator.impactOccurred(intensity: min(1, max(0, intensity)))
        generator.prepare()
        #endif
    }

    func detent(_ kind: Haptics.Detent) {
        switch kind {
        case .minor:
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastMinorDetent > 0.035 else { return }
            lastMinorDetent = now
            impact(.light, intensity: 0.45)
        case .major:
            impact(.rigid, intensity: 0.85)
        case .stop:
            impact(.medium, intensity: 1)
        }
    }

    // MARK: Signatures

    func play(_ signature: Signature) {
        #if canImport(CoreHaptics)
        if playPattern(signature) { return }
        #endif
        fallback(signature)
    }

    /// Without Core Haptics (older hardware, or the engine refused), the
    /// nearest system feedback, so the moment is still marked.
    private func fallback(_ signature: Signature) {
        switch signature {
        case .heartbeat:
            impact(.medium, intensity: 0.9)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                self.impact(.soft, intensity: 0.6)
            }
        case .celebrate, .arrive:
            notify(.success)
        case .open:
            impact(.rigid, intensity: 0.7)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(380))
                self.impact(.soft, intensity: 0.4)
            }
        case .reject:
            notify(.error)
        case .discover:
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(SplashView.Discovery.lock))
                self.impact(.rigid, intensity: 0.75)
            }
        }
    }

    #if canImport(CoreHaptics)
    private var engine: CHHapticEngine?
    private lazy var supportsCoreHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    private func makeEngine() -> CHHapticEngine? {
        if let engine { return engine }
        guard supportsCoreHaptics else { return nil }
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            // Stops itself when idle, so it costs nothing between moments.
            engine.isAutoShutdownEnabled = true
            // The system can reset the engine (a call, the app sent to the
            // background); build a new one on the next pattern.
            // Core Haptics calls this on its own thread. Without `@Sendable`
            // the closure belongs to the main actor, and Swift stops the app
            // when it runs anywhere else.
            engine.resetHandler = { @Sendable in
                Task { @MainActor in HapticDriver.shared.engine = nil }
            }
            self.engine = engine
            return engine
        } catch {
            supportsCoreHaptics = false
            return nil
        }
    }

    private func playPattern(_ signature: Signature) -> Bool {
        guard let engine = makeEngine() else { return false }
        do {
            let pattern = try Self.pattern(for: signature)
            try engine.start()
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            engine.stop(completionHandler: nil)
            self.engine = nil
            return false
        }
    }

    private static func tap(
        at time: TimeInterval, intensity: Float, sharpness: Float
    ) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ],
            relativeTime: time
        )
    }

    private static func swell(
        at time: TimeInterval, duration: TimeInterval, intensity: Float, sharpness: Float
    ) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ],
            relativeTime: time,
            duration: duration
        )
    }

    private static func curve(
        _ id: CHHapticDynamicParameter.ID, at time: TimeInterval,
        _ points: [(TimeInterval, Float)]
    ) -> CHHapticParameterCurve {
        CHHapticParameterCurve(
            parameterID: id,
            controlPoints: points.map { .init(relativeTime: $0.0, value: $0.1) },
            relativeTime: time
        )
    }

    private static func pattern(for signature: Signature) throws -> CHHapticPattern {
        switch signature {
        case .heartbeat:
            // A full, low "lub", a lighter "dub", and a faint warmth under
            // both: felt as one beat, not two taps.
            return try CHHapticPattern(events: [
                tap(at: 0, intensity: 0.9, sharpness: 0.22),
                tap(at: 0.15, intensity: 0.55, sharpness: 0.18),
                swell(at: 0, duration: 0.3, intensity: 0.18, sharpness: 0.05)
            ], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 1), (0.3, 0)])
            ])

        case .celebrate:
            // Three taps climbing in strength and brightness, then a swell
            // that fades: up, up, yes.
            return try CHHapticPattern(events: [
                tap(at: 0, intensity: 0.5, sharpness: 0.35),
                tap(at: 0.075, intensity: 0.7, sharpness: 0.55),
                tap(at: 0.15, intensity: 1, sharpness: 0.85),
                swell(at: 0.15, duration: 0.42, intensity: 0.55, sharpness: 0.3)
            ], parameterCurves: [
                curve(.hapticIntensityControl, at: 0.15, [(0, 1), (0.12, 0.6), (0.42, 0)])
            ])

        case .reject:
            // On the shake's keyframes (0, 70, 140, 210, 270 ms), fading as
            // it settles.
            return try CHHapticPattern(events: [
                tap(at: 0, intensity: 0.9, sharpness: 0.8),
                tap(at: 0.07, intensity: 0.75, sharpness: 0.75),
                tap(at: 0.14, intensity: 0.55, sharpness: 0.7),
                tap(at: 0.21, intensity: 0.38, sharpness: 0.65),
                tap(at: 0.27, intensity: 0.22, sharpness: 0.6)
            ], parameters: [])

        case .open:
            // The tick of a price landing, then a breath that rises and
            // falls as the halves part: felt, but quieter than any action.
            return try CHHapticPattern(events: [
                tap(at: 0, intensity: 0.75, sharpness: 0.7),
                swell(at: 0.36, duration: 0.34, intensity: 0.32, sharpness: 0.12)
            ], parameterCurves: [
                curve(.hapticIntensityControl, at: 0.36, [(0, 0.1), (0.14, 1), (0.34, 0)])
            ])

        case .discover:
            // On the splash's own clock: a fine tick for each price it
            // tries, fading as it settles; a firm tap as it locks; a soft
            // breath as it opens into the app.
            let d = SplashView.Discovery.self
            var events = (0..<d.ticks).map { i in
                tap(at: Double(i) * d.tickInterval, intensity: 0.4 - 0.026 * Float(i), sharpness: 0.95)
            }
            events.append(tap(at: d.lock, intensity: 0.9, sharpness: 0.72))
            events.append(swell(at: d.zoom, duration: 0.32, intensity: 0.3, sharpness: 0.12))
            return try CHHapticPattern(events: events, parameterCurves: [
                curve(.hapticIntensityControl, at: d.zoom, [(0, 0.1), (0.12, 1), (0.32, 0)])
            ])

        case .arrive:
            // A swell rising in strength and brightness, landing on one
            // crisp tap.
            return try CHHapticPattern(events: [
                swell(at: 0, duration: 0.42, intensity: 0.85, sharpness: 0.35),
                tap(at: 0.42, intensity: 1, sharpness: 0.75)
            ], parameterCurves: [
                curve(.hapticIntensityControl, at: 0, [(0, 0.15), (0.3, 0.6), (0.42, 1)]),
                curve(.hapticSharpnessControl, at: 0, [(0, 0.1), (0.42, 0.6)])
            ])
        }
    }
    #endif
}
