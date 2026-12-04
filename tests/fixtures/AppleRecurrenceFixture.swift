#if !targetEnvironment(simulator)
#error("The EventKit fixture only runs on a dedicated synthetic iOS simulator.")
#endif

import DayCore
import EventKit
import SwiftUI

@main @MainActor
struct DayOSApp: App {
    @State private var report = "Running synthetic EventKit checks"
    var body: some Scene {
        WindowGroup { Text(report).padding().task { await run() } }
    }

    private func run() async {
        do {
            let apple = EKEventStore()
            guard try await apple.requestFullAccessToEvents() else { throw AppError(message: "Fixture calendar permission denied") }
            guard try await apple.requestFullAccessToReminders() else { throw AppError(message: "Fixture reminders permission denied") }
            guard let eventSource = apple.defaultCalendarForNewEvents?.source, eventSource.sourceType == .local,
                  let reminderSource = apple.defaultCalendarForNewReminders()?.source, reminderSource.sourceType == .local else {
                throw AppError(message: "Fixture requires local Apple calendars and lists")
            }
            let recurring = EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)
            let now = Date()
            let oldFields = ["Synthetic", "", now.ISO8601Format(), now.addingTimeInterval(3600).ISO8601Format(), "false", "0|1||"]
            let oldHash = Capture.stableID("copy", oldFields.map { "\($0.utf8.count):" + $0 }.joined())
            guard AppleCalendarExport.fingerprint(title: "Synthetic", notes: "", start: now, end: now.addingTimeInterval(3600), allDay: false, rules: [recurring]) == oldHash,
                  AppleCalendarExport.fingerprint(title: "Synthetic", notes: "", start: now, end: now.addingTimeInterval(3600), allDay: false,
                    rules: [EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: EKRecurrenceEnd(occurrenceCount: 3))]) != oldHash,
                  AppleCalendarExport.recurrenceRules("FREQ=DAILY;COUNT=3") == nil,
                  AppleCalendarExport.recurrenceRules("FREQ=YEARLY") == nil else {
                throw AppError(message: "Calendar recurrence fingerprint compatibility or unsupported-rule rejection failed")
            }
            let taskCopy = EKEvent(eventStore: apple)
            taskCopy.title = "Edited in Calendar"
            taskCopy.notes = "Updated notes"
            taskCopy.startDate = now
            taskCopy.endDate = now.addingTimeInterval(3600)
            let copyTask = Record(kind: "task", title: "Original", body: "Notes", due: "2030-01-02", start: now.ISO8601Format(), end: taskCopy.endDate.ISO8601Format())
            let desired = AppleCalendarExport.fingerprint(title: copyTask.title, notes: copyTask.body, start: now, end: taskCopy.endDate, allDay: false, rules: nil)
            let bridge = AppleCalendarExport()
            guard let importedCopy = bridge.importedCopy(taskCopy, into: copyTask, desired: desired),
                  importedCopy.title == taskCopy.title, importedCopy.body == taskCopy.notes,
                  importedCopy.due == copyTask.due, importedCopy.start == copyTask.start, importedCopy.end == copyTask.end else {
                throw AppError(message: "Calendar task copy did not preserve its deadline and schedule")
            }
            taskCopy.startDate = now.addingTimeInterval(900)
            guard bridge.importedCopy(taskCopy, into: copyTask, desired: desired) == nil else {
                throw AppError(message: "Changed Calendar task schedule must be reviewed")
            }
            let suffix = UUID().uuidString
            let dates = Calendar.current
            let tomorrow = dates.startOfDay(for: Date()).addingTimeInterval(36 * 3600)
            guard !apple.calendars(for: .event).contains(where: { $0.title == "DayOS" }),
                  !apple.calendars(for: .reminder).contains(where: { $0.title == "DayOS" }) else {
                throw AppError(message: "Fixture requires a fresh simulator without DayOS calendars or lists")
            }
            let eventList = EKCalendar(for: .event, eventStore: apple)
            eventList.title = "Synthetic calendar " + suffix
            eventList.source = eventSource
            try apple.saveCalendar(eventList, commit: true)
            defer { try? apple.removeCalendar(eventList, commit: true) }
            let copyList = EKCalendar(for: .event, eventStore: apple)
            copyList.title = "DayOS"
            copyList.source = eventSource
            try apple.saveCalendar(copyList, commit: true)
            defer { try? apple.removeCalendar(copyList, commit: true) }
            let reminderList = EKCalendar(for: .reminder, eventStore: apple)
            reminderList.title = "DayOS"
            reminderList.source = reminderSource
            try apple.saveCalendar(reminderList, commit: true)
            defer { try? apple.removeCalendar(reminderList, commit: true) }

