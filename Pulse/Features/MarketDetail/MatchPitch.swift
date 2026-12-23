import SwiftUI
import PulseCore

/// A big football match, drawn as it stands: the pitch shaded by who the
/// market favours, every trade falling into the side it backed, and goals
/// as the feed reports them.
///
/// Nothing here pretends to be the match itself. Polymarket reports the
/// score, period and minute, not where the ball is, so the ball only
/// wanders in the half the market leans towards, and moves for real only
/// when a goal is reported: into that net, then back to the centre spot.
struct MatchPitch: View {
    let game: LiveGame
    let teams: [Team]
    /// Home, draw and away, summing to one.
    let chances: ThreeWay

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppEnvironment.self) private var environment
    @State private var motion = PitchMotion()
    @State private var isOnScreen = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// The goal being announced, and each side's chance just before it.
    @State private var announced: GoalMoment?
    @State private var chanceBefore: Double?

    /// The matches worth the scene: soccer, with its three-way moneyline,
    /// and big enough that people are watching.
    static func lines(for event: Event) -> ThreeWayLines? {
        guard event.sportFamily == .soccer, !event.isSideListing,
              let lines = ThreeWayLines(event: event) else { return nil }
        #if DEBUG
        if ScreenshotRoute.forcesMatchScene { return lines }
        #endif
        let day = event.volume24hr?.value ?? 0
        let total = event.volume?.value ?? 0
        let league = event.leagueCode ?? ""
        return day >= 25_000 || total >= 250_000 || Self.majorLeagues.contains(league) ? lines : nil
    }

    /// Competitions shown whatever the volume: the leagues and cups most
    /// people follow. Codes as the teams carry them.
    static let majorLeagues: Set<String> = [
        "epl", "ucl", "uel", "lal", "bun", "sea", "fl1", "fif", "wc", "euro",
    ]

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
                        motion.step(now: now, chances: chances, snap: still)
                        PitchPainter(size: size, palette: palette, motion: motion)
                            .paint(in: &canvas, now: now, game: game, still: still)
                    }
                    .aspectRatio(1.62, contentMode: .fit)
                    .overlay(alignment: .bottom) { chip }
                    timeline(now: now)
                }
            }
            odds
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenSummary)
        .onScrollVisibilityChange(threshold: 0.05) { isOnScreen = $0 }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onChange(of: game.moment) { _, moment in
            guard let moment else { return }
            chanceBefore = chance(moment.side)
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Motion.expressive.delay(0.55)) {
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

    // MARK: Palette

    private var palette: PitchPalette {
        let dark = colorScheme == .dark
        return PitchPalette(
            home: Brand.series[1], away: Brand.series[2], draw: Brand.inkTertiary,
            base: Brand.card,
            line: Brand.ink.opacity(dark ? 0.17 : 0.2),
            net: Brand.ink.opacity(dark ? 0.26 : 0.28),
            post: Brand.ink.opacity(dark ? 0.6 : 0.55),
            stripe: Brand.ink.opacity(dark ? 0.018 : 0.022),
            homeWash: dark ? 0.24 : 0.17, awayWash: dark ? 0.2 : 0.15,
            ball: .white, ballEdge: Color.black.opacity(dark ? 0.35 : 0.22),
            shadow: Color.black.opacity(dark ? 0.45 : 0.18)
        )
    }

    private func color(for side: MatchSide) -> Color {
        switch side {
        case .home: Brand.series[1]
        case .away: Brand.series[2]
        case .draw: Brand.inkTertiary
        }
    }

    private func name(for side: MatchSide) -> String {
        switch side {
        case .home: teams[0].displayName
        case .away: teams[1].displayName
        case .draw: "Draw"
        }
    }

    private func chance(_ side: MatchSide) -> Double {
        switch side {
        case .home: chances.home
        case .draw: chances.draw
        case .away: chances.away
        }
    }

    // MARK: Goal

    @ViewBuilder private var chip: some View {
        if let moment = announced {
            HStack(spacing: Layout.Space.s) {
                Circle().fill(color(for: moment.side)).frame(width: 8, height: 8)
                Text(goalTitle(moment))
                    .font(Typography.captionMedium)
                    .foregroundStyle(Brand.ink)
                // The market's move on the goal, once it has made one.
                if let before = chanceBefore, abs(chance(moment.side) - before) >= 0.01 {
                    Text("\(Format.probability(before)) → \(Format.probability(chance(moment.side)))")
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
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.92)))
        }
    }

    private func goalTitle(_ moment: GoalMoment) -> String {
        let minute = moment.minute.map { " \(Int($0.rounded(.down)) + 1)′" } ?? ""
        return "Goal · \(name(for: moment.side))\(minute)"
    }

    // MARK: Timeline

    /// 0′ to 90′ with half time marked, where the match is now, and the
    /// goals seen while the page was open.
    private func timeline(now: Date) -> some View {
        let minute = game.minute(at: now)
        let length: Double = (minute ?? 0) > 95 ? 120 : 90
        return VStack(spacing: Layout.Space.xs) {
            Canvas { canvas, size in
                let y = size.height / 2
                let x = { (m: Double) in 4 + (size.width - 8) * min(1, max(0, m / length)) }
                var track = Path()
                track.move(to: CGPoint(x: 4, y: y))
                track.addLine(to: CGPoint(x: size.width - 4, y: y))
                canvas.stroke(track, with: .color(Brand.ink.opacity(0.12)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                var half = Path()
                half.move(to: CGPoint(x: x(45), y: y - 4))
                half.addLine(to: CGPoint(x: x(45), y: y + 4))
                canvas.stroke(half, with: .color(Brand.ink.opacity(0.25)), lineWidth: 1)
                if let minute {
                    var played = Path()
                    played.move(to: CGPoint(x: 4, y: y))
                    played.addLine(to: CGPoint(x: x(minute), y: y))
                    canvas.stroke(played, with: .color(Brand.ink.opacity(0.5)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    if game.isLive {
                        canvas.fill(Path(ellipseIn: CGRect(x: x(minute) - 2.5, y: y - 2.5, width: 5, height: 5)),
                                    with: .color(Brand.ink))
                    }
                }
                for goal in game.goals {
                    guard let m = goal.minute else { continue }
                    let rect = CGRect(x: x(m) - 4.5, y: y - 4.5, width: 9, height: 9)
                    canvas.fill(Path(ellipseIn: rect), with: .color(Brand.canvas))
                    canvas.fill(Path(ellipseIn: rect.insetBy(dx: 1.5, dy: 1.5)), with: .color(color(for: goal.side)))
                }
            }
            .frame(height: 12)
            HStack {
                Text("0′")
                Spacer()
                Text(timelineMiddle(minute: minute))
                Spacer()
                Text(length == 120 ? "120′" : "90′")
            }
            .font(Typography.caption.monospacedDigit())
            .foregroundStyle(Brand.inkTertiary)
            .padding(.horizontal, Layout.Space.xxs)
        }
    }

    private func timelineMiddle(minute: Double?) -> String {
        if game.ended { return "Full time" }
        if game.isLive, let clock = game.clock { return clock == "HT" ? "Half time" : clock }
        if !game.isLive, let start = PolyDate.parse(game.event.startTime) {
            return "Kick-off \(start.formatted(.dateTime.hour().minute()))"
        }
        return "HT"
    }

    // MARK: Odds

    private var odds: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.s))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Layout.Space.s))
        return VStack(spacing: Layout.Space.s) {
            layout {
                side(.home, alignment: .leading)
                if !stacked { Spacer(minLength: 0) }
                side(.draw, alignment: stacked ? .leading : .center)
                if !stacked { Spacer(minLength: 0) }
                side(.away, alignment: stacked ? .leading : .trailing)
            }
            GeometryReader { geometry in
                let gap: CGFloat = 3
                let width = max(0, geometry.size.width - gap * 2)
                HStack(spacing: gap) {
                    Capsule().fill(Brand.series[1]).frame(width: width * chances.home)
                    Capsule().fill(Brand.inkTertiary.opacity(0.45)).frame(width: width * chances.draw)
                    Capsule().fill(Brand.series[2]).frame(width: width * chances.away)
                }
                .animation(reduceMotion ? nil : Motion.value, value: chances)
            }
            .frame(height: 6)
        }
    }

    private func side(_ side: MatchSide, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: Layout.Space.xxs) {
            Text(Format.probability(chance(side)))
                .font(Typography.probability)
                .foregroundStyle(side == .draw ? Brand.inkSecondary : color(for: side))
                .numericValue(chance(side))
            Text(name(for: side))
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
        }
    }

    private var spokenSummary: String {
        var parts: [String] = []
        if let scores = game.scores, scores.count == 2 {
            parts.append("\(teams[0].displayName) \(scores[0]), \(teams[1].displayName) \(scores[1])")
        }
        if game.isLive, let clock = game.clock { parts.append(clock) }
        parts.append("\(teams[0].displayName) \(Format.probability(chances.home)), draw \(Format.probability(chances.draw)), \(teams[1].displayName) \(Format.probability(chances.away))")
        return parts.joined(separator: ". ")
    }
}

