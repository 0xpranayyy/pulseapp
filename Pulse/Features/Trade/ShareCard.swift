import PulseCore
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - What is being shared

/// The moment a card records. It sets the card's label, its big number
/// and what the stub says.
enum ShareMoment: Equatable {
    case bought
    case sold
    case placed
    case redeemed
    case snapshot

    var label: String {
        switch self {
        case .bought: "Bought"
        case .sold: "Sold"
        case .placed: "Order placed"
        case .redeemed: "Paid out"
        case .snapshot: "Live odds"
        }
    }
}

// MARK: - Styles

/// The card's look. Market takes the colour of the market's picture, the
/// same colour the receipt uses; Ink and Paper are the brand's two quiet
/// ones, for markets whose picture gives a muddy colour.
enum ShareStyle: String, CaseIterable, Identifiable {
    case market, ink, paper
    var id: String { rawValue }

    var name: String {
        switch self {
        case .market: "Market"
        case .ink: "Ink"
        case .paper: "Paper"
        }
    }
}

/// The colours one style resolves to. Explicit, not adaptive: the card is
/// an image, so it must look the same whatever mode the phone is in.
private struct ShareColors {
    var top: Color
    var bottom: Color
    var text: Color
    var secondary: Color
    var stub: Color
    var rule: Color
    var markInk: Color
    var markAccent: Color
    var pill: Color
    var pillText: Color
    var frame: Color

    static func make(_ style: ShareStyle, palette: ReceiptPalette) -> ShareColors {
        switch style {
        case .market:
            ShareColors(
                top: palette.top, bottom: palette.bottom,
                text: .white, secondary: .white.opacity(0.72),
                stub: palette.deep.opacity(0.32), rule: .white.opacity(0.34),
                markInk: .white, markAccent: palette.deep,
                pill: .white, pillText: palette.deep, frame: .white.opacity(0.16)
            )
        case .ink:
            ShareColors(
                top: Color(red: 0.11, green: 0.11, blue: 0.13),
                bottom: Color(red: 0.06, green: 0.06, blue: 0.07),
                text: .white, secondary: .white.opacity(0.6),
                stub: .white.opacity(0.05), rule: .white.opacity(0.22),
                markInk: .white, markAccent: Brand.markLilac,
                pill: Brand.markLilac, pillText: Color(red: 0.08, green: 0.07, blue: 0.12),
                frame: .white.opacity(0.1)
            )
        case .paper:
            ShareColors(
                top: Color(red: 0.985, green: 0.975, blue: 0.955),
                bottom: Color(red: 0.955, green: 0.94, blue: 0.915),
                text: Color(red: 0.09, green: 0.08, blue: 0.11),
                secondary: Color(red: 0.09, green: 0.08, blue: 0.11).opacity(0.58),
                stub: Color(red: 0.09, green: 0.08, blue: 0.11).opacity(0.04),
                rule: Color(red: 0.09, green: 0.08, blue: 0.11).opacity(0.2),
                markInk: Color(red: 0.09, green: 0.08, blue: 0.11), markAccent: Brand.markLilac,
                pill: Color(red: 0.09, green: 0.08, blue: 0.11), pillText: .white,
                frame: Color(red: 0.09, green: 0.08, blue: 0.11).opacity(0.08)
            )
        }
    }
}

// MARK: - The ticket shape

/// A card with a perforation: two half-round notches bitten out of its
/// edges where the stub tears off.
private struct TicketShape: Shape {
    /// Where the notches sit, from the top.
    var stubAt: CGFloat
    var corner: CGFloat = 30
    var notch: CGFloat = 13

    func path(in rect: CGRect) -> Path {
        let card = Path(roundedRect: rect, cornerRadius: corner, style: .continuous)
        var bites = Path()
        bites.addEllipse(in: CGRect(x: rect.minX - notch, y: stubAt - notch, width: notch * 2, height: notch * 2))
        bites.addEllipse(in: CGRect(x: rect.maxX - notch, y: stubAt - notch, width: notch * 2, height: notch * 2))
        return card.subtracting(bites)
    }
}

