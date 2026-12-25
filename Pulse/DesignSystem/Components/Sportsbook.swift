import SwiftUI
import PulseCore

// The pieces markets and games are drawn with on Home and Live: a price you
// can press that fills as far as its chance, a league's icon, and the tabs
// and header that sit over those screens.

// MARK: - Odds format

private struct OddsFormatKey: EnvironmentKey {
    static let defaultValue: OddsFormat = .percent
}

extension EnvironmentValues {
    /// How prices are written on outcome buttons, from Settings.
    var oddsFormat: OddsFormat {
        get { self[OddsFormatKey.self] }
        set { self[OddsFormatKey.self] = newValue }
    }
}

// MARK: - Odds key

/// A price you can press, that is also a gauge: the key fills from its
/// leading edge as far as the outcome's chance, so a row of keys reads as a
/// row of odds before a single number is read. Pressing deepens the fill and
/// gives a little, the way a key does.
///
/// Colour is meaning, as everywhere in Pulse: green is Yes, red is No, ink
/// is a side of a game, and the draw is the quietest grey.
struct OddsKeyStyle: ButtonStyle {
    enum Tone { case yes, no, side, draw }

    var probability: Double
    var tone: Tone = .side
    var height: CGFloat = 44
    var font: Font = Typography.probability

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    private var hue: Color {
        switch tone {
        case .yes: Brand.yes
        case .no: Brand.no
        case .side, .draw: Brand.ink
        }
    }

    private var ink: Color {
        switch tone {
        case .yes: Brand.yesInk
        case .no: Brand.noInk
        case .side: Brand.ink
        case .draw: Brand.inkSecondary
        }
    }

    private var trackOpacity: Double { tone == .draw ? 0.04 : (tone == .side ? 0.05 : 0.09) }
    private var fillOpacity: Double { tone == .draw ? 0.09 : (tone == .side ? 0.13 : 0.22) }

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let share = min(max(probability, 0), 1)
        return configuration.label
            .font(font)
            .monospacedDigit()
            .foregroundStyle(ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, Layout.Space.s)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        shape.fill(hue.opacity(trackOpacity))
                        Rectangle()
                            .fill(hue.opacity(pressed ? fillOpacity * 1.7 : fillOpacity))
                            .frame(width: max(4, geo.size.width * share))
                    }
                    .clipShape(shape)
                }
            }
            .contentShape(shape)
            .scaleEffect(pressed && !reduceMotion ? 0.96 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(Motion.value, value: share)
            .animation(pressed ? Motion.press : Motion.release, value: pressed)
    }
}

/// A price in the format chosen in Settings, rolling as it changes.
struct OddsText: View {
    let probability: Double
    /// The other side's chance, in a line with only two: the pair then
    /// always adds up to 100%.
    var opposite: Double? = nil
    @Environment(\.oddsFormat) private var format

    var body: some View {
        Text(opposite != nil && format == .percent ? Format.complementProbability(opposite) : format.format(probability))
            .contentTransition(.numericText(value: probability))
            .animation(Motion.value, value: probability)
    }
}

// MARK: - League icon

/// A league's own icon from Polymarket, in a soft circle (or bare, inside
/// a chip); a symbol while it loads or when the league has none.
struct LeagueIcon: View {
    let url: URL?
    var symbol: String = "sportscourt"
    var size: CGFloat = 64
    var plain = false

