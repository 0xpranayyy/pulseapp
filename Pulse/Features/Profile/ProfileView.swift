import SwiftUI
import PulseCore

/// Settings, opened from the account drawer.
///
/// The account first, as the one rich card; then plain rows on the page,
/// in groups split by a hairline, the way a well-kept settings screen
/// reads. Every row has the same anatomy: a line icon, a label, and one
/// control or value with a chevron on the right. Switches are ink when
/// on; the page adds no other colour. Choices with a handful of options
/// are menus on the row, so every row is the same height.
struct ProfileView: View {
    /// Shown as a sheet from the drawer, with its own close button.
    var isSheet = false
    @Environment(\.dismiss) private var dismiss
    @HotReloadObserver private var hotReload
    @Environment(AppEnvironment.self) private var environment
    @State private var showsConnect = false
    @State private var showsKeySafety = false
    @State private var showsLegal = false
    @State private var showsWatchlist = false
    @State private var showsWithdraw = false
    @State private var confirmingDisconnect = false
    @State private var showsDeleteAccount = false
    /// "Copied" shows on the button for a moment after copying.
    @State private var copiedAt: Date?
    @State private var stats: UserStats?

    private var ink: Color { Brand.ink }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    accountCard
                        .padding(.bottom, Layout.Space.l)
                    if environment.session.address != nil, stats?.allTimePnl != nil {
                        statsSection
                        divider
                    }
                    marketsSection
                    divider
                    appSection
                    divider
                    tradingSection
                    divider
                    aboutSection
                    if environment.session.address != nil {
                        divider
                        signOutSection
                    }
                    footer
                        .padding(.top, Layout.Space.xl)
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.s)
                .padding(.bottom, Layout.Size.tabBarClearance)
            }
            .background(ColourField())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if isSheet {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("Close")
                    }
                }
            }
            .navigationDestination(isPresented: $showsWatchlist) { WatchlistView() }
            .sheet(isPresented: $showsConnect) { SignInView() }
            .sheet(isPresented: $showsKeySafety) { KeySafetyView() }
            .sheet(isPresented: $showsLegal) { LegalView() }
            .sheet(isPresented: $showsWithdraw) { WithdrawView() }
            .sheet(isPresented: $showsDeleteAccount) { DeleteAccountView() }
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
        }
        .marketZoomHost()
    }

    // MARK: Building blocks

    /// Rows on the page, with a footnote under them when the rows need
    /// one. Groups are split by `divider`, not boxed.
    private func group<Content: View>(
        _ title: String?,
        footnote: String? = nil,
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
            if let footnote {
                Text(footnote)
                    .font(Typography.caption)
                    .foregroundStyle(Brand.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, IconTile.size + Layout.Space.l)
                    .padding(.bottom, Layout.Space.s)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title ?? "")
    }

    /// A full-width hairline between groups.
    private var divider: some View {
        Rectangle()
            .fill(Brand.hairline.opacity(0.6))
            .frame(height: 0.5)
            .padding(.vertical, Layout.Space.s)
    }

    /// One row: icon tile, label, and whatever sits on the right.
    private func row<Trailing: View>(
        _ title: String,
        icon: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: Layout.Space.l) {
            IconTile(systemName: icon)
            Text(title)
                .font(Typography.bodyMedium)
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: Layout.Space.s)
            trailing()
        }
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }

    private func toggleRow(_ title: String, icon: String, isOn: Binding<Bool>) -> some View {
        row(title, icon: icon) {
            // Lilac, not ink: ink is near-white in dark mode, where the
            // white knob vanished into an "on" track. Not green either,
            // which in Pulse means Yes.
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .tint(Brand.markLilac)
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
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Brand.inkTertiary)
                }
                .padding(.vertical, Layout.Space.s)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(title)
            .accessibilityValue(label(selection.wrappedValue))
        }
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
                AccountAvatar(size: 44)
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
        return group("Trading", footnote: "Market orders stop if filling them would move the price by more than this.") {
            toggleRow("Review before trading", icon: "checkmark.circle", isOn: $settings.confirmBeforeTrading)
            toggleRow("Confirm with Face ID", icon: "faceid", isOn: $settings.confirmTradesWithFaceID)
            menuRow("Max price impact", icon: "gauge.with.dots.needle.33percent", selection: $settings.slippageLimit,
                    options: options) { "\(Int(($0 * 100).rounded()))%" }
        }
    }

    private var appSection: some View {
        @Bindable var settings = environment.settings
        return group("App") {
            menuRow("Theme", icon: "moon", selection: $settings.appearance,
                    options: SettingsStore.Appearance.allCases) { $0.displayName }
                .haptic(Haptics.selection(enabled:), on: settings.appearance)
            menuRow("Odds format", icon: "chart.bar.xaxis", selection: $settings.oddsFormat,
                    options: OddsFormat.allCases) { $0.displayName }
                .haptic(Haptics.selection(enabled:), on: settings.oddsFormat)
            toggleRow("Haptics", icon: "water.waves", isOn: $settings.hapticsEnabled)
                // Switched on, it answers straight away.
                .onChange(of: settings.hapticsEnabled) { _, isOn in
                    if isOn { Haptics.toggle(true, enabled: true) }
                }
            toggleRow("Sounds", icon: "speaker.wave.2", isOn: $settings.soundsEnabled)
                .haptic(Haptics.selection(enabled:), on: settings.soundsEnabled)
        }
    }

    private var aboutSection: some View {
        group("About") {
            linkRow("Account security", icon: "lock") { showsKeySafety = true }
            linkRow("Legal and risks", icon: "shield") { showsLegal = true }
        }
    }

    private var signOutSection: some View {
        VStack(spacing: 0) {
            Button { confirmingDisconnect = true } label: {
                HStack(spacing: Layout.Space.l) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 19, weight: .regular))
                        .frame(width: IconTile.size, height: IconTile.size)
                        .accessibilityHidden(true)
                    Text("Sign out")
                        .font(Typography.bodyMedium)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Brand.noInk)
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())

            Button { showsDeleteAccount = true } label: {
                HStack(spacing: Layout.Space.l) {
                    Image(systemName: "trash")
                        .font(.system(size: 18, weight: .regular))
                        .frame(width: IconTile.size, height: IconTile.size)
                        .accessibilityHidden(true)
                    Text("Delete account")
                        .font(Typography.bodyMedium)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Brand.inkSecondary)
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
            .accessibilityHint("Permanently deletes your Pulse account")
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

/// A row's icon: a line glyph in a fixed column, so labels line up.
private struct IconTile: View {
    static let size: CGFloat = 24
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 19, weight: .regular))
            .symbolVariant(.none)
            .foregroundStyle(Brand.ink)
            .frame(width: Self.size, height: Self.size)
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
