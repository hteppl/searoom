import Foundation

/// When a check starts by itself.
enum Schedule {
    static let day = 24
    static let week = 168
    static let never = 0
    /// Hours between checks. From a day on, a check waits for the chosen hour.
    static let choices = [2, 4, 6, 12, day, week, never]

    /// The next moment for a check. It can be in the past if the Mac slept through it: then the check is due now.
    static func next(
        after last: Double?,
        every hours: Int,
        at hour: Int,
        now: Date,
        calendar: Calendar = .current
    ) -> Date? {
        if hours == never { return nil }
        guard let last else { return now }
        let done = Date(timeIntervalSince1970: last)
        if hours < day { return done.addingTimeInterval(Double(hours) * .hour) }
        // The first chosen hour after the last check, and for a week six days more.
        let time = DateComponents(hour: hour, minute: 0, second: 0)
        guard let slot = calendar.nextDate(after: done, matching: time, matchingPolicy: .nextTime) else { return nil }
        return hours < week ? slot : calendar.date(byAdding: .day, value: 6, to: slot)
    }

    static func isDue(
        now: Date,
        last: Double?,
        every hours: Int,
        at hour: Int,
        calendar: Calendar = .current
    ) -> Bool {
        guard let next = next(after: last, every: hours, at: hour, now: now, calendar: calendar) else { return false }
        // A clock that was set back must not switch the checks off.
        let isInFuture = last.map { $0 > now.timeIntervalSince1970 + 60 } ?? false
        return now >= next || isInFuture
    }
}
