import SwiftUI
import CryptoKit
import PulseCore

// MARK: - Pattern avatars

/// A generated picture in the language of the Pulse mark: a circle cut into
/// sides with a clean gap, in one of eight colour pairs.
///
/// Worked out from a seed (the account's address) and a variant number, so
/// the same account always gets the same picture on every device, and
/// variants give a set of options to choose from. Four cuts: a split like the
/// mark, three bands, quarters, and a moon (a disc set into the circle). The
/// colours stay clear of green and red, which in Pulse mean Yes and No.
struct PatternAvatarStyle: Hashable {
    enum Cut: CaseIterable { case split, bands, quarters, moon }

    let cut: Cut
    let palette: Int
    let angle: Double
    let position: Double

    /// Three colours a palette: the ground, the cut, and an accent for the
    /// third band. Fixed, not adaptive: a picture is an identity and looks
    /// the same in light and dark.
    static let palettes: [(Color, Color, Color)] = [
        (hex(0x111113), hex(0xB9A9FF), hex(0x9CC8FF)),
        (hex(0xB9A9FF), hex(0x3D2C8D), hex(0xFFE08A)),
        (hex(0x9CC8FF), hex(0x16306A), hex(0xB9A9FF)),
        (hex(0xFFE08A), hex(0x4B3415), hex(0xFFC9A8)),
        (hex(0xFFC9A8), hex(0x4A1F3D), hex(0xFFE08A)),
        (hex(0xE4E4EC), hex(0x111113), hex(0xB9A9FF)),
        (hex(0x3D2C8D), hex(0x9CC8FF), hex(0xFFE08A)),
        (hex(0x16306A), hex(0xFFE08A), hex(0x9CC8FF)),
    ]

    static func make(seed: String, variant: Int) -> PatternAvatarStyle {
        let digest = Array(SHA256.hash(data: Data("\(seed.lowercased())#\(variant)".utf8)))
        let cuts = Cut.allCases
        return PatternAvatarStyle(
            cut: cuts[Int(digest[0]) % cuts.count],
            palette: Int(digest[1]) % palettes.count,
            angle: Double(Int(digest[2]) % 8) * 45,
            // 0.38–0.66: never so close to even that it reads as a mistake,
            // never so lopsided the cut vanishes at small sizes.
            position: 0.38 + Double(digest[3]) / 255 * 0.28
        )
    }

    private static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 0xFF) / 255,
              green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255)
    }
}

struct PatternAvatar: View {
    let style: PatternAvatarStyle
    var size: CGFloat = 40

