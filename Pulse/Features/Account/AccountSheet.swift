import SwiftUI
import PulseCore
import CoreImage.CIFilterBuiltins
#if canImport(UIKit)
import UIKit
#endif

/// Where the account sheet can take you, besides the tabs.
enum AccountDestination: String, Identifiable {
    case settings, watchlist, goals, friends, keySafety, legal, signIn, link, avatars
    /// A finished withdrawal's receipt; opened only by the screenshot route.
    case withdrawn
    var id: String { rawValue }
}

/// The account, from the capsule at the top of Home and Live.
///
/// It leads with your picture (your Polymarket photo, or a pattern avatar
/// made for your account; tap it to choose) and the total, split into cash
/// and what you hold in positions. Then the two things you do with money, and a short list of
/// places. Signed out, the same layout asks you in.
struct AccountSheet: View {
    @Environment(AppEnvironment.self) private var environment
    let open: (AccountDestination) -> Void
    let goTo: (AppTab) -> Void
    let deposit: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var confirmingSignOut = false
    @State private var confirmingUnlink = false
    @State private var beat = 0
    @State private var choosesAvatar = false

    private var session: SessionStore { environment.session }
    private var signedIn: Bool { session.address != nil }

    /// "2 new" when stickers are waiting, otherwise the streak.
    private var goalsValue: String? {
        let calls = environment.calls
        let waiting = calls.unopened(starred: environment.watchlist.count,
                                     faceID: environment.settings.confirmTradesWithFaceID).count
        if waiting > 0 { return "\(waiting) new" }
        return calls.streak > 0 ? "\(calls.streak)-day streak" : nil
    }