// MARK: - Chances

/// A football match's three outcomes, summing to one.
struct ThreeWay: Equatable {
    var home: Double
    var draw: Double
    var away: Double

    /// No market yet: an even look, rather than a guess.
    static let even = ThreeWay(normalised: 0.36, 0.28, 0.36)

    private init(normalised home: Double, _ draw: Double, _ away: Double) {
        self.home = home
        self.draw = draw
        self.away = away
    }

    /// From the three markets' Yes prices, which can sum a little over or
    /// under one; nil until all three are known.
    init?(home: Double?, draw: Double?, away: Double?) {
        guard let home, let draw, let away else { return nil }
        let total = home + draw + away
        guard total > 0.01 else { return nil }
        self.home = home / total
        self.draw = draw / total
        self.away = away / total
    }
}

// MARK: - Motion

/// Values the scene eases towards each frame, so the shading glides when
/// the odds move rather than jumping. A class, so a frame can update it
/// without invalidating the view.
final class PitchMotion {
    /// Where home's shade meets away's, across the pitch.
    private(set) var edge = Double.nan
    /// How wide the blend between them is: wider the likelier a draw.
    private(set) var band = Double.nan
    /// -1 to 1: towards the away goal when home is favoured.
    private(set) var lean = Double.nan
    private var last: Date?

