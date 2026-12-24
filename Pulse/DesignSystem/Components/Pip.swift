import SwiftUI
import PulseCore

// MARK: - Pip

/// Pip's poses, one image each in `Assets.xcassets/Pip`. Pip is the Pulse
/// mark as a clay character: lilac and ink split at 62%, like the logo.
enum PipPose: String, CaseIterable {
    case idle, hello, thinking, celebrate, oops, sleeping, reading, pointing, jumping,
         shrug, heart, watching, waiting, trophy, call, starry, perch, peeking

    var imageName: String { "Pip/\(rawValue)" }

    /// Poses that rest with open eyes and so can blink.
    var blinks: Bool {
        switch self {
        case .idle, .hello, .watching, .reading, .perch: true
        default: false
        }
    }
}

/// Pip, alive: a slow breath, a blink now and then, and a little
/// squash-and-stretch hop whenever the pose changes.
///
/// Decoration only, so VoiceOver skips it. Reduce Motion holds it still.
struct PipView: View {
    let pose: PipPose
    var size: CGFloat = 120
    /// Breathing and blinking. Off for stills such as share cards.
    var alive = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: PipPose?
    @State private var hop = 0
    @State private var blinking = false
    @State private var appeared = false
    @State private var inhale = false

    private var current: PipPose { shown ?? pose }
    private var moving: Bool { alive && !reduceMotion }

    var body: some View {
        ZStack {
            Image(current.imageName)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .opacity(blinking ? 0 : 1)
            if blinking {
                Image("Pip/blink").resizable().interpolation(.high).scaledToFit()
            }
        }
        .frame(width: size, height: size)
        // A slow breath: a little taller and narrower, from the feet.
        .scaleEffect(x: inhale ? 0.992 : 1, y: inhale ? 1.026 : 1, anchor: .bottom)
        .keyframeAnimator(initialValue: Squash(), trigger: hop) { content, s in
            content
                .scaleEffect(x: s.x, y: s.y, anchor: .bottom)
                .offset(y: s.lift)
        } keyframes: { _ in
            KeyframeTrack(\.y) {
                SpringKeyframe(0.9, duration: 0.09)
                SpringKeyframe(1.08, duration: 0.16)
                SpringKeyframe(0.96, duration: 0.14)
                SpringKeyframe(1, duration: 0.24)
            }
            KeyframeTrack(\.x) {
                SpringKeyframe(1.08, duration: 0.09)
                SpringKeyframe(0.95, duration: 0.16)
                SpringKeyframe(1.03, duration: 0.14)
                SpringKeyframe(1, duration: 0.24)
            }
            KeyframeTrack(\.lift) {
                LinearKeyframe(0, duration: 0.09)
                CubicKeyframe(-size * 0.12, duration: 0.17)
                CubicKeyframe(0, duration: 0.15)
                LinearKeyframe(0, duration: 0.22)
            }
        }
        .scaleEffect(appeared || reduceMotion ? 1 : 0.7, anchor: .bottom)
        .opacity(appeared || reduceMotion ? 1 : 0)
        .onAppear {
            shown = pose
            withAnimation(.spring(response: 0.45, dampingFraction: 0.62)) { appeared = true }
            if moving {
                hop += 1
                withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true).delay(0.5)) { inhale = true }
            }
        }
        .onChange(of: pose) { _, next in
            shown = next
            if moving { hop += 1 }
        }
        .task(id: moving && current.blinks) {
            guard moving && current.blinks else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 2.8...5.6)))
                guard !Task.isCancelled else { return }
                blinking = true
                try? await Task.sleep(for: .milliseconds(120))
                blinking = false
            }
        }
        .accessibilityHidden(true)
    }

    private struct Squash {
        var x: CGFloat = 1
        var y: CGFloat = 1
        var lift: CGFloat = 0
    }
}

/// Pip standing on the page: a soft contact shadow under the feet and, on
/// the big moments, a lilac glow on the floor.
struct PipStage: View {
    let pose: PipPose
    var size: CGFloat = 160
    var glow = true

    var body: some View {
        ZStack(alignment: .bottom) {
            if glow {
                Ellipse()
                    .fill(RadialGradient(colors: [Brand.markLilac.opacity(0.34), .clear],
                                         center: .center, startRadius: 0, endRadius: size * 0.5))
                    .frame(width: size * 1.2, height: size * 0.34)
                    .offset(y: -size * 0.02)
            }
            // Pip's feet rest 81% of the way down each render.
            Ellipse()
                .fill(Color.black.opacity(0.32))
                .frame(width: size * 0.46, height: size * 0.06)
                .blur(radius: size * 0.025)
                .offset(y: -size * 0.165)
            PipView(pose: pose, size: size)
        }
        .accessibilityHidden(true)
    }
}

/// A Pip sticker as an image: the die-cut render with its white border.
struct PipStickerImage: View {
    let sticker: PipSticker
    var size: CGFloat = 96
    var locked = false

    var body: some View {
        Image("Pip/sticker-\(sticker.rawValue)")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            // The die-cut edge: a white outline built from the art itself.
            .background {
                Image("Pip/sticker-\(sticker.rawValue)")
                    .resizable().scaledToFit()
                    .frame(width: size, height: size)
                    .colorMultiply(.black).brightness(1)
                    .blur(radius: 0.5)
                    .scaleEffect(1.07)
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 3)
            }
            .saturation(locked ? 0 : 1)
            .brightness(locked ? -0.62 : 0)
            .opacity(locked ? 0.5 : 1)
            .accessibilityLabel(locked ? "\(sticker.name), locked" : sticker.name)
    }
}
