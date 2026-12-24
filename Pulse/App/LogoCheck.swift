#if DEBUG
import SwiftUI
import PulseCore

/// Screenshot-only (`-PulseScreen logos`): real team logos at the sizes the
/// app draws them. Black ones must turn white in dark mode; flags, colours
/// and crests that already show must stay as they are.
struct LogoCheck: View {
    private static let base = "https://polymarket-upload.s3.us-east-2.amazonaws.com/"
    private static let vanishing: [(String, String)] = [
        ("mix52", "team_logos/esports/csgo/mix52-FYToR2AUO_B0.png"),
        ("Kraken", "team_logos/esports/cs2/cs-go_kraken_136317.png"),
        ("SPARX", "team_logos/csgo/sparx-139451.png"),
        ("X-CITY", "team_logos/esports/cs2/cs-go_x-city_137357.png"),
        ("Partizan", "team_logos/hbehfcl/partizan-6791.png")
    ]
    private static let unchanged: [(String, String)] = [
        ("England", "country-flags/eng.png"),
        ("Botafogo", "team_logos/bra3/botafogo-fc-pb.png"),
        ("Flamengo", "team_logos/cwc/cr-flamengo.png")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.l) {
            section("White in dark mode", Self.vanishing)
            section("Never changed", Self.unchanged)
            Spacer()
        }
        .padding(Layout.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Brand.canvas)
    }

    private func section(_ title: String, _ logos: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            Text(title).font(Typography.captionMedium).foregroundStyle(Brand.inkTertiary)
            ForEach(logos, id: \.0) { name, path in
                HStack(spacing: Layout.Space.m) {
                    logo(path, 20)
                    logo(path, 30)
                    Text(name).font(Typography.body).foregroundStyle(Brand.ink)
                    Spacer()
                    logo(path, 30)
                        .padding(Layout.Space.s)
                        .background(Brand.card, in: .rect(cornerRadius: Layout.Radius.medium))
                }
            }
        }
    }

    private func logo(_ path: String, _ size: CGFloat) -> some View {
        RemoteImage(url: URL(string: Self.base + path), size: CGSize(width: size, height: size), contentMode: .fit) {
            Circle().fill(Brand.card)
        }
        .frame(width: size, height: size)
    }
}
#endif
