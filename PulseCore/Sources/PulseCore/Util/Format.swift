import Foundation

/// Display formatting.
///
/// Centralised so money, probabilities and times read identically everywhere.
/// Formatters are cached: constructing a `NumberFormatter` per row is a
/// measurable cost in a scrolling list.
public enum Format {

    // MARK: Currency

    /// `$1,234.56`. Exact cents — used wherever the figure is the user's own
    /// money and rounding would be misleading.
    public static func currency(_ value: Double, showSign: Bool = false) -> String {
        let formatted = currencyFormatter.string(from: NSNumber(value: abs(value)))
            ?? String(format: "$%.2f", abs(value))
        if showSign && value != 0 {
            return (value > 0 ? "+" : "−") + formatted
        }
        return value < 0 ? "−" + formatted : formatted
    }

    /// `$1.2M`, `$24.5K`. For volume and liquidity, where magnitude matters
    /// more than precision and the exact figure would be noise.
    public static func compactCurrency(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let magnitude = abs(value)
        let sign = value < 0 ? "−" : ""

        switch magnitude {
        case 1_000_000_000...:
            return "\(sign)$\(trim(magnitude / 1_000_000_000))B"
        case 1_000_000...:
            return "\(sign)$\(trim(magnitude / 1_000_000))M"
        case 1_000...:
            return "\(sign)$\(trim(magnitude / 1_000))K"
        default:
            return "\(sign)$\(Int(magnitude.rounded()))"
        }
    }