    func step(now: Date, chances: ThreeWay, snap: Bool) {
        let targetEdge = min(0.86, max(0.14, 0.5 + (chances.home - chances.away) * 0.42))
        let targetBand = 0.05 + chances.draw * 0.22
        let targetLean = chances.home - chances.away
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

struct PitchPalette {
    let home: Color
    let away: Color
    let draw: Color
    let base: Color
    let line: Color
    let net: Color
    let post: Color
    let stripe: Color
    let homeWash: Double
    let awayWash: Double
    let ball: Color
    let ballEdge: Color
    let shadow: Color
}

// MARK: - Drawing

/// Draws one frame. Everything is a function of the time and the game's
/// state, so a paused scene and a running one draw the same picture.
struct PitchPainter {
    let size: CGSize
    let palette: PitchPalette
    let motion: PitchMotion

    /// The field of play: inset so the goals sit beyond the goal lines.
    private var field: CGRect {
        CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.045, dy: size.height * 0.07)
    }

    private var goalDepth: CGFloat { size.width * 0.026 }
    private var goalHeight: CGFloat { field.height * 0.17 }
    private var ballRadius: CGFloat { max(3.5, size.height * 0.024) }

    func paint(in canvas: inout GraphicsContext, now: Date, game: LiveGame, still: Bool) {
        let card = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: Layout.Radius.medium, style: .continuous)
        canvas.clip(to: card)
        canvas.fill(card, with: .color(palette.base))
        paintTerritory(&canvas)
        paintStripes(&canvas)
        paintLines(&canvas)

        let goal = game.moment.flatMap { moment -> (GoalMoment, Double)? in
            let age = now.timeIntervalSince(moment.at)
            return age >= 0 && age < 3.2 && !still ? (moment, age) : nil
        }
        paintGoals(&canvas, goal: goal)
        if !still { paintPulses(&canvas, now: now, pulses: game.pulses) }
        paintBall(&canvas, now: now, goal: goal, still: still || !game.isLive)
        if let goal { paintBurst(&canvas, goal: goal) }
    }

