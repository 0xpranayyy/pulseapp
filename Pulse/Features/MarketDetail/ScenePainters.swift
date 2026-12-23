import SwiftUI
import PulseCore

// Each sport's playing surface, to its real proportions, and how scoring
// plays out on it. The first team listed always defends the left end and
// attacks the right, in the first colour.

extension SceneMath {
    /// The largest rect of this aspect centred in `area`.
    static func fit(_ aspect: CGFloat, in area: CGRect) -> CGRect {
        var width = area.width, height = width / aspect
        if height > area.height {
            height = area.height
            width = height * aspect
        }
        return CGRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
    }

    /// A point on a surface measured in its own units from the top left.
    static func at(_ x: Double, _ y: Double, in rect: CGRect, length: Double, width: Double) -> CGPoint {
        CGPoint(x: rect.minX + rect.width * CGFloat(x / length), y: rect.minY + rect.height * CGFloat(y / width))
    }

    /// Where the ball idles: drifting about the half the market leans
    /// towards, never hurried.
    @MainActor
    static func idle(_ frame: SceneFrame, in f: CGRect, pace: Double = 1, reach: CGFloat = 0.24) -> CGPoint {
        let t = frame.time * pace
        let centreX = f.midX + CGFloat(frame.lean) * f.width * reach
        let x = centreX + f.width * 0.12 * CGFloat(sin(t * 0.71)) + f.width * 0.05 * CGFloat(sin(t * 1.63 + 1))
        let y = f.midY + f.height * 0.27 * CGFloat(sin(t * 0.93 + 0.6)) + f.height * 0.07 * CGFloat(cos(t * 1.71))
        return CGPoint(x: min(f.maxX - 10, max(f.minX + 10, x)), y: min(f.maxY - 8, max(f.minY + 8, y)))
    }
}

// MARK: - Soccer

@MainActor
struct PitchPainter {
    let frame: SceneFrame

    private var size: CGSize { frame.size }
    /// The field of play (105 × 68 m), clear of the card's edge so the
    /// goals sit beyond the goal lines.
    private var field: CGRect {
        SceneMath.fit(105 / 68, in: CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.045, dy: size.height * 0.07))
    }
    private var goalDepth: CGFloat { field.width * 0.028 }
    private var goalHeight: CGFloat { field.height * 0.17 }

    func paint(_ c: inout GraphicsContext) {
        c.sceneCard(frame)
        c.territory(frame)
        stripes(&c)
        lines(&c)
        let goal = frame.moment(lasting: 3.2).flatMap { $0.0.kind == .goal ? $0 : nil }
        goals(&c, goal: goal)
        c.pulses(frame, field: field)
        ball(&c, goal: goal)
        if case let (moment, age)? = goal {
            let right = moment.side == .home
            c.burst(frame, at: CGPoint(x: right ? field.maxX : field.minX, y: field.midY), side: moment.side,
                    progress: (age - 0.5) / 0.9, reach: field.height * 0.2, facing: right ? .pi : 0)
        }
    }

    private func stripes(_ c: inout GraphicsContext) {
        let count = 12
        let width = field.width / CGFloat(count)
        var stripes = Path()
        for i in stride(from: 0, to: count, by: 2) {
            stripes.addRect(CGRect(x: field.minX + CGFloat(i) * width, y: field.minY, width: width, height: field.height))
        }
        c.fill(stripes, with: .color(frame.palette.stripe))
    }

    private func lines(_ c: inout GraphicsContext) {
        let f = field
        var lines = Path()
        lines.addRoundedRect(in: f, cornerSize: CGSize(width: 2, height: 2))
        lines.move(to: CGPoint(x: f.midX, y: f.minY))
        lines.addLine(to: CGPoint(x: f.midX, y: f.maxY))
        let circle = f.height * (9.15 / 68)
        lines.addEllipse(in: CGRect(x: f.midX - circle, y: f.midY - circle, width: circle * 2, height: circle * 2))
        let boxDepth = f.width * (16.5 / 105), boxHeight = f.height * (40.3 / 68)
        let sixDepth = f.width * (5.5 / 105), sixHeight = f.height * (18.3 / 68)
        let spot = f.width * (11 / 105)
        for left in [true, false] {
            let x0 = left ? f.minX : f.maxX
            lines.addRect(CGRect(x: left ? x0 : x0 - boxDepth, y: f.midY - boxHeight / 2, width: boxDepth, height: boxHeight))
            lines.addRect(CGRect(x: left ? x0 : x0 - sixDepth, y: f.midY - sixHeight / 2, width: sixDepth, height: sixHeight))
            // The penalty arc: the part of the spot's circle outside the box.
            let reach = boxDepth - spot
            if reach < circle {
                let theta = acos(reach / circle)
                var arc = Path()
                arc.addArc(center: CGPoint(x: x0 + (left ? spot : -spot), y: f.midY), radius: circle,
                           startAngle: .radians(left ? -theta : .pi - theta),
                           endAngle: .radians(left ? theta : .pi + theta), clockwise: false)
                lines.addPath(arc)
            }
        }
        c.stroke(lines, with: .color(frame.palette.line), lineWidth: 1.2)
        for point in [CGPoint(x: f.midX, y: f.midY), CGPoint(x: f.minX + spot, y: f.midY), CGPoint(x: f.maxX - spot, y: f.midY)] {
            c.dot(point, 1.5, frame.palette.line)
        }
    }

    /// Both goals, with nets. The net a goal went into ripples.
    private func goals(_ c: inout GraphicsContext, goal: (SceneMoment, Double)?) {
        for right in [false, true] {
            var amplitude: CGFloat = 0
            if case let (moment, age)? = goal, (moment.side == .home) == right {
                amplitude = SceneMath.ripple(age: age, after: 0.5, amplitude: goalDepth * 0.55)
            }
            Net.draw(&c, frame: frame, mouth: CGRect(x: right ? field.maxX : field.minX - goalDepth,
                                                     y: field.midY - goalHeight / 2, width: goalDepth, height: goalHeight),
                     opensRight: right, ripple: amplitude)
        }
    }

    private func ball(_ c: inout GraphicsContext, goal: (SceneMoment, Double)?) {
        let f = field
        let resting = frame.still || !frame.game.isLive
        var point = resting ? CGPoint(x: f.midX, y: f.midY) : SceneMath.idle(frame, in: f)
        var lift: CGFloat = 0
        var opacity = 1.0
        if case let (moment, age)? = goal {
            let right = moment.side == .home
            let target = CGPoint(x: right ? f.maxX + goalDepth * 0.6 : f.minX - goalDepth * 0.6, y: f.midY)
            let from = SceneMath.idle(SceneFrame(size: frame.size, now: moment.at, game: frame.game, still: false,
                                             palette: frame.palette, motion: frame.motion), in: f)
            switch age {
            case ..<0.5:
                point = SceneMath.mix(from, target, SceneMath.ease(age / 0.5))
                lift = CGFloat(sin(Double.pi * age / 0.5)) * f.height * 0.06
            case ..<1.3:
                let t = age - 0.5
                point = CGPoint(x: target.x + (right ? 1 : -1) * CGFloat(exp(-t * 5) * sin(t * 18)) * 3, y: target.y)
            case ..<1.6:
                point = target
                opacity = 1 - (age - 1.3) / 0.3
            case ..<1.9:
                opacity = 0
            default:
                // Back on the centre spot for the restart, then off again.
                let t = (age - 1.9) / 1.3
                point = SceneMath.mix(CGPoint(x: f.midX, y: f.midY), point, SceneMath.ease(t))
                opacity = min(1, t * 3)
            }
        }
        c.ball(frame, at: point, radius: max(3.5, size.height * 0.024), lift: lift, opacity: opacity)
    }
}