    /// "1 new" when a pick has settled, otherwise how many are open.
    private var friendsValue: String? {
        let sides = environment.sides
        if !sides.fresh.isEmpty { return "\(sides.fresh.count) new" }
        let open = sides.journal.picks.filter { $0.isOn && $0.result == nil }.count
        return open > 0 ? "\(open) open" : nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.Space.xl) {
                summary
                actions
                VStack(spacing: 0) {
                    row("Watchlist", icon: "star",
                        value: environment.watchlist.count > 0 ? "\(environment.watchlist.count)" : nil) { open(.watchlist) }
                    divider
                    row("Goals and stickers", icon: "sparkles", value: goalsValue) { open(.goals) }
                    divider
                    row("You and friends", icon: "person.2", value: friendsValue) { open(.friends) }
                    divider
                    row("Activity", icon: "clock") { goTo(.activity) }
                    divider
                    if signedIn {
                        if session.isLinked {
                            row("Unlink Polymarket account", icon: "link", chevron: false) { confirmingUnlink = true }
                        } else {
                            row("Link a Polymarket account", icon: "link") { open(.link) }
                        }
                        divider
                    }
                    row("Settings", icon: "gearshape") { open(.settings) }
                    divider
                    row("Account security", icon: "lock.shield") { open(.keySafety) }
                    divider
                    row("Legal and risks", icon: "doc.text") { open(.legal) }
                    if signedIn {
                        divider
                        row("Sign out", icon: "rectangle.portrait.and.arrow.right", tint: Brand.noInk, chevron: false) {
                            confirmingSignOut = true
                        }
                    }
                }
            }
            .padding(.horizontal, Layout.gutter)
            .padding(.top, Layout.Space.xl)
            .padding(.bottom, Layout.Space.xxl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Brand.canvas.ignoresSafeArea())
        .task {
            try? await Task.sleep(for: .seconds(0.35))
            beat += 1
        }
        // Cash and positions as of now, even when Portfolio hasn't been
        // opened yet this launch (it used to read "— in positions").
        .task { await session.refreshBalances() }
        .confirmationDialog("Unlink your Polymarket account?", isPresented: $confirmingUnlink, titleVisibility: .visible) {
            Button("Unlink", role: .destructive) { Task { await session.unlinkAccount() } }
            Button("Keep it linked", role: .cancel) {}
        } message: {
            Text("Its key is deleted from this iPhone. The account and its funds stay on Polymarket, and you can link it again.")
        }
        .confirmationDialog("Sign out?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await session.signOut() } }
            Button("Stay signed in", role: .cancel) {}
        } message: {
            Text("Your wallet and positions stay as they are. Signing back in restores them.")
        }
    }

    // MARK: Summary

    private var summary: some View {
        HStack(alignment: .center, spacing: Layout.Space.l) {
            if signedIn {
                // Your picture; tap to choose another.
                Button {
                    Haptics.selection(enabled: environment.settings.hapticsEnabled)
                    choosesAvatar = true
                } label: {
                    AccountAvatar(size: 64)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "pencil")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Brand.onAccent)
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(Brand.ink))
                                .overlay(Circle().strokeBorder(Brand.canvas, lineWidth: 2))
                                .offset(x: 2, y: 2)
                        }
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Change your picture")
                .sheet(isPresented: $choosesAvatar) { AvatarPicker() }
            } else {
                PulseMark(size: 64, beat: beat)
            }
            VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                if let address = session.address {
                    Text(total.map { Format.currency($0) } ?? "—")
                        .font(Typography.display.monospacedDigit())
                        .tracking(Typography.displayTracking)
                        .foregroundStyle(Brand.ink)
                        .contentTransition(.numericText())
                    // The same three parts, and the same total, as Portfolio.
                    FlowLayout(spacing: Layout.Space.s, lineSpacing: Layout.Space.xxs) {
                        legend(Brand.ink, session.availableBalance, "cash")
                        legend(Brand.markLilac, session.portfolioValue, perps >= 0.01 ? "predictions" : "in positions")
                        if perps >= 0.01 { legend(Brand.inkTertiary, perps, "perps") }
                    }
                    Text(accountLine(address))
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkTertiary)
                        .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        .padding(.top, Layout.Space.xxs)
                } else {
                    Text("Guest")
                        .font(Typography.display)
                        .tracking(Typography.displayTracking)
                        .foregroundStyle(Brand.ink)
                    Text("Sign in to trade. No seed phrase.")
                        .font(Typography.subheadline)
                        .foregroundStyle(Brand.inkSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
    }

    /// "Polymarket · @name · 0x12…ab" for a linked account, else the address.
    private func accountLine(_ address: String) -> String {
        let short = EthereumAddress.short(EthereumAddress.checksummed(address))
        guard session.isLinked else { return "Pulse wallet · \(short)" }
        if let name = session.profile?.displayName { return "Polymarket · \(name) · \(short)" }
        return "Polymarket · \(short)"
    }

    private var total: Double? {
        guard session.availableBalance != nil || session.portfolioValue != nil else { return nil }
        return (session.availableBalance ?? 0) + (session.portfolioValue ?? 0) + perps
    }

    /// Perps money sits apart at Polymarket, but it's still yours.
    private var perps: Double {
        environment.perpsAccount.isReady ? environment.perpsAccount.total : 0
    }

    private func legend(_ color: Color, _ amount: Double?, _ label: String) -> some View {
        HStack(spacing: Layout.Space.xs) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text("\(amount.map { Format.currency($0) } ?? "—") \(label)")
                .font(Typography.subheadline.monospacedDigit())
                .foregroundStyle(Brand.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var actions: some View {
        if signedIn {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: Layout.Space.s)) : AnyLayout(HStackLayout(spacing: Layout.Space.m))
            layout {
                Button(action: deposit) { Label("Deposit", systemImage: "plus") }
                    .buttonStyle(.primary)
                Button { goTo(.portfolio) } label: { Label("Portfolio", systemImage: "briefcase") }
                    .buttonStyle(.clearGlass())
            }
        } else {
            Button { open(.signIn) } label: { Text("Sign in") }
                .buttonStyle(.primary)
        }
    }

    // MARK: Rows

    private var divider: some View {
        Rectangle().fill(Brand.hairline.opacity(0.7)).frame(height: 0.5)
            .padding(.leading, 40)
    }

    private func row(_ title: String, icon: String, value: String? = nil, tint: Color = Brand.ink,
                     chevron: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Layout.Space.m) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(tint == Brand.ink ? Brand.inkSecondary : tint)
                    .frame(width: 28)
                Text(title)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(tint)
                Spacer(minLength: Layout.Space.s)
                if let value {
                    Text(value)
                        .font(Typography.subheadline.monospacedDigit())
                        .foregroundStyle(Brand.inkTertiary)
                }
                if chevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Brand.inkTertiary)
                }
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Deposit

