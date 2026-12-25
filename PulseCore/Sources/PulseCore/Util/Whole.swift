import Foundation

public extension BinaryFloatingPoint {
    /// The nearest whole number, for showing on screen.
    ///
    /// `Int(x)` stops the whole app when `x` isn't a number or doesn't fit,
    /// so one odd figure from a server would close it. This gives 0 for "not
    /// a number" and stops at nine thousand trillion either way, which leaves
    /// room to add to it.
    var whole: Int {
        guard !isNaN else { return 0 }
        return Int(min(max(Double(self).rounded(), -9e15), 9e15))
    }
}
