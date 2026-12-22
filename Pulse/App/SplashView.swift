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
    /// The mark's size, in points. `Supporting/render/make_icon.js` draws
    /// the launch screen image at the same size (`LAUNCH_PT`).
    static let markSize: CGFloat = 88

    var hapticsEnabled: Bool
    /// Held on the settled frame and never finished, for the screenshot
    /// workflow.
    var holds = false
    /// Called as the app starts to come through, so it can settle in time.
    var onOpen: () -> Void
    /// Called once the opening has played; remove the view.
    var onFinished: () -> Void

    private enum Phase { case launch, priced, opening }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: Phase = .launch
    @State private var finished = false

    var body: some View {
        let size = Self.markSize
        let split: CGFloat = phase == .launch ? 0.5 : PulseMark.restingSplit
        let opening = phase == .opening
        // Under Reduce Motion the sides don't travel; everything fades.
        let parts = opening && !reduceMotion

        ZStack {
            Brand.canvas
                .opacity(opening ? 0 : 1)

            if !reduceMotion {
                Circle()
                    .stroke(Brand.markLilac.opacity(0.32), lineWidth: 1.5)
                    .frame(width: size, height: size)
                    .scaleEffect(phase == .launch ? 0.94 : (opening ? 2.3 : 1.45))
                    .opacity(phase == .priced ? 1 : 0)
            }
            ZStack {
                OddsSide(split: split, side: .leading)
                    .fill(Brand.ink)
                    .offset(x: parts ? -size * 0.42 : 0)
                OddsSide(split: split, side: .trailing)
                    .fill(Brand.markLilac)
                    .offset(x: parts ? size * 0.42 : 0)
            }
            .frame(width: size, height: size)
            .scaleEffect(parts ? 1.5 : 1)
            .opacity(opening ? 0 : 1)
        }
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

    private func play() async {
        if reduceMotion {
            phase = .priced
            try? await Task.sleep(for: .milliseconds(350))
            guard !holds else { return }
            open(quickly: true)
            return
        }

        // A beat on the launch frame, so the eye finds the mark first.
        try? await Task.sleep(for: .milliseconds(120))
        guard !finished else { return }
        withAnimation(.spring(response: 0.6, dampingFraction: 0.56)) {
            phase = .priced
        }
        // The tick lands as the split reaches its price, near the peak of
        // the spring; the pattern's breath follows as the sides part.
        try? await Task.sleep(for: .milliseconds(210))
        guard !finished else { return }
        Haptics.open(enabled: hapticsEnabled)

        try? await Task.sleep(for: .milliseconds(360))
        guard !finished, !holds else { return }
        open(quickly: false)
    }

    private func open(quickly: Bool) {
        guard !finished, !holds else { return }
        finished = true
        onOpen()
        let curve: Animation = reduceMotion || quickly
            ? .easeOut(duration: 0.28)
            : .timingCurve(0.55, 0, 0.2, 1, duration: 0.5)
        withAnimation(curve) {
            phase = .opening
        } completion: {
            onFinished()
        }
    }
}
