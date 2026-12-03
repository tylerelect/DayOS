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
            let suffix = UUID().uuidString
            let dates = Calendar.current
            let tomorrow = dates.startOfDay(for: Date()).addingTimeInterval(36 * 3600)
            let eventList = EKCalendar(for: .event, eventStore: apple)
            eventList.title = "Synthetic calendar " + suffix
            eventList.source = eventSource
            try apple.saveCalendar(eventList, commit: true)
            defer { try? apple.removeCalendar(eventList, commit: true) }
            let reminderList = EKCalendar(for: .reminder, eventStore: apple)
            reminderList.title = "Synthetic reminders " + suffix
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
            let reminder = EKReminder(eventStore: apple)
            reminder.calendar = reminderList
            reminder.title = "Synthetic repeating reminder " + suffix
            reminder.dueDateComponents = dates.dateComponents([.year,.month,.day,.hour,.minute], from: tomorrow)
            reminder.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: EKRecurrenceEnd(occurrenceCount: 3)))
            try apple.save(reminder, commit: true)

            let app = try AppStore()
            guard app.endpoint.isEmpty else { throw AppError(message: "Fixture must be unpaired") }
            try await app.calendarImport.refresh(app)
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

            app.originalReminderSyncEnabled = true
            await app.appleReminders.setMode(.writer)
            await app.appleReminders.refresh(store: app, force: true)
            guard var task = app.records.first(where: { $0.title == reminder.title }), task.appleRecurringReminder == true else {
                throw AppError(message: "Recurring reminder did not import")
            }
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
            report = "Synthetic Calendar and Reminders passed"
        } catch {
            report = "Synthetic EventKit check failed: " + error.localizedDescription
        }
    }
}
