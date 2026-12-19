import SwiftUI
import AuthenticationServices
import PulseCore
import PrivySDK

/// Sign-in.
///
/// The one screen that is about Pulse rather than a market, so it is loud:
/// a solid violet field, one line of promise in big type, a real market
/// cycling under it, and the ways in as big buttons at the thumb. Email is
/// a quieter link that opens its field in place. The code step stays on
/// the same field, so getting in feels like one place, not a form.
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
    /// Real markets for the card under the headline.
    @State private var showcase: [Event] = []
    @State private var showcaseIndex: Int?
    @FocusState private var focus: Field?

    private enum Field { case email, code }

    private var auth: PrivyAuth { environment.auth }

    /// White on the violet field throughout.
    private let ink: Color = .white
    /// The field: one solid violet, the brand's loudest colour, the same in
    /// light and dark.
    static let stage = Color.adaptive(light: "5B3DF0", dark: "4B30D9")

    var body: some View {
        ZStack(alignment: .top) {
            Self.stage.ignoresSafeArea()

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
        .task { await loadShowcase() }
    }

    /// A few of today's busiest markets, priced from the book, for the card.
    private func loadShowcase() async {
        guard showcase.isEmpty else { return }
        let featured = (try? await environment.gamma.events(limit: 12, sort: .volume24hr, featured: true)) ?? []
        let picks = featured
            .filter { !$0.isSideListing && !$0.isSettled() && !$0.openMarkets.isEmpty }
            .prefix(5)
        let prices = await environment.clob.quotes(tokenIds: picks.flatMap(\.displayedTokenIds))
        withAnimation(Motion.standard) { showcase = picks.map { $0.withLivePrices(prices) } }
        // Turn the card every few seconds, as a shop window does.
        while !Task.isCancelled, showcase.count > 1 {
            try? await Task.sleep(for: .seconds(3.6))
            guard !Task.isCancelled, !reduceMotion else { continue }
            withAnimation(.smooth(duration: 0.6)) {
                showcaseIndex = ((showcaseIndex ?? 0) + 1) % showcase.count
            }
        }
    }

    // MARK: Scene

    /// The mark and the promise, then a live market. Scrolls away with
    /// the content, so the keyboard never pushes a field off screen.
    @ViewBuilder
    private var scene: some View {
        if isAwaitingCode {
            PulseMark(size: 52, ink: .white)
                .padding(.top, 96)
                .padding(.bottom, Layout.Space.l)
        } else {
            VStack(spacing: Layout.Space.xl) {
                PulseMark(size: 52, ink: .white)
                    .padding(.top, 84)
                Text("EVERY QUESTION\nHAS A PRICE")
                    .font(BrandFont.display(.semibold, size: 46, relativeTo: .largeTitle))
                    .tracking(-1.2)
                    .lineSpacing(-6)
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, Layout.gutter)
                showcaseCards
                    .padding(.top, Layout.Space.s)
            }
            .padding(.bottom, Layout.Space.xl)
        }
    }

    /// Real markets, one at a time, the next peeking in at each edge.
    @ViewBuilder
    private var showcaseCards: some View {
        if showcase.isEmpty {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.white.opacity(0.12))
                .frame(height: 196)
                .padding(.horizontal, Layout.gutter + 12)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Layout.Space.m) {
                    ForEach(Array(showcase.enumerated()), id: \.element.id) { index, event in
                        ShowcaseCard(event: event)
                            .containerRelativeFrame(.horizontal) { width, _ in width - (Layout.gutter + 12) * 2 }
                            .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, Layout.gutter + 12, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $showcaseIndex)
            .scrollClipDisabled()
            .frame(height: 196)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Markets on Pulse now")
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
            googleButton

            AppleSignInButton(cornerRadius: 28) {
                Task { await auth.signIn(with: .apple) }
            }
            .frame(height: 56)
            .disabled(auth.state == .working || !auth.isConfigured)
            .opacity(auth.state == .working || !auth.isConfigured ? 0.5 : 1)

            if showsEmail {
                VStack(spacing: Layout.Space.m) {
                    emailField
                    Button {
                        Task { await auth.sendCode(to: email) }
                    } label: {
                        if auth.state == .working {
                            ProgressView().tint(Self.stage)
                        } else {
                            Text("Send code")
                        }
                    }
                    .buttonStyle(.prominent(.white, ink: Self.stage, height: 56))
                    .disabled(!isEmailPlausible || auth.state == .working)
                    .buttonLoading(auth.state == .working)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Button("Continue with email") {
                    withAnimation(Motion.standard) { showsEmail = true }
                    focus = .email
                }
                .buttonStyle(.text(ink.opacity(0.9), font: Typography.headline))
                .frame(minHeight: 44)
            }

            legalLine
                .padding(.top, Layout.Space.xs)

            if !auth.isConfigured {
                notConfiguredNote
            }
        }
    }

    /// Google, in white: the brightest thing on the field, the first way in.
    private var googleButton: some View {
        Button {
            Task { await auth.signIn(with: .google) }
        } label: {
            HStack(spacing: Layout.Space.s) {
                Text("G")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(Self.stage)
                Text("Continue with Google")
            }
        }
        // Fixed ink: the field is violet whatever the phone's appearance.
        .buttonStyle(.prominent(.white, ink: Color(white: 0.07), height: 56, font: Typography.headline))
        .disabled(auth.state == .working || !auth.isConfigured)
    }

    /// The terms, one tap away, and the protection explainer.
    private var legalLine: some View {
        VStack(spacing: Layout.Space.s) {
            Button { showsLegal = true } label: {
                Text("Prediction markets carry risk. By continuing you accept the risks and terms. \(Text("Review").foregroundStyle(ink).underline())")
                    .foregroundStyle(ink.opacity(0.7))
                    .font(Typography.footnote)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens legal and risks")
            Button("How is my account protected?") { showsKeySafety = true }
                .buttonStyle(.text(ink.opacity(0.85), font: Typography.captionMedium))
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
            Image(systemName: "envelope")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ink.opacity(0.7))
                .accessibilityHidden(true)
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
        .padding(.horizontal, Layout.Space.l)
        .frame(minHeight: 56)
        // A translucent white well on the violet; focus draws a white rim.
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                .fill(.white.opacity(0.14))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                .strokeBorder(.white.opacity(focus == .email ? 0.9 : 0.18), lineWidth: focus == .email ? 1.5 : 1)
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
        let action: () -> Void

        func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
            let button = ASAuthorizationAppleIDButton(
                authorizationButtonType: .continue,
                // White on the violet field, as Apple's guidelines ask for
                // on a dark or coloured background.
                authorizationButtonStyle: .white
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

            CodeField(code: $code, ink: ink, fill: .white.opacity(0.14), rim: .white, length: 6)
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

// MARK: - Showcase card

/// A real market on the sign-in field: its question, when or what it is,
/// and its two or three answers with what a dollar pays and the chance.
private struct ShowcaseCard: View {
    let event: Event

    private struct Line: Hashable {
        let label: String
        let probability: Double
        let logo: URL?
    }

    private var lines: [Line] {
        let sides = event.gameSides
        if !sides.isEmpty {
            return sides.prefix(3).map { Line(label: $0.label, probability: $0.probability, logo: $0.team?.logoURL) }
        }
        let top = event.topOutcomes(2)
        if top.count == 1, let only = top.first, only.label == "Yes" {
            return [Line(label: "Yes", probability: only.probability, logo: nil),
                    Line(label: "No", probability: 1 - only.probability, logo: nil)]
        }
        return top.map { Line(label: $0.label, probability: $0.probability, logo: nil) }
    }

    private var meta: String {
        var parts: [String] = []
        if event.isGame, let start = PolyDate.parse(event.startTime) ?? PolyDate.parse(event.startDate) {
            parts.append(start.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
        } else {
            parts.append(event.category.title)
        }
        if let volume = event.volume24h ?? event.volumeTotal {
            parts.append("\(Format.compactCurrency(volume)) today")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text(event.displayTitle)
                    .font(Typography.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(meta)
                    .font(Typography.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            VStack(spacing: Layout.Space.s) {
                ForEach(lines, id: \.self) { line in
                    HStack(spacing: Layout.Space.m) {
                        if let logo = line.logo {
                            RemoteImage(url: logo, size: CGSize(width: 28, height: 28), contentMode: .fit) {
                                Circle().fill(.white.opacity(0.15))
                            }
                            .frame(width: 28, height: 28)
                        }
                        VStack(alignment: .leading, spacing: Layout.Space.xs) {
                            Text(line.label)
                                .font(Typography.bodyMedium)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            HStack(spacing: Layout.Space.s) {
                                ChanceBar(probability: line.probability, tint: .white.opacity(0.75))
                                    .frame(width: 72)
                                Text(Format.payout(line.probability))
                                    .font(Typography.caption.monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Format.probability(line.probability))
                            .font(Typography.headline.monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 64, height: 38)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(.white.opacity(0.16))
                            )
                    }
                }
            }
        }
        .padding(Layout.Space.l + 2)
        .frame(maxWidth: .infinity, minHeight: 196, maxHeight: 196, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.white.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(.white.opacity(0.22), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }
}
