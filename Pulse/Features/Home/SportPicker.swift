import SwiftUI
import PulseCore

/// Choosing what to see in sports: a row of sports, and under it the leagues
/// of the one picked, each with its own badge. With no sport picked the
/// second row holds the biggest league of each. Used by Home and Search.
struct SportPicker: View {
    let family: SportFamily?
    let league: SportLeague?
    /// Games on the page; a league playing in them joins the row.
    var games: [Event] = []
    let pick: (SportFamily?, SportLeague?) -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var showsAll = false

    private var store: LeagueStore { environment.leagues }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            sports
            leagues
        }
        .task(id: Lookup(family: family, isReady: !store.catalog.byFamily.isEmpty)) {
            // Keeps asking after a dropped connection. The list arriving
            // starts this task again, past the loop.
            while store.catalog.byFamily.isEmpty {
                store.load()
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
            }
            if family == nil, let code = ScreenshotRoute.sportsPick { return await pickForScreenshot(code) }
            if ScreenshotRoute.is("sports-list") { showsAll = true }
            if let family { await store.check(family) }
            await store.checkSeasonalSports()
        }
        .sheet(isPresented: $showsAll) {
            if let family {
                LeagueList(family: family, selection: league) { choose(family, $0) }
            }
        }
    }

    private func pickForScreenshot(_ code: String) async {
        let leagues = store.catalog.byFamily.values.joined()
        if let league = leagues.first(where: { $0.sport == code }) {
            choose(league.family, league)
        } else if !store.catalog.byFamily.isEmpty {
            choose(SportFamily(rawValue: code) ?? .soccer, nil)
        }
    }

    private struct Lookup: Hashable { let family: SportFamily?; let isReady: Bool }

    private var sports: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Layout.Space.xs) {
                    FilterChip(title: "All sports", isSelected: family == nil) { choose(nil, nil) }
                        .id("all")
                    ForEach(store.sports, id: \.self) { sport in
                        FilterChip(title: sport.title, isSelected: sport == family) { choose(sport, nil) }
                            .id(sport.rawValue)
                    }
                }
            }
            .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
            .scrollClipDisabled()
            // A league picked from the row below can belong to a sport
            // that is off the edge, or that only just joined the row.
            .bringsIntoView(family?.rawValue ?? "all", of: store.sports.count, proxy)
        }
        // The chips carry their own touch margin above and below.
        .padding(.vertical, -Layout.Space.s)
    }

    @ViewBuilder private var leagues: some View {
        if let family {
            let known = store.catalog.leagues(in: family)
            if known.count > 1 {
                if store.checked.contains(family) {
                    let offered = store.catalog.offered(in: family, games: games, closed: store.closed)
                    LeagueRow(leagues: offered, selection: league, pick: { choose(family, $0) },
                              all: offered.count < known.count ? { showsAll = true } : nil)
                } else {
                    LeagueRow.placeholder
                }
            } else if store.catalog.byFamily.isEmpty, !store.hasFailed {
                LeagueRow.placeholder
            }
        } else if !store.catalog.headliners.isEmpty {
            LeagueRow(leagues: store.catalog.headliners, selection: nil, offersNone: false) { league in
                if let league { choose(league.family, league) }
            }
        } else if !store.hasFailed {
            LeagueRow.placeholder
        }
    }

    private func choose(_ family: SportFamily?, _ league: SportLeague?) {
        guard family != self.family || league != self.league else { return }
        Haptics.selection(enabled: environment.settings.hapticsEnabled)
        withAnimation(Motion.quick) { pick(family, league) }
    }
}

/// Keeps the picked chip of a sideways row on screen: at once when the row
/// appears, gliding after that.
private struct ChipFollower: ViewModifier {
    struct Spot: Hashable { let id: String; let count: Int }
    let spot: Spot
    let proxy: ScrollViewProxy
    @State private var settled: String?

    func body(content: Content) -> some View {
        content.task(id: spot) {
            // The chips need a place before the row can scroll to one.
            await Task.yield()
            if settled == nil {
                proxy.scrollTo(spot.id, anchor: .center)
            } else {
                withAnimation(Motion.standard) { proxy.scrollTo(spot.id, anchor: .center) }
            }
            settled = spot.id
        }
    }
}

private extension View {
    func bringsIntoView(_ id: String, of count: Int, _ proxy: ScrollViewProxy) -> some View {
        modifier(ChipFollower(spot: .init(id: id, count: count), proxy: proxy))
    }
}

// MARK: - The row

