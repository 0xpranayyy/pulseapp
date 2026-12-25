import SwiftUI
import AuthenticationServices
import PulseCore
import PrivySDK

/// Sign-in.
///
/// Its own scene, not onboarding's: onboarding sells the idea with live
/// markets; sign-in is about the account. So it opens on the account pass
/// (`AccountPass`), a solid card that draws a heartbeat, beats, and narrates
/// the sign-in on its last line: ready, code sent, signing in, you're in.
/// The ways in sit at the thumb: Apple in ink, Google outlined, email as a
/// link that opens its field in place. The code step stays on the same page
/// and the pass stays with it, smaller, so getting in feels like one place.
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
    @State private var showsKeySafety = false
    @State private var code = ""
    /// Where the code was sent. Kept while the code is being checked, so the
    /// screen stays on the code step instead of bouncing back to the email
    /// field and then forward again when a code is wrong.
    @State private var codeDestination: String?
    /// Bumped on a wrong code, to shake the boxes.
    @State private var codeRejections = 0
    /// The email field shows once asked for: Google and Apple come first.
    @State private var showsEmail = false
    @State private var showsLegal = false
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var focus: Field?

    private enum Field { case email, code }

    private var auth: PrivyAuth { environment.auth }

    private let ink: Color = Brand.ink

    var body: some View {
        ZStack(alignment: .top) {
            Brand.canvas.ignoresSafeArea()

            GeometryReader { proxy in
                // The smallest iPhones: a smaller pass, so the terms at the
                // bottom are on screen without scrolling.
                let isShort = proxy.size.height + proxy.safeAreaInsets.top < 700
                ScrollView {
                    VStack(spacing: isShort ? Layout.Space.s : Layout.Space.l) {
                        scene(isShort: isShort)

                        Spacer(minLength: isShort ? 0 : Layout.Space.l)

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

                        footer
                    }
                    .padding(.bottom, Layout.Space.m)
                    .frame(minHeight: proxy.size.height + proxy.safeAreaInsets.top, alignment: .top)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
                .ignoresSafeArea(edges: .top)
            }

            header
        }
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
        .sheet(isPresented: $showsKeySafety) { KeySafetyView() }
        .sheet(isPresented: $showsLegal) { LegalView() }
    }

    // MARK: Scene

    /// The pass, then the promise. On the code step the pass stays, smaller,
    /// and the headline steps aside. Scrolls with the content, so the
    /// keyboard never pushes a field off screen.
    private func scene(isShort: Bool) -> some View {
        let scale: CGFloat = isAwaitingCode ? 0.78 : isShort ? 0.8 : 1
        return VStack(spacing: isShort ? Layout.Space.l : Layout.Space.xl) {
            AccountPass(status: passStatus, isWorking: auth.state == .working)
                .scaleEffect(scale, anchor: .top)
                .frame(height: AccountPass.height * scale, alignment: .top)
                .padding(.top, isAwaitingCode || isShort ? 72 : 104)

            if !isAwaitingCode {
                VStack(spacing: Layout.Space.s) {
                    Text("Sign in to Pulse")
                        .font(BrandFont.display(.semibold, size: 30, relativeTo: .largeTitle))
                        .tracking(-0.6)
                        .foregroundStyle(ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityAddTraits(.isHeader)
                    Text("No password. No seed phrase.")
                        .font(Typography.callout)
                        .foregroundStyle(Brand.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Layout.gutter)
        .padding(.bottom, Layout.Space.s)
    }

    /// The pass's last line: where sign-in is, in two words or so.
    private var passStatus: String {
        switch auth.state {
        case .signedIn: return "You’re in"
        case .working: return codeDestination == nil ? "Signing in" : "Checking the code"
        case .awaitingCode(let destination): return "Code sent to \(destination)"
        default: return "Ready in under a minute"
        }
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
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(ink)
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
        VStack(spacing: Layout.Space.m) {
            AppleSignInButton(cornerRadius: Self.buttonHeight / 2, dark: colorScheme == .dark) {
                Task { await auth.signIn(with: .apple) }
            }
            .id(colorScheme)
            .frame(height: Self.buttonHeight)
            .disabled(auth.state == .working || !auth.isConfigured)
            .opacity(auth.state == .working || !auth.isConfigured ? 0.5 : 1)

            if showsEmail {
                VStack(spacing: Layout.Space.m) {
                    emailField
                    Button {
                        Task { await auth.sendCode(to: email) }
                    } label: {
                        if auth.state == .working {
                            ProgressView().tint(Brand.onAccent)
                        } else {
                            Text("Send code")
                        }
                    }
                    .buttonStyle(.prominent(Brand.ink, ink: Brand.onAccent, height: 56))
                    .disabled(!isEmailPlausible || auth.state == .working)
                    .buttonLoading(auth.state == .working)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                googleButton

                Button("Continue with email") {
                    withAnimation(Motion.standard) { showsEmail = true }
                    focus = .email
                }
                .buttonStyle(.text(Brand.inkSecondary, font: Typography.bodyMedium))
                .frame(minHeight: 44)
            }

            if !auth.isConfigured {
                notConfiguredNote
            }
        }
    }

    /// Both ways in share one height.
    private static let buttonHeight: CGFloat = 50

    /// Google, outlined under Apple's solid button: the second way in. Set
    /// in the system font at the size Apple's button draws at this height,
    /// so the two read as one pair rather than two different typefaces.
    private var googleButton: some View {
        let disabled = auth.state == .working || !auth.isConfigured
        return Button {
            Task { await auth.signIn(with: .google) }
        } label: {
            HStack(spacing: 6) {
                Text("G").font(.system(size: 19, weight: .semibold, design: .rounded))
                Text("Continue with Google").font(.system(size: 19, weight: .medium))
            }
            .foregroundStyle(Brand.ink)
            .frame(maxWidth: .infinity, minHeight: Self.buttonHeight)
            .overlay(Capsule().strokeBorder(Brand.hairline, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    /// The terms, one tap away, and the protection explainer.
    /// The legal sentence with its two links underlined, so they read as
    /// tappable.
    private static let legalText: AttributedString = {
        var text = (try? AttributedString(markdown: "Trading carries risk. You accept the [terms](pulse-sheet://legal) · [How you’re protected](pulse-sheet://protection)"))
            ?? AttributedString("Prediction markets carry risk. By continuing you accept the risks and terms.")
        for run in text.runs where run.link != nil {
            text[run.range].swiftUI.underlineStyle = Text.LineStyle(pattern: .solid)
        }
        return text
    }()

    /// Two links in one sentence: each opens its own sheet.
    private var legalLine: some View {
        Text(Self.legalText)
            .font(Typography.footnote)
            .foregroundStyle(Brand.inkTertiary)
            .tint(ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                switch url.host() {
                case "legal": showsLegal = true
                case "protection": showsKeySafety = true
                default: return .discarded
                }
                return .handled
            })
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
            Image(systemName: "envelope")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Brand.inkTertiary)
                .accessibilityHidden(true)
            TextField("", text: $email, prompt: Text("you@example.com")
                .foregroundColor(Brand.inkTertiary))
                .font(Typography.bodyMedium)
                .foregroundStyle(ink)
                .tint(Brand.ink)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .email)
                .submitLabel(.continue)
                .onSubmit { Task { await auth.sendCode(to: email) } }
        }
        .padding(.horizontal, Layout.Space.l)
        .frame(minHeight: 56)
        // A soft grey well; focus draws an ink rim.
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                .fill(Brand.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                .strokeBorder(Brand.ink.opacity(focus == .email ? 1 : 0), lineWidth: 1.5)
        )
        .animation(Motion.quick, value: focus)
        .accessibilityLabel("Email address")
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
        /// Black on the light page, white on the dark one, as Apple asks.
        let dark: Bool
        let action: () -> Void

        func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
            let button = ASAuthorizationAppleIDButton(
                authorizationButtonType: .continue,
                authorizationButtonStyle: dark ? .white : .black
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
            .buttonStyle(.text(ink))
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
                    .padding(.vertical, Layout.Space.s)
            }
            if !isAwaitingCode {
                Text("Already on Polymarket? Link it after you sign in.")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                legalLine
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Layout.gutter)
    }

    /// A solid card, so the exchange's message reads clearly over the light.
    private func errorNote(_ message: String) -> some View {
        InlineNotice(message: message)
            .transition(.opacity)
    }

    private var notConfiguredNote: some View {
        Text("Sign-in isn’t configured in this build. Set PRIVY_CLIENT_ID in Config.xcconfig.")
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
    var fill: Color = Brand.card
    var rim: Color = Brand.ink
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

            HStack(spacing: Layout.Space.s) {
                ForEach(0..<length, id: \.self) { index in
                    box(at: index)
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
        let isNext = index == characters.count && isFocused
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return shape
            .fill(fill)
            .frame(height: 60)
            .overlay(shape.strokeBorder(rim.opacity(isNext ? 1 : 0), lineWidth: 1.5))
            .overlay {
                if filled {
                    Text(String(characters[index]))
                        .font(Typography.title2)
                        .monospacedDigit()
                        .foregroundStyle(ink)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else if isNext {
                    Caret(ink: rim)
                }
            }
            .animation(Motion.press, value: filled)
            .animation(Motion.quick, value: isNext)
    }
}

/// The text cursor, drawn: a thin ink bar that blinks at the system's rate.
/// Under Reduce Motion it holds still.
private struct Caret: View {
    var ink: Color = Brand.ink
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = true

    var body: some View {
        Capsule()
            .fill(ink)
            .frame(width: 2, height: 26)
            .opacity(visible ? 1 : 0)
            .task {
                guard !reduceMotion else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(530))
                    withAnimation(.easeInOut(duration: 0.12)) { visible.toggle() }
                }
            }
    }
}

/// A short side-to-side shake, for a rejected code. Under Reduce Motion it
/// does nothing; the error message and haptic still say what happened.
private struct Shake: ViewModifier {
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let still = reduceMotion
        return content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, offset in
            view.offset(x: still ? 0 : offset)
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



// MARK: - Account pass

/// The card sign-in opens on: your Pulse trading account, before it exists.
///
/// Solid ink with canvas type, so it inverts with the theme and reads as an
/// object, not a screen. It rises in with a slight tilt, draws a heartbeat
/// across itself once, then the mark beats every few seconds and a sheen
/// passes now and then. While signing in the line runs continuously. Its
/// last line is the status (`status`), changed with a numeric-style roll.
/// Under Reduce Motion it appears in place and holds still.
struct AccountPass: View {
    static let width: CGFloat = 320
    static let height: CGFloat = 200

    var status: String
    var isWorking: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var drawn: CGFloat = 0
    @State private var beat = 0
    @State private var sheen: CGFloat = -1
    @State private var run: CGFloat = 0

    private let face = Brand.ink
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 28, style: .continuous) }

    var body: some View {
        ZStack {
            shape.fill(Brand.card)
            shape.strokeBorder(Brand.hairline, lineWidth: 1)

            HeartbeatLine()
                .trim(from: 0, to: drawn)
                .stroke(Brand.markLilac.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .padding(.horizontal, 24)
                .frame(height: 56)

            // A short bright segment running along the line while signing in.
            if isWorking && !reduceMotion {
                HeartbeatLine()
                    .trim(from: max(0, run - 0.18), to: run)
                    .stroke(face, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .padding(.horizontal, 24)
                    .frame(height: 56)
                    .transition(.opacity)
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Layout.Space.s) {
                    PulseMark(size: 26, ink: face, accent: Brand.markLilac, beat: beat)
                    Text("Pulse")
                        .font(BrandFont.display(.semibold, size: 20, relativeTo: .title3))
                        .tracking(-0.4)
                        .foregroundStyle(face)
                    Spacer()
                    Image(systemName: "faceid")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(face.opacity(0.55))
                }
                Spacer()
                Text("Your trading account")
                    .font(Typography.caption)
                    .foregroundStyle(face.opacity(0.55))
                Text(status)
                    .font(Typography.headline)
                    .foregroundStyle(face)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .contentTransition(.interpolate)
                    .animation(Motion.standard, value: status)
            }
            .padding(Layout.Space.l)
        }
        .overlay {
            // The sheen: a soft diagonal band crossing the card.
            GeometryReader { proxy in
                LinearGradient(
                    colors: [.clear, face.opacity(0.06), .clear],
                    startPoint: .leading, endPoint: .trailing
                )
                .frame(width: proxy.size.width * 0.45)
                .rotationEffect(.degrees(18))
                .offset(x: sheen * proxy.size.width * 1.2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .clipShape(shape)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: Self.width)
        .frame(height: Self.height)
        .compositingGroup()
        // A soft lilac light under the card, the brand's one colour.
        .shadow(color: Brand.markLilac.opacity(0.18), radius: 40, y: 18)
        .rotation3DEffect(.degrees(appeared ? 0 : 16), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
        .offset(y: appeared ? 0 : 28)
        .opacity(appeared ? 1 : 0)
        .task { await enter() }
        .task(id: isWorking) { await runLine() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your Pulse trading account. \(status)")
    }

    private func enter() async {
        guard !appeared else { return }
        if reduceMotion {
            appeared = true
            drawn = 1
            return
        }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.78)) { appeared = true }
        try? await Task.sleep(for: .milliseconds(320))
        withAnimation(.easeInOut(duration: 0.9)) { drawn = 1 }
        try? await Task.sleep(for: .milliseconds(900))
        beat += 1
        // Alive, not busy: a beat every few seconds, a sheen every other.
        var n = 0
        while !Task.isCancelled {
            if n % 2 == 0 {
                sheen = -1
                withAnimation(.easeInOut(duration: 1.3)) { sheen = 1 }
            }
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled else { return }
            beat += 1
            n += 1
        }
    }

    private func runLine() async {
        guard isWorking, !reduceMotion else { run = 0; return }
        while !Task.isCancelled {
            run = 0
            withAnimation(.linear(duration: 1.1)) { run = 1.18 }
            try? await Task.sleep(for: .seconds(1.25))
        }
    }
}

/// Flat, a small rise, the spike, the dip, flat: one heartbeat, edge to edge.
private struct HeartbeatLine: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, mid = rect.midY
        let points: [CGPoint] = [
            .init(x: 0, y: mid),
            .init(x: w * 0.38, y: mid),
            .init(x: w * 0.43, y: mid - h * 0.14),
            .init(x: w * 0.47, y: mid),
            .init(x: w * 0.51, y: mid),
            .init(x: w * 0.55, y: rect.minY),
            .init(x: w * 0.60, y: rect.maxY),
            .init(x: w * 0.64, y: mid),
            .init(x: w, y: mid),
        ]
        var path = Path()
        path.addLines(points)
        return path
    }
}
