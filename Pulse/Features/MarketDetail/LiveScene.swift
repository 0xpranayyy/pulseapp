import SwiftUI
import PulseCore

/// The sports a big game's page can draw.
enum SceneKind: String, CaseIterable {
    case soccer, basketball, tennis, football, hockey

    init?(_ family: SportFamily?) {
        switch family {
        case .soccer?: self = .soccer
        case .basketball?: self = .basketball
        case .tennis?: self = .tennis
        case .football?: self = .football
        case .hockey?: self = .hockey
        default: return nil
        }
    }

    /// Drawn wider than tall, to each playing surface's proportions.
    var aspect: CGFloat {
        switch self {
        case .soccer: 1.62
        case .basketball: 1.78
        case .tennis: 1.78
        case .football: 2.0
        case .hockey: 1.9
        }
    }
}

/// A game's winner markets: soccer's home, draw and away, or one market
/// with a side each.
enum SceneLines: Hashable {
    case three(ThreeWayLines)
    case two(TwoWayLines)

    var markets: [Market] {
        switch self {
        case let .three(lines): lines.markets
        case let .two(lines): [lines.market]
        }
    }

    var yesTokens: [String] {
        switch self {
        case let .three(lines): lines.yesTokens
        case let .two(lines): lines.yesTokens
        }
    }

    func backing(token: String, side: OrderSide?) -> MatchSide? {
        switch self {
        case let .three(lines): lines.backing(token: token, side: side)
        case let .two(lines): lines.backing(token: token, side: side)
        }
    }

    /// The chances now, from each market's price.
    func odds(_ chance: (Market) -> Double?) -> SceneOdds? {
        switch self {
        case let .three(lines):
            return SceneOdds(home: chance(lines.home), draw: chance(lines.draw), away: chance(lines.away))
        case let .two(lines):
            guard let yes = chance(lines.market) else { return nil }
            let home = lines.homeChance(yes: yes)
            return SceneOdds(home: home, draw: 0, away: 1 - home)
        }
    }

    /// The games worth a scene: a sport it can draw, with its winner
    /// market, big enough that people are watching.
    static func lines(for event: Event) -> (kind: SceneKind, lines: SceneLines)? {
        guard !event.isSideListing, let kind = SceneKind(event.sportFamily) else { return nil }
        let lines: SceneLines
        if kind == .soccer {
            guard let three = ThreeWayLines(event: event) else { return nil }
            lines = .three(three)
        } else {
            guard let two = TwoWayLines(event: event) else { return nil }
            lines = .two(two)
        }
        #if DEBUG
        if ScreenshotRoute.sceneReplay != nil { return (kind, lines) }
        #endif
        let day = event.volume24hr?.value ?? 0
        let total = event.volume?.value ?? 0
        let league = event.leagueCode ?? ""
        let big = day >= 25_000 || total >= 250_000 || majorLeagues.contains(league)
        return big ? (kind, lines) : nil
    }

    /// Competitions shown whatever the volume: the ones most people follow.
    /// Codes as the teams carry them.
    static let majorLeagues: Set<String> = [
        "epl", "ucl", "uel", "lal", "bun", "sea", "fl1", "fif", "wc", "euro",
        "nba", "wnba", "nfl", "nhl",
    ]
}

/// The colour of each side, as the rest of the page shows it.
struct SceneColors {
    let home: Color
    let draw: Color
    let away: Color
    /// Sides drawn in ink (black in light, white in dark): their half of
    /// the surface gets a light touch, not a grey wash.
    var inkSides: Set<MatchSide> = []
}

/// A game's chances: home, draw (zero when there's none) and away,
/// summing to one.
struct SceneOdds: Equatable {
    var home: Double
    var draw: Double
    var away: Double

    /// No market yet: an even look, rather than a guess.
    static let even = SceneOdds(normalised: 0.5, 0, 0.5)
    static let evenWithDraw = SceneOdds(normalised: 0.36, 0.28, 0.36)

    private init(normalised home: Double, _ draw: Double, _ away: Double) {
        self.home = home
        self.draw = draw
        self.away = away
    }

    /// From the markets' prices, which can sum a little over or under one;
    /// nil until all are known.
    init?(home: Double?, draw: Double?, away: Double?) {
        guard let home, let draw, let away else { return nil }
        let total = home + draw + away
        guard total > 0.01 else { return nil }
        self.home = home / total
        self.draw = draw / total
        self.away = away / total
    }

    func chance(_ side: MatchSide) -> Double {
        switch side {
        case .home: home
        case .draw: draw
        case .away: away
        }
    }
}

// MARK: - The scene

