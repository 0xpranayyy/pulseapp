import SwiftUI
import UniformTypeIdentifiers
import PulseCore

/// Only display data is exported. No order identifiers or wallet details.
struct TradeTicket: Equatable {
    enum Kind: String { case buy = "Bought", sell = "Sold", holding = "Holding" }
    let title: String
    let outcome: String
    let kind: Kind
    let date: Date
    let artwork: [String?]
    let amounts: ReceiptAmounts?

    init(title: String, outcome: String, artwork: [String?], result: TradeResult) {
        self.title = title
        self.outcome = outcome
        self.artwork = artwork
        kind = result.side == .buy ? .buy : .sell
        date = result.receivedAt
        amounts = result.amounts
    }

    init(position: Position) {
        title = position.displayTitle
        outcome = position.outcome ?? ""
        kind = .holding
        date = Date()
        artwork = [position.icon]
        amounts = ReceiptAmounts(position: position)
    }
}

private enum TicketPalette: CaseIterable {
    case peach, lime, jade, sky, violet, orchid

    var shades: (top: Color, base: Color, button: Color) {
        let hex: (String, String, String)
        switch self {
        case .peach: hex = ("FF8256", "923919", "FFD1BB")
        case .lime: hex = ("D6E858", "515E16", "E5FB76")
        case .jade: hex = ("66D69A", "135C45", "AEFFCF")
        case .sky: hex = ("72CAFC", "205379", "B8E8FF")
        case .violet: hex = ("BE98FF", "55357C", "E3CDFF")
        case .orchid: hex = ("EBA0DC", "793664", "FFD1ED")
        }
        return (Color(hex: hex.0), Color(hex: hex.1), Color(hex: hex.2))
    }

    static func fallback(_ title: String) -> Self {
        let words = Set(title.lowercased().split { !$0.isLetter }.map(String.init))
        if !words.isDisjoint(with: ["bitcoin", "btc", "crypto", "eth", "ethereum"]) { return .peach }
        if !words.isDisjoint(with: ["album", "music", "song", "grammy", "oscars"]) { return .orchid }
        if !words.isDisjoint(with: ["tennis", "wimbledon", "nba", "nfl", "soccer", "cup"]) { return .lime }
        if !words.isDisjoint(with: ["fed", "stocks", "rates"]) { return .jade }
        if !words.isDisjoint(with: ["election", "president", "senate"]) { return .sky }
        return .violet
    }

    /// Vote by saturation so white borders and black letterboxing don't
    /// overwhelm the artwork. Each hue has a fixed dark text background.
    static func sample(_ image: UIImage) -> Self? {
        guard let source = image.cgImage,
              let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8,
                                      bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.draw(source, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        var votes = [Self: CGFloat]()
        for i in stride(from: 0, to: 1024, by: 4) where bytes[i + 3] > 180 {
            let pixel = UIColor(red: CGFloat(bytes[i]) / 255, green: CGFloat(bytes[i+1]) / 255,
                                blue: CGFloat(bytes[i+2]) / 255, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
            guard pixel.getHue(&h, saturation: &s, brightness: &b, alpha: nil), s > 0.22, b > 0.25 else { continue }
            let tone: Self
            switch h * 360 {
            case 45..<95: tone = .lime
            case 95..<176: tone = .jade
            case 176..<245: tone = .sky
            case 245..<290: tone = .violet
            case 290..<345: tone = .orchid
            default: tone = .peach
            }
            votes[tone, default: 0] += s * b
        }
        return allCases.filter { votes[$0, default: 0] > 3 }
            .max { votes[$0, default: 0] < votes[$1, default: 0] }
    }
}

private struct ReceiptFace: View {
    let ticket: TradeTicket
    let hidden: Bool
    let image: UIImage?
    let palette: TicketPalette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            cover
            VStack(alignment: .leading, spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    HStack { status.fixedSize(); Spacer(); timestamp.fixedSize() }
                    VStack(alignment: .leading, spacing: 4) { status; timestamp }
                }
                Text(ticket.title).font(Typography.title).fixedSize(horizontal: false, vertical: true)
                if let amounts = ticket.amounts {
                    details(amounts)
                } else {
                    Text("Matched · Amounts pending").font(Typography.bodyMedium)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.bottom, 22)
        }
        .foregroundStyle(.white)
        .background(palette.shades.base)
    }

    private var status: some View {
        Label(ticket.kind.rawValue + " " + ticket.outcome, systemImage: "checkmark.circle.fill")
            .font(Typography.subheadlineMedium)
    }

