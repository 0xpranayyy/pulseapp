import SwiftUI
import PulseCore
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Colour from the market's artwork

/// A receipt's colours, taken from the market's own picture: a Fed market
/// prints on its blue, a team on its kit. The tone is evened out (never
/// washed out, never too dark for white text), and a pure red or green is
/// turned aside, because in Pulse those two mean No and Yes.
struct ReceiptPalette: Equatable {
    /// The upper half of the screen.
    var top: Color
    /// The lower half, deeper, where the controls sit.
    var bottom: Color
    /// The printer slot, and the text on the light Done pill.
    var deep: Color
    /// The round buttons' fill and the Done pill.
    var soft: Color
    var pill: Color

    static let fallback = ReceiptPalette(hue: 0.71, saturation: 0.42)

    init(hue: Double, saturation: Double) {
        let s = min(max(saturation, 0.34), 0.62)
        top = Color(hue: hue, saturation: s, brightness: 0.80)
        bottom = Color(hue: hue, saturation: min(s + 0.12, 0.74), brightness: 0.56)
        deep = Color(hue: hue, saturation: min(s + 0.2, 0.8), brightness: 0.28)
        soft = Color(hue: hue, saturation: s * 0.55, brightness: 0.70).opacity(0.55)
        pill = Color(hue: hue, saturation: s * 0.32, brightness: 0.98)
    }

    #if canImport(UIKit)
    /// The picture's main colour: its pixels averaged with the vivid ones
    /// counting most, so a grey border or white background doesn't win.
    init?(image: UIImage) {
        guard let cgImage = image.cgImage else { return nil }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        var r = 0.0, g = 0.0, b = 0.0, weight = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let pr = Double(pixels[i]) / 255, pg = Double(pixels[i + 1]) / 255, pb = Double(pixels[i + 2]) / 255
            let high = max(pr, pg, pb), low = min(pr, pg, pb)
            let chroma = high - low
            // Near-white, near-black and grey pixels barely count.
            let w = 0.04 + chroma * chroma * (high > 0.12 ? 1 : 0.2)
            r += pr * w; g += pg * w; b += pb * w; weight += w
        }
        guard weight > 0 else { return nil }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: r / weight, green: g / weight, blue: b / weight, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        guard saturation > 0.08 else { return nil }
        self.init(hue: Self.awayFromYesAndNo(Double(hue)), saturation: Double(saturation))
    }
    #endif

    /// Red reads as No and green as Yes, so those hues move to their
    /// neighbours: red to coral, green to teal.
    static func awayFromYesAndNo(_ hue: Double) -> Double {
        let degrees = hue * 360
        switch degrees {
        case 345..., ..<14: return 18.0 / 360
        case 80..<160: return 176.0 / 360
        default: return hue
        }
    }
}

// MARK: - The receipt screen

/// A matched or placed order, printed: the screen takes the market's
/// colour, and a receipt feeds out of a slot line by line with a tick for
/// each step, then settles. Everything about the trade is on the paper.
struct TradeReceiptScreen: View {
    let result: TradeResult
    let market: String
    let request: TradeRequest
    let order: TradingService.PreparedOrder?
    let close: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var palette: ReceiptPalette = .fallback
    /// 0 while the paper is inside the printer, 1 once it has fed out.
    @State private var fed: CGFloat = 0
    @State private var paperHeight: CGFloat = 520
    @State private var sending: SideMatch?
    @State private var sharing = false
    @State private var copied = false
    @State private var printedAt = Date()

    private var isBuy: Bool { result.side == .buy }
    private var shares: Double? { result.shares.flatMap { $0 > 0 ? $0 : nil } }
    private var dollars: Double? { result.dollars.flatMap { $0 > 0 ? $0 : nil } }
    private var isPlaced: Bool { result.fill == .resting }
    /// The average price of the fill, or the order's own price.
    private var sharePrice: Double? {
        if let shares, let dollars { return min(max(dollars / shares, 0), 1) }
        return order?.price
    }

    private var status: String {
        switch result.fill {
        case .filled: "Filled"
        case .partial: "Partly filled"
        case .resting: "Placed"
        case .delayed: "Received"
        default: "Sent"
        }
    }

