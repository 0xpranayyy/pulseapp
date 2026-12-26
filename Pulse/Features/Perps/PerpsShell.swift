#if PERPS
import SwiftUI
import PulseCore

/// A perps market, by its number.
struct PerpRoute: Identifiable, Hashable { let id: Int }

/// Perps around the whole app: positions are followed on every screen, a
/// position can be managed from anywhere, and one close to a forced close
/// says so on top.
struct PerpsShell: ViewModifier {
    let chrome: AppChrome

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase

    /// Starts the follower again for a new account or a return to the app.
    private struct FollowKey: Hashable {
        let address: String?
        let isActive: Bool
    }

    func body(content: Content) -> some View {
        content
            .task(id: FollowKey(address: environment.session.address, isActive: scenePhase == .active)) {
                guard scenePhase == .active else { return }
                await environment.perpsAccount.follow()
            }
            .sheet(item: Binding(get: { chrome.perp.map(PerpRoute.init) }, set: { chrome.perp = $0?.id })) { route in
                PerpPositionView(id: route.id)
            }
            .overlay(alignment: .top) {
                if let alarm = environment.perpsAccount.alarm, chrome.perp == nil {
                    PerpAlarm(position: alarm) {
                        chrome.perp = alarm.id
                        environment.perpsAccount.alarm = nil
                    } dismiss: {
                        environment.perpsAccount.alarm = nil
                    }
                    .padding(.top, Layout.Space.xs)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(Motion.standard, value: environment.perpsAccount.alarm?.id)
    }
}
#endif
