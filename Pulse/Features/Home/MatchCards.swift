import SwiftUI
import PulseCore

// The cut card: a match painted in its two teams' colours and split where
// the market prices them, the way the Pulse mark is. In a match that can
// end level the grey band between them is the draw, as wide as its chance.

// MARK: - The cut

/// Two colours meeting at the odds, with the ink of the mark between them.
/// The split glides when a price moves.
struct CutField: View {
    let first: Color
    let second: Color
    let firstChance: Double
    let secondChance: Double
    var drawChance: Double = 0
    var gap: CGFloat = 6

    /// The same near-black in light and dark: it is part of the card.
    static let ink = Color(hex: "0B0B0D")
    /// The draw. Lifted off the ink, so the card stays one card on a black page.
    static let draw = Color(hex: "212127")

    var body: some View {
        GeometryReader { geo in
            let total = max(firstChance + secondChance + drawChance, 0.001)
            let width = geo.size.width
            HStack(spacing: 0) {
                Rectangle().fill(first)
                    .frame(width: max(3, width * firstChance / total - gap / 2))
                if drawChance > 0 {
                    Rectangle().fill(Self.draw).padding(.horizontal, gap)
                } else {
                    Spacer(minLength: gap)
                }
                Rectangle().fill(second)
                    .frame(width: max(3, width * secondChance / total - gap / 2))
            }
            .animation(Motion.value, value: firstChance)
            .animation(Motion.value, value: secondChance)
        }
        .background(Self.ink)
        .accessibilityHidden(true)
    }
}

// MARK: - What a card says

/// A match reduced to what its card shows, worked out once per value.
struct MatchFace {
    struct Side {
        let name: String
        let logo: URL?
        let probability: Double
    }

    let first: Side
    let second: Side
    let draw: Double?
    let firstTone: Color
    let secondTone: Color
    private let tones: (first: String, second: String)
    let isLive: Bool
    /// The score, or the time it starts.
    let headline: String
    /// "Map 2 of 3", "Half time", "Tomorrow".
    let caption: String
    let family: SportFamily?
    let leagueCode: String?

    init?(event: Event) {
        let sides = event.gameSides
        let teams = sides.filter { $0.kind != .draw }
        guard teams.count == 2 else { return nil }
        first = Side(name: teams[0].label, logo: teams[0].team?.logoURL, probability: teams[0].probability)
        second = Side(name: teams[1].label, logo: teams[1].team?.logoURL, probability: teams[1].probability)
        draw = sides.first { $0.kind == .draw }?.probability
        let tones = MatchTones.pair(teams[0].team?.color, teams[1].team?.color)
        self.tones = (tones.first, tones.second)
        firstTone = Color(hex: tones.first)
        secondTone = Color(hex: tones.second)
        isLive = event.isLiveGame
        family = event.sportFamily.flatMap { $0 == .other ? nil : $0 }
        leagueCode = event.leagueCode
        if isLive {
            headline = event.matchScore ?? "Live"
            caption = event.liveStatus ?? (event.matchScore == nil ? "In play" : "Live")
        } else if let start = event.gameStart {
            headline = start.formatted(date: .omitted, time: .shortened)
            caption = Self.day(start)
        } else {
            headline = "Soon"
            caption = "Time to come"
        }
    }

    static func day(_ start: Date) -> String {
        switch MatchDay(start) {
        case .today: "Today"
        case .tonight: "Tonight"
        case .tomorrow: "Tomorrow"
        case .later: start.formatted(.dateTime.weekday(.wide))
        }
    }

    /// Two sides read as a pair that adds up to 100%; with a draw, each is
    /// its own price.
    func odds(_ format: OddsFormat) -> (first: String, second: String) {
        guard draw == nil, format == .percent else {
            return (format.format(first.probability), format.format(second.probability))
        }
        return (Format.probability(first.probability), Format.complementProbability(first.probability))
    }

    func share(_ side: Side) -> Double {
        side.probability / max(first.probability + second.probability + (draw ?? 0), 0.001)
    }

    /// The colour painted at a point across the card, 0 to 1.
    func ground(at x: Double) -> String {
        if x < share(first) { return tones.first }
        return x > 1 - share(second) ? tones.second : "212127"
    }

    func spoken(_ format: OddsFormat, league: String?) -> String {
        let pair = odds(format)
        var parts = ["\(first.name) \(pair.first)", "\(second.name) \(pair.second)"]
        if let draw { parts.append("draw \(format.format(draw))") }
        parts.append(isLive ? "live, \(headline), \(caption)" : "\(caption), \(headline)")
        if let league { parts.append(league) }
        return parts.joined(separator: ", ")
    }
}