    // Territory: home's colour from the left, away's from the right, meeting
    // where the odds put them. The draw's chance is the blend between.
    private func paintTerritory(_ canvas: inout GraphicsContext) {
        let edge = motion.edge, half = motion.band / 2
        let gradient = Gradient(stops: [
            .init(color: palette.home.opacity(palette.homeWash), location: 0),
            .init(color: palette.home.opacity(palette.homeWash), location: max(0, edge - half)),
            .init(color: palette.away.opacity(palette.awayWash), location: min(1, edge + half)),
            .init(color: palette.away.opacity(palette.awayWash), location: 1),
        ])
        canvas.fill(Path(CGRect(origin: .zero, size: size)),
                    with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
    }

    private func paintStripes(_ canvas: inout GraphicsContext) {
        let count = 12
        let width = field.width / CGFloat(count)
        var stripes = Path()
        for i in stride(from: 0, to: count, by: 2) {
            stripes.addRect(CGRect(x: field.minX + CGFloat(i) * width, y: field.minY, width: width, height: field.height))
        }
        canvas.fill(stripes, with: .color(palette.stripe))
    }

    /// The markings, to a real pitch's proportions (105 × 68 m).
    private func paintLines(_ canvas: inout GraphicsContext) {
        let f = field
        var lines = Path()
        lines.addRoundedRect(in: f, cornerSize: CGSize(width: 2, height: 2))
        lines.move(to: CGPoint(x: f.midX, y: f.minY))
        lines.addLine(to: CGPoint(x: f.midX, y: f.maxY))
        let circle = f.height * 0.1346
        lines.addEllipse(in: CGRect(x: f.midX - circle, y: f.midY - circle, width: circle * 2, height: circle * 2))

        let boxDepth = f.width * 0.157, boxHeight = f.height * 0.593
        let sixDepth = f.width * 0.052, sixHeight = f.height * 0.269
        let spot = f.width * 0.105
        for left in [true, false] {
            let x0 = left ? f.minX : f.maxX
            let sign: CGFloat = left ? 1 : -1
            lines.addRect(CGRect(x: left ? x0 : x0 - boxDepth, y: f.midY - boxHeight / 2, width: boxDepth, height: boxHeight))
            lines.addRect(CGRect(x: left ? x0 : x0 - sixDepth, y: f.midY - sixHeight / 2, width: sixDepth, height: sixHeight))
            // The arc of the penalty area: the part of the spot's circle
            // that lies outside the box.
            let spotX = x0 + sign * spot
            let reach = (boxDepth - spot)
            if reach < circle {
                let theta = acos(reach / circle)
                let centre = CGPoint(x: spotX, y: f.midY)
                let start: Angle = left ? .radians(-theta) : .radians(.pi - theta)
                let end: Angle = left ? .radians(theta) : .radians(.pi + theta)
                var arc = Path()
                arc.addArc(center: centre, radius: circle, startAngle: start, endAngle: end, clockwise: false)
                lines.addPath(arc)
            }
        }
        canvas.stroke(lines, with: .color(palette.line), lineWidth: 1.2)

        var spots = Path()
        for point in [CGPoint(x: f.midX, y: f.midY), CGPoint(x: f.minX + spot, y: f.midY), CGPoint(x: f.maxX - spot, y: f.midY)] {
            spots.addEllipse(in: CGRect(x: point.x - 1.5, y: point.y - 1.5, width: 3, height: 3))
        }
        canvas.fill(spots, with: .color(palette.line))
    }

    /// Both goals, with nets. The net a goal went into ripples.
    private func paintGoals(_ canvas: inout GraphicsContext, goal: (GoalMoment, Double)?) {
        let f = field
        for home in [true, false] {
            // Home attacks right: its goals go in the right-hand net.
            let right = !home
            let mouth = CGRect(x: right ? f.maxX : f.minX - goalDepth, y: f.midY - goalHeight / 2,
                               width: goalDepth, height: goalHeight)
            var amplitude: CGFloat = 0
            if case let (moment, age)? = goal, (moment.side == .home) == right, age > 0.5 {
                let t = age - 0.5
                amplitude = goalDepth * 0.55 * CGFloat(exp(-t * 3.2) * sin(t * 22))
            }
            var net = Path()
            let rows = 5
            for i in 0...rows {
                let y = mouth.minY + mouth.height * CGFloat(i) / CGFloat(rows)
                let bulge = amplitude * CGFloat(sin(Double.pi * Double(i) / Double(rows)))
                let outer = right ? mouth.maxX + bulge : mouth.minX - bulge
                let inner = right ? mouth.minX : mouth.maxX
                net.move(to: CGPoint(x: inner, y: y))
                net.addQuadCurve(to: CGPoint(x: outer, y: y),
                                 control: CGPoint(x: (inner + outer) / 2 + (right ? bulge : -bulge), y: y))
            }
            canvas.stroke(net, with: .color(palette.net), lineWidth: 0.8)
            var frame = Path()
            frame.move(to: CGPoint(x: right ? mouth.minX : mouth.maxX, y: mouth.minY))
            frame.addLine(to: CGPoint(x: right ? mouth.maxX : mouth.minX, y: mouth.minY))
            frame.addLine(to: CGPoint(x: right ? mouth.maxX : mouth.minX, y: mouth.maxY))
            frame.addLine(to: CGPoint(x: right ? mouth.minX : mouth.maxX, y: mouth.maxY))
            canvas.stroke(frame, with: .color(palette.post), lineWidth: 1.4)
        }
    }

    /// Each trade drops in from the top and settles into the side it
    /// backed, sized by how much it was for.
    private func paintPulses(_ canvas: inout GraphicsContext, now: Date, pulses: [TradePulse]) {
        let f = field
        for pulse in pulses {
            let k = now.timeIntervalSince(pulse.born) / TradePulse.lifetime
            guard k > 0, k < 1 else { continue }
            let r1 = unit(pulse.seed), r2 = unit(pulse.seed &* 31 &+ 7), r3 = unit(pulse.seed &* 131 &+ 3)
            let edgeX = f.minX + f.width * CGFloat(motion.edge)
            let targetX: CGFloat
            switch pulse.side {
            case .home: targetX = f.minX + (edgeX - f.minX) * CGFloat(0.25 + 0.5 * r1)
            case .away: targetX = edgeX + (f.maxX - edgeX) * CGFloat(0.25 + 0.5 * r1)
            case .draw: targetX = edgeX + f.width * CGFloat(r1 - 0.5) * 0.08
            }
            let startX = f.minX + f.width * CGFloat(r2)
            let targetY = f.minY + f.height * CGFloat(0.22 + 0.6 * r3)
            let e = CGFloat(1 - pow(1 - k, 3))
            let point = CGPoint(x: startX + (targetX - startX) * e, y: (f.minY - 8) + (targetY - f.minY + 8) * e)
            let radius = CGFloat(1.6 + min(2.4, log10(max(1, pulse.dollars)) * 0.75))
            let fade = sin(Double.pi * k)
            let color: Color = switch pulse.side {
            case .home: palette.home
            case .away: palette.away
            case .draw: palette.draw
            }
            let halo = radius * 2.4
            canvas.fill(Path(ellipseIn: CGRect(x: point.x - halo, y: point.y - halo, width: halo * 2, height: halo * 2)),
                        with: .color(color.opacity(0.18 * fade)))
            canvas.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
                        with: .color(color.opacity(0.95 * fade)))
        }
    }

