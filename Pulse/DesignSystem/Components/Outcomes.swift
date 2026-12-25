import SwiftUI
import PulseCore

// MARK: - Reveal

/// Steps a result screen in one element at a time: each rises 10pt and
/// fades in 70ms after the one before, so the eye reads it top to bottom
/// the way it is meant to be read. Under Reduce Motion everything simply
/// fades in together.
struct StepReveal: ViewModifier {
    let index: Int
    let shown: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .animation(
                reduceMotion ? Motion.standard : Motion.expressive.delay(0.07 * Double(index)),
                value: shown
            )
    }
}

extension View {
    func stepIn(_ index: Int, shown: Bool) -> some View {
        modifier(StepReveal(index: index, shown: shown))
    }
}

// MARK: - Ripple

/// Rings that spread from behind a result's mark, in the result's colour.
///
/// One ring for something that happened once (filled, sold, cancelled),
/// fading as it grows; a slow repeating pair for something still waiting
/// (an order resting on the book), like a beacon. Nothing under Reduce
/// Motion.
struct Ripple: View {
    enum Style { case once, waiting }

    let tint: Color
    var style: Style = .once
    var size: CGFloat = 112

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    /// The rings are over, so nothing needs redrawing.
    @State private var isDone = false

    var body: some View {
        if reduceMotion {
            Color.clear.frame(width: size, height: size)
        } else {
            TimelineView(.animation(paused: isDone)) { timeline in
                let t = timeline.date.timeIntervalSince(start)
                Canvas { context, canvas in
                    let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                    for ring in rings(at: t) {
                        let radius = size / 2 * ring.scale
                        let rect = CGRect(x: center.x - radius, y: center.y - radius,
                                          width: radius * 2, height: radius * 2)
                        context.opacity = ring.opacity
                        context.stroke(Path(ellipseIn: rect), with: .color(tint), lineWidth: ring.width)
                    }
                }
            }
            .frame(width: size * 2.4, height: size * 2.4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: style == .once) {
                isDone = false
                guard style == .once else { return }
                do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
                isDone = true
            }
        }
    }

    private struct Ring { let scale: CGFloat; let opacity: Double; let width: CGFloat }

    private func rings(at t: TimeInterval) -> [Ring] {
        switch style {
        case .once:
            // Two rings, the second a beat behind, both done in 1.1s.
            return [0.0, 0.16].compactMap { delay in
                let p = (t - 0.18 - delay) / 0.9
                guard p > 0, p < 1 else { return nil }
                let eased = 1 - pow(1 - p, 3)
                return Ring(scale: 0.9 + 1.3 * eased, opacity: 0.5 * (1 - p), width: 2.5 * (1 - p) + 0.5)
            }
        case .waiting:
            // A ring every 1.4s, forever, quiet.
            return [0.0, 0.7].map { offset in
                let p = ((t + offset).truncatingRemainder(dividingBy: 1.4)) / 1.4
                return Ring(scale: 0.95 + 0.7 * p, opacity: 0.28 * (1 - p), width: 1.5)
            }
        }
    }
}

// MARK: - Confetti

/// A burst of confetti in the result's colour, once, for the moments worth
/// it: a filled buy and a collected win. One `Canvas` from a seeded
/// pattern, so the burst costs one view. Nothing under Reduce Motion.
struct ConfettiBurst: View {
    let tint: Color
    var count = 30

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var isDone = false
    private let lifetime: TimeInterval = 1.5

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(paused: isDone)) { timeline in
                let t = timeline.date.timeIntervalSince(start) - 0.22
                Canvas { context, size in
                    guard t > 0, t < lifetime else { return }
                    let colours: [Color] = [tint, Brand.ink, Brand.markLilac, Brand.hairline]
                    for i in 0..<count {
                        let seed = Double(i) * 12.9898
                        let angle = -Double.pi / 2 + (fract(sin(seed) * 437.585) - 0.5) * 2.6
                        let speed = 240 + fract(sin(seed * 1.7) * 921.3) * 280
                        let x = size.width / 2 + cos(angle) * speed * t
                        let y = size.height * 0.42 + sin(angle) * speed * t + 640 * t * t
                        var particle = context
                        particle.opacity = max(0, 1 - pow(t / lifetime, 2))
                        particle.translateBy(x: x, y: y)
                        particle.rotate(by: .radians(t * (6 + Double(i % 5) * 2)))
                        let square = i % 3 == 0
                        let rect = CGRect(x: -3, y: -5, width: square ? 6 : 4, height: square ? 6 : 10)
                        particle.fill(Path(roundedRect: rect, cornerRadius: 1.5),
                                      with: .color(colours[i % colours.count]))
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                do { try await Task.sleep(for: .seconds(lifetime + 0.5)) } catch { return }
                isDone = true
            }
        }
    }

    private func fract(_ x: Double) -> Double { x - x.rounded(.down) }
}

// MARK: - Count up

/// A figure that rolls up from zero to its value once it appears: the
/// shares bought, the dollars received. The digits roll the way the rest
/// of the app's numbers do.
struct CountUp: View {
    let value: Double
    let format: (Double) -> String
    var delay: Double = 0.25

    @State private var shown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(format(shown))
            .contentTransition(.numericText(value: shown))
            .onAppear {
                guard !reduceMotion else {
                    shown = value
                    return
                }
                withAnimation(.smooth(duration: 0.7).delay(delay)) { shown = value }
            }
            .accessibilityLabel(format(value))
    }
}

// MARK: - Toast

/// A short confirmation that slides down from the top and leaves by
/// itself: an order cancelled, winnings collected. The screen behind it
/// doesn't move, and it never needs dismissing.
struct ResultToast: Equatable, Identifiable {
    enum Kind: Equatable { case cancelled, collected, failed }

    let id = UUID()
    let kind: Kind
    let title: String
    var detail: String? = nil

    var icon: String {
        switch kind {
        case .cancelled: "xmark"
        case .collected: "checkmark"
        case .failed: "exclamationmark"
        }
    }

    var tint: Color {
        switch kind {
        case .cancelled: Brand.ink
        case .collected: Brand.yesInk
        case .failed: Brand.noInk
        }
    }
}

private struct ResultToastModifier: ViewModifier {
    @Binding var toast: ResultToast?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                ZStack {
                    if let toast {
                        card(toast)
                            .transition(
                                reduceMotion
                                    ? .opacity
                                    : .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.92, anchor: .top))
                            )
                            .task(id: toast.id) {
                                try? await Task.sleep(for: .seconds(2.4))
                                guard !Task.isCancelled else { return }
                                withAnimation(Motion.standard) { self.toast = nil }
                            }
                    }
                }
                .animation(Motion.expressive, value: toast)
            }
    }

    private func card(_ toast: ResultToast) -> some View {
        HStack(spacing: Layout.Space.m) {
            ZStack {
                Circle().fill(toast.tint)
                Image(systemName: toast.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Brand.canvas)
                    .symbolEffect(.bounce, value: toast.id)
            }
            .frame(width: 28, height: 28)
            .overlay { if toast.kind == .collected { ConfettiBurst(tint: toast.tint, count: 18).frame(width: 220, height: 220) } }

            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title)
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.ink)
                if let detail = toast.detail {
                    Text(detail)
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Layout.Space.l)
        .padding(.vertical, Layout.Space.m)
        .glassEffect(.regular, in: Capsule())
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .onTapGesture { withAnimation(Motion.standard) { self.toast = nil } }
    }
}

extension View {
    func resultToast(_ toast: Binding<ResultToast?>) -> some View {
        modifier(ResultToastModifier(toast: toast))
    }
}
