import SwiftUI

/// Draws its content in its own body, so whatever the content reads from
/// an `@Observable` model is tracked here and redraws only this, not the
/// view that contains it.
///
/// A screen that reads a live price in its own body redraws all of itself,
/// its navigation bar included, on every tick; glass toolbar buttons then
/// visibly jitter. Wrapping the parts that read fast-changing values keeps
/// the rest still.
struct Observing<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
}
