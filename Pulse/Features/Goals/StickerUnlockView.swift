import SwiftUI
import PulseCore

// MARK: - Foil pack

/// A sealed Pulse sticker pack: iridescent foil with a light that drifts
/// across it, crimped ends, and the Pulse mark pressed into the front.
struct FoilPack: View {
    var width: CGFloat = 240
    /// Small, still version for lists.
    var compact = false
    /// 0...1, how far the light has travelled; the full pack drives it.
    var sheen: CGFloat = 0.35

    private var height: CGFloat { width * 4 / 3 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: width * 0.05, style: .continuous)
        let sheen = min(max(self.sheen, 0), 1)
        ZStack {
            shape.fill(Self.foil(sheen))
            // A soft band of light across the foil.
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: max(0, sheen - 0.25)),
                        .init(color: .white.opacity(0.55), location: sheen),
                        .init(color: .clear, location: min(1, sheen + 0.25)),
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .blendMode(.softLight)
            if !compact {
                // Crimped seals top and bottom.
                VStack {
                    Crimp().frame(height: width * 0.055)
                    Spacer()
                    Crimp().frame(height: width * 0.055)
                }
                .padding(.vertical, width * 0.012)
                // Faint creases, so the foil reads as a material, not a gradient.
                Canvas { context, size in
                    for i in 0..<9 {
                        let y = size.height * (0.14 + CGFloat(i) * 0.09)
                        var path = Path()
                        path.move(to: CGPoint(x: size.width * 0.06, y: y))
                        path.addCurve(to: CGPoint(x: size.width * 0.94, y: y + CGFloat((i % 3) - 1) * 4),
                                      control1: CGPoint(x: size.width * 0.35, y: y - 5),
                                      control2: CGPoint(x: size.width * 0.65, y: y + 5))
                        context.stroke(path, with: .color(.white.opacity(0.08)), lineWidth: 1)
                    }
                }
                VStack(spacing: width * 0.04) {
                    PulseMark(size: width * 0.3, ink: Color(hex: "2A2634"), accent: Color(hex: "8F7CF0"))
                        .opacity(0.85)
                    Text("Pulse")
                        .font(BrandFont.display(.semibold, size: width * 0.09, relativeTo: .title))
                        .foregroundStyle(Color(hex: "2A2634").opacity(0.78))
                    Text("Pip sticker")
                        .font(BrandFont.ui(.medium, size: width * 0.05, relativeTo: .caption))
                        .foregroundStyle(Color(hex: "2A2634").opacity(0.55))
                }
            } else {
                PulseMark(size: width * 0.42, ink: Color(hex: "2A2634"), accent: Color(hex: "8F7CF0"))
                    .opacity(0.85)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.35), lineWidth: 0.75))
        .shadow(color: .black.opacity(compact ? 0.2 : 0.45), radius: compact ? 4 : 24, y: compact ? 2 : 16)
        .accessibilityHidden(true)
    }

    /// Silver foil catching lilac, rose and mint as the light moves.
    static func foil(_ phase: CGFloat) -> LinearGradient {
        let p = Double(phase)
        return LinearGradient(
            stops: [
                .init(color: Color(hex: "E7E4EE"), location: 0),
                .init(color: Color(hex: "C9BFFF"), location: 0.18 + 0.12 * p),
                .init(color: Color(hex: "F3D6E8"), location: 0.38 + 0.1 * p),
                .init(color: Color(hex: "CFEFE3"), location: 0.58 + 0.08 * p),
                .init(color: Color(hex: "D9D3FF"), location: 0.8),
                .init(color: Color(hex: "EDEBF2"), location: 1),
            ],
            startPoint: UnitPoint(x: -0.2 + 0.4 * p, y: 0),
            endPoint: UnitPoint(x: 1.2 - 0.3 * p, y: 1))
    }
}

/// The pressed zigzag of a heat-sealed edge.
private struct Crimp: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 4
            var x: CGFloat = 0
            while x < size.width {
                let rect = CGRect(x: x, y: 0, width: 1.2, height: size.height)
                context.fill(Path(rect), with: .color(.black.opacity(0.07)))
                x += step
            }
        }
    }
}

