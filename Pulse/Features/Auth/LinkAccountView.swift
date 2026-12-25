import SwiftUI
import PulseCore
#if canImport(UIKit)
import UIKit
#endif

/// Link an existing Polymarket account to your Pulse sign-in, so its
/// balance, positions, orders and history are what Pulse shows and trades.
///
/// Two ways in, one switch at the top:
///
/// * **Private key**, for polymarket.com accounts (Settings → Export private
///   key) or any single account exported from a wallet app.
/// * **Recovery phrase**, for wallet-app accounts (MetaMask, Rainbow…): a
///   numbered word grid that stays masked, completes words from the official
///   list (never the keyboard's, which learns what you type), checks each
///   word and the phrase's checksum as you go, and finds which of the
///   phrase's accounts trade on Polymarket.
///
/// Either way the screen shows whose account it found before anything is
/// linked, keeps only that one account's key (sealed by the Secure Enclave,
/// behind Face ID), and never stores the phrase. It clears the clipboard
/// after a paste, hides itself from screen recording, mirroring and the app
/// switcher, wipes what was typed when the app leaves, and forgets
/// everything when it closes.
struct LinkAccountView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isCaptured = Self.screenIsCaptured

    enum Method: String, CaseIterable, Identifiable {
        case key, phrase
        var id: String { rawValue }
        var title: String { self == .key ? "Private key" : "Recovery phrase" }
        var symbol: String { self == .key ? "key.horizontal" : "list.number" }
    }

    @State private var method: Method = .key
    @Namespace private var methodPill

    // Private key
    @State private var key = ""

    // Recovery phrase
    @State private var length = 12
    @State private var words: [String] = Array(repeating: "", count: 12)
    @State private var passphrase = ""
    @State private var showsAdvanced = false
    @State private var reveals = false
    @FocusState private var focusedWord: Int?
    @FocusState private var focusesKey: Bool

    // Results
    @State private var candidates: [SessionStore.LinkPreview] = []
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
    private var haptics: Bool { environment.settings.hapticsEnabled }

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
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.l) {
                header
                if environment.auth.state.address == nil && !Self.screenshotEntry {
                    signInFirst
                } else if let preview {
                    confirmation(preview)
                        .transition(.opacity.combined(with: .offset(y: 12)))
                } else if !candidates.isEmpty {
                    chooser
                        .transition(.opacity.combined(with: .offset(y: 12)))
                } else {
                    methodPicker
                    Group {
                        switch method {
                        case .key: keyEntry
                        case .phrase: phraseEntry
                        }
                    }
                    // The old form goes at once: fading, it was squeezed to a
                    // sliver behind the new one.
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
                    promises
                }
                if let message = error ?? session.lastError {
                    InlineNotice(message: message)
                        .transition(.opacity)
                }
            }
            .padding(Layout.gutter)
            .animation(reduceMotion ? nil : Motion.standard, value: method)
            .animation(reduceMotion ? nil : Motion.standard, value: preview)
            .animation(reduceMotion ? nil : Motion.standard, value: candidates)
            .animation(reduceMotion ? nil : Motion.quick, value: error)
        }
        .scrollDismissesKeyboard(.interactively)
        // Solid under Cancel, so the words don't slide past behind it.
        .scrollEdgeEffectStyle(.hard, for: .top)
        // The word being typed stays in view above the completions.
        .onChange(of: focusedWord) { _, i in
            guard let i else { return }
            withAnimation(Motion.standard) { proxy.scrollTo("word-\(i)", anchor: .center) }
        }
        // The completions ride just above the keyboard (the safe area
        // includes it), inside onboarding as well as the sheet.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if method == .phrase, focusedWord != nil {
                suggestionStrip
                    .padding(.horizontal, Layout.gutter)
                    .padding(.vertical, Layout.Space.s)
                    .background(Brand.canvas)
                    .overlay(alignment: .top) { Rectangle().fill(Brand.hairline).frame(height: 0.5) }
                    .transition(.opacity)
            }
        }
        .background(Brand.canvas.ignoresSafeArea())
        }
        // Hidden from the app switcher's snapshot and from screen recording
        // or mirroring; what was typed is wiped when the app leaves.
        .overlay {
            if scenePhase != .active || isCaptured { privacyCover }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { wipeEntry() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
            isCaptured = Self.screenIsCaptured
        }
        .interactiveDismissDisabled(isWorking)
        .onChange(of: session.canTrade) { _, ready in
            guard ready, session.isLinked else { return }
            Haptics.success(enabled: haptics)
            if let onLinked { onLinked() } else { dismiss() }
        }
        .sheet(isPresented: $showsSignIn) { SignInView() }
        .sheet(isPresented: $showsKeySafety) { KeySafetyView() }
        .task { await stageScreenshot() }
        .onDisappear {
            wipeEntry()
            preview = nil
            candidates = []
            session.forgetPhraseKeys()
        }
    }

    // MARK: Header and switch

    private var header: some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            Text("Link your Polymarket account")
                .font(Typography.title)
                .tracking(Typography.displayTracking)
                .foregroundStyle(Brand.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Bring the account you already trade with: its balance, positions, open orders and history come with it.")
                .font(Typography.callout)
                .foregroundStyle(Brand.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var methodPicker: some View {
        HStack(spacing: 4) {
            ForEach(Method.allCases) { option in
                let selected = option == method
                Button {
                    guard !selected else { return }
                    Haptics.selection(enabled: haptics)
                    error = nil
                    method = option
                } label: {
                    Label(option.title, systemImage: option.symbol)
                        .font(Typography.buttonSmall)
                        .foregroundStyle(selected ? Brand.onAccent : Brand.inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if selected {
                                Capsule().fill(Brand.ink)
                                    .matchedGeometryEffect(id: "pill", in: methodPill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(Brand.card))
    }

    // MARK: Private key

    private var keyEntry: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            VStack(alignment: .leading, spacing: Layout.Space.m) {
                step(1, "On polymarket.com open Settings, then Export private key. From a wallet app, export the account’s key.")
                step(2, "Copy it and tap Paste. Pulse clears your clipboard.")
            }

            VStack(alignment: .leading, spacing: Layout.Space.s) {
                HStack(spacing: Layout.Space.s) {
                    Image(systemName: "key.horizontal")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Brand.inkTertiary)
                        .accessibilityHidden(true)
                    SecureField("", text: $key, prompt: Text("Private key").foregroundColor(Brand.inkTertiary))
                        .privacySensitive()
                        .font(Typography.bodyMedium.monospaced())
                        .foregroundStyle(Brand.ink)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .focused($focusesKey)
                        .onChange(of: key) { _, value in redirectPhrase(value) }
                    if key.isEmpty {
                        Button("Paste") { pasteKey() }
                            .font(Typography.buttonSmall)
                            .foregroundStyle(Brand.ink)
                            .padding(.horizontal, Layout.Space.m)
                            .frame(height: 34)
                            .background(Capsule().fill(Brand.canvas))
                    } else {
                        Button {
                            key = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(Brand.inkTertiary)
                        }
                        .accessibilityLabel("Clear")
                    }
                }
                .padding(.leading, Layout.Space.l)
                .padding(.trailing, Layout.Space.s)
                .frame(minHeight: 56)
                .background(
                    RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                        .fill(Brand.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                        .strokeBorder(focusesKey ? Brand.ink : .clear, lineWidth: 1.5)
                )
                .animation(Motion.quick, value: focusesKey)

                keyStatus
            }

            Button {
                Task { await findKeyAccount() }
            } label: {
                if isWorking { ProgressView().tint(Brand.onAccent) } else { Text("Find my account") }
            }
            .buttonStyle(.primary)
            .disabled(!keyIsComplete || isWorking)
            .buttonLoading(isWorking)
        }
    }

    private var keyHex: String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.lowercased().hasPrefix("0x") ? String(trimmed.dropFirst(2)) : trimmed
    }

    private var keyIsComplete: Bool {
        keyHex.count == 64 && keyHex.allSatisfy(\.isHexDigit)
    }

    /// Never shows the key: only how much of one there is, and whether it's
    /// the right shape.
    private var keyStatus: some View {
        let count = keyHex.count
        let hex = keyHex.allSatisfy(\.isHexDigit)
        let text: String
        let symbol: String
        if count == 0 {
            text = "64 characters, letters a–f and numbers. It may start with 0x."
            symbol = "info.circle"
        } else if !hex {
            text = "A private key only has the letters a–f and numbers."
            symbol = "exclamationmark.circle"
        } else if count < 64 {
            text = "\(count) of 64 characters"
            symbol = "circle.dotted"
        } else if count == 64 {
            text = "Complete key"
            symbol = "checkmark.circle"
        } else {
            text = "Too long: a private key is 64 characters."
            symbol = "exclamationmark.circle"
        }
        return Label(text, systemImage: symbol)
            .font(Typography.caption)
            .foregroundStyle(count == 64 && hex ? Brand.ink : Brand.inkSecondary)
            .contentTransition(.interpolate)
            .animation(Motion.quick, value: text)
    }

    // MARK: Recovery phrase

    private var phraseEntry: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            HStack {
                Text("Enter your wallet app’s recovery phrase, in order.")
                    .font(Typography.callout)
                    .foregroundStyle(Brand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Layout.Space.s)
                lengthPicker
            }

            wordGrid

            HStack(spacing: Layout.Space.s) {
                Button { pastePhrase() } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.clearGlass(height: 40, fullWidth: false, font: Typography.buttonSmall))

                // Hold to look, release to hide: a glance, never left showing.
                Label(reveals ? "Showing" : "Hold to show", systemImage: reveals ? "eye" : "eye.slash")
                    .font(Typography.buttonSmall)
                    .foregroundStyle(Brand.ink)
                    .padding(.horizontal, Layout.Space.m)
                    .frame(height: 40)
                    .background(Capsule().fill(reveals ? Brand.card : .clear))
                    .overlay(Capsule().strokeBorder(Brand.hairline, lineWidth: 1))
                    .contentShape(Capsule())
                    .onLongPressGesture(minimumDuration: 0.12, maximumDistance: 40) {
                    } onPressingChanged: { pressing in
                        reveals = pressing
                        if pressing { Haptics.selection(enabled: haptics) }
                    }
                    .accessibilityLabel("Show words while held")
                    .accessibilityAddTraits(.isButton)

                Spacer()

                if words.contains(where: { !$0.isEmpty }) {
                    Button("Clear") {
                        wipeEntry()
                        focusedWord = 0
                    }
                    .font(Typography.buttonSmall)
                    .foregroundStyle(Brand.inkSecondary)
                }
            }

            phraseStatus

            advanced

            Button {
                Task { await findPhraseAccounts() }
            } label: {
                if isWorking {
                    HStack(spacing: Layout.Space.s) {
                        ProgressView().tint(Brand.onAccent)
                        Text("Searching your accounts")
                    }
                } else {
                    Text("Find my account")
                }
            }
            .buttonStyle(.primary)
            .disabled(phraseProblem != nil || isWorking)
            .buttonLoading(isWorking)
        }
    }

    private var lengthPicker: some View {
        Menu {
            ForEach([12, 15, 18, 21, 24], id: \.self) { count in
                Button("\(count) words") { setLength(count) }
            }
        } label: {
            HStack(spacing: 4) {
                Text("\(length) words")
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .font(Typography.buttonSmall)
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, Layout.Space.m)
            .frame(height: 32)
            .background(Capsule().fill(Brand.card))
        }
        .accessibilityLabel("Phrase length, \(length) words")
    }

    private var wordGrid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: Layout.Space.s), count: 3),
            spacing: Layout.Space.s
        ) {
            ForEach(0..<length, id: \.self) { i in
                WordCell(
                    index: i,
                    word: binding(for: i),
                    focus: $focusedWord,
                    reveals: reveals,
                    state: cellState(i),
                    onSubmit: { advance(from: i) }
                )
                .id("word-\(i)")
            }
        }
    }

    private func binding(for i: Int) -> Binding<String> {
        Binding(
            get: { i < words.count ? words[i] : "" },
            set: { typed in enter(typed, at: i) }
        )
    }

    private func cellState(_ i: Int) -> WordCell.State {
        let word = i < words.count ? words[i] : ""
        if word.isEmpty { return .empty }
        if Mnemonic.isWord(word) { return .valid }
        // Still being typed and could become a word: not wrong yet.
        if focusedWord == i, !Mnemonic.suggestions(for: word, limit: 1).isEmpty { return .typing }
        return .unknown
    }

    private var trimmedWords: [String] { Array(words.prefix(length)) }

    private var phraseProblem: Mnemonic.Problem? {
        let w = trimmedWords
        guard w.allSatisfy({ !$0.isEmpty }) else { return .wordCount(w.filter { !$0.isEmpty }.count) }
        return Mnemonic.problem(with: w)
    }

    private var phraseStatus: some View {
        let filled = trimmedWords.filter { !$0.isEmpty }.count
        let unknown = trimmedWords.indices.filter { !trimmedWords[$0].isEmpty && !Mnemonic.isWord(trimmedWords[$0]) && focusedWord != $0 }
        let text: String
        let symbol: String
        var strong = false
        if !unknown.isEmpty {
            text = unknown.count == 1
                ? "Word \(unknown[0] + 1) isn’t on the recovery phrase list."
                : "Words \(unknown.map { String($0 + 1) }.joined(separator: ", ")) aren’t on the list."
            symbol = "exclamationmark.circle"
        } else if filled < length {
            text = "\(filled) of \(length) words"
            symbol = "circle.dotted"
        } else if phraseProblem == .checksum {
            text = "These words don’t form a phrase. One may be wrong or out of order."
            symbol = "exclamationmark.circle"
        } else if phraseProblem != nil {
            // Every box has letters, but the last word isn't finished.
            text = "Finish the word you’re typing"
            symbol = "circle.dotted"
        } else {
            text = "Valid recovery phrase"
            symbol = "checkmark.seal"
            strong = true
        }
        return Label(text, systemImage: symbol)
            .font(Typography.caption)
            .foregroundStyle(strong ? Brand.ink : Brand.inkSecondary)
            .contentTransition(.interpolate)
            .animation(Motion.quick, value: text)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var advanced: some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            Button {
                withAnimation(Motion.standard) { showsAdvanced.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text("Advanced")
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(showsAdvanced ? 180 : 0))
                }
                .font(Typography.buttonSmall)
                .foregroundStyle(Brand.inkSecondary)
            }
            .buttonStyle(.plain)

            if showsAdvanced {
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    SecureField("", text: $passphrase, prompt: Text("Passphrase (optional)").foregroundColor(Brand.inkTertiary))
                        .privacySensitive()
                        .font(Typography.bodyMedium)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, Layout.Space.l)
                        .frame(minHeight: 50)
                        .background(
                            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                                .fill(Brand.card)
                        )
                    Text("Only if you set an extra passphrase (a \"25th word\") in your wallet app. Most people didn’t.")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
    }

    /// Completions from the official list, under the grid while a word is
    /// being typed. The keyboard's own suggestions are off, so it never
    /// learns the phrase.
    @ViewBuilder
    private var suggestionStrip: some View {
        if let i = focusedWord, i < words.count {
            let typed = words[i]
            let options = Mnemonic.isWord(typed) ? [] : Mnemonic.suggestions(for: typed, limit: 4)
            HStack(spacing: Layout.Space.s) {
                ForEach(options, id: \.self) { option in
                    Button(option) {
                        Haptics.selection(enabled: haptics)
                        words[i] = option
                        advance(from: i)
                    }
                    .font(Typography.buttonSmall)
                    .foregroundStyle(Brand.ink)
                    .padding(.horizontal, Layout.Space.m)
                    .frame(height: 32)
                    .background(Capsule().fill(Brand.card))
                }
                if options.isEmpty {
                    Text(typed.isEmpty ? "Word \(i + 1)" : (Mnemonic.isWord(typed) ? "\u{201C}\(typed)\u{201D} is on the list" : "No list word starts with \u{201C}\(typed)\u{201D}"))
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                }
                Spacer()
                Button(i + 1 < length ? "Next" : "Done") { advance(from: i) }
                    .font(Typography.buttonSmall)
                    .foregroundStyle(Brand.ink)
            }
            .frame(minHeight: 32)
            .transition(.opacity)
        }
    }

    // MARK: Promises

    private var promises: some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            if method == .phrase {
                fact("iphone", "Your phrase is used once, on this iPhone, to find your account. It’s never saved, sent or backed up.")
                fact("lock", "Pulse keeps only that one account’s key, sealed by the Secure Enclave and opened with Face ID.")
            } else {
                fact("lock", "Your key stays on this iPhone, sealed by the Secure Enclave and opened with Face ID.")
            }
            fact("exclamationmark.shield", "Pulse will never ask for your key or phrase by message, email or support chat.")
            Button { showsKeySafety = true } label: {
                Text("How Pulse protects your account")
                    .font(Typography.captionMedium)
                    .foregroundStyle(Brand.ink)
                    .underline(color: Brand.hairline)
            }
            .buttonStyle(.plain)
            .padding(.leading, 28)
        }
        .padding(.top, Layout.Space.xs)
    }

    // MARK: Choosing and confirming

    /// A phrase can hold more than one Polymarket account.
    private var chooser: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            Text("This phrase has \(candidates.count) Polymarket accounts. Which one?")
                .font(Typography.headline)
                .foregroundStyle(Brand.ink)
            VStack(spacing: 0) {
                ForEach(candidates, id: \.owner) { candidate in
                    if candidate.owner != candidates.first?.owner { DottedRule() }
                    Button {
                        Haptics.selection(enabled: haptics)
                        preview = candidate
                    } label: {
                        HStack(spacing: Layout.Space.m) {
                            avatar(candidate, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.profile?.displayName ?? "Polymarket account")
                                    .font(Typography.headline)
                                    .foregroundStyle(Brand.ink)
                                Text(EthereumAddress.short(EthereumAddress.checksummed(candidate.wallet)))
                                    .font(Typography.caption.monospaced())
                                    .foregroundStyle(Brand.inkSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Brand.inkTertiary)
                        }
                        .padding(.vertical, Layout.Space.m)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Button("Start over") { startOver() }
                .font(Typography.buttonSmall)
                .foregroundStyle(Brand.inkSecondary)
                .frame(maxWidth: .infinity)
        }
    }

    private func confirmation(_ preview: SessionStore.LinkPreview) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            HStack(spacing: Layout.Space.m) {
                avatar(preview, size: 56)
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
                fact("lock", "Pulse keeps this account’s key only, sealed by this iPhone’s Secure Enclave and opened with Face ID. It never leaves the phone and isn’t backed up.")
                if method == .phrase {
                    fact("text.badge.xmark", "Your recovery phrase is already forgotten.")
                }
                if preview.usesSessionKey {
                    fact("bolt", "Orders sign instantly with a trade-only key that can’t withdraw and expires in 180 days.")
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
                    Text("This is me, link it")
                }
            }
            .buttonStyle(.primary)
            .disabled(isWorking)
            .buttonLoading(isWorking || session.isSettingUp)

            Button("Not my account") { startOver() }
                .font(Typography.buttonSmall)
                .foregroundStyle(Brand.inkSecondary)
                .frame(maxWidth: .infinity)
        }
        .padding(Layout.Space.l)
        .surfaceCard()
    }

    private func avatar(_ preview: SessionStore.LinkPreview, size: CGFloat) -> some View {
        AsyncImage(url: preview.profile?.imageURL) { phase in
            if case .success(let image) = phase {
                image.resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: size))
                    .foregroundStyle(Brand.inkTertiary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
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

    // MARK: Pieces

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Layout.Space.m) {
            Text("\(number)")
                .font(Typography.buttonSmall.monospacedDigit())
                .foregroundStyle(Brand.ink)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Brand.card))
                .accessibilityHidden(true)
            Text(text)
                .font(Typography.subheadline)
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Layout.Space.s) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Brand.ink)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(text)
                .font(Typography.caption)
                .foregroundStyle(Brand.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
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

    // MARK: Screenshots

    /// Debug screenshot runs show the entry screens without signing in.
    private static var screenshotEntry: Bool {
        ScreenshotRoute.current?.hasPrefix("link-") == true
    }

    /// Fills the screen for a screenshot run with the public BIP-39 test
    /// phrase (never a real one), masked as usual.
    private func stageScreenshot() async {
        guard Self.screenshotEntry else { return }
        let test = Array(repeating: "abandon", count: 11) + ["about"]
        if ScreenshotRoute.is("link-key") {
            key = String(repeating: "0", count: 40)
        } else if ScreenshotRoute.is("link-phrase") {
            method = .phrase
            for i in 0..<11 { words[i] = test[i] }
            words[11] = "ab"
            try? await Task.sleep(for: .milliseconds(400))
            focusedWord = 11
        } else if ScreenshotRoute.is("link-phrase-full") {
            method = .phrase
            for i in 0..<12 { words[i] = test[i] }
        }
    }

    // MARK: Typing

    /// A cell's text changed. Spaces move on; a paste of many words fills
    /// the grid from this cell.
    private func enter(_ typed: String, at i: Int) {
        let parts = Mnemonic.words(from: typed)
        if parts.count > 1 {
            fill(parts, from: i)
            return
        }
        let clean = typed.lowercased().filter(\.isLetter)
        guard i < words.count else { return }
        words[i] = clean
        if typed.last?.isWhitespace == true, !clean.isEmpty { advance(from: i) }
    }

    private func advance(from i: Int) {
        if i + 1 < length {
            focusedWord = i + 1
        } else {
            focusedWord = nil
            if phraseProblem == nil { Haptics.success(enabled: haptics) }
        }
    }

    private func fill(_ parts: [String], from start: Int) {
        if start == 0, Mnemonic.validCounts.contains(parts.count) { setLength(parts.count) }
        for (offset, word) in parts.enumerated() where start + offset < length {
            words[start + offset] = word
        }
        focusedWord = nil
        Haptics.selection(enabled: haptics)
    }

    private func setLength(_ count: Int) {
        length = count
        if words.count < count {
            words += Array(repeating: "", count: count - words.count)
        } else {
            for i in count..<words.count { words[i] = "" }
            words = Array(words.prefix(count))
        }
    }

    /// A phrase typed or pasted into the key field goes to the phrase grid.
    private func redirectPhrase(_ value: String) {
        let parts = Mnemonic.words(from: value)
        guard parts.count >= 12 else { return }
        key = ""
        method = .phrase
        fill(parts, from: 0)
    }

    // MARK: Actions

    private func pasteKey() {
        #if canImport(UIKit)
        guard let text = UIPasteboard.general.string else { return }
        // Don't leave a private key sitting on the clipboard.
        UIPasteboard.general.string = ""
        let parts = Mnemonic.words(from: text)
        if parts.count >= 12 {
            method = .phrase
            fill(parts, from: 0)
        } else {
            key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
    }

    private func pastePhrase() {
        #if canImport(UIKit)
        guard let text = UIPasteboard.general.string else { return }
        UIPasteboard.general.string = ""
        fill(Mnemonic.words(from: text), from: 0)
        #endif
    }

    private func wipeEntry() {
        key = ""
        passphrase = ""
        for i in words.indices { words[i] = "" }
        reveals = false
    }

    private func startOver() {
        preview = nil
        candidates = []
        error = nil
        session.forgetPhraseKeys()
        wipeEntry()
    }

    private func findKeyAccount() async {
        error = nil
        isWorking = true
        defer { isWorking = false }
        do {
            preview = try await session.inspectKey(key)
            Haptics.success(enabled: haptics)
        } catch let linkError as SessionStore.LinkError {
            error = linkError.message
            Haptics.reject(enabled: haptics)
        } catch is SignerError {
            error = SessionStore.LinkError.invalidKey.message
            Haptics.reject(enabled: haptics)
        } catch {
            self.error = "Couldn’t look up the account. Check your connection and try again."
        }
    }

    private func findPhraseAccounts() async {
        error = nil
        focusedWord = nil
        isWorking = true
        defer { isWorking = false }
        do {
            let found = try await session.inspectPhrase(words: trimmedWords, passphrase: passphrase)
            // The phrase has done its job: wipe it from the screen now, not
            // when the sheet closes.
            wipeEntry()
            Haptics.success(enabled: haptics)
            if found.count == 1 { preview = found[0] } else { candidates = found }
        } catch let linkError as SessionStore.LinkError {
            error = linkError.message
            Haptics.reject(enabled: haptics)
        } catch {
            self.error = "Couldn’t read this phrase. Check the words and try again."
        }
    }

    private func connect(_ preview: SessionStore.LinkPreview) async {
        error = nil
        isWorking = true
        if method == .phrase {
            await session.linkPhraseAccount(preview)
        } else {
            await session.linkAccount(key: key, preview: preview)
        }
        isWorking = false
        key = ""
    }
}

// MARK: - A word

/// One numbered word of the phrase. Masked unless it has focus or "Hold to
/// show" is pressed; a word that isn't on the list is marked once you move
/// past it, never while it's still being typed.
private struct WordCell: View {
    enum State { case empty, typing, valid, unknown }

    let index: Int
    @Binding var word: String
    var focus: FocusState<Int?>.Binding
    let reveals: Bool
    let state: State
    let onSubmit: () -> Void

    private var number: Int { index + 1 }
    private var isFocused: Bool { focus.wrappedValue == index }
    private var masked: Bool { !isFocused && !reveals && !word.isEmpty }

    var body: some View {
        HStack(spacing: 6) {
            Text("\(number)")
                .font(Typography.caption.monospacedDigit())
                .foregroundStyle(Brand.inkTertiary)
                .frame(minWidth: 16, alignment: .trailing)
            ZStack(alignment: .leading) {
                TextField("", text: $word)
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.ink)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    // Not a credential: keeps the Passwords bar and its
                    // AutoFill off these fields.
                    .textContentType(.init(rawValue: "pulse-recovery-word"))
                    .submitLabel(.next)
                    .privacySensitive()
                    .focused(focus, equals: index)
                    .onSubmit(onSubmit)
                    .opacity(masked ? 0 : 1)
                if masked {
                    // Always six: the mask never gives away a word's length.
                    Text(String(repeating: "•", count: 6))
                        .font(Typography.subheadlineMedium)
                        .foregroundStyle(Brand.ink)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            if state == .unknown {
                Circle().fill(Brand.markLilac).frame(width: 6, height: 6)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                .fill(Brand.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                .strokeBorder(border, lineWidth: isFocused || state == .unknown ? 1.5 : 0)
        )
        .animation(Motion.quick, value: isFocused)
        .animation(Motion.quick, value: state)
        .animation(Motion.quick, value: masked)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Word \(number)")
        .accessibilityValue(word.isEmpty ? "Empty" : (state == .unknown ? "Not on the list" : "Entered"))
    }

    private var border: Color {
        if isFocused { return Brand.ink }
        if state == .unknown { return Brand.markLilac }
        return .clear
    }
}
