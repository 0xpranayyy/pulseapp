import SwiftUI
import PulseCore

/// The daily paper: up to six short pages, swiped like turning them. It is
/// printed once and doesn't change while it's read; every story opens its
/// market, where the price is live.
struct PaperView: View {
    let paper: DailyPaper

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page: DailyPaper.Page?
    @State private var opening: String?
    @State private var route: MarketRoute?
    @State private var couldNotOpen = false
    @State private var isGone = false

    init(paper: DailyPaper) {
        self.paper = paper
        let number = ScreenshotRoute.paperPage ?? 1
        _page = State(initialValue: paper.pages[min(max(number, 1), paper.pages.count) - 1])
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(paper.pages, id: \.self) { page in
                    ScrollView {
                        content(page)
                            .padding(.horizontal, Layout.gutter)
                            .padding(.top, Layout.Space.s)
                            .padding(.bottom, Layout.Space.xxxl)
                    }
                    .scrollIndicators(.hidden)
                    .containerRelativeFrame(.horizontal)
                    .id(page)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $page)
        .safeAreaInset(edge: .bottom, spacing: 0) { dots }
        .background(PaperInk.sheet.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .hidesAppChrome()
        .navigationDestination(item: $route) { route in
            MarketDetailView(event: route.event, initialMarket: route.market, autoOpenOutcome: nil)
        }
        .alert("Couldn’t open that market", isPresented: $couldNotOpen) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check your connection and tap it again.")
        }
        .alert("That market is gone", isPresented: $isGone) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Polymarket has taken it down since this paper was printed.")
        }
        .onChange(of: page) { old, _ in
            guard old != nil else { return }
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
        }
    }

    @ViewBuilder
    private func content(_ page: DailyPaper.Page) -> some View {
        let number = (paper.pages.firstIndex(of: page) ?? 0) + 1
        switch page {
        case .front: PaperFront(paper: paper, open: open) { turn(to: $0) }
        case .markets: PaperMarkets(paper: paper, number: number, open: open)
        case .new: PaperNew(paper: paper, number: number, open: open)
        case .sport: PaperSport(paper: paper, number: number, open: open)
        case .corrections: PaperCorrections(paper: paper, number: number, open: open)
        case .tomorrow: PaperTomorrow(paper: paper, open: open)
        }
    }

    private func turn(to page: DailyPaper.Page) {
        withAnimation(reduceMotion ? nil : Motion.standard) { self.page = page }
    }

    private func open(_ link: DailyPaper.Link) {
        guard opening == nil else { return }
        opening = link.eventId
        Haptics.selection(enabled: environment.settings.hapticsEnabled)
        Task {
            defer { opening = nil }
            do {
                if let event = try await environment.gamma.event(id: link.eventId) {
                    route = MarketRoute(event: event, market: nil)
                } else {
                    // Taken down since the paper was printed.
                    isGone = true
                }
            } catch is CancellationError {
            } catch {
                couldNotOpen = true
            }
        }
    }

    /// Where you are in the paper, and a spinner while a story opens.
    private var dots: some View {
        HStack(spacing: Layout.Space.s) {
            ForEach(paper.pages, id: \.self) { item in
                Capsule()
                    .fill(item == page ? Brand.ink : Brand.hairline)
                    .frame(width: item == page ? 20 : 6, height: 6)
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .trailing) {
            if opening != nil { ProgressView().controlSize(.small).padding(.trailing, Layout.gutter) }
        }
        .padding(.vertical, Layout.Space.m)
        .background(PaperInk.sheet)
        .animation(reduceMotion ? nil : Motion.quick, value: page)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page")
        .accessibilityValue("\((paper.pages.firstIndex { $0 == page } ?? 0) + 1) of \(paper.pages.count), "
                            + PaperWords.title(page ?? .front))
        .accessibilityAdjustableAction { direction in
            guard let index = paper.pages.firstIndex(where: { $0 == page }) else { return }
            let next = direction == .increment ? index + 1 : index - 1
            if paper.pages.indices.contains(next) { turn(to: paper.pages[next]) }
        }
    }
}