/// A goal's net seen from above: the frame and a few strands, bulging
/// back when the ball hits it.
@MainActor
enum Net {
    static func draw(_ c: inout GraphicsContext, frame: SceneFrame, mouth: CGRect, opensRight: Bool, ripple: CGFloat) {
        let right = opensRight
        var net = Path()
        let rows = 5
        for i in 0...rows {
            let y = mouth.minY + mouth.height * CGFloat(i) / CGFloat(rows)
            let bulge = ripple * CGFloat(sin(Double.pi * Double(i) / Double(rows)))
            let outer = right ? mouth.maxX + bulge : mouth.minX - bulge
            let inner = right ? mouth.minX : mouth.maxX
            net.move(to: CGPoint(x: inner, y: y))
            net.addQuadCurve(to: CGPoint(x: outer, y: y),
                             control: CGPoint(x: (inner + outer) / 2 + (right ? bulge : -bulge), y: y))
        }
        c.stroke(net, with: .color(frame.palette.net), lineWidth: 0.8)
        var post = Path()
        post.move(to: CGPoint(x: right ? mouth.minX : mouth.maxX, y: mouth.minY))
        post.addLine(to: CGPoint(x: right ? mouth.maxX : mouth.minX, y: mouth.minY))
        post.addLine(to: CGPoint(x: right ? mouth.maxX : mouth.minX, y: mouth.maxY))
        post.addLine(to: CGPoint(x: right ? mouth.minX : mouth.maxX, y: mouth.maxY))
        c.stroke(post, with: .color(frame.palette.post), lineWidth: 1.4)
    }
}

// MARK: - Hockey

@MainActor
struct RinkPainter {
    let frame: SceneFrame