    private var heading: String {
        if isPlaced { return isBuy ? "Buy order placed" : "Sell order placed" }
        switch result.fill {
        case .partial: return "Order partly filled"
        case .delayed: return "Order received"
        default: return "Order filled"
        }
    }

    private var headingSymbol: String {
        if isPlaced { return "clock.fill" }
        return result.fill == .partial ? "circle.lefthalf.filled" : "checkmark.circle.fill"
    }

    /// The question, with a ladder's strike filled in.
    private var question: String {
        request.event.isLadder ? request.event.title(filling: request.market.displayTitle) : request.event.displayTitle
    }

    /// The option inside a multi-outcome event, when it says something the
    /// question doesn't.
    private var option: String? {
        guard request.event.isMultiOutcome, !request.event.isLadder else { return nil }
        let name = request.market.displayTitle.trimmingCharacters(in: .whitespaces)
        return name.caseInsensitiveCompare(question.trimmingCharacters(in: .whitespaces)) == .orderedSame ? nil : name
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                background
                VStack(spacing: 0) {
                    Label(heading, systemImage: headingSymbol)
                        .labelStyle(.titleAndIcon)
                        .font(Typography.subheadlineMedium)
                        // The top takes the artwork's colour, which can be
                        // as light as a gold seal: its own deep shade reads
                        // on every one, where white fades on the light ones.
                        .foregroundStyle(palette.deep)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .padding(.top, Layout.Space.l)
                        .padding(.bottom, Layout.Space.l)
                        .accessibilityAddTraits(.isHeader)
                    printerSlot(width: paperWidth(geometry))
                        // Pip stands on the printer and cheers once the
                        // receipt is out; a placed order waits with him.
                        .overlay(alignment: .topTrailing) {
                            if environment.settings.showsPip && fed > 0.92 {
                                PipView(pose: isPlaced ? .waiting : .celebrate, size: 84)
                                    .offset(x: -Layout.Space.xl, y: -84 * 0.8)
                                    .transition(.opacity.combined(with: .scale(scale: 0.6, anchor: .bottom)))
                                    .allowsHitTesting(false)
                            }
                        }
                        .animation(reduceMotion ? nil : Motion.expressive, value: fed > 0.92)
                        .zIndex(1)
                    // A long receipt (a long title, the largest text size)
                    // scrolls out of the slot instead of pushing the
                    // controls off, and fades out above them rather than
                    // being cut by them.
                    ScrollView {
                        paperFeed(width: paperWidth(geometry))
                            .padding(.bottom, Layout.Space.xxl)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                    .mask {
                        VStack(spacing: 0) {
                            Rectangle()
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                .frame(height: Layout.Space.xxl)
                        }
                    }
                    .padding(.top, -PrinterSlot.lip)
                    controls
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .padding(.horizontal, Layout.gutter)
                        .padding(.bottom, Layout.Space.l)
                        .opacity(fed > 0.92 ? 1 : 0)
                        .offset(y: fed > 0.92 ? 0 : 16)
                        .animation(reduceMotion ? nil : Motion.expressive, value: fed > 0.92)
                }
            }
        }
        .task { await start() }
        .onDisappear { SoundEffect.receiptPrinter.stop() }
        .sheet(isPresented: $sharing) {
            PulseSharePage(
                moment: isPlaced ? .placed : (isBuy ? .bought : .sold),
                market: market, outcome: request.outcomeLabel,
                price: sharePrice, shares: shares, dollars: isBuy ? nil : dollars,
                imageURL: request.event.imageURL, palette: palette
            )
        }
    }

    // MARK: Background

    private var background: some View {
        ZStack {
            palette.bottom
            LinearGradient(
                stops: [.init(color: palette.top, location: 0), .init(color: palette.top, location: 0.42),
                        .init(color: palette.bottom, location: 0.78)],
                startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(Motion.phase, value: palette)
    }

    // MARK: Printer and paper

    private func paperWidth(_ geometry: GeometryProxy) -> CGFloat {
        min(geometry.size.width - Layout.gutter * 2, 420)
    }

    /// The printer's mouth: a rounded lip a little wider than the paper,
    /// the same margin each side, with the slit the paper leaves through.
    private func printerSlot(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: PrinterSlot.height / 2, style: .continuous)
            .fill(LinearGradient(colors: [palette.deep.opacity(0.5), palette.deep.opacity(0.72)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .bottom) {
                // The slit the paper leaves through.
                Capsule()
                    .fill(.black.opacity(0.42))
                    .frame(width: width + Layout.Space.xs, height: 3)
                    .padding(.bottom, PrinterSlot.lip - 2)
            }
            .overlay {
                // A hairline of light along the lip's top edge.
                RoundedRectangle(cornerRadius: PrinterSlot.height / 2, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .frame(width: width + Layout.Space.l, height: PrinterSlot.height)
            .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
            .accessibilityHidden(true)
    }

    /// The paper, clipped at the slit and sliding down out of it.
    private func paperFeed(width: CGFloat) -> some View {
        paper
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { proxy in
                Color.clear.onAppear { paperHeight = proxy.size.height }
            })
            .offset(y: -(1 - fed) * paperHeight)
            .frame(height: paperHeight * fed, alignment: .bottom)
            // Where the paper meets the slit it sits in the lip's shadow.
            // Inside the clip, so the shade never shows before the paper.
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black.opacity(0.12), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(width: width, height: Layout.Space.m)
                    .allowsHitTesting(false)
            }
            .clipped()
            .frame(maxWidth: .infinity)
    }

    private var paper: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Who and when; the time drops under the name when the type is
            // too large for one line.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Layout.Space.s) {
                    brand
                    Spacer(minLength: Layout.Space.m)
                    stamp
                }
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    brand
                    stamp
                }
            }
            .padding(.bottom, Layout.Space.m)

            PerforatedRule()

            // What was traded: the option first when there is one, the
            // question beneath it, and the side as a small tag.
            HStack(alignment: .top, spacing: Layout.Space.m) {
                // The market's own picture, the same one the colour comes from.
                MarketArt(url: request.event.imageURL, category: request.event.category,
                          fallbackText: market, size: 48, cornerRadius: Layout.Radius.art)
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    if let option {
                        Text(option)
                            .font(Typography.bodyMedium)
                            .lineLimit(2)
                        Text(question)
                            .font(Typography.footnote)
                            .foregroundStyle(Paper.secondary)
                            .lineLimit(2)
                    } else {
                        Text(question)
                            .font(Typography.subheadlineMedium)
                            .lineLimit(3)
                    }
                    HStack(spacing: Layout.Space.xs) {
                        Text(isBuy ? "Buy" : "Sell").foregroundStyle(Paper.secondary)
                        Text(request.outcomeLabel).foregroundStyle(outcomeTint)
                    }
                    .font(Typography.captionMedium)
                    .padding(.horizontal, Layout.Space.s)
                    .padding(.vertical, Layout.Space.xxs)
                    .background(outcomeTint.opacity(0.1), in: Capsule())
                    .padding(.top, Layout.Space.xxs)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Layout.Space.l)

            PerforatedRule()

            // The one number.
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text(headlineCaption)
                    .font(Typography.caption)
                    .foregroundStyle(Paper.secondary)
                Text(headlineFigure)
                    .font(Typography.amountHero)
                    .tracking(Typography.heroTracking)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
            }
            .padding(.vertical, Layout.Space.l)
            .accessibilityElement(children: .combine)

            PerforatedRule()

            // The details, in three short groups: the trade, what it can
            // pay, and the record.
            VStack(alignment: .leading, spacing: Layout.Space.l) {
                ForEach(sections, id: \.title) { section in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(section.title)
                            .font(Typography.captionMedium)
                            .foregroundStyle(Paper.secondary)
                            .padding(.bottom, Layout.Space.xxs)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(Array(section.lines.enumerated()), id: \.offset) { index, line in
                            if index > 0 { DottedRule(color: Paper.rule) }
                            row(line)
                        }
                    }
                }
            }
            .padding(.vertical, Layout.Space.l)

            PerforatedRule()

            // The order's own pulse, drawn from its id, and where it lives.
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                OrderPulse(seed: result.orderId ?? market)
                    .frame(height: 30)
                HStack {
                    Text(isPlaced ? "Resting on Polymarket’s order book" : "Matched on Polymarket · Polygon")
                    Spacer()
                    if let id = result.orderId { Text(EthereumAddress.short(id)).monospacedDigit() }
                }
                .font(Typography.caption)
                .foregroundStyle(Paper.secondary)
            }
            .padding(.top, Layout.Space.l)
        }
        .foregroundStyle(Paper.ink)
        .padding(.horizontal, Layout.Space.l)
        .padding(.top, Layout.Space.l)
        .padding(.bottom, Layout.Space.xl)
        // The shadow belongs to the paper's outline only: on the whole
        // view, SwiftUI shadows every line of text and the type smudges.
        .background {
            TornEdge()
                .fill(Paper.fill)
                .shadow(color: .black.opacity(0.18), radius: 18, y: 12)
        }
        .environment(\.colorScheme, .light)
    }

    private var brand: some View {
        HStack(spacing: Layout.Space.s) {
            PulseMark(size: 20)
            Text("Pulse").font(Typography.bodyMedium).lineLimit(1)
        }
    }

    /// Wraps rather than widening the paper: ViewThatFits only keeps the
    /// one-line row when the whole line fits.
    private var stamp: some View {
        Text(printedAt.formatted(date: .abbreviated, time: .shortened))
            .font(Typography.caption.monospacedDigit())
            .foregroundStyle(Paper.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var headlineCaption: String {
        if isPlaced { return isBuy ? "Shares to buy" : "Shares to sell" }
        return isBuy ? "Shares bought" : "You received"
    }

    private var headlineFigure: String {
        if isPlaced { return Format.shares(order?.shares ?? 0) }
        if isBuy { return shares.map { Format.shares($0) } ?? "—" }
        return dollars.map { Format.currency($0) } ?? "—"
    }

    private struct Line {
        let name: String
        let value: String
        var note: String?
        var tint: Color?
    }

    private struct Section {
        let title: String
        let lines: [Line]
    }

    private var outcomeTint: Color { request.isYes ? Brand.yesInk : Brand.noInk }

    /// What the receipt says, by what happened. Every figure comes from the
    /// exchange's answer (shares and dollars matched) or, for an order still
    /// waiting, from the order as it was signed.
    private var sections: [Section] {
        var trade: [Line] = [Line(name: "Status", value: status)]
        var payout: [Line] = []
        var record: [Line] = []
        let fee = order?.fees.total ?? 0

        if isPlaced, let order {
            trade.append(Line(name: "Limit price", value: Format.tradePrice(order.price),
                              note: "\(Format.probability(order.price)) chance"))
            trade.append(Line(name: isBuy ? "Shares to buy" : "Shares to sell", value: Format.shares(order.shares)))
            trade.append(Line(name: isBuy ? "Cost if filled" : "Proceeds if filled",
                              value: Format.currency(isBuy ? order.totalCost : order.netProceeds)))
            if isBuy {
                payout.append(Line(name: "Pays if \(request.outcomeLabel) wins", value: Format.currency(order.shares),
                                   tint: outcomeTint))
                let profit = order.shares - order.totalCost
                if order.totalCost > 0 {
                    payout.append(Line(name: "Profit if it wins", value: Format.currency(profit, showSign: true),
                                       note: Format.percentChange(profit / order.totalCost)))
                }
            }
            record.append(Line(name: "Stays open", value: "Until you cancel it",
                               note: "Or until the market closes"))
        } else {
            if result.fill == .partial, let shares, let requested = order?.requestedFillAmount, order?.isMarketOrder == false {
                trade.append(Line(name: "Filled", value: "\(Format.shares(shares)) of \(Format.shares(requested))",
                                  note: "The rest \(order?.isMarketOrder == true ? "was cancelled" : "is still on the book")"))
            } else if !isBuy, let shares {
                trade.append(Line(name: "Shares sold", value: Format.shares(shares)))
            }
            if let shares, let dollars {
                let average = dollars / shares
                trade.append(Line(name: "Average price", value: Format.tradePrice(average),
                                  note: "\(Format.probability(average)) chance"))
                trade.append(Line(name: isBuy ? "Cost" : "Sale value", value: Format.currency(dollars)))
                if fee >= 0.005 { trade.append(Line(name: "Fees", value: Format.currency(fee))) }
                if isBuy {
                    payout.append(Line(name: "Pays if \(request.outcomeLabel) wins", value: Format.currency(shares),
                                       note: "$1 a share", tint: outcomeTint))
                    let profit = shares - dollars - fee
                    payout.append(Line(name: "Profit if it wins", value: Format.currency(profit, showSign: true),
                                       note: Format.percentChange(profit / (dollars + fee))))
                    payout.append(Line(name: "If it loses", value: Format.currency(-(dollars + fee), showSign: true),
                                       note: "Shares settle at $0"))
                } else {
                    payout.append(Line(name: "Received", value: Format.currency(max(dollars - fee, 0)),
                                       note: "Added to your cash", tint: nil))
                }
            }
            record.append(Line(name: "Order type", value: order?.isMarketOrder == false ? "Limit" : "Market",
                               note: order?.isMarketOrder == false ? nil : "Best prices on the book"))
        }
        if let ends = request.market.resolvedEndDate ?? request.event.resolvedEndDate {
            record.append(Line(name: "Market ends", value: Format.date(ends)))
        }
        if let wallet = environment.session.address {
            record.append(Line(name: "Account", value: EthereumAddress.short(wallet)))
        }
        return [Section(title: "Trade", lines: trade),
                Section(title: "Payout", lines: payout),
                Section(title: "Record", lines: record)].filter { !$0.lines.isEmpty }
    }

    private func row(_ line: Line) -> some View {
        let stack = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Layout.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Layout.Space.m))
        return stack {
            Text(line.name)
                .font(Typography.subheadline)
                .foregroundStyle(Paper.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                Text(line.value)
                    .font(Typography.subheadlineMedium.monospacedDigit())
                    .foregroundStyle(line.tint ?? Paper.ink)
                if let note = line.note {
                    Text(note)
                        .font(Typography.caption)
                        .foregroundStyle(Paper.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(0.85)
                }
            }
            .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
        }
        .padding(.vertical, Layout.Space.s)
        .accessibilityElement(children: .combine)
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: Layout.Space.s) {
            mainControls
            if isBuy, !isPlaced, let match = SideMatch(event: request.event, market: request.market), !match.isOver {
                Button("Send a friend the other side") { sending = match }
                    .buttonStyle(.text(palette.pill))
            }
        }
        .sheet(item: $sending) { SendSideView(match: $0, start: request.isYes ? .yes : .no) }
    }

    private var mainControls: some View {
        HStack(spacing: Layout.Space.m) {
            roundButton("square.and.arrow.up", label: "Share trade") { sharing = true }
            Button(action: close) {
                Text("Done")
                    .font(Typography.button)
                    .foregroundStyle(palette.deep)
                    .frame(maxWidth: .infinity, minHeight: PrinterSlot.control)
                    .background(palette.pill, in: Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
            }
            .buttonStyle(PressableStyle())
            roundButton(copied ? "checkmark" : "doc.on.doc",
                        label: copied ? "Copied" : "Copy order ID") { copyOrderId() }
                .disabled(result.orderId == nil)
                .opacity(result.orderId == nil ? 0.5 : 1)
        }
        .frame(maxWidth: 420)
    }

    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(palette.pill)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: PrinterSlot.control, height: PrinterSlot.control)
                .glassEffect(.regular.tint(palette.deep.opacity(0.28)).interactive(), in: Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    private func copyOrderId() {
        guard let id = result.orderId else { return }
        #if canImport(UIKit)
        UIPasteboard.general.string = id
        #endif
        copied = true
        Haptics.selection(enabled: environment.settings.hapticsEnabled)
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            copied = false
        }
    }

    // MARK: Printing

    /// Colour first (from memory when the art is already on screen), then
    /// the paper feeds out in short steps with a tick on each, the way a
    /// receipt printer pushes paper, and lands on one firm tap.
    private func start() async {
        guard fed == 0 else { return }
        printedAt = Date()
        #if canImport(UIKit)
        if let url = request.event.imageURL {
            let image = ImagePipeline.shared.cached(url, maxPixel: 128)
                ?? ImagePipeline.shared.cached(url, maxPixel: 64)
            if let image, let found = ReceiptPalette(image: image) {
                palette = found
            } else if let image = await ImagePipeline.shared.image(url, maxPixel: 64),
                      let found = ReceiptPalette(image: image) {
                withAnimation(Motion.phase) { palette = found }
            }
        }
        #endif
        let haptics = environment.settings.hapticsEnabled
        let sounds = environment.settings.soundsEnabled
        await ReceiptPrinting.run(haptics: haptics, sounds: sounds, reduceMotion: reduceMotion) { fed = $0 }
        guard !Task.isCancelled else { return }
        if reduceMotion {
            Haptics.success(enabled: haptics)
            return
        }
        if result.fill == .filled { Haptics.celebrate(enabled: haptics) } else { Haptics.success(enabled: haptics) }
    }
}

