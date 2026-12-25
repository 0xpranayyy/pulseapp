import SwiftUI
import PulseCore

/// Every row is at least a comfortable tap.
private let minimumRow: CGFloat = 44

typealias OpenStory = (DailyPaper.Link) -> Void

private extension View {
    /// Newspaper headline: big, tight, and allowed to take the lines it needs.
    func paperHeadline(_ size: CGFloat = Typography.Size.headline) -> some View {
        font(BrandFont.display(.semibold, size: size, relativeTo: .title))
            .tracking(size * -0.035)
            .foregroundStyle(Brand.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// A row that opens its market.
private struct StoryRow<Content: View>: View {
    let link: DailyPaper.Link
    let open: OpenStory
    @ViewBuilder let content: Content

    var body: some View {
        Button { open(link) } label: {
            VStack(spacing: 0) {
                content
                    .padding(.vertical, Layout.Space.m)
                    .frame(maxWidth: .infinity, minHeight: minimumRow, alignment: .leading)
                PaperRule()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint("Opens the market")
    }
}

// MARK: Front page

struct PaperFront: View {
    let paper: DailyPaper
    let open: OpenStory
    let turn: (DailyPaper.Page) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            VStack(spacing: Layout.Space.s) {
                Text("The Pulse")
                    .font(BrandFont.display(.semibold, size: Typography.Size.figure, relativeTo: .largeTitle))
                    .tracking(-3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                HStack(alignment: .firstTextBaseline) {
                    Text(PaperWords.longDay(paper))
                    Spacer(minLength: Layout.Space.s)
                    Text("Printed \(paper.printedAt.formatted(date: .omitted, time: .shortened))")
                        .foregroundStyle(Brand.inkSecondary)
                }
                .font(Typography.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                PaperRule(heavy: true)
            }
            .foregroundStyle(Brand.ink)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)

            if let lead = paper.lead {
                Button { open(lead.link) } label: {
                    VStack(alignment: .leading, spacing: Layout.Space.m) {
                        Text(lead.headline).paperHeadline()
                        if lead.chart.count > 5 { PaperChart(points: lead.chart, fall: lead.collapse) }
                        Text(lead.summary)
                            .font(Typography.body)
                            .foregroundStyle(Brand.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens the market")
            }

            if !paper.briefs.isEmpty {
                PaperRule()
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: Layout.Space.l) { briefs }
                } else {
                    HStack(alignment: .top, spacing: Layout.Space.l) { briefs }
                }
            }

            let inside = paper.pages.filter { $0 != .front }
            if !inside.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    PaperRule(heavy: true)
                    ForEach(inside, id: \.self) { page in
                        Button { turn(page) } label: {
                            HStack {
                                Text(PaperWords.title(page)).font(Typography.bodyMedium)
                                Spacer()
                                Text("\((paper.pages.firstIndex(of: page) ?? 0) + 1)")
                                    .font(Typography.tabular)
                                    .foregroundStyle(Brand.inkSecondary)
                            }
                            .foregroundStyle(Brand.ink)
                            .frame(minHeight: minimumRow)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                        PaperRule()
                    }
                }
            }
        }
    }

    private var briefs: some View {
        ForEach(paper.briefs.prefix(2)) { brief in
            Button { open(brief.link) } label: {
                VStack(alignment: .leading, spacing: Layout.Space.s) {
                    Text(brief.headline)
                        .font(Typography.title3)
                        .foregroundStyle(Brand.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: Layout.Space.s) {
                        Text(Format.probability(brief.was)).foregroundStyle(Brand.inkSecondary)
                        Image(systemName: "arrow.right").font(Typography.caption).foregroundStyle(Brand.inkSecondary)
                        Text(Format.probability(brief.now)).foregroundStyle(Brand.ink)
                    }
                    .font(Typography.probability)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(brief.headline). From \(Format.probability(brief.was)) to \(Format.probability(brief.now))")
            .accessibilityHint("Opens the market")
        }
    }
}

// MARK: Markets

struct PaperMarkets: View {
    let paper: DailyPaper
    let number: Int
    let open: OpenStory
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.xl) {
            PaperFolio(title: PaperWords.title(.markets), number: number)
            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                Text(Format.compactCurrency(paper.traded))
                    .font(Typography.probabilityHero)
                    .tracking(-3)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("traded in a day in the \(paper.topics) busiest topics")
                    .font(Typography.subheadline)
                    .foregroundStyle(Brand.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            table("Going up", paper.rising)
            table("Going down", paper.falling)
            if !paper.busiest.isEmpty {
                VStack(spacing: 0) {
                    PaperTableHead(title: "Busiest", trailing: "Traded")
                    ForEach(paper.busiest) { item in
                        StoryRow(link: item.link, open: open) {
                            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.m) {
                                Text(item.title)
                                    .font(Typography.subheadline)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: Layout.Space.s)
                                Text(Format.compactCurrency(item.traded)).font(Typography.probabilitySmall)
                            }
                            .foregroundStyle(Brand.ink)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func table(_ title: String, _ moves: [DailyPaper.Move]) -> some View {
        if !moves.isEmpty {
            VStack(spacing: 0) {
                PaperTableHead(title: title, trailing: "Then, now")
                ForEach(moves) { move in
                    StoryRow(link: move.link, open: open) { row(move) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(move.headline). From \(Format.probability(move.was)) to \(Format.probability(move.now)), "
                                            + "\(move.points > 0 ? "up" : "down") \(abs(move.points)) points")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { open(move.link) }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ move: DailyPaper.Move) -> some View {
        let name = Text(move.headline)
            .font(Typography.subheadline)
            .foregroundStyle(Brand.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Layout.Space.xs) { name; numbers(move) }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.s) {
                name
                Spacer(minLength: Layout.Space.s)
                numbers(move)
            }
        }
    }

    private func numbers(_ move: DailyPaper.Move) -> some View {
        let up = move.points > 0
        return HStack(alignment: .firstTextBaseline, spacing: Layout.Space.s) {
            Text(Format.probability(move.was))
                .font(Typography.tabular)
                .foregroundStyle(Brand.inkSecondary)
                .frame(minWidth: 36, alignment: .trailing)
            Text(Format.probability(move.now))
                .font(Typography.probabilitySmall)
                .foregroundStyle(Brand.ink)
                .frame(minWidth: 38, alignment: .trailing)
            HStack(spacing: Layout.Space.xxs) {
                Image(systemName: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                    .imageScale(.small)
                Text("\(abs(move.points))").monospacedDigit()
            }
            .font(Typography.caption)
            .foregroundStyle(up ? Brand.yesInk : Brand.noInk)
            .frame(minWidth: 36, alignment: .trailing)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

// MARK: New

struct PaperNew: View {
    let paper: DailyPaper
    let number: Int
    let open: OpenStory

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            PaperFolio(title: PaperWords.title(.new), number: number)
            if let first = paper.fresh.first {
                Button { open(first.link) } label: { feature(first).contentShape(Rectangle()) }
                    .buttonStyle(PressableStyle())
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Opens the market")
            }
            VStack(spacing: 0) {
                PaperRule()
                ForEach(paper.fresh.dropFirst()) { item in
                    StoryRow(link: item.link, open: open) {
                        HStack(alignment: .center, spacing: Layout.Space.l) {
                            Text(item.question)
                                .font(Typography.body)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: Layout.Space.s)
                            Text(Format.probability(item.chance)).font(Typography.probability).fixedSize()
                        }
                        .foregroundStyle(Brand.ink)
                    }
                }
            }
            Text("\(paper.freshCount) new \(paper.freshCount == 1 ? "topic" : "topics") in two days. "
                 + "Few people have traded them yet, so prices can jump.")
                .font(Typography.footnote)
                .foregroundStyle(Brand.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func feature(_ item: DailyPaper.Fresh) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            Text("Listed \(Format.relative(item.listedAt, now: paper.printedAt).lowercased())")
                .font(Typography.subheadline)
                .foregroundStyle(PaperInk.note)
            Text(item.question).paperHeadline()
            HStack(spacing: Layout.Space.l) {
                Text(Format.probability(item.chance))
                    .font(Typography.probabilityLarge)
                    .foregroundStyle(Brand.ink)
                    .fixedSize()
                GeometryReader { geometry in
                    Capsule().fill(Brand.hairline)
                    Capsule().fill(Brand.lilacLine)
                        .frame(width: max(8, geometry.size.width * item.chance))
                }
                .frame(height: 8)
                .accessibilityHidden(true)
            }
        }
    }
}

// MARK: Sport

struct PaperSport: View {
    let paper: DailyPaper
    let number: Int
    let open: OpenStory

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            PaperFolio(title: PaperWords.title(.sport), number: number)
            if !paper.games.isEmpty {
                Text("The big games").paperHeadline()
                VStack(spacing: 0) {
                    ForEach(paper.games) { game in
                        StoryRow(link: game.link, open: open) { row(game) }
                    }
                }
            }
            if !paper.upsets.isEmpty {
                VStack(spacing: 0) {
                    PaperTableHead(title: "Upsets", trailing: "Chance a day before")
                    ForEach(paper.upsets) { upset in
                        StoryRow(link: upset.link, open: open) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(upset.winner) beat \(upset.loser)").multilineTextAlignment(.leading)
                                Spacer(minLength: Layout.Space.s)
                                Text(Format.probability(upset.underdogChance))
                                    .font(Typography.probabilitySmall)
                            }
                            .font(Typography.subheadline)
                            .foregroundStyle(Brand.ink)
                        }
                    }
                }
            }
        }
    }

    private func row(_ game: DailyPaper.Game) -> some View {
        let homeLeads = game.homeChance >= game.awayChance
        return VStack(alignment: .leading, spacing: Layout.Space.s) {
            Text(PaperSport.when(game.startsAt, printed: paper.printedAt))
                .font(Typography.caption)
                .foregroundStyle(Brand.inkSecondary)
            HStack(alignment: .firstTextBaseline) {
                Text(game.home).foregroundStyle(homeLeads ? Brand.ink : Brand.inkSecondary)
                Spacer(minLength: Layout.Space.m)
                Text(game.away).foregroundStyle(homeLeads ? Brand.inkSecondary : Brand.ink)
                    .multilineTextAlignment(.trailing)
            }
            .font(Typography.bodyMedium)
            GeometryReader { geometry in
                let gaps: CGFloat = game.drawChance == nil ? 3 : 6
                let width = max(0, geometry.size.width - gaps)
                let total = max(0.01, game.homeChance + game.awayChance + (game.drawChance ?? 0))
                HStack(spacing: 3) {
                    Rectangle().fill(Brand.ink).frame(width: width * game.homeChance / total)
                    if let draw = game.drawChance {
                        Rectangle().fill(Brand.hairline).frame(width: width * draw / total)
                    }
                    Rectangle().fill(Brand.markLilac)
                }
            }
            .frame(height: 8)
            .clipShape(Capsule())
            .accessibilityHidden(true)
            HStack {
                Text(Format.probability(game.homeChance))
                if let draw = game.drawChance {
                    Spacer()
                    Text("Draw \(Format.probability(draw))")
                }
                Spacer()
                // With no draw the two always total 100%.
                Text(game.drawChance == nil ? Format.complementProbability(game.homeChance)
                                            : Format.probability(game.awayChance))
            }
            .font(Typography.tabular)
            .foregroundStyle(Brand.inkSecondary)
        }
    }

    static func when(_ date: Date, printed: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDate(date, inSameDayAs: printed)
            ? time : "\(date.formatted(.dateTime.weekday(.wide))) \(time)"
    }
}

// MARK: Corrections

struct PaperCorrections: View {
    let paper: DailyPaper
    let number: Int
    let open: OpenStory

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            PaperFolio(title: PaperWords.title(.corrections), number: number)
            Text(paper.misses.isEmpty ? "Every favourite came in" : "What the market got wrong").paperHeadline()
            if !paper.misses.isEmpty {
                VStack(spacing: 0) {
                    PaperRule()
                    ForEach(paper.misses) { miss in
                        StoryRow(link: miss.link, open: open) {
                            HStack(alignment: .center, spacing: Layout.Space.l) {
                                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                                    Text(miss.belief).strikethrough().foregroundStyle(Brand.inkSecondary)
                                    Text(miss.correction).foregroundStyle(Brand.ink)
                                }
                                .font(Typography.body)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: Layout.Space.s)
                                Text(chance(miss))
                                    .font(Typography.probability)
                                    .foregroundStyle(Brand.inkSecondary)
                                    .fixedSize()
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("The market said \(miss.belief), \(chance(miss)). \(miss.correction).")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { open(miss.link) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: Layout.Space.m) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 9, maximum: 9), spacing: 5)], alignment: .leading, spacing: 5) {
                    ForEach(0..<paper.results.count, id: \.self) { index in
                        Circle()
                            .fill(index < paper.favouritesRight ? Brand.lilacLine : Brand.hairline)
                            .frame(width: 9, height: 9)
                    }
                }
                .accessibilityHidden(true)
                Text("\(paper.favouritesRight) of \(paper.results.count) favourites came in.")
                    .font(Typography.title3)
                    .foregroundStyle(Brand.ink)
                Text("The big markets that settled in the last two days, using the odds from a day before each one ended.")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The chance the market gave the line that's struck through.
    private func chance(_ miss: DailyPaper.Result) -> String {
        !miss.isGame && miss.favourite.lowercased() != "yes"
            ? Format.probability(miss.underdogChance) : Format.probability(miss.favouriteChance)
    }
}

// MARK: Tomorrow

/// A front page from the future: choose a date, and the likelier a story,
/// the bigger its headline.
struct PaperTomorrow: View {
    let paper: DailyPaper
    let open: OpenStory
    @Environment(AppEnvironment.self) private var environment
    @State private var day: Date?

    private var days: [Date] { paper.forecastDays }
    private var chosen: Date { day ?? days.first ?? paper.printedAt }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            VStack(spacing: Layout.Space.s) {
                Text("If the market is right")
                    .font(Typography.subheadline)
                    .foregroundStyle(PaperInk.note)
                Text("The Pulse")
                    .font(BrandFont.display(.semibold, size: 48, relativeTo: .largeTitle))
                    .tracking(-2)
                HStack(alignment: .firstTextBaseline) {
                    Text(chosen, format: .dateTime.day().month(.wide).year())
                        .contentTransition(.numericText())
                    Spacer(minLength: Layout.Space.s)
                    Text("A forecast, not the news").foregroundStyle(Brand.inkSecondary)
                }
                .font(Typography.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                PaperRule(heavy: true)
            }
            .foregroundStyle(Brand.ink)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)

            dial

            VStack(alignment: .leading, spacing: Layout.Space.l) {
                ForEach(paper.forecasts(by: chosen)) { story in
                    Button { open(story.link) } label: {
                        VStack(alignment: .leading, spacing: Layout.Space.s) {
                            Text(story.headline).paperHeadline(size(story.chance))
                            Text(Format.probability(story.chance))
                                .font(Typography.subheadlineMedium)
                                .foregroundStyle(PaperInk.note)
                            PaperRule().padding(.top, Layout.Space.s)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Opens the market")
                    .transition(.opacity)
                }
            }
            .animation(Motion.standard, value: chosen)
        }
        .onChange(of: day) { old, _ in
            guard old != nil else { return }
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
        }
    }

    private func size(_ chance: Double) -> CGFloat {
        switch chance {
        case 0.85...: 42
        case 0.7..<0.85: Typography.Size.headline
        case 0.6..<0.7: 26
        default: Typography.Size.heading
        }
    }

    /// One tick for every date a forecast is due. Its own scroll view, so
    /// dragging it turns the date and not the page.
    private var dial: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Layout.Space.s) {
                ForEach(days, id: \.self) { date in
                    let on = date == chosen
                    Button {
                        withAnimation(Motion.quick) { day = date }
                    } label: {
                        VStack(spacing: Layout.Space.s) {
                            Capsule()
                                .fill(on ? PaperInk.note : Brand.hairline)
                                .frame(width: on ? 4 : 2, height: on ? 26 : 16)
                                .frame(height: 26, alignment: .bottom)
                            Text(date, format: .dateTime.day().month(.abbreviated))
                                .font(on ? Typography.captionMedium : Typography.caption)
                                .foregroundStyle(on ? Brand.ink : Brand.inkSecondary)
                            Text(date, format: .dateTime.year())
                                .font(Typography.caption)
                                .foregroundStyle(Brand.inkTertiary)
                        }
                        .fixedSize()
                        .frame(minWidth: 60)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, Layout.gutter)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -Layout.gutter)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}
