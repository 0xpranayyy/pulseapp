import SwiftUI
import PulseCore

/// Goals and stickers: your streak, how your calls are going, the goals
/// still ahead, and the Pip stickers they unlock.
///
/// Every goal is about calling, being right, learning or staying safe.
/// None counts money, trades or volume.
struct GoalsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var opening: PipSticker?
    @State private var showsRecap = false
    @State private var focused: PipSticker?

    private var store: CallJournalStore { environment.calls }
    private var goals: [Goal] {
        store.goals(starred: environment.watchlist.count, faceID: environment.settings.confirmTradesWithFaceID)
    }
    private var unopened: [PipSticker] {
        store.unopened(starred: environment.watchlist.count, faceID: environment.settings.confirmTradesWithFaceID)
    }
    private var year: Int { Calendar.current.component(.year, from: Date()) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.xxl) {
                hero
                stats
                if let next = unopened.first { unopenedBanner(next) }
                goalList
                album
                if let recap = Recap.make(journal: store.journal, year: year), recap.calls >= 3 {
                    recapCard(recap)
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.m)
            .padding(.bottom, Layout.Space.xxxl)
        }
        .background(Brand.canvas.ignoresSafeArea())
        .navigationTitle("Goals")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $opening) { sticker in
            StickerUnlockView(sticker: sticker) {
                store.markOpened(sticker)
                opening = nil
            }
        }
        .fullScreenCover(isPresented: $showsRecap) {
            RecapView(year: year) { showsRecap = false }
        }
        .sheet(item: $focused) { sticker in
            StickerDetail(sticker: sticker, goal: goals.first { $0.sticker == sticker })
                .presentationDetents([.medium])
                .presentationBackground(Brand.canvas)
        }
        .task { await store.resolvePending() }
    }

    // MARK: Hero

    private var hero: some View {
        let streak = store.streak
        return HStack(alignment: .bottom, spacing: Layout.Space.l) {
            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                Text("\(streak)")
                    .font(BrandFont.display(.semibold, size: 88, relativeTo: .largeTitle).monospacedDigit())
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.numericText(value: Double(streak)))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(streak == 1 ? "day streak" : "day streak")
                    .font(Typography.bodyMedium)
                    .foregroundStyle(Brand.inkSecondary)
                Text(streak == 0 ? "Make today’s call on Home to start one."
                     : store.todaysEntry == nil ? "Call today to keep it going." : "Called today. See you tomorrow.")
                    .font(Typography.caption)
                    .foregroundStyle(store.todaysEntry == nil && streak > 0 ? Brand.markLilac : Brand.inkTertiary)
            }
            Spacer(minLength: 0)
            if environment.settings.showsPip {
                PipStage(pose: streak >= 7 ? .trophy : store.todaysEntry == nil ? .idle : .hello, size: 150)
                    .frame(width: 130, height: 130)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var stats: some View {
        let journal = store.journal
        let columns = Array(repeating: GridItem(.flexible(), spacing: Layout.Space.s), count: typeSize.isAccessibilitySize ? 2 : 4)
        return LazyVGrid(columns: columns, spacing: Layout.Space.s) {
            stat("\(journal.entries.count)", "Calls")
            stat("\(journal.rightCount)", "Right")
            stat(journal.accuracy.map { "\(Int(($0 * 100).rounded()))%" } ?? "–", "Accuracy")
            stat("\(journal.bestStreak())", "Best streak")
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xxs) {
            Text(value)
                .font(Typography.probability)
                .foregroundStyle(Brand.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Layout.Space.m)
        .background(RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous).fill(Brand.card))
        .accessibilityElement(children: .combine)
    }

    // MARK: Unopened

    private func unopenedBanner(_ sticker: PipSticker) -> some View {
        Button { opening = sticker } label: {
            HStack(spacing: Layout.Space.m) {
                FoilPack(width: 44, compact: true)
                    .frame(width: 44, height: 58)
                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text(unopened.count == 1 ? "A new sticker is waiting" : "\(unopened.count) new stickers are waiting")
                        .font(Typography.title3)
                        .foregroundStyle(Brand.ink)
                    Text("Tear it open")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.lilacLine)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.inkTertiary)
            }
            .padding(Layout.Space.l)
            .background(
                RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                    .fill(Brand.markLilac.opacity(0.14))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    // MARK: Goals

    private var goalList: some View {
        // Unfinished goals first, closest to done at the top; finished ones
        // follow so the list always opens on what's next.
        let ordered = goals.filter { !$0.isDone }.sorted { $0.fraction > $1.fraction } + goals.filter(\.isDone)
        return VStack(alignment: .leading, spacing: Layout.Space.m) {
            Text("Goals")
                .font(Typography.title2)
                .foregroundStyle(Brand.ink)
            VStack(spacing: 0) {
                ForEach(Array(ordered.prefix(6).enumerated()), id: \.element.id) { index, goal in
                    if index > 0 { Divider().overlay(Brand.hairline) }
                    GoalRow(goal: goal)
                }
            }
        }
    }

    // MARK: Album

    private var album: some View {
        let unlocked = Set(goals.filter(\.isDone).map(\.sticker))
        let columns = Array(repeating: GridItem(.flexible(), spacing: Layout.Space.m), count: 4)
        return VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Stickers")
                    .font(Typography.title2)
                    .foregroundStyle(Brand.ink)
                Spacer()
                Text("\(unlocked.count) of \(PipSticker.allCases.count)")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
            }
            LazyVGrid(columns: columns, spacing: Layout.Space.l) {
                ForEach(Array(PipSticker.allCases.enumerated()), id: \.element) { index, sticker in
                    let has = unlocked.contains(sticker)
                    let waiting = has && !store.seenStickers.contains(sticker)
                    Button {
                        if waiting { opening = sticker } else { focused = sticker }
                    } label: {
                        ZStack {
                            if waiting {
                                FoilPack(width: 48, compact: true)
                                    .frame(width: 48, height: 64)
                            } else {
                                PipStickerImage(sticker: sticker, size: 72, locked: !has)
                                    .rotationEffect(.degrees(has ? [-6, 4, -3, 7][index % 4] : 0))
                                if !has {
                                    Image(systemName: "lock.fill")
                                        .font(.caption2)
                                        .foregroundStyle(Brand.inkTertiary)
                                }
                            }
                        }
                        .frame(height: 80)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(has ? sticker.name : "\(sticker.name), locked")
                }
            }
        }
    }

    // MARK: Recap

    private func recapCard(_ recap: Recap) -> some View {
        Button { showsRecap = true } label: {
            HStack(spacing: Layout.Space.m) {
                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text("Your \(String(recap.year))")
                        .font(Typography.title2)
                        .foregroundStyle(Brand.ink)
                    Text("\(recap.calls) calls · \(recap.title)")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.footnote)
                    .foregroundStyle(Brand.onAccent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Brand.markLilac))
            }
            .padding(Layout.Space.l)
            .background(RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous).fill(Brand.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Play your \(String(recap.year)) recap")
    }
}