    var body: some View {
        ZStack {
            if !plain { Circle().fill(Brand.card) }
            if let url {
                RemoteImage(url: url, size: CGSize(width: size * inset, height: size * inset), contentMode: .fit) {
                    fallback
                }
                .frame(width: size * inset, height: size * inset)
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var inset: CGFloat { plain ? 0.86 : 0.56 }

    private var fallback: some View {
        Image(systemName: symbol)
            .font(.system(size: size * (plain ? 0.62 : 0.34), weight: .medium))
            .foregroundStyle(Brand.inkSecondary)
    }
}

// MARK: - Section tabs

/// Text tabs for a screen's sections. The one selected is in ink and wears
/// a small Pulse mark before its name, which slides to the next tab as the
/// selection moves; the rest sit back in grey. A count can follow a title
/// ("Soccer 6").
struct PulseTabs<ID: Hashable>: View {
    struct Item: Identifiable {
        let id: ID
        let title: String
        /// An outline SF Symbol for the section. It fills in when selected.
        var symbol: String? = nil
        var count: Int? = nil
        /// A red dot after the name: something is happening there now.
        var isLive = false
    }

    let items: [Item]
    @Binding var selection: ID
    /// A line under the selected word, sliding from one to the next, for a
    /// row of words without symbols.
    var isUnderlined = false
    var hapticsEnabled = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Taps per tab, so only the tab just picked bounces.
    @State private var bounces: [ID: Int] = [:]
    @Namespace private var underline

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: isUnderlined ? Layout.Space.xl : Layout.Space.l) {
                    ForEach(items) { item in
                        tab(item)
                            .id(item.id)
                    }
                }
                .padding(.horizontal, Layout.gutter)
            }
            .onChange(of: selection) { _, id in
                withAnimation(Motion.standard) { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .frame(height: 44)
    }

    private func tab(_ item: Item) -> some View {
        let isSelected = item.id == selection
        return Button {
            guard !isSelected else { return }
            Haptics.selection(enabled: hapticsEnabled)
            if !reduceMotion { bounces[item.id, default: 0] += 1 }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { selection = item.id }
        } label: {
            HStack(spacing: 6) {
                if let symbol = item.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .medium))
                        .symbolVariant(isSelected ? .fill : .none)
                        .contentTransition(.symbolEffect(.replace.downUp))
                        .symbolEffect(.bounce.up.byLayer, options: .nonRepeating,
                                      value: bounces[item.id] ?? 0)
                        .frame(width: 20, height: 20)
                        .foregroundStyle(isSelected ? Brand.ink : Brand.inkTertiary)
                        .accessibilityHidden(true)
                }
                Text(item.title)
                    .foregroundStyle(isSelected ? Brand.ink : Brand.inkTertiary)
                if let count = item.count {
                    Text("\(count)")
                        .font(Typography.caption.monospacedDigit())
                        .foregroundStyle(Brand.inkTertiary)
                        .contentTransition(.numericText(value: Double(count)))
                }
                if item.isLive {
                    LiveDot().offset(x: -2, y: -5).transition(.opacity)
                }
            }
            .font(Typography.bodyMedium)
            .lineLimit(1)
            .fixedSize()
            .frame(height: 44)
            .overlay(alignment: .bottom) {
                if isUnderlined && isSelected {
                    Capsule().fill(Brand.ink)
                        .frame(height: 2.5)
                        .matchedGeometryEffect(id: "underline", in: underline)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("topic.\(item.id)")
        .accessibilityLabel(item.count.map { "\(item.title), \($0)" } ?? item.title)
        .accessibilityValue(item.isLive ? "Games in play" : "")
    }
}

// MARK: - Top bar

/// The bar over Home and Live: what this screen is, and your account on the
/// right as what matters about it, your cash. One tap opens the account.
struct TopBar<Title: View>: View {
    @ViewBuilder var title: () -> Title

    var body: some View {
        HStack(spacing: Layout.Space.m) {
            title()
            Spacer(minLength: Layout.Space.s)
            AccountButton()
        }
        .padding(.horizontal, Layout.gutter)
        .frame(height: 56)
        // A fixed-height bar: like the system's, it stops growing, and a
        // long press shows the balance large instead.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Your account in one glass capsule: your picture (Polymarket photo or
/// pattern avatar), then the cash. Signed out, it just says Sign in.
struct AccountButton: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?

    private var signedIn: Bool { environment.session.address != nil }

    var body: some View {
        Button {
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
            chrome?.openAccount()
        } label: {
            HStack(spacing: Layout.Space.s) {
                if signedIn {
                    AccountAvatar(size: 26)
                        .padding(.leading, -Layout.Space.xs)
                    Text(environment.session.availableBalance.map { Format.currency($0) } ?? "—")
                        .font(Typography.buttonSmall.monospacedDigit())
                        .contentTransition(.numericText())
                } else {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 17, weight: .regular))
                    Text("Sign in")
                        .font(Typography.buttonSmall)
                }
            }
            .foregroundStyle(Brand.ink)
            .padding(.leading, Layout.Space.m)
            .padding(.trailing, Layout.Space.l)
            .frame(height: 40)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityShowsLargeContentViewer()
        .task(id: environment.session.address) { await environment.session.loadProfileIfNeeded() }
        .accessibilityLabel(signedIn ? "Account, \(environment.session.availableBalance.map { Format.currency($0) } ?? "balance loading") available" : "Sign in")
    }
}

/// The account's split: how much of it is cash (ink) against positions.
enum AccountSplit {
    static func share(cash: Double?, positions: Double?) -> CGFloat {
        let c = max(cash ?? 0, 0), p = max(positions ?? 0, 0)
        guard c + p > 0 else { return PulseMark.restingSplit }
        return CGFloat(min(max(c / (c + p), 0.08), 0.92))
    }
}