    var body: some View {
        let (ground, cut, accent) = PatternAvatarStyle.palettes[style.palette]
        Canvas { context, canvasSize in
            let d = min(canvasSize.width, canvasSize.height)
            let r = d / 2
            let gap = max(1, d * 0.045)
            context.drawLayer { layer in
                layer.translateBy(x: canvasSize.width / 2, y: canvasSize.height / 2)
                layer.rotate(by: .degrees(style.angle))
                let circle = Path(ellipseIn: CGRect(x: -r, y: -r, width: d, height: d))
                layer.clip(to: circle)
                layer.fill(circle, with: .color(ground))

                func clear(_ rect: CGRect) {
                    var cleared = layer
                    cleared.blendMode = .clear
                    cleared.fill(Path(rect), with: .color(.black))
                }

                switch style.cut {
                case .split:
                    let x = -r + d * style.position
                    layer.fill(Path(CGRect(x: x, y: -r, width: r - x, height: d)), with: .color(cut))
                    clear(CGRect(x: x - gap / 2, y: -r, width: gap, height: d))
                case .bands:
                    let a = -r + d * (style.position - 0.12)
                    let b = -r + d * (style.position + 0.14)
                    layer.fill(Path(CGRect(x: a, y: -r, width: b - a, height: d)), with: .color(cut))
                    layer.fill(Path(CGRect(x: b, y: -r, width: r - b, height: d)), with: .color(accent))
                    clear(CGRect(x: a - gap / 2, y: -r, width: gap, height: d))
                    clear(CGRect(x: b - gap / 2, y: -r, width: gap, height: d))
                case .quarters:
                    let x = -r + d * style.position, y = -r + d * (1 - style.position)
                    layer.fill(Path(CGRect(x: x, y: -r, width: r - x, height: y + r)), with: .color(cut))
                    layer.fill(Path(CGRect(x: -r, y: y, width: x + r, height: r - y)), with: .color(cut))
                    clear(CGRect(x: x - gap / 2, y: -r, width: gap, height: d))
                    clear(CGRect(x: -r, y: y - gap / 2, width: d, height: gap))
                case .moon:
                    let m = r * (0.5 + (style.position - 0.38))
                    let center = CGPoint(x: r - m * 0.9, y: 0)
                    let ring = Path(ellipseIn: CGRect(x: center.x - m - gap, y: center.y - m - gap,
                                                      width: 2 * (m + gap), height: 2 * (m + gap)))
                    var cleared = layer
                    cleared.blendMode = .clear
                    cleared.fill(ring, with: .color(.black))
                    layer.fill(Path(ellipseIn: CGRect(x: center.x - m, y: center.y - m, width: 2 * m, height: 2 * m)),
                               with: .color(cut))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - The account's picture

/// What an account shows as its picture: its Polymarket photo, or one of
/// its pattern avatars.
enum AvatarChoice: Hashable {
    case photo
    case pattern(Int)

    init?(stored: String?) {
        guard let stored else { return nil }
        if stored == "photo" { self = .photo; return }
        if stored.hasPrefix("pattern:"), let n = Int(stored.dropFirst("pattern:".count)) {
            self = .pattern(n); return
        }
        return nil
    }

    var stored: String {
        switch self {
        case .photo: "photo"
        case .pattern(let n): "pattern:\(n)"
        }
    }
}

/// The signed-in account's picture, wherever it's shown: the photo from its
/// Polymarket profile when it has one (and it's chosen), otherwise its
/// pattern avatar. A photo that fails to load falls back to the pattern, so
/// there is never an empty circle. A hairline ring keeps dark pictures
/// visible on a dark page.
struct AccountAvatar: View {
    @Environment(AppEnvironment.self) private var environment
    var size: CGFloat = 40

    var body: some View {
        let session = environment.session
        let seed = session.address ?? "guest"
        let choice = environment.settings.avatarChoice(for: seed, hasPhoto: session.profile?.imageURL != nil)
        AvatarImage(seed: seed, choice: choice, photo: session.profile?.imageURL, size: size)
    }
}

struct AvatarImage: View {
    let seed: String
    let choice: AvatarChoice
    let photo: URL?
    var size: CGFloat = 40

    var body: some View {
        Group {
            if case .photo = choice, let photo {
                AsyncImage(url: photo, transaction: Transaction(animation: Motion.standard)) { phase in
                    if case .success(let image) = phase {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        pattern(0)
                    }
                }
            } else if case .pattern(let n) = choice {
                pattern(n)
            } else {
                pattern(0)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Brand.hairline.opacity(0.7), lineWidth: max(0.5, size / 80)))
        .accessibilityHidden(true)
    }

    private func pattern(_ n: Int) -> some View {
        PatternAvatar(style: .make(seed: seed, variant: n), size: size)
    }
}

// MARK: - Choosing

/// Pick a picture: the Polymarket photo if the account has one, then a grid
/// of pattern avatars made for this account, with Shuffle for more.
struct AvatarPicker: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var selection: AvatarChoice = .pattern(0)

    private static let perPage = 12

    private var seed: String { environment.session.address ?? "guest" }
    private var photo: URL? { environment.session.profile?.imageURL }
    private var haptics: Bool { environment.settings.hapticsEnabled }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Layout.Space.xl) {
                    AvatarImage(seed: seed, choice: selection, photo: photo, size: 120)
                        .id(selection)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                        .padding(.top, Layout.Space.l)

                    if let photo {
                        VStack(alignment: .leading, spacing: Layout.Space.s) {
                            Text("From Polymarket")
                                .font(Typography.overline)
                                .foregroundStyle(Brand.inkSecondary)
                            option(.photo) {
                                AvatarImage(seed: seed, choice: .photo, photo: photo, size: 64)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(alignment: .leading, spacing: Layout.Space.s) {
                        HStack {
                            Text("Made for your account")
                                .font(Typography.overline)
                                .foregroundStyle(Brand.inkSecondary)
                            Spacer()
                            Button {
                                Haptics.selection(enabled: haptics)
                                withAnimation(reduceMotion ? nil : Motion.standard) { page += 1 }
                            } label: {
                                Label("Shuffle", systemImage: "shuffle")
                                    .font(Typography.buttonSmall)
                                    .foregroundStyle(Brand.ink)
                            }
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Layout.Space.m), count: 4),
                                  spacing: Layout.Space.m) {
                            ForEach(variants, id: \.self) { n in
                                option(.pattern(n)) {
                                    PatternAvatar(style: .make(seed: seed, variant: n), size: 64)
                                }
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                            }
                        }
                        .id(page)
                    }

                    Text(photo == nil
                         ? "Patterns are made from your account’s address, in the shapes of the Pulse mark. Your picture shows only in Pulse."
                         : "Your Polymarket photo comes from your public Polymarket profile. Your choice here shows only in Pulse.")
                        .font(Typography.caption)
                        .foregroundStyle(Brand.inkSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Layout.gutter)
            }
            .background(Brand.canvas.ignoresSafeArea())
            .navigationTitle("Your picture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.foregroundStyle(Brand.ink)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        environment.settings.setAvatarChoice(selection, for: seed)
                        Haptics.success(enabled: haptics)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Brand.ink)
                }
            }
        }
        .onAppear {
            selection = environment.settings.avatarChoice(for: seed, hasPhoto: photo != nil)
            if case .pattern(let n) = selection { page = n / Self.perPage }
        }
    }

    private var variants: [Int] {
        Array(page * Self.perPage ..< (page + 1) * Self.perPage)
    }

    private func option<Content: View>(_ choice: AvatarChoice, @ViewBuilder content: () -> Content) -> some View {
        let selected = choice == selection
        return Button {
            guard !selected else { return }
            Haptics.selection(enabled: haptics)
            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7)) { selection = choice }
        } label: {
            content()
                .padding(4)
                .overlay(Circle().strokeBorder(selected ? Brand.ink : .clear, lineWidth: 2))
                .scaleEffect(selected ? 1.04 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(choice == .photo ? "Polymarket photo" : "Pattern")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
