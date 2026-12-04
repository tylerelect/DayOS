import Foundation
import EventKit
import Observation
import SwiftUI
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
    private(set) var missingOriginals: [Record] = []
    private let eventStore = EKEventStore()
    private var busy = false
    private var nextCheck = Date.distantPast

    private var authorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .reminder)
    }

    private var unavailableStatus: String {
        switch authorizationStatus {
        case .notDetermined:
            return "Reminders access has not been granted. Choose an integration mode to allow access."
        case .denied, .restricted:
            return "Reminders access is denied. Allow DayOS in Privacy & Security settings."
        default:
            return "Reminders access is unavailable. Check Privacy & Security settings."
        }
    }

    func setMode(_ value: Mode) async {
        mode = value; covered = []; missingOriginals = []; nextCheck = .distantPast
        UserDefaults.standard.set(value.rawValue, forKey: "DayOS.appleReminderMode")
        guard value != .off else { status = "Off; existing Apple reminders are retained."; return }
        do {
            let allowed = try await eventStore.requestFullAccessToReminders()
            guard mode == value else { return }
            status = allowed ? "Waiting for DayOS list" : unavailableStatus
        } catch { status = "Reminders permission: \(error.localizedDescription)" }
    }

    private func date(_ reminder: EKReminder) -> Date? {
        guard var c = reminder.dueDateComponents else { return nil }
        if c.hour == nil { c.hour = 18; c.minute = 0; c.second = 0 }
        return (c.calendar ?? Calendar.current).date(from: c)
    }
    private func writeDate(_ date: Date?, to reminder: EKReminder) {
        guard let date else { reminder.startDateComponents = nil; reminder.dueDateComponents = nil; return }
        var c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        c.calendar = Calendar.current; c.timeZone = Calendar.current.timeZone
        reminder.startDateComponents = c; reminder.dueDateComponents = c
    }
    private enum ManagedAlarm { case value(Date?), unsupported }
    /// Managed copies use one absolute alarm. Never rewrite an alarm set with other semantics.
    private func managedAlarm(_ reminder: EKReminder, link: ReminderLink) -> ManagedAlarm {
        let alarms = reminder.alarms ?? []
        guard alarms.count <= 1 else { return .unsupported }
        let scheduleMinute = date(reminder).map { Int64(floor($0.timeIntervalSince1970 / 60)) }
        let alarmMinute: Int64?
        if let alarm = alarms.first {
            guard alarm.structuredLocation == nil, alarm.relativeOffset == 0,
                  let absolute = alarm.absoluteDate else { return .unsupported }
            alarmMinute = Int64(floor(absolute.timeIntervalSince1970 / 60))
        } else { alarmMinute = nil }
        switch link.snoozeFromAlarm(alarmMinute: alarmMinute, scheduleMinute: scheduleMinute) {
        case .snooze(let minute): return .value(minute.map { Date(timeIntervalSince1970: Double($0) * 60) })
        case .unsupported: return .unsupported
        }
    }
    private func writeManagedAlarm(_ date: Date?, to reminder: EKReminder) {
        reminder.alarms = date.map { [EKAlarm(absoluteDate: $0)] }
    }
    private func projection(_ reminder: EKReminder, link: ReminderLink) -> ReminderProjection? {
        guard case .value(let snooze) = managedAlarm(reminder, link: link) else { return nil }
        return ReminderProjection(done: reminder.isCompleted, date: date(reminder), snoozedUntil: snooze)
    }
    // Return only Sendable identifiers from EventKit's callback, not EKObjects across actors.
    private func identifiers(in lists: [EKCalendar]) async -> [String]? {
        let predicate = eventStore.predicateForReminders(in: lists)
        return await withCheckedContinuation { continuation in
            _ = eventStore.fetchReminders(matching: predicate) { @Sendable reminders in
                continuation.resume(returning: reminders?.map(\.calendarItemIdentifier))
            }
        }
    }
    private func containerID(_ list: EKCalendar) -> String {
        let localOnly = list.source.sourceType == .local
        let scope = CalendarIdentity.portableSource(localIdentifier: list.source.sourceIdentifier,
            title: list.source.title, type: String(list.source.sourceType.rawValue), localOnly: localOnly)
        return Capture.stableID("container", CalendarIdentity.container(source: scope,
            title: localOnly ? list.calendarIdentifier : list.title, type: String(list.type.rawValue)))
    }
    private func originalID(_ item: EKReminder) -> String {
        // External identifiers survive a local EventKit database rebuild. Collisions are ambiguous.
        let external: String? = item.calendarItemExternalIdentifier
        return Capture.stableID("reminder", external.flatMap { $0.isEmpty ? nil : $0 } ?? item.calendarItemIdentifier)
    }

    private func copyFingerprint(title: String, rules: [EKRecurrenceRule]?) -> String {
        let anchor = Date(timeIntervalSince1970: 0)
        return AppleCalendarExport.fingerprint(title: title, notes: "", start: anchor, end: anchor, allDay: false, rules: rules)
    }

    private func copyFingerprint(_ item: EKReminder) -> String {
        copyFingerprint(title: item.title ?? "", rules: item.recurrenceRules)
    }

    private func linkedURL(_ id: String, projection: ReminderProjection, copyFingerprint: String) -> URL? {
        guard let url = ReminderLink(id: id, baseline: projection).url,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.fragment = "copy=" + copyFingerprint
        return components.url
    }

    private func linkedCopyFingerprint(_ item: EKReminder) -> String? {
        guard let url = item.url,
              let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.fragment,
              fragment.hasPrefix("copy=") else { return nil }
        return String(fragment.dropFirst("copy=".count))
    }

    private func syncOriginals(_ reminders: [EKReminder], store: AppStore, batch: AppleImportBatch) -> [String] {
        var issues: [String] = []
        let groups = Dictionary(grouping: reminders) { originalID($0) }
        for (id, items) in groups {
            if Task.isCancelled { break }
            guard items.count == 1, let item = items.first else {
                issues.append("Multiple Apple reminders share an identifier. Review the duplicate reminders.")
                continue
            }
            do {
                let recurring = item.recurrenceRules?.isEmpty == false
                let source = "Reminders: " + item.calendar.source.title + "/" + item.calendar.title
                var remote = Record(id: id, kind: "task", title: item.title ?? "", body: item.notes ?? "",
                                    due: try ReminderDue.day(item.dueDateComponents), done: item.isCompleted, source: source)
                remote.appleRecurringReminder = recurring
                guard remote.title.utf8.count <= 1000, remote.body.utf8.count <= 200000 else {
                    throw AppError(message: "Reminder exceeds DayOS text limits.")
                }
                remote.appleContainer = containerID(item.calendar)
                remote.fitImportedTextToWireLimits()
                try store.reconcileApple(remote, writer: true, batch: batch) { local in
                    guard item.calendar.allowsContentModifications else { throw AppError(message: "Read-only reminder list.") }
                    if recurring, local.done != remote.done {
                        guard local.done, !remote.done, !local.due.isEmpty,
                              local.due == remote.due,
                              try ReminderDue.day(item.dueDateComponents) == local.due,
                              local.title == remote.title, local.body == remote.body,
                              !item.isCompleted else {
                            throw AppError(message: "Recurring completion requires the unchanged, currently visible Apple occurrence.")
                        }
                    }
                    let due = try ReminderDue.moving(item.dueDateComponents, to: local.due)
                    if local.title != remote.title { item.title = local.title }
                    if local.body != remote.body { item.notes = local.body }
                    if local.due != remote.due { item.dueDateComponents = due }
                    if local.done != remote.done { item.isCompleted = local.done }
                    try self.eventStore.save(item, commit: true)
                    return nil
                } remove: { local in
                    guard item.calendar.allowsContentModifications else { throw AppError(message: "Read-only reminder list.") }
                    guard !recurring || local.appleDeleteSeries == true else {
                        throw AppError(message: "Removing a recurring reminder requires confirming deletion of the entire series.")
                    }
                    try self.eventStore.remove(item, commit: true)
                }
            } catch { issues.append(error.localizedDescription) }
        }
        return issues
    }
    private func missing(_ records: [Record], among reminders: [EKReminder], lists: [EKCalendar]) -> [Record] {
        let observed = Set(reminders.map { originalID($0) })
        let containers = Set(lists.flatMap { [containerID($0), Capture.stableID("container", $0.calendarIdentifier)] })
        return records.filter { record in
            record.id.hasPrefix("reminder-") && record.appleBaseline != nil && !record.deleted
                && record.appleContainer.map(containers.contains) == true && !observed.contains(record.id)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func confirmMissing(_ record: Record, store: AppStore) async throws {
        let workspace = store.workspaceVersion
        guard mode == .writer, store.originalReminderSyncEnabled, EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
            throw AppError(message: "Enable original reminder sync and grant Reminders access.")
        }
        let lists = eventStore.calendars(for: .reminder)
        guard !lists.isEmpty, let ids = await identifiers(in: lists) else {
            throw AppError(message: "Could not verify the reminder lists.")
        }
        let reminders = ids.compactMap { eventStore.calendarItem(withIdentifier: $0) as? EKReminder }
        guard mode == .writer, store.originalReminderSyncEnabled, workspace == store.workspaceVersion,
              EKEventStore.authorizationStatus(for: .reminder) == .fullAccess, !Task.isCancelled,
              reminders.count == ids.count, !store.syncing, store.state.recoveryRequired != true,
              store.endpoint.isEmpty || (store.connected && !store.pendingRecordIDs.contains(record.id)),
              store.records.contains(record), !store.unresolved.contains(where: { $0.local.id == record.id || $0.server.id == record.id }),
              missing([record], among: reminders, lists: lists) == [record] else {
            throw AppError(message: "The reminder, workspace, or list changed. Refresh and review it again.")
        }
        var deleted = record
        deleted.deleted = true
        deleted.appleOriginalRemoved = true
        // A separately linked copy still needs its own removal confirmation.
        deleted.appleDeleteRequested = deleted.appleLink == nil ? nil : true
        deleted.appleIssue = nil
        deleted.appleObserved = nil
        deleted.appleResolution = nil
        try store.persistEdit(deleted)
        missingOriginals.removeAll { $0.id == record.id }
    }
    // Reconcile only linked reminders. Pending DayOS writes and competing schedule edits are not overwritten.
    func refresh(store: AppStore, force: Bool = false) async {
        guard mode != .off, !busy, force || Date() >= nextCheck else { return }
        guard store.state.recoveryRequired != true else { status = "Paused for workspace recovery"; return }
        busy = true; defer { busy = false; nextCheck = Date().addingTimeInterval(5) }
        missingOriginals = []
        let currentMode = mode
        let originals = currentMode == .writer && store.originalReminderSyncEnabled
        guard authorizationStatus == .fullAccess else {
            covered = []
            status = unavailableStatus + " DayOS notifications are used when enabled."
            return
        }
        // Explicit named list only; never write to a default or unrelated list.
        let allLists = eventStore.calendars(for: .reminder)
        let copyLists = allLists.filter { $0.title == "DayOS" && $0.allowsContentModifications }
        let selected = originals ? allLists : copyLists
        guard !selected.isEmpty else { covered = []; status = "No available reminder lists."; return }
        let workspace = store.workspaceVersion
        let fetched = await identifiers(in: selected)
        guard !Task.isCancelled, mode == currentMode, workspace == store.workspaceVersion,
              !store.syncing, !originals || store.originalReminderSyncEnabled else { return }
        guard let ids = fetched else { covered = []; status = "Could not read Apple reminder lists."; return }
        guard store.state.recoveryRequired != true else { return }
        let reminders = Set(ids).compactMap { eventStore.calendarItem(withIdentifier: $0) as? EKReminder }
        if originals, reminders.count == Set(ids).count {
            missingOriginals = missing(store.records, among: reminders, lists: selected)
        }
        var issues: [String] = []
        if originals, store.endpoint.isEmpty || (store.connected && store.state.history != nil) {
            let batch = store.beginAppleImportBatch()
            issues = syncOriginals(reminders.filter { ReminderLink(url: $0.url) == nil }, store: store, batch: batch)
            do { try store.finishAppleImportBatch(batch) }
            catch { issues.append("Could not save imported reminders: \(error.localizedDescription)") }
        }
        guard copyLists.count == 1, let list = copyLists.first else {
            covered = []
            let missingSummary = missingOriginals.isEmpty ? "" : " · \(missingOriginals.count) missing — review before removing"
            status = (issues.first ?? (originals ? "Original reminders checked. Create one writable DayOS list for approved copies." : "Create one writable DayOS list for approved copies.")) + missingSummary
            return
        }
        let blocked = store.blockedRecordIDs
        let records = Dictionary(uniqueKeysWithValues: store.allWorkspaceRecords.filter {
            $0.deleted ? ["task", "event"].contains($0.kind) : ($0.kind == "task" ? ($0.appleTarget ?? "reminders") == "reminders" : $0.kind == "event" && $0.appleTarget == "reminders")
        }.map { ($0.id, $0) })
        var existing: [String: [EKReminder]] = [:]
        for item in reminders {
            guard item.calendar.calendarIdentifier == list.calendarIdentifier,
                  let link = ReminderLink(url: item.url) else { continue }
            existing[link.id, default: []].append(item)
        }
        var verified: Set<String> = []; var imported = 0
        // Do not overwrite iCloud using a stale server view. Local-only workspaces are allowed.
        let canWrite = currentMode == .writer && (store.endpoint.isEmpty || store.connected) && !store.syncing
        for (id, record) in records.sorted(by: { $0.key < $1.key }) {
            if Task.isCancelled { break }
            guard !blocked.contains(id), !record.hasCalendarCopyReview else { continue }
            let items = existing[id] ?? []
            guard items.count <= 1 else { issues.append("Duplicate links for \(record.title)"); continue }
            let item = items.first
            let rules = AppleCalendarExport.recurrenceRules(record.recurrence)
            if record.recurrence?.isEmpty == false && rules == nil {
                issues.append("Unsupported recurrence rule for \(record.title)"); continue
            }
            if record.deleted {
                let pending = !store.endpoint.isEmpty && store.pendingRecordIDs.contains(id)
                if record.appleDeleteRequested == true, record.appleIssue == nil,
                   (record.appleBaseline == nil || record.appleOriginalRemoved == true),
                   let item, let link = ReminderLink(url: item.url), link.id == id {
                    let observedCopy = copyFingerprint(item)
                    guard observedCopy == (linkedCopyFingerprint(item) ?? record.appleCopyBaseline ?? copyFingerprint(title: record.title, rules: rules)) else {
                        issues.append("Apple reminder copy changed: \(record.title)"); continue
                    }
                    guard let apple = projection(item, link: link), link.baseline == apple, canWrite, !pending else { continue }
                    do {
                        try eventStore.remove(item, commit: true)
                        var removed = record
                        removed.appleDeleteRequested = nil
                        removed.appleDeleteSeries = nil
                        removed.appleApproved = nil
                        removed.appleLink = nil
                        removed.appleCopyBaseline = nil
                        removed.appleCopyRemoved = true
                        try store.persistEdit(removed)
                    } catch { issues.append("Could not remove \(record.title) from Apple Reminders: \(error.localizedDescription)") }
                }
                continue
            }
            let local = ReminderProjection(record)
            // Avoid exporting unacknowledged changes in a paired workspace; the durable DayOS outbox remains authoritative.
            let pending = !store.endpoint.isEmpty && store.pendingRecordIDs.contains(id)
            if record.appleApproved != true {
                if let item, let link = ReminderLink(url: item.url),
                   projection(item, link: link) == local { verified.insert(id) }
                continue
            }
            do {
                if let item, let link = ReminderLink(url: item.url) {
                    let observedCopy = copyFingerprint(item)
                    if let baseline = linkedCopyFingerprint(item) ?? record.appleCopyBaseline {
                        guard observedCopy == baseline else {
                            issues.append("Apple reminder copy changed: \(record.title)"); continue
                        }
                    } else {
                        // Older links have no title/rule baseline. Adopt only an exact DayOS match.
                        guard observedCopy == copyFingerprint(title: record.title, rules: rules) else {
                            issues.append("Apple reminder copy changed: \(record.title)"); continue
                        }
                    }
                    guard let apple = projection(item, link: link) else {
                        issues.append("Apple alarm changed in an unsupported way: \(record.title). Keep one absolute DayOS alarm or review it manually."); continue
                    }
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
                    let rules = rules ?? []
                    let currentRules = item.recurrenceRules ?? []
                    let recurrenceChanged = currentRules.count != rules.count || zip(currentRules, rules).contains { !$0.isEqual($1) }
                    let desiredCopy = copyFingerprint(title: record.title, rules: rules)
                    if merged != apple || link.baseline != merged || item.title != record.title || recurrenceChanged || linkedCopyFingerprint(item) != desiredCopy {
                        item.title = record.title
                        if merged.minute != apple.minute || merged.minute != link.baseline.minute { writeDate(merged.date, to: item) }
                        let desiredAlarm = merged.snoozeMinute.map { Date(timeIntervalSince1970: Double($0) * 60) } ?? merged.date
                        let observedAlarm = (item.alarms ?? []).first?.absoluteDate
                        if observedAlarm.map({ Int64(floor($0.timeIntervalSince1970 / 60)) }) != desiredAlarm.map({ Int64(floor($0.timeIntervalSince1970 / 60)) }) {
                            writeManagedAlarm(desiredAlarm, to: item)
                        }
                        if item.isCompleted != merged.done { item.isCompleted = merged.done }
                        guard let url = linkedURL(id, projection: merged, copyFingerprint: desiredCopy) else {
                            throw AppError(message: "Could not encode the DayOS reminder link.")
                        }
                        item.url = url
                        item.recurrenceRules = rules.isEmpty ? nil : rules
                        try eventStore.save(item, commit: true)
                    }
                    if record.appleLink != item.calendarItemIdentifier || record.appleCopyBaseline != desiredCopy {
                        var linked = record
                        linked.appleLink = item.calendarItemIdentifier
                        linked.appleCopyBaseline = desiredCopy
                        try store.persistEdit(linked)
                    }
                    verified.insert(id)
                } else if canWrite, !pending, !record.done, record.appleLink == nil {
                    let reminder = EKReminder(eventStore: eventStore); reminder.calendar = list
                    reminder.title = record.title
                    let desiredCopy = copyFingerprint(title: record.title, rules: rules)
                    guard let url = linkedURL(id, projection: local, copyFingerprint: desiredCopy) else {
                        throw AppError(message: "Could not encode the DayOS reminder link.")
                    }
                    reminder.url = url
                    reminder.recurrenceRules = rules
                    writeDate(local.date, to: reminder)
                    writeManagedAlarm(local.snoozeMinute.map { Date(timeIntervalSince1970: Double($0) * 60) } ?? local.date, to: reminder)
                    try eventStore.save(reminder, commit: true)
                    var linked = record
                    linked.appleLink = reminder.calendarItemIdentifier
                    linked.appleCopyBaseline = desiredCopy
                    try store.persistEdit(linked)
                    verified.insert(id)
                }
            } catch { verified.remove(id); issues.append("Could not sync \(record.title): \(error.localizedDescription)") }
        }
        covered = verified
        let missingSummary = missingOriginals.isEmpty ? "" : " · \(missingOriginals.count) missing — review before removing"
        status = issues.isEmpty ? "\(verified.count) linked · \(imported) changes imported" + missingSummary + (currentMode == .writer && !canWrite ? " · waiting for DayOS sync" : "") : "\(issues.count) issue(s) · " + issues[0] + missingSummary
    }
}


