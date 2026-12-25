import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Shared caching for market data and artwork.
///
/// `URLSession.shared` carries a 512 KB memory / 10 MB disk cache by default,
/// which a feed of market artwork evicts almost immediately — scrolling back
/// up re-downloads every image. Market data has the same problem in reverse:
/// switching tabs refetches lists that changed by nothing.
///
/// Both are fixed by one properly sized cache plus honest per-request
/// policies. Nothing here caches anything a trader acts on: prices, books and
/// positions always go to the network.
public enum NetworkCache {

    /// 32 MB memory, 256 MB disk. Artwork dominates, and decoded pictures
    /// are already kept in memory by `ImagePipeline`, so holding their files
    /// there too would only bring the app closer to being closed by iOS.
    public static let shared: URLCache = {
        URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 256 * 1024 * 1024,
            diskPath: "pulse.network"
        )
    }()

    /// URL protocols put in front of the network, for debug tooling (the
    /// app's stress and offline modes). Set before `session` is first used;
    /// empty in every shipping build.
    nonisolated(unsafe) public static var interceptors: [AnyClass] = []

    /// The session every service and the image pipeline use.
    public static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        if !interceptors.isEmpty {
            configuration.protocolClasses = interceptors + (configuration.protocolClasses ?? [])
        }
        configuration.urlCache = shared
        configuration.requestCachePolicy = .useProtocolCachePolicy
        // A market list is worth waiting a few seconds for; a stuck request
        // is not. The resource timeout bounds retries as well as the request.
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        #if !canImport(FoundationNetworking)
        // Fail fast rather than hang when offline; the UI has an offline
        // state and a retry. Not settable on corelibs-foundation.
        configuration.waitsForConnectivity = false
        #endif
        // More than a handful of parallel requests to one host buys nothing
        // and makes rate limiting likelier.
        configuration.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: configuration)
    }()

    /// The session for signed requests: orders, balances, positions with
    /// credentials, and relay calls. No cache, no cookies, nothing written to
    /// disk, so an account's private data never lands in the shared cache.
    public static let privateSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        if !interceptors.isEmpty {
            configuration.protocolClasses = interceptors + (configuration.protocolClasses ?? [])
        }
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        #if !canImport(FoundationNetworking)
        configuration.waitsForConnectivity = false
        #endif
        return URLSession(configuration: configuration)
    }()

    /// Installs the cache on `URLSession.shared` too.
    ///
    /// SwiftUI's `AsyncImage` always uses the shared session and offers no
    /// way to pass another, so artwork only benefits if the shared cache
    /// itself is replaced. Call once at launch.
    public static func installSharedCache() {
        URLCache.shared = shared
    }

    /// How fresh a given kind of response has to be.
    public enum Freshness: Sendable {
        /// Prices, books, positions, orders. Never served from cache.
        case live
        /// Market lists and metadata. A few seconds of reuse makes tab
        /// switching instant without showing anything meaningfully stale.
        case list
        /// Descriptions, rules, tags — effectively static for a session.
        case reference

        var policy: URLRequest.CachePolicy {
            switch self {
            case .live: .reloadIgnoringLocalCacheData
            case .list, .reference: .useProtocolCachePolicy
            }
        }
    }
}