/// A big game, drawn as it stands: the surface shaded by who the market
/// favours, every trade falling into the side it backed, and the scoring
/// as Polymarket's sports feed reports it.
///
/// Nothing here pretends to be the game itself. The feed reports the
/// score, period and clock (and in tennis the serve and points, in
/// American football the side with the ball), not where the ball is, so
/// the ball only wanders on the side the market leans towards, and moves
/// for real only when there's scoring to show.
struct LiveScene: View {
    let kind: SceneKind
    let game: LiveGame
    let teams: [Team]
    let odds: SceneOdds
    let colors: SceneColors

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppEnvironment.self) private var environment
    @State private var motion = SceneMotion()
    @State private var isOnScreen = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// The moment being announced, and the scorer's chance just before it.
    @State private var announced: SceneMoment?
    @State private var chanceBefore: Double?

    private var animating: Bool {
        game.isLive && isOnScreen && !reduceMotion && scenePhase == .active
    }

    var body: some View {
        VStack(spacing: Layout.Space.s) {
            TimelineView(.animation(minimumInterval: lowPower ? 1.0 / 30 : nil, paused: !animating)) { context in
                let now = context.date
                VStack(spacing: Layout.Space.s) {
                    Canvas(rendersAsynchronously: false) { canvas, size in
                        let still = !animating
                        motion.step(now: now, odds: odds, snap: still)
                        let frame = SceneFrame(size: size, now: now, game: game, still: still,
                                               palette: palette, motion: motion)
                        switch kind {
                        case .soccer: PitchPainter(frame: frame).paint(&canvas)
                        case .hockey: RinkPainter(frame: frame).paint(&canvas)
                        case .basketball: HardwoodPainter(frame: frame).paint(&canvas)
                        case .tennis: CourtPainter(frame: frame).paint(&canvas)
                        case .football: GridironPainter(frame: frame).paint(&canvas)
                        }
                    }
                    .aspectRatio(kind.aspect, contentMode: .fit)
                    .overlay(alignment: .top) {
                        tennisPoints
                        downAndDistance
                    }
                    .overlay(alignment: .bottom) { chip }
                    // The chip rises from inside the card, never over the
                    // set table or timeline below it.
                    .clipShape(RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous))
                    playLine
                    footer(now: now)
                }
            }
            oddsRow
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenSummary)
        .onScrollVisibilityChange(threshold: 0.05) { isOnScreen = $0 }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onChange(of: game.moment) { _, moment in
            guard let moment, headline(for: moment) != nil else { return }
            chanceBefore = odds.chance(moment.side)
            // The chip follows the ball into the net, not ahead of it.
            let delay = reduceMotion ? 0 : SceneTiming.arrival(kind)
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Motion.expressive.delay(delay)) {
                announced = moment
            }
            if isOnScreen { Haptics.impact(enabled: environment.settings.hapticsEnabled) }
        }
        .task(id: announced) {
            guard announced != nil else { return }
            try? await Task.sleep(for: .seconds(4.6))
            withAnimation(Motion.standard) { announced = nil }
        }
    }

    // MARK: Colour

    private var palette: ScenePalette {
        let dark = colorScheme == .dark
        return ScenePalette(
            home: colors.home, away: colors.away, draw: colors.draw,
            base: Brand.card,
            line: Brand.ink.opacity(dark ? 0.17 : 0.2),
            strong: Brand.ink.opacity(dark ? 0.34 : 0.36),
            net: Brand.ink.opacity(dark ? 0.26 : 0.28),
            post: Brand.ink.opacity(dark ? 0.6 : 0.55),
            stripe: Brand.ink.opacity(dark ? 0.018 : 0.022),
            tint: Brand.ink.opacity(dark ? 0.04 : 0.045),
            homeWash: wash(.home, dark: dark), awayWash: wash(.away, dark: dark),
            ball: .white, ballEdge: Color.black.opacity(dark ? 0.35 : 0.22),
            puck: Brand.ink,
            gain: dark ? Color(red: 0.96, green: 0.78, blue: 0.27) : Color(red: 0.83, green: 0.6, blue: 0.04),
            shadow: Color.black.opacity(dark ? 0.45 : 0.18)
        )
    }

    /// How strongly a side tints its half: its colour clearly, ink barely.
    private func wash(_ side: MatchSide, dark: Bool) -> Double {
        colors.inkSides.contains(side) ? (dark ? 0.07 : 0.045) : (dark ? 0.22 : 0.14)
    }

    private func color(for side: MatchSide) -> Color {
        switch side {
        case .home: colors.home
        case .away: colors.away
        case .draw: colors.draw
        }
    }

    private func name(for side: MatchSide) -> String {
        switch side {
        case .home: teams[0].displayName
        case .away: teams[1].displayName
        case .draw: "Draw"
        }
    }

    // MARK: Chip

    /// What to call a moment, if it's worth a chip. Baskets and holds come
    /// too often for one each; runs, lead changes, breaks and sets don't.
    private func headline(for moment: SceneMoment) -> String? {
        let who = name(for: moment.side)
        switch moment.kind {
        case .goal:
            let minute = moment.minute.map { " \(Int($0.rounded(.down)) + 1)′" } ?? ""
            return "Goal · \(who)\(minute)"
        case .basket:
            if moment.run >= 8 { return "\(moment.run)–0 run · \(who)" }
            if moment.leadChange { return "Lead change · \(who)" }
            return nil
        case .touchdown: return "Touchdown · \(who)"
        case .fieldGoal: return "Field goal · \(who)"
        case .safety: return "Safety · \(who)"
        case .extraPoint: return nil
        case .hold: return nil
        case .breakOfServe: return "Break · \(who)"
        case .set:
            let games = moment.games.count == 2 ? " \(moment.games[0])–\(moment.games[1])" : ""
            return "Set · \(who)\(games)"
        }
    }

    @ViewBuilder private var chip: some View {
        if let moment = announced, let title = headline(for: moment) {
            HStack(spacing: Layout.Space.s) {
                Circle().fill(color(for: moment.side)).frame(width: 8, height: 8)
                Text(title)
                    .font(Typography.captionMedium)
                    .foregroundStyle(Brand.ink)
                // The market's move on it, once it has made one.
                if let before = chanceBefore, abs(odds.chance(moment.side) - before) >= 0.01 {
                    Text("\(Format.probability(before)) → \(Format.probability(odds.chance(moment.side)))")
                        .font(Typography.captionMedium.monospacedDigit())
                        .foregroundStyle(color(for: moment.side))
                        .contentTransition(.numericText())
                }
            }
            .lineLimit(1)
            .padding(.horizontal, Layout.Space.m)
            .padding(.vertical, Layout.Space.s)
            .background(Brand.card.opacity(0.94), in: Capsule())
            .overlay(Capsule().strokeBorder(Brand.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
            .padding(.bottom, Layout.Space.m)
            .transition(reduceMotion ? .opacity : .offset(y: 14).combined(with: .opacity).combined(with: .scale(scale: 0.94)))
        }
    }

    /// American football, with real plays: the down and the line, "3rd & 4 · KC 38".
    @ViewBuilder private var downAndDistance: some View {
        if kind == .football, let field = game.field, let down = field.downAndDistance {
            let spot = field.text.flatMap { text in text.range(of: " at ").map { String(text[$0.upperBound...]) } }
            HStack(spacing: Layout.Space.s) {
                Circle().fill(color(for: field.side)).frame(width: 6, height: 6)
                Text(spot.map { "\(down) · \($0)" } ?? down)
                    .font(Typography.captionMedium.monospacedDigit())
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : Motion.quick, value: down)
            }
            .padding(.horizontal, Layout.Space.m)
            .padding(.vertical, Layout.Space.xs)
            .background(Brand.card.opacity(0.9), in: Capsule())
            .overlay(Capsule().strokeBorder(Brand.hairline, lineWidth: 1))
            .padding(.top, Layout.Space.s)
        }
    }

    /// The latest real play in words, with where it comes from; or, for a
    /// scene drawn only from the score, a quiet note that it's illustrated.
    @ViewBuilder private var playLine: some View {
        HStack(spacing: Layout.Space.s) {
            if let source = game.playsSource, let latest = game.plays.last {
                Circle().fill(color(for: latest.side)).frame(width: 6, height: 6)
                Text(Self.tidy(latest.text))
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : Motion.standard, value: latest.id)
                Spacer(minLength: Layout.Space.s)
                Text(source)
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
                    .accessibilityLabel("Plays from \(source)")
            } else {
                Spacer(minLength: 0)
                Text(game.isLive ? "Illustrated from the live score" : "Illustrated")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
            }
        }
        .frame(minHeight: 16)
    }

    /// A play's description, without the sources' bracketed asides:
    /// "(Shotgun) P.Mahomes pass short right to T.Kelce (J.Jones)." becomes
    /// "P.Mahomes pass short right to T.Kelce".
    static func tidy(_ text: String) -> String {
        var out = text.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
        out = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.hasSuffix(".") { out.removeLast() }
        return out.isEmpty ? text : out
    }

    /// Tennis: the points in the game, with a dot on the server's side.
    @ViewBuilder private var tennisPoints: some View {
        if kind == .tennis, game.isLive, let points = game.points, points.count == 2 {
            HStack(spacing: Layout.Space.s) {
                serveDot(game.serving == .home)
                Text(pointsText(points))
                    .font(Typography.captionMedium.monospacedDigit())
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : Motion.quick, value: points)
                serveDot(game.serving == .away)
            }
            .padding(.horizontal, Layout.Space.m)
            .padding(.vertical, Layout.Space.xs)
            .background(Brand.card.opacity(0.9), in: Capsule())
            .overlay(Capsule().strokeBorder(Brand.hairline, lineWidth: 1))
            .padding(.top, Layout.Space.s)
        }
    }

    private func serveDot(_ on: Bool) -> some View {
        Circle()
            .fill(on ? Brand.ink : Color.clear)
            .frame(width: 5, height: 5)
            .animation(Motion.quick, value: on)
    }

    private func pointsText(_ points: [String]) -> String {
        if points[0] == "40", points[1] == "40" { return "Deuce" }
        return "\(points[0])–\(points[1])"
    }

    // MARK: Footer

    @ViewBuilder private func footer(now: Date) -> some View {
        switch kind {
        case .tennis: SetTable(game: game, teams: teams, colors: [color(for: .home), color(for: .away)])
        case .soccer: SceneTimeline(game: game, now: now, ticks: SceneTimeline.soccerTicks(game: game, now: now),
                                    colors: [color(for: .home), color(for: .away)], flow: false)
        default: SceneTimeline(game: game, now: now, ticks: SceneTimeline.periodTicks(game.shape),
                               colors: [color(for: .home), color(for: .away)], flow: true)
        }
    }

    // MARK: Odds

    private var oddsRow: some View {
        let stacked = typeSize.isAccessibilitySize
        let sides: [MatchSide] = kind == .soccer ? [.home, .draw, .away] : [.home, .away]
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.s))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Layout.Space.s))
        return VStack(spacing: Layout.Space.s) {
            layout {
                ForEach(Array(sides.enumerated()), id: \.offset) { index, side in
                    if index > 0, !stacked { Spacer(minLength: 0) }
                    sideLabel(side, alignment: stacked ? .leading
                              : index == 0 ? .leading : index == sides.count - 1 ? .trailing : .center)
                }
            }
            GeometryReader { geometry in
                let gap: CGFloat = 3
                let width = max(0, geometry.size.width - gap * CGFloat(sides.count - 1))
                HStack(spacing: gap) {
                    ForEach(sides, id: \.self) { side in
                        Capsule()
                            .fill(color(for: side))
                            .frame(width: width * odds.chance(side))
                    }
                }
                .animation(reduceMotion ? nil : Motion.value, value: odds)
            }
            .frame(height: 6)
        }
    }

    private func sideLabel(_ side: MatchSide, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: Layout.Space.xxs) {
            // Two sides read as a pair that adds up to 100%.
            Text(sides.count == 2 && side == sides[1]
                 ? Format.complementProbability(odds.chance(sides[0]))
                 : Format.probability(odds.chance(side)))
                .font(Typography.probability)
                .foregroundStyle(color(for: side))
                .numericValue(odds.chance(side))
            Text(name(for: side))
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .multilineTextAlignment(alignment == .trailing ? .trailing : .leading)
        }
    }

    private var spokenSummary: String {
        var parts: [String] = []
        if kind == .tennis, let sets = game.tennisScore?.sets {
            let games = sets.map { "\($0[0])–\($0[1])" }.joined(separator: ", ")
            parts.append("\(teams[0].displayName) against \(teams[1].displayName), \(games)")
            if let server = game.serving { parts.append("\(name(for: server)) serving") }
        } else if let scores = game.scores, scores.count == 2 {
            parts.append("\(teams[0].displayName) \(scores[0]), \(teams[1].displayName) \(scores[1])")
        }
        if game.isLive, let clock = game.clock { parts.append(clock) }
        if kind == .football, let side = game.possession { parts.append("\(name(for: side)) with the ball") }
        var chances = "\(teams[0].displayName) \(Format.probability(odds.home))"
        if kind == .soccer { chances += ", draw \(Format.probability(odds.draw))" }
        chances += ", \(teams[1].displayName) \(Format.probability(odds.away))"
        parts.append(chances)
        return parts.joined(separator: ". ")
    }
}

