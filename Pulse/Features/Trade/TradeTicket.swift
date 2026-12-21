import SwiftUI
import UniformTypeIdentifiers
import PulseCore

/// Only display data is exported. No order identifiers or wallet details.
struct TradeTicket: Equatable {
    let title: String
    let outcome: String
    let status: String
    let date: Date
    let shares: Double?
    let value: Double?
    let price: Double?
    let entry: Double?
    var hidden = false

    var tint: Color {
        switch status {
        case "Sold": Color(red: 1, green: 0.66, blue: 0.46)
        case "Holding": Color(red: 0.49, green: 0.91, blue: 0.73)
        default: Color(red: 0.77, green: 0.64, blue: 1)
        }
    }

    init(title: String, outcome: String, result: TradeResult) {
        self.title = title
        self.outcome = outcome
        status = result.side == .buy ? "Bought" : "Sold"
        date = result.receivedAt
        shares = result.reportedAmounts ? result.shares : nil
        value = result.reportedAmounts ? result.dollars : nil
        price = result.reportedAmounts && result.shares > 0 ? result.dollars / result.shares : nil
        entry = nil
    }

    init(position: Position) {
        title = position.title ?? position.displayTitle
        outcome = position.outcome ?? "Position"
        status = "Holding"
        date = Date()
        shares = position.currentSize
        value = position.currentValue
        price = position.currentPrice
        entry = position.avgPrice
    }
}

private struct ReceiptRule: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.midY))
        for i in 0..<28 {
            let end = rect.width * CGFloat(i + 1) / 28
            path.addQuadCurve(to: CGPoint(x: end, y: rect.midY),
                              control: CGPoint(x: end - rect.width / 56, y: i.isMultiple(of: 2) ? 0 : rect.height))
        }
        return path
    }
}

private struct ReceiptFace: View {
    let ticket: TradeTicket
    private let muted = Color(white: 0.36)

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(ticket.date.formatted(date: .abbreviated, time: .omitted))
                    .font(Typography.caption).foregroundStyle(.black.opacity(0.75))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.white.opacity(0.4), in: Capsule())
                Image("ReceiptMark").resizable().scaledToFit()
                    .frame(width: 156, height: 156)
                    .hueRotation(.degrees(ticket.status == "Sold" ? 110 : ticket.status == "Holding" ? -120 : 0))
                    .rotationEffect(.degrees(ticket.status == "Sold" ? 12 : -12))
                    .accessibilityHidden(true)
                Text(ticket.status + " " + ticket.outcome)
                    .font(Typography.probabilityLarge)
                    .tracking(Typography.displayTracking)
                Text(ticket.title)
                    .font(Typography.callout).foregroundStyle(muted)
                    .padding(.horizontal, 22).padding(.top, 8)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.top, 18)
            .background(LinearGradient(colors: [ticket.tint, .white], startPoint: .top,
                                       endPoint: UnitPoint(x: 0.5, y: 0.66)))
            VStack(spacing: 18) {
                if ticket.shares != nil {
                    HStack(alignment: .top, spacing: 8) {
                        if !ticket.hidden {
                            metric("Shares", Format.shares(ticket.shares))
                        } else if let entry = ticket.entry {
                            metric("Avg. entry", Format.tradePrice(entry))
                        }
                        metric(ticket.entry == nil ? "Avg. price" : "Market price", Format.tradePrice(ticket.price))
                        if !ticket.hidden {
                            metric(ticket.entry == nil ? "Trade value" : "Value", Format.currency(ticket.value))
                        }
                    }
                } else {
                    Text("Matched · Amounts pending").font(Typography.footnote).foregroundStyle(muted)
                }
                ReceiptRule().stroke(.black.opacity(0.11), lineWidth: 1).frame(height: 7)
                HStack(spacing: 5) {
                    PulseMark(size: 20, ink: .black)
                    Text("Pulse").font(Typography.headline)
                    Spacer()
                    Text(ticket.entry == nil ? "Trade receipt" : "Open position")
                        .font(Typography.footnote).foregroundStyle(muted)
                }
            }
            .padding(.horizontal, 18).padding(.top, 24).padding(.bottom, 18)
        }
        .foregroundStyle(.black)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.black.opacity(0.07)))
        .accessibilityElement(children: .combine)
    }

    private func metric(_ label: String, _ amount: String) -> some View {
        VStack(spacing: 4) {
            Text(label).font(Typography.caption).foregroundStyle(muted)
            Text(amount).font(Typography.bodyMedium.monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.55)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ReceiptPNG: FileDocument, Transferable {
    static var readableContentTypes: [UTType] { [.png] }
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in item.data }
            .suggestedFileName("Pulse.png")
    }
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
    @State private var hideSize = false
    @State private var exported: ReceiptPNG?
    @State private var exporting = false
    @State private var failed = false
    @State private var saveNote: String?

    private var visible: TradeTicket {
        var copy = ticket
        copy.hidden = hideSize
        return copy
    }

    var body: some View {
        VStack(spacing: 12) {
            Capsule().fill(Brand.hairline).frame(width: 38, height: 5).padding(.top, 10)
            Text(ticket.entry == nil ? "Trade matched" : "Share position").font(Typography.headline)
            ScrollView {
                VStack(spacing: 20) {
                    ReceiptFace(ticket: visible)
                        .shadow(color: .black.opacity(0.07), radius: 12, y: 6)
                    if ticket.shares != nil {
                        Toggle("Hide amounts", isOn: Binding(get: { hideSize }, set: { value in
                            exported = nil
                            hideSize = value
                        }))
                        .font(Typography.callout)
                        .padding(.horizontal, 4)
                    }
                    if let saveNote { Text(saveNote).font(Typography.footnote) }
                }
                .frame(maxWidth: 390)
                .padding(.horizontal, Layout.gutter).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            if let exported, let image = UIImage(data: exported.data) {
                HStack(spacing: 12) {
                    Button { exporting = true } label: {
                        Label("Save", systemImage: "arrow.down.to.line")
                    }
                    .buttonStyle(.prominent(Brand.cardSunken, ink: Brand.ink))
                    ShareLink(item: exported, preview: SharePreview("Pulse", image: Image(uiImage: image))) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.primary)
                }
                .padding(.horizontal, Layout.gutter)
            } else if failed {
                Button("Retry creating receipt") { render() }
            } else {
                ProgressView().frame(height: 50)
            }
            Button("Done", action: done).font(Typography.button).foregroundStyle(Brand.ink)
                .frame(minHeight: 44)
        }
        .background(Brand.canvas.ignoresSafeArea())
        .task(id: visible) { render() }
        .fileExporter(isPresented: $exporting, document: exported, contentType: .png, defaultFilename: "Pulse") { result in
            switch result {
            case .success: saveNote = "Saved to Files"
            case .failure: saveNote = "Couldn’t save the image. Try again."
            }
        }
    }

    @MainActor private func render() {
        saveNote = nil
        let renderer = ImageRenderer(content: ReceiptFace(ticket: visible)
            .frame(width: 360).padding(18).background(.white)
            .environment(\.dynamicTypeSize, .large))
        renderer.scale = 3
        let data = renderer.uiImage?.pngData()
        exported = data.map { ReceiptPNG(data: $0) }
        failed = exported == nil
    }
}