// MARK: - Printing

/// How paper comes out of the slot: short pushes with a tick on each,
/// slowing over the last lines, then a small drop at the tear.
@MainActor
enum ReceiptPrinting {
    static func run(haptics: Bool, sounds: Bool, reduceMotion: Bool, feed: (CGFloat) -> Void) async {
        // Touching it loads it, off the main thread, before it is needed.
        let printerSound = sounds ? SoundEffect.receiptPrinter : nil
        if reduceMotion { return feed(1) }
        try? await Task.sleep(for: .milliseconds(180))
        // The sound is cut to this exact schedule: 12 quick feeds, 4 slow
        // ones, then the tear.
        printerSound?.play(enabled: sounds)
        let steps = 16
        for step in 1...steps {
            guard !Task.isCancelled else { return }
            let push = step < steps - 3 ? 0.055 : 0.09
            withAnimation(.timingCurve(0.3, 0.0, 0.25, 1, duration: push)) { feed(CGFloat(step) / CGFloat(steps)) }
            Haptics.detent(step == steps ? .major : .minor, enabled: haptics)
            try? await Task.sleep(for: .seconds(push + 0.022))
        }
        withAnimation(.spring(duration: 0.45, bounce: 0.35)) { feed(1) }
    }
}

// MARK: - Paper

