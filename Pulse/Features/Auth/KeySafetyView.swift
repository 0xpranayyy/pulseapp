import SwiftUI
import PulseCore

/// "How is my account protected?" — answered in plain words where people ask it.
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
                        Text("How your account is protected")
                            .font(Typography.title)
                            .foregroundStyle(Brand.ink)
                        Text("You sign in with email, Apple or Google. A new Pulse wallet has no password, key or recovery phrase to keep safe.")
                            .font(Typography.callout)
                            .foregroundStyle(Brand.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    card("person.crop.circle.badge.checkmark", "Your wallet",
                         "Privy holds your wallet's key in secure hardware. Pulse never sees it or stores it; it only asks the wallet to sign.")

                    card("arrow.triangle.2.circlepath", "A new phone",
                         "Sign in again with the same email, Apple or Google account and your wallet, funds and positions are back. Nothing to write down.")

                    card("bolt.shield", "Instant trading",
                         "Your wallet approves a trade-only key once, so orders sign straight away. That key can't withdraw, stays locked by this iPhone's Secure Enclave, and renews itself before it expires.")

                    card("faceid", "Withdrawals",
                         "Money only leaves your account when your wallet signs it, after Face ID or your passcode.")

                    card("link", "A linked Polymarket account",
                         "If you link the account you already trade with, its key is sealed by this iPhone's Secure Enclave and opens only with your Face ID. It never leaves the phone, isn't backed up, and Pulse's servers never see it. If you link with a recovery phrase, Pulse uses it once on this iPhone to find the account, keeps only that account's key, and never saves the phrase.")

                    VStack(alignment: .leading, spacing: Layout.Space.s) {
                        Text("Good to know")
                            .font(Typography.title3)
                            .foregroundStyle(Brand.ink)
                        limit("Anyone who can sign in to your email, Apple or Google account can sign in to Pulse. Keep those secure.")
                        limit("A trade-only key can still place trades. Turn on Confirm trades with Face ID in Settings for extra safety.")
                        limit("Signing out or unlinking removes the trade-only key and any linked key from this iPhone, and switches the trade-only key off.")
                        limit("Older Polymarket accounts can't use a trade-only key, so each of their orders asks for Face ID.")
                        limit("Pulse only asks for a key or recovery phrase when you choose to link an account, and never by message, email or support chat.")
                        limit("A recovery phrase controls every account in that wallet app. Pulse keeps only the account you link, but enter a phrase only on a phone you trust.")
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
                .font(.system(size: 18, weight: .medium))
                .symbolVariant(.none)
                .foregroundStyle(Brand.ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Brand.card))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Layout.Space.xs) {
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
                .padding(.top, Layout.Space.s)
                .accessibilityHidden(true)
            Text(text)
                .font(Typography.footnote)
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