            let event = EKEvent(eventStore: apple)
            event.calendar = eventList
            event.title = "Synthetic repeat " + suffix
            event.startDate = tomorrow
            event.endDate = tomorrow.addingTimeInterval(3600)
            event.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: EKRecurrenceEnd(occurrenceCount: 3)))
            try apple.save(event, span: .futureEvents)
            for (label, component, offset) in [("recent", Calendar.Component.day, -20), ("old", .day, -22), ("future", .month, 18), ("distant", .month, 25)] {
                let sample = EKEvent(eventStore: apple)
                sample.calendar = eventList
                sample.title = "Synthetic window \(label) " + suffix
                sample.startDate = dates.date(byAdding: component, value: offset, to: Date())!
                sample.endDate = sample.startDate.addingTimeInterval(3600)
                try apple.save(sample, span: .thisEvent)
            }
            let reminder = EKReminder(eventStore: apple)
            reminder.calendar = reminderList
            reminder.title = "Synthetic repeating reminder " + suffix
            reminder.dueDateComponents = dates.dateComponents([.year,.month,.day,.hour,.minute], from: tomorrow)
            reminder.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: EKRecurrenceEnd(occurrenceCount: 3)))
            try apple.save(reminder, commit: true)
            let missingReminder = EKReminder(eventStore: apple)
            missingReminder.calendar = reminderList
            missingReminder.title = "Synthetic missing reminder " + suffix
            missingReminder.dueDateComponents = dates.dateComponents([.year,.month,.day], from: tomorrow)
            try apple.save(missingReminder, commit: true)

            let app = try AppStore()
            guard app.endpoint.isEmpty else { throw AppError(message: "Fixture must be unpaired") }
            try await app.calendarImport.refresh(app)
            let windowTitles = Set(app.records.map(\.title))
            guard windowTitles.contains("Synthetic window recent " + suffix),
                  windowTitles.contains("Synthetic window future " + suffix),
                  !windowTitles.contains("Synthetic window old " + suffix),
                  !windowTitles.contains("Synthetic window distant " + suffix) else {
                throw AppError(message: "Calendar import window did not match 21 days and two years")
            }
            let imported = app.records.filter { $0.title == event.title }.sorted { $0.start < $1.start }
            guard imported.count == 3, imported[1].appleRecurringEvent == true else { throw AppError(message: "Expected three linked Calendar occurrences") }
            var edit = imported[1]
            edit.title = "Synthetic edited series " + suffix
            edit.appleFutureEvents = true
            app.originalCalendarWrites = true
            try app.persistEdit(edit)
            try await app.calendarImport.refresh(app)
            apple.reset()
            let predicate = apple.predicateForEvents(withStart: tomorrow.addingTimeInterval(-60),
                            end: tomorrow.addingTimeInterval(4 * 86400), calendars: [eventList])
            let titles = apple.events(matching: predicate).sorted { $0.startDate < $1.startDate }.map(\.title)
            guard titles == ["Synthetic repeat " + suffix, edit.title, edit.title],
                  app.records.first(where: { $0.id == edit.id })?.appleFutureEvents == nil else {
                throw AppError(message: "Calendar scope did not apply exactly to the selected and next occurrence")
            }

            app.setCalendarWrites(true)
            var calendarCopy = Record(kind: "event", title: "Synthetic approved Calendar copy " + suffix,
                                      start: tomorrow.ISO8601Format(), end: tomorrow.addingTimeInterval(3600).ISO8601Format())
            calendarCopy.appleApproved = true
            calendarCopy.appleTarget = "calendar"
            let calendarCopyID = calendarCopy.id
            let copyURL = URL(string: "dayos://event/\(calendarCopyID)")!
            try app.persistEdit(calendarCopy)
            await app.appleCalendar.refresh(store: app)
            var copyPredicate = apple.predicateForEvents(withStart: tomorrow.addingTimeInterval(-86400),
                end: tomorrow.addingTimeInterval(4 * 86400), calendars: [copyList])
            guard let appleCalendarCopy = apple.events(matching: copyPredicate).first(where: { $0.url == copyURL }) else {
                throw AppError(message: "Approved Calendar copy was not created")
            }
            let importedStart = dates.startOfDay(for: tomorrow.addingTimeInterval(86400))
            guard let importedEnd = dates.date(byAdding: .day, value: 1, to: importedStart) else {
                throw AppError(message: "Could not create the synthetic all-day range")
            }
            appleCalendarCopy.title = "Apple-edited Calendar copy " + suffix
            appleCalendarCopy.notes = "Apple copy notes " + suffix
            appleCalendarCopy.isAllDay = true
            appleCalendarCopy.startDate = importedStart
            appleCalendarCopy.endDate = importedEnd
            appleCalendarCopy.addAlarm(EKAlarm(absoluteDate: importedStart.addingTimeInterval(-3600)))
            try apple.save(appleCalendarCopy, span: .thisEvent)
            await app.appleCalendar.refresh(store: app)
            guard let importedCopy = app.records.first(where: { $0.id == calendarCopyID }),
                  importedCopy.title == appleCalendarCopy.title,
                  importedCopy.body == appleCalendarCopy.notes,
                  importedCopy.allDay == true,
                  importedCopy.start == PlannerDates.dayKey(importedStart),
                  importedCopy.end == PlannerDates.dayKey(importedEnd) else {
                let actual = app.records.first(where: { $0.id == calendarCopyID }).map {
                    "title=\($0.title.debugDescription), body=\($0.body.debugDescription), allDay=\(String(describing: $0.allDay)), start=\($0.start.debugDescription), end=\($0.end.debugDescription)"
                } ?? "record missing"
                throw AppError(message: "Apple Calendar copy edits were not imported without losing the all-day range; status=\(app.appleCalendar.status.debugDescription); expected title=\(appleCalendarCopy.title.debugDescription), start=\(PlannerDates.dayKey(importedStart)), end=\(PlannerDates.dayKey(importedEnd)); actual=\(actual)")
            }
            copyPredicate = apple.predicateForEvents(withStart: importedStart.addingTimeInterval(-86400),
                end: importedEnd.addingTimeInterval(86400), calendars: [copyList])
            guard let retainedCopy = apple.events(matching: copyPredicate).first(where: { $0.url == copyURL }),
                  retainedCopy.alarms?.count == 1 else {
                throw AppError(message: "Calendar copy import changed its DayOS link or Apple alarm")
            }

            var localConflict = importedCopy
            localConflict.title = "DayOS-edited Calendar copy " + suffix
            try app.persistEdit(localConflict)
            retainedCopy.notes = "Concurrent Apple edit " + suffix
            try apple.save(retainedCopy, span: .thisEvent)
            await app.appleCalendar.refresh(store: app)
            guard app.records.first(where: { $0.id == calendarCopyID })?.title == localConflict.title,
                  app.appleCalendar.status.contains("Calendar copy changed in Apple") else {
                throw AppError(message: "Concurrent Calendar copy edits were overwritten instead of retained for review")
            }

            try app.persistEdit(importedCopy)
            guard let currentCopy = apple.events(matching: copyPredicate).first(where: { $0.url == copyURL }) else {
                throw AppError(message: "Could not refetch the synthetic Calendar copy")
            }
            currentCopy.recurrenceRules = [EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: EKRecurrenceEnd(occurrenceCount: 3))]
            try apple.save(currentCopy, span: .futureEvents)
            await app.appleCalendar.refresh(store: app)
            guard app.records.first(where: { $0.id == calendarCopyID })?.recurrence == nil,
                  app.appleCalendar.status.contains("cannot be represented safely") else {
                throw AppError(message: "Unsupported Apple recurrence was imported or overwritten")
            }

            app.originalReminderSyncEnabled = true
            await app.appleReminders.setMode(.writer)
            await app.appleReminders.refresh(store: app, force: true)
            guard var task = app.records.first(where: { $0.title == reminder.title }), task.appleRecurringReminder == true else {
                throw AppError(message: "Recurring reminder did not import")
            }
            guard let missing = app.records.first(where: { $0.title == missingReminder.title }) else {
                throw AppError(message: "Missing-reminder fixture did not import")
            }
            try apple.remove(missingReminder, commit: true)
            await app.appleReminders.refresh(store: app, force: true)
            guard app.appleReminders.missingOriginals.contains(where: { $0.id == missing.id }),
                  app.appleReminders.status.contains("missing") else {
                throw AppError(message: "Missing Apple reminder was not surfaced for review")
            }
            try await app.appleReminders.confirmMissing(missing, store: app)
            let due = task.due
            task.done = true
            try app.persistEdit(task)
            await app.appleReminders.refresh(store: app, force: true)
            await app.appleReminders.refresh(store: app, force: true)
            guard app.records.contains(where: { $0.title == task.title && $0.done && $0.due == due }) else {
                throw AppError(message: "Completed reminder was not preserved")
            }
            guard let next = app.records.first(where: { $0.title == task.title && !$0.done && $0.due > due }) else {
                throw AppError(message: "EventKit fixture did not expose the next open reminder")
            }

            var bulkDeletion = next
            bulkDeletion.deleted = true
            bulkDeletion.appleDeleteRequested = true
            try app.persistEdit(bulkDeletion)
            await app.appleReminders.refresh(store: app, force: true)
            guard var confirmed = app.appleConflicts.first(where: { $0.id == next.id }),
                  confirmed.appleRecurringReminder == true,
                  confirmed.appleOriginalRemoved != true else {
                throw AppError(message: "Bulk removal must wait for separate series approval")
            }
            confirmed.appleDeleteSeries = true
            confirmed.appleResolution = "dayos"
            try app.persistEdit(confirmed)
            await app.appleReminders.refresh(store: app, force: true)
            guard app.state.allRecords.first(where: { $0.id == next.id })?.appleOriginalRemoved == true else {
                throw AppError(message: "Confirmed whole-series reminder removal did not finish")
            }
            let expectedTitle = task.title
            let reminderPredicate = apple.predicateForReminders(in: [reminderList])
            let remaining = await withCheckedContinuation { continuation in
                _ = apple.fetchReminders(matching: reminderPredicate) { @Sendable reminders in
                    continuation.resume(returning: reminders?.contains { $0.title == expectedTitle && !$0.isCompleted })
                }
            }
            guard remaining == false else {
                throw AppError(message: "An open occurrence remained after confirmed series removal")
            }

            let reminderCopyList = reminderList
            var copy = Record(kind: "task", title: "Synthetic approved copy " + suffix)
            copy.appleApproved = true
            copy.appleTarget = "reminders"
            let copyID = copy.id
            try app.persistEdit(copy)
            await app.appleReminders.refresh(store: app, force: true)
            let reminderCopyPredicate = apple.predicateForReminders(in: [reminderCopyList])
            let copyIdentifier = await withCheckedContinuation { continuation in
                _ = apple.fetchReminders(matching: reminderCopyPredicate) { @Sendable reminders in
                    continuation.resume(returning: reminders?.first(where: { ReminderLink(url: $0.url)?.id == copyID })?.calendarItemIdentifier)
                }
            }
            guard let copyIdentifier, let appleCopy = apple.calendarItem(withIdentifier: copyIdentifier) as? EKReminder else {
                throw AppError(message: "Approved DayOS reminder copy was not created")
            }
            appleCopy.title = "Apple-edited copy " + suffix
            try apple.save(appleCopy, commit: true)
            copy.title = "DayOS-edited copy " + suffix
            try app.persistEdit(copy)
            await app.appleReminders.refresh(store: app, force: true)
            let retainedAppleTitle = await withCheckedContinuation { continuation in
                _ = apple.fetchReminders(matching: reminderCopyPredicate) { @Sendable reminders in
                    continuation.resume(returning: reminders?.first(where: { ReminderLink(url: $0.url)?.id == copyID })?.title)
                }
            }
            guard retainedAppleTitle == "Apple-edited copy " + suffix,
                  app.appleReminders.status.contains("Apple reminder copy changed") else {
                throw AppError(message: "DayOS overwrote a changed Apple reminder copy")
            }
            report = "Synthetic Calendar and Reminders passed"
        } catch {
            report = "Synthetic EventKit check failed: " + error.localizedDescription
        }
    }
}
