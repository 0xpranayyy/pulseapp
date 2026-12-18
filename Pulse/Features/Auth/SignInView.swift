import SwiftUI
import AuthenticationServices
import PulseCore
import PrivySDK

/// Sign-in.
///
/// Two steps, never more than one decision on screen: choose how, then prove
/// it. Both sit on the brand stage — ultraviolet light under Liquid Glass —
/// the one moment the app is about Pulse before it gets down to markets.
/// Like a good landing page: one line of promise, one field, one button,
/// and the alternatives quieter beneath.
///
/// There is no password and no seed phrase to write down — Privy holds the
/// wallet — so the screen can be about getting in rather than about warning
/// people what they are about to lose.
struct SignInView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var email = ""
    @State private var showsImport = false
    @State private var showsKeySafety = false
    @State private var code = ""
    /// Where the code was sent. Kept while the code is being checked, so the
    /// screen stays on the code step instead of bouncing back to the email
    /// field and then forward again when a code is wrong.
    @State private var codeDestination: String?
    /// Bumped on a wrong code, to shake the boxes.
    @State private var codeRejections = 0
    @FocusState private var focus: Field?

    private enum Field { case email, code }

    private var auth: PrivyAuth { environment.auth }

    /// White on the stage throughout.
    private let ink: Color = .white

    var body: some View {
        ZStack(alignment: .top) {
            BrandStage().ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: Layout.Space.l) {
                        scene

                        Group {
                            if let destination = visibleCodeDestination {
                                codeStep(destination: destination)
                            } else {
                                entryStep
                            }

                            if let error = auth.lastError {
                                errorNote(error)
                            }
                        }
                        .padding(.horizontal, Layout.gutter)
                    }
                    .padding(.bottom, Layout.Space.xl)
                }
                .scrollDismissesKeyboard(.interactively)
                .ignoresSafeArea(edges: .top)

                footer
            }

            header
        }
        // The stage is dark whatever the system says, so the glass and the
        // keyboard match it.
        .preferredColorScheme(.dark)
        .animation(reduceMotion ? nil : Motion.expressive, value: auth.state)
        .onChange(of: auth.state) { old, new in
            if case .signedIn = new {
                Haptics.success(enabled: environment.settings.hapticsEnabled)
                dismiss()
            }
            if case .awaitingCode(let destination) = new {
                // Back from checking a code to waiting for one: it was wrong.
                if old == .working, codeDestination == destination, code.count == 6 {
                    codeRejections += 1
                    code = ""
                    Haptics.reject(enabled: environment.settings.hapticsEnabled)
                }
                codeDestination = destination
                focus = .code
            }
            switch new {
            case .working, .awaitingCode: break
            default: codeDestination = nil
            }
        }
        // An existing Polymarket account (wallet app or imported key) signs
        // the user in too.
        .onChange(of: environment.session.isExistingAccount) { _, connected in
            if connected { dismiss() }
        }
        .sheet(isPresented: $showsImport) { ImportAccountView() }
    }

    // MARK: Scene

    /// The wordmark, alone in the light. Scrolls away with the content, so
    /// the keyboard never pushes the field off screen.
    private var scene: some View {
        VStack {
            Spacer(minLength: 0)
            PulseWordmark(size: isAwaitingCode ? 44 : 56)
                .animation(Motion.standard, value: isAwaitingCode)
            Spacer(minLength: 0)
        }
        .frame(height: isAwaitingCode ? 170 : 240)
    }

    private var isAwaitingCode: Bool { visibleCodeDestination != nil }

    /// The code step shows while waiting for a code and while checking one.
    private var visibleCodeDestination: String? {
        switch auth.state {
        case .awaitingCode(let destination): destination
        case .working: codeDestination
        default: nil
        }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Button {
                if case .awaitingCode = auth.state {
                    code = ""
                    Task { await auth.restore() }
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: isAwaitingCode ? "chevron.left" : "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: Layout.Size.iconButton, height: Layout.Size.iconButton)
                    .contentTransition(.symbolEffect(.replace))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(isAwaitingCode ? "Use a different email" : "Close")

            Spacer()
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
    }

    // MARK: Step one

    private var entryStep: some View {
        VStack(spacing: Layout.Space.l) {
            heading(
                "Start trading.",
                "A wallet is created for you. No seed phrase to lose, no extension to install."
            )

            VStack(spacing: Layout.Space.m) {
                emailField

                Button {
                    Task { await auth.sendCode(to: email) }
                } label: {
                    if auth.state == .working {
                        ProgressView().tint(Color(hex: "120A2E"))
                    } else {
                        Text("Continue with email")
                    }
                }
                .buttonStyle(.prominent(.white, ink: Color(hex: "120A2E")))
                .disabled(!isEmailPlausible || auth.state == .working)
                .buttonLoading(auth.state == .working)
            }

            separator

            VStack(spacing: Layout.Space.m) {
                AppleSignInButton(cornerRadius: 27) {
                    Task { await auth.signIn(with: .apple) }
                }
                .frame(height: 54)
                .disabled(auth.state == .working || !auth.isConfigured)
                .opacity(auth.state == .working || !auth.isConfigured ? 0.5 : 1)

                oauthButton("Continue with Google", icon: "g.circle.fill", provider: .google)
            }

            existingAccount

            if !auth.isConfigured {
                notConfiguredNote
            }
        }
    }

    private func heading(_ title: String, _ body: String) -> some View {
        VStack(spacing: Layout.Space.s) {
            Text(title)
                .font(Typography.hero)
                .tracking(Typography.heroTracking)
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.75)
                .accessibilityAddTraits(.isHeader)
            Text(body)
                .font(Typography.callout)
                .foregroundStyle(ink.opacity(0.78))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var emailField: some View {
        HStack(spacing: Layout.Space.s) {
            Image(systemName: "envelope.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ink.opacity(0.7))
            TextField("", text: $email, prompt: Text("you@example.com")
                .foregroundColor(ink.opacity(0.55)))
                .font(Typography.bodyMedium)
                .foregroundStyle(ink)
                .tint(.white)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .email)
                .submitLabel(.continue)
                .onSubmit { Task { await auth.sendCode(to: email) } }
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 56)
        // A field is a control, so it is glass too; focus brightens its rim.
        .glassEffect(.regular, in: .capsule)
        .overlay(
            Capsule().strokeBorder(.white.opacity(focus == .email ? 0.7 : 0), lineWidth: 1.5)
        )
        .animation(Motion.quick, value: focus)
        .accessibilityLabel("Email address")
    }

    private var separator: some View {
        HStack(spacing: Layout.Space.m) {
            Rectangle().fill(.white.opacity(0.18)).frame(height: 1)
            Text("or").font(Typography.caption).foregroundStyle(ink.opacity(0.6))
            Rectangle().fill(.white.opacity(0.18)).frame(height: 1)
        }
    }

    private func oauthButton(
        _ title: String, icon: String, provider: OAuthProvider
    ) -> some View {
        Button {
            Task { await auth.signIn(with: provider) }
        } label: {
            HStack(spacing: Layout.Space.s) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .bold))
                Text(title)
            }
        }
        .buttonStyle(.clearGlass(ink: .white, font: Typography.headline))
        .disabled(auth.state == .working || !auth.isConfigured)
    }

    // MARK: Existing Polymarket account

    /// For people who signed up on Polymarket with a wallet app: connect that
    /// wallet and trade the same account, funds and positions included.
    /// Trade an account that already exists on polymarket.com, with its
    /// balance, positions and history.
    private var existingAccount: some View {
        VStack(spacing: Layout.Space.m) {
            separator
            Text("Already on Polymarket?")
                .font(Typography.headline)
                .foregroundStyle(ink)

            Button { showsImport = true } label: {
                HStack(spacing: Layout.Space.s) {
                    Image(systemName: "envelope.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("I signed up with email or Google")
                }
            }
            .buttonStyle(.clearGlass(ink: .white, font: Typography.headline))

            if environment.walletConnection.isAvailable {
                Button {
                    environment.walletConnection.connect()
                } label: {
                    HStack(spacing: Layout.Space.s) {
                        Image(systemName: "link")
                            .font(.system(size: 16, weight: .bold))
                        Text("I signed up with a wallet app")
                    }
                }
                .buttonStyle(.clearGlass(ink: .white, font: Typography.headline))
                .disabled(environment.walletConnection.state == .connecting)
            }

            Text("Trade your existing account here: same balance, same positions.")
                .font(Typography.caption)
                .foregroundStyle(ink.opacity(0.7))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button("Is my key safe?") { showsKeySafety = true }
                .buttonStyle(.text(.white, font: Typography.captionMedium))
                .sheet(isPresented: $showsKeySafety) { KeySafetyView() }
        }
    }

    // MARK: Apple

    /// Apple's own button, not a facsimile.
    ///
    /// Sign in with Apple has to use `ASAuthorizationAppleIDButton`: the HIG
    /// requires that exact mark, App Review rejects look-alikes, and the Privy
    /// SDK drives `ASAuthorizationController` behind it. A styled SF Symbol
    /// passes none of those tests, however well it matches the rest of the
    /// screen. Corner radius is the one thing Apple lets us set, so it meets
    /// the capsule next to it.
    private struct AppleSignInButton: UIViewRepresentable {
        let cornerRadius: CGFloat
        let action: () -> Void

        @Environment(\.colorScheme) private var colorScheme

        func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
            let button = ASAuthorizationAppleIDButton(
                authorizationButtonType: .continue,
                authorizationButtonStyle: colorScheme == .dark ? .white : .black
            )
            button.cornerRadius = cornerRadius
            button.addTarget(
                context.coordinator,
                action: #selector(Coordinator.tapped),
                for: .touchUpInside
            )
            return button
        }

        func updateUIView(_ view: ASAuthorizationAppleIDButton, context: Context) {
            context.coordinator.action = action
        }

        func makeCoordinator() -> Coordinator { Coordinator(action: action) }

        final class Coordinator {
            var action: () -> Void
            init(action: @escaping () -> Void) { self.action = action }
            @objc func tapped() { action() }
        }
    }

    // MARK: Step two

    private func codeStep(destination: String) -> some View {
        VStack(spacing: Layout.Space.l) {
            heading("Enter the code.", "Sent to \(destination).")

            CodeField(code: $code, ink: ink, length: 6)
                .focused($focus, equals: .code)
                .modifier(Shake(trigger: codeRejections))
                .opacity(auth.state == .working ? 0.6 : 1)
                .onChange(of: code) { _, value in
                    // Six digits is the whole input, so submitting on the
                    // last one saves a tap nobody needs to make.
                    if value.count == 6 {
                        Task { await auth.submit(code: value, for: destination) }
                    }
                }

            Button("Send a new code") {
                code = ""
                Task { await auth.sendCode(to: destination) }
            }
            .buttonStyle(.text(.white))
            .disabled(auth.state == .working)
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: Layout.Space.s) {
            // Checking a code has no button to carry a spinner; everything
            // else shows its spinner in the button that started it.
            if auth.state == .working, codeDestination != nil {
                ProgressView().tint(ink)
            }
            Text("Prediction markets carry risk. A position can lose its full value.")
                .font(Typography.caption)
                .foregroundStyle(ink.opacity(0.6))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Layout.gutter)
        .padding(.top, Layout.Space.s)
        .padding(.bottom, Layout.Space.m)
    }

    /// A solid card, so the exchange's message reads clearly over the light.
    private func errorNote(_ message: String) -> some View {
        InlineNotice(message: message)
            .transition(.opacity)
    }

    private var notConfiguredNote: some View {
        Text("Sign-in isn't configured in this build. Set PRIVY_CLIENT_ID in Config.xcconfig.")
            .font(Typography.caption)
            .foregroundStyle(ink.opacity(0.7))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Deliberately loose. Rejecting addresses on a regex annoys people with
    /// valid ones; Privy decides whether it can actually send.
    private var isEmailPlausible: Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let at = trimmed.firstIndex(of: "@") else { return false }
        return at > trimmed.startIndex && trimmed[at...].contains(".")
    }
}

