import SwiftUI
import PulseCore

/// A friend's link, opened: their half of the market is taken and yours is
/// waiting. Taking it is free. A trade is offered after, never before, and
/// it is an ordinary one of your own.
struct OtherSideView: View {
    let link: SideLink
    let close: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.oddsFormat) private var format

    private enum Phase: Equatable {
        case loading, ready(SideMatch), missing, failed(ScreenProblem)
        var match: SideMatch? { if case .ready(let match) = self { match } else { nil } }
    }

    /// What this link is, to whoever opened it.
    private enum Kind { case invite, mine, reply, strayReply }

    @State private var phase: Phase = .loading
    @State private var kind: Kind = .invite
    @State private var isIn = false
    @State private var trade: TradeRequest?
    @State private var arrived = false

    private var store: FriendSidesStore { environment.sides }
    private var haptics: Bool { environment.settings.hapticsEnabled }
    private var theirs: CallSide { kind == .mine ? link.side.other : link.side }
    private var yours: CallSide { theirs.other }

    var body: some View {
        Group {
            switch phase {
            case .ready(let match) where kind != .strayReply: split(match)
            default: notice
            }
        }
        .background((phase.match != nil && kind != .strayReply ? CutField.ink : Brand.canvas).ignoresSafeArea())
        .animation(Motion.standard, value: phase)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .task { await load() }
        .sheet(item: $trade) { request in
            TradeSheet(request: request)
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
        }
    }

    // MARK: The split

    private func split(_ match: SideMatch) -> some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 0) {
                    SideHalf(who: kind == .mine ? nil : link.name, says: match.label(theirs),
                             odds: match.odds(theirs, format), tone: match.tone(theirs),
                             isLit: kind != .mine, edge: .leading, seed: link.name)
                        .offset(x: arrived || reduceMotion ? 0 : -40)
                    SideHalf(who: isIn || kind == .mine ? "You" : nil, says: match.label(yours),
                             odds: match.odds(yours, format), tone: match.tone(yours),
                             isLit: isIn || kind == .mine, edge: .trailing, isYou: true)
                        .offset(x: arrived || reduceMotion ? 0 : 40)
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .frame(maxHeight: .infinity)
            .padding(.top, 56)
            panel(match)
        }
        .background { field(match) }
        .overlay(alignment: .top) { topBar }
        .environment(\.colorScheme, .dark)
        .statusBarHidden(false)
    }

    /// Their half in full colour. Yours is only a hint of it until you're in.
    private func field(_ match: SideMatch) -> some View {
        HStack(spacing: 6) {
            Rectangle().fill(match.tone(theirs)).opacity(kind == .mine ? 0.34 : 1)
            Rectangle().fill(match.tone(yours).opacity(0.34))
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        Rectangle().fill(match.tone(yours))
                            .frame(width: isIn || kind == .mine ? geo.size.width : 0)
                    }
                }
        }
        .background(CutField.ink)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var topBar: some View {
        HStack {
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Close", action: close)
            Spacer()
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.xs)
    }

    // MARK: The panel

    private func panel(_ match: SideMatch) -> some View {
        VStack(spacing: Layout.Space.l) {
            VStack(spacing: Layout.Space.s) {
                Text(headline(match))
                    .font(Typography.title)
                    .tracking(Typography.displayTracking)
                    .foregroundStyle(Brand.ink)
                    .contentTransition(.opacity)
                Text(detail(match))
                    .font(Typography.callout)
                    .foregroundStyle(Brand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            actions(match)
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.xl)
        .padding(.bottom, Layout.Space.l)
        .frame(maxWidth: .infinity)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Layout.Radius.xlarge, topTrailingRadius: Layout.Radius.xlarge, style: .continuous)
                .fill(CutField.ink)
                .ignoresSafeArea(edges: .bottom)
        }
        .animation(reduceMotion ? nil : Motion.standard, value: isIn)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func headline(_ match: SideMatch) -> String {
        switch kind {
        case .reply: return "\(link.name) is in."
        case .mine: return "This one’s yours."
        case .invite, .strayReply:
            if isIn { return "You’re in." }
            return match.isOver ? "Too late for this one." : SideWords.says(link.name, match.label(theirs))
        }
    }

    private func detail(_ match: SideMatch) -> String {
        switch kind {
        case .mine: return "Send it to a friend. They open the other half."
        case .reply: return "\(match.title). Whoever’s right scores a point."
        case .invite, .strayReply:
            if isIn { return "\(match.title). Whoever’s right scores a point." }
            return match.isOver ? "\(match.title) is already settled." : "\(match.title). It’s free, and no money moves."
        }
    }

    @ViewBuilder private func actions(_ match: SideMatch) -> some View {
        @Bindable var store = environment.sides
        if kind == .mine {
            shareButton("Send it", link: link, words: SideWords.invite(mine: match.label(link.side), title: match.title))
        } else if kind == .invite, !isIn {
            if match.isOver {
                Button("Close", action: close).buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent))
            } else {
                Button(SideWords.take(match.label(yours))) { take(match) }
                    .buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent))
                Button("Not now", action: close).buttonStyle(.text)
            }
        } else {
            if kind == .invite {
                if store.cleanName == nil || asksName {
                    FriendNameField(name: $store.name, fill: Brand.cardSunken)
                        .onAppear { asksName = true }
                }
                if let name = store.cleanName, let reply = link.reply(from: name) {
                    shareButton("Tell \(link.name) you’re in", link: reply,
                                words: SideWords.reply(mine: match.label(yours), title: match.title))
                } else {
                    Button("Tell \(link.name) you’re in") {}
                        .buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent))
                        .disabled(true)
                }
            } else {
                Button("Done", action: close).buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent))
            }
            if let request = match.request(yours), !match.isOver {
                Button("Buy \(match.label(yours)) on Polymarket") { trade = request }.buttonStyle(.text)
            }
        }
    }

    /// Stays up while a name is being typed, instead of leaving at its first letter.
    @State private var asksName = false

    private func shareButton(_ title: String, link: SideLink, words: String) -> some View {
        ShareLink(item: link.url, message: Text(words)) { Text(title) }
            .buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent))
    }

    // MARK: Loading and trouble

    @ViewBuilder private var notice: some View {
        VStack {
            switch phase {
            case .loading:
                ProgressView().accessibilityLabel("Opening your friend’s pick")
            case .failed(let problem):
                StateView.problem(problem) { Task { await load() } }
            default:
                if kind == .strayReply {
                    StateView(icon: "person.2", title: "This answer has no match",
                              message: "\(link.name) answered a pick that isn’t on this iPhone. It may have been sent from another one, or deleted.",
                              actionTitle: "Close", action: close, mood: .hmm)
                } else {
                    StateView(icon: "questionmark.circle", title: "That market is gone",
                              message: "Polymarket no longer lists the market in this link.",
                              actionTitle: "Close", action: close, mood: .hmm)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { topBar }
    }

    private func load() async {
        if link.isReply {
            kind = store.accept(link) == nil ? .strayReply : .reply
            isIn = kind == .reply
        } else if store.journal.isMine(link) {
            kind = .mine
        } else {
            isIn = store.journal.hasTaken(link)
        }
        guard kind != .strayReply else { phase = .missing; return }
        phase = .loading
        do {
            if let match = try await store.match(eventId: link.eventId, marketId: link.marketId) {
                phase = .ready(match)
                withAnimation(Motion.expressive) { arrived = true }
                if kind == .reply { Haptics.celebrate(enabled: haptics) } else { Haptics.arrive(enabled: haptics) }
                #if DEBUG
                if ScreenshotRoute.is("side-taken") {
                    try? await Task.sleep(for: .seconds(1))
                    take(match)
                }
                #endif
            } else {
                phase = .missing
            }
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(ScreenProblem(error, fallback: "Your friend’s pick didn’t open. Try again."))
        }
    }

    /// Your colour floods in from the cut.
    private func take(_ match: SideMatch) {
        store.take(link, on: match)
        Haptics.success(enabled: haptics)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.55)) { isIn = true }
        AccessibilityNotification.Announcement("You’re in. You say \(match.label(yours)).").post()
    }
}
