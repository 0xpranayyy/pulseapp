import SwiftUI
import PulseCore

/// You and your friends: the score with each, and every pick between you.
struct FriendsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppEnvironment.self) private var environment
    @State private var result: SidePick?

    private var store: FriendSidesStore { environment.sides }

    var body: some View {
        ScrollView {
            if store.journal.picks.isEmpty {
                empty
            } else {
                LazyVStack(alignment: .leading, spacing: Layout.Space.xxl) {
                    ForEach(store.journal.friends) { friend(score: $0) }
                    if !store.journal.waiting.isEmpty { waiting }
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.l)
                .padding(.bottom, Layout.Space.xxxl)
            }
        }
        .background(Brand.canvas.ignoresSafeArea())
        .navigationTitle("You and friends")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.resolvePending()
            #if DEBUG
            if ScreenshotRoute.is("side-result") || ScreenshotRoute.is("side-lost") {
                let wanted: CallResult = ScreenshotRoute.is("side-lost") ? .wrong : .right
                try? await Task.sleep(for: .seconds(1))
                result = store.journal.picks.first { $0.result == wanted }
            }
            #endif
        }
        .onDisappear { store.markSeen() }
        .fullScreenCover(item: $result) { SideResultView(pick: $0) }
    }

    private var empty: some View {
        VStack(spacing: Layout.Space.m) {
            PipView(pose: .hello, size: 150)
            Text("Take sides with a friend")
                .font(Typography.title2)
                .tracking(Typography.displayTracking)
                .foregroundStyle(Brand.ink)
            Text("Open any market, tap More, then Take sides with a friend. You say one thing, they say the other, and the score is kept here.")
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 320)
        .padding(.top, Layout.Space.xxxl)
        .padding(.horizontal, Layout.gutter)
        .frame(maxWidth: .infinity)
    }

    private func friend(score: FriendScore) -> some View {
        let picks = store.journal.picks.filter { $0.friend.map { store.journal.score(with: $0).id } == score.id }
        return VStack(alignment: .leading, spacing: Layout.Space.l) {
            HStack(spacing: Layout.Space.m) {
                PatternAvatar(style: .make(seed: score.name, variant: 0), size: 44)
                Text("You and \(score.name)")
                    .font(Typography.title)
                    .tracking(Typography.displayTracking)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: Layout.Space.s)
                Text("\(score.you)–\(score.them)")
                    .font(Typography.title.monospacedDigit())
                    .foregroundStyle(Brand.ink)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("You and \(score.name), \(score.you) to \(score.them)")
            FriendScoreBar(score: score)
            VStack(spacing: 0) {
                ForEach(picks) { pick in
                    row(pick)
                    if pick.id != picks.last?.id { line }
                }
            }
        }
    }

    private var line: some View { Rectangle().fill(Brand.hairline.opacity(0.7)).frame(height: 0.5) }

    private func row(_ pick: SidePick) -> some View {
        Button { if pick.result != nil { result = pick } } label: {
            HStack(alignment: .top, spacing: Layout.Space.m) {
                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text(pick.title)
                        .font(Typography.bodyMedium)
                        .foregroundStyle(Brand.ink)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .multilineTextAlignment(.leading)
                    Text("You say \(pick.mine)")
                        .font(Typography.subheadline)
                        .foregroundStyle(Brand.inkSecondary)
                }
                Spacer(minLength: Layout.Space.s)
                Text(state(pick))
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(pick.result == .right ? Brand.yesInk : Brand.inkSecondary)
                    .lineLimit(1)
            }
            .padding(.vertical, Layout.Space.m)
            .frame(minHeight: Layout.Size.minimumTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(pick.result == nil)
        .contextMenu { deleteButton(pick) }
        .accessibilityAction(named: "Delete") { store.remove(pick) }
    }

    private func state(_ pick: SidePick) -> String {
        switch pick.result {
        case .right: "You"
        case .wrong: pick.friend ?? "Them"
        case .void: "No winner"
        case nil: "Open"
        }
    }

    private var waiting: some View {
        let picks = store.journal.waiting
        return VStack(alignment: .leading, spacing: Layout.Space.s) {
            Text("Waiting for an answer")
                .font(Typography.headline)
                .foregroundStyle(Brand.ink)
            VStack(spacing: 0) {
                ForEach(picks) { pick in
                    HStack(spacing: Layout.Space.m) {
                        VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                            Text(pick.title)
                                .font(Typography.bodyMedium)
                                .foregroundStyle(Brand.ink)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            Text("You say \(pick.mine)")
                                .font(Typography.subheadline)
                                .foregroundStyle(Brand.inkSecondary)
                        }
                        Spacer(minLength: Layout.Space.s)
                        if let name = store.cleanName,
                           let link = SideLink(eventId: pick.eventId, marketId: pick.marketId, side: pick.side, name: name, key: pick.key) {
                            ShareLink(item: link.url, message: Text(SideWords.invite(mine: pick.mine, title: pick.title))) {
                                Text("Send again")
                            }
                            .buttonStyle(.text)
                        }
                    }
                    .padding(.vertical, Layout.Space.m)
                    .contentShape(Rectangle())
                    .contextMenu { deleteButton(pick) }
                    .accessibilityAction(named: "Delete") { store.remove(pick) }
                    if pick.id != picks.last?.id { line }
                }
            }
        }
    }

    private func deleteButton(_ pick: SidePick) -> some View {
        Button("Delete pick", systemImage: "trash", role: .destructive) {
            withAnimation(Motion.standard) { store.remove(pick) }
        }
    }
}