// MARK: - Opening a pack

/// A sticker earned: drag across the top of the pack to tear it open, and
/// Pip's sticker rises out in a burst of lilac light.
struct StickerUnlockView: View {
    let sticker: PipSticker
    /// Opens by itself, for screenshot runs.
    var autoOpen = false
    let done: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far along the tear line the finger has gone, 0...1.
    @State private var tear: CGFloat = 0
    @State private var stripGone = false
    @State private var risen = false
    @State private var packGone = false
    @State private var lastTick = 0
    @State private var appeared = false

    private let packWidth: CGFloat = 248
    private var packHeight: CGFloat { packWidth * 4 / 3 }
    private var stripHeight: CGFloat { packWidth * 0.17 }
    private var haptics: Bool { environment.settings.hapticsEnabled }
    private var opened: Bool { stripGone }

    var body: some View {
        ZStack {
            Color(hex: "0B0B0D").ignoresSafeArea()
            rays
            glow
            VStack(spacing: 0) {
                closeBar
                Spacer(minLength: 0)
                ZStack {
                    stickerOut
                    if !packGone {
                        pack
                            .transition(.offset(y: 520).combined(with: .opacity))
                    }
                }
                .frame(height: packHeight + 120)
                Spacer(minLength: 0)
                footer
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { appeared = true }
            if autoOpen {
                Task {
                    try? await Task.sleep(for: .seconds(0.8))
                    open()
                }
            }
        }
    }

    private var closeBar: some View {
        HStack {
            Spacer()
            Button(action: done) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(hex: "F4F4F6"))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.glass)
            .clipShape(Circle())
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
    }

    // MARK: The pack

