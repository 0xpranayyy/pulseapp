import SwiftUI
import PulseCore

/// Building a combo: pick from every market Polymarket takes, see what it
/// pays as you go, then buy it at a live price.
struct ComboFlow: View {
    /// Where to open.
    enum Start: String, Identifiable { case pick, review; var id: String { rawValue } }
    enum Step: Hashable { case game(Event), review }

    let start: Start

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step] = []
    @State private var feed: ComboFeedModel?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let feed {
                    ComboPickView(model: feed) { path.append(.game($0)) } next: { path.append(.review) }
                } else {
                    Color.clear
                }
            }
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle("Build a combo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .game(let event): ComboGameView(event: event) { path.append(.review) }
                case .review: ComboReviewView { dismiss() }
                }
            }
        }
        .overlay { ComboFlightLayer(place: .builder) }
        .comboConflicts(.builder)
        .onAppear {
            guard feed == nil else { return }
            feed = ComboFeedModel(gamma: environment.gamma, clob: environment.clob)
            if start == .review { path = [.review] }
        }
        .task { await environment.session.refreshRegion() }
        .task {
            // The picks follow the order book while the flow is open.
            while !Task.isCancelled {
                await environment.comboDraft.refreshPrices(clob: environment.clob)
                try? await Task.sleep(for: .seconds(8))
            }
        }
        #if DEBUG
        .onChange(of: feed?.state == .loaded) { _, ready in if ready { stage() } }
        #endif
    }

    #if DEBUG
    /// Screenshots only: real picks from the games on now.
    private func stage() {
        let store = environment.comboDraft
        guard ScreenshotRoute.opensCombo, store.draft.legs.isEmpty, let feed else { return }
        let games = feed.live + feed.upcoming
        for (index, game) in games.prefix(8).enumerated() where store.draft.legs.count < 3 {
            let offer = index == 1 ? game.total ?? game.winner : game.winner
            guard let offer, let best = offer.legs.max(by: { $0.chance < $1.chance }), best.chance < 0.95 else { continue }
            store.tap(best, in: ComboLadder(id: offer.id, title: "Winner", offers: [offer]), at: .builder, haptics: false)
        }
        let widest = games.max { $0.count < $1.count }
        switch ScreenshotRoute.current {
        case "combo-review", "combo-done", "combo-failed", "combo-moved": path = [.review]
        case "combo-game", "combo-props": if let widest { path = [.game(widest.event)] }
        case "combo-world": feed.topic = .world
        case "combo-conflict":
            // The other side of the first pick.
            if let first = store.draft.legs.first, let other = store.ladders[first.id]?.offers.first?.legs.first(where: { $0.id != first.id }) {
                store.tap(other, in: nil, at: .builder, haptics: false)
            }
        default: break
        }
    }
    #endif
}

// MARK: - Picking

struct ComboPickView: View {
    let model: ComboFeedModel
    let open: (Event) -> Void
    let next: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var text = ""

    var body: some View {
        Group {
            if text.isEmpty { list } else { found }
        }
        .safeAreaBar(edge: .top) { if text.isEmpty { Observing { tabs } } }
        .safeAreaBar(edge: .bottom) { Observing { bar } }
        .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Team, player or question")
        .task(id: text) { await model.search(text) }
    }

    private var list: some View {
        TopicPage(model: model, reloadTicks: 6, emptyTitle: "Nothing to combine right now",
                  emptyMessage: "Games show here two days before they start.") {
            let live = model.shown(model.live), soon = model.shown(model.upcoming)
            if !live.isEmpty { section("Live now", live) }
            ForEach(days(soon), id: \.title) { section($0.title, $0.games) }
            if model.topic == .world || model.topic == .all, !model.world.isEmpty {
                section("World", model.topic == .all ? Array(model.world.prefix(4)) : model.world)
            }
        }
    }

