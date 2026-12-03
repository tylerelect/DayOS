import Foundation

/// A DayOS task deadline is a civil date. Keep the reminder's wall time and zone when moving it.
public enum ReminderDue {
    public enum DateError: LocalizedError {
        case unsupported
        public var errorDescription: String? { "This reminder date cannot be represented as a DayOS deadline." }
    }

    public static func day(_ value: DateComponents?) throws -> String {
        guard let value else { return "" }
        guard value.calendar?.identifier == nil || value.calendar?.identifier == .gregorian || value.calendar?.identifier == .iso8601,
              let year = value.year, let month = value.month, let day = value.day,
              validCivilDate(year: year, month: month, day: day) else { throw DateError.unsupported }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static func validCivilDate(year: Int, month: Int, day: Int) -> Bool {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        var components = DateComponents()
        components.year = year; components.month = month; components.day = day
        guard let date = calendar.date(from: components) else { return false }
        let normalized = calendar.dateComponents([.year, .month, .day], from: date)
        return normalized.year == year && normalized.month == month && normalized.day == day
    }

    public static func moving(_ old: DateComponents?, to value: String) throws -> DateComponents? {
        guard !value.isEmpty else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = PlannerDates.calendarInstant(value, calendar: calendar),
              PlannerDates.dayKey(date, calendar: calendar) == value else { throw DateError.unsupported }
        let civil = calendar.dateComponents([.year, .month, .day], from: date)
        var result = old ?? DateComponents(calendar: Calendar(identifier: .gregorian))
        result.year = civil.year
        result.month = civil.month
        result.day = civil.day
        return result
    }
}
