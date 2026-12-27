import Foundation

/// Numbers, sizes and times as the interface shows them. Always in English, like all of its text.
enum Format {
    private static let english = Locale(identifier: "en_US")

    static func number(_ value: Int) -> String { value.formatted(.number.locale(english)) }

    /// For the menu bar, where every point counts: whole gigabytes from 10 GB up.
    static func short(_ bytes: Int) -> String {
        guard (10_000_000_000..<999_500_000_000).contains(bytes) else { return size(bytes) }
        return "\(Int((Double(bytes) / 1e9).rounded())) GB"
    }

    /// Decimal units, the same numbers Finder shows.
    static func size(_ bytes: Int) -> String {
        if bytes < 1_000_000 { return "\((bytes + 999) / 1000)\u{a0}KB" }
        let big = bytes >= 1_000_000_000
        let digits = big && bytes < 100_000_000_000 ? 1 : 0
        let value = Double(bytes) / (big ? 1e9 : 1e6)
        return value.formatted(.number.precision(.fractionLength(digits)).locale(english))
            + (big ? "\u{a0}GB" : "\u{a0}MB")
    }

    static func share(_ part: Int, of whole: Int) -> String {
        let percent = Double(part) / Double(max(whole, 1)) * 100
        return percent > 0 && percent < 1 ? "<1%" : "\(Int(percent.rounded()))%"
    }

    static func day(_ seconds: Double) -> String {
        guard seconds > 0 else { return "" }
        return Date(timeIntervalSince1970: seconds).formatted(
            .dateTime.day().month(.abbreviated).year().locale(english)
        )
    }

    /// "today, 12:05"
    static func moment(_ seconds: Double, now: Date = Date()) -> String {
        let date = Date(timeIntervalSince1970: seconds)
        let calendar = Calendar.current
        let daysAgo = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: now)
        ).day
        let name =
            switch daysAgo {
            case 0: "today"
            case 1: "yesterday"
            case -1: "tomorrow"
            default: day(seconds)
            }
        let time = calendar.dateComponents([.hour, .minute], from: date)
        return name + String(format: ", %02d:%02d", time.hour ?? 0, time.minute ?? 0)
    }

    /// "1 min 34 s". Seconds are left out from ten minutes up.
    static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        if hours > 0 { return "\(hours) h \(minutes) min" }
        if minutes == 0 { return "\(rest) s" }
        return "\(minutes) min" + (rest > 0 && minutes < 10 ? " \(rest) s" : "")
    }

    /// "5 minutes ago"
    static func age(_ seconds: Double, now: Date = Date()) -> String {
        func ago(_ count: Int, _ unit: String) -> String { "\(count) \(unit)\(count == 1 ? "" : "s") ago" }
        let minutes = Int(now.timeIntervalSince1970 - seconds) / 60
        switch minutes {
        case ..<1: return "just now"
        case ..<60: return ago(minutes, "minute")
        case ..<(48 * 60): return ago(minutes / 60, "hour")
        default: return ago(minutes / 1440, "day")
        }
    }
}