    private var size: CGSize { frame.size }
    /// An NHL rink: 200 × 85 ft, corners rounded at 28 ft.
    private var rink: CGRect {
        SceneMath.fit(200 / 85, in: CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.04, dy: size.height * 0.08))
    }
    private func at(_ x: Double, _ y: Double) -> CGPoint { SceneMath.at(x, y, in: rink, length: 200, width: 85) }
    private var foot: CGFloat { rink.width / 200 }
    private func spot(_ play: LivePlay) -> CGPoint { at(play.x * 200, play.y * 85) }

    /// With real plays, the puck is where the last one happened, gliding
    /// there from the one before when it arrives.
    private var realPuck: CGPoint? {
        let plays = frame.game.currentPlays
        guard let newest = plays.last else { return nil }
        let to = spot(newest)
        guard plays.count > 1, let age = frame.game.age(of: newest, at: frame.now), age < 0.7 else {
            // Settled: the faintest drift, so it reads as live, not frozen.
            guard frame.game.isLive, !frame.still else { return to }
            return CGPoint(x: to.x + CGFloat(sin(frame.time * 1.3)) * 1.2, y: to.y + CGFloat(cos(frame.time * 1.1)) * 1.2)
        }
        return SceneMath.mix(spot(plays[plays.count - 2]), to, SceneMath.ease(age / 0.7))
    }

    func paint(_ c: inout GraphicsContext) {
        c.sceneCard(frame)
        let boards = Path(roundedRect: rink, cornerRadius: 28 * foot, style: .continuous)
        c.drawLayer { layer in
            layer.clip(to: boards)
            layer.territory(frame, in: rink)
        }
        lines(&c, boards: boards)
        let goal = frame.moment(lasting: 3.0).flatMap { $0.0.kind == .goal ? $0 : nil }
        nets(&c, goal: goal)
        c.pulses(frame, field: rink.insetBy(dx: 12 * foot, dy: 6 * foot))
        // Real plays, when the NHL's feed has the game: this period's shots
        // where they were taken.
        let plays = frame.game.currentPlays
        for play in plays.suffix(48) {
            c.play(play, at: spot(play), color: frame.palette.color(play.side),
                   age: frame.game.age(of: play, at: frame.now))
        }
        puck(&c, goal: goal)
        if case let (moment, age)? = goal {
            let right = moment.side == .home
            c.burst(frame, at: at(right ? 189 : 11, 42.5), side: moment.side, progress: (age - 0.4) / 0.9,
                    reach: rink.height * 0.2, facing: right ? .pi : 0)
        }
    }

    private func lines(_ c: inout GraphicsContext, boards: Path) {
        let p = frame.palette
        c.stroke(boards, with: .color(p.strong), lineWidth: 1.4)
        var thin = Path()
        // Goal lines, clipped by the rounded boards.
        for x in [11.0, 189.0] {
            thin.move(to: at(x, 3))
            thin.addLine(to: at(x, 82))
        }
        // Faceoff circles: centre ice and two in each end.
        let r = 15 * foot
        for centre in [at(100, 42.5), at(31, 20.5), at(31, 64.5), at(169, 20.5), at(169, 64.5)] {
            thin.addEllipse(in: CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2))
        }
        // Creases: half circles in front of each goal.
        let crease = 6 * foot
        var creases = Path()
        creases.addArc(center: at(11, 42.5), radius: crease, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        creases.closeSubpath()
        var other = Path()
        other.addArc(center: at(189, 42.5), radius: crease, startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        other.closeSubpath()
        c.fill(creases, with: .color(p.home.opacity(p.homeWash * 1.4)))
        c.fill(other, with: .color(p.away.opacity(p.awayWash * 1.4)))
        c.stroke(creases, with: .color(p.line), lineWidth: 1)
        c.stroke(other, with: .color(p.line), lineWidth: 1)
        c.drawLayer { layer in
            layer.clip(to: boards)
            layer.stroke(thin, with: .color(p.line), lineWidth: 1.1)
            // Blue lines and the centre line, stronger, in ink.
            var strong = Path()
            for x in [75.0, 125.0] {
                strong.move(to: at(x, 0))
                strong.addLine(to: at(x, 85))
            }
            layer.stroke(strong, with: .color(p.strong), lineWidth: 2.4)
            var centre = Path()
            centre.move(to: at(100, 0))
            centre.addLine(to: at(100, 85))
            layer.stroke(centre, with: .color(p.strong), style: StrokeStyle(lineWidth: 2.4, dash: [4, 3]))
        }
        for dot in [at(100, 42.5), at(31, 20.5), at(31, 64.5), at(169, 20.5), at(169, 64.5),
                    at(80, 20.5), at(80, 64.5), at(120, 20.5), at(120, 64.5)] {
            c.dot(dot, 2, p.strong)
        }
    }

    private func nets(_ c: inout GraphicsContext, goal: (SceneMoment, Double)?) {
        let depth = 4 * foot, width = 6 * foot
        for right in [false, true] {
            var ripple: CGFloat = 0
            if case let (moment, age)? = goal, (moment.side == .home) == right {
                ripple = SceneMath.ripple(age: age, after: 0.4, amplitude: depth * 0.6)
            }
            let goalLine = at(right ? 189 : 11, 42.5)
            Net.draw(&c, frame: frame, mouth: CGRect(x: right ? goalLine.x : goalLine.x - depth,
                                                     y: goalLine.y - width / 2, width: depth, height: width),
                     opensRight: right, ripple: ripple)
        }
    }

    private func puck(_ c: inout GraphicsContext, goal: (SceneMoment, Double)?) {
        let ice = rink.insetBy(dx: 26 * foot, dy: 10 * foot)
        let resting = frame.still || !frame.game.isLive
        var point = realPuck ?? (resting ? at(100, 42.5) : SceneMath.idle(frame, in: ice, pace: 1.35, reach: 0.28))
        var opacity = 1.0
        if case let (moment, age)? = goal {
            let right = moment.side == .home
            let target = at(right ? 191 : 9, 42.5)
            let from = SceneMath.idle(SceneFrame(size: frame.size, now: moment.at, game: frame.game, still: false,
                                             palette: frame.palette, motion: frame.motion), in: ice, pace: 1.35, reach: 0.28)
            switch age {
            case ..<0.4: point = SceneMath.mix(from, target, CGFloat(1 - pow(1 - age / 0.4, 2)))
            case ..<1.3: point = target
            case ..<1.6:
                point = target
                opacity = 1 - (age - 1.3) / 0.3
            case ..<1.8: opacity = 0
            default:
                let t = (age - 1.8) / 1.2
                point = SceneMath.mix(at(100, 42.5), point, SceneMath.ease(t))
                opacity = min(1, t * 3)
            }
        }
        let r = max(3, rink.height * 0.026)
        c.dot(CGPoint(x: point.x + 1, y: point.y + 1.5), r, frame.palette.shadow.opacity(opacity))
        c.dot(point, r, frame.palette.puck.opacity(opacity))
    }
}

// MARK: - Basketball

@MainActor
struct HardwoodPainter {
    let frame: SceneFrame

