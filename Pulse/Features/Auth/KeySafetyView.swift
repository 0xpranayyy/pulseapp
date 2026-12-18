import SwiftUI
import PulseCore

/// "Is my key safe?" — answered in plain words where people ask it.
///
/// Every statement here is true of the code, and `SECURITY.md` names the
/// file that makes it true. Keep the two in step: a reassuring sentence the
/// implementation does not back is worse than none.
struct KeySafetyView: View {
    @HotReloadObserver private var hotReload
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    VStack(alignment: .leading, spacing: Layout.Space.s) {
                        Text("Is my key safe?")
                            .font(Typography.title)
                            .foregroundStyle(Brand.ink)
                        Text("Here is exactly what Pulse does with your keys, and what it never does.")
                            .font(Typography.callout)
                            .foregroundStyle(Brand.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    card("text.badge.xmark", "Your recovery phrase",
                         "Pulse never asks for it, and refuses it if you paste one. A recovery phrase controls every account and chain it created — no trading app needs it.")

                    card("person.crop.circle.badge.checkmark", "Pulse wallet (email, Google, Apple)",
                         "Pulse never sees or stores this key. Privy secures it, and Pulse only asks it to sign.")

                    card("bolt.shield", "Your Polymarket account",
                         "The key you paste is used once, on this iPhone, to create a trade-only key — then it isn't saved. The trade-only key can't withdraw your funds, expires after 180 days, and is locked by this iPhone's Secure Enclave.")

                    card("faceid", "Older Polymarket accounts",
                         "These can't use trade-only keys yet, so your key stays on this iPhone only: encrypted by the Secure Enclave and behind Face ID, which every order asks for. Signing out deletes it.")

                    card("network.slash", "Never sent anywhere",
                         "Your keys are never sent to Pulse's server, to Polymarket, or to anyone. Only signatures and addresses leave your phone. Keys are excluded from backups and can't be copied to another device.")

                    VStack(alignment: .leading, spacing: Layout.Space.s) {
                        Text("Good to know")
                            .font(Typography.title3)
                            .foregroundStyle(Brand.ink)
                        limit("A hacked or jailbroken phone can't be fully trusted by any app.")
                        limit("A trade-only key can still place trades. Turn on Confirm trades with Face ID in Profile for extra safety.")
                        limit("Anyone who gets your exported key controls your account. Never paste it anywhere you don't trust, and never send it to anyone — Pulse will never ask.")
                        limit("Pulse can't recover a lost key. Polymarket keeps your account; you can export the key from polymarket.com again.")
                    }
                    .padding(Layout.Space.l)
                    .background(
                        RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                            .fill(Brand.card)
                    )
                    .padding(.top, Layout.Space.m)
                }
                .padding(Layout.gutter)
            }
            .background(Brand.canvas.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Brand.ink)
                }
            }
        }
    }

    /// One promise: a thin ink icon, a title and the detail, on the page
    /// with a dotted rule beneath, like a row in a spec sheet.
    private func card(_ symbol: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: Layout.Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .regular))
                .symbolVariant(.none)
                .foregroundStyle(Brand.ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Brand.card))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(Typography.headline)
                    .foregroundStyle(Brand.ink)
                Text(body)
                    .font(Typography.subheadline)
                    .foregroundStyle(Brand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Layout.Space.l)
        .overlay(alignment: .bottom) { DottedRule().padding(.leading, 40 + Layout.Space.m) }
    }

    private func limit(_ text: String) -> some View {
        HStack(alignment: .top, spacing: Layout.Space.s) {
            Circle()
                .fill(Brand.inkTertiary)
                .frame(width: 4, height: 4)
                .padding(.top, 7)
                .accessibilityHidden(true)
            Text(text)
                .font(Typography.footnote)
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
