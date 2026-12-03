import Foundation
import EventKit
import Observation
import DayCore

/// One writer per workspace; other Apple devices can use the same iCloud list for alerts.
@MainActor @Observable final class AppleReminderBridge {
    enum Mode: String, CaseIterable, Identifiable {
        case off = "Off", alerts = "Use Apple alerts", writer = "Sync tasks and use Apple alerts"
        var id: String { rawValue }
    }
    private(set) var mode = Mode(rawValue: UserDefaults.standard.string(forKey: "DayOS.appleReminderMode") ?? "") ?? .off
    private(set) var status = "Not enabled"
    private(set) var covered: Set<String> = []
    private let eventStore = EKEventStore()
    private var busy = false
    private var nextCheck = Date.distantPast

    func setMode(_ value: Mode) async {
        mode = value; covered = []; nextCheck = .distantPast
        UserDefaults.standard.set(value.rawValue, forKey: "DayOS.appleReminderMode")
        guard value != .off else { status = "Off; existing Apple reminders are retained."; return }
        do {
            let allowed = try await eventStore.requestFullAccessToReminders()
            guard mode == value else { return }
            status = allowed ? "Waiting for DayOS list" : "Reminders access denied; enable in Privacy settings."
        } catch { status = "Reminders permission: \(error.localizedDescription)" }
    }

