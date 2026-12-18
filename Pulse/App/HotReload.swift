import SwiftUI

/// Hot reload in the Simulator, for development only.
///
/// With the free InjectionNext Mac app running, saving a `.swift` file
/// recompiles just that file and swaps the new code into the running app,
/// in about a second, without leaving the screen. See "Hot reload in the
/// Simulator" in the README for setup and for which edits need a rebuild.
///
/// Nothing here exists in Release builds or on devices: outside a Debug
/// Simulator build, `install()` does nothing and `HotReloadObserver` holds
/// nothing. The injection code itself is never linked into Pulse; it is
/// loaded at run time from the InjectionNext app on the Mac, if installed.
enum HotReload {
    #if DEBUG && targetEnvironment(simulator)
    /// Loads InjectionNext's client and starts counting reloads. Safe to
    /// call when the Mac app isn't installed: the load just fails.
    @MainActor static func install() {
        _ = HotReloadCounter.shared
    }
    #else
    @MainActor static func install() {}
    #endif
}

#if DEBUG && targetEnvironment(simulator)

/// Counts reloads. InjectionNext posts `INJECTION_BUNDLE_NOTIFICATION`
/// after it swaps new code in.
@MainActor
final class HotReloadCounter: ObservableObject {
    static let shared = HotReloadCounter()

    @Published private(set) var count = 0

    private init() {
        Self.loadInjectionClient()
        NotificationCenter.default.addObserver(
            forName: Notification.Name("INJECTION_BUNDLE_NOTIFICATION"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.count += 1 }
        }
    }

    /// The Simulator runs as a Mac process, so it can load the client
    /// bundle straight out of the Mac app. A bundle copied into the app by
    /// InjectionNext's `copy_bundle.sh` build phase is used first, if present.
    private static func loadInjectionClient() {
        guard NSClassFromString("InjectionClient") == nil else { return }
        let candidates = [
            Bundle.main.path(forResource: "iOSInjection", ofType: "bundle"),
            "/Applications/InjectionNext.app/Contents/Resources/iOSInjection.bundle",
        ]
        for path in candidates.compactMap({ $0 }) where Bundle(path: path)?.load() == true {
            return
        }
    }
}

/// Add to a screen to redraw it after every reload, keeping its `@State`:
///
///     @HotReloadObserver private var hotReload
///
/// SwiftUI only re-runs a view's `body` when something it depends on
/// changes. Injected code replaces `body`, but nothing has changed, so
/// without this the screen keeps showing the old layout until you leave
/// and come back.
/// On the main actor, like the counter it reads and the views that hold it.
@MainActor
@propertyWrapper
struct HotReloadObserver: DynamicProperty {
    @ObservedObject private var counter = HotReloadCounter.shared
    init() {}
    var wrappedValue: Int { counter.count }
}

#else

/// In Release and device builds this holds nothing and does nothing.
@propertyWrapper
struct HotReloadObserver: DynamicProperty {
    init() {}
    var wrappedValue: Int { 0 }
}

#endif