extension LeagueStore {
    /// "NFL" where people say NFL; otherwise the league's name, or the sport.
    func short(_ face: MatchFace) -> String? {
        if let code = face.leagueCode,
           let known = Self.shortcuts.first(where: { $0.iconCode == code || $0.id == code }) { return known.title }
        if let full = name(face.leagueCode), full.count <= 22 { return full }
        return face.family?.title
    }
}

// MARK: - The big card

struct MatchCard: View {
    let event: Event
    /// The most traded of the games still to start.
    var isMostTraded = false

    static let height: CGFloat = 264
    static let radius: CGFloat = 28

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.oddsFormat) private var format

    var body: some View { zoomed.marketZoomSource("MatchCard/\(event.id)") }

    @ViewBuilder private var zoomed: some View {
        if let face = MatchFace(event: event) {
            let league = environment.leagues.short(face)
            let odds = face.odds(format)
            VStack(spacing: 0) {
                HStack(spacing: Layout.Space.s) {
                    if face.isLive {
                        LivePip()
                        Text("Live")
                    } else {
                        Text(isMostTraded ? "Most traded" : "Up next")
                    }
                    Spacer(minLength: Layout.Space.s)
                    if let league { Text(league) }
                }
                .font(Typography.subheadlineMedium)
                .lineLimit(1)

                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    TeamLogo(side: face.first, size: 60, ground: face.ground(at: 0.14))
                    Spacer(minLength: Layout.Space.s)
                    ScoreWindow(headline: face.headline, caption: face.caption, isScore: face.isLive)
                    Spacer(minLength: Layout.Space.s)
                    TeamLogo(side: face.second, size: 60, ground: face.ground(at: 0.86))
                }
                Spacer(minLength: 0)

                HStack(alignment: .bottom, spacing: Layout.Space.s) {
                    side(face.first.name, odds.first, share: face.share(face.first), .leading)
                    if let draw = face.draw {
                        side("Draw", format.format(draw), share: 0, .center).fixedSize()
                    }
                    side(face.second.name, odds.second, share: face.share(face.second), .trailing)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, Layout.Space.l)
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .background {
                CutField(first: face.firstTone, second: face.secondTone,
                         firstChance: face.first.probability, secondChance: face.second.probability,
                         drawChance: face.draw ?? 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
            // The card is dark in both appearances; black logos turn white.
            .environment(\.colorScheme, .dark)
            // A picture as much as text: it grows a little, and a long
            // press shows it all large.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(face.spoken(format, league: league))
            .accessibilityShowsLargeContentViewer { Text(face.spoken(format, league: league)) }
        }
    }

    /// The favourite's number is the big one; a side with little room on
    /// its own colour gets a smaller one, so it stays on it.
    private func side(_ name: String, _ odds: String, share: Double, _ alignment: HorizontalAlignment) -> some View {
        let room = (share * 340 - 28) / (0.65 * Double(max(odds.count, 3)))
        let size: CGFloat = room >= 44 ? 46 : room >= 34 ? 36 : 28
        return VStack(alignment: alignment, spacing: Layout.Space.xxs) {
            Text(name)
                .font(Typography.bodyMedium)
                .minimumScaleFactor(0.8)
            Text(odds)
                .font(BrandFont.display(.semibold, size: size, relativeTo: .largeTitle).monospacedDigit())
                .tracking(-1)
                .contentTransition(.numericText())
                .animation(Motion.value, value: odds)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .bottom))
    }
}

/// A white dot in a soft ring: live, on a colour where red would clash.
struct LivePip: View {
    var body: some View {
        Circle().fill(.white)
            .frame(width: 7, height: 7)
            .background(Circle().fill(.white.opacity(0.28)).frame(width: 13, height: 13))
            .frame(width: 13, height: 13)
            .accessibilityHidden(true)
    }
}

/// The score, or when it starts, in a window the cut runs into.
struct ScoreWindow: View {
    let headline: String
    let caption: String
    var isScore = true

    var body: some View {
        VStack(spacing: Layout.Space.xs) {
            Text(headline)
                .font((isScore ? Typography.probabilityLarge : Typography.title).monospacedDigit())
                .tracking(Typography.displayTracking)
                .contentTransition(.numericText())
                .animation(Motion.value, value: headline)
            Text(caption)
                .font(Typography.subheadline)
                .foregroundStyle(.white.opacity(0.72))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, Layout.Space.l)
        .padding(.vertical, Layout.Space.m)
        .frame(minWidth: 104, maxWidth: 148)
        .fixedSize(horizontal: true, vertical: true)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(CutField.ink))
    }
}

struct TeamLogo: View {
    let side: MatchFace.Side
    let size: CGFloat
    /// The colour it sits on, as a hex.
    var ground: String?

