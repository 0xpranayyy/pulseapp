import SwiftUI
import PulseCore

/// Profile and settings.
///
/// Laid out the way iOS Settings is, because that is what people already
/// read fluently: the account first, as the one rich card, then short
/// sentence-case labels over grouped cards. Every row has the same anatomy:
/// a small neutral icon tile, a label, and one control or value on the
/// right. Switches are green in both appearances, like the system's; the
/// page adds no other colour. Choices with a handful of options are menus
/// on the row, not sliders or swatches, so every row is the same height.
struct ProfileView: View {
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @State private var showsConnect = ScreenshotRoute.is("signin")
    @State private var showsKeySafety = ScreenshotRoute.is("keysafety")
    @State private var showsLegal = ScreenshotRoute.is("legal")
    @State private var showsWatchlist = ScreenshotRoute.is("watchlist")
    @State private var showsWithdraw = false
    @State private var confirmingDisconnect = false
    /// "Copied" shows on the button for a moment after copying.
    @State private var copiedAt: Date?
    @State private var stats: UserStats?

    private var ink: Color { Brand.ink }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.Space.xl) {
                    accountCard
                    if environment.session.address != nil { statsSection }
                    marketsSection
                    tradingSection
                    appSection
                    aboutSection
                    if environment.session.address != nil { signOutSection }
                    footer
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.s)
                .padding(.bottom, Layout.Size.tabBarClearance)
            }
            .tabScreen("Profile")
            .navigationDestination(isPresented: $showsWatchlist) { WatchlistView() }
            .sheet(isPresented: $showsConnect) { SignInView() }
            .sheet(isPresented: $showsKeySafety) { KeySafetyView() }
            .sheet(isPresented: $showsLegal) { LegalView() }
            .sheet(isPresented: $showsWithdraw) { WithdrawView() }
            .confirmationDialog("Sign out?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) {
                    Task { await environment.session.signOut() }
                }
                Button("Stay signed in", role: .cancel) {}
            } message: {
                Text("Your wallet and positions stay as they are. Signing back in with the same account restores them.")
            }
            // Reload whenever the account changes (sign-in, switch).
            .task(id: environment.session.address) { await loadStats() }
            // The screenshot run stars a few busy markets so the page has rows.
            .task {
                guard ScreenshotRoute.is("watchlist"), environment.watchlist.count == 0 else { return }
                let events = (try? await environment.gamma.events(limit: 5, sort: .volume24hr, tagSlug: nil)) ?? []
                for event in events.reversed() { environment.watchlist.toggle(event.id) }
            }
        }
    }

    // MARK: Building blocks

    /// A short label over a card.
    private func group<Content: View>(
        _ title: String?,
        footnote: String? = nil,
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.s) {
            if let title {
                Text(title)
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.inkTertiary)
                    .padding(.leading, Layout.Space.xs)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) { content() }
                .background(
                    RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                        .fill(Brand.card)
                )
            if let footnote {
                Text(footnote)
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Layout.Space.xs)
            }
        }
    }

    /// One row: icon tile, label, and whatever sits on the right.
    private func row<Trailing: View>(
        _ title: String,
        icon: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: Layout.Space.m) {
            IconTile(systemName: icon)
            Text(title)
                .font(Typography.bodyMedium)
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: Layout.Space.s)
            trailing()
        }
        .padding(.horizontal, Layout.Space.l)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }

    private func toggleRow(_ title: String, icon: String, isOn: Binding<Bool>) -> some View {
        row(title, icon: icon) {
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(Brand.switchOn)
        }
    }

    /// A row that opens something: a value, if any, and a chevron.
    private func linkRow(_ title: String, icon: String, value: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            row(title, icon: icon) {
                HStack(spacing: Layout.Space.s) {
                    if let value {
                        Text(value)
                            .font(Typography.callout.monospacedDigit())
                            .foregroundStyle(Brand.inkSecondary)
                            .contentTransition(.numericText())
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Brand.inkTertiary)
                }
            }
        }
        .buttonStyle(RowPressStyle())
    }

    /// A row whose value is chosen from a short menu.
    private func menuRow<Value: Hashable>(
        _ title: String,
        icon: String,
        selection: Binding<Value>,
        options: [Value],
        label: @escaping (Value) -> String
    ) -> some View {
        row(title, icon: icon) {
            Menu {
                Picker(title, selection: selection) {
                    ForEach(options, id: \.self) { Text(label($0)).tag($0) }
                }
            } label: {
                HStack(spacing: Layout.Space.xs) {
                    Text(label(selection.wrappedValue))
                        .font(Typography.callout.monospacedDigit())
                        .foregroundStyle(Brand.inkSecondary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Brand.inkTertiary)
                }
                .padding(.vertical, Layout.Space.s)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(title)
            .accessibilityValue(label(selection.wrappedValue))
        }
    }

    /// Hairline between rows, starting under the label so the tiles
    /// stand in a clean column.
    private var separator: some View {
        Rectangle()
            .fill(Brand.hairline.opacity(0.7))
            .frame(height: 0.5)
            .padding(.leading, Layout.Space.l + IconTile.size + Layout.Space.m)
    }

    // MARK: Account

    @ViewBuilder
    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch environment.session.state {
            case .signedOut:
                signedOutCard
            case .connecting:
                progressRow("Connecting…", detail: nil)
            case .settingUp(let step):
                // One-time setup, done for the user by Polymarket's relayer:
                // no gas, no prompts.
                progressRow(step.label, detail: "Free · under a minute")
            case .walletOnly(let address), .ready(let address):
                signedInCard(address)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                .fill(Brand.card)
        )
    }

    private var signedOutCard: some View {
        VStack(spacing: Layout.Space.m) {
            MoodGlyph(mood: .hello, size: 72)
            VStack(spacing: Layout.Space.xs) {
                Text("Sign in to Pulse")
                    .font(Typography.title2)
                    .foregroundStyle(ink)
                Text("Trade any market in seconds. No seed phrase.")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            Button("Sign in") { showsConnect = true }
                .buttonStyle(.primary)
                .padding(.top, Layout.Space.xs)
        }
        .frame(maxWidth: .infinity)
        .padding(Layout.Space.l)
        .padding(.top, Layout.Space.s)
    }

    private func signedInCard(_ address: String) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            // Whose wallet, and whether it can trade.
            HStack(spacing: Layout.Space.m) {
                // The mark is already a circle: it stands in for an avatar.
                PulseMark(size: 44).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text(EthereumAddress.short(EthereumAddress.checksummed(address)))
                        .font(Typography.currency)
                        .foregroundStyle(ink)
                    Text("Polygon · pUSD")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                }
                Spacer(minLength: 0)
                statusChip
            }

            // Money: what's free to trade, and what's at work.
            HStack(alignment: .firstTextBaseline, spacing: Layout.Space.l) {
                figure("Available", environment.session.availableBalance, large: true)
                if let value = environment.session.portfolioValue, value > 0 {
                    figure("In positions", value, large: false)
                }
                Spacer(minLength: 0)
            }

            if environment.session.hasInstantTrading {
                Label("Instant trading on · trade only, can't withdraw", systemImage: "bolt")
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkSecondary)
            }

            if let error = environment.session.lastError {
                HStack(alignment: .top, spacing: Layout.Space.s) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(Palette.caution)
                    VStack(alignment: .leading, spacing: Layout.Space.s) {
                        Text(error)
                            .font(Typography.footnote)
                            .foregroundStyle(ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Try again") { Task { await environment.session.retrySetup() } }
                            .font(Typography.buttonSmall)
                            .foregroundStyle(ink)
                    }
                }
            }

            // Two equal actions: money in, money out.
            HStack(spacing: Layout.Space.s) {
                actionTile(
                    copiedAt == nil ? "Deposit" : "Address copied",
                    icon: copiedAt == nil ? "arrow.down.left" : "checkmark"
                ) { copy(address) }
                if environment.session.canWithdraw {
                    actionTile("Withdraw", icon: "arrow.up.right") { showsWithdraw = true }
                }
            }
            Text("Deposit pUSD on Polygon to this address.")
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
                .padding(.top, -Layout.Space.s)
        }
        .padding(Layout.Space.l)
    }

    private func figure(_ label: String, _ amount: Double?, large: Bool) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.xxs) {
            Text(amount.map { Format.currency($0) } ?? "—")
                .font(large ? Typography.display.monospacedDigit() : Typography.title2.monospacedDigit())
                .foregroundStyle(large ? ink : Brand.inkSecondary)
                .numericValue(amount ?? 0)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
        }
        .accessibilityElement(children: .combine)
    }

    private func actionTile(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Layout.Space.s) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                Text(title)
                    .font(Typography.buttonSmall)
                    .contentTransition(.opacity)
                    .lineLimit(1)
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                RoundedRectangle(cornerRadius: Layout.Radius.small, style: .continuous)
                    .fill(Brand.canvas)
            )
        }
        .buttonStyle(PressableStyle())
    }

    private func copy(_ address: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = EthereumAddress.checksummed(address)
        #endif
        Haptics.success(enabled: environment.settings.hapticsEnabled)
        let stamp = Date()
        withAnimation(Motion.quick) { copiedAt = stamp }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if copiedAt == stamp { withAnimation(Motion.quick) { copiedAt = nil } }
        }
    }

    private func progressRow(_ text: String, detail: String?) -> some View {
        HStack(spacing: Layout.Space.m) {
            ProgressView().tint(ink)
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                Text(text)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(ink)
                if let detail {
                    Text(detail)
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Layout.Space.l)
    }

    /// A dot and a word, not a badge: green only when it can trade.
    private var statusChip: some View {
        let ready = environment.session.canTrade
        return HStack(spacing: Layout.Space.xs) {
            Circle()
                .fill(ready ? Brand.yes : Palette.caution)
                .frame(width: 7, height: 7)
            Text(ready ? "Ready" : "Not ready")
                .font(Typography.caption)
                .foregroundStyle(Brand.inkSecondary)
        }
        .padding(.horizontal, Layout.Space.s)
        .padding(.vertical, Layout.Space.xs)
        .background(Capsule().fill(Brand.canvas))
        .accessibilityElement(children: .combine)
    }

    // MARK: Sections

    @ViewBuilder
    private var statsSection: some View {
        if let stats, let pnl = stats.allTimePnl {
            group("Lifetime") {
                HStack(spacing: 0) {
                    stat("Trades", "\(stats.trades ?? 0)")
                    statDivider
                    stat("Volume", Format.compactCurrency(pnl.volume))
                    statDivider
                    stat(
                        "Realised",
                        Format.currency(pnl.realizedPnl ?? 0, showSign: true),
                        tint: (pnl.realizedPnl ?? 0) >= 0 ? Brand.yesInk : Brand.noInk
                    )
                }
                .padding(.vertical, Layout.Space.l)
            }
        }
    }

    private func stat(_ label: String, _ value: String, tint: Color? = nil) -> some View {
        VStack(spacing: Layout.Space.xxs) {
            Text(value)
                .font(Typography.currency)
                .foregroundStyle(tint ?? ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var statDivider: some View {
        Rectangle().fill(Brand.hairline.opacity(0.7)).frame(width: 0.5, height: 32)
    }

    private var marketsSection: some View {
        let count = environment.watchlist.count
        return group("Your markets") {
            linkRow("Watchlist", icon: "star", value: count == 0 ? "None yet" : "\(count)") {
                showsWatchlist = true
            }
        }
    }

    private static let impactOptions: [Double] = [0.01, 0.02, 0.03, 0.05, 0.10, 0.15, 0.25]

    private var tradingSection: some View {
        @Bindable var settings = environment.settings
        // Keep a value set before the menu existed choosable.
        let options = Array(Set(Self.impactOptions + [settings.slippageLimit])).sorted()
        return group("Trading", footnote: "Market orders stop if filling them would move the price by more than the max price impact.") {
            toggleRow("Review before trading", icon: "checkmark.shield", isOn: $settings.confirmBeforeTrading)
            separator
            toggleRow("Confirm with Face ID", icon: "faceid", isOn: $settings.confirmTradesWithFaceID)
            separator
            menuRow("Max price impact", icon: "gauge.with.dots.needle.33percent", selection: $settings.slippageLimit,
                    options: options) { "\(Int(($0 * 100).rounded()))%" }
        }
    }

    private var appSection: some View {
        @Bindable var settings = environment.settings
        return group("App") {
            toggleRow("Haptics", icon: "hand.tap", isOn: $settings.hapticsEnabled)
                // Switched on, it answers straight away.
                .onChange(of: settings.hapticsEnabled) { _, isOn in
                    if isOn { Haptics.toggle(true, enabled: true) }
                }
            separator
            menuRow("Appearance", icon: "circle.lefthalf.filled", selection: $settings.appearance,
                    options: SettingsStore.Appearance.allCases) { $0.displayName }
                .haptic(Haptics.selection(enabled:), on: settings.appearance)
        }
    }

    private var aboutSection: some View {
        group("About") {
            linkRow("How your account is protected", icon: "lock.shield") { showsKeySafety = true }
            separator
            linkRow("Legal and risks", icon: "doc.text") { showsLegal = true }
        }
    }

    private var signOutSection: some View {
        group(nil) {
            Button { confirmingDisconnect = true } label: {
                Text("Sign out")
                    .font(Typography.bodyMedium)
                    .foregroundStyle(Brand.noInk)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
        }
    }

    /// The mark, the version, and who made it.
    private var footer: some View {
        VStack(spacing: Layout.Space.xs) {
            PulseMark(size: 20).opacity(0.9)
            Text("Pulse \(Self.appVersion)")
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
            Text("Independent · built on Polymarket's public API")
                .font(Typography.caption)
                .foregroundStyle(Brand.inkTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Layout.Space.s)
        .accessibilityElement(children: .combine)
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

/// A row's icon: a small neutral tile with a line glyph, the same for
/// every row so the column reads as one.
private struct IconTile: View {
    static let size: CGFloat = 30
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .medium))
            .symbolVariant(.none)
            .foregroundStyle(Brand.ink)
            .frame(width: Self.size, height: Self.size)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Brand.canvas)
            )
            .accessibilityHidden(true)
    }
}

/// A whole row darkens slightly while pressed, like a system list row.
private struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Brand.ink.opacity(configuration.isPressed ? 0.06 : 0))
            .animation(.easeOut(duration: configuration.isPressed ? 0.05 : 0.25), value: configuration.isPressed)
    }
}
