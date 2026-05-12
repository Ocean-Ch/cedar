import Foundation

enum RecurrenceFrequency: String, CaseIterable, Codable, Equatable {
    case daily, weekly, monthly, yearly

    var label: String {
        switch self {
        case .daily:   "Daily"
        case .weekly:  "Weekly"
        case .monthly: "Monthly"
        case .yearly:  "Yearly"
        }
    }
}

enum RecurrenceEnd: Equatable {
    case never
    case on(Date)
}

/// Tiny iCalendar-ish codec for `Transaction.recurrenceRule`. Stored on disk as
/// e.g. `FREQ=WEEKLY` or `FREQ=MONTHLY;UNTIL=2027-05-12`. Keeping the format
/// human-readable means the database stays inspectable without a parser.
enum RecurrenceRule {

    private static func makeUntilFormatter() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f
    }

    static func encode(frequency: RecurrenceFrequency, end: RecurrenceEnd) -> String {
        var parts = ["FREQ=\(frequency.rawValue.uppercased())"]
        if case .on(let date) = end {
            parts.append("UNTIL=\(makeUntilFormatter().string(from: date))")
        }
        return parts.joined(separator: ";")
    }

    /// Parses a stored rule string. Returns nil if the FREQ component is
    /// missing or malformed — callers should treat that as "no recurrence."
    static func decode(_ rule: String) -> (frequency: RecurrenceFrequency, end: RecurrenceEnd)? {
        var frequency: RecurrenceFrequency?
        var end: RecurrenceEnd = .never

        for component in rule.split(separator: ";") {
            let pair = component.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            let key = String(pair[0]).uppercased()
            let value = String(pair[1])

            switch key {
            case "FREQ":
                frequency = RecurrenceFrequency(rawValue: value.lowercased())
            case "UNTIL":
                if let date = makeUntilFormatter().date(from: value) {
                    end = .on(date)
                }
            default:
                continue
            }
        }

        guard let frequency else { return nil }
        return (frequency, end)
    }
}
