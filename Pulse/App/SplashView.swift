import SwiftUI
import PulseCore
#if canImport(UIKit)
import UIKit
#endif

/// The opening: the market opens.
///
/// Plays once per cold launch, over whatever comes first (Home, or
/// onboarding on a first run). It starts from the exact frame of the static
/// launch screen — the mark at 50/50, centred, on the canvas — so there is
/// no jump between the two:
///
/// 1. **The price finds itself.** The split springs from 50 to the mark's
///    resting 62, overshooting a little and settling like a live price.
///    A crisp haptic tick lands with it.
/// 2. **The market opens.** The two sides part along the cut, grow and
///    fade, and the canvas clears; the app beneath settles from 96.5% to
///    full size, as if the sides were doors. A soft haptic breath
///    goes with it.
///
/// About 1.1 seconds in all, and none of it blocks the app: Home starts
/// loading underneath from the first frame. A tap anywhere skips it.
/// Under Reduce Motion the mark simply holds, then fades.
struct SplashView: View {
    static let markSize: CGFloat = 88

    /// The opening's clock, in seconds from when discovery starts. The
    /// haptic pattern plays on the same clock.
    enum Discovery {
        /// Prices tried before the mark settles, and how fast.
        static let ticks = 9
        static let tickInterval: Double = 0.075
        /// The price locks on a beat.
        static let lock: Double = 0.7
        /// The camera dives into the lilac.
        static let zoom: Double = 0.98
    }

    var hapticsEnabled: Bool
    var holds = false
    var onOpen: () -> Void
    var onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the cut is: 50/50 until it's priced.
    @State private var split: CGFloat = 0.5
    /// How far the colour has arrived, from the launch screen's grey.
    @State private var priced: CGFloat = 0
    @State private var showsPrice = false
    @State private var ringOut = false
    @State private var zoom: CGFloat = 1
    @State private var visible = true
    @State private var finished = false

    var body: some View {
        let size = Self.markSize
        // The point the camera dives toward: the middle of the lilac side,
        // which stays put on screen as the mark grows around it.
        let focus = split + (1 - split) / 2
        let side = size * zoom

        ZStack {
            Brand.canvas

            if !reduceMotion {
                Circle()
                    .stroke(Brand.markLilac.opacity(0.4), lineWidth: 1.5)
                    .frame(width: size, height: size)
                    .scaleEffect(ringOut ? 2.1 : 1)
                    .opacity(ringOut ? 0 : (priced > 0.99 ? 1 : 0))
            }

            ZStack {
                OddsSide(split: split, side: .leading).fill(Brand.hairline)
                OddsSide(split: split, side: .leading).fill(Brand.ink).opacity(priced)
                OddsSide(split: split, side: .trailing).fill(Brand.hairline)
                OddsSide(split: split, side: .trailing).fill(Brand.markLilac).opacity(priced)
            }
            // Grown by its frame, not scaled, so its edges stay crisp.
            .frame(width: side, height: side)
            .offset(x: -(focus - 0.5) * size * (zoom - 1))

            Text("\(Int((split * 100).rounded()))%")
                .font(Typography.caption.monospacedDigit())
                .foregroundStyle(Brand.inkSecondary)
                .contentTransition(.numericText())
                .offset(y: size / 2 + 26)
                .opacity(showsPrice && zoom < 1.5 ? 1 : 0)
        }
        .opacity(visible ? 1 : 0)
        // Centred on the whole screen, as the launch image is.
        .ignoresSafeArea()
        // In the phone's own appearance, as the launch screen is, even when
        // the app beneath is held light (onboarding) or set otherwise in
        // Profile: the handover from the launch screen must not flash.
        .environment(\.colorScheme, Self.systemColorScheme ?? .light)
        .contentShape(Rectangle())
        .onTapGesture { open(quickly: true) }
        .task { await play() }
        .accessibilityElement()
        .accessibilityLabel("Pulse")
        .accessibilityAddTraits(.isImage)
    }

    /// The phone's appearance, ignoring the app's own override: the scene's
    /// traits, which a window's `preferredColorScheme` doesn't change.
    static var systemColorScheme: ColorScheme? {
        #if canImport(UIKit)
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first
        switch scene?.traitCollection.userInterfaceStyle {
        case .dark: return .dark
        case .light: return .light
        default: return nil
        }
        #else
        return nil
        #endif
    }

    /// Price discovery: the cut tries prices like a live market, the colour
    /// arriving as it prices; it locks on a beat; the camera dives into the
    /// lilac, which hands over to the app.
    private func play() async {
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.25)) {
                priced = 1
                split = PulseMark.restingSplit
            }
            try? await Task.sleep(for: .milliseconds(450))
            open(quickly: true)
            return
        }

        // A beat on the launch frame, so the eye finds the mark first.
        try? await Task.sleep(for: .milliseconds(100))
        guard !finished else { return }
        Haptics.discover(enabled: hapticsEnabled)
        withAnimation(.easeOut(duration: 0.18)) { showsPrice = true }

        let rest = PulseMark.restingSplit
        for tick in 0..<Discovery.ticks {
            guard !finished else { return }
            let k = CGFloat(tick + 1) / CGFloat(Discovery.ticks)
            // Drifting to its price, searching less the nearer it gets.
            let drift = 0.5 + (rest - 0.5) * (1 - pow(1 - k, 2))
            let search = (Self.noise(tick) - 0.5) * 0.1 * (1 - k)
            withAnimation(.snappy(duration: Discovery.tickInterval)) {
                split = drift + search
                priced = min(1, k * 1.1)
            }
            try? await Task.sleep(for: .seconds(Discovery.tickInterval))
        }

        // Lock: a little past the price and back, with a ring going out.
        try? await Task.sleep(for: .seconds(Discovery.lock - Double(Discovery.ticks) * Discovery.tickInterval))
        guard !finished else { return }
        withAnimation(.snappy(duration: 0.08)) {
            split = rest + 0.05
            priced = 1
        }
        try? await Task.sleep(for: .milliseconds(80))
        withAnimation(.spring(response: 0.34, dampingFraction: 0.55)) { split = rest }
        withAnimation(.easeOut(duration: 0.6)) { ringOut = true }

        try? await Task.sleep(for: .seconds(Discovery.zoom - Discovery.lock - 0.08))
        guard !finished, !holds else { return }
        open(quickly: false)
    }

    private func open(quickly: Bool) {
        guard !finished, !holds else { return }
        finished = true
        if quickly || reduceMotion {
            onOpen()
            withAnimation(.easeOut(duration: 0.28)) {
                visible = false
            } completion: {
                onFinished()
            }
            return
        }
        // Into the lilac: slow, then fast, until it fills the screen.
        withAnimation(.timingCurve(0.7, 0, 0.84, 0.36, duration: 0.42)) {
            zoom = 44
        }
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            onOpen()
            // The lilac lifts away to the app settling beneath it.
            withAnimation(.easeOut(duration: 0.34)) {
                visible = false
            } completion: {
                onFinished()
            }
        }
    }

    /// The same search every launch: steady, not random.
    private static func noise(_ i: Int) -> CGFloat {
        let s = sin(Double(i) * 127.1 + 311.7) * 43758.5453
        return CGFloat(s - s.rounded(.down))
    }
}
