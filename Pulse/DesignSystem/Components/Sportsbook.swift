import SwiftUI
import PulseCore

// The pieces a game is drawn with, on Home, Live and Search: a price you
// can press, a bar under each name that is that side's chance, a league's
// icon, and the tabs and header that sit over those screens.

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

// MARK: - Chunky price button

/// A price you can press: a solid face on a slightly darker lip, which it
/// sinks into under the finger, the way a physical key does. Used only for
/// outcomes, so the shape itself says "this is a bet".
///
/// Colour is meaning, as everywhere in Pulse: green is Yes, red is No, ink
/// is a side of a game, and an outlined white key is the draw.
struct ChunkyStyle: ButtonStyle {
    enum Tone { case yes, no, side, draw }

    var tone: Tone = .side
    var height: CGFloat = 44
    var radius: CGFloat = 14
    var font: Font = Typography.probability

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    private static let depth: CGFloat = 4

    private var face: Color {
        switch tone {
        case .yes: Brand.yes
        case .no: Brand.no
        case .side: Brand.ink
        case .draw: Brand.canvas
        }
    }

    private var ink: Color {
        switch tone {
        case .yes, .no: .white
        case .side: Brand.onAccent
        case .draw: Brand.ink
        }
    }

    private var lip: Color {
        switch tone {
        case .draw: Brand.hairline
        case .side: Brand.ink.mix(with: Brand.inkTertiary, by: 0.45)
        default: face.mix(with: .black, by: 0.28)
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return ZStack(alignment: .top) {
            shape.fill(lip)
                .frame(height: height)
                .offset(y: Self.depth)
            configuration.label
                .font(font)
                .monospacedDigit()
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, Layout.Space.s)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(shape.fill(face))
                .overlay {
                    if tone == .draw { shape.strokeBorder(Brand.hairline, lineWidth: 1) }
                }
                .offset(y: pressed && !reduceMotion ? Self.depth - 1 : 0)
        }
        .frame(height: height + Self.depth, alignment: .top)
        .opacity(isEnabled ? 1 : 0.45)
        .contentShape(shape)
        .animation(pressed ? Motion.press : Motion.release, value: pressed)
    }
}

/// A price in the format chosen in Settings, rolling as it changes.
struct OddsText: View {
    let probability: Double
    @Environment(\.oddsFormat) private var format

    var body: some View {
        Text(format.format(probability))
            .contentTransition(.numericText(value: probability))
            .animation(Motion.value, value: probability)
    }
}

// MARK: - Chance bar

/// A short bar under a name, as long as that side's chance: the odds read
/// as a shape before the number is read.
struct ChanceBar: View {
    let probability: Double
    var tint: Color = Brand.ink

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(tint)
                .frame(width: max(6, geo.size.width * min(max(probability, 0), 1)))
        }
        .frame(height: 3)
        .animation(Motion.value, value: probability)
        .accessibilityHidden(true)
    }
}

// MARK: - League icon

/// A league's own icon from Polymarket, in a soft circle; a symbol while
/// it loads or when the league has none.
struct LeagueIcon: View {
    let url: URL?
    var symbol: String = "sportscourt"
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            Circle().fill(Brand.card)
            if let url {
                RemoteImage(url: url, size: CGSize(width: size * 0.56, height: size * 0.56), contentMode: .fit) {
                    fallback
                }
                .frame(width: size * 0.56, height: size * 0.56)
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.34, weight: .medium))
            .foregroundStyle(Brand.inkSecondary)
    }
}

// MARK: - Underline tabs

/// Text tabs with an ink underline under the one selected, over a hairline:
/// a newspaper's section bar. A count can follow a title ("Soccer 6").
struct UnderlineTabs<ID: Hashable>: View {
    struct Item: Identifiable {
        let id: ID
        let title: String
        var count: Int? = nil
    }

    let items: [Item]
    @Binding var selection: ID
    /// Colours the selected tab's count, as Live does in red.
    var countTint: Color = Brand.inkTertiary
    var hapticsEnabled = true

    @Namespace private var underline

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Layout.Space.xl) {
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
        .overlay(alignment: .bottom) {
            Rectangle().fill(Brand.hairline.opacity(0.6)).frame(height: 0.5)
        }
    }

    private func tab(_ item: Item) -> some View {
        let isSelected = item.id == selection
        return Button {
            guard !isSelected else { return }
            Haptics.selection(enabled: hapticsEnabled)
            withAnimation(Motion.quick) { selection = item.id }
        } label: {
            VStack(spacing: Layout.Space.s) {
                HStack(spacing: Layout.Space.xs) {
                    Text(item.title)
                        .foregroundStyle(isSelected ? Brand.ink : Brand.inkTertiary)
                    if let count = item.count {
                        Text("\(count)")
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? countTint : Brand.inkTertiary)
                            .contentTransition(.numericText(value: Double(count)))
                    }
                }
                .font(Typography.bodyMedium)
                .lineLimit(1)
                .fixedSize()
                .padding(.top, Layout.Space.s)

                ZStack {
                    Capsule().fill(.clear).frame(height: 2.5)
                    if isSelected {
                        Capsule()
                            .fill(Brand.ink)
                            .frame(height: 2.5)
                            .matchedGeometryEffect(id: "underline", in: underline)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel(item.count.map { "\(item.title), \($0)" } ?? item.title)
    }
}

// MARK: - Top bar

/// The bar over Home and Live: your account on the left (it opens the
/// drawer), what this screen is, and Deposit, the one action that is
/// always a tap away.
struct TopBar<Title: View>: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?
    @ViewBuilder var title: () -> Title

    var body: some View {
        HStack(spacing: Layout.Space.m) {
            Button {
                Haptics.selection(enabled: environment.settings.hapticsEnabled)
                chrome?.openDrawer()
            } label: {
                AccountAvatar(size: 40)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Account and settings")

            title()
            Spacer(minLength: Layout.Space.s)
            DepositPill()
        }
        .padding(.horizontal, Layout.gutter)
        .frame(height: 56)
    }
}

/// The account as a circle: the Pulse mark with a dot that says whether
/// it can trade, or an outline figure while signed out.
struct AccountAvatar: View {
    @Environment(AppEnvironment.self) private var environment
    var size: CGFloat = 40

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if environment.session.address != nil {
                PulseMark(size: size)
            } else {
                Image(systemName: "person")
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(Brand.ink)
                    .frame(width: size, height: size)
                    .background(Circle().fill(Brand.card))
            }
            if environment.session.address != nil {
                Circle()
                    .fill(environment.session.canTrade ? Brand.yes : Palette.caution)
                    .frame(width: size * 0.26, height: size * 0.26)
                    .overlay(Circle().stroke(Brand.canvas, lineWidth: 2))
                    .offset(x: 1, y: -1)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// "Deposit +": ink, a capsule, the plus in its own lighter circle.
struct DepositPill: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppChrome.self) private var chrome: AppChrome?

    var body: some View {
        Button {
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
            chrome?.showsDeposit = true
        } label: {
            HStack(spacing: Layout.Space.s) {
                Text("Deposit")
                    .font(Typography.buttonSmall)
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Brand.onAccent.opacity(0.18)))
            }
            .foregroundStyle(Brand.onAccent)
            .padding(.leading, Layout.Space.l)
            .padding(.trailing, Layout.Space.xs + 1)
            .frame(height: 38)
            .background(Capsule().fill(Brand.ink))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Deposit")
    }
}
