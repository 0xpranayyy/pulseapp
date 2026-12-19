import SwiftUI
import UIKit

/// Small, meaningful motion for the system tab bar's icons.
///
/// SwiftUI's `Tab` labels drop symbol effects, so this reaches the bar's
/// own image views through UIKit and plays one effect on the icon that was
/// tapped:
///
/// * Home, the Pulse mark, beats twice: a lub-dub.
/// * Portfolio's briefcase bounces down, like setting it down.
/// * Activity's clock turns its hands.
/// * Search's magnifier wiggles, looking around.
/// * Live's waves light up from the middle outward, broadcasting.
///
/// Once, as the opening clears, the icons rise in a soft wave from left to
/// right. Nothing plays with Reduce Motion on. The bar is the system's own,
/// so if its layout ever changes and the icons can't be told apart, this
/// simply does nothing.
@MainActor
enum TabBarMotion {
    /// Plays the tapped tab's effect.
    static func play(_ tab: AppTab) {
        guard !UIAccessibility.isReduceMotionEnabled,
              let index = AppTab.allCases.firstIndex(of: tab) else { return }
        // After this run loop turn, once the bar has drawn its new selection.
        DispatchQueue.main.async {
            guard let columns = iconColumns(), columns.indices.contains(index) else { return }
            for view in columns[index] { animate(view, as: tab) }
        }
    }

    /// The opening's wave: each icon lifts a little, one after the other.
    static func wave() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        DispatchQueue.main.async {
            guard let columns = iconColumns() else { return }
            for (index, views) in columns.enumerated() {
                for view in views { lift(view, delay: 0.06 * Double(index)) }
            }
        }
    }

    // MARK: Effects

    private static func animate(_ view: UIImageView, as tab: AppTab) {
        switch tab {
        case .home: beat(view)
        case .portfolio:
            view.addSymbolEffect(.bounce.down.byLayer, options: .nonRepeating.speed(1.25))
        case .activity:
            view.addSymbolEffect(.rotate.byLayer, options: .nonRepeating.speed(1.6))
        case .explore:
            view.addSymbolEffect(.wiggle.left.byLayer, options: .nonRepeating.speed(1.3))
        case .live:
            view.addSymbolEffect(.variableColor.iterative, options: .nonRepeating.speed(1.4))
        }
    }

    /// Two quick swells, the second smaller: the mark's heartbeat. The mark
    /// is an image, not a symbol, so this is a plain layer animation.
    private static func beat(_ view: UIImageView) {
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = [1, 1.16, 0.97, 1.09, 1]
        scale.keyTimes = [0, 0.18, 0.38, 0.55, 1]
        scale.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 4)
        scale.duration = 0.62
        view.layer.add(scale, forKey: "pulse.beat")
    }

    /// A small rise and settle, for the opening's wave.
    private static func lift(_ view: UIImageView, delay: Double) {
        let rise = CASpringAnimation(keyPath: "transform.translation.y")
        rise.fromValue = 5
        rise.toValue = 0
        rise.mass = 1
        rise.stiffness = 260
        rise.damping = 14
        rise.duration = rise.settlingDuration
        rise.beginTime = CACurrentMediaTime() + delay
        rise.fillMode = .backwards
        view.layer.add(rise, forKey: "pulse.lift")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.35
        fade.toValue = 1
        fade.duration = 0.32
        fade.beginTime = rise.beginTime
        fade.fillMode = .backwards
        view.layer.add(fade, forKey: "pulse.fade")
    }

    // MARK: Finding the icons

    /// The bar's icon image views, grouped into one column per tab, left to
    /// right. A selected tab can draw its icon twice (once in the glass
    /// lens), so a column can hold more than one view. Nil unless exactly
    /// one column per tab is found.
    private static func iconColumns() -> [[UIImageView]]? {
        guard let bar = tabBar() else { return nil }
        var icons: [(x: CGFloat, view: UIImageView)] = []
        collect(in: bar) { view in
            guard view.image != nil, !view.isHidden, view.alpha > 0.01, view.window != nil else { return }
            let size = view.bounds.size
            guard (12...48).contains(size.width), (12...48).contains(size.height) else { return }
            let center = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: bar)
            guard bar.bounds.contains(center) else { return }
            icons.append((center.x, view))
        }
        let sorted = icons.sorted { $0.x < $1.x }
        var columns: [(x: CGFloat, views: [UIImageView])] = []
        for icon in sorted {
            if let last = columns.last, abs(last.x - icon.x) < 18 {
                columns[columns.count - 1].views.append(icon.view)
            } else {
                columns.append((icon.x, [icon.view]))
            }
        }
        guard columns.count == AppTab.allCases.count else { return nil }
        return columns.map(\.views)
    }

    private static func tabBar() -> UITabBar? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        for window in windows where window.isKeyWindow {
            if let bar = first(UITabBar.self, in: window) { return bar }
        }
        return nil
    }

    private static func first<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let match = view as? T, !match.isHidden { return match }
        for sub in view.subviews {
            if let match = first(type, in: sub) { return match }
        }
        return nil
    }

    private static func collect(in view: UIView, _ visit: (UIImageView) -> Void) {
        if let image = view as? UIImageView { visit(image) }
        for sub in view.subviews { collect(in: sub, visit) }
    }
}