/// How a pick ended: who called it, and the score between you now.
struct SideResultView: View {
    let pick: SidePick

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tone: Color?
    @State private var landed = false

    private var score: FriendScore { environment.sides.journal.score(with: pick.friend ?? "") }
    private var ground: Color {
        tone ?? Color(hex: pick.result == .right ? MatchTones.house : MatchTones.slate)
    }

    var body: some View {
        let words = SideWords.outcome(pick)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Layout.Space.l) {
                Spacer(minLength: Layout.Space.xxl)
                Text(pick.title)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(.white.opacity(0.84))
                    .lineLimit(3)
                Text("\(words.headline)\n\(words.line)")
                    .font(BrandFont.display(.semibold, size: 52, relativeTo: .largeTitle))
                    .tracking(-1.6)
                    .foregroundStyle(.white)
                    .lineLimit(6)
                    .minimumScaleFactor(0.5)
                    .offset(y: landed || reduceMotion ? 0 : 18)
                    .opacity(landed ? 1 : 0)
                Spacer(minLength: Layout.Space.xl)
            }
            .padding(.horizontal, Layout.gutter)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                UnevenRoundedRectangle(bottomLeadingRadius: Layout.Radius.xlarge, bottomTrailingRadius: Layout.Radius.xlarge, style: .continuous)
                    .fill(ground)
                    .ignoresSafeArea(edges: .top)
            }
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                Text("You and \(score.name)")
                    .font(Typography.bodyMedium)
                    .foregroundStyle(Brand.ink)
                HStack(spacing: Layout.Space.l) {
                    tally(score.you, "You", .leading)
                    FriendScoreBar(score: score)
                    tally(score.them, score.name, .trailing)
                }
                if let words = SideWords.result(pick, score: score) {
                    ShareLink(item: words) { Text("Send \(score.name) the result") }
                        .buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent))
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.vertical, Layout.Space.xl)
        }
        .background(CutField.ink.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Close") { dismiss() }
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.xs)
        }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .task {
            withAnimation(Motion.expressive) { landed = true }
            if pick.result == .right { Haptics.celebrate(enabled: environment.settings.hapticsEnabled) }
            // The winner's own colour, when the market is still there to ask.
            guard let result = pick.result, result != .void,
                  let match = try? await environment.sides.match(eventId: pick.eventId, marketId: pick.marketId) else { return }
            withAnimation(Motion.standard) { tone = match.tone(result == .right ? pick.side : pick.side.other) }
        }
    }

    private func tally(_ count: Int, _ name: String, _ edge: HorizontalAlignment) -> some View {
        VStack(alignment: edge, spacing: 0) {
            Text("\(count)")
                .font(Typography.probabilityLarge.monospacedDigit())
                .foregroundStyle(Brand.ink)
            Text(name)
                .font(Typography.subheadline)
                .foregroundStyle(Brand.inkSecondary)
                .lineLimit(1)
        }
        .frame(minWidth: 44, alignment: Alignment(horizontal: edge, vertical: .center))
        .accessibilityElement(children: .combine)
    }
}
