import SwiftUI
import PulseCore
#if canImport(UIKit)
import UIKit
#endif

/// Link an existing Polymarket account to your Pulse sign-in, by the
/// account's exported key, so its balance, positions, orders and history are
/// what Pulse shows and trades.
///
/// A third-party app can only trade a polymarket.com account with its key,
/// so the screen is built to make that safe and legible: it shows whose
/// account the key opens before anything happens, says exactly what Pulse
/// keeps and how, clears the clipboard after pasting, hides itself from
/// screen recording and the app switcher, and forgets the field when it
/// closes. Recovery phrases are refused outright.
struct LinkAccountView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var isCaptured = Self.screenIsCaptured

    @State private var key = ""
    @State private var preview: SessionStore.LinkPreview?
    @State private var isWorking = false
    @State private var error: String?
    @State private var showsKeySafety = false
    @State private var showsSignIn = false
    /// Called once the account is linked and ready, instead of dismissing
    /// (onboarding moves on to its last step).
    var onLinked: (() -> Void)? = nil
    /// Inside onboarding there is no sheet to cancel.
    var embedded = false

    private var session: SessionStore { environment.session }

    var body: some View {
        if embedded { content } else {
            NavigationStack {
                content
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { dismiss() }
                                .foregroundStyle(Brand.ink)
                        }
                    }
            }
        }
    }

    private var content: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.l) {
                    header
                    if environment.auth.state.address == nil {
                        signInFirst
                    } else if let preview {
                        confirmation(preview)
                    } else {
                        steps
                        keyField
                    }
                    if let message = error ?? session.lastError {
                        errorNote(message)
                    }
                }
                .padding(Layout.gutter)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Brand.canvas.ignoresSafeArea())
        // Hidden from the app switcher's snapshot and from screen recording
        // or mirroring, and the field is cleared when the app leaves.
        .overlay {
            if scenePhase != .active || isCaptured { privacyCover }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { key = "" }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
            isCaptured = Self.screenIsCaptured
        }
        .interactiveDismissDisabled(isWorking)
        .onChange(of: session.canTrade) { _, ready in
            guard ready, session.isLinked else { return }
            Haptics.success(enabled: environment.settings.hapticsEnabled)
            if let onLinked { onLinked() } else { dismiss() }
        }
        .sheet(isPresented: $showsSignIn) { SignInView() }
        .onDisappear { key = ""; preview = nil }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            Text("Link your Polymarket account")
                .font(Typography.title)
                .tracking(Typography.displayTracking)
                .foregroundStyle(Brand.ink)
            Text("Already trading on Polymarket? Bring the account: its balance, positions, open orders and history all come with it.")
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            step(1, "On polymarket.com, open Settings and choose Export private key. If you signed up with a wallet app, export the key from that app.")
            step(2, "Copy it, come back and tap Paste. Pulse clears your clipboard.")
            step(3, "Check it's your account, then link it.")
        }
        .padding(.vertical, Layout.Space.s)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Layout.Space.m) {
            Text("\(number)")
                .font(Typography.buttonSmall.monospacedDigit())
                .foregroundStyle(Brand.ink)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Brand.card))
                .accessibilityHidden(true)
            Text(text)
                .font(Typography.body)
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var keyField: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            HStack(spacing: Layout.Space.s) {
                SecureField("Private key", text: $key)
                    .privacySensitive()
                    .font(Typography.bodyMedium)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, Layout.Space.l)
                    .frame(minHeight: 54)
                    .background(
                        RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                            .fill(Brand.card)
                    )

                Button("Paste") { paste() }
                    .buttonStyle(.clearGlass(height: 54, fullWidth: false, font: Typography.buttonSmall))
            }

            Button {
                Task { await findAccount() }
            } label: {
                if isWorking { ProgressView().tint(Brand.onAccent) } else { Text("Find my account") }
            }
            .buttonStyle(.primary)
            .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).count < 64 || isWorking)
            .buttonLoading(isWorking)

            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                Button { showsKeySafety = true } label: {
                    Label("Is this safe? How Pulse protects your key", systemImage: "lock.shield")
                        .font(Typography.captionMedium)
                        .foregroundStyle(Brand.ink)
                        .underline(color: Brand.hairline)
                }
                .sheet(isPresented: $showsKeySafety) { KeySafetyView() }
                Label("Your key never leaves this iPhone. Pulse never asks for your recovery phrase.",
                      systemImage: "lock")
                Label("Pulse will never ask for your key by message, email or support chat.",
                      systemImage: "exclamationmark.shield")
            }
            .font(Typography.caption)
            .foregroundStyle(Brand.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func confirmation(_ preview: SessionStore.LinkPreview) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            HStack(spacing: Layout.Space.m) {
                AsyncImage(url: preview.profile?.imageURL) { phase in
                    if case .success(let image) = phase {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(Brand.inkTertiary)
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 3) {
                    Text(preview.profile?.displayName ?? "Polymarket account")
                        .font(Typography.title3)
                        .foregroundStyle(Brand.ink)
                    Text("\(EthereumAddress.short(EthereumAddress.checksummed(preview.wallet))) · \(preview.usesSessionKey ? "Deposit Wallet" : "Polymarket wallet")")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: Layout.Space.s) {
                fact("lock", "Your key is sealed by this iPhone's Secure Enclave and opens only with Face ID. It never leaves the phone and isn't backed up.")
                if preview.usesSessionKey {
                    fact("bolt", "Orders sign instantly with a trade-only key that can't withdraw and expires in 180 days.")
                    fact("faceid", "Withdrawals ask for Face ID.")
                } else {
                    fact("faceid", "This is an older account type, so each order asks for Face ID. Withdraw from it on polymarket.com.")
                }
                fact("trash", "Signing out or unlinking deletes the key from this iPhone.")
            }

            Button {
                Task { await connect(preview) }
            } label: {
                if isWorking || session.isSettingUp {
                    HStack(spacing: Layout.Space.s) {
                        ProgressView().tint(Brand.onAccent)
                        if case .settingUp(let step) = session.state { Text(step.label) }
                    }
                } else {
                    Text("This is me — link it")
                }
            }
            .buttonStyle(.primary)
            .disabled(isWorking)
            .buttonLoading(isWorking || session.isSettingUp)

            Button("Not my account") {
                self.preview = nil
                key = ""
            }
            .font(Typography.buttonSmall)
            .foregroundStyle(Brand.inkSecondary)
            .frame(maxWidth: .infinity)
        }
        .padding(Layout.Space.l)
        .surfaceCard()
    }

    /// Linking adds an account to a Pulse sign-in, so it comes after one.
    private var signInFirst: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            Text("First, sign in to Pulse with Apple, Google or email. Then link your Polymarket account to it.")
                .font(Typography.body)
                .foregroundStyle(Brand.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Sign in") { showsSignIn = true }
                .buttonStyle(.primary)
        }
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Layout.Space.s) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(Brand.ink)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(text)
                .font(Typography.subheadline)
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func errorNote(_ message: String) -> some View {
        InlineNotice(message: message)
    }

    /// Whether the screen is being recorded, mirrored or captured, read
    /// from the scene (`UIScreen.main` is deprecated in iOS 26).
    private static var screenIsCaptured: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .contains { $0.traitCollection.sceneCaptureState == .active }
    }

    private var privacyCover: some View {
        ZStack {
            Brand.canvas.ignoresSafeArea()
            VStack(spacing: Layout.Space.m) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 34, weight: .regular))
                    .foregroundStyle(Brand.ink)
                Text(isCaptured ? "Hidden while your screen is being recorded" : "Hidden for your security")
                    .font(Typography.headline)
                    .foregroundStyle(Brand.ink)
                    .multilineTextAlignment(.center)
            }
            .padding(Layout.gutter)
        }
    }

    // MARK: Actions

    private func paste() {
        #if canImport(UIKit)
        if let text = UIPasteboard.general.string {
            key = text.trimmingCharacters(in: .whitespacesAndNewlines)
            // Don't leave a private key sitting on the clipboard.
            UIPasteboard.general.string = ""
        }
        #endif
    }

    private func findAccount() async {
        error = nil
        isWorking = true
        defer { isWorking = false }
        do {
            preview = try await session.inspectKey(key)
        } catch let linkError as SessionStore.LinkError {
            error = linkError.message
        } catch is SignerError {
            error = SessionStore.LinkError.invalidKey.message
        } catch {
            self.error = "Couldn't look up the account. Check your connection and try again."
        }
    }

    private func connect(_ preview: SessionStore.LinkPreview) async {
        error = nil
        isWorking = true
        await session.linkAccount(key: key, preview: preview)
        isWorking = false
        key = ""
    }
}