    /// Where the ball idles: drifting about the half the market leans
    /// towards, never hurried.
    private func idle(_ time: Double) -> CGPoint {
        let f = field
        let lean = CGFloat(motion.lean.isNaN ? 0 : motion.lean)
        let centreX = f.midX + lean * f.width * 0.24
        let x = centreX + f.width * 0.12 * CGFloat(sin(time * 0.71)) + f.width * 0.05 * CGFloat(sin(time * 1.63 + 1))
        let y = f.midY + f.height * 0.27 * CGFloat(sin(time * 0.93 + 0.6)) + f.height * 0.07 * CGFloat(cos(time * 1.71))
        return CGPoint(x: min(f.maxX - 10, max(f.minX + 10, x)), y: min(f.maxY - 8, max(f.minY + 8, y)))
    }

    private func paintBall(_ canvas: inout GraphicsContext, now: Date, goal: (GoalMoment, Double)?, still: Bool) {
        let f = field
        let time = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
        var point = still ? CGPoint(x: f.midX, y: f.midY) : idle(time)
        var lift: CGFloat = 0
        var opacity = 1.0

        if case let (moment, age)? = goal {
            let toRight = moment.side == .home
            let target = CGPoint(x: toRight ? f.maxX + goalDepth * 0.6 : f.minX - goalDepth * 0.6, y: f.midY)
            let from = idle(moment.at.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000))
            switch age {
            case ..<0.5:
                let e = ease(age / 0.5)
                point = CGPoint(x: from.x + (target.x - from.x) * e, y: from.y + (target.y - from.y) * e)
                lift = CGFloat(sin(Double.pi * age / 0.5)) * f.height * 0.06
            case ..<1.3:
                let t = age - 0.5
                point = CGPoint(x: target.x + (toRight ? 1 : -1) * CGFloat(exp(-t * 5) * sin(t * 18)) * 3, y: target.y)
            case ..<1.6:
                point = target
                opacity = 1 - (age - 1.3) / 0.3
            case ..<1.9:
                opacity = 0
            default:
                // Back on the centre spot for the restart, then off again.
                let t = (age - 1.9) / 1.3
                let centre = CGPoint(x: f.midX, y: f.midY)
                let e = ease(t)
                point = CGPoint(x: centre.x + (point.x - centre.x) * e, y: centre.y + (point.y - centre.y) * e)
                opacity = min(1, t * 3)
            }
        }