    var body: some View {
        RemoteImage(url: side.logo, size: CGSize(width: size, height: size), contentMode: .fit,
                    ground: ground) {
            Circle().fill(.white.opacity(0.16))
                .overlay {
                    Text(side.name.prefix(1).uppercased())
                        .font(BrandFont.display(.semibold, size: size * 0.38))
                        .foregroundStyle(.white)
                }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.16, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - The slim line

/// The same card as one line, for lists and for the header while scrolling.
/// At the largest text sizes it becomes the plain row, which can grow.
struct MatchStrip: View {
    let event: Event
    /// 48 points, for the header.
    var isCompact = false

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.oddsFormat) private var format
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize && !isCompact {
            LiveGameRow(event: event)
        } else {
            strip.marketZoomSource("MatchStrip/\(isCompact)/\(event.id)")
        }
    }

    @ViewBuilder private var strip: some View {
        if let face = MatchFace(event: event) {
            let league = environment.leagues.short(face)
            let odds = face.odds(format)
            let radius: CGFloat = isCompact ? 16 : 18
            HStack(spacing: 6) {
                side(face.first.name, odds.first, .leading)
                TeamLogo(side: face.first, size: isCompact ? 24 : 27, ground: face.ground(at: 0.33))
                VStack(spacing: 1) {
                    Text(face.headline)
                        .font(Typography.button.monospacedDigit())
                        .contentTransition(.numericText())
                    Text(face.isLive ? face.caption : league ?? face.caption)
                        .font(Typography.caption)
                        .foregroundStyle(.white.opacity(0.72))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, Layout.Space.s)
                .frame(width: 86, height: isCompact ? 36 : 50)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(CutField.ink))
                TeamLogo(side: face.second, size: isCompact ? 24 : 27, ground: face.ground(at: 0.67))
                side(face.second.name, odds.second, .trailing)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, Layout.Space.m)
            .frame(maxWidth: .infinity)
            .frame(height: isCompact ? 44 : 68)
            .background {
                CutField(first: face.firstTone, second: face.secondTone,
                         firstChance: face.first.probability, secondChance: face.second.probability,
                         drawChance: face.draw ?? 0, gap: 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .environment(\.colorScheme, .dark)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(face.spoken(format, league: league))
        }
    }

    private func side(_ name: String, _ odds: String, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(name)
                .font(Typography.subheadlineMedium)
                .minimumScaleFactor(0.8)
            Text(odds)
                .font((isCompact ? Typography.buttonSmall : Typography.button).monospacedDigit())
                .contentTransition(.numericText())
                .animation(Motion.value, value: odds)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }
}

// MARK: - A question

/// A Yes/No market as the Pulse mark at card size: violet as far as the
/// chance of Yes. White words read on both halves, so a cut through a
/// number never splits it into two colours.
struct QuestionCard: View {
    let event: Event
    let caption: String

    @Environment(\.oddsFormat) private var format

    private var chance: Double { event.primaryMarket?.yesProbability ?? 0.5 }

    var body: some View { zoomed.marketZoomSource("QuestionCard/\(event.id)") }

    private var zoomed: some View {
        let split = min(max(chance, 0.02), 0.98)
        return words
            // The gap runs behind the words, so it never hides a digit.
            .background {
                GeometryReader { geo in
                    HStack(spacing: 0) {
                        Rectangle().fill(Color(hex: "5B3FD6"))
                            .frame(width: max(0, geo.size.width * split - 3))
                        Rectangle().fill(CutField.ink).frame(width: 6)
                        Rectangle().fill(Color(hex: "26262D"))
                    }
                }
            }
            .animation(Motion.value, value: chance)
            .clipShape(RoundedRectangle(cornerRadius: MatchCard.radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: MatchCard.radius, style: .continuous))
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(event.displayTitle), Yes \(format.format(chance)), \(caption)")
            .accessibilityShowsLargeContentViewer { Text("\(event.displayTitle) \(format.format(chance))") }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(caption)
                Spacer(minLength: Layout.Space.s)
                Text("\(Format.compactCurrency(event.volumeTotal)) traded")
            }
            .font(Typography.subheadlineMedium)
            .lineLimit(1)

            HStack(alignment: .top, spacing: Layout.Space.m) {
                MarketArt(url: event.imageURL, category: event.category, fallbackText: event.displayTitle,
                          size: 56, cornerRadius: Layout.Radius.art)
                Text(event.displayTitle)
                    .font(Typography.title)
                    .tracking(Typography.displayTracking)
                    .lineLimit(4)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
            }
            .padding(.top, 18)

            Spacer(minLength: Layout.Space.s)
            HStack(alignment: .bottom) {
                side("Yes", format.format(chance), share: chance, .leading)
                Spacer(minLength: Layout.Space.s)
                side("No", format == .percent ? Format.complementProbability(chance) : format.format(1 - chance),
                     share: 1 - chance, .trailing)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, Layout.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: MatchCard.height)
    }

    private func side(_ name: String, _ odds: String, share: Double, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: Layout.Space.xxs) {
            Text(name).font(Typography.bodyMedium)
            Text(odds)
                .font(BrandFont.display(.semibold, size: share >= 0.34 ? 46 : 36, relativeTo: .largeTitle).monospacedDigit())
                .tracking(-1)
        }
        .lineLimit(1)
    }
}

