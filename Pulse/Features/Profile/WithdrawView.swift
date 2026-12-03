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
    @State private var done = false

    private var session: SessionStore { environment.session }
    private var amount: Double { Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var wallet: String { session.account?.wallet ?? "" }

    private var inputProblem: String? {
        if amount <= 0 { return nil }
        if let available = session.availableBalance, amount > available + 0.000_001 {
            return "That's more than the \(Format.currency(available)) available."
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
                    } else if reviewing {
                        review
                    } else {
                        form
                    }
                    if let error { errorNote(error) }
                }
                .padding(Layout.gutter)
            }
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle("Withdraw")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(done ? "Done" : "Cancel") { dismiss() }
                        .foregroundStyle(Brand.ink)
                        .disabled(isWorking)
                }
            }
        }
        .interactiveDismissDisabled(isWorking)
    }

    // MARK: Form

    private var form: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                Text("AMOUNT")
                    .font(Typography.overline).tracking(0.8)
                    .foregroundStyle(Brand.inkTertiary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("$").font(Typography.currencyLarge).foregroundStyle(Brand.inkTertiary)
                    TextField("0", text: $amountText)
                        .font(Typography.currencyLarge)
                        .foregroundStyle(Brand.ink)
                        .keyboardType(.decimalPad)
                    if let available = session.availableBalance {
                        Button("Max") { amountText = String(format: "%.2f", floor(available * 100) / 100) }
                            .font(Typography.buttonSmall)
                            .foregroundStyle(Brand.ink)
                    }
                }
                if let available = session.availableBalance {
                    Text("\(Format.currency(available)) available")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                }
            }
            .padding(Layout.Space.l)
            .chunkyCard()

            VStack(alignment: .leading, spacing: Layout.Space.s) {
                Text("TO (POLYGON ADDRESS)")
                    .font(Typography.overline).tracking(0.8)
                    .foregroundStyle(Brand.inkTertiary)
                HStack(spacing: Layout.Space.s) {
                    TextField("0x…", text: $recipient)
                        .font(Typography.bodyMedium)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, Layout.Space.l)
                        .frame(height: 50)
                        .background(Capsule().fill(Brand.cardSunken))
                    Button("Paste") {
                        #if canImport(UIKit)
                        recipient = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        #endif
                    }
                    .font(Typography.buttonSmall)
                    .foregroundStyle(Brand.ink)
                }
                Label("Only send to a Polygon address that accepts pUSD. Sending to another network or an exchange that doesn't support pUSD on Polygon loses the funds.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.caution)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Layout.Space.l)
            .chunkyCard()

            if let problem = inputProblem {
                Text(problem)
                    .font(Typography.footnote)
                    .foregroundStyle(Palette.danger)
            }

            Button("Review") { error = nil; reviewing = true }
                .buttonStyle(.chunkyInk)
                .disabled(!canReview)
        }
    }

    // MARK: Review

    private var review: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            VStack(alignment: .leading, spacing: Layout.Space.m) {
                Text("You're sending")
                    .font(Typography.subheadline)
                    .foregroundStyle(Brand.inkSecondary)
                Text("\(Format.currency(amount)) pUSD")
                    .font(Typography.currencyLarge)
                    .foregroundStyle(Brand.ink)
                Text("to")
                    .font(Typography.subheadline)
                    .foregroundStyle(Brand.inkSecondary)
                // The full address, grouped for checking by eye.
                Text(grouped(EthereumAddress.checksummed(recipient.trimmingCharacters(in: .whitespacesAndNewlines))))
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Brand.ink)
                    .textSelection(.enabled)
                Text("On Polygon. Withdrawals can't be reversed — check the address against where you copied it.")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Layout.Space.l)
            .chunkyCard()

            Button {
                Task { await send() }
            } label: {
                if isWorking {
                    HStack(spacing: Layout.Space.s) { ProgressView().tint(.white); Text("Sending…") }
                } else {
                    Label("Withdraw \(Format.currency(amount))", systemImage: "faceid")
                }
            }
            .buttonStyle(.chunkyInk)
            .disabled(isWorking)

            Button("Edit") { reviewing = false }
                .font(Typography.buttonSmall)
                .foregroundStyle(Brand.inkSecondary)
                .frame(maxWidth: .infinity)
                .disabled(isWorking)
        }
    }

    private var doneView: some View {
        VStack(spacing: Layout.Space.l) {
            Pip(pose: .yay, size: 150, shadow: Brand.cardShadow)
            Text("Sent \(Format.currency(amount))")
                .font(Typography.title)
                .foregroundStyle(Brand.ink)
            Text("It's on its way to \(EthereumAddress.short(EthereumAddress.checksummed(recipient))).")
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Layout.Space.xl)
    }

    private func errorNote(_ message: String) -> some View {
        HStack(alignment: .top, spacing: Layout.Space.s) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Palette.caution)
            Text(message)
                .font(Typography.footnote)
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Layout.Space.m)
        .chunkyCard(radius: Layout.Radius.medium)
    }

    // MARK: Actions

    private func send() async {
        error = nil
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.withdraw(dollars: amount, to: recipient)
            done = true
        } catch let withdrawError as SessionStore.WithdrawError {
            error = withdrawError.message
        } catch SignerError.signingFailed(let reason) {
            error = reason
        } catch RelayerClient.RelayerError.timedOut {
            error = "Polymarket is taking a while. Check your balance in a minute before trying again."
        } catch {
            self.error = "The withdrawal didn't go through. Your funds haven't moved."
        }
    }

    /// `0x1234 5678 …` in groups of four, easier to compare by eye.
    private func grouped(_ address: String) -> String {
        let body = Array(address.dropFirst(2))
        let groups = stride(from: 0, to: body.count, by: 4).map { String(body[$0..<min($0 + 4, body.count)]) }
        return "0x " + groups.joined(separator: " ")
    }
}