/// Leagues as badges in a line. The picked one is outlined in ink, so its
/// badge keeps its own colours.
struct LeagueRow: View {
    let leagues: [SportLeague]
    let selection: SportLeague?
    /// Starts with "All", for clearing the league.
    var offersNone = true
    let pick: (SportLeague?) -> Void
    /// Opens the full list, when there is more than the row shows.
    var all: (() -> Void)?

    /// The chip grows with the text; its touch area is never under 44.
    @ScaledMetric(relativeTo: .subheadline) private var chipHeight: CGFloat = 38
    private var height: CGFloat { max(44, chipHeight + 6) }

    /// The picked league is always in the row, even one from the full list.
    private var shown: [SportLeague] {
        guard let selection, !leagues.contains(selection) else { return leagues }
        return [selection] + leagues
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Layout.Space.s) {
                    if offersNone {
                        chip(isSelected: selection == nil) { Text("All") } action: { pick(nil) }
                            .id("all")
                    }
                    ForEach(shown, id: \.sport) { league in
                        chip(isSelected: league == selection) {
                            HStack(spacing: Layout.Space.s) {
                                LeagueIcon(url: league.imageURL, symbol: league.family.symbol, size: 22, plain: true)
                                Text(league.title)
                            }
                        } action: { pick(league) }
                        .id(league.sport)
                    }
                    if let all {
                        chip(isSelected: false) {
                            HStack(spacing: Layout.Space.xs) {
                                Text("All leagues")
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium))
                            }
                        } action: { all() }
                    }
                }
                .frame(height: height)
            }
            .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
            .scrollClipDisabled()
            // The row can open with its league already picked.
            .bringsIntoView(selection?.sport ?? "all", of: shown.count, proxy)
        }
    }

    private func chip(isSelected: Bool, @ViewBuilder label: () -> some View,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label()
                .font(Typography.subheadlineMedium)
                .foregroundStyle(isSelected ? Brand.ink : Brand.inkSecondary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, Layout.Space.m)
                .frame(minWidth: 52)
                .frame(height: chipHeight)
                .background(Capsule().fill(Brand.card))
                .overlay { Capsule().strokeBorder(Brand.ink, lineWidth: 1.5).opacity(isSelected ? 1 : 0) }
                .frame(height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    /// The row's shape while its leagues load, so the list below never moves.
    static var placeholder: some View { LeagueRowPlaceholder() }
}

private struct LeagueRowPlaceholder: View {
    @ScaledMetric(relativeTo: .subheadline) private var chipHeight: CGFloat = 38

    var body: some View {
        HStack(spacing: Layout.Space.s) {
            ForEach([52, 104, 132, 96, 120], id: \.self) { (width: CGFloat) in
                SkeletonBlock(width: width, height: chipHeight, cornerRadius: chipHeight / 2)
            }
        }
        .padding(.horizontal, Layout.gutter)
        .frame(height: max(44, chipHeight + 6))
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .accessibilityHidden(true)
    }
}

// MARK: - Every league

/// All of a sport's leagues, popular ones first, with a search field. A
/// league with nothing open says so before it is tapped.
struct LeagueList: View {
    let family: SportFamily
    let selection: SportLeague?
    let pick: (SportLeague) -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var leagues: [SportLeague] {
        let all = environment.leagues.catalog.leagues(in: family)
        let query = text.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? all : all.filter { $0.title.localizedStandardContains(query) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(leagues, id: \.sport) { league in
                        Button {
                            pick(league)
                            dismiss()
                        } label: { row(league) }
                            .buttonStyle(PressableStyle())
                            .task { await environment.leagues.check(league) }
                    }
                    if leagues.isEmpty {
                        StateView(icon: "magnifyingglass", title: "No league by that name",
                                  message: "Check the spelling, or try its country.")
                            .padding(.top, Layout.Space.xl)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.bottom, Layout.Space.xl)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle("\(family.title) leagues")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "League")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationBackground(Brand.canvas)
        .presentationDragIndicator(.visible)
    }

    private func row(_ league: SportLeague) -> some View {
        let isClosed = league.primaryTagId.map(environment.leagues.closed.contains) ?? false
        return HStack(spacing: Layout.Space.m) {
            LeagueIcon(url: league.imageURL, symbol: family.symbol, size: 28, plain: true)
            Text(league.title)
                .font(Typography.bodyMedium)
                .foregroundStyle(isClosed ? Brand.inkTertiary : Brand.ink)
                .multilineTextAlignment(.leading)
                .padding(.vertical, Layout.Space.s)
            Spacer(minLength: Layout.Space.s)
            if league == selection {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Brand.ink)
            } else if isClosed {
                Text("Nothing open")
                    .font(Typography.subheadline)
                    .foregroundStyle(Brand.inkTertiary)
            }
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(league == selection ? [.isSelected] : [])
    }
}