/// When the ball reaches the net, hoop or end zone after scoring is
/// reported: the chip waits for it.
enum SceneTiming {
    static func arrival(_ kind: SceneKind) -> Double {
        switch kind {
        case .soccer, .hockey: 0.55
        case .basketball: 0.75
        case .tennis: 0.6
        case .football: 0.8
        }
    }
}

// MARK: - Timeline

/// The game from start to end of regulation: where it is now, the periods,
/// and the scoring seen while the page was open. In points games, a line
/// of the margin shows the game's flow from when the page opened.
struct SceneTimeline: View {
    let game: LiveGame
    let now: Date
    let ticks: [(at: Double, label: String)]
    let colors: [Color]
    let flow: Bool

    static func periodTicks(_ shape: GameProgress.Shape?) -> [(at: Double, label: String)] {
        guard let shape else { return [] }
        let prefix = shape.periods == 3 ? "P" : "Q"
        return (1...shape.periods).map { (Double($0 - 1) / Double(shape.periods), "\(prefix)\($0)") }
    }

    static func soccerTicks(game: LiveGame, now: Date) -> [(at: Double, label: String)] {
        [(0, "0′"), (0.5, "HT"), (1, "90′")]
    }

    var body: some View {
        let progress = self.progress
        VStack(spacing: Layout.Space.xs) {
            Canvas { canvas, size in
                let inset: CGFloat = 4
                let x = { (p: Double) in inset + (size.width - inset * 2) * CGFloat(min(1, max(0, p))) }
                let y = size.height / 2
                var track = Path()
                track.move(to: CGPoint(x: inset, y: y))
                track.addLine(to: CGPoint(x: size.width - inset, y: y))
                canvas.stroke(track, with: .color(Brand.ink.opacity(0.12)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                for tick in ticks where tick.at > 0 && tick.at < 1 {
                    var mark = Path()
                    mark.move(to: CGPoint(x: x(tick.at), y: y - 4))
                    mark.addLine(to: CGPoint(x: x(tick.at), y: y + 4))
                    canvas.stroke(mark, with: .color(Brand.ink.opacity(0.25)), lineWidth: 1)
                }
                if flow { drawFlow(&canvas, size: size, x: x, progress: progress) }
                if let progress {
                    var played = Path()
                    played.move(to: CGPoint(x: inset, y: y))
                    played.addLine(to: CGPoint(x: x(progress), y: y))
                    canvas.stroke(played, with: .color(Brand.ink.opacity(0.5)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    if game.isLive {
                        canvas.fill(Path(ellipseIn: CGRect(x: x(progress) - 2.5, y: y - 2.5, width: 5, height: 5)),
                                    with: .color(Brand.ink))
                    }
                }
                if !flow {
                    for mark in game.marks {
                        guard let at = mark.progress else { continue }
                        let rect = CGRect(x: x(at) - 4.5, y: y - 4.5, width: 9, height: 9)
                        canvas.fill(Path(ellipseIn: rect), with: .color(Brand.canvas))
                        canvas.fill(Path(ellipseIn: rect.insetBy(dx: 1.5, dy: 1.5)),
                                    with: .color(mark.side == .home ? colors[0] : colors[1]))
                    }
                }
            }
            .frame(height: flow ? 28 : 12)
            HStack {
                ForEach(Array(ticks.enumerated()), id: \.offset) { index, tick in
                    if index > 0 { Spacer(minLength: 0) }
                    Text(label(for: tick, index: index))
                }
            }
            .font(Typography.caption.monospacedDigit())
            .foregroundStyle(Brand.inkTertiary)
            .padding(.horizontal, Layout.Space.xxs)
        }
    }

    private var progress: Double? {
        game.family == .soccer ? game.minute(at: now).map { min(1.33, $0 / 90) } : game.progress(at: now)
    }

    /// The middle label says where the game is while it's on.
    private func label(for tick: (at: Double, label: String), index: Int) -> String {
        guard game.family == .soccer, index == 1 else { return tick.label }
        if game.ended { return "Full time" }
        if game.isLive, let clock = game.clock { return clock == "HT" ? "Half time" : clock }
        if let start = PolyDate.parse(game.event.startTime) {
            return "Kick-off \(start.formatted(.dateTime.hour().minute()))"
        }
        return tick.label
    }

    /// The margin over the game: from the start when the play-by-play has
    /// every score, else since the page opened. Above the line while the
    /// first side leads, below while the second does, each in its colour.
    private var flowPoints: [(Double, Int)] {
        if let shape = game.shape, !game.scoring.isEmpty {
            var margin = 0
            var points: [(Double, Int)] = [(0, 0)]
            for score in game.scoring {
                margin += score.side == .home ? score.points : -score.points
                points.append((score.progress(periods: shape.periods, minutes: shape.minutes), margin))
            }
            return points
        }
        let marks = game.marks.filter { $0.progress != nil }
        guard let opening = game.openingScore, let first = marks.first?.progress else { return [] }
        return [(first, opening.home - opening.away)] + marks.map { ($0.progress ?? 0, $0.margin) }
    }

    private func drawFlow(_ canvas: inout GraphicsContext, size: CGSize, x: (Double) -> CGFloat, progress: Double?) {
        var points = flowPoints
        guard let firstAt = points.first?.0, let lastAt = points.last?.0 else { return }
        if let progress, game.isLive { points.append((max(lastAt, progress), points.last?.1 ?? 0)) }
        // A few minutes' worth reads as a glitch, not a flow: wait until
        // there's enough of the game to show.
        guard (points.last?.0 ?? 0) - firstAt >= 0.06 else { return }
        let peak = max(6, points.map { abs($0.1) }.max() ?? 6)
        let mid = size.height / 2
        let scale = (size.height / 2 - 2) / CGFloat(peak)
        var line = Path()
        for (index, point) in points.enumerated() {
            let p = CGPoint(x: x(point.0), y: mid - CGFloat(point.1) * scale)
            if index == 0 {
                line.move(to: p)
            } else {
                // Steps: the margin holds until the next score.
                line.addLine(to: CGPoint(x: p.x, y: line.currentPoint?.y ?? p.y))
                line.addLine(to: p)
            }
        }
        var area = line
        area.addLine(to: CGPoint(x: x(points.last?.0 ?? 0), y: mid))
        area.addLine(to: CGPoint(x: x(points.first?.0 ?? 0), y: mid))
        area.closeSubpath()
        let top = CGRect(x: 0, y: 0, width: size.width, height: mid)
        let bottom = CGRect(x: 0, y: mid, width: size.width, height: mid)
        canvas.drawLayer { layer in
            layer.clip(to: Path(top))
            layer.fill(area, with: .color(colors[0].opacity(0.22)))
            layer.stroke(line, with: .color(colors[0]), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        canvas.drawLayer { layer in
            layer.clip(to: Path(bottom))
            layer.fill(area, with: .color(colors[1].opacity(0.22)))
            layer.stroke(line, with: .color(colors[1]), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
    }
}

// MARK: - Tennis sets

/// Tennis: each set's games, a row per player, the set in play in ink.
struct SetTable: View {
    let game: LiveGame
    let teams: [Team]
    let colors: [Color]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let sets = game.tennisScore?.sets ?? []
        VStack(spacing: Layout.Space.xs) {
            row(0, sets: sets)
            row(1, sets: sets)
        }
        .padding(.horizontal, Layout.Space.xxs)
    }

    private func row(_ index: Int, sets: [[Int]]) -> some View {
        let side: MatchSide = index == 0 ? .home : .away
        return HStack(spacing: Layout.Space.m) {
            Circle().fill(colors[index]).frame(width: 8, height: 8)
            Text(teams[index].displayName)
                .font(Typography.subheadlineMedium)
                .foregroundStyle(Brand.ink)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            if game.isLive, game.serving == side {
                Image(systemName: "tennisball")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
                    .transition(.opacity)
                    .accessibilityLabel("Serving")
            }
            Spacer(minLength: Layout.Space.s)
            ForEach(Array(sets.enumerated()), id: \.offset) { number, set in
                let current = number == sets.count - 1 && game.isLive
                let won = set[index] > set[1 - index] && !current
                Text("\(set[index])")
                    .font(Typography.subheadlineMedium.monospacedDigit())
                    .foregroundStyle(current ? Brand.ink : won ? Brand.inkSecondary : Brand.inkTertiary)
                    .frame(minWidth: 16)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : Motion.expressive, value: set[index])
            }
        }
        .animation(Motion.quick, value: game.serving)
    }
}

// MARK: - Shared drawing

struct ScenePalette {
    let home: Color
    let away: Color
    let draw: Color
    let base: Color
    let line: Color
    let strong: Color
    let net: Color
    let post: Color
    let stripe: Color
    /// A faint fill for a key or a court's surface.
    let tint: Color
    let homeWash: Double
    let awayWash: Double
    let ball: Color
    let ballEdge: Color
    let puck: Color
    /// American football's line to gain: gold, the colour it's known by,
    /// and neither side's.
    let gain: Color
    let shadow: Color

    func color(_ side: MatchSide) -> Color {
        switch side {
        case .home: home
        case .away: away
        case .draw: draw
        }
    }
}

/// Values the scene eases towards each frame, so the shading glides when
/// the odds move rather than jumping. A class, so a frame can update it
/// without invalidating the view.
final class SceneMotion {
    /// Where the first side's shade meets the second's, across the surface.
    private(set) var edge = Double.nan
    /// How wide the blend between them is: wider the likelier a draw.
    private(set) var band = Double.nan
    /// -1 to 1: towards the second side's end when the first is favoured.
    private(set) var lean = Double.nan
    private var last: Date?

    func step(now: Date, odds: SceneOdds, snap: Bool) {
        let targetEdge = min(0.86, max(0.14, 0.5 + (odds.home - odds.away) * 0.42))
        let targetBand = 0.05 + odds.draw * 0.22
        let targetLean = odds.home - odds.away
        defer { last = now }
        guard !snap, !edge.isNaN, let last else {
            edge = targetEdge
            band = targetBand
            lean = targetLean
            return
        }
        let dt = min(0.1, max(0, now.timeIntervalSince(last)))
        let k = 1 - exp(-dt * 3.2)
        edge += (targetEdge - edge) * k
        band += (targetBand - band) * k
        lean += (targetLean - lean) * k
    }
}

/// Everything one frame is drawn from. Each painter is a function of it,
/// so a paused scene and a running one draw the same picture.
@MainActor
struct SceneFrame {
    let size: CGSize
    let now: Date
    let game: LiveGame
    let still: Bool
    let palette: ScenePalette
    let motion: SceneMotion

    var time: Double { now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000) }
    var lean: Double { motion.lean.isNaN ? 0 : motion.lean }

    /// The moment being played out, and how far in, while it lasts.
    func moment(lasting duration: Double) -> (SceneMoment, Double)? {
        guard !still, let moment = game.moment else { return nil }
        let age = now.timeIntervalSince(moment.at)
        return age >= 0 && age < duration ? (moment, age) : nil
    }
}

@MainActor
extension GraphicsContext {
    /// The card the scene sits on, clipped to its corners.
    /// A real play where it happened. Scoring stands out with a halo; a
    /// shot on target is a dot, a miss or block a ring; the newest play
    /// announces itself with a ring that opens and fades.
    func play(_ play: LivePlay, at point: CGPoint, color: Color, age: Double?, scale: CGFloat = 1) {
        let r = 2.2 * scale
        if play.scored {
            dot(point, 7 * scale, color.opacity(0.16))
            stroke(Path(ellipseIn: CGRect(x: point.x - 4.4 * scale, y: point.y - 4.4 * scale,
                                          width: 8.8 * scale, height: 8.8 * scale)),
                   with: .color(color), lineWidth: 1.4)
            dot(point, 2.5 * scale, color)
        } else if ["shot", "free-throw"].contains(play.kind) {
            dot(point, r, color.opacity(0.78))
        } else if ["miss", "block"].contains(play.kind) {
            stroke(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                   with: .color(color.opacity(0.55)), lineWidth: 1)
        }
        if let age, age < 1.4 {
            let k = age / 1.4
            let ring = CGFloat(3 + 15 * SceneMath.ease(k)) * scale
            stroke(Path(ellipseIn: CGRect(x: point.x - ring, y: point.y - ring, width: ring * 2, height: ring * 2)),
                   with: .color(color.opacity(0.7 * (1 - k))), lineWidth: 1.4)
        }
    }

    mutating func sceneCard(_ frame: SceneFrame) {
        let card = Path(roundedRect: CGRect(origin: .zero, size: frame.size), cornerRadius: Layout.Radius.medium,
                        style: .continuous)
        clip(to: card)
        fill(card, with: .color(frame.palette.base))
    }

    /// Each side's colour from its end, meeting where the odds put them.
    func territory(_ frame: SceneFrame, in rect: CGRect? = nil) {
        let area = rect ?? CGRect(origin: .zero, size: frame.size)
        let edge = frame.motion.edge, half = frame.motion.band / 2
        let p = frame.palette
        let gradient = Gradient(stops: [
            .init(color: p.home.opacity(p.homeWash), location: 0),
            .init(color: p.home.opacity(p.homeWash), location: max(0, edge - half)),
            .init(color: p.away.opacity(p.awayWash), location: min(1, edge + half)),
            .init(color: p.away.opacity(p.awayWash), location: 1),
        ])
        fill(Path(area), with: .linearGradient(gradient, startPoint: CGPoint(x: area.minX, y: 0),
                                               endPoint: CGPoint(x: area.maxX, y: 0)))
    }

    func dot(_ center: CGPoint, _ radius: CGFloat, _ color: Color) {
        fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
             with: .color(color))
    }

    /// Each trade drops in from the top and settles into the side it
    /// backed, sized by how much it was for.
    func pulses(_ frame: SceneFrame, field f: CGRect) {
        guard !frame.still else { return }
        let edgeX = f.minX + f.width * CGFloat(frame.motion.edge)
        for pulse in frame.game.pulses {
            let k = frame.now.timeIntervalSince(pulse.born) / TradePulse.lifetime
            guard k > 0, k < 1 else { continue }
            let r1 = SceneMath.unit(pulse.seed), r2 = SceneMath.unit(pulse.seed &* 31 &+ 7), r3 = SceneMath.unit(pulse.seed &* 131 &+ 3)
            let targetX: CGFloat = switch pulse.side {
            case .home: f.minX + (edgeX - f.minX) * CGFloat(0.25 + 0.5 * r1)
            case .away: edgeX + (f.maxX - edgeX) * CGFloat(0.25 + 0.5 * r1)
            case .draw: edgeX + f.width * CGFloat(r1 - 0.5) * 0.08
            }
            let startX = f.minX + f.width * CGFloat(r2)
            let targetY = f.minY + f.height * CGFloat(0.22 + 0.6 * r3)
            let e = CGFloat(1 - pow(1 - k, 3))
            let point = CGPoint(x: startX + (targetX - startX) * e, y: (f.minY - 8) + (targetY - f.minY + 8) * e)
            let radius = CGFloat(1.3 + min(1.9, log10(max(1, pulse.dollars)) * 0.6))
            // In quickly, out slowly; a faint ring as it lands.
            let fade = k < 0.15 ? k / 0.15 : pow(1 - (k - 0.15) / 0.85, 1.4)
            let color = frame.palette.color(pulse.side)
            dot(point, radius, color.opacity(0.9 * fade))
            if k > 0.45 {
                let land = (k - 0.45) / 0.55
                let ring = radius + CGFloat(land) * 6
                stroke(Path(ellipseIn: CGRect(x: point.x - ring, y: point.y - ring, width: ring * 2, height: ring * 2)),
                       with: .color(color.opacity(0.35 * (1 - land))), lineWidth: 0.8)
            }
        }
    }

    /// A ball with its shadow on the ground; `lift` raises it off it.
    func ball(_ frame: SceneFrame, at point: CGPoint, radius r: CGFloat, lift: CGFloat = 0, opacity: Double = 1,
              color: Color? = nil) {
        guard opacity > 0 else { return }
        let p = frame.palette
        let shadow = CGRect(x: point.x - r * 1.05 + 1.5, y: point.y + r * 0.55, width: r * 2.1, height: r * 0.8)
        let height = max(0, min(1, lift / max(1, frame.size.height * 0.12)))
        fill(Path(ellipseIn: shadow), with: .color(p.shadow.opacity(opacity * (1 - height * 0.7))))
        let body = CGRect(x: point.x - r, y: point.y - lift - r, width: r * 2, height: r * 2)
        fill(Path(ellipseIn: body), with: .color((color ?? p.ball).opacity(opacity)))
        stroke(Path(ellipseIn: body), with: .color(p.ballEdge.opacity(opacity)), lineWidth: 0.8)
    }

    /// A spray of the scorer's colour from where it went in, opening
    /// towards `facing` (radians).
    func burst(_ frame: SceneFrame, at origin: CGPoint, side: MatchSide, progress k: Double, reach: CGFloat,
               facing: Double, spread: Double = .pi) {
        guard k > 0, k < 1 else { return }
        let color = frame.palette.color(side)
        let distance = reach * CGFloat(1 - pow(1 - k, 3))
        for i in 0..<14 {
            let angle = facing - spread / 2 + spread * Double(i) / 13
            let point = CGPoint(x: origin.x + CGFloat(cos(angle)) * distance, y: origin.y + CGFloat(sin(angle)) * distance)
            dot(point, i % 3 == 0 ? 1.6 : 2.2, (i % 3 == 0 ? frame.palette.ball : color).opacity(1 - k))
        }
    }
}

enum SceneMath {
    /// A repeatable 0..<1 from a seed.
    static func unit(_ seed: UInt64) -> Double {
        var x = seed &+ 0x9E37_79B9_7F4A_7C15
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        x ^= x >> 31
        return Double(x % 10_000) / 10_000
    }

    static func ease(_ x: Double) -> CGFloat {
        let t = min(1, max(0, x))
        return CGFloat(t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2)
    }

    static func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    /// A net shaking after the ball hits it.
    static func ripple(age: Double, after start: Double, amplitude: CGFloat) -> CGFloat {
        guard age > start else { return 0 }
        let t = age - start
        return amplitude * CGFloat(exp(-t * 3.2) * sin(t * 22))
    }
}