    @ViewBuilder private var tabs: some View {
        let topics = model.topics
        if topics.count > 2 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Layout.Space.xs) {
                    ForEach(topics, id: \.self) { topic in
                        FilterChip(title: topic.title, isSelected: model.topic == topic) {
                            Haptics.selection(enabled: environment.settings.hapticsEnabled)
                            withAnimation(Motion.quick) { model.topic = topic }
                        }
                    }
                }
            }
            .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
            .padding(.vertical, Layout.Space.s)
        }
    }

    @ViewBuilder private var found: some View {
        let term = text.trimmingCharacters(in: .whitespaces)
        ScrollView {
            if !model.results.isEmpty {
                section(nil, model.results).padding(.vertical, Layout.Space.l)
            } else if term.count > 1, model.searched == term {
                StateView(icon: "magnifyingglass", title: "Nothing for “\(term)”",
                          message: "No market on this goes in combos right now.", mood: .hmm)
                    .padding(.top, Layout.Space.xxl)
                    .frame(maxWidth: .infinity)
            } else if term.count > 1 {
                TopicSkeleton().padding(.top, Layout.Space.l)
            }
        }
        .scrollDismissesKeyboard(.immediately)
    }

    @ViewBuilder private var bar: some View {
        let count = environment.comboDraft.draft.legs.count
        Group {
            if count > 0 {
                ComboBar(place: .builder, next: next)
                    .padding(.horizontal, Layout.Space.l)
                    .padding(.bottom, Layout.Space.s)
                    .frame(maxWidth: 560)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.standard, value: count == 0)
    }

    private func days(_ games: [ComboGame]) -> [(title: String, games: [ComboGame])] {
        var order: [String] = [], found: [String: [ComboGame]] = [:]
        for game in games.sorted(by: { ($0.event.gameStart ?? .distantFuture) < ($1.event.gameStart ?? .distantFuture) }) {
            let day = game.event.gameStart.map(MatchFace.day) ?? "Soon"
            if found[day] == nil { order.append(day) }
            found[day, default: []].append(game)
        }
        return order.map { ($0, found[$0] ?? []) }
    }

    private func section(_ title: String?, _ games: [ComboGame]) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            if let title { TopicHeading(title: title) }
            LazyVStack(spacing: Layout.Space.xl) {
                ForEach(games) { game in ComboGameRow(game: game) { open(game.event) } }
            }
            .padding(.horizontal, Layout.gutter)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }
}

/// One game or question: who wins as wide as their chances, the main
/// spread and total under it, and the way to everything else.
struct ComboGameRow: View {
    let game: ComboGame
    let open: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dynamicTypeSize) private var typeSize

    private var shown: Int {
        (game.winner == nil ? 0 : 1) + (game.spread == nil ? 0 : 1) + (game.total == nil ? 0 : 1) + game.answers.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.xs) {
            HStack(spacing: Layout.Space.m) {
                Text(caption)
                    .font(game.winner == nil ? Typography.bodyMedium : Typography.footnote.monospacedDigit())
                    .foregroundStyle(game.winner == nil ? Brand.ink : Brand.inkSecondary)
                    .lineLimit(game.winner == nil || typeSize.isAccessibilitySize ? 2 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if game.count > shown {
                    Button(action: open) {
                        HStack(spacing: Layout.Space.xxs) {
                            Text("\(game.count - shown) more")
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                        }
                        .font(Typography.footnote.monospacedDigit())
                        .foregroundStyle(Brand.inkSecondary)
                        .frame(minHeight: Layout.Size.minimumTapTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(game.count - shown) more for \(game.event.displayTitle)")
                }
            }
            .frame(minHeight: 32)
            if let winner = game.winner {
                ComboSides(offer: winner, ladder: ComboLadder(id: winner.id, title: "Winner", offers: [winner]),
                           place: .builder, byChance: true)
            }
            if game.spread != nil || game.total != nil {
                let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Layout.Space.s))
                    : AnyLayout(HStackLayout(spacing: Layout.Space.s))
                row {
                    if let spread = game.spread { small(ordered(spread), "Spread") }
                    if let total = game.total { small(total, "Total") }
                }
            }
            ForEach(game.answers) { answer in
                // A question on its own already says it above.
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    if game.answers.count > 1 || answer.title != game.event.displayTitle {
                        Text(answer.title)
                            .font(Typography.subheadlineMedium)
                            .foregroundStyle(Brand.inkSecondary)
                            .lineLimit(2)
                    }
                    ForEach(answer.offers.prefix(1)) { ComboSides(offer: $0, ladder: answer, place: .builder) }
                }
            }
        }
    }

    private func small(_ offer: ComboOffer, _ title: String) -> some View {
        ComboSides(offer: offer, ladder: ComboLadder(id: offer.id, title: title, offers: [offer]), place: .builder, look: .small,
                   label: { side in
                       guard let line = offer.line, title == "Total" else {
                           // Under its own team, so the number is enough for a long name.
                           return side.label.count <= 12 ? side.label : String(side.label.split(separator: " ").last ?? "")
                       }
                       return "\(side.label) \(ComboLadderRow.plain(line))"
                   })
    }

    /// The same way round as the teams above.
    private func ordered(_ spread: ComboOffer) -> ComboOffer {
        guard let first = game.winner?.sides.first?.label, spread.sides.count == 2,
              spread.sides[1].label.hasPrefix(first) else { return spread }
        var copy = spread
        copy.sides.reverse()
        return copy
    }

    private var caption: String {
        guard game.winner != nil, let face = MatchFace(event: game.event) else { return game.event.displayTitle }
        let league = environment.leagues.short(face)
        return [league, face.isLive ? "Live" : nil, face.headline, face.isLive ? face.caption : nil]
            .compactMap(\.self).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            .joined(separator: " · ")
    }
}

