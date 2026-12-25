import Foundation

// MARK: - Lenient scalar decoding
//
// Polymarket's Gamma API is inconsistent about whether a numeric field arrives
// as a JSON number or a JSON string. Verified against live responses on
// 2026-11-27: `event.liquidity` is a number while `market.liquidity` is the
// string "19722.914"; `market.volumeNum` is a number while `market.volume` is a
// string. Rather than guess per field, every numeric field we read goes through
// these helpers.

/// A `Double` that decodes from a JSON number, a JSON string, or a JSON bool.
/// Decodes to `nil` rather than throwing when the value is absent or unparseable,
/// so one malformed field never discards an otherwise good market.
public struct LenientDouble: Codable, Hashable, Sendable {
    public let value: Double?

    public init(_ value: Double?) { self.value = value }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { value = nil; return }
        if let d = try? c.decode(Double.self) { value = d.isFinite ? d : nil; return }
        // "NaN" and "inf" parse as doubles, and no price is either.
        if let s = try? c.decode(String.self) { value = Double(s).flatMap { $0.isFinite ? $0 : nil }; return }
        if let i = try? c.decode(Int.self) { value = Double(i); return }
        value = nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let value { try c.encode(value) } else { try c.encodeNil() }
    }
}

/// An `Int` that decodes from a JSON number or string.
public struct LenientInt: Codable, Hashable, Sendable {
    public let value: Int?

    public init(_ value: Int?) { self.value = value }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { value = nil; return }
        if let i = try? c.decode(Int.self) { value = i; return }
        // `Int(d)` stops the app when `d` is too large or not a number.
        if let d = try? c.decode(Double.self) { value = Int(exactly: d.rounded(.towardZero)); return }
        if let s = try? c.decode(String.self) {
            value = Int(s) ?? Double(s).flatMap { Int(exactly: $0.rounded(.towardZero)) }
            return
        }
        value = nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let value { try c.encode(value) } else { try c.encodeNil() }
    }
}

/// A `Bool` that decodes from a JSON bool, string, or number.
public struct LenientBool: Codable, Hashable, Sendable {
    public let value: Bool?

    public init(_ value: Bool?) { self.value = value }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { value = nil; return }
        if let b = try? c.decode(Bool.self) { value = b; return }
        if let s = try? c.decode(String.self) {
            switch s.lowercased() {
            case "true", "1", "yes": value = true
            case "false", "0", "no": value = false
            default: value = nil
            }
            return
        }
        if let i = try? c.decode(Int.self) { value = i != 0; return }
        value = nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let value { try c.encode(value) } else { try c.encodeNil() }
    }
}

/// A `[String]` that decodes either from a real JSON array **or** from a string
/// containing JSON, which is how Gamma returns `outcomes`, `outcomePrices` and
/// `clobTokenIds`:
///
/// ```json
/// "outcomes": "[\"Yes\", \"No\"]"
/// ```
public struct JSONStringArray: Codable, Hashable, Sendable {
    public let values: [String]

    public init(_ values: [String]) { self.values = values }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { values = []; return }

        // Real array of strings.
        if let arr = try? c.decode([String].self) { values = arr; return }

        // Real array of numbers (outcomePrices occasionally arrives this way).
        if let arr = try? c.decode([Double].self) {
            values = arr.map { Self.trimmedNumber($0) }
            return
        }

        // JSON encoded inside a string.
        if let raw = try? c.decode(String.self) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { values = []; return }
            if let data = trimmed.data(using: .utf8) {
                if let arr = try? JSONDecoder().decode([String].self, from: data) {
                    values = arr; return
                }
                if let arr = try? JSONDecoder().decode([Double].self, from: data) {
                    values = arr.map { Self.trimmedNumber($0) }; return
                }
            }
            values = []
            return
        }
        values = []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(values)
    }

    /// Formats a double without a trailing `.0`, so round-tripping a price
    /// string like "0.5" does not become "0.5000000000000001".
    private static func trimmedNumber(_ d: Double) -> String {
        if d == d.rounded(), abs(d) < 1e15 { return String(Int(d)) }
        return String(d)
    }

    public var doubles: [Double] { values.compactMap(Double.init) }
}

// MARK: - Dates

/// A value guarded by a lock. Used for the shared `DateFormatter`s below:
/// `DateFormatter` is not `Sendable`, and on Linux corelibs-foundation makes no
/// thread-safety promise even for read-only use, so every access is serialised.
/// The lock is held only for the duration of one parse, which is cheap relative
/// to the allocation a per-call formatter would cost.
final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) { self.value = value }

    func withLock<R>(_ body: (inout Value) throws -> R) rethrows -> R {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}

public enum PolyDate {
    /// Polymarket mixes ISO-8601 with and without fractional seconds, and
    /// sometimes sends a bare `yyyy-MM-dd` (e.g. `market.endDateIso`) or a
    /// Postgres timestamp (e.g. `tag.publishedAt`). Tries each in turn.
    public static func parse(_ string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        // Nearly every date is "2026-12-25T12:00:00Z". Sorting and filtering
        // a feed reads hundreds, and a formatter takes far longer than this.
        if let d = plainUTC(string) { return d }
        if let d = isoFractional.withLock({ $0.date(from: string) }) { return d }
        if let d = isoPlain.withLock({ $0.date(from: string) }) { return d }
        if let d = dayOnly.withLock({ $0.date(from: string) }) { return d }
        if let d = postgres.withLock({ $0.date(from: string) }) { return d }
        return nil
    }

    /// Reads "yyyy-MM-ddTHH:mm:ssZ", with or without fractions of a second.
    /// Anything else is nil, and left to the formatters.
    static func plainUTC(_ string: String) -> Date? {
        let b = Array(string.utf8)
        guard b.count >= 20, b.count <= 30, b[4] == 45, b[7] == 45, b[10] == 84,
              b[13] == 58, b[16] == 58, b[b.count - 1] == 90 else { return nil }
        func number(_ from: Int, _ length: Int) -> Int? {
            var value = 0
            for i in from..<(from + length) {
                guard b[i] >= 48, b[i] <= 57 else { return nil }
                value = value * 10 + Int(b[i] - 48)
            }
            return value
        }
        guard let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
              let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2),
              year >= 1970, (1...12).contains(month), hour < 24, minute < 60, second < 60 else { return nil }
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard day >= 1, day <= lengths[month - 1] else { return nil }

        var fraction = 0.0
        if b.count > 20 {
            guard b[19] == 46, b.count > 21, let digits = number(20, b.count - 21) else { return nil }
            fraction = Double(digits) / pow(10, Double(b.count - 21))
        }
        let past = year - 1
        let days = past * 365 + past / 4 - past / 100 + past / 400 - 719_162
            + lengths.prefix(month - 1).reduce(0, +) + day - 1
        return Date(timeIntervalSince1970: Double(days * 86_400 + hour * 3600 + minute * 60 + second) + fraction)
    }

    private static let isoFractional = Locked<ISO8601DateFormatter>({
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }())

    private static let isoPlain = Locked<ISO8601DateFormatter>({
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }())

    private static let dayOnly = Locked<DateFormatter>({
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .iso8601)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }())

    private static let postgres = Locked<DateFormatter>({
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .iso8601)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSZ"
        return f
    }())
}
