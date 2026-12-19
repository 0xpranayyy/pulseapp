import SwiftUI
import PulseCore
import CoreImage.CIFilterBuiltins
#if canImport(UIKit)
import UIKit
#endif

/// Where the drawer can take you, besides the tabs.
enum DrawerDestination: String, Identifiable {
    case settings, watchlist, keySafety, legal, signIn
    var id: String { rawValue }
}

/// The account, from the avatar on Home and Live: who you are, your money,
/// your places in the app, then settings and the fine print. It sits behind
/// the app, which slides aside to show it.
struct AccountDrawer: View {
    @Environment(AppEnvironment.self) private var environment
    let open: (DrawerDestination) -> Void
    let goTo: (AppTab) -> Void
    let deposit: () -> Void

    @State private var confirmingSignOut = false

    private var signedIn: Bool { environment.session.address != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, Layout.Space.xl)

            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                bigItem("Portfolio", icon: "briefcase") { goTo(.portfolio) }
                bigItem("Activity", icon: "clock") { goTo(.activity) }
                bigItem("Watchlist", icon: "star",
                        badge: environment.watchlist.count > 0 ? "\(environment.watchlist.count)" : nil) {
                    open(.watchlist)
                }
                bigItem("Deposit", icon: "plus.circle", action: deposit)
            }

            Spacer(minLength: Layout.Space.xl)

            Rectangle().fill(Brand.hairline.opacity(0.7)).frame(height: 0.5)
                .padding(.bottom, Layout.Space.m)

            VStack(alignment: .leading, spacing: 0) {
                smallItem("Settings", icon: "gearshape") { open(.settings) }
                smallItem("How your account is protected", icon: "lock.shield") { open(.keySafety) }
                smallItem("Legal and risks", icon: "doc.text") { open(.legal) }
                if signedIn {
                    smallItem("Sign out", icon: "rectangle.portrait.and.arrow.right", tint: Brand.noInk) {
                        confirmingSignOut = true
                    }
                } else {
                    smallItem("Sign in", icon: "person.crop.circle.badge.plus") { open(.signIn) }
                }
            }
        }
        .padding(.horizontal, Layout.Space.xl)
        .padding(.top, Layout.Space.l)
        .padding(.bottom, Layout.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Brand.card.ignoresSafeArea())
        .confirmationDialog("Sign out?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await environment.session.signOut() } }
            Button("Stay signed in", role: .cancel) {}
        } message: {
            Text("Your wallet and positions stay as they are. Signing back in restores them.")
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            AccountAvatar(size: 64)
            if let address = environment.session.address {
                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text("Your account")
                        .font(Typography.title)
                        .tracking(Typography.displayTracking)
                        .foregroundStyle(Brand.ink)
                    Text(EthereumAddress.short(EthereumAddress.checksummed(address)))
                        .font(Typography.subheadline.monospaced())
                        .foregroundStyle(Brand.inkTertiary)
                }
                HStack(spacing: Layout.Space.l) {
                    figure(environment.session.availableBalance, "available")
                    if let value = environment.session.portfolioValue, value > 0 {
                        figure(value, "in positions")
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: Layout.Space.xxs) {
                    Text("Guest")
                        .font(Typography.title)
                        .tracking(Typography.displayTracking)
                        .foregroundStyle(Brand.ink)
                    Text("Sign in to trade. No seed phrase.")
                        .font(Typography.subheadline)
                        .foregroundStyle(Brand.inkTertiary)
                }
            }
        }
    }

    private func figure(_ amount: Double?, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Layout.Space.xs) {
            Text(amount.map { Format.currency($0) } ?? "—")
                .font(Typography.bodyMedium.monospacedDigit())
                .foregroundStyle(Brand.ink)
            Text(label)
                .font(Typography.subheadline)
                .foregroundStyle(Brand.inkTertiary)
        }
    }

    // MARK: Items

    private func bigItem(_ title: String, icon: String, badge: String? = nil,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Layout.Space.l) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .symbolVariant(.fill)
                    .foregroundStyle(Brand.inkSecondary)
                    .frame(width: 28)
                Text(title)
                    .font(BrandFont.ui(.medium, size: 20, relativeTo: .title3))
                    .foregroundStyle(Brand.ink)
                if let badge {
                    Text(badge)
                        .font(Typography.captionMedium.monospacedDigit())
                        .foregroundStyle(Brand.onAccent)
                        .padding(.horizontal, 7)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(Capsule().fill(Brand.ink))
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    private func smallItem(_ title: String, icon: String, tint: Color = Brand.ink,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Layout.Space.l) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(tint == Brand.ink ? Brand.inkSecondary : tint)
                    .frame(width: 28)
                Text(title)
                    .font(Typography.bodyMedium)
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 46)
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
                        Text("Add funds")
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
    private var grouped: String {
        let body = Array(checksummed)
        var lines: [String] = []
        var line = ""
        for (index, char) in body.enumerated() {
            if index > 0, index % 4 == 0 { line += " " }
            if index > 0, index % 24 == 0 {
                lines.append(line.trimmingCharacters(in: .whitespaces))
                line = ""
            }
            line.append(char)
        }
        lines.append(line.trimmingCharacters(in: .whitespaces))
        return lines.joined(separator: "\n")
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
