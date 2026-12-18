import SwiftUI
import PulseCore

// MARK: - The mark

/// The Pulse mark: a pebble with a small smile.
///
/// One shape, everywhere: the Home tab, the app icon, the welcome screen
/// and sign-in. Soft and slightly heavier at the bottom, like something
/// that has settled — calm, a little friendly, never a cartoon. The smile
/// is a cut-out rather than white paint, so the mark works on any ground.
///
/// Drawn on a 24-unit grid that matches `Supporting/AppIcon/pebble.svg`
/// and the tab bar's `PulseMark` image; change all three together.
struct PebbleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let o = CGPoint(x: rect.midX - 12 * s, y: rect.midY - 12 * s)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        var path = Path()
        path.move(to: p(12, 3.6))
        path.addCurve(to: p(20.9, 13.2), control1: p(17, 3.6), control2: p(20.9, 8.3))
        path.addCurve(to: p(12, 20.6), control1: p(20.9, 17.9), control2: p(17.1, 20.6))
        path.addCurve(to: p(3.1, 13.2), control1: p(6.9, 20.6), control2: p(3.1, 17.9))
        path.addCurve(to: p(12, 3.6), control1: p(3.1, 8.3), control2: p(7, 3.6))
        path.closeSubpath()
        return path
    }
}

/// The smile, as a centre line; stroke it at 1.7 units.
struct PebbleSmile: Shape {
    /// 0 is a straight line, 1 the resting smile; above 1 grins.
    var curve: CGFloat = 1

    var animatableData: CGFloat {
        get { curve }
        set { curve = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let o = CGPoint(x: rect.midX - 12 * s, y: rect.midY - 12 * s)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        var path = Path()
        path.move(to: p(9.4, 15.1))
        path.addQuadCurve(to: p(14.6, 15.1), control: p(12, 15.1 + 2.2 * curve))
        return path
    }
}

/// The mark at any size, in any ink. It beats when `beat` changes: a quick
/// swell and settle, with the smile widening for a moment. `smile` sets its
/// resting expression — 1 is the mark, higher grins, 0 is flat, below 0
/// frowns — and changes to it animate, so the mark can react.
struct PulseMark: View {
    var size: CGFloat = 56
    var ink: Color = Brand.ink
    var beat: Int = 0
    var smile: CGFloat = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swell = false

    var body: some View {
        ZStack {
            PebbleShape().fill(ink)
            PebbleSmile(curve: swell ? max(smile, 1) + 0.35 : smile)
                .stroke(style: StrokeStyle(lineWidth: size / 24 * 1.7, lineCap: .round))
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .frame(width: size, height: size)
        .scaleEffect(x: swell ? 1.06 : 1, y: swell ? 0.95 : 1, anchor: .bottom)
        .animation(Motion.standard, value: smile)
        .onChange(of: beat) { _, _ in
            guard !reduceMotion else { return }
            withAnimation(Motion.press) { swell = true }
            withAnimation(Motion.release.delay(0.14)) { swell = false }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Wordmark

/// The mark and the name in Allo Display.
///
/// It beats: once shortly after it appears, then every few seconds. Pass
/// `onBeat` to put something in time with it (onboarding plays the
/// heartbeat haptic on the first). Under Reduce Motion it holds still and
/// never beats.
struct PulseWordmark: View {
    enum Arrangement { case inline, stacked }

    var size: CGFloat = 56
    var ink: Color = Brand.ink
    var arrangement: Arrangement = .inline
    /// Called on each beat, with its number from 1.
    var onBeat: ((Int) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var beat = 0

    var body: some View {
        Group {
            switch arrangement {
            case .inline:
                HStack(spacing: size * 0.22) { mark; name(size * 0.72) }
            case .stacked:
                VStack(spacing: size * 0.18) { mark; name(size * 0.46) }
            }
        }
        .task {
            guard !reduceMotion else { return }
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
            .font(BrandFont.display(.bold, size: points, relativeTo: .largeTitle))
            .tracking(points * -0.035)
            .foregroundStyle(ink)
    }
}