    private var pack: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || packGone)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let drift = reduceMotion ? 0.35 : CGFloat((sin(t * 0.8) + 1) / 2) * 0.6 + 0.2 + tear * 0.3
            ZStack(alignment: .top) {
                // The body, below the tear line.
                FoilPack(width: packWidth, sheen: drift)
                    .mask(alignment: .bottom) {
                        Rectangle().frame(height: packHeight - stripHeight)
                    }
                // The strip, above it: it lifts and curls away as you tear.
                FoilPack(width: packWidth, sheen: drift)
                    .mask(alignment: .top) { Rectangle().frame(height: stripHeight) }
                    .rotationEffect(.degrees(stripGone ? -38 : Double(-tear * 14)), anchor: .topTrailing)
                    .offset(x: stripGone ? 160 : tear * 10, y: stripGone ? -420 : -tear * 22)
                    .opacity(stripGone ? 0 : 1)
                // The seam: dashes until torn, then a bright edge where it opened.
                ZStack(alignment: .leading) {
                    Line()
                        .stroke(Color(hex: "2A2634").opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    Capsule()
                        .fill(LinearGradient(colors: [Color(hex: "C9BFFF"), .white], startPoint: .leading, endPoint: .trailing))
                        .frame(width: packWidth * (stripGone ? 1 : tear), height: 2)
                        .shadow(color: Color(hex: "A797FF"), radius: 6)
                }
                .frame(width: packWidth, height: 2)
                .offset(y: stripHeight - 1)
            }
            .frame(width: packWidth, height: packHeight)
        }
        .rotation3DEffect(.degrees(appeared ? 0 : 18), axis: (x: 1, y: 0, z: 0))
        .scaleEffect(appeared ? 1 : 0.85)
        .offset(y: 40)
        .gesture(tearGesture, including: opened ? .none : .all)
        .onTapGesture {
            // Reduce Motion, VoiceOver and anyone who'd rather tap: open it.
            if reduceMotion && !opened { open() }
        }
        .accessibilityElement()
        .accessibilityLabel("Sealed sticker pack")
        .accessibilityHint("Opens the pack")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !opened { open() } }
    }

    private var tearGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                // Tearing is sideways along the top; any start point works.
                let progress = min(1, max(0, value.translation.width / (packWidth * 0.85)))
                tear = progress
                let tick = Int(progress * 12)
                if tick > lastTick {
                    lastTick = tick
                    Haptics.step(progress: progress, enabled: haptics)
                }
            }
            .onEnded { value in
                let predicted = value.predictedEndTranslation.width / (packWidth * 0.85)
                if tear > 0.6 || predicted > 1 {
                    open()
                } else {
                    lastTick = 0
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.65)) { tear = 0 }
                }
            }
    }

    private func open() {
        guard !stripGone else { return }
        Haptics.open(enabled: haptics)
        withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 0.55)) {
            tear = 1
            stripGone = true
        }
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 260))
            withAnimation(reduceMotion ? .easeOut(duration: 0.25) : .spring(response: 0.7, dampingFraction: 0.62)) {
                risen = true
            }
            Haptics.celebrate(enabled: haptics)
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 150 : 520))
            withAnimation(.easeIn(duration: reduceMotion ? 0.2 : 0.5)) { packGone = true }
        }
    }

    // MARK: The sticker

    private var stickerOut: some View {
        PipStickerImage(sticker: sticker, size: 220)
            .rotationEffect(.degrees(risen ? -5 : 4))
            .scaleEffect(risen ? 1 : 0.62)
            .offset(y: risen ? -30 : 90)
            .opacity(opened ? 1 : 0)
            .shadow(color: Color(hex: "A797FF").opacity(risen ? 0.55 : 0), radius: 30)
            .zIndex(risen ? 2 : 0)
    }

    private var glow: some View {
        RadialGradient(colors: [Color(hex: "A797FF").opacity(0.55), Color(hex: "A797FF").opacity(0.12), .clear],
                       center: .center, startRadius: 0, endRadius: 320)
            .scaleEffect(risen ? 1.15 : 0.4)
            .opacity(opened ? 1 : 0)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }

    private var rays: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || !risen)) { timeline in
            let angle = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate * 6
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2 - 20)
                let radius = max(size.width, size.height)
                for i in 0..<14 {
                    let start = Angle.degrees(Double(i) * 360 / 14 + angle)
                    let end = Angle.degrees(start.degrees + 9)
                    var path = Path()
                    path.move(to: center)
                    path.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
                    path.closeSubpath()
                    context.fill(path, with: .color(Color(hex: "C9BFFF").opacity(0.06)))
                }
            }
        }
        .opacity(risen ? 1 : 0)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: Footer

    @ViewBuilder
    private var footer: some View {
        VStack(spacing: Layout.Space.l) {
            if risen {
                VStack(spacing: Layout.Space.xs) {
                    Text(sticker.name)
                        .font(Typography.title)
                        .foregroundStyle(Color(hex: "F4F4F6"))
                    Text("New sticker for your album")
                        .font(Typography.footnote)
                        .foregroundStyle(Color(hex: "A3A3AD"))
                }
                .transition(.opacity.combined(with: .offset(y: 10)))
                let image = Image("Pip/sticker-\(sticker.rawValue)")
                HStack(spacing: Layout.Space.s) {
                    ShareLink(item: image, preview: SharePreview("Pip · \(sticker.name)", image: image)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.clearGlass(ink: Color(hex: "F4F4F6")))
                    Button("Done", action: done)
                        .buttonStyle(.primary)
                }
                .transition(.opacity)
            } else {
                HStack(spacing: Layout.Space.s) {
                    Image(systemName: "chevron.right.2")
                        .symbolEffect(.wiggle.right, options: .repeat(.periodic(delay: 1.4)), isActive: !reduceMotion)
                    Text(reduceMotion ? "Tap to open" : "Drag across the top to open")
                }
                .font(Typography.subheadlineMedium)
                .foregroundStyle(Color(hex: "A3A3AD"))
                .opacity(tear > 0.05 ? 0 : 1)
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.bottom, Layout.Space.xl)
        .frame(minHeight: 150, alignment: .bottom)
        .animation(Motion.standard, value: risen)
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 8, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX - 8, y: rect.midY))
        return path
    }
}