// MARK: - The card

/// A trading card for one position or market, drawn at a fixed size so
/// the shared image is the same on every phone.
struct ShareCard: View {
    static let size = CGSize(width: 360, height: 468)
    private static let stubHeight: CGFloat = 112

    let moment: ShareMoment
    let market: String
    let outcome: String
    /// The price the shares traded at, 0–1. A snapshot uses the chance.
    let price: Double?
    let shares: Double?
    /// Dollars received (a sale) or paid out (a redemption).
    let dollars: Double?
    let picture: Image?
    let style: ShareStyle
    let palette: ReceiptPalette
    let showsAmounts: Bool
    let date: Date

    private var colors: ShareColors { .make(style, palette: palette) }

    var body: some View {
        let shape = TicketShape(stubAt: Self.size.height - Self.stubHeight)
        VStack(alignment: .leading, spacing: 0) {
            face
                .frame(height: Self.size.height - Self.stubHeight)
            stub
                .frame(height: Self.stubHeight)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [colors.top, colors.bottom], startPoint: .top, endPoint: .bottom)
                // A soft light from the top corner gives the card some depth.
                RadialGradient(colors: [.white.opacity(style == .paper ? 0 : 0.16), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 360)
                colors.stub.frame(height: Self.stubHeight)
            }
        }
        .clipShape(shape)
        .overlay(shape.stroke(colors.frame, lineWidth: 1))
        .overlay(alignment: .top) { perforation }
        .environment(\.colorScheme, style == .paper ? .light : .dark)
        .dynamicTypeSize(.large)
    }

    // MARK: Face

    private var face: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                PulseMark(size: 22, ink: colors.markInk, accent: colors.markAccent)
                Text("Pulse")
                    .font(BrandFont.display(.semibold, size: 19, relativeTo: .body))
                Spacer(minLength: 12)
                Text(moment.label)
                    .font(BrandFont.ui(.semibold, size: 12, relativeTo: .caption))
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(colors.text.opacity(0.12), in: Capsule())
            }
            .foregroundStyle(colors.text)

            HStack(alignment: .top, spacing: 14) {
                if let picture {
                    picture
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(colors.text.opacity(0.14), lineWidth: 1))
                }
                Text(market)
                    .font(BrandFont.display(.semibold, size: 21, relativeTo: .body))
                    .foregroundStyle(colors.text)
                    .lineLimit(3)
                    .minimumScaleFactor(0.85)
                    .lineSpacing(1)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 30)

            Spacer(minLength: 16)

            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(outcome)
                        .font(BrandFont.ui(.semibold, size: 14, relativeTo: .body))
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .foregroundStyle(colors.pillText)
                        .background(colors.pill, in: Capsule())
                    VStack(alignment: .leading, spacing: 0) {
                        Text(heroCaption)
                            .font(BrandFont.ui(.medium, size: 13, relativeTo: .caption))
                            .foregroundStyle(colors.secondary)
                        Text(heroFigure)
                            .font(BrandFont.display(.semibold, size: 64, relativeTo: .largeTitle).monospacedDigit())
                            .foregroundStyle(colors.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                Spacer(minLength: 0)
                PulseMark(size: 92, ink: colors.markInk, accent: colors.markAccent, split: markSplit)
                    .padding(.bottom, 10)
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 26)
        .padding(.bottom, 24)
    }

    // MARK: Stub

    private var perforation: some View {
        Path { path in
            let y = Self.size.height - Self.stubHeight
            path.move(to: CGPoint(x: 22, y: y))
            path.addLine(to: CGPoint(x: Self.size.width - 22, y: y))
        }
        .stroke(colors.rule, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.01, 6]))
    }

    private var stub: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(stubColumns.enumerated()), id: \.offset) { index, column in
                if index > 0 {
                    Rectangle().fill(colors.rule).frame(width: 1, height: 38).padding(.horizontal, 16)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(column.name)
                        .font(BrandFont.ui(.medium, size: 12, relativeTo: .caption))
                        .foregroundStyle(colors.secondary)
                    Text(column.value)
                        .font(BrandFont.ui(.semibold, size: 17, relativeTo: .body).monospacedDigit())
                        .foregroundStyle(colors.text)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: index == stubColumns.count - 1 ? .infinity : nil, alignment: .leading)
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 26)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: Content

    private var heroCaption: String {
        switch moment {
        case .bought: "Bought at"
        case .sold: "Sold at"
        case .placed: "Order at"
        case .redeemed: "Paid out"
        case .snapshot: "Chance"
        }
    }

    private var heroFigure: String {
        switch moment {
        case .redeemed:
            if showsAmounts, let paid = dollars ?? shares { return Format.currency(paid) }
            return "$1.00"
        case .snapshot:
            return Format.probability(price)
        default:
            return Format.tradePrice(price)
        }
    }

    /// The mark splits at the price, the same way it splits at live odds
    /// everywhere in Pulse. A payout shows it nearly whole.
    private var markSplit: CGFloat {
        let value = moment == .redeemed ? 0.9 : (price ?? 0.5)
        return CGFloat(min(max(value, 0.1), 0.9))
    }

    private struct Column { let name: String; let value: String }

    private var stubColumns: [Column] {
        let day = date.formatted(.dateTime.day().month(.abbreviated).year())
        guard showsAmounts, let shares, shares > 0 else {
            let note: String = switch moment {
            case .bought, .placed: "Each share pays $1 if it wins"
            case .sold: "Sold on Pulse"
            case .redeemed: "$1 a share, settled on Polygon"
            case .snapshot: "Live from the order book"
            }
            return [Column(name: day, value: note)]
        }
        let count = Column(name: "Shares", value: Format.shares(shares))
        switch moment {
        case .bought, .placed:
            return [count, Column(name: "Pays if it wins", value: Format.currency(shares)), Column(name: "Date", value: day)]
        case .sold:
            let received = dollars ?? price.map { $0 * shares }
            return [count, Column(name: "Received", value: received.map { Format.currency($0) } ?? "—"),
                    Column(name: "Date", value: day)]
        case .redeemed:
            return [count, Column(name: "Paid", value: Format.currency(dollars ?? shares)), Column(name: "Date", value: day)]
        case .snapshot:
            return [Column(name: day, value: "Live from the order book")]
        }
    }
}

