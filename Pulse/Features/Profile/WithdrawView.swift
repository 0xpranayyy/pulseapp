import SwiftUI
import PulseCore
#if canImport(UIKit)
import UIKit
#endif

/// Move pUSD out of the trading wallet to another Polygon address.
///
/// Two screens: enter, then review. Review repeats the amount and the full
/// destination address, warns that it must be a Polygon address, and the
/// final tap asks for Face ID — a withdrawal can't be undone, so every
/// check happens before money moves.
struct WithdrawView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var amountText = ""
    @State private var recipient = ""
    @State private var reviewing = false
    @State private var isWorking = false
    @State private var error: String?
    @State private var receipt: SessionStore.WithdrawalReceipt? = Self.screenshotReceipt

    /// A made-up receipt for the `withdrawn` screenshot route. Debug only.
    private static var screenshotReceipt: SessionStore.WithdrawalReceipt? {
        #if DEBUG
        guard ScreenshotRoute.is("withdrawn") else { return nil }
        return SessionStore.WithdrawalReceipt(
            amount: 6, recipient: "0x3b72Ac0e2D1Fa5E9b4C8d7E6f5A4b3C2d1E096Ed",
            from: "0x8F2a6B1c0D9e8F7a6B5c4D3e2F1a0B9c8D7e6F5a",
            transactionHash: "0x9c4e1f7a2b8d3c6e5f4a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e",
            relayId: nil, date: Date())
        #else
        return nil
        #endif
    }
    @State private var copied: String?
    private var done: Bool { receipt != nil }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var session: SessionStore { environment.session }
    private var amount: Double { Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var wallet: String { session.account?.wallet ?? "" }

    private var inputProblem: String? {
        if amount <= 0 { return nil }
        if let available = session.availableBalance, amount > available + 0.000_001 {
            return "That’s more than the \(Format.currency(available)) available."
        }
        if recipient.isEmpty { return nil }
        return EthereumAddress.withdrawalProblem(recipient, from: wallet)
    }

    private var canReview: Bool {
        amount > 0 && !recipient.isEmpty && inputProblem == nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    if done {
                        doneView
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else if reviewing {
                        review
                            .transition(stepTransition)
                    } else {
                        form
                            .transition(stepTransition)
                    }
                    if let error {
                        errorNote(error)
                            .transition(.opacity)
                    }
                }
                .padding(Layout.gutter)
                .animation(Motion.phase, value: reviewing)
                .animation(Motion.phase, value: done)
                .animation(Motion.quick, value: error)
            }
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle("Withdraw")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The receipt has its own Done; one is enough.
                if !done {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                            .foregroundStyle(Brand.ink)
                            .disabled(isWorking)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isWorking)
    }

    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 28)),
            removal: .opacity.combined(with: .offset(x: -28))
        )
    }

    // MARK: Form

    private var form: some View {
        VStack(alignment: .leading, spacing: Layout.Space.xl) {
            // The amount is the whole first screen: large, centred, and
            // typed straight in, the way the trade sheet asks for money.
            VStack(spacing: Layout.Space.s) {
                Text("Amount")
                    .overlineStyle()
                    .foregroundStyle(Brand.inkTertiary)
                HStack(alignment: .firstTextBaseline, spacing: Layout.Space.xxs) {
                    Text("$")
                        .font(Typography.currencyLarge)
                        .foregroundStyle(amount > 0 ? Brand.ink : Brand.inkTertiary)
                    TextField("0", text: $amountText)
                        .font(Typography.amountHero)
                        .foregroundStyle(Brand.ink)
                        .keyboardType(.decimalPad)
                        .fixedSize()
                        .accessibilityLabel("Amount in dollars")
                }
                .frame(maxWidth: .infinity)
                if let available = session.availableBalance {
                    HStack(spacing: Layout.Space.s) {
                        Text("\(Format.currency(available)) available")
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.inkSecondary)
                        Button("Max") {
                            amountText = String(format: "%.2f", floor(available * 100) / 100)
                            Haptics.selection(enabled: environment.settings.hapticsEnabled)
                        }
                        .font(Typography.footnote.weight(.semibold))
                        .foregroundStyle(Brand.ink)
                        .padding(.horizontal, Layout.Space.m)
                        .frame(height: 26)
                        .background(Capsule().fill(Brand.card))
                        .frame(minHeight: Layout.Size.minimumTapTarget)
                        .contentShape(Rectangle())
                    }
                }
            }
            .padding(.top, Layout.Space.l)

            VStack(alignment: .leading, spacing: Layout.Space.s) {
                Text("To · Polygon address")
                    .overlineStyle()
                    .foregroundStyle(Brand.inkTertiary)
                HStack(spacing: Layout.Space.s) {
                    TextField("0x…", text: $recipient)
                        .font(Typography.bodyMedium.monospacedDigit())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Paste") {
                        #if canImport(UIKit)
                        recipient = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        #endif
                        Haptics.selection(enabled: environment.settings.hapticsEnabled)
                    }
                    .buttonStyle(.text(Brand.ink))
                }
                .padding(.leading, Layout.Space.l)
                .padding(.trailing, Layout.Space.s)
                .frame(minHeight: 54)
                .background(
                    RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                        .fill(Brand.card)
                )

                HStack(alignment: .top, spacing: Layout.Space.s) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.caution)
                        .padding(.top, Layout.Space.xxs)
                        .accessibilityHidden(true)
                    Text("Only send to a Polygon address that accepts pUSD. Sending to another network, or to an exchange that doesn’t support pUSD on Polygon, loses the funds.")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, Layout.Space.xs)
            }

            if let problem = inputProblem {
                Text(problem)
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.noInk)
                    .transition(.opacity)
            }

            Button("Review") { error = nil; reviewing = true }
                .buttonStyle(.primary)
                .disabled(!canReview)
        }
        .animation(Motion.quick, value: inputProblem)
    }

    // MARK: Review

    private func reviewLine(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(Typography.callout).foregroundStyle(Brand.inkSecondary)
            Spacer()
            Text(value).font(Typography.bodyMedium.monospacedDigit()).foregroundStyle(Brand.ink)
        }
        .frame(minHeight: 40)
        .accessibilityElement(children: .combine)
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: Layout.Space.xl) {
            VStack(spacing: Layout.Space.xs) {
                Text("You’re sending")
                    .font(Typography.subheadline)
                    .foregroundStyle(Brand.inkSecondary)
                Text(Format.currency(amount))
                    .font(Typography.amountHero)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("pUSD on Polygon")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkTertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Layout.Space.l)

            VStack(alignment: .leading, spacing: Layout.Space.s) {
                Text("To")
                    .overlineStyle()
                    .foregroundStyle(Brand.inkTertiary)
                // The full address, grouped in fours for checking by eye.
                Text(grouped(EthereumAddress.checksummed(recipient.trimmingCharacters(in: .whitespacesAndNewlines))))
                    .font(.system(.body, design: .monospaced, weight: .medium))
                    .foregroundStyle(Brand.ink)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Layout.Space.l)
                    .background(
                        RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                            .fill(Brand.card)
                    )
                VStack(spacing: 0) {
                    reviewLine("You receive", Format.currency(amount))
                    DottedRule()
                    reviewLine("Network fee", "Free · Pulse pays it")
                }
                .padding(.top, Layout.Space.s)
                Text("Withdrawals can’t be reversed. Check the address against where you copied it.")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: Layout.Space.s) {
                Button {
                    Task { await send() }
                } label: {
                    if isWorking {
                        HStack(spacing: Layout.Space.s) { ProgressView().tint(Brand.onAccent); Text("Sending…") }
                    } else {
                        Label("Withdraw \(Format.currency(amount))", systemImage: "faceid")
                    }
                }
                .buttonStyle(.primary)
                .disabled(isWorking)
                .buttonLoading(isWorking)

                Button("Edit") { reviewing = false }
                    .buttonStyle(.text(Brand.inkSecondary))
                    .frame(maxWidth: .infinity)
                    .disabled(isWorking)
            }
        }
    }

    // MARK: Receipt

    /// A receipt worth keeping: what moved, where, when, and the transaction
    /// to check it by, each line copyable, with the explorer one tap away.
    @ViewBuilder private var doneView: some View {
        if let receipt {
            VStack(spacing: Layout.Space.xl) {
                // The mark arrives with one ring, the way a trade lands.
                ZStack {
                    Ripple(tint: Brand.yes, size: 132)
                    Circle()
                        .fill(Brand.yes)
                        .frame(width: 76, height: 76)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(height: 132)
                .accessibilityHidden(true)

                VStack(spacing: Layout.Space.xs) {
                    Text("Withdrawal sent")
                        .font(Typography.subheadline)
                        .foregroundStyle(Brand.inkSecondary)
                    CountUp(value: receipt.amount, format: { Format.currency($0) })
                        .font(Typography.amountHero)
                        .foregroundStyle(Brand.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    HStack(spacing: Layout.Space.xs) {
                        Circle().fill(Brand.yes).frame(width: 7, height: 7)
                        Text("Confirmed on Polygon")
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.inkSecondary)
                    }
                }

                VStack(spacing: 0) {
                    receiptRow("Amount", value: "\(Format.currency(receipt.amount)) pUSD")
                    DottedRule()
                    addressRow("To", receipt.recipient)
                    DottedRule()
                    addressRow("From", receipt.from, caption: session.isLinked ? "Your Polymarket account" : "Your Pulse account")
                    DottedRule()
                    receiptRow("Network", value: "Polygon")
                    DottedRule()
                    receiptRow("Network fee", value: "Free", caption: "Pulse covers the gas")
                    DottedRule()
                    receiptRow("Date", value: receipt.date.formatted(date: .abbreviated, time: .omitted))
                    DottedRule()
                    receiptRow("Time", value: receipt.date.formatted(date: .omitted, time: .shortened))
                    if let hash = receipt.transactionHash {
                        DottedRule()
                        copyRow("Transaction", display: EthereumAddress.short(hash), copy: hash)
                    }
                }
                .padding(.horizontal, Layout.Space.l)
                .background(
                    RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                        .fill(Brand.card)
                )

                VStack(spacing: Layout.Space.s) {
                    Button("Done") { dismiss() }
                        .buttonStyle(.primary)
                    HStack(spacing: Layout.Space.s) {
                        if let url = explorerURL(receipt) {
                            Link(destination: url) {
                                Label("Polygonscan", systemImage: "arrow.up.forward.square")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.pill)
                        }
                        ShareLink(item: shareText(receipt)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.pill)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Layout.Space.l)
            .sensoryFeedback(.selection, trigger: copied)
        }
    }

    private func receiptRow(_ label: String, value: String, caption: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Layout.Space.m) {
            Text(label)
                .font(Typography.subheadline)
                .foregroundStyle(Brand.inkSecondary)
            Spacer(minLength: Layout.Space.s)
            VStack(alignment: .trailing, spacing: Layout.Space.xxs) {
                Text(value)
                    .font(Typography.subheadlineMedium.monospacedDigit())
                    .foregroundStyle(Brand.ink)
                if let caption {
                    Text(caption)
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                }
            }
            .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, Layout.Space.m)
        .accessibilityElement(children: .combine)
    }

    /// An address in full, grouped in fours, with a copy button.
    private func addressRow(_ label: String, _ address: String, caption: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xs) {
            HStack {
                Text(label)
                    .font(Typography.subheadline)
                    .foregroundStyle(Brand.inkSecondary)
                if let caption {
                    Text(caption)
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                }
                Spacer()
                copyButton(address)
            }
            Text(grouped(address))
                .font(.system(.footnote, design: .monospaced, weight: .medium))
                .foregroundStyle(Brand.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Layout.Space.m)
    }

    private func copyRow(_ label: String, display: String, copy: String) -> some View {
        HStack(spacing: Layout.Space.m) {
            Text(label)
                .font(Typography.subheadline)
                .foregroundStyle(Brand.inkSecondary)
            Spacer(minLength: Layout.Space.s)
            Text(display)
                .font(.system(.subheadline, design: .monospaced, weight: .medium))
                .foregroundStyle(Brand.ink)
            copyButton(copy)
        }
        .padding(.vertical, Layout.Space.m)
    }

    private func copyButton(_ value: String) -> some View {
        Button {
            #if canImport(UIKit)
            UIPasteboard.general.string = value
            #endif
            copied = value
            Task {
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                if copied == value { copied = nil }
            }
        } label: {
            Image(systemName: copied == value ? "checkmark" : "doc.on.doc")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(copied == value ? Brand.yesInk : Brand.inkSecondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copied == value ? "Copied" : "Copy")
    }

    private func explorerURL(_ receipt: SessionStore.WithdrawalReceipt) -> URL? {
        if let hash = receipt.transactionHash { return URL(string: "https://polygonscan.com/tx/\(hash)") }
        return URL(string: "https://polygonscan.com/address/\(receipt.from)#tokentxns")
    }

    private func shareText(_ receipt: SessionStore.WithdrawalReceipt) -> String {
        var lines = [
            "Pulse withdrawal",
            "\(Format.currency(receipt.amount)) pUSD on Polygon",
            "To \(receipt.recipient)",
            receipt.date.formatted(date: .abbreviated, time: .shortened)
        ]
        if let hash = receipt.transactionHash { lines.append("https://polygonscan.com/tx/\(hash)") }
        return lines.joined(separator: "\n")
    }

    private func errorNote(_ message: String) -> some View {
        InlineNotice(message: message)
    }

    // MARK: Actions

    private func send() async {
        error = nil
        isWorking = true
        defer { isWorking = false }
        do {
            receipt = try await session.withdraw(dollars: amount, to: recipient)
            Haptics.success(enabled: environment.settings.hapticsEnabled)
        } catch let withdrawError as SessionStore.WithdrawError {
            error = withdrawError.message
        } catch SignerError.cancelled {
            // Turned down Face ID: nothing was sent, and nothing went wrong.
            return
        } catch SignerError.blocked(let reason) {
            error = reason
        } catch RelayerClient.RelayerError.timedOut {
            error = "Polymarket is taking a while. Check your balance in a minute before trying again."
        } catch {
            self.error = "The withdrawal didn’t go through. Your funds haven’t moved."
        }
        if !done { Haptics.error(enabled: environment.settings.hapticsEnabled) }
    }

    /// `0x1234 5678 …` in groups of four, easier to compare by eye.
    private func grouped(_ address: String) -> String {
        let body = Array(address.dropFirst(2))
        let groups = stride(from: 0, to: body.count, by: 4).map { String(body[$0..<min($0 + 4, body.count)]) }
        return "0x " + groups.joined(separator: " ")
    }
}