enum PrinterSlot {
    static let height: CGFloat = 22
    /// How far below the slot's top edge the slit sits: the paper starts
    /// there.
    static let lip: CGFloat = 8
    /// The controls' height: Done and the round buttons match.
    static let control: CGFloat = 56
}

enum Paper {
    /// Warm off-white, the colour of till roll.
    static let fill = Color(red: 0.992, green: 0.984, blue: 0.964)
    static let ink = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let secondary = Color(red: 0.07, green: 0.07, blue: 0.08).opacity(0.56)
    static let rule = Color(red: 0.07, green: 0.07, blue: 0.08).opacity(0.14)
}

/// The paper's outline: square at the top where it leaves the printer,
/// a torn zigzag at the bottom.
struct TornEdge: Shape {
    var tooth: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let depth = tooth * 0.42
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - depth))
        let count = max(Int(rect.width / tooth), 1)
        let step = rect.width / CGFloat(count)
        for i in stride(from: count, to: 0, by: -1) {
            let x = rect.minX + CGFloat(i) * step
            path.addLine(to: CGPoint(x: x - step / 2, y: rect.maxY))
            path.addLine(to: CGPoint(x: x - step, y: rect.maxY - depth))
        }
        path.closeSubpath()
        return path
    }
}

/// A dashed line across the paper, edge to edge, like a till's cut marks.
struct PerforatedRule: View {
    var body: some View {
        Line()
            .stroke(Paper.rule, style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [5, 5]))
            .frame(height: 1)
            .padding(.horizontal, -Layout.Space.l)
            .accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}

/// The order's signature: a row of bars from its id, peaking like a
/// heartbeat in the middle. The same order always draws the same pulse.
struct OrderPulse: View {
    let seed: String

    var body: some View {
        Canvas { context, size in
            let count = 46
            let gap: CGFloat = 2
            let width = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
            var hash = UInt64(1469598103934665603)
            for byte in seed.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
            for i in 0..<count {
                hash = hash &* 6364136223846793005 &+ 1442695040888963407
                let noise = CGFloat((hash >> 33) % 1000) / 1000
                let distance = abs(CGFloat(i) - CGFloat(count) / 2) / (CGFloat(count) / 2)
                let beat = max(0, 1 - distance * 3.2)
                let height = size.height * min(1, 0.22 + noise * 0.38 + beat * 0.7)
                let rect = CGRect(x: CGFloat(i) * (width + gap), y: (size.height - height) / 2,
                                  width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(Paper.ink.opacity(0.82)))
            }
        }
        .accessibilityHidden(true)
    }
}
