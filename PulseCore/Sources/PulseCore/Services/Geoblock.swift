import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Whether Polymarket accepts orders from where this phone is.
///
/// Polymarket publishes the check at `GET https://polymarket.com/api/geoblock`
/// and refuses orders from blocked regions. Pulse asks first, so people in
/// those regions are told before they build an order, and can still browse,
/// withdraw and redeem.
public struct RegionStatus: Codable, Sendable, Equatable {
    public let blocked: Bool
    public let country: String?
    public let region: String?

    public init(blocked: Bool, country: String?, region: String?) {
        self.blocked = blocked
        self.country = country
        self.region = region
    }

    /// "the United States", "your region", for the notice.
    public var placeName: String {
        guard let code = country?.uppercased(), code.count == 2 else { return "your region" }
        let name = Locale(identifier: "en_US").localizedString(forRegionCode: code) ?? code
        return code == "US" || code == "GB" || code == "NL" ? "the \(name)" : name
    }

    #if PERPS
    /// Perps have their own list, longer than the one for prediction
    /// markets: https://docs.polymarket.com/perps/faq. The occupied regions
    /// of Ukraine are on both.
    public var blocksPerps: Bool {
        blocked || ["US", "CA", "CU", "IR", "KP", "SY"].contains(country?.uppercased() ?? "")
            || (country?.uppercased() == "UA" && ["43", "14", "09", "40"].contains(region ?? ""))
    }

    public var perpsNotice: String {
        "Polymarket doesn’t offer perps in \(placeName). You can still watch prices and close positions."
    }
    #endif

    public var notice: String {
        "Polymarket doesn’t accept orders from \(placeName). You can still browse markets, withdraw and redeem."
    }
}

public enum Geoblock {
    public static let url = URL(string: "https://polymarket.com/api/geoblock")!

    public static func check(session: URLSession = .shared) async throws -> RegionStatus {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 else {
            throw APIError.http(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: nil)
        }
        return try JSONDecoder().decode(RegionStatus.self, from: data)
    }
}