// MARK: - One game, everything in it

struct ComboGameView: View {
    let event: Event
    let next: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var model: ComboGameModel?

    var body: some View {
        ScrollView {
            if let model { Observing { content(model) } }
        }
        .background(Brand.canvas.ignoresSafeArea())
        .navigationTitle(event.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaBar(edge: .top) { if let model { Observing { tabs(model) } } }
        .safeAreaBar(edge: .bottom) {
            Observing {
                if !environment.comboDraft.draft.legs.isEmpty {
                    ComboBar(place: .builder, next: next)
                        .padding(.horizontal, Layout.Space.l)
                        .padding(.bottom, Layout.Space.s)
                        .frame(maxWidth: 560)
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        .task {
            let made = model ?? ComboGameModel(event: event, gamma: environment.gamma, clob: environment.clob)
            model = made
            #if DEBUG
            if ScreenshotRoute.is("combo-props") { made.section = "points" }
            #endif
            await made.run()
        }
    }

    @ViewBuilder private func tabs(_ model: ComboGameModel) -> some View {
        if model.sections.count > 1 {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Layout.Space.xs) {
                        ForEach(model.sections) { section in
                            FilterChip(title: section.title, isSelected: section.id == model.current?.id) {
                                Haptics.selection(enabled: environment.settings.hapticsEnabled)
                                withAnimation(Motion.quick) {
                                    model.section = section.id
                                    reader.scrollTo(section.id, anchor: .center)
                                }
                                Task { await model.refreshPrices() }
                            }
                            .id(section.id)
                        }
                    }
                }
                .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
                .padding(.vertical, Layout.Space.s)
            }
        }
    }

    @ViewBuilder private func content(_ model: ComboGameModel) -> some View {
        if let section = model.current {
            LazyVStack(alignment: .leading, spacing: Layout.Space.l) {
                ForEach(section.ladders) { ladder in
                    if ladder.id != section.ladders.first?.id { DottedRule() }
                    ComboLadderRow(ladder: ladder, place: .builder, isOpen: section.id == "game")
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.vertical, Layout.Space.l)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .id(section.id)
            .transition(.opacity)
        } else if model.isLoading {
            TopicSkeleton().padding(.top, Layout.Space.l)
        } else {
            StateView(icon: "tray", title: "Nothing to combine here", message: "These markets have closed.", mood: .zzz)
                .padding(.top, Layout.Space.xxl)
                .frame(maxWidth: .infinity)
        }
    }
}