    private var timestamp: some View {
        Text(ticket.date.formatted(date: .abbreviated, time: .shortened))
            .font(Typography.caption).foregroundStyle(.white.opacity(0.88))
    }

    private var cover: some View {
        Rectangle().fill(LinearGradient(colors: [palette.shades.top, palette.shades.base],
                                        startPoint: .top, endPoint: .bottom))
            .aspectRatio(1.52, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    if let image {
                        let art = Image(uiImage: image).resizable()
                        art.scaledToFill().frame(width: geo.size.width, height: geo.size.height)
                            .blur(radius: 22).opacity(0.42)
                        if image.size.width >= image.size.height * 1.25 {
                            art.scaledToFill().frame(width: geo.size.width, height: geo.size.height)
                        } else {
                            let edge = geo.size.height * 0.57
                            art.scaledToFill().frame(width: edge, height: edge)
                                .clipShape(RoundedRectangle(cornerRadius: edge * 0.24, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: edge * 0.24).strokeBorder(.white.opacity(0.35)))
                                .shadow(color: .black.opacity(0.2), radius: 14, y: 8)
                                .rotationEffect(.degrees(-6))
                                .position(x: geo.size.width / 2, y: geo.size.height * 0.51)
                        }
                    } else {
                        ForEach(0..<5, id: \.self) { index in
                            Circle().stroke(.white.opacity(0.16), lineWidth: 1)
                                .frame(width: geo.size.height * (0.62 + CGFloat(index) * 0.24))
                                .position(x: geo.size.width / 2, y: geo.size.height * 0.54)
                        }
                        PulseMark(size: geo.size.height * 0.43, ink: .white, accent: palette.shades.button)
                            .position(x: geo.size.width / 2, y: geo.size.height * 0.54)
                    }
                }
                .clipped()
                .overlay(LinearGradient(stops: [
                    .init(color: .black.opacity(0.46), location: 0),
                    .init(color: .clear, location: 0.32),
                    .init(color: .clear, location: 0.71),
                    .init(color: palette.shades.base, location: 1)
                ], startPoint: .top, endPoint: .bottom))
            }
            .overlay(alignment: .topLeading) {
                PulseWordmark(size: 26, ink: .white)
                    .environment(\.isOpening, true)
                    .padding(20)
            }
    }

    @ViewBuilder private func details(_ a: ReceiptAmounts) -> some View {
        let sale = ticket.kind == .sell
        let holding = ticket.kind == .holding
        if !hidden {
            VStack(alignment: .leading, spacing: 3) {
                Text(sale ? "Sale proceeds · est." : holding ? "Position value" : a.value == nil ? "Matched amount" : "Fill value at order midpoint")
                    .font(Typography.callout)
                Text(money(sale ? a.proceeds : a.value ?? a.matched))
                    .font(Typography.display.monospacedDigit()).minimumScaleFactor(0.7)
                if !sale, let gain = a.gain {
                    let percent = a.returnPercent.map { String(format: " (%+.2f%%)", $0) } ?? ""
                    Text((holding ? "Unrealized " : "Est. P&L ") + money(gain, signed: true) + percent)
                        .font(Typography.subheadlineMedium.monospacedDigit())
                }
            }
        }
        VStack(alignment: .leading, spacing: 14) {
            row {
                if !hidden { metric(sale ? "Sold" : "Shares", quantity(a.shares)) }
                metric(sale ? "Avg. entry" : "Avg. price", Format.tradePrice(a.entry))
                metric(sale ? "Exit price" : holding ? "Current" : "Order mid", Format.tradePrice(sale ? a.exit : a.mark))
            }
            if !hidden {
                rule
                row {
                    metric(sale ? "Gross" : holding ? "Total paid" : "Matched", money(a.matched ?? a.cost))
                    metric(holding ? "Entry fees" : "Est. fees", money(a.fees))
                    if sale {
                        metric("Est. remaining", quantity(a.remaining))
                    } else {
                        metric(holding ? "Max loss" : "Est. max loss", money(a.cost))
                    }
                }
                rule
                if sale {
                    row {
                        metric("Est. cost basis", money(a.cost))
                        metric("Est. sale P&L", money(a.gain, signed: true))
                        if let percent = a.returnPercent {
                            metric("Est. return", String(format: "%+.2f%%", percent))
                        }
                    }
                } else {
                    row {
                        metric("Payout if won", money(a.payout))
                        metric(holding ? "Profit if won" : "Est. profit if won", money(a.profitIfWon, signed: true))
                    }
                }
            }
        }
        .padding(16)
        .background(LinearGradient(colors: [.white.opacity(0.13), .white.opacity(0.05)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.2)))
    }

    private var rule: some View { Rectangle().fill(.white.opacity(0.24)).frame(height: 1) }

    private func row<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return layout { content() }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Typography.caption).foregroundStyle(.white.opacity(0.92))
            Text(value).font(Typography.headline.monospacedDigit()).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func money(_ amount: Double?, signed: Bool = false) -> String {
        guard let amount, amount.isFinite else { return "—" }
        if amount != 0 && abs(amount) < 0.005 { return (amount < 0 ? "−" : "") + "<$0.01" }
        return Format.currency(amount, showSign: signed)
    }

    private func quantity(_ value: Double?) -> String {
        value?.formatted(.number.precision(.fractionLength(0...6))) ?? "—"
    }
}
private struct ReceiptPNG: FileDocument, Transferable {
    static var readableContentTypes: [UTType] { [.png] }
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in item.data }
            .suggestedFileName("Pulse.png")
    }
    let id = UUID()
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct TicketPreview: View {
    let ticket: TradeTicket
    let done: () -> Void
    @State private var hidden = false
    @State private var image: UIImage?
    @State private var sampled: TicketPalette?
    @State private var exported: ReceiptPNG?
    @State private var preview: UIImage?
    @State private var exporting = false
    @State private var saveNote: String?
    @State private var failed = false

    private var palette: TicketPalette { sampled ?? .fallback(ticket.title) }
    private var face: some View {
        ReceiptFace(ticket: ticket, hidden: hidden, image: image, palette: palette)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                face.frame(maxWidth: 520).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .overlay(alignment: .topTrailing) {
                Button(action: done) {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                        .background(.black.opacity(0.35), in: Circle())
                }
                .accessibilityLabel("Close receipt").padding(10)
            }
            if let saveNote { Text(saveNote).font(Typography.footnote) }
            controls.padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: 520)
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .background(palette.shades.base.ignoresSafeArea())
        .task(id: ticket) {
            sampled = nil
            image = nil
            render()
            for candidate in ticket.artwork {
                guard !Task.isCancelled else { return }
                guard let candidate, let url = URL(string: candidate), url.scheme == "https",
                      let art = await ImagePipeline.shared.image(url, maxPixel: 1200) else { continue }
                guard !Task.isCancelled else { return }
                image = art
                sampled = TicketPalette.sample(art)
                render()
                break
            }
        }
        .fileExporter(isPresented: $exporting, document: exported, contentType: .png, defaultFilename: "Pulse") { result in
            switch result {
            case .success: saveNote = "Saved to Files"
            case .failure: saveNote = "Couldn’t save the image. Try again."
            }
        }
    }

    @ViewBuilder private var controls: some View {
        if let exported, let preview {
            HStack(spacing: 12) {
                if ticket.amounts != nil {
                    Button {
                        hidden.toggle()
                        render()
                    } label: {
                        circle(hidden ? "eye.slash" : "eye")
                    }
                    .accessibilityLabel(hidden ? "Show amounts" : "Hide amounts")
                }
                ShareLink(item: exported, preview: SharePreview("Pulse", image: Image(uiImage: preview))) {
                    Label(ticket.kind == .holding ? "Share position" : "Share trade", systemImage: "square.and.arrow.up")
                        .font(Typography.button).foregroundStyle(.black)
                        .padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 54)
                        .background(palette.shades.button, in: Capsule())
                }
                .id(exported.id)
                Button { exporting = true } label: { circle("arrow.down.to.line") }
                    .accessibilityLabel("Save to Files")
            }
        } else if failed {
            Button("Retry creating receipt") { render() }
        } else {
            ProgressView().frame(height: 54)
        }
    }

    private func circle(_ symbol: String) -> some View {
        Image(systemName: symbol).frame(width: 54, height: 54)
            .background(.white.opacity(0.14), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.25)))
    }

    @MainActor private func render() {
        saveNote = nil
        let renderer = ImageRenderer(content: face.frame(width: 390)
            .environment(\.dynamicTypeSize, .large))
        renderer.scale = 3
        preview = renderer.uiImage
        let data = preview?.pngData()
        exported = data.map { ReceiptPNG(data: $0) }
        failed = exported == nil
    }
}
