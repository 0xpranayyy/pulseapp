import SwiftUI
import PulseCore

/// Pick your side of a market and send the other one to a friend.
struct SendSideView: View {
    let match: SideMatch
    var start: CallSide = .yes

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.oddsFormat) private var format
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var side: CallSide?
    /// One key per sheet: sending the same pick to two friends is one pick.
    @State private var key = SideLink.newKey()

    private var chosen: CallSide { side ?? start }
    private var link: SideLink? {
        guard let name = environment.sides.cleanName else { return nil }
        return SideLink(eventId: match.event.id, marketId: match.market.id, side: chosen, name: name,
                        key: key)
    }

    var body: some View {
        @Bindable var store = environment.sides
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.xl) {
                    VStack(alignment: .leading, spacing: Layout.Space.s) {
                        Text("Which side are you on?")
                            .font(Typography.hero)
                            .tracking(Typography.displayTracking)
                            .foregroundStyle(Brand.ink)
                        Text(match.title)
                            .font(Typography.body)
                            .foregroundStyle(Brand.inkSecondary)
                    }
                    HStack(spacing: 6) {
                        half(.yes, .leading)
                        half(.no, .trailing)
                    }
                    .frame(height: 250)
                    .background(CutField.ink)
                    .clipShape(RoundedRectangle(cornerRadius: MatchCard.radius, style: .continuous))
                    .environment(\.colorScheme, .dark)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    VStack(alignment: .leading, spacing: Layout.Space.m) {
                        FriendNameField(name: $store.name)
                        Text("They see your first name, this market and your side. Never an amount or your wallet.")
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.inkTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.s)
                .padding(.bottom, Layout.Space.xl)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .background(Brand.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { footer }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
        }
    }

    private func half(_ option: CallSide, _ edge: HorizontalAlignment) -> some View {
        let isMine = option == chosen
        return Button {
            guard !isMine else { return }
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
            // A new side is a new pick: links already sent keep their own.
            key = SideLink.newKey()
            withAnimation(reduceMotion ? nil : Motion.standard) { side = option }
        } label: {
            SideHalf(who: isMine ? "You" : "Your friend", says: match.label(option), odds: match.odds(option, format),
                     tone: match.tone(option), isLit: isMine, edge: edge, seed: "friend", isYou: isMine)
                .background {
                    Rectangle().fill(match.tone(option)).opacity(isMine ? 1 : 0.34)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isMine ? [.isSelected] : [])
        .accessibilityHint(isMine ? "" : "Makes this your side")
    }

    private var footer: some View {
        Group {
            if let link {
                ShareLink(item: link.url,
                          message: Text(SideWords.invite(mine: match.label(chosen), title: match.title))) {
                    Text("Send the other side")
                }
                .buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent))
                // Sharing doesn't report back, so opening the share sheet counts as sent.
                .simultaneousGesture(TapGesture().onEnded { environment.sides.send(link, on: match) })
            } else {
                Button("Send the other side") {}
                    .buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent))
                    .disabled(true)
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.vertical, Layout.Space.m)
        .frame(maxWidth: .infinity)
        .background(Brand.canvas.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}