/// One goal: a ring showing how close it is, and the sticker it unlocks.
private struct GoalRow: View {
    let goal: Goal

    var body: some View {
        HStack(spacing: Layout.Space.m) {
            ZStack {
                Circle().stroke(Brand.hairline, lineWidth: 3)
                Circle()
                    .trim(from: 0, to: goal.fraction)
                    .stroke(Brand.markLilac, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if goal.isDone {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Brand.markLilac)
                }
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text(goal.title)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(goal.isDone ? Brand.inkSecondary : Brand.ink)
                Text(goal.progressText)
                    .font(Typography.caption)
                    .foregroundStyle(goal.isDone ? Brand.markLilac : Brand.inkTertiary)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            PipStickerImage(sticker: goal.sticker, size: 40, locked: !goal.isDone)
                .rotationEffect(.degrees(6))
        }
        .padding(.vertical, Layout.Space.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(goal.title). \(goal.progressText). Unlocks the \(goal.sticker.name) sticker.")
    }
}

/// A sticker up close, to share once it's yours.
private struct StickerDetail: View {
    let sticker: PipSticker
    let goal: Goal?

    var body: some View {
        let has = goal?.isDone ?? false
        VStack(spacing: Layout.Space.l) {
            PipStickerImage(sticker: sticker, size: 170, locked: !has)
                .rotationEffect(.degrees(has ? -4 : 0))
                .padding(.top, Layout.Space.xl)
            VStack(spacing: Layout.Space.xs) {
                Text(sticker.name)
                    .font(Typography.title2)
                    .foregroundStyle(Brand.ink)
                if let goal {
                    Text(has ? "Unlocked: \(goal.title.lowercased())" : "\(goal.title) to unlock")
                        .font(Typography.footnote)
                        .foregroundStyle(Brand.inkSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            if has {
                let image = Image("Pip/sticker-\(sticker.rawValue)")
                ShareLink(item: image, preview: SharePreview("Pip · \(sticker.name)", image: image)) {
                    Label("Share sticker", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.primary)
                .padding(.horizontal, Layout.gutter)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }
}