    private var size: CGSize { frame.size }
    /// An NBA court: 94 × 50 ft.
    private var court: CGRect {
        SceneMath.fit(94 / 50, in: CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.035, dy: size.height * 0.07))
    }
    private func at(_ x: Double, _ y: Double) -> CGPoint { SceneMath.at(x, y, in: court, length: 94, width: 50) }
    private var foot: CGFloat { court.width / 94 }
    /// The first team shoots at the right-hand hoop.
    private func hoopCentre(_ side: MatchSide) -> CGPoint { side == .home ? at(88.75, 25) : at(5.25, 25) }

    func paint(_ c: inout GraphicsContext) {
        c.sceneCard(frame)
        c.territory(frame, in: court)
        planks(&c)
        lines(&c)
        // Real shots from the play-by-play when there are any; otherwise
        // each basket's trail from an illustrative spot.
        if frame.game.currentPlays.isEmpty { shots(&c) } else { realShots(&c) }
        c.pulses(frame, field: court)
        ball(&c)
    }

    private func spot(_ play: LivePlay) -> CGPoint { at(play.x * 94, play.y * 50) }

    /// This period's shots where they were taken: made in colour, missed
    /// as rings. The newest flies to the rim as it arrives.
    private func realShots(_ c: inout GraphicsContext) {
        let plays = frame.game.currentPlays.filter { $0.kind != "free-throw" }
        for play in plays.suffix(60) {
            let age = frame.game.age(of: play, at: frame.now)
            let color = frame.palette.color(play.side)
            let point = spot(play)
            guard let age, age < 1.6 else {
                c.play(play, at: point, color: color, age: nil, scale: play.points ?? 0 >= 3 ? 1.15 : 1)
                continue
            }
            // In flight: the arc to the rim, then in (a ring) or out.
            let hoop = hoopCentre(play.side)
            let (path, along) = arc(from: point, to: hoop)
            let t = CGFloat(min(1, age / 0.75))
            c.stroke(path.trimmedPath(from: 0, to: t), with: .color(color.opacity(0.7)),
                     style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            c.play(play, at: point, color: color, age: age)
            if t < 1 {
                let lift = sin(Double.pi * Double(t)) * Double(size.height) * 0.07
                c.ball(frame, at: along(t), radius: max(3, size.height * 0.022), lift: CGFloat(lift), color: Color(white: 0.96))
            } else if play.scored {
                let k = (age - 0.75) / 0.85
                let ring = CGFloat(3 + 16 * k)
                c.stroke(Path(ellipseIn: CGRect(x: hoop.x - ring, y: hoop.y - ring, width: ring * 2, height: ring * 2)),
                         with: .color(color.opacity(0.8 * (1 - k))), lineWidth: 1.6)
            }
        }
    }

    /// The boards: faint lengthwise strips.
    private func planks(_ c: inout GraphicsContext) {
        var strips = Path()
        let count = 10
        for i in stride(from: 1, to: count, by: 2) {
            strips.addRect(CGRect(x: court.minX, y: court.minY + court.height * CGFloat(i) / CGFloat(count),
                                  width: court.width, height: court.height / CGFloat(count)))
        }
        c.fill(strips, with: .color(frame.palette.stripe))
    }

    private func lines(_ c: inout GraphicsContext) {
        let p = frame.palette
        var lines = Path()
        lines.addRect(court)
        lines.move(to: at(47, 0))
        lines.addLine(to: at(47, 50))
        let six = 6 * foot
        let centre = at(47, 25)
        lines.addEllipse(in: CGRect(x: centre.x - six, y: centre.y - six, width: six * 2, height: six * 2))
        var keys = Path()
        for left in [true, false] {
            let x0 = left ? 0.0 : 94.0
            let s = left ? 1.0 : -1.0
            let key = CGRect(origin: at(left ? 0 : 75, 17), size: CGSize(width: 19 * foot, height: 16 * foot))
            keys.addRect(key)
            lines.addRect(key)
            // The free-throw circle.
            let line = at(x0 + s * 19, 25)
            lines.addEllipse(in: CGRect(x: line.x - six, y: line.y - six, width: six * 2, height: six * 2))
            // The three-point line: straight in the corners, then an arc.
            let hoop = at(x0 + s * 5.25, 25)
            lines.move(to: at(x0, 3))
            lines.addLine(to: at(x0 + s * 14, 3))
            lines.move(to: at(x0, 47))
            lines.addLine(to: at(x0 + s * 14, 47))
            let theta = asin(22 / 23.75)
            var arc = Path()
            arc.addArc(center: hoop, radius: 23.75 * foot,
                       startAngle: .radians(left ? -theta : .pi - theta),
                       endAngle: .radians(left ? theta : .pi + theta), clockwise: false)
            lines.addPath(arc)
        }
        c.fill(keys, with: .color(p.tint))
        c.stroke(lines, with: .color(p.line), lineWidth: 1.2)
        // Backboards and rims.
        for side in [MatchSide.home, .away] {
            let hoop = hoopCentre(side)
            let boardX = hoop.x + (side == .home ? 1.25 : -1.25) * foot
            var board = Path()
            board.move(to: CGPoint(x: boardX, y: hoop.y - 3 * foot))
            board.addLine(to: CGPoint(x: boardX, y: hoop.y + 3 * foot))
            c.stroke(board, with: .color(p.post), lineWidth: 2)
            let rim = max(2.6, 0.9 * foot)
            c.stroke(Path(ellipseIn: CGRect(x: hoop.x - rim, y: hoop.y - rim, width: rim * 2, height: rim * 2)),
                     with: .color(p.post), lineWidth: 1.4)
        }
    }

    /// Where a basket was scored from: the free-throw line for one, inside
    /// the arc for two, beyond it for three. The feed doesn't say where, so
    /// the spot is made up, steadily, from the basket's place in the game.
    private func origin(of mark: ScoreMark, index: Int) -> CGPoint {
        let seed = UInt64(index &* 2_654_435_761 &+ 97)
        let hoop = hoopCentre(mark.side)
        let facing = mark.side == .home ? Double.pi : 0
        let distance: Double, spread: Double
        switch mark.points {
        case 1: return CGPoint(x: hoop.x + (mark.side == .home ? -1 : 1) * 13.75 * foot, y: hoop.y)
        case 3...:
            distance = 24.6
            spread = 1.1
        default:
            distance = 4 + 13 * SceneMath.unit(seed &* 7)
            spread = 1.35
        }
        let angle = facing + (SceneMath.unit(seed) - 0.5) * 2 * spread
        let point = CGPoint(x: hoop.x + CGFloat(cos(angle) * distance) * foot,
                            y: hoop.y + CGFloat(sin(angle) * distance) * foot)
        return CGPoint(x: point.x, y: min(court.maxY - 2 * foot, max(court.minY + 2 * foot, point.y)))
    }

    private func arc(from start: CGPoint, to end: CGPoint) -> (Path, (CGFloat) -> CGPoint) {
        let mid = SceneMath.mix(start, end, 0.5)
        let dx = end.x - start.x, dy = end.y - start.y
        let bend: CGFloat = 0.22
        let control = CGPoint(x: mid.x - dy * bend, y: mid.y + dx * bend)
        var path = Path()
        path.move(to: start)
        path.addQuadCurve(to: end, control: control)
        let point = { (t: CGFloat) -> CGPoint in
            let u = 1 - t
            return CGPoint(x: u * u * start.x + 2 * u * t * control.x + t * t * end.x,
                           y: u * u * start.y + 2 * u * t * control.y + t * t * end.y)
        }
        return (path, point)
    }

    /// The baskets seen this period, each a trail from where it was shot
    /// to the hoop, the newest drawn as it flies.
    private func shots(_ c: inout GraphicsContext) {
        let marks = frame.game.marks
        guard !marks.isEmpty else { return }
        let shape = frame.game.shape
        let periodNow = frame.game.progress(at: frame.now).flatMap { p in shape.map { Int(p * Double($0.periods) - 1e-6) } }
        let live = frame.moment(lasting: 1.6)
        for (index, mark) in marks.enumerated().suffix(30) {
            if let periodNow, let when = mark.progress, let shape,
               Int(when * Double(shape.periods) - 1e-6) != periodNow { continue }
            let start = origin(of: mark, index: index)
            let hoop = hoopCentre(mark.side)
            let (path, point) = arc(from: start, to: hoop)
            let color = frame.palette.color(mark.side)
            let isNewest = index == marks.count - 1
            if isNewest, case let (_, age)? = live {
                let t = CGFloat(min(1, age / 0.75))
                c.stroke(path.trimmedPath(from: 0, to: t), with: .color(color.opacity(0.75)),
                         style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                c.dot(start, 2.4, color)
                if t < 1 {
                    let lift = sin(Double.pi * Double(t)) * Double(size.height) * 0.07
                    c.ball(frame, at: point(t), radius: max(3, size.height * 0.022), lift: CGFloat(lift),
                           color: Color(white: 0.96))
                } else {
                    // Through the hoop: a ring opens and fades.
                    let k = (age - 0.75) / 0.85
                    let ring = CGFloat(3 + 16 * k)
                    c.stroke(Path(ellipseIn: CGRect(x: hoop.x - ring, y: hoop.y - ring, width: ring * 2, height: ring * 2)),
                             with: .color(color.opacity(0.8 * (1 - k))), lineWidth: 1.6)
                }
            } else {
                // Older baskets settle to a faint trail and a dot.
                let age = Double(marks.count - 1 - index)
                let fade = max(0.18, 0.5 - age * 0.02)
                c.stroke(path, with: .color(color.opacity(fade)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: [2.5, 2.5]))
                c.dot(start, mark.points >= 3 ? 2.6 : 2, color.opacity(min(1, fade + 0.3)))
            }
        }
    }

    /// The ball bounces about the half the market expects to score.
    private func ball(_ c: inout GraphicsContext) {
        if frame.moment(lasting: 0.75) != nil { return }
        // With real shots: the ball waits where the newest was taken,
        // dribbled, until the next arrives.
        if let newest = frame.game.currentPlays.last(where: { $0.kind != "free-throw" }) {
            if let age = frame.game.age(of: newest, at: frame.now), age < 1.6 { return }
            let resting = frame.still || !frame.game.isLive
            let bounce = resting ? 0 : CGFloat(abs(sin(frame.time * 5.2))) * size.height * 0.025
            let base = spot(newest)
            let point = CGPoint(x: base.x + (newest.side == .home ? -1 : 1) * 3 * foot, y: base.y)
            c.ball(frame, at: point, radius: max(3, size.height * 0.022), lift: bounce, color: Color(white: 0.96))
            return
        }
        let floor = court.insetBy(dx: court.width * 0.12, dy: court.height * 0.18)
        let resting = frame.still || !frame.game.isLive
        let point = resting ? at(47, 25) : SceneMath.idle(frame, in: floor, pace: 0.8, reach: 0.3)
        let bounce = resting ? 0 : CGFloat(abs(sin(frame.time * 5.2))) * size.height * 0.03
        c.ball(frame, at: point, radius: max(3, size.height * 0.022), lift: bounce, color: Color(white: 0.96))
    }
}

// MARK: - Tennis

@MainActor
struct CourtPainter {
    let frame: SceneFrame

    private var size: CGSize { frame.size }
    /// A doubles court, 78 × 36 ft, with room behind the baselines.
    private var court: CGRect {
        SceneMath.fit(78 / 36, in: CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.12, dy: size.height * 0.17))
    }
    private func at(_ x: Double, _ y: Double) -> CGPoint { SceneMath.at(x, y, in: court, length: 78, width: 36) }
    private var foot: CGFloat { court.width / 78 }

    /// How long one shot takes, net to net.
    private let shot = 1.15

    func paint(_ c: inout GraphicsContext) {
        c.sceneCard(frame)
        c.territory(frame)
        surface(&c)
        lines(&c)
        c.pulses(frame, field: court)
        if case let (moment, age)? = frame.moment(lasting: 2.6), moment.kind == .hold || moment.kind == .breakOfServe || moment.kind == .set {
            winner(&c, moment: moment, age: age)
        } else {
            rally(&c)
        }
    }

    private func surface(_ c: inout GraphicsContext) {
        c.fill(Path(court), with: .color(frame.palette.tint))
    }

    private func lines(_ c: inout GraphicsContext) {
        let p = frame.palette
        var lines = Path()
        lines.addRect(court)
        // Singles sidelines, service lines and the centre service line.
        for y in [4.5, 31.5] {
            lines.move(to: at(0, y))
            lines.addLine(to: at(78, y))
        }
        for x in [18.0, 60.0] {
            lines.move(to: at(x, 4.5))
            lines.addLine(to: at(x, 31.5))
        }
        lines.move(to: at(18, 18))
        lines.addLine(to: at(60, 18))
        for x in [0.0, 78.0] {
            lines.move(to: at(x, 18))
            lines.addLine(to: at(x + (x == 0 ? 1 : -1), 18))
        }
        c.stroke(lines, with: .color(p.strong), lineWidth: 1.2)
        // The net, past the sidelines to its posts, with a soft shadow.
        let top = at(39, -3), bottom = at(39, 39)
        c.fill(Path(CGRect(x: top.x + 1, y: top.y, width: 3, height: bottom.y - top.y)), with: .color(p.shadow.opacity(0.5)))
        var net = Path()
        net.move(to: top)
        net.addLine(to: bottom)
        c.stroke(net, with: .color(p.post), lineWidth: 2)
        c.dot(top, 2.2, p.post)
        c.dot(bottom, 2.2, p.post)
    }

    /// The rally's n-th shot: where it's hit from and where it lands.
    private func plan(_ n: Int) -> (hit: CGPoint, land: CGPoint, fromHome: Bool) {
        let fromHome = n % 2 == 0
        let seed = UInt64(bitPattern: Int64(n)) &* 0x9E37_79B9 &+ 11
        let lean = frame.lean
        // The favourite's shots land a little deeper.
        let depth = 0.55 + 0.3 * SceneMath.unit(seed) + (fromHome ? lean : -lean) * 0.08
        let hitY = 8 + 20 * SceneMath.unit(seed &* 3)
        let landY = 7 + 22 * SceneMath.unit(seed &* 5)
        let hitX = fromHome ? -2 - 3 * SceneMath.unit(seed &* 7) : 80 + 3 * SceneMath.unit(seed &* 7)
        let landX = fromHome ? 39 + 39 * min(0.96, depth) : 39 - 39 * min(0.96, depth)
        return (at(hitX, hitY), at(landX, landY), fromHome)
    }

    private func rally(_ c: inout GraphicsContext) {
        let resting = frame.still || !frame.game.isLive
        if resting {
            player(&c, .home, at(-3, 18))
            player(&c, .away, at(81, 18))
            if frame.game.isLive || frame.still, frame.game.serving != nil {
                let server = frame.game.serving == .home ? at(-1.5, 20) : at(79.5, 16)
                c.ball(frame, at: server, radius: ballRadius)
            }
            return
        }
        let t = frame.time / shot
        let n = Int(floor(t))
        let u = t - floor(t)
        let now = plan(n), next = plan(n + 1)
        // The ball: up off the racket, down on the far court, then up to
        // the next hitter.
        let bounce = 0.68
        let point: CGPoint
        let lift: CGFloat
        if u < bounce {
            let k = u / bounce
            point = SceneMath.mix(now.hit, now.land, CGFloat(k))
            lift = CGFloat(sin(Double.pi * k)) * size.height * 0.08
        } else {
            let k = (u - bounce) / (1 - bounce)
            point = SceneMath.mix(now.land, next.hit, CGFloat(k))
            lift = CGFloat(sin(Double.pi * k)) * size.height * 0.035
        }
        // Each player drifts towards where they'll hit next.
        func position(_ home: Bool) -> CGPoint {
            let mine = (n % 2 == 0) == home ? n : n + 1
            let last = plan(mine - 2).hit, coming = plan(mine).hit
            let span = 2.0
            let k = min(1, max(0, (t - Double(mine - 2)) / span))
            return SceneMath.mix(last, coming, SceneMath.ease(k))
        }
        player(&c, .home, position(true))
        player(&c, .away, position(false))
        // The bounce leaves a mark for a moment.
        if u > bounce {
            let k = (u - bounce) / (1 - bounce)
            c.stroke(Path(ellipseIn: CGRect(x: now.land.x - 3, y: now.land.y - 1.6, width: 6, height: 3.2)),
                     with: .color(frame.palette.ball.opacity(0.6 * (1 - k))), lineWidth: 1)
        }
        c.ball(frame, at: point, radius: ballRadius, lift: lift, color: Color(white: 0.97))
    }

    private var ballRadius: CGFloat { max(2.6, size.height * 0.018) }

    /// A game or set won: the winner's shot lands deep on the other side
    /// and runs on out of reach.
    private func winner(_ c: inout GraphicsContext, moment: SceneMoment, age: Double) {
        let home = moment.side == .home
        let hit = at(home ? -2 : 80, 22)
        let land = at(home ? 72 : 6, 31)
        let away = at(home ? 86 : -8, 36)
        player(&c, .home, home ? hit : at(-1, 12))
        player(&c, .away, home ? at(79, 12) : hit)
        let point: CGPoint, lift: CGFloat
        var opacity = 1.0
        if age < 0.6 {
            let k = age / 0.6
            point = SceneMath.mix(hit, land, CGFloat(k))
            lift = CGFloat(sin(Double.pi * k)) * size.height * 0.08
        } else {
            let k = min(1, (age - 0.6) / 1.0)
            point = SceneMath.mix(land, away, CGFloat(1 - pow(1 - k, 2)))
            lift = CGFloat(sin(Double.pi * min(1, k * 1.4))) * size.height * 0.03
            opacity = 1 - max(0, (age - 1.6) / 0.6)
        }
        if age > 0.6 {
            let k = min(1, (age - 0.6) / 1.2)
            let ring = CGFloat(3 + 14 * k)
            c.stroke(Path(ellipseIn: CGRect(x: land.x - ring, y: land.y - ring * 0.55, width: ring * 2, height: ring * 1.1)),
                     with: .color(frame.palette.color(moment.side).opacity(0.85 * (1 - k))), lineWidth: 1.6)
        }
        c.ball(frame, at: point, radius: ballRadius, lift: lift, opacity: max(0, opacity), color: Color(white: 0.97))
        if moment.kind != .hold {
            c.burst(frame, at: land, side: moment.side, progress: (age - 0.6) / 0.9, reach: court.height * 0.22,
                    facing: home ? 0 : .pi, spread: .pi * 1.6)
        }
    }

    private func player(_ c: inout GraphicsContext, _ side: MatchSide, _ point: CGPoint) {
        let r = max(4.5, court.height * 0.06)
        c.dot(CGPoint(x: point.x + 1.5, y: point.y + r * 0.7), r * 0.9, frame.palette.shadow.opacity(0.7))
        c.dot(point, r + 1.5, frame.palette.base)
        c.dot(point, r, frame.palette.color(side))
        if frame.game.isLive, frame.game.serving == side {
            c.stroke(Path(ellipseIn: CGRect(x: point.x - r - 4, y: point.y - r - 4, width: (r + 4) * 2, height: (r + 4) * 2)),
                     with: .color(frame.palette.color(side).opacity(0.5)), lineWidth: 1)
        }
    }
}

