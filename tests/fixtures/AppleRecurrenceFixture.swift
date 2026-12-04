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
            var east = Calendar(identifier: .gregorian), west = Calendar(identifier: .gregorian)
            east.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
            west.timeZone = TimeZone(secondsFromGMT: -5 * 3600)!
            let civilStart = "2030-01-02", civilEnd = "2030-01-03"
            func civilFingerprint(_ calendar: Calendar) -> String {
                AppleCalendarExport.fingerprint(title: "All-day", notes: "", start: PlannerDates.calendarInstant(civilStart, calendar: calendar)!, end: PlannerDates.calendarInstant(civilEnd, calendar: calendar)!, allDay: true, rules: nil, calendar: calendar)
            }
            guard civilFingerprint(east) == civilFingerprint(west) else {
                throw AppError(message: "All-day copy fingerprint depends on device timezone")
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
            let eventListID = eventList.calendarIdentifier
            defer { if let list = apple.calendar(withIdentifier: eventListID) { try? apple.removeCalendar(list, commit: true) } }
            let copyList = EKCalendar(for: .event, eventStore: apple)
            copyList.title = "DayOS"
            copyList.source = eventSource
            try apple.saveCalendar(copyList, commit: true)
            let copyListID = copyList.calendarIdentifier
            defer { if let list = apple.calendar(withIdentifier: copyListID) { try? apple.removeCalendar(list, commit: true) } }
            let reminderList = EKCalendar(for: .reminder, eventStore: apple)
            reminderList.title = "DayOS"
            reminderList.source = reminderSource
            try apple.saveCalendar(reminderList, commit: true)
            let reminderListID = reminderList.calendarIdentifier
            defer { if let list = apple.calendar(withIdentifier: reminderListID) { try? apple.removeCalendar(list, commit: true) } }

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

            let repeatingTitle = "Synthetic repeating reminder " + suffix
            let missingTitle = "Synthetic missing reminder " + suffix
            let missingID = missingReminder.calendarItemIdentifier
            func calendar(_ id: String) throws -> EKCalendar {
                guard let list = apple.calendar(withIdentifier: id) else { throw AppError(message: "Synthetic calendar missing after EventKit reset") }
                return list
            }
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
            let imported = app.records.filter { $0.title == "Synthetic repeat " + suffix }.sorted { $0.start < $1.start }
            guard imported.count == 3, imported[1].appleRecurringEvent == true else { throw AppError(message: "Expected three linked Calendar occurrences") }
            var edit = imported[1]
            edit.title = "Synthetic edited series " + suffix
            edit.appleFutureEvents = true
            app.originalCalendarWrites = true
            try app.persistEdit(edit)
            try await app.calendarImport.refresh(app)
            apple.reset()
            let predicate = apple.predicateForEvents(withStart: tomorrow.addingTimeInterval(-60),
                            end: tomorrow.addingTimeInterval(4 * 86400), calendars: [try calendar(eventListID)])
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
            apple.reset()
            var copyRangeStart = tomorrow.addingTimeInterval(-86400)
            var copyRangeEnd = tomorrow.addingTimeInterval(4 * 86400)
            func copyEvents() throws -> [EKEvent] {
                let predicate = apple.predicateForEvents(withStart: copyRangeStart, end: copyRangeEnd, calendars: [try calendar(copyListID)])
                return apple.events(matching: predicate)
            }
            guard let appleCalendarCopy = try copyEvents().first(where: { $0.url == copyURL }) else {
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
            let expectedCopyTitle = appleCalendarCopy.title
            let expectedCopyNotes = appleCalendarCopy.notes
            await app.appleCalendar.refresh(store: app)
            guard let importedCopy = app.records.first(where: { $0.id == calendarCopyID }),
                  importedCopy.title == expectedCopyTitle,
                  importedCopy.body == expectedCopyNotes,
                  importedCopy.allDay == true,
                  importedCopy.start == PlannerDates.dayKey(importedStart),
                  importedCopy.end == PlannerDates.dayKey(importedEnd) else {
                let actual = app.records.first(where: { $0.id == calendarCopyID }).map {
                    "title=\($0.title.debugDescription), body=\($0.body.debugDescription), allDay=\(String(describing: $0.allDay)), start=\($0.start.debugDescription), end=\($0.end.debugDescription)"
                } ?? "record missing"
                throw AppError(message: "Apple Calendar copy edits were not imported without losing the all-day range; status=\(app.appleCalendar.status.debugDescription); expected title=\(String(describing: expectedCopyTitle)), start=\(PlannerDates.dayKey(importedStart)), end=\(PlannerDates.dayKey(importedEnd)); actual=\(actual)")
            }
            apple.reset()
            copyRangeStart = importedStart.addingTimeInterval(-86400)
            copyRangeEnd = importedEnd.addingTimeInterval(86400)
            guard let retainedCopy = try copyEvents().first(where: { $0.url == copyURL }),
                  retainedCopy.alarms?.count == 1 else {
                throw AppError(message: "Calendar copy import changed its DayOS link or Apple alarm")
            }

            var localConflict = importedCopy
            localConflict.title = "DayOS-edited Calendar copy " + suffix
            try app.persistEdit(localConflict)
            let concurrentNotes = "Concurrent Apple edit " + suffix
            retainedCopy.notes = concurrentNotes
            try apple.save(retainedCopy, span: .thisEvent)
            await app.appleCalendar.refresh(store: app)
            apple.reset()
            let appleAfterConflict = try copyEvents().first(where: { $0.url == copyURL })
            let localAfterConflict = app.records.first(where: { $0.id == calendarCopyID })
            let review = app.appleConflicts.first(where: { $0.id == calendarCopyID })
            guard let review, localAfterConflict?.title == localConflict.title,
                  localAfterConflict?.body == importedCopy.body,
                  appleAfterConflict?.title == importedCopy.title, appleAfterConflict?.notes == concurrentNotes,
                  appleAfterConflict?.alarms?.count == 1,
                  review.appleObserved != nil, review.appleResolution == nil,
                  review.appleIssue?.contains(concurrentNotes) == true,
                  app.appleCalendar.status.contains("Calendar copy changed in Apple"),
                  !app.unresolved.contains(where: { $0.local.id == calendarCopyID || $0.server.id == calendarCopyID }) else {
                throw AppError(message: "Concurrent Calendar copy review failed; status=\(app.appleCalendar.status); local title=\(localAfterConflict?.title ?? "missing"), local notes=\(localAfterConflict?.body ?? "missing"), Apple title=\(appleAfterConflict?.title ?? "missing"), Apple notes=\(appleAfterConflict?.notes ?? "missing"), review=\(review?.appleIssue ?? "missing")")
            }

            // A choice made against the displayed version must not overwrite a newer Apple edit.
            var staleChoice = review
            staleChoice.appleResolution = "dayos"
            try app.persistEdit(staleChoice)
            guard let changedAgain = appleAfterConflict else { throw AppError(message: "Synthetic Calendar copy missing") }
            let latestNotes = "Newer Apple edit " + suffix
            changedAgain.notes = latestNotes
            try apple.save(changedAgain, span: .thisEvent)
            await app.appleCalendar.refresh(store: app)
            apple.reset()
            guard var refreshedReview = app.appleConflicts.first(where: { $0.id == calendarCopyID }),
                  refreshedReview.appleObserved != review.appleObserved, refreshedReview.appleResolution == nil,
                  app.records.first(where: { $0.id == calendarCopyID })?.title == localConflict.title,
                  try copyEvents().first(where: { $0.url == copyURL })?.notes == latestNotes else {
                throw AppError(message: "Stale Calendar copy choice was applied instead of requiring a new review")
            }
            // A DayOS edit after review also invalidates the selected pair.
            refreshedReview.appleResolution = "apple"
            let previousPin = refreshedReview.appleObserved
            try app.persistEdit(refreshedReview)
            refreshedReview.title = "Newer DayOS edit " + suffix
            try app.persistEdit(refreshedReview)
            await app.appleCalendar.refresh(store: app)
            guard var latestReview = app.appleConflicts.first(where: { $0.id == calendarCopyID }),
                  latestReview.appleObserved != previousPin, latestReview.appleResolution == nil,
                  app.records.first(where: { $0.id == calendarCopyID })?.title == refreshedReview.title,
                  try copyEvents().first(where: { $0.url == copyURL })?.notes == latestNotes else {
                throw AppError(message: "A newer DayOS edit did not invalidate the pinned Calendar copy choice")
            }
            latestReview.appleResolution = "apple"
            try app.persistEdit(latestReview)
            await app.appleCalendar.refresh(store: app)
            guard let resolvedCopy = app.records.first(where: { $0.id == calendarCopyID }),
                  resolvedCopy.title == importedCopy.title, resolvedCopy.body == latestNotes,
                  resolvedCopy.start == importedCopy.start, resolvedCopy.end == importedCopy.end,
                  !app.appleConflicts.contains(where: { $0.id == calendarCopyID }) else {
                throw AppError(message: "Explicit Apple Calendar copy choice did not resolve the pinned review")
            }
            apple.reset()
            guard let currentCopy = try copyEvents().first(where: { $0.url == copyURL }) else {
                throw AppError(message: "Could not refetch the synthetic Calendar copy")
            }
            var secondLocal = resolvedCopy
            secondLocal.title = "DayOS chosen copy " + suffix
            try app.persistEdit(secondLocal)
            currentCopy.notes = "Second competing Apple note " + suffix
            try apple.save(currentCopy, span: .thisEvent)
            await app.appleCalendar.refresh(store: app)
            guard var secondReview = app.appleConflicts.first(where: { $0.id == calendarCopyID }) else {
                throw AppError(message: "Second Calendar copy review was not created")
            }
            secondReview.appleResolution = "dayos"
            try app.persistEdit(secondReview)
            await app.appleCalendar.refresh(store: app)
            apple.reset()
            guard let chosenCopy = try copyEvents().first(where: { $0.url == copyURL }),
                  chosenCopy.title == secondLocal.title, chosenCopy.notes == secondLocal.body,
                  chosenCopy.isAllDay, chosenCopy.alarms?.count == 1,
                  !app.appleConflicts.contains(where: { $0.id == calendarCopyID }) else {
                throw AppError(message: "Explicit DayOS Calendar copy choice did not preserve the selected fields and alarm")
            }
            chosenCopy.recurrenceRules = [EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: EKRecurrenceEnd(occurrenceCount: 3))]
            try apple.save(chosenCopy, span: .futureEvents)
            await app.appleCalendar.refresh(store: app)
            apple.reset()
            guard app.records.first(where: { $0.id == calendarCopyID })?.recurrence == nil,
                  app.appleConflicts.first(where: { $0.id == calendarCopyID })?.calendarCopyNeedsManualReview == true,
                  try copyEvents().first(where: { $0.url == copyURL })?.recurrenceRules?.first?.recurrenceEnd?.occurrenceCount == 3,
                  app.appleCalendar.status.contains("cannot be represented safely") else {
                throw AppError(message: "Unsupported Apple recurrence was imported or overwritten")
            }

            // Duplicate linked copies must block deletion even when the saved ID
            // still resolves. After correcting the duplicate, normal deletion works.
            var deleteCopy = Record(kind: "event", title: "Synthetic deletion copy " + suffix,
                                    start: importedStart.ISO8601Format(), end: importedStart.addingTimeInterval(3600).ISO8601Format())
            deleteCopy.appleApproved = true
            deleteCopy.appleTarget = "calendar"
            let deletionID = deleteCopy.id
            let deletionURL = URL(string: "dayos://event/\(deletionID)")!
            try app.persistEdit(deleteCopy)
            await app.appleCalendar.refresh(store: app)
            apple.reset()
            guard let acknowledged = app.records.first(where: { $0.id == deletionID }),
                  acknowledged.appleLink != nil, acknowledged.appleCopyBaseline != nil,
                  try copyEvents().filter({ $0.url == deletionURL }).count == 1 else {
                throw AppError(message: "Calendar save was not acknowledged from the committed copy")
            }
            let duplicate = EKEvent(eventStore: apple)
            duplicate.calendar = try calendar(copyListID)
            duplicate.title = "Synthetic duplicate " + suffix
            duplicate.startDate = importedStart.addingTimeInterval(600)
            duplicate.endDate = importedStart.addingTimeInterval(1200)
            duplicate.url = deletionURL
            try apple.save(duplicate, span: .thisEvent)
            let duplicateID: String? = duplicate.eventIdentifier
            try app.persistEdit(acknowledged.confirmedDeletion)
            await app.appleCalendar.refresh(store: app)
            apple.reset()
            guard try copyEvents().filter({ $0.url == deletionURL }).count == 2,
                  var blockedDeletion = app.appleConflicts.first(where: { $0.id == deletionID }),
                  blockedDeletion.calendarCopyNeedsManualReview, blockedDeletion.appleCopyRemoved != true else {
                throw AppError(message: "Duplicate Calendar links did not block deletion")
            }
            guard let duplicateID, let duplicateToRemove = apple.event(withIdentifier: duplicateID) else {
                throw AppError(message: "Synthetic duplicate could not be refetched")
            }
            try apple.remove(duplicateToRemove, span: .thisEvent, commit: true)
            blockedDeletion.deleted = false
            try app.persistEdit(blockedDeletion)
            await app.appleCalendar.refresh(store: app)
            guard let restored = app.records.first(where: { $0.id == deletionID }),
                  restored.appleIssue == nil else {
                throw AppError(message: "Corrected duplicate link did not clear review")
            }
            try app.persistEdit(restored.confirmedDeletion)
            await app.appleCalendar.refresh(store: app)
            apple.reset()
            guard try copyEvents().allSatisfy({ $0.url != deletionURL }),
                  app.state.allRecords.first(where: { $0.id == deletionID })?.appleCopyRemoved == true else {
                throw AppError(message: "Unambiguous Calendar copy deletion did not finish")
            }

            // Record-level removal must not silently remove an Apple series.
            var seriesCopy = Record(kind: "event", title: "Synthetic series removal guard " + suffix,
                                    start: importedStart.ISO8601Format(), end: importedStart.addingTimeInterval(3600).ISO8601Format())
            seriesCopy.appleApproved = true
            seriesCopy.appleTarget = "calendar"
            seriesCopy.recurrence = "FREQ=DAILY"
            let seriesURL = URL(string: "dayos://event/\(seriesCopy.id)")!
            let appleSeries = EKEvent(eventStore: apple)
            appleSeries.calendar = try calendar(copyListID)
            appleSeries.title = seriesCopy.title
            appleSeries.startDate = importedStart
            appleSeries.endDate = importedStart.addingTimeInterval(3600)
            appleSeries.url = seriesURL
            appleSeries.recurrenceRules = AppleCalendarExport.recurrenceRules(seriesCopy.recurrence)
            try apple.save(appleSeries, span: .futureEvents)
            seriesCopy.appleLink = appleSeries.eventIdentifier
            seriesCopy.appleCopyBaseline = AppleCalendarExport.fingerprint(title: seriesCopy.title, notes: "", start: importedStart,
                end: importedStart.addingTimeInterval(3600), allDay: false, rules: appleSeries.recurrenceRules)
            apple.reset()
            let beforeSeriesRemoval = try copyEvents().filter { $0.url == seriesURL }.count
            guard beforeSeriesRemoval >= 2 else { throw AppError(message: "Synthetic series did not expose multiple occurrences") }
            try app.persistEdit(seriesCopy.confirmedDeletion)
            await app.appleCalendar.refresh(store: app)
            apple.reset()
            guard try copyEvents().filter({ $0.url == seriesURL }).count == beforeSeriesRemoval,
                  app.appleConflicts.first(where: { $0.id == seriesCopy.id })?.calendarCopyNeedsManualReview == true else {
                throw AppError(message: "Record-level deletion removed a recurring Calendar copy without series review")
            }

            app.originalReminderSyncEnabled = true
            await app.appleReminders.setMode(.writer)
            await app.appleReminders.refresh(store: app, force: true)
            guard var task = app.records.first(where: { $0.title == repeatingTitle }), task.appleRecurringReminder == true else {
                throw AppError(message: "Recurring reminder did not import")
            }
            guard let missing = app.records.first(where: { $0.title == missingTitle }) else {
                throw AppError(message: "Missing-reminder fixture did not import")
            }
            guard let missingItem = apple.calendarItem(withIdentifier: missingID) as? EKReminder else {
                throw AppError(message: "Synthetic missing-reminder item was not found before removal")
            }
            try apple.remove(missingItem, commit: true)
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
            let reminderPredicate = apple.predicateForReminders(in: [try calendar(reminderListID)])
            let remaining = await withCheckedContinuation { continuation in
                _ = apple.fetchReminders(matching: reminderPredicate) { @Sendable reminders in
                    continuation.resume(returning: reminders?.contains { $0.title == expectedTitle && !$0.isCompleted })
                }
            }
            guard remaining == false else {
                throw AppError(message: "An open occurrence remained after confirmed series removal")
            }

            let reminderCopyList = try calendar(reminderListID)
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