struct MissingAppleRemindersView: View {
    let store: AppStore
    @State private var selected: Record?
    @State private var message = ""

    var body: some View {
        List {
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            if store.appleReminders.missingOriginals.isEmpty {
                ContentUnavailableView("No missing reminders to review", systemImage: "checkmark.circle")
            }
            ForEach(store.appleReminders.missingOriginals) { record in
                VStack(alignment: .leading) {
                    Text(record.title)
                    Text(record.source).font(.caption).foregroundStyle(.secondary)
                    Button("Remove from DayOS…", role: .destructive) { selected = record }
                        .confirmationDialog("Remove this missing reminder from DayOS?", isPresented: Binding(
                            get: { selected?.id == record.id },
                            set: { if !$0 && selected?.id == record.id { selected = nil } }
                        ), titleVisibility: .visible) {
                            Button("Remove from DayOS", role: .destructive) {
                                Task {
                                    do { try await store.appleReminders.confirmMissing(record, store: store); message = "" }
                                    catch { message = error.localizedDescription }
                                }
                            }
                        } message: {
                            Text("DayOS could not find this reminder in your available lists. Confirm only if you deleted it in Reminders. Any separately linked DayOS copy will also be removed when its integration syncs.")
                        }
                }
            }
        }
        .navigationTitle("Missing Apple reminders")
        .task { await store.appleReminders.refresh(store: store, force: true) }
        .refreshable { await store.appleReminders.refresh(store: store, force: true) }
    }
}