// MARK: - American football

@MainActor
struct GridironPainter {
    let frame: SceneFrame

    private var size: CGSize { frame.size }
    /// 120 × 53⅓ yards, end zones included.
    private var field: CGRect {
        SceneMath.fit(120 / (160.0 / 3), in: CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.03, dy: size.height * 0.07))
    }
    private func at(_ x: Double, _ y: Double) -> CGPoint { SceneMath.at(x, y, in: field, length: 120, width: 160.0 / 3) }
    private var yard: CGFloat { field.width / 120 }
    /// The field of play between the goal lines.
    private var play: CGRect { CGRect(origin: at(10, 0), size: CGSize(width: 100 * yard, height: field.height)) }

    func paint(_ c: inout GraphicsContext) {
        c.sceneCard(frame)
        c.territory(frame, in: field)
        let score = frame.moment(lasting: 3.0).flatMap { m -> (SceneMoment, Double)? in
            ([.touchdown, .fieldGoal, .extraPoint, .safety] as [SceneMoment.Kind]).contains(m.0.kind) ? m : nil
        }
        endZones(&c, score: score)
        lines(&c)
        c.pulses(frame, field: play)
        if let spot = frame.game.field, score == nil {
            drive(&c, spot)
        } else {
            ball(&c, score: score)
        }
    }

    /// The ball where it really is, from ESPN's play-by-play: the drive so
    /// far as a band, the line of scrimmage, the line to gain in gold, and
    /// the latest play's run from where it started to where it ended.
    private func drive(_ c: inout GraphicsContext, _ spot: FieldSpot) {
        let p = frame.palette
        let mid = 160.0 / 6
        let color = p.color(spot.side)
        let ballX = spot.ball * 120
        if let start = spot.driveStart {
            let from = at(min(start, spot.ball) * 120, mid - 1.4), to = at(max(start, spot.ball) * 120, mid + 1.4)
            c.fill(Path(roundedRect: CGRect(x: from.x, y: from.y, width: to.x - from.x, height: to.y - from.y),
                        cornerRadius: (to.y - from.y) / 2), with: .color(color.opacity(0.3)))
        }
        var scrimmage = Path()
        scrimmage.move(to: at(ballX, 0.6))
        scrimmage.addLine(to: at(ballX, 160.0 / 3 - 0.6))
        c.stroke(scrimmage, with: .color(p.post), lineWidth: 1.4)
        if let gain = spot.firstDown, abs(gain - spot.ball) > 0.002 {
            var line = Path()
            line.move(to: at(gain * 120, 0.6))
            line.addLine(to: at(gain * 120, 160.0 / 3 - 0.6))
            c.stroke(line, with: .color(p.gain), lineWidth: 1.8)
        }
        // The newest play: the ball travels from its start to its end.
        var ballAt = at(ballX, mid)
        var lift: CGFloat = 0
        if let newest = frame.game.plays.last, let age = frame.game.age(of: newest, at: frame.now), age < 0.9,
           let end = newest.toX {
            let k = SceneMath.ease(age / 0.9)
            ballAt = SceneMath.mix(at(newest.x * 120, mid), at(end * 120, mid), k)
            if ["pass", "kick", "punt"].contains(newest.kind) {
                lift = CGFloat(sin(Double.pi * age / 0.9)) * size.height * 0.12
            }
        }
        if !frame.still, frame.game.isLive {
            chevrons(&c, at: ballAt, towardsRight: spot.side == .home, color: color)
        }
        football(&c, at: ballAt, lift: lift, opacity: 1)
    }

    /// Each end zone in the colour of the side that defends it; it lights
    /// up in the scorer's when a touchdown lands.
    private func endZones(_ c: inout GraphicsContext, score: (SceneMoment, Double)?) {
        let p = frame.palette
        for home in [true, false] {
            let zone = CGRect(origin: at(home ? 0 : 110, 0), size: CGSize(width: 10 * yard, height: field.height))
            // A little stronger than the side's half, so the zone reads.
            c.fill(Path(zone), with: .color(p.color(home ? .home : .away).opacity((home ? p.homeWash : p.awayWash) * 1.5)))
            if case let (moment, age)? = score, moment.kind == .touchdown || moment.kind == .safety,
               (moment.side == .home) != home {
                let k = max(0, (age - 0.8) / 1.6)
                let glow = k < 1 ? (1 - k) * (0.5 + 0.5 * cos(k * 12)) : 0
                c.fill(Path(zone), with: .color(p.color(moment.side).opacity(0.55 * glow)))
            }
        }
    }

    private func lines(_ c: inout GraphicsContext) {
        let p = frame.palette
        var thin = Path(), strong = Path(), hashes = Path()
        for x in stride(from: 15, through: 105, by: 5) {
            if x % 10 == 0 {
                strong.move(to: at(Double(x), 0))
                strong.addLine(to: at(Double(x), 160.0 / 3))
            } else {
                thin.move(to: at(Double(x), 0))
                thin.addLine(to: at(Double(x), 160.0 / 3))
            }
        }
        for x in [10.0, 110.0] {
            strong.move(to: at(x, 0))
            strong.addLine(to: at(x, 160.0 / 3))
        }
        // Hash marks every yard, in two rows and along each sideline.
        for x in 11...109 where x % 5 != 0 {
            for y in [1.0, 23.6, 29.73, 160.0 / 3 - 1] {
                hashes.move(to: at(Double(x), y - 0.6))
                hashes.addLine(to: at(Double(x), y + 0.6))
            }
        }
        c.stroke(thin, with: .color(p.line), lineWidth: 0.9)
        c.stroke(hashes, with: .color(p.line), lineWidth: 0.7)
        c.stroke(strong, with: .color(p.strong), lineWidth: 1.2)
        c.stroke(Path(field), with: .color(p.strong), lineWidth: 1.4)
        // Yard numbers, small, both sides of the field.
        let fontSize = max(7, field.height * 0.085)
        for x in stride(from: 20, through: 100, by: 10) {
            let number = 50 - abs(60 - x)
            // A fixed size: the numbers belong to the drawing, not the text.
            let text = Text("\(number)").font(.custom(BrandFont.UI.medium.rawValue, fixedSize: fontSize).monospacedDigit())
                .foregroundStyle(p.strong)
            c.draw(text, at: at(Double(x), 9))
            c.draw(text, at: at(Double(x), 160.0 / 3 - 9))
        }
        // The goalposts at the back of each end zone, from above.
        for x in [0.0, 120.0] {
            var post = Path()
            post.move(to: at(x, 160.0 / 6 - 3.08))
            post.addLine(to: at(x, 160.0 / 6 + 3.08))
            c.stroke(post, with: .color(p.post), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
    }

    /// The ball: about midfield while play goes on, with chevrons showing
    /// which way the side with it attacks. The feed says who has the ball,
    /// not where, so it stays near the middle.
    private func ball(_ c: inout GraphicsContext, score: (SceneMoment, Double)?) {
        let p = frame.palette
        let middle = play.insetBy(dx: play.width * 0.22, dy: play.height * 0.22)
        let resting = frame.still || !frame.game.isLive
        var point = resting ? at(60, 160.0 / 6) : SceneMath.idle(frame, in: middle, pace: 0.6, reach: 0.18)
        var lift: CGFloat = 0
        var opacity = 1.0
        if case let (moment, age)? = score {
            // The scorer attacks: right for the first team, left for the second.
            let right = moment.side == .home
            let kick = moment.kind == .fieldGoal || moment.kind == .extraPoint
            let target = kick ? at(right ? 120 : 0, 160.0 / 6) : at(right ? 115 : 5, 160.0 / 6 + 6)
            let from = kick ? at(right ? (moment.kind == .extraPoint ? 95 : 82) : (moment.kind == .extraPoint ? 25 : 38), 160.0 / 6)
                : SceneMath.idle(SceneFrame(size: frame.size, now: moment.at, game: frame.game, still: false,
                                        palette: p, motion: frame.motion), in: middle, pace: 0.6, reach: 0.18)
            switch age {
            case ..<0.8:
                let k = age / 0.8
                point = SceneMath.mix(from, target, kick ? CGFloat(k) : SceneMath.ease(k))
                lift = kick ? CGFloat(sin(Double.pi * k)) * size.height * 0.18 : 0
            case ..<1.6:
                point = target
                if kick {
                    let k = (age - 0.8) / 0.8
                    let ring = CGFloat(3 + 14 * k)
                    c.stroke(Path(ellipseIn: CGRect(x: target.x - ring, y: target.y - ring, width: ring * 2, height: ring * 2)),
                             with: .color(p.color(moment.side).opacity(0.85 * (1 - k))), lineWidth: 1.6)
                }
            case ..<1.9:
                point = target
                opacity = 1 - (age - 1.6) / 0.3
            case ..<2.1: opacity = 0
            default:
                let k = (age - 2.1) / 0.9
                point = SceneMath.mix(at(60, 160.0 / 6), point, SceneMath.ease(k))
                opacity = min(1, k * 3)
            }
            if !kick {
                c.burst(frame, at: target, side: moment.side, progress: (age - 0.8) / 0.9, reach: field.height * 0.25,
                        facing: right ? .pi : 0, spread: .pi * 1.4)
            }
        } else if !resting, let side = frame.game.possession {
            chevrons(&c, at: point, towardsRight: side == .home, color: p.color(side))
        }
        guard opacity > 0 else { return }
        football(&c, at: point, lift: lift, opacity: opacity)
    }

    /// A ball from above: a long oval with its laces, and its shadow.
    private func football(_ c: inout GraphicsContext, at point: CGPoint, lift: CGFloat, opacity: Double) {
        let p = frame.palette
        let length = max(7, field.height * 0.1), width = length * 0.58
        let body = CGRect(x: point.x - length / 2, y: point.y - lift - width / 2, width: length, height: width)
        c.fill(Path(ellipseIn: CGRect(x: point.x - length / 2 + 1.5, y: point.y + width * 0.2, width: length, height: width * 0.7)),
               with: .color(p.shadow.opacity(opacity)))
        c.fill(Path(ellipseIn: body), with: .color(p.ball.opacity(opacity)))
        c.stroke(Path(ellipseIn: body), with: .color(p.ballEdge.opacity(opacity)), lineWidth: 0.8)
        var laces = Path()
        laces.move(to: CGPoint(x: body.midX - length * 0.18, y: body.midY))
        laces.addLine(to: CGPoint(x: body.midX + length * 0.18, y: body.midY))
        c.stroke(laces, with: .color(p.ballEdge.opacity(opacity)), lineWidth: 0.8)
    }

    private func chevrons(_ c: inout GraphicsContext, at point: CGPoint, towardsRight: Bool, color: Color) {
        let s: CGFloat = towardsRight ? 1 : -1
        let h = field.height * 0.07
        for i in 0..<3 {
            let phase = (frame.time * 1.4 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1)
            let x = point.x + s * (field.height * 0.12 + CGFloat(i) * h * 0.9)
            var chevron = Path()
            chevron.move(to: CGPoint(x: x, y: point.y - h / 2))
            chevron.addLine(to: CGPoint(x: x + s * h * 0.5, y: point.y))
            chevron.addLine(to: CGPoint(x: x, y: point.y + h / 2))
            c.stroke(chevron, with: .color(color.opacity(0.35 + 0.55 * (1 - phase))),
                     style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
    }
}
