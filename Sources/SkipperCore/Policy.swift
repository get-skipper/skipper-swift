import Foundation

/// `SKIPPER_STALE_DAYS` and `SKIPPER_MAX_QUARANTINE_DAYS`.
enum QuarantinePolicy {
    /// A positive whole number, or `nil` when unset or invalid.
    static func days(_ name: String, _ environment: Environment) -> Int? {
        guard let raw = environment.value(name) else { return nil }
        if let days = Int(raw), days > 0, raw.allSatisfy(\.isNumber) { return days }
        alert("\(name) must be a positive whole number; ignoring \"\(raw)\".")
        return nil
    }

    /// Whole UTC days since 1970.
    static func day(_ date: Date) -> Int { Int((date.timeIntervalSince1970 / 86400).rounded(.down)) }

    /// Warns about dates further ahead than `SKIPPER_MAX_QUARANTINE_DAYS`, or throws
    /// when `SKIPPER_MAX_QUARANTINE_FAIL` is `true`.
    static func checkMaxQuarantine(_ entries: [String: Date?], _ environment: Environment, now: Date = Date()) throws {
        guard let limit = days("SKIPPER_MAX_QUARANTINE_DAYS", environment) else { return }
        // The stored instant is midnight after the last disabled day.
        let tooLong = entries.filter { $0.value.map { day($0) - 1 - day(now) > limit } ?? false }.keys.sorted()
        if tooLong.isEmpty { return }
        let message =
            "\(tooLong.count) test(s) disabled for more than \(limit) days (SKIPPER_MAX_QUARANTINE_DAYS): "
            + tooLong.joined(separator: ", ")
        if environment.value("SKIPPER_MAX_QUARANTINE_FAIL") == "true" { throw SkipperError(message) }
        alert(message)
    }
}