// MARK: - Up or down

/// Where a coin goes in one short window: green as far as the chance of
/// up, red for the rest, and how long is left.
struct UpDownCard: View {
    let call: HomeFeed.UpDown

    static let height: CGFloat = 216

    @Environment(\.oddsFormat) private var format

    var body: some View { zoomed.marketZoomSource("UpDownCard/\(call.id)") }

    private var hours: String {
        "\(call.opens.formatted(date: .omitted, time: .shortened)) – \(call.closes.formatted(date: .omitted, time: .shortened))"
    }

    private var zoomed: some View {
        VStack(spacing: 0) {
            HStack {
                Text(call.coin)
                Spacer(minLength: Layout.Space.s)
                Text(hours)
            }
            .font(Typography.subheadlineMedium)
            .lineLimit(1)
            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: 10)) { context in
                let started = call.opens <= context.date
                let left = (started ? call.closes : call.opens).timeIntervalSince(context.date)
                ScoreWindow(headline: "\(max(1, Int((left / 60).rounded(.up)))) min",
                            caption: started ? "left to trade" : "until it starts", isScore: false)
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom) {
                side("Up", format.format(call.up), .leading)
                Spacer(minLength: Layout.Space.s)
                side("Down", format == .percent ? Format.complementProbability(call.up) : format.format(1 - call.up),
                     .trailing)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, Layout.Space.l)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background {
            CutField(first: Color(hex: "137A40"), second: Color(hex: "B02A30"),
                     firstChance: call.up, secondChance: 1 - call.up)
        }
        .clipShape(RoundedRectangle(cornerRadius: MatchCard.radius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: MatchCard.radius, style: .continuous))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(call.coin) up or down, \(hours). Up \(format.format(call.up))")
        .accessibilityShowsLargeContentViewer { Text("\(call.coin), up \(format.format(call.up))") }
    }

    private func side(_ name: String, _ odds: String, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: Layout.Space.xxs) {
            Text(name).font(Typography.bodyMedium)
            Text(odds)
                .font(BrandFont.display(.semibold, size: 36, relativeTo: .largeTitle).monospacedDigit())
                .tracking(-1)
                .contentTransition(.numericText())
                .animation(Motion.value, value: odds)
        }
        .lineLimit(1)
    }
}

// MARK: - A price scale

/// The prices a coin could still reach, highest first, each filled as far
/// as its chance.
struct PriceLadder: View {
    let rungs: [Event.Rung]
    let open: (Market) -> Void

    @Environment(\.oddsFormat) private var format

    var body: some View {
        VStack(spacing: Layout.Space.s - 2) {
            ForEach(rungs) { rung in
                Button { open(rung.market) } label: {
                    HStack {
                        Text("\(rung.rises ? "Rises to" : "Falls to") $\(rung.strike)")
                            .font(Typography.bodyMedium)
                        Spacer(minLength: Layout.Space.s)
                        Text(format.format(rung.probability))
                            .font(Typography.button.monospacedDigit())
                            .contentTransition(.numericText())
                            .animation(Motion.value, value: rung.probability)
                    }
                    .foregroundStyle(Brand.ink)
                    .padding(.horizontal, Layout.Space.l - 2)
                    .padding(.vertical, Layout.Space.s)
                    .frame(maxWidth: .infinity, minHeight: Layout.Size.minimumTapTarget)
                    .background(alignment: .leading) {
                        GeometryReader { geo in
                            Rectangle().fill(Brand.lilacLine.opacity(0.22))
                                .frame(width: geo.size.width * max(0.02, rung.probability))
                                .animation(Motion.value, value: rung.probability)
                        }
                    }
                    .background(Brand.card)
                    .clipShape(RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous))
                }
                .buttonStyle(PressableStyle())
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - A row of cards

/// Cards that page one at a time, the next one peeking in at the edge. On
/// a wide screen they keep their size and more of them fit.
struct CardRail<Data: RandomAccessCollection, Card: View>: View where Data.Element: Identifiable {
    let items: Data
    let height: CGFloat
    @ViewBuilder let card: (Data.Element) -> Card
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let peek: CGFloat = items.count > 1 ? 20 : 0
            let width = max(0, min(geo.size.width - Layout.gutter * 2 - peek, 400))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: Layout.Space.s + 2) {
                    ForEach(items) { item in
                        card(item)
                            .frame(width: width)
                            .scrollTransition(.interactive, axis: .horizontal) { [reduceMotion] content, phase in
                                content.scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.97)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, Layout.gutter, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
        .frame(height: height)
    }
}