    private func date(_ reminder: EKReminder) -> Date? {
        guard var c = reminder.dueDateComponents else { return nil }
        if c.hour == nil { c.hour = 18; c.minute = 0; c.second = 0 }
        return (c.calendar ?? Calendar.current).date(from: c)
    }
    private func writeDate(_ date: Date?, to reminder: EKReminder) {
        reminder.alarms = nil
        guard let date else { reminder.startDateComponents = nil; reminder.dueDateComponents = nil; return }
        var c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        c.calendar = Calendar.current; c.timeZone = Calendar.current.timeZone
        reminder.startDateComponents = c; reminder.dueDateComponents = c
        reminder.addAlarm(EKAlarm(absoluteDate: date))
    }
    // Return only Sendable identifiers from EventKit's callback, not EKObjects across actors.
    private func identifiers(in list: EKCalendar) async -> [String]? {
        let predicate = eventStore.predicateForReminders(in: [list])
        return await withCheckedContinuation { continuation in
            _ = eventStore.fetchReminders(matching: predicate) { @Sendable reminders in
                continuation.resume(returning: reminders?.map(\.calendarItemIdentifier))
            }
        }
    }
    // Reconcile only linked reminders. Pending DayOS writes and competing schedule edits are not overwritten.
    func refresh(store: AppStore, force: Bool = false) async {
        let hasPendingRemoval = store.state.allRecords.contains { $0.deleted && $0.appleLink != nil && ["task", "event"].contains($0.kind) }
        guard (mode != .off || hasPendingRemoval), !busy, force || Date() >= nextCheck else { return }
        guard store.state.recoveryRequired != true else { status = "Paused for workspace recovery"; return }
        busy = true; defer { busy = false; nextCheck = Date().addingTimeInterval(5) }
        let currentMode = mode
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { covered = []; status = "Reminders access unavailable; using local alert fallback."; return }
        // Explicit named list only; never write to a default or unrelated list.
        let lists = eventStore.calendars(for: .reminder).filter { $0.title == "DayOS" && $0.allowsContentModifications }
        guard lists.count == 1, let list = lists.first else { covered = []; status = "Create exactly one writable DayOS list in Apple Reminders (prefer iCloud)."; return }
        let fetched = await identifiers(in: list)
        guard !Task.isCancelled, mode == currentMode else { return }
        guard let ids = fetched else { covered = []; status = "Could not read DayOS list; using local alert fallback."; return }
        guard store.state.recoveryRequired != true else { return }
        let blocked = Set(store.unresolved.flatMap { [$0.local.id, $0.server.id] })
        let records = Dictionary(uniqueKeysWithValues: store.state.allRecords.filter {
            $0.deleted ? ["task", "event"].contains($0.kind) : ($0.kind == "task" ? ($0.appleTarget ?? "reminders") == "reminders" : $0.kind == "event" && $0.appleTarget == "reminders")
        }.map { ($0.id, $0) })
        var existing: [String: [EKReminder]] = [:]
        for id in ids {
            guard let item = eventStore.calendarItem(withIdentifier: id) as? EKReminder, item.calendar.calendarIdentifier == list.calendarIdentifier,
                  let link = ReminderLink(url: item.url) else { continue }
            existing[link.id, default: []].append(item)
        }
        var verified: Set<String> = []; var issues: [String] = []; var imported = 0
        // Do not overwrite iCloud using a stale server view. Local-only workspaces are allowed.
        let canWrite = currentMode == .writer && (store.endpoint.isEmpty || store.connected) && !store.syncing
        let canDelete = (store.endpoint.isEmpty || store.connected) && !store.syncing
        for (id, record) in records.sorted(by: { $0.key < $1.key }) {
            guard !blocked.contains(id) else { continue }
            let items = existing[id] ?? []
            guard items.count <= 1 else { issues.append("Duplicate links for \(record.title)"); continue }
            let item = items.first
            if record.deleted {
                let pending = !store.endpoint.isEmpty && store.state.pending.contains { $0.record.id == id }
                if record.appleApproved == true, let item, ReminderLink(url: item.url)?.id == id, canDelete, !pending {
                    do { try eventStore.remove(item, commit: true) }
                    catch { issues.append("Could not remove \(record.title) from Apple Reminders: \(error.localizedDescription)") }
                }
                continue
            }
            if record.recurrence?.isEmpty == false && AppleCalendarExport.recurrenceRules(record.recurrence) == nil {
                issues.append("Unsupported recurrence rule for \(record.title)"); continue
            }
            let local = ReminderProjection(record)
            // Avoid exporting unacknowledged changes in a paired workspace; the durable DayOS outbox remains authoritative.
            let pending = !store.endpoint.isEmpty && store.state.pending.contains { $0.record.id == id }
            if record.appleApproved != true {
                if let item, ReminderLink(url: item.url) != nil,
                   ReminderProjection(done: item.isCompleted, date: date(item)) == local { verified.insert(id) }
                continue
            }
            do {
                if let item, let link = ReminderLink(url: item.url) {
                    let apple = ReminderProjection(done: item.isCompleted, date: date(item))
                    if apple == local { verified.insert(id) }
                    guard canWrite, !pending else { continue }
                    guard case .merged(let merged) = link.merge(dayOS: local, apple: apple) else {
                        issues.append("Schedule conflict: \(record.title). Match the dates in DayOS and Reminders."); continue
                    }
                    if merged != local {
                        let updated = ReminderLink.apply(merged, to: record)
                        if store.edit(updated) {
                            imported += 1
                            if ReminderProjection(updated) == apple { verified.insert(id) }
                            if local.minute != merged.minute, !updated.done,
                               let start = PlannerDates.instant(updated.start), let end = PlannerDates.instant(updated.end),
                               !PlannerDates.overlaps(store.records, excluding: id, start: start, end: end).isEmpty {
                                issues.append("Rescheduled \(record.title) overlaps other calendar commitments.")
                            }
                        }
                        // Wait for server acknowledgement before changing the shared baseline.
                        continue
                    }
                    let rules = AppleCalendarExport.recurrenceRules(record.recurrence) ?? []
                    let currentRules = item.recurrenceRules ?? []
                    let recurrenceChanged = currentRules.count != rules.count || zip(currentRules, rules).contains { !$0.isEqual($1) }
                    if merged != apple || link.baseline != merged || item.title != record.title || recurrenceChanged {
                        item.title = record.title
                        if merged.minute != apple.minute || merged.minute != link.baseline.minute { writeDate(merged.date, to: item) }
                        if item.isCompleted != merged.done { item.isCompleted = merged.done }
                        item.url = ReminderLink(id: id, baseline: merged).url
                        item.recurrenceRules = AppleCalendarExport.recurrenceRules(record.recurrence)
                        try eventStore.save(item, commit: true)
                    }
                    if record.appleLink != item.calendarItemIdentifier {
                        var linked = record; linked.appleLink = item.calendarItemIdentifier; _ = store.edit(linked)
                    }
                    verified.insert(id)
                } else if canWrite, !pending, !record.done {
                    let reminder = EKReminder(eventStore: eventStore); reminder.calendar = list
                    reminder.title = record.title
                    reminder.url = ReminderLink(id: id, baseline: local).url
                    reminder.recurrenceRules = AppleCalendarExport.recurrenceRules(record.recurrence)
                    writeDate(local.date, to: reminder)
                    try eventStore.save(reminder, commit: true)
                    var linked = record; linked.appleLink = reminder.calendarItemIdentifier; _ = store.edit(linked)
                    verified.insert(id)
                }
            } catch { verified.remove(id); issues.append("Could not sync \(record.title): \(error.localizedDescription)") }
        }
        covered = verified
        status = issues.isEmpty ? "\(verified.count) linked · \(imported) changes imported" + (currentMode == .writer && !canWrite ? " · waiting for DayOS sync" : "") : "\(issues.count) issue(s) · " + issues[0]
    }
}
