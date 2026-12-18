import SwiftUI
import PulseCore

// MARK: - The mark

/// The Pulse mark: one market, split at its odds.
///
/// A solid circle cut by a vertical line into two unequal sides — the Yes
/// and No of every market, made solid. At rest it sits at 62/38, ink on the
/// left and lilac on the right. Because it *is* a price, it can move: the
/// split ticks when the mark beats, settles into place at launch, and
/// slides towards one side or the other to show how something went.
///
/// Geometry matches `Supporting/render/odds.js`, which draws the app icon,
/// the launch screen and the tab bar image; change them together.
struct OddsSide: Shape {
    enum Side { case leading, trailing }

    /// Share of the diameter on the leading side, 0–1.
    var split: CGFloat
    var side: Side
    /// The cut between the sides, as a share of the diameter.
    var gap: CGFloat = PulseMark.gap

    var animatableData: CGFloat {
        get { split }
        set { split = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let d = min(rect.width, rect.height)
        let circle = CGRect(x: rect.midX - d / 2, y: rect.midY - d / 2, width: d, height: d)
        let cut = circle.minX + d * min(max(split, 0), 1)
        let half = d * gap / 2
        let clip: CGRect
        switch side {
        case .leading:
            clip = CGRect(x: circle.minX, y: circle.minY, width: max(0, cut - half - circle.minX), height: d)
        case .trailing:
            clip = CGRect(x: cut + half, y: circle.minY, width: max(0, circle.maxX - cut - half), height: d)
        }
        return Path(ellipseIn: circle).intersection(Path(clip))
    }
}

/// The mark at any size. `split` sets where it rests; changes to it
/// animate with a spring, like a price settling. Changing `beat` ticks the
/// split up and back — the mark's heartbeat.
struct PulseMark: View {
    /// Where the mark rests: 62 on the ink side, 38 on the lilac.
    nonisolated static let restingSplit: CGFloat = 0.62
    nonisolated static let gap: CGFloat = 0.042

    var size: CGFloat = 56
    var ink: Color = Brand.ink
    var accent: Color = Brand.markLilac
    var beat: Int = 0
    var split: CGFloat = PulseMark.restingSplit

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tick: CGFloat = 0

    var body: some View {
        let position = split + tick
        ZStack {
            OddsSide(split: position, side: .leading).fill(ink)
            OddsSide(split: position, side: .trailing).fill(accent)
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.55, dampingFraction: 0.62), value: split)
        .onChange(of: beat) { _, _ in
            guard !reduceMotion else { return }
            withAnimation(.spring(response: 0.22, dampingFraction: 0.7)) { tick = 0.07 }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.5).delay(0.16)) { tick = 0 }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Wordmark

/// The mark and the name in Allo Display.
///
/// It beats: once shortly after it appears, then every few seconds, the
/// split ticking like a live price. Pass `onBeat` to put something in time
/// with it (onboarding plays the heartbeat haptic on the first). Under
/// Reduce Motion it holds still and never beats.
struct PulseWordmark: View {
    enum Arrangement { case inline, stacked }

    var size: CGFloat = 56
    var ink: Color = Brand.ink
    var arrangement: Arrangement = .inline
    /// Called on each beat, with its number from 1.
    var onBeat: ((Int) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isOpening) private var isOpening
    @State private var beat = 0

    var body: some View {
        Group {
            switch arrangement {
            case .inline:
                HStack(spacing: size * 0.24) { mark; name(size * 0.78) }
            case .stacked:
                VStack(spacing: size * 0.2) { mark; name(size * 0.5) }
            }
        }
        // Waits for the app's opening to clear, so its first beat (and the
        // heartbeat haptic onboarding plays with it) isn't lost under it.
        .task(id: isOpening) {
            guard !reduceMotion, !isOpening else { return }
            // The first beat lands once the screen has settled; then one
            // every few seconds: alive, not busy.
            try? await Task.sleep(for: .milliseconds(650))
            while !Task.isCancelled {
                beat += 1
                onBeat?(beat)
                try? await Task.sleep(for: .seconds(3.2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pulse")
    }

    private var mark: some View {
        PulseMark(size: size, ink: ink, beat: beat)
    }

    private func name(_ points: CGFloat) -> some View {
        Text("Pulse")
            .font(BrandFont.display(.semibold, size: points, relativeTo: .largeTitle))
            .tracking(points * -0.035)
            .foregroundStyle(ink)
    }
}

extension EnvironmentValues {
    /// True while the opening animation plays over the app (`SplashView`).
    @Entry var isOpening = false
}
