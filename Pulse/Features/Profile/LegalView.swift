import SwiftUI
import PulseCore

/// Risks and terms, one tap away from Profile instead of filling it.
///
/// The risk wording is `RiskNotice.fullText`, the same sentences shown
/// before the first trade, so the two can't drift apart.
struct LegalView: View {
    @HotReloadObserver private var hotReload
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    Text("Legal")
                        .font(Typography.title)
                        .foregroundStyle(Brand.ink)

                    section("Risk", RiskNotice.fullText)
                    DottedRule()
                    section("Independence", """
                        Pulse is an independent app built on Polymarket's public API. \
                        It is not affiliated with, endorsed by, or operated by Polymarket.
                        """)
                    DottedRule()
                    section("Eligibility", """
                        Which markets you can see and trade depends on your jurisdiction \
                        and account status, which Polymarket determines. Pulse does not \
                        work around those controls.
                        """)
                    DottedRule()
                    section("Your data", """
                        Sign-in is handled by Privy. Market data and your orders go to \
                        Polymarket. Gas-free wallet transactions pass through Pulse's \
                        relay server on their way to Polymarket's relayer.
                        """)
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

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xs) {
            Text(title)
                .font(Typography.headline)
                .foregroundStyle(Brand.ink)
            Text(body)
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