    /// A combo's "x": "2.47x", "38.1x", "1,240x".
    public static func multiplier(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "0x" }
        switch value {
        case ..<10: return String(format: "%.2fx", value)
        case ..<100: return String(format: "%.1fx", value)
        case ..<100_000: return "\(grouped(value))x"
        default: return "\(compactCurrency(value).dropFirst())x"
        }
    }

    /// A return on what was paid: "+364%", "−12%".
    public static func returnRate(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        let percent = (value * 100).rounded()
        return "\(percent < 0 ? "−" : "+")\(grouped(abs(percent)))%"
    }

    private static func grouped(_ value: Double) -> String {
        var digits = String(Int(min(value.rounded(), 9e15))), out = ""
        while digits.count > 3 {
            out = "," + digits.suffix(3) + out
            digits.removeLast(3)
        }
        return digits + out
    }

    /// One decimal unless it would be `.0`.
    private static func trim(_ value: Double) -> String {
        value >= 100 || value == value.rounded()
            ? String(Int(value.rounded()))
            : String(format: "%.1f", value)
    }

    // MARK: Probability

    /// `67%`. The standard way a market price is shown.
    public static func probability(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let percent = value * 100
        // Never round a live market to a flat 0% or 100%: those are
        // resolution values, and showing them on an open market is wrong.
        if percent > 0, percent < 1 { return "<1%" }
        if percent < 100, percent > 99 { return ">99%" }
        return "\(Int(percent.rounded()))%"
    }

    /// The other side of a two-sided line (Nuggets to Lakers, Under to
    /// Over), rounded from the same figure so the pair always adds up to
    /// 100%: 34.5% shows as 35% and 65%, never 35% and 66%.
    public static func complementProbability(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let percent = value * 100
        if percent > 99, percent < 100 { return "<1%" }
        if percent > 0, percent < 1 { return ">99%" }
        return "\(100 - Int(percent.rounded()))%"
    }

    /// `67.3%` where a single point matters, as on the trade sheet.
    public static func preciseProbability(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.1f%%", value * 100)
    }

    /// What a winning share pays back per dollar staked: a 27¢ share pays
    /// $1, so "3.70x". Two decimals under 10x, one under 100x, none above.
    public static func payout(_ probability: Double?) -> String {
        guard let p = probability, p.isFinite, p > 0, p < 1 else { return "—" }
        let multiple = 1 / p
        switch multiple {
        case ..<10: return String(format: "%.2fx", multiple)
        case ..<100: return String(format: "%.1fx", multiple)
        default: return String(format: "%.0fx", min(multiple, 999))
        }
    }

    /// The ticket must distinguish every supported tick, down to 0.01¢.
    public static func tradePrice(_ value: Double?) -> String {
        guard let value, value.isFinite, (0...1).contains(value) else { return "—" }
        let units = Int((value * 10_000).rounded())
        if units % 100 == 0 { return "\(units / 100)¢" }
        if units % 10 == 0 { return "\(units / 100).\(units % 100 / 10)¢" }
        return String(format: "%.2f¢", Double(units) / 100)
    }

    /// A raw market price in cents: `67¢`.
    public static func cents(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let raw = (value * 100).rounded()
        // 0¢ and 100¢ are resolution values: on an open market they would
        // contradict "<1%" and offer a trade that cannot win anything. The
        // first and last cent show their tenths instead, because 0.3¢
        // rounded to 1¢ is three times the real price.
        if value > 0, value < 1, value < 0.00995 || value > 0.99005 {
            if value < 0.00095 { return "<0.1¢" }
            if value > 0.99905 { return ">99.9¢" }
            return preciseCents(value)
        }
        return "\(Int(raw))¢"
    }

    /// A price on a book that ticks in tenths of a cent: `99.1¢`, `0.5¢`,
    /// and `83¢` when the tenth is zero. Order book rows use it so levels
    /// a tenth apart don't all read `99¢`.
    public static func preciseCents(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let tenths = (value * 1000).rounded()
        if tenths.truncatingRemainder(dividingBy: 10) == 0 { return "\(Int(tenths / 10))¢" }
        return String(format: "%.1f¢", tenths / 10)
    }

    /// `+4` / `−2` probability points. Deliberately *points*, not percent:
    /// a move from 50% to 54% is 4 points, not a 4% change.
    public static func probabilityChange(_ value: Double?) -> String {
        guard let value, value.isFinite, abs(value) >= 0.0001 else { return "—" }
        let points = value * 100
        let sign = points > 0 ? "+" : "−"
        return abs(points) < 1
            ? "\(sign)\(String(format: "%.1f", abs(points)))"
            : "\(sign)\(Int(abs(points).rounded()))"
    }

    /// `+12.4%` for returns on money.
    public static func percentChange(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let percent = value * 100
        let sign = percent > 0 ? "+" : (percent < 0 ? "−" : "")
        return "\(sign)\(String(format: "%.1f", abs(percent)))%"
    }

    // MARK: Shares

    /// Share counts: whole numbers when whole, two decimals otherwise.
    public static func shares(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        if value == value.rounded(), abs(value) < 1e9 {
            return sharesFormatter.string(from: NSNumber(value: value)) ?? String(Int(value))
        }
        return sharesFractionFormatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    /// Order book depth, short enough to line up in a column: `446`,
    /// `6.02`, `5.3K`, `240.7K`, `2.8M`.
    public static func compactShares(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let magnitude = abs(value)
        switch magnitude {
        case 999_950...:
            return "\(trimOne(value / 1_000_000))M"
        case 1_000...:
            return "\(trimOne(value / 1_000))K"
        default:
            return shares(value.rounded() == value || magnitude >= 100 ? value.rounded() : value)
        }
    }

    /// One decimal, dropped when it is zero: `5.3`, `240.7`, `12`.
    private static func trimOne(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }

    // MARK: Time

    /// `3d left`, `4h left`, `12m left`, `Closed`.
    public static func timeRemaining(until date: Date?, now: Date = Date()) -> String {
        guard let date else { return "—" }
        let interval = date.timeIntervalSince(now)
        guard interval > 0 else { return "Closed" }

        let minutes = Int(interval / 60)
        let hours = minutes / 60
        let days = hours / 24

        if days >= 365 { return "\(days / 365)y left" }
        if days >= 30 { return "\(days / 30)mo left" }
        if days >= 1 { return "\(days)d left" }
        if hours >= 1 { return "\(hours)h left" }
        if minutes >= 1 { return "\(minutes)m left" }
        return "Closing"
    }

    /// `2m ago`, `3h ago`, `Nov 14`.
    public static func relative(_ date: Date, now: Date = Date()) -> String {
        let interval = now.timeIntervalSince(date)
        if interval < 60 { return "Just now" }
        if interval < 3600 { return "\(Int(interval / 60))m ago" }
        if interval < 86_400 { return "\(Int(interval / 3600))h ago" }
        if interval < 604_800 { return "\(Int(interval / 86_400))d ago" }
        return mediumDate.string(from: date)
    }

    /// `14 Nov 2026`.
    public static func date(_ date: Date?) -> String {
        guard let date else { return "—" }
        return mediumDate.string(from: date)
    }

    /// `14 Nov, 16:30`.
    public static func dateTime(_ date: Date?) -> String {
        guard let date else { return "—" }
        return dateTimeFormatter.string(from: date)
    }

    // MARK: Cached formatters

    private static let currencyFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        // Pinned to en_US so the symbol is always "$". Polymarket settles in
        // USDC, and the device's locale deciding between "$", "US$" and
        // "1.234,56 $" makes the same balance look like different currencies
        // to different users.
        f.locale = Locale(identifier: "en_US")
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = 2
        return f
    }()

    private static let sharesFractionFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US_POSIX")
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }()

    private static let sharesFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()

    private static let mediumDate: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d MMM, HH:mm"
        return f
    }()
}