// MARK: - The share sheet

/// Shows the card, lets the person pick a style and whether amounts are
/// on it, and shares it as an image.
struct PulseSharePage: View {
    let moment: ShareMoment
    let market: String
    let outcome: String
    var price: Double? = nil
    var shares: Double? = nil
    var dollars: Double? = nil
    var imageURL: URL? = nil
    /// The receipt's colour, when it is already worked out.
    var palette: ReceiptPalette? = nil
    var url: URL? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @State private var style: ShareStyle = .market
    @State private var showsAmounts = false
    @State private var date = Date()
    @State private var resolved: ReceiptPalette = .fallback
    #if canImport(UIKit)
    @State private var artwork: UIImage?
    #endif
    @State private var rendered: Image?

    private var picture: Image? {
        #if canImport(UIKit)
        artwork.map { Image(uiImage: $0) }
        #else
        nil
        #endif
    }

    private var canShowAmounts: Bool { (shares ?? 0) > 0 && moment != .snapshot }

    private var card: ShareCard {
        ShareCard(moment: moment, market: market, outcome: outcome, price: price, shares: shares,
                  dollars: dollars, picture: picture, style: style, palette: resolved,
                  showsAmounts: showsAmounts, date: date)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Layout.Space.xl) {
                    preview
                    controls
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.m)
                .padding(.bottom, Layout.Space.xl)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Brand.canvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { actions }
            .navigationTitle("Share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task { await prepare() }
            .onChange(of: style) { _, _ in render() }
            .onChange(of: showsAmounts) { _, _ in render() }
        }
    }

    /// The card at the width of the screen, lifted off the page.
    private var preview: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / ShareCard.size.width, 1.12)
            card
                .scaleEffect(scale, anchor: .top)
                .frame(width: geometry.size.width, alignment: .center)
                .shadow(color: .black.opacity(0.18), radius: 24, y: 14)
                .animation(Motion.standard, value: style)
                .animation(Motion.standard, value: showsAmounts)
        }
        .aspectRatio(ShareCard.size.width / ShareCard.size.height, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Share card: \(moment.label), \(market), \(outcome)")
    }

    private var controls: some View {
        VStack(spacing: Layout.Space.l) {
            HStack(spacing: Layout.Space.m) {
                ForEach(ShareStyle.allCases) { option in
                    swatch(option)
                }
            }
            if canShowAmounts {
                Toggle(isOn: $showsAmounts) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show amounts").font(Typography.bodyMedium)
                        Text("Shares and dollars, off by default")
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.inkTertiary)
                    }
                }
                .tint(Brand.ink)
            }
        }
    }

    private func swatch(_ option: ShareStyle) -> some View {
        let colors = ShareColors.make(option, palette: resolved)
        let selected = style == option
        return Button {
            Haptics.selection(enabled: environment.settings.hapticsEnabled)
            style = option
        } label: {
            VStack(spacing: Layout.Space.xs) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [colors.top, colors.bottom], startPoint: .top, endPoint: .bottom))
                    .overlay(PulseMark(size: 20, ink: colors.markInk, accent: colors.markAccent))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Brand.hairline, lineWidth: 1))
                    .frame(height: 56)
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .stroke(selected ? Brand.ink : .clear, lineWidth: 2))
                Text(option.name)
                    .font(Typography.caption)
                    .foregroundStyle(selected ? Brand.ink : Brand.inkTertiary)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("\(option.name) style")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var actions: some View {
        VStack(spacing: Layout.Space.s) {
            if let rendered {
                ShareLink(item: rendered, preview: SharePreview(market, image: rendered)) {
                    Label("Share card", systemImage: "square.and.arrow.up")
                        .font(Typography.button)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(Brand.canvas)
                        .background(Brand.ink, in: Capsule())
                }
                .simultaneousGesture(TapGesture().onEnded { Haptics.selection(enabled: environment.settings.hapticsEnabled) })
            } else {
                Capsule().fill(Brand.ink.opacity(0.08)).frame(height: 54)
                    .overlay(ProgressView())
            }
            if let url {
                ShareLink(item: url) {
                    Label("Share link", systemImage: "link")
                        .font(Typography.buttonSmall)
                        .foregroundStyle(Brand.inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .padding(.bottom, Layout.Space.s)
        .background(Brand.canvas)
    }

    // MARK: Preparing

    /// The picture first (from memory when it's on screen already), its
    /// colour, then the image to share.
    private func prepare() async {
        if let palette { resolved = palette }
        // Screenshot runs open each style: share-ink, share-paper (with
        // amounts on), and share-preview for Market.
        if ScreenshotRoute.is("share-ink") { style = .ink }
        if ScreenshotRoute.is("share-paper") { style = .paper; showsAmounts = true }
        #if canImport(UIKit)
        if let imageURL {
            let image = ImagePipeline.shared.cached(imageURL, maxPixel: 256)
                ?? ImagePipeline.shared.cached(imageURL, maxPixel: 128)
            if let image {
                artwork = image
            } else if let image = await ImagePipeline.shared.image(imageURL, maxPixel: 256) {
                withAnimation(Motion.standard) { artwork = image }
            }
            if palette == nil, let artwork, let found = ReceiptPalette(image: artwork) {
                withAnimation(Motion.standard) { resolved = found }
            }
        }
        #endif
        render()
    }

    private func render() {
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        #if canImport(UIKit)
        rendered = renderer.uiImage.map { Image(uiImage: $0) }
        #endif
    }
}