/// How money gets in: your address, as a QR code and as text to copy,
/// and exactly what to send.
struct DepositSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let address: String
    @State private var copied = false

    private var checksummed: String { EthereumAddress.checksummed(address) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Layout.Space.xl) {
                    VStack(spacing: Layout.Space.s) {
                        Text("Add money")
                            .font(Typography.display)
                            .tracking(Typography.displayTracking)
                            .foregroundStyle(Brand.ink)
                        Text("Send pUSD on Polygon to your Pulse address. It shows up in about a minute.")
                            .font(Typography.callout)
                            .foregroundStyle(Brand.inkSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    QRCodeView(text: checksummed)
                        .frame(width: 208, height: 208)
                        .padding(Layout.Space.l)
                        .background(
                            RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                                .fill(Color.white)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: Layout.Radius.card, style: .continuous)
                                .strokeBorder(Brand.hairline.opacity(0.7), lineWidth: 1)
                        )
                        .overlay { PulseMark(size: 40).padding(6).background(Circle().fill(Color.white)) }
                        .accessibilityLabel("QR code of your deposit address")

                    VStack(spacing: Layout.Space.xs) {
                        Text("Your address · Polygon")
                            .font(Typography.caption)
                            .foregroundStyle(Brand.inkTertiary)
                        Text(grouped)
                            .font(Typography.body.monospaced())
                            .foregroundStyle(Brand.ink)
                            .multilineTextAlignment(.center)
                            .textSelection(.enabled)
                    }

                    Button {
                        #if canImport(UIKit)
                        UIPasteboard.general.string = checksummed
                        #endif
                        Haptics.success(enabled: environment.settings.hapticsEnabled)
                        withAnimation(Motion.quick) { copied = true }
                        Task {
                            try? await Task.sleep(for: .seconds(1.6))
                            withAnimation(Motion.quick) { copied = false }
                        }
                    } label: {
                        Label(copied ? "Copied" : "Copy address", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.primary)

                    ShareLink(item: checksummed, message: Text("My Pulse address on Polygon (pUSD only)")) {
                        Label("Share address", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.clearGlass())
                    .padding(.top, -Layout.Space.s)

                    HStack(alignment: .top, spacing: Layout.Space.s) {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(Palette.caution)
                        Text("Only send pUSD on Polygon. Other tokens or networks sent here can be lost.")
                            .font(Typography.footnote)
                            .foregroundStyle(Brand.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(Layout.Space.l)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                            .fill(Brand.card)
                    )
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.top, Layout.Space.s)
                .padding(.bottom, Layout.Space.xl)
            }
            .background(Brand.canvas.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
        }
    }

    /// "0x7f3A 9c21 …": groups of four, so it can be checked by eye.
    /// Fours counted from after "0x", so the first and last four read the
    /// way every wallet shows them: "0x9a4B … beef".
    private var grouped: String {
        let digits = Array(checksummed.dropFirst(2))
        let fours = stride(from: 0, to: digits.count, by: 4).map { String(digits[$0..<min($0 + 4, digits.count)]) }
        let half = (fours.count + 1) / 2
        return "0x" + fours.prefix(half).joined(separator: " ") + "\n" + fours.dropFirst(half).joined(separator: " ")
    }
}

/// A QR code, drawn crisp at any size.
struct QRCodeView: View {
    let text: String

    var body: some View {
        if let image = Self.render(text) {
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        } else {
            Color.white
        }
    }

    private static func render(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        // High correction, so the mark over the middle doesn't break it.
        filter.correctionLevel = "H"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        return CIContext().createCGImage(scaled, from: scaled.extent)
    }
}
