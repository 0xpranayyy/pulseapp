import SwiftUI
import PulseCore

/// Deletes the Pulse account from inside the app (App Store guideline
/// 5.1.1(v)). Says plainly what goes and what stays, asks for anything left
/// in the wallet to be withdrawn first, and needs the word typed and Face ID
/// before anything is deleted.
struct DeleteAccountView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var confirmation = ""
    @State private var deleting = false
    @State private var error: String?
    @State private var showsWithdraw = false
    @FocusState private var typing: Bool

    private static let word = "DELETE"
    private var session: SessionStore { environment.session }
    private var confirmed: Bool {
        confirmation.trimmingCharacters(in: .whitespaces).uppercased() == Self.word
    }

    /// Money still in a Pulse wallet. A linked account's funds stay on
    /// Polymarket, so they don't count here.
    private var leftInWallet: Double {
        guard !session.isLinked else { return 0 }
        return (session.availableBalance ?? 0) + (session.portfolioValue ?? 0) + environment.separateBalance
    }

    private var leftNotice: String {
        #if PERPS
        // Perps keeps its own balance, and it goes with the wallet too.
        if environment.separateBalance > 0.01 {
            return "You still have \(Format.currency(leftInWallet)) in this account, \(Format.currency(environment.separateBalance)) of it in Perps. Move that back to your wallet, then withdraw it all before deleting."
        }
        #endif
        return "You still have \(Format.currency(leftInWallet)) in this account. Withdraw it before deleting."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    Text("Deleting your account can’t be undone.")
                        .font(Typography.title2)
                        .foregroundStyle(Brand.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 0) {
                        fact("person.crop.circle.badge.xmark",
                             "Your Pulse login and the wallet created for it are deleted.")
                        fact("key", "Every key and setting Pulse keeps on this iPhone is removed.")
                        fact("link", session.isLinked
                             ? "Your Polymarket account isn’t deleted. Pulse only removes its key from this iPhone."
                             : "Money left in the wallet can’t be recovered afterwards.")
                    }

                    if leftInWallet > 0.01 {
                        InlineNotice(
                            message: leftNotice,
                            kind: .caution,
                            actionTitle: session.canWithdraw ? "Withdraw" : nil
                        ) { showsWithdraw = true }
                    }

                    VStack(alignment: .leading, spacing: Layout.Space.s) {
                        Text("Type \(Self.word) to confirm")
                            .font(Typography.subheadlineMedium)
                            .foregroundStyle(Brand.inkSecondary)
                        TextField(Self.word, text: $confirmation)
                            .font(Typography.bodyMedium)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .focused($typing)
                            .padding(.horizontal, Layout.Space.m)
                            .frame(minHeight: 50)
                            .background(Brand.card, in: RoundedRectangle(cornerRadius: Layout.Radius.medium))
                            .accessibilityLabel("Type \(Self.word) to confirm")
                    }

                    if let error {
                        InlineNotice(message: error, kind: .error)
                    }
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.s)
                .padding(.bottom, Layout.Space.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await delete() }
                } label: {
                    if deleting { ProgressView().tint(.white) } else { Text("Delete account") }
                }
                .buttonStyle(.prominent(Palette.danger))
                .disabled(!confirmed || deleting)
                .opacity(confirmed ? 1 : 0.45)
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.s)
                .padding(.bottom, Layout.Space.m)
                .background(Brand.canvas)
            }
            // The figure above is what would be lost: read it fresh.
            .task { await session.refreshBalances() }
            .background(Brand.canvas)
            .navigationTitle("Delete account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }.disabled(deleting)
                }
            }
            .sheet(isPresented: $showsWithdraw) { WithdrawView() }
            .interactiveDismissDisabled(deleting)
        }
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: Layout.Space.m) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Brand.inkSecondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(text)
                    .font(Typography.callout)
                    .foregroundStyle(Brand.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, Layout.Space.m)
            DottedRule()
        }
    }

    private func delete() async {
        guard confirmed, !deleting else { return }
        typing = false
        deleting = true
        error = nil
        defer { deleting = false }
        do {
            try await session.deleteAccount()
            Haptics.success(enabled: environment.settings.hapticsEnabled)
            dismiss()
        } catch let failure as SessionStore.DeleteAccountError {
            error = failure.message
            Haptics.warning(enabled: environment.settings.hapticsEnabled)
        } catch {
            // Face ID cancelled: nothing was deleted, nothing to say.
        }
    }
}
