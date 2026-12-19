import SwiftUI

/// The market page grows out of the card or row that opened it, and shrinks
/// back into it — iOS's zoom navigation transition, which also makes the page
/// pull-down-to-close.
///
/// Each tab's `NavigationStack` gets `.marketZoomHost()` (outside the stack,
/// so pushed screens inherit it); every card and row marks itself with
/// `.marketZoomSource(id)`; the pushed page calls `.marketZoomDestination()`.
/// The same market can sit on a screen twice (a top story that is also
/// trending), or on two screens of one stack, so ids carry the card type and
/// the screen's scope (`.marketZoomScope`), each source records itself when
/// tapped, and the destination zooms from exactly the one touched.
/// Under Reduce Motion, or with no host, everything here does nothing and the
/// push is the standard one.
@MainActor @Observable
final class MarketZoom {
    fileprivate(set) var lastSource: String?
    fileprivate let namespace: Namespace.ID

    fileprivate init(namespace: Namespace.ID) { self.namespace = namespace }
}

private struct MarketZoomKey: EnvironmentKey {
    static let defaultValue: MarketZoom? = nil
}

private struct MarketZoomScopeKey: EnvironmentKey {
    static let defaultValue = ""
}

extension EnvironmentValues {
    var marketZoom: MarketZoom? {
        get { self[MarketZoomKey.self] }
        set { self[MarketZoomKey.self] = newValue }
    }

    fileprivate var marketZoomScope: String {
        get { self[MarketZoomScopeKey.self] }
        set { self[MarketZoomScopeKey.self] = newValue }
    }
}

private struct MarketZoomHost: ViewModifier {
    @Namespace private var namespace
    @State private var zoom: MarketZoom?

    func body(content: Content) -> some View {
        content
            .environment(\.marketZoom, zoom)
            .onAppear { if zoom == nil { zoom = MarketZoom(namespace: namespace) } }
    }
}

private struct MarketZoomSource: ViewModifier {
    let local: String
    @Environment(\.marketZoom) private var zoom
    @Environment(\.marketZoomScope) private var scope
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let id = "\(scope)/\(local)"
        if let zoom, !reduceMotion {
            content
                .matchedTransitionSource(id: id, in: zoom.namespace) { source in
                    source.clipShape(RoundedRectangle(cornerRadius: Layout.Radius.large, style: .continuous))
                }
                // Recorded alongside the card's own button, before the push
                // reads it.
                .simultaneousGesture(TapGesture().onEnded { zoom.lastSource = id })
        } else {
            content
        }
    }
}

private struct MarketZoomDestination: ViewModifier {
    let fallback: String
    @Environment(\.marketZoom) private var zoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let zoom, !reduceMotion {
            content.navigationTransition(.zoom(sourceID: zoom.lastSource ?? fallback, in: zoom.namespace))
        } else {
            content
        }
    }
}

extension View {
    /// Root of a screen that pushes market pages.
    func marketZoomHost() -> some View { modifier(MarketZoomHost()) }

    /// A card or row that opens a market. `id` must be unique on the screen
    /// for this occurrence within its screen; the card type and event id.
    func marketZoomSource(_ id: String) -> some View { modifier(MarketZoomSource(local: id)) }

    /// Names a screen pushed inside a tab's stack, so its cards' ids differ
    /// from the same cards on the screen beneath it.
    func marketZoomScope(_ scope: String) -> some View {
        environment(\.marketZoomScope, scope)
    }

    /// The pushed market page. `fallback` is used when nothing was tapped
    /// (a deep link, a screenshot route).
    func marketZoomDestination(fallback: String) -> some View {
        modifier(MarketZoomDestination(fallback: fallback))
    }
}
