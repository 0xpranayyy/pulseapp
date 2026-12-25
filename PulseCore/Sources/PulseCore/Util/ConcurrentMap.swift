import Foundation

/// Runs `transform` on every item at once and returns the results in the
/// items' order.
///
/// Built on plain child `Task`s rather than a task group. TestFlight showed
/// a crash inside the runtime's `TaskGroup::offer` (a finished child
/// reporting to a group already torn down) on screens whose work SwiftUI
/// cancels on every tab switch; this path never touches a task group.
/// Cancelling the caller cancels every task.
///
/// **Return one value or a named type from `transform`, never a tuple.**
/// Optimised by Swift 6.4.2, an async closure that returns a tuple from both
/// sides of a `do`/`catch` hands back freed memory, and the app crashes on
/// first use of it. `Supporting/check_sources.py` refuses the shape.
public func concurrentMap<Item: Sendable, Result: Sendable>(
    _ items: [Item],
    _ transform: @escaping @Sendable (Item) async -> Result
) async -> [Result] {
    let tasks = items.map { item in Task { await transform(item) } }
    return await withTaskCancellationHandler {
        var results: [Result] = []
        results.reserveCapacity(tasks.count)
        for task in tasks { results.append(await task.value) }
        return results
    } onCancel: {
        for task in tasks { task.cancel() }
    }
}

public extension Array {
    /// The element at `index`, or nil when it's out of range.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
