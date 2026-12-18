import SwiftUI
import PulseCore

/// The brand's stage: a mesh of ultraviolet light that drifts.
///
/// For sign-in, a moment that is about Pulse rather than about a market,
/// and never behind data. (Onboarding sits on solid pastels instead; see
/// `Pastel`.) A slow mesh rather than
/// an illustration: it says "lit, alive, precise" without a character or a
/// scene to date the brand, and it is exactly what Liquid Glass is made to
/// sit on, since glass is most legible over soft colour.
///
/// The points wander on incommensurate periods (no two share a rhythm), so
/// the light never visibly loops. Thirty frames a second is plenty for
/// motion this slow. Under Reduce Motion it holds one composed frame.
struct BrandStage: View {
    /// Darkens the lower part, where copy and buttons sit.
    var shadeBottom: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 12 : timeline.date.timeIntervalSinceReferenceDate
            MeshGradient(
                width: 3,
                height: 3,
                points: Self.points(at: t),
                colors: Brand.spectrum,
                smoothsColors: true
            )
        }
        .overlay {
            if shadeBottom {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.35),
                        .init(color: Color(hex: "0B0B0D").opacity(0.55), location: 0.75),
                        .init(color: Color(hex: "0B0B0D").opacity(0.85), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private static func points(at t: Double) -> [SIMD2<Float>] {
        func drift(_ base: Float, _ period: Double, _ phase: Double, _ reach: Float) -> Float {
            base + reach * Float(sin(t * 2 * .pi / period + phase))
        }
        let top = SIMD2<Float>(drift(0.5, 17, 0, 0.18), 0)
        let left = SIMD2<Float>(0, drift(0.45, 23, 1.3, 0.14))
        let centre = SIMD2<Float>(drift(0.55, 13, 2.1, 0.16), drift(0.42, 19, 0.7, 0.14))
        let right = SIMD2<Float>(1, drift(0.55, 29, 3.4, 0.14))
        let bottom = SIMD2<Float>(drift(0.5, 21, 4.2, 0.18), 1)
        return [
            SIMD2<Float>(0, 0), top, SIMD2<Float>(1, 0),
            left, centre, right,
            SIMD2<Float>(0, 1), bottom, SIMD2<Float>(1, 1)
        ]
    }
}

/// The wordmark: a pulse line in a glass tile, and the name in Allo Display.
///
/// It beats: once shortly after it appears, then every few seconds. Pass
/// `onBeat` to put something in time with it (onboarding plays the
/// heartbeat haptic on the first). Under Reduce Motion it holds still and
/// never beats.
struct PulseWordmark: View {
    var size: CGFloat = 56
    /// The name's colour: white on the dark stage, ink on a pastel.
    var ink: Color = .white
    /// Called on each beat, with its number from 1.
    var onBeat: ((Int) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var beat = 0

    var body: some View {
        HStack(spacing: size * 0.28) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white)
                .symbolEffect(.bounce, value: beat)
                .frame(width: size, height: size)
                .glassEffect(.regular.tint(Brand.accent), in: .rect(cornerRadius: size * 0.3))
                .scaleEffect(beat > 0 && !reduceMotion ? 1 : 0.96)
            Text("Pulse")
                .font(BrandFont.display(.bold, size: size * 0.72, relativeTo: .largeTitle))
                .tracking(Typography.heroTracking)
                .foregroundStyle(ink)
        }
        .task {
            guard !reduceMotion else { return }
            // The first beat lands once the screen has settled; then one
            // every few seconds: alive, not busy.
            try? await Task.sleep(for: .milliseconds(650))
            while !Task.isCancelled {
                withAnimation(Motion.expressive) { beat += 1 }
                onBeat?(beat)
                try? await Task.sleep(for: .seconds(3.2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pulse")
    }
}
