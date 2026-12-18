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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                ToolbarItem(placement: .cancellationAction) {
                    Button(done ? "Done" : "Cancel") { dismiss() }
                        .foregroundStyle(Brand.ink)
                        .disabled(isWorking)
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
                    Text("Only send to a Polygon address that accepts pUSD. Sending to another network, or to an exchange that doesn't support pUSD on Polygon, loses the funds.")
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

    private var review: some View {
        VStack(alignment: .leading, spacing: Layout.Space.xl) {
            VStack(spacing: Layout.Space.xs) {
                Text("You're sending")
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
                Text("Withdrawals can't be reversed. Check the address against where you copied it.")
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

    private var doneView: some View {
        VStack(spacing: Layout.Space.l) {
            MoodGlyph(mood: .yay, size: 96)
            Text("Sent \(Format.currency(amount))")
                .font(Typography.display)
                .foregroundStyle(Brand.ink)
            Text("It's on its way to \(EthereumAddress.short(EthereumAddress.checksummed(recipient))).")
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
                .multilineTextAlignment(.center)
            Button("Done") { dismiss() }
                .buttonStyle(.primary)
                .padding(.top, Layout.Space.l)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Layout.Space.xl)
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
            try await session.withdraw(dollars: amount, to: recipient)
            done = true
            Haptics.success(enabled: environment.settings.hapticsEnabled)
        } catch let withdrawError as SessionStore.WithdrawError {
            error = withdrawError.message
        } catch SignerError.signingFailed(let reason) {
            error = reason
        } catch RelayerClient.RelayerError.timedOut {
            error = "Polymarket is taking a while. Check your balance in a minute before trying again."
        } catch {
            self.error = "The withdrawal didn't go through. Your funds haven't moved."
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
