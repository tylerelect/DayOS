import Foundation
import Testing
import DayCore

@Test func movingReminderDuePreservesWallTimeAndFloatingDates() throws {
    let zone = try #require(TimeZone(identifier: "America/Detroit"))
    let original = DateComponents(calendar: .init(identifier: .gregorian), timeZone: zone, year: 2026, month: 12, day: 3, hour: 11, minute: 45)
    let result = try #require(try ReminderDue.moving(original, to: "2027-03-14"))
    #expect(try ReminderDue.day(result) == "2027-03-14")
    #expect(result.hour == 11 && result.minute == 45 && result.timeZone == zone)
    #expect(try ReminderDue.moving(nil, to: "2027-03-14")?.hour == nil)
    #expect(try ReminderDue.moving(original, to: "") == nil)
    #expect(throws: ReminderDue.DateError.self) { try ReminderDue.moving(original, to: "2027-02-30") }
}

@Test func reminderDueRejectsInvalidCivilDates() throws {
    for (month, day) in [(2, 29), (2, 30), (4, 31)] {
        let value = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2027, month: month, day: day)
        #expect(throws: ReminderDue.DateError.self) { try ReminderDue.day(value) }
    }
    let leapDay = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2028, month: 2, day: 29)
    #expect(try ReminderDue.day(leapDay) == "2028-02-29")
}

@Test func reminderSnoozeDelaysFollowUpWithoutChangingSchedule() throws {
    var task = Record(kind: "task", title: "Review", due: "2026-12-03")
    task.reminderSnoozedUntil = "2026-12-05T10:00:00Z"
    let followUp = try #require(PlannerDates.followUp(task))
    #expect(followUp == PlannerDates.instant(task.reminderSnoozedUntil!))
    #expect(task.due == "2026-12-03" && task.start.isEmpty)

    task.reminderSnoozedUntil = "2026-12-02T10:00:00Z"
    #expect(PlannerDates.followUp(task) == PlannerDates.instant(task.reminderSnoozedUntil!))
    #expect(PlannerDates.followUp(task) != followUp)
}