// MARK: - Code field

/// Six boxes backed by one hidden text field.
///
/// Six separate fields fight the keyboard and break paste; one field with a
/// drawn representation keeps autofill from Messages working, which is how
/// most people enter these.
struct CodeField: View {
    @Binding var code: String
    var ink: Color
    var length: Int = 6

    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            TextField("", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($isFocused)
                .opacity(0.01)
                .onChange(of: code) { _, value in
                    let digits = value.filter(\.isNumber)
                    code = String(digits.prefix(length))
                }

            GlassEffectContainer(spacing: Layout.Space.s) {
                HStack(spacing: Layout.Space.s) {
                    ForEach(0..<length, id: \.self) { index in
                        box(at: index)
                    }
                }
            }
            .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
        .onAppear { isFocused = true }
        .accessibilityElement()
        .accessibilityLabel("Verification code")
        .accessibilityValue(code.isEmpty ? "empty" : code.map(String.init).joined(separator: " "))
    }

    private func box(at index: Int) -> some View {
        let characters = Array(code)
        let filled = index < characters.count
        let isNext = index == characters.count

        return Color.clear
            .frame(height: 58)
            .glassEffect(
                filled ? .regular.tint(Brand.accent.opacity(0.35)) : .regular,
                in: .rect(cornerRadius: 16)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(ink.opacity(isNext && isFocused ? 0.8 : 0), lineWidth: 1.5)
            )
            .overlay(
                Text(filled ? String(characters[index]) : "")
                    .font(BrandFont.display(.semibold, size: 26, relativeTo: .title2))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .contentTransition(.numericText())
            )
            .scaleEffect(filled ? 1 : 0.97)
            .animation(Motion.quick, value: filled)
    }
}

/// A short side-to-side shake, for a rejected code. Under Reduce Motion it
/// does nothing; the error message and haptic still say what happened.
private struct Shake: ViewModifier {
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, offset in
            view.offset(x: reduceMotion ? 0 : offset)
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(-10, duration: 0.07)
                CubicKeyframe(9, duration: 0.07)
                CubicKeyframe(-6, duration: 0.07)
                CubicKeyframe(4, duration: 0.06)
                CubicKeyframe(0, duration: 0.06)
            }
        }
    }
}