        let r = ballRadius
        let shadow = CGRect(x: point.x - r * 1.05 + 1.5, y: point.y + r * 0.55, width: r * 2.1, height: r * 0.8)
        canvas.fill(Path(ellipseIn: shadow), with: .color(palette.shadow.opacity(opacity * Double(1 - lift / (f.height * 0.1)))))
        let body = CGRect(x: point.x - r, y: point.y - lift - r, width: r * 2, height: r * 2)
        canvas.fill(Path(ellipseIn: body), with: .color(palette.ball.opacity(opacity)))
        canvas.stroke(Path(ellipseIn: body), with: .color(palette.ballEdge.opacity(opacity)), lineWidth: 0.8)
    }

    /// A spray of the scorer's colour out of the net.
    private func paintBurst(_ canvas: inout GraphicsContext, goal: (GoalMoment, Double)) {
        let (moment, age) = goal
        let k = (age - 0.5) / 0.9
        guard k > 0, k < 1 else { return }
        let f = field
        let toRight = moment.side == .home
        let origin = CGPoint(x: toRight ? f.maxX : f.minX, y: f.midY)
        let color = toRight ? palette.home : palette.away
        let reach = f.height * 0.2 * CGFloat(1 - pow(1 - k, 3))
        for i in 0..<14 {
            let angle = (Double(i) / 14) * .pi + (toRight ? .pi / 2 : -.pi / 2)
            let point = CGPoint(x: origin.x + CGFloat(cos(angle)) * reach * 0.8, y: origin.y + CGFloat(sin(angle)) * reach)
            let r: CGFloat = i % 3 == 0 ? 1.6 : 2.2
            canvas.fill(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                        with: .color((i % 3 == 0 ? palette.ball : color).opacity(1 - k)))
        }
    }

    private func unit(_ seed: UInt64) -> Double {
        var x = seed &+ 0x9E37_79B9_7F4A_7C15
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        x ^= x >> 31
        return Double(x % 10_000) / 10_000
    }

    private func ease(_ x: Double) -> CGFloat {
        let t = min(1, max(0, x))
        return CGFloat(t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2)
    }
}
