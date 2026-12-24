import SwiftUI
import PulseCore

/// Your year of calls, as three stories to tap through, and a card to
/// share. Everything on it comes from your own calls: no rankings against
/// other people, because those couldn't be shown to be true.
struct RecapView: View {
    let year: Int
    var startPage = 0
    let done: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var shareImage: Image?

    private var recap: Recap? { Recap.make(journal: environment.calls.journal, year: year) }
    private var entries: [CallEntry] {
        environment.calls.journal.entries.filter { $0.day.hasPrefix(String(format: "%04d-", year)) }
    }
    private let pages = 3

    var body: some View {
        ZStack {
            Color(hex: "0B0B0D").ignoresSafeArea()
            if let recap {
                Group {
                    switch page {
                    case 0: countPage(recap)
                    case 1: rightPage(recap)
                    default: titlePage(recap)
                    }
                }
                .id(page)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.96)),
                    removal: .opacity))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { location in advance(back: location.x < 100) }
            }
            VStack {
                progress
                Spacer()
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { page = min(pages - 1, max(0, startPage)) }
        .task { if let recap { shareImage = renderShare(recap) } }
    }

    private func advance(back: Bool) {
        if back { withAnimation(Motion.standard) { page = max(0, page - 1) }; return }
        guard page < pages - 1 else { return }
        Haptics.selection(enabled: environment.settings.hapticsEnabled)
        withAnimation(Motion.standard) { page += 1 }
    }

    private var progress: some View {
        HStack(spacing: Layout.Space.xs) {
            ForEach(0..<pages, id: \.self) { index in
                Capsule()
                    .fill(Color.white.opacity(index <= page ? 0.9 : 0.25))
                    .frame(height: 3)
            }
            Button(action: done) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .animation(Motion.standard, value: page)
    }

    // MARK: Pages

    private func countPage(_ recap: Recap) -> some View {
        VStack(spacing: Layout.Space.xl) {
            Spacer()
            ZStack {
                orbit
                VStack(spacing: Layout.Space.xs) {
                    Text(String(recap.year))
                        .font(BrandFont.display(.semibold, size: 64, relativeTo: .largeTitle).monospacedDigit())
                        .foregroundStyle(Color(hex: "F4F4F6"))
                    Text("your year of calls")
                        .font(Typography.subheadlineMedium)
                        .foregroundStyle(Color(hex: "A3A3AD"))
                }
            }
            .frame(height: 320)
            VStack(spacing: Layout.Space.s) {
                Text("\(recap.calls) calls on \(recap.markets) markets")
                    .font(Typography.title)
                    .foregroundStyle(Color(hex: "F4F4F6"))
                    .multilineTextAlignment(.center)
                Text("Best streak: \(recap.bestStreak) \(recap.bestStreak == 1 ? "day" : "days") in a row")
                    .font(Typography.footnote)
                    .foregroundStyle(Color(hex: "A797FF"))
            }
            Spacer()
            hint
        }
        .padding(.horizontal, Layout.gutter)
    }

    /// The year's markets circling the year: their pictures where they have
    /// them, their topic's symbol where they don't.
    private var orbit: some View {
        let picks = Array(entries.suffix(10))
        return TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate * 0.18
            ZStack {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 1).frame(width: 290, height: 290)
                ForEach(Array(picks.enumerated()), id: \.element.id) { index, entry in
                    let angle = Double(index) / Double(max(1, picks.count)) * 2 * .pi + t
                    MarketArt(url: entry.imageURL.flatMap(URL.init(string:)), category: entry.marketCategory,
                              fallbackText: entry.question, size: index % 3 == 0 ? 52 : 40,
                              cornerRadius: index % 3 == 0 ? 26 : 20)
                        .offset(x: cos(angle) * 145, y: sin(angle) * 145)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func rightPage(_ recap: Recap) -> some View {
        VStack(spacing: Layout.Space.xl) {
            Spacer()
            if environment.settings.showsPip {
                PipStage(pose: (recap.accuracy ?? 0) >= 0.5 ? .trophy : .thinking, size: 200)
                    .frame(height: 190)
            }
            VStack(spacing: Layout.Space.s) {
                if let accuracy = recap.accuracy {
                    Text("\(Int((accuracy * 100).rounded()))%")
                        .font(BrandFont.display(.semibold, size: 88, relativeTo: .largeTitle).monospacedDigit())
                        .foregroundStyle(Color(hex: "A797FF"))
                    Text("of your calls were right")
                        .font(Typography.title3)
                        .foregroundStyle(Color(hex: "F4F4F6"))
                    Text("\(recap.right) of \(recap.resolved) that have settled")
                        .font(Typography.footnote)
                        .foregroundStyle(Color(hex: "A3A3AD"))
                } else {
                    Text("None settled yet")
                        .font(Typography.title)
                        .foregroundStyle(Color(hex: "F4F4F6"))
                    Text("Your calls are still waiting on their markets.")
                        .font(Typography.footnote)
                        .foregroundStyle(Color(hex: "A3A3AD"))
                }
            }
            .multilineTextAlignment(.center)
            if let best = recap.bestCall {
                VStack(alignment: .leading, spacing: Layout.Space.s) {
                    Text("Best call")
                        .font(Typography.captionMedium)
                        .foregroundStyle(Color(hex: "A797FF"))
                    Text(best.question)
                        .font(Typography.bodyMedium)
                        .foregroundStyle(Color(hex: "F4F4F6"))
                        .lineLimit(3)
                    Text("You said \(best.side == .yes ? "Yes" : "No") when only \(Int((best.sidePrice * 100).rounded()))% agreed")
                        .font(Typography.caption)
                        .foregroundStyle(Color(hex: "A3A3AD"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Layout.Space.l)
                .background(RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                    .fill(Color.white.opacity(0.06)))
            }
            Spacer()
            hint
        }
        .padding(.horizontal, Layout.gutter)
    }

    private func titlePage(_ recap: Recap) -> some View {
        VStack(spacing: Layout.Space.xl) {
            Spacer()
            RecapShareCard(recap: recap, showsPip: environment.settings.showsPip)
                .frame(width: 300, height: 400)
                .rotationEffect(.degrees(-2))
            Spacer()
            HStack(spacing: Layout.Space.s) {
                if let shareImage {
                    ShareLink(item: shareImage, preview: SharePreview("My \(String(recap.year)) on Pulse", image: shareImage)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.primary)
                }
                Button("Done", action: done)
                    .buttonStyle(.clearGlass(ink: Color(hex: "F4F4F6")))
            }
            .padding(.bottom, Layout.Space.l)
        }
        .padding(.horizontal, Layout.gutter)
    }

    private var hint: some View {
        Text("Tap to continue")
            .font(Typography.caption)
            .foregroundStyle(Color(hex: "8A8A94"))
            .padding(.bottom, Layout.Space.xl)
    }

    @MainActor
    private func renderShare(_ recap: Recap) -> Image? {
        let renderer = ImageRenderer(content:
            RecapShareCard(recap: recap, showsPip: environment.settings.showsPip)
                .frame(width: 360, height: 480)
                .environment(\.colorScheme, .dark))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// The card people share: the year, the title, the numbers, and Pip.
struct RecapShareCard: View {
    let recap: Recap
    var showsPip = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 32, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                PulseMark(size: 26, ink: Color(hex: "F4F4F6"))
                Text("Pulse")
                    .font(BrandFont.display(.semibold, size: 18, relativeTo: .headline))
                    .foregroundStyle(Color(hex: "F4F4F6"))
                Spacer()
                Text(String(recap.year))
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Color(hex: "A3A3AD"))
            }
            Spacer(minLength: 0)
            if showsPip {
                HStack {
                    Spacer()
                    Image(PipPose.celebrate.imageName)
                        .resizable().scaledToFit()
                        .frame(width: 150, height: 150)
                    Spacer()
                }
            }
            Spacer(minLength: 0)
            Text(recap.title)
                .font(BrandFont.display(.semibold, size: 30, relativeTo: .title))
                .foregroundStyle(Color(hex: "F4F4F6"))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            HStack(spacing: Layout.Space.xl) {
                figure("\(recap.calls)", "calls")
                figure(recap.accuracy.map { "\(Int(($0 * 100).rounded()))%" } ?? "–", "right")
                figure("\(recap.bestStreak)", "best streak")
            }
            .padding(.top, Layout.Space.m)
        }
        .padding(26)
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                shape.fill(LinearGradient(colors: [Color(hex: "2A2140"), Color(hex: "121016")],
                                          startPoint: .top, endPoint: .bottom))
                RadialGradient(colors: [Color(hex: "A797FF").opacity(0.45), .clear], center: .center,
                               startRadius: 0, endRadius: 170)
                    .frame(height: 300)
                    .offset(y: 40)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(BrandFont.ui(.semibold, size: 22, relativeTo: .title3).monospacedDigit())
                .foregroundStyle(Color(hex: "F4F4F6"))
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Color(hex: "A3A3AD"))
        }
    }
}
