import SwiftUI
import PulseCore

/// A market seen as two people's sides: a name, a chance and a colour each.
struct SideMatch: Equatable, Identifiable {
    let event: Event
    let market: Market
    var id: String { market.id }

    init?(event: Event, market: Market) {
        guard market.outcomeLabels.count == 2 else { return nil }
        self.event = event
        self.market = market
    }

    /// The team on a side, when the market is a game between two.
    private func gameSide(_ side: CallSide) -> GameSide? {
        event.gameSides.first { $0.market.id == market.id && $0.buysFirstOutcome == (side == .yes) && $0.kind != .draw }
    }

    func label(_ side: CallSide) -> String { gameSide(side).map(\.label).flatMap { isPlain ? nil : $0 } ?? market.outcomeLabels[side.index] }

    /// "Will Arsenal win?" is a yes or no, not two teams.
    private var isPlain: Bool { market.outcomeLabels[0].lowercased() == "yes" }

    func chance(_ side: CallSide) -> Double? {
        market.yesProbability.map { side == .yes ? $0 : 1 - $0 }
    }

    func odds(_ side: CallSide, _ format: OddsFormat) -> String? {
        guard let first = market.yesProbability else { return nil }
        if format == .percent { return side == .yes ? Format.probability(first) : Format.complementProbability(first) }
        return format.format(side == .yes ? first : 1 - first)
    }

    func tone(_ side: CallSide) -> Color {
        let pair = MatchTones.pair(gameSide(.yes)?.team?.color, isPlain ? nil : gameSide(.no)?.team?.color)
        return Color(hex: side == .yes ? pair.first : pair.second)
    }

    /// What it's about: the match, or the question.
    var title: String { isPlain ? (market.question ?? event.displayTitle) : event.displayTitle }

    /// Too late to pick: it has closed, or the price says it's settled.
    var isOver: Bool {
        if market.closed == true || event.closed == true || event.ended == true { return true }
        return market.yesProbability.map { $0 >= 0.99 || $0 <= 0.01 } ?? false
    }

    func request(_ side: CallSide) -> TradeRequest? {
        guard market.isTradable, let token = side == .yes ? market.yesTokenId : market.noTokenId else { return nil }
        return TradeRequest(event: event, market: market, tokenId: token,
                            outcomeLabel: market.outcomeLabels[side.index], isYes: side == .yes)
    }
}

/// One person's half: who, what they say, and its chance.
struct SideHalf: View {
    /// "Sam", "You", or nil while nobody has it.
    let who: String?
    let says: String
    let odds: String?
    let tone: Color
    var isLit = true
    let edge: HorizontalAlignment
    var seed: String?
    var isYou = false

    var body: some View {
        VStack(alignment: edge, spacing: Layout.Space.xs) {
            Group {
                if who == nil {
                    // An empty seat, drawn as one.
                    Circle().strokeBorder(.white.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                } else if isYou {
                    AccountAvatar(size: 72)
                } else {
                    PatternAvatar(style: .make(seed: seed ?? who ?? "", variant: 0), size: 72)
                }
            }
            .frame(width: 72, height: 72)
            .padding(.bottom, Layout.Space.l)
            Text(who ?? "Open")
                .font(Typography.bodyMedium)
                .foregroundStyle(.white.opacity(0.84))
                .lineLimit(1)
            Text(says)
                .font(Typography.hero)
                .tracking(Typography.displayTracking)
                .lineLimit(3)
                .minimumScaleFactor(0.55)
                .multilineTextAlignment(edge == .leading ? .leading : .trailing)
            if let odds {
                Text(odds)
                    .font(Typography.title.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.84))
                    .contentTransition(.numericText())
                    .padding(.top, Layout.Space.xs)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Layout.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment(horizontal: edge, vertical: .center))
        .opacity(isLit ? 1 : 0.8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([who ?? "Open side", says, odds].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Your first name, for the friend's screen.
struct FriendNameField: View {
    @Binding var name: String
    var ink: Color = Brand.ink
    var fill: Color = Brand.card

    var body: some View {
        TextField("", text: $name, prompt: Text("Your first name").foregroundColor(ink.opacity(0.5)))
            .font(Typography.bodyMedium)
            .foregroundStyle(ink)
            .tint(ink)
            .textContentType(.givenName)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .padding(.horizontal, Layout.Space.l)
            .frame(minHeight: 52)
            .background(Capsule().fill(fill))
            .accessibilityLabel("Your first name")
            .onChange(of: name) { _, value in
                if value.count > FriendName.limit { name = String(value.prefix(FriendName.limit)) }
            }
    }
}

/// You against one friend, as a cut bar.
struct FriendScoreBar: View {
    let score: FriendScore
    var ink: Color = Brand.ink
    var rest: Color = Brand.hairline

    var body: some View {
        let total = score.you + score.them
        GeometryReader { geo in
            HStack(spacing: total > 0 && score.you > 0 && score.them > 0 ? 4 : 0) {
                if total == 0 {
                    Capsule().fill(rest)
                } else {
                    if score.you > 0 {
                        Capsule().fill(Brand.markLilac)
                            .frame(width: score.them == 0 ? geo.size.width : (geo.size.width - 4) * Double(score.you) / Double(total))
                    }
                    if score.them > 0 { Capsule().fill(rest) }
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}
