import SwiftUI
import PulseCore

/// Profile and settings.
///
/// A page of properties, the way a good workspace tool lays out settings:
/// the account as one summary panel, then quiet sentence-case labels over
/// rows that sit on the page with dotted rules between, each named by a
/// thin ink icon. Built by hand rather than from `Form`, so the rows share
/// the app's own type instead of the system's grouped-list grey.
struct ProfileView: View {
    @HotReloadObserver private var hotReload
    private var theme: Palette.Theme { Palette.Tabs.profile }
    @Environment(AppEnvironment.self) private var environment
    @State private var showsConnect = ScreenshotRoute.is("signin")
    @State private var showsKeySafety = ScreenshotRoute.is("keysafety")
    @State private var showsWithdraw = false
    @State private var confirmingDisconnect = false
    /// "Copied" shows on the button for a moment after copying.
    @State private var copiedAt: Date?
    @State private var stats: UserStats?

    private var ink: Color { theme.onField }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.xl) {
                    walletSection
                    if environment.session.address != nil { statsSection }
                    tradingSection
                    appearanceSection
                    aboutSection
                    legalSection
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.s)
                .padding(.bottom, Layout.Size.tabBarClearance)
            }
            .tabScreen("Profile")
            .sheet(isPresented: $showsConnect) { SignInView() }
            // Reload whenever the account changes (sign-in, connect, switch).
            .task(id: environment.session.address) { await loadStats() }
        }
    }

    // MARK: Building blocks

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .overlineStyle()
            .foregroundStyle(Brand.inkTertiary)
    }

    /// Settings rows sit on the page between dotted rules.
    private func panel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
    }

    /// The account is the one summary on this page, so it alone gets the
    /// soft grey panel.
    private func summaryPanel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .background(
                RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                    .fill(Brand.card)
            )
    }

    private func row<Trailing: View>(
        _ title: String,
        icon: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: Layout.Space.m) {
            // Line icons in ink, no coloured tiles: the page adds no colour.
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .regular))
                    .symbolVariant(.none)
                    .foregroundStyle(ink)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(Typography.bodyMedium)
                .foregroundStyle(ink)
            Spacer(minLength: Layout.Space.m)
            trailing()
        }
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }

    /// Starts under the row's title, so the icons hang in a clean column.
    private var divider: some View {
        DottedRule()
            .padding(.leading, 28 + Layout.Space.m)
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(Typography.caption)
            .foregroundStyle(Brand.inkTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Wallet

    @ViewBuilder
    private var walletSection: some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            sectionLabel("Account")

            summaryPanel {
                switch environment.session.state {
                case .signedOut:
                    HStack(alignment: .top, spacing: Layout.Space.s) {
                    VStack(alignment: .leading, spacing: Layout.Space.s) {
                        Text("No wallet connected")
                            .font(Typography.title3)
                            .foregroundStyle(ink)
                        Text("Browse markets freely. Sign in to place orders — a wallet is created for you.")
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Sign in") { showsConnect = true }
                            .buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent, height: 46, fullWidth: false, font: Typography.buttonSmall))
                            .padding(.top, Layout.Space.xs)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    MoodGlyph(mood: .hello, size: 56)
                    }
                    .padding(Layout.Space.l)

                case .connecting:
                    progressRow("Connecting…")

                case .settingUp(let step):
                    // One-time setup, done for the user by Polymarket's
                    // relayer: no gas, no prompts.
                    VStack(alignment: .leading, spacing: Layout.Space.xs) {
                        progressRow(step.label).padding(.bottom, -Layout.Space.s)
                        Text("One-time setup. It's free and takes under a minute.")
                            .font(Typography.caption)
                            .foregroundStyle(Brand.inkSecondary)
                            .padding([.horizontal, .bottom], Layout.Space.l)
                    }

                case .walletOnly(let address), .ready(let address):
                    VStack(alignment: .leading, spacing: Layout.Space.l) {
                        if environment.session.isExistingAccount { polymarketIdentity }

                        // Whose wallet, and whether it can trade.
                        HStack(alignment: .center, spacing: Layout.Space.m) {
                            PulseMark(size: 22, ink: Brand.onAccent)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(Brand.ink))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(EthereumAddress.short(EthereumAddress.checksummed(address)))
                                    .font(Typography.currency)
                                    .foregroundStyle(ink)
                                Text("Trading wallet · Polygon")
                                    .font(Typography.footnote)
                                    .foregroundStyle(Brand.inkTertiary)
                            }
                            Spacer(minLength: 0)
                            statusChip
                        }

                        // The balance is the headline.
                        if let balance = environment.session.availableBalance {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Format.currency(balance))
                                    .font(Typography.display.monospacedDigit())
                                    .foregroundStyle(ink)
                                    .numericValue(balance)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                Group {
                                    if let value = environment.session.portfolioValue, value > 0 {
                                        Text("available to trade · \(Format.currency(value)) in positions")
                                    } else {
                                        Text("available to trade")
                                    }
                                }
                                .font(Typography.footnote)
                                .foregroundStyle(Brand.inkSecondary)
                            }
                            .accessibilityElement(children: .combine)
                        }

                        if let error = environment.session.lastError {
                            HStack(alignment: .top, spacing: Layout.Space.s) {
                                Image(systemName: "exclamationmark.circle")
                                    .foregroundStyle(Palette.caution)
                                Text(error)
                                    .font(Typography.footnote)
                                    .foregroundStyle(ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Button("Try again") {
                                Task { await environment.session.retrySetup() }
                            }
                            .buttonStyle(.clearGlass(height: 44, fullWidth: false, font: Typography.buttonSmall))
                        }

                        instantTrading

                        if !environment.session.canWithdraw, environment.session.isExistingAccount {
                            Text("To withdraw, use polymarket.com: Pulse's trade-only access can't move funds out.")
                                .font(Typography.caption)
                                .foregroundStyle(Brand.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        // Funds go to the trading wallet itself.
                        Text("To add funds, send pUSD on Polygon to this address.")
                            .font(Typography.caption)
                            .foregroundStyle(Brand.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: Layout.Space.s) {
                            Button {
                                #if canImport(UIKit)
                                UIPasteboard.general.string =
                                    EthereumAddress.checksummed(address)
                                #endif
                                Haptics.success(enabled: environment.settings.hapticsEnabled)
                                let stamp = Date()
                                withAnimation(Motion.quick) { copiedAt = stamp }
                                Task {
                                    try? await Task.sleep(for: .seconds(1.6))
                                    if copiedAt == stamp {
                                        withAnimation(Motion.quick) { copiedAt = nil }
                                    }
                                }
                            } label: {
                                Label(copiedAt == nil ? "Copy address" : "Copied",
                                      systemImage: copiedAt == nil ? "doc.on.doc" : "checkmark")
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .buttonStyle(.pill(.secondary, tint: ink))

                            if environment.session.canWithdraw {
                                Button { showsWithdraw = true } label: {
                                    Label("Withdraw", systemImage: "arrow.up.right")
                                }
                                .buttonStyle(.pill(.secondary, tint: ink))
                                .sheet(isPresented: $showsWithdraw) { WithdrawView() }
                            }

                            Spacer(minLength: 0)

                            Button("Sign out") { confirmingDisconnect = true }
                                .buttonStyle(.pill(.quiet, tint: Brand.inkSecondary))
                        }
                        .font(Typography.footnote)
                    }
                    .padding(Layout.Space.l)
                }
            }

            footnote("Polygon network · pUSD settlement")
        }
        .confirmationDialog(
            "Sign out?",
            isPresented: $confirmingDisconnect,
            titleVisibility: .visible
        ) {
            Button("Sign out", role: .destructive) {
                Task { await environment.session.signOut() }
            }
            Button("Stay signed in", role: .cancel) {}
        } message: {
            Text("""
                Your wallet and positions stay exactly as they are — signing \
                back in with the same account restores them.
                """)
        }
    }

    /// Whose Polymarket account this is, as polymarket.com shows it.
    private var polymarketIdentity: some View {
        let profile = environment.session.profile
        return HStack(spacing: Layout.Space.m) {
            AsyncImage(url: profile?.imageURL) { phase in
                if case .success(let image) = phase {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(Brand.inkTertiary)
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(profile?.displayName ?? "Your Polymarket account")
                    .font(Typography.title3)
                    .foregroundStyle(ink)
                Text("Connected from polymarket.com")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkSecondary)
            }
            Spacer(minLength: 0)
        }
    }

    /// Instant trading: a trade-only session key, so orders don't need the
    /// wallet app (or Face ID) each time.
    @ViewBuilder
    private var instantTrading: some View {
        let session = environment.session
        if session.hasInstantTrading {
            HStack(alignment: .top, spacing: Layout.Space.s) {
                Image(systemName: "bolt").foregroundStyle(ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Instant trading is on")
                        .font(Typography.subheadlineMedium)
                        .foregroundStyle(ink)
                    if let expiry = session.instantTradingExpiry {
                        Text("Trade-only access, can't withdraw. Renews by \(expiry.formatted(date: .abbreviated, time: .omitted)).")
                            .font(Typography.caption)
                            .foregroundStyle(Brand.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if session.isWalletApp {
                        Button("Turn off") { Task { await session.revokeInstantTrading() } }
                            .font(Typography.captionMedium)
                            .foregroundStyle(Palette.danger)
                            .frame(minHeight: Layout.Size.minimumTapTarget)
                            .contentShape(Rectangle())
                    }
                }
            }
        } else if session.canEnableInstantTrading {
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                Text("Approve once, then trade without opening your wallet app each time. Pulse gets trade-only access that can't withdraw and expires in 180 days.")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await session.enableInstantTrading() }
                } label: {
                    Label("Enable instant trading", systemImage: "bolt")
                }
                .buttonStyle(.prominent(Brand.accent, ink: Brand.onAccent, height: 44, fullWidth: false, font: Typography.buttonSmall))
            }
        }
    }

    private func progressRow(_ text: String) -> some View {
        HStack(spacing: Layout.Space.s) {
            ProgressView().tint(ink)
            Text(text)
                .font(Typography.body)
                .foregroundStyle(Brand.inkSecondary)
            Spacer()
        }
        .padding(Layout.Space.l)
    }

    /// A dot and a word, not a badge: green only when it can trade.
    private var statusChip: some View {
        let ready = environment.session.canTrade
        return HStack(spacing: 6) {
            Circle()
                .fill(ready ? Brand.yes : Palette.caution)
                .frame(width: 7, height: 7)
            Text(ready ? "Ready" : "Not ready")
                .font(Typography.footnote)
                .foregroundStyle(Brand.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Stats

    @ViewBuilder
    private var statsSection: some View {
        if let stats, let pnl = stats.allTimePnl {
            VStack(alignment: .leading, spacing: Layout.Space.s) {
                sectionLabel("Lifetime")
                VStack(spacing: 0) {
                    DottedRule()
                    HStack(spacing: Layout.Space.l) {
                        StatTile(label: "Trades", value: "\(stats.trades ?? 0)", ink: ink)
                        StatTile(
                            label: "Volume",
                            value: Format.compactCurrency(pnl.volume),
                            ink: ink
                        )
                        StatTile(
                            label: "Realised",
                            value: Format.currency(pnl.realizedPnl ?? 0, showSign: true),
                            ink: ink,
                            tint: (pnl.realizedPnl ?? 0) >= 0 ? Brand.yesInk : Brand.noInk
                        )
                    }
                    .padding(.vertical, Layout.Space.l)
                    DottedRule()
                }
            }
        }
    }

    // MARK: Settings

    private var tradingSection: some View {
        @Bindable var settings = environment.settings
        return VStack(alignment: .leading, spacing: Layout.Space.s) {
            sectionLabel("Trading")
            panel {
                row("Confirm before trading", icon: "checkmark.shield") {
                    Toggle("Confirm before trading", isOn: $settings.confirmBeforeTrading)
                        .labelsHidden()
                        .tint(Brand.switchOn)
                }
                divider
                row("Haptic feedback", icon: "iphone.radiowaves.left.and.right") {
                    Toggle("Haptic feedback", isOn: $settings.hapticsEnabled)
                        .labelsHidden()
                        .tint(Brand.switchOn)
                        // Switched on, it answers straight away, so you
                        // know what you turned on.
                        .onChange(of: settings.hapticsEnabled) { _, isOn in
                            if isOn { Haptics.toggle(true, enabled: true) }
                        }
                }
                divider
                // Extra protection if someone gets hold of an unlocked phone.
                row("Confirm trades with Face ID", icon: "faceid") {
                    Toggle("Confirm trades with Face ID", isOn: $settings.confirmTradesWithFaceID)
                        .labelsHidden()
                        .tint(Brand.switchOn)
                }
                divider
                VStack(alignment: .leading, spacing: Layout.Space.xs) {
                    HStack {
                        Text("Max price impact")
                            .font(Typography.bodyMedium)
                            .foregroundStyle(ink)
                        Spacer()
                        Text(Format.percentChange(settings.slippageLimit))
                            .font(Typography.currency)
                            .foregroundStyle(ink)
                    }
                    Slider(value: $settings.slippageLimit, in: 0.01...0.25, step: 0.01)
                        .tint(theme.control)
                        .accessibilityLabel("Max price impact")
                        .accessibilityValue(Format.percentChange(settings.slippageLimit))
                }
                .padding(.vertical, Layout.Space.m)
            }
            footnote("""
                Market orders are blocked when walking the book would move the \
                price by more than this. Lower is safer on thin markets.
                """)
        }
    }

    /// System, light or dark. Every colour in Pulse has both forms, so
    /// this is a real choice rather than a filter over one palette.
    private var appearanceSection: some View {
        @Bindable var settings = environment.settings
        return VStack(alignment: .leading, spacing: Layout.Space.s) {
            sectionLabel("Appearance")
            HStack(spacing: Layout.Space.s) {
                ForEach(SettingsStore.Appearance.allCases) { option in
                    appearanceTile(option, selected: settings.appearance == option) {
                        withAnimation(Motion.standard) { settings.appearance = option }
                    }
                }
            }
            .haptic(Haptics.selection(enabled:), on: settings.appearance)
        }
    }

    /// A miniature of the canvas in that appearance, with a ring when chosen.
    private func appearanceTile(
        _ option: SettingsStore.Appearance, selected: Bool, action: @escaping () -> Void
    ) -> some View {
        let scheme: ColorScheme? = switch option {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
        return Button(action: action) {
            VStack(spacing: Layout.Space.s) {
                ZStack {
                    if let scheme {
                        AppearanceSwatch().environment(\.colorScheme, scheme)
                    } else {
                        // System: light and dark, split on the diagonal.
                        ZStack {
                            AppearanceSwatch().environment(\.colorScheme, .light)
                            AppearanceSwatch().environment(\.colorScheme, .dark)
                                .mask(DiagonalHalf())
                        }
                    }
                }
                .frame(height: 74)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(selected ? Brand.accent : Brand.hairline, lineWidth: selected ? 2 : 1)
                )

                Text(option.displayName)
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(selected ? ink : Brand.inkSecondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(option.displayName)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            sectionLabel("About")
            panel {
                Button { showsKeySafety = true } label: {
                    row("How Pulse protects your keys", icon: "lock.shield") {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Brand.inkTertiary)
                    }
                }
                .sheet(isPresented: $showsKeySafety) { KeySafetyView() }
                divider
                row("Version", icon: "info.circle") {
                    Text(Self.appVersion)
                        .font(Typography.callout)
                        .foregroundStyle(Brand.inkSecondary)
                }
                divider
                row("Builder code", icon: "hammer") {
                    // The code every order is signed with, shortened the
                    // way addresses are, and copyable in full.
                    let code = environment.configuration.builderField
                    Text(environment.configuration.attributesOrders
                         ? "\(code.prefix(6))…\(code.suffix(4))" : "Not set")
                        .font(Typography.callout.monospacedDigit())
                        .foregroundStyle(Brand.inkSecondary)
                        .textSelection(.enabled)
                        .accessibilityLabel(environment.configuration.attributesOrders
                                            ? "Attached to every order" : "Not set")
                }
                divider
                Link(destination: URL(string: "https://docs.polymarket.com")!) {
                    row("Polymarket documentation", icon: "book.closed") {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Brand.inkSecondary)
                    }
                }
            }
        }
    }

    private var legalSection: some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            sectionLabel("Legal")
            RiskNotice(ink: ink)
            footnote("""
                Pulse is an independent client for Polymarket's public API. It \
                is not affiliated with, endorsed by, or operated by Polymarket. \
                Market availability and trading eligibility depend on your \
                jurisdiction and account status, which Polymarket determines — \
                this app does not work around those controls.
                """)
        }
    }

    private static var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return "\(version ?? "1.0") (\(build ?? "1"))"
    }

    private func loadStats() async {
        guard let address = environment.session.address else {
            stats = nil
            return
        }
        stats = try? await environment.data.userStats(user: address)
    }
}

/// A tiny canvas: a title bar, a card and a split tug, in whatever colour
/// scheme the environment says.
private struct AppearanceSwatch: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Brand.canvas
            VStack(alignment: .leading, spacing: 5) {
                Capsule().fill(Brand.ink).frame(width: 34, height: 5)
                VStack(alignment: .leading, spacing: 5) {
                    Capsule().fill(Brand.inkTertiary).frame(width: 40, height: 4)
                    HStack(spacing: 2) {
                        Capsule().fill(Brand.yes)
                        Capsule().fill(Brand.no).frame(width: 18)
                    }
                    .frame(height: 5)
                }
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Brand.card))
            }
            .padding(9)
        }
    }
}

/// The lower-right half of a rectangle.
private struct DiagonalHalf: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.closeSubpath()
        }
    }
}
