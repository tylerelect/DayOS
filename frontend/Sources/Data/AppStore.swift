import Foundation
import Observation
import DayCore
#if os(iOS)
import EventKit
import UIKit
#endif

@MainActor final class AppleImportBatch {
    fileprivate let workspaceVersion: UUID
    fileprivate let stateVersion: UInt64
    fileprivate var state: SyncState
    fileprivate var recordsByID: [String: Record]
    fileprivate var pendingByID: [String: Mutation]
    fileprivate var pendingIndices: [String: Int]
    fileprivate var unresolvedIDs: Set<String>

    fileprivate init(state: SyncState, workspaceVersion: UUID, stateVersion: UInt64) {
        self.state = state
        self.workspaceVersion = workspaceVersion
        self.stateVersion = stateVersion
        self.recordsByID = Dictionary(uniqueKeysWithValues: state.allRecords.map { ($0.id, $0) })
        self.pendingByID = Dictionary(grouping: state.pending, by: { $0.record.id }).compactMapValues(\.last)
        self.pendingIndices = Dictionary(state.pending.enumerated().map { ($0.element.record.id, $0.offset) }, uniquingKeysWith: { _, new in new })
        self.unresolvedIDs = Set(state.conflicts.values.filter { !$0.resolved }.flatMap { [$0.local.id, $0.server.id] })
    }

    fileprivate func stage(_ records: [Record]) {
        for record in records {
            let previousIndex = pendingIndices[record.id]
            let coalesces = previousIndex.map { !state.attempted.contains(state.pending[$0].id) && state.pending[$0].base == record.revision } ?? false
            let previousCount = state.pending.count
            state.edit(record, coalescingAt: previousIndex)
            guard state.records[record.id]?.purged != true, record.purged != true else { continue }
            if state.pending.count > previousCount { pendingIndices[record.id] = state.pending.count - 1 }
            let index = coalesces ? previousIndex : pendingIndices[record.id]
            if let index, state.pending.indices.contains(index), state.pending[index].record.id == record.id {
                pendingByID[record.id] = state.pending[index]
                recordsByID[record.id] = state.pending[index].record
            } else if let saved = state.records[record.id] { recordsByID[record.id] = saved }
        }
    }
}

@MainActor @Observable
final class AppStore {
    var recoveryBadgeCount: Int {
        (state.recoveryRequired == true ? 1 : 0) + (state.recoveryItems?.values.filter { $0.choice == nil }.count ?? 0)
    }
    let appleReminders = AppleReminderBridge()
    let calendarImport = CalendarImport()
    let appleCalendar = AppleCalendarExport()
    private let cache: LocalCache
    @ObservationIgnored private let syncWorker = SyncWorker()
    private(set) var state: SyncState
    private var projection: WorkspaceProjection
    @ObservationIgnored private(set) var stateVersion: UInt64 = 0
    @ObservationIgnored private var syncRequested = false
    private(set) var endpoint: String
    private var token: String
    private(set) var connected = false
    private(set) var syncing = false
    private(set) var workspaceVersion = UUID()
    private(set) var status = "Offline · local workspace"
    var notice: String?
    var postponeID: String?
    var reminderSnoozeID: String?
    var generating = false
    private(set) var macWorkers: [MacWorker] = []
    private(set) var macStatusChecked: Date?
    private(set) var macStatusError: String?
    var macActionError: String?
    var macActionBusy = false
    private let macWorkerID = UUID().uuidString.lowercased()
    private(set) var macRemoteEnabled = UserDefaults.standard.object(forKey: "DayOS.macRemoteEnabled") as? Bool ?? true
    func setMacRemoteEnabled(_ value: Bool) {
        macRemoteEnabled = value
        UserDefaults.standard.set(value, forKey: "DayOS.macRemoteEnabled")
        Task { await refreshMacStatus() }
    }
    var macWorkerAvailable: Bool { macWorkers.contains { $0.capability == "ready" && !$0.busy } }
    var macConnectionDescription: String {
        if endpoint.isEmpty { return "Pair DayOS with your server first." }
        if state.recoveryRequired == true { return "Sync paused. Review workspace recovery." }
        if !connected { return "Server unavailable. Check pairing or connection." }
        if let macStatusError { return macStatusError }
        if macStatusChecked == nil { return "Checking Mac availability…" }
        if macWorkerAvailable { return "Mac available — approve the request in DayOS on your Mac." }
        if macWorkers.contains(where: { $0.capability == "ready" }) { return "Mac connected, but busy generating an analysis." }
        if macWorkers.contains(where: { $0.capability == "unavailable" }) { return "Mac connected. Start its local MLX server." }
        if macWorkers.contains(where: { $0.capability == "disabled" }) { return "Remote analysis is disabled on the connected Mac." }
        return "No recent Mac connection. Open DayOS on your Mac and start MLX."
    }
    func sendMacCommand(_ command: MacCommand) async throws -> MacResponse {
        guard state.recoveryRequired != true, let history = state.history else { throw AppError(message: "Sync the paired workspace before sending an analysis command.") }
        let version = workspaceVersion
        do {
            let response = try await client().macAnalysis(command, history: history)
            guard version == workspaceVersion, state.recoveryRequired != true else { throw AppError(message: "Workspace changed. Review recovery.") }
            macWorkers = response.workers; macStatusChecked = Date(); macStatusError = nil
            return response
        } catch SyncTransportError.historyChanged {
            pauseAfterHistoryChange(); throw SyncTransportError.historyChanged
        }
    }
    func refreshMacStatus() async {
        guard connected, state.history != nil, state.recoveryRequired != true else { macWorkers = []; return }
        do {
            #if os(macOS)
            let ready = macRemoteEnabled ? (generating ? true : await PlanningEngine.mlxAvailable()) : false
            _ = try await sendMacCommand(MacCommand(action: "heartbeat", worker: macWorkerID, capability: macRemoteEnabled ? (ready ? "ready" : "unavailable") : "disabled", busy: generating))
            #else
            _ = try await sendMacCommand(MacCommand(action: "status"))
            #endif
        } catch {
            macWorkers = []; macStatusError = "Mac status unavailable: \(error.localizedDescription). Check the server version and connection."
        }
    }
    func claimMacRequest(_ request: Record) async throws -> Record {
        #if os(macOS)
        guard macRemoteEnabled, await PlanningEngine.mlxAvailable() else { throw AppError(message: "Start the local MLX server and enable remote analysis in Settings.") }
        _ = try await sendMacCommand(MacCommand(action: "heartbeat", worker: macWorkerID, capability: "ready", busy: false))
        let response = try await sendMacCommand(MacCommand(action: "claim", id: request.id, worker: macWorkerID))
        guard let claimed = response.record, MacAnalysisRequest.state(claimed).attempt != nil else { throw AppError(message: "The server did not confirm the claim.") }
        return claimed
        #else
        throw AppError(message: "Only a Mac can approve this request.")
        #endif
    }
    func finishMacRequest(_ request: Record, additions: [Record]? = nil, error: String? = nil) async throws {
        let attempt = MacAnalysisRequest.state(request).attempt
        let command = MacCommand(action: additions == nil ? "fail" : "complete", id: request.id, worker: macWorkerID, attempt: attempt, error: error, records: additions)
        do { _ = try await sendMacCommand(command) }
        catch let error as DayOSHTTPError where error.status == 409 { throw error }
        catch SyncTransportError.historyChanged { throw SyncTransportError.historyChanged }
        catch { _ = try await sendMacCommand(command) } // Same attempt; server completion is idempotent.
        await sync()
    }

    private(set) var tickPublishEnabled = false
    private(set) var tickStatusText = "Not checked"
    private(set) var calendarAutoImport = UserDefaults.standard.object(forKey: "DayOS.calendarAutoImport") as? Bool ?? true
    private(set) var calendarWritesEnabled = UserDefaults.standard.bool(forKey: "DayOS.calendarWritesEnabled")
    private(set) var mailAutoImport = UserDefaults.standard.bool(forKey: "DayOS.mailAutoImport")
    #if os(iOS)
    private(set) var backgroundSyncEnabled = UserDefaults.standard.bool(forKey: "DayOS.backgroundSync")
    private(set) var backgroundSyncStatus = ""

    func setBackgroundSync(_ enabled: Bool) {
        backgroundSyncEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "DayOS.backgroundSync")
        if enabled {
            Task { await scheduleBackgroundSync() }
        } else {
            BackgroundSync.cancel()
            backgroundSyncStatus = ""
        }
    }

    func scheduleBackgroundSync() async {
        guard backgroundSyncEnabled, !endpoint.isEmpty, !token.isEmpty,
              state.recoveryRequired != true else { return }
        guard UIApplication.shared.backgroundRefreshStatus == .available else {
            backgroundSyncStatus = "Background App Refresh is unavailable in this device’s settings."
            return
        }
        do {
            try await BackgroundSync.submit()
            if !backgroundSyncEnabled { BackgroundSync.cancel() }
            else { backgroundSyncStatus = "Background sync requested." }
        } catch {
            if backgroundSyncEnabled { backgroundSyncStatus = "Could not request background sync." }
        }
    }

    func runBackgroundSync() async {
        await scheduleBackgroundSync()
        guard backgroundSyncEnabled, !Task.isCancelled, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        await sync(writeLimit: 10)
        guard !Task.isCancelled, state.recoveryRequired != true else { return }
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            if calendarAutoImport || originalCalendarWrites {
                do { try await calendarImport.refresh(self) }
                catch { sourceStatus = "Calendar: \(error.localizedDescription)" }
            }
            if !Task.isCancelled && calendarWritesEnabled { await appleCalendar.refresh(store: self) }
        }
        guard !Task.isCancelled else { return }
        await refreshTaskNotifications()
        if !Task.isCancelled { await sync(writeLimit: 10) }
    }
    #endif

    private var sourceRefreshBusy = false
    private(set) var sourceStatus = "No source refresh yet"
    func setCalendarAuto(_ enabled: Bool) { calendarAutoImport = enabled; UserDefaults.standard.set(enabled, forKey: "DayOS.calendarAutoImport") }
    func setCalendarWrites(_ enabled: Bool) { calendarWritesEnabled = enabled; UserDefaults.standard.set(enabled, forKey: "DayOS.calendarWritesEnabled") }
    private(set) var showAllProfiles = UserDefaults.standard.object(forKey: "DayOS.showAllProfiles") as? Bool ?? true
    private(set) var shownProfiles: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "DayOS.shownProfiles") ?? ["School", "Work", "Personal"])
    func setShowAllProfiles(_ enabled: Bool) { showAllProfiles = enabled; UserDefaults.standard.set(enabled, forKey: "DayOS.showAllProfiles") }
    func setProfileVisible(_ profile: String, _ enabled: Bool) {
        if enabled { shownProfiles.insert(profile) } else { shownProfiles.remove(profile) }
        UserDefaults.standard.set(Array(shownProfiles), forKey: "DayOS.shownProfiles")
    }
    func profileIsVisible(_ record: Record) -> Bool {
        if showAllProfiles { return true }
        let profile = record.profile ?? (record.parent.flatMap { id in state.records[id]?.profile })
        return profile.map(shownProfiles.contains) ?? true
    }
    func setMailAuto(_ enabled: Bool) { mailAutoImport = enabled; UserDefaults.standard.set(enabled, forKey: "DayOS.mailAutoImport") }
    func refreshTickStatus() async {
        do {
            let status = try await client().tickStatus()
            tickPublishEnabled = status.publishEnabled == true
            tickStatusText = status.enabled
                ? status.message + (status.lastSuccess.isEmpty ? "" : " · Last success: " + status.lastSuccess)
                : "Not configured on server"
        } catch {
            tickPublishEnabled = false
            tickStatusText = "Unavailable · \(error.localizedDescription)"
        }
    }

    func refreshTickNow() async {
        do {
            let status = try await client().tickRefresh()
            tickStatusText = status.enabled ? status.message : "Not configured on server"
            for _ in 0..<10 {
                try await Task.sleep(for: .seconds(1))
                let current = try await client().tickStatus()
                tickStatusText = current.enabled ? current.message : "Not configured on server"
                if !current.running && current.message != "Refresh queued" { break }
            }
            await sync()
        } catch { tickStatusText = error.localizedDescription }
    }
    func tickPublishProjects() async throws -> [TickPublishProject] {
        try await client().tickPublishProjects()
    }

    func publishTickCopy(_ approved: Record, project: String) async throws -> TickPublishStatus {
        guard !syncing, tickPublishEnabled, state.recoveryRequired != true, let history = state.history,
              state.records[approved.id] == approved, approved.appleIssue == nil,
              !unresolved.contains(where: { $0.local.id == approved.id || $0.server.id == approved.id }),
              !state.pending.contains(where: { $0.record.id == approved.id }) else {
            throw AppError(message: "Sync the task, then reopen this preview to confirm the current version.")
        }
        syncing = true
        defer { syncing = false }
        do {
            return try await client().publishTickCopy(approved, project: project, history: history)
        } catch SyncTransportError.historyChanged {
            pauseAfterHistoryChange()
            throw AppError(message: "The workspace changed. Review Recovery before publishing.")
        }
    }

    var originalReminderSyncEnabled = UserDefaults.standard.bool(forKey: "DayOS.originalReminders") {
        didSet { UserDefaults.standard.set(originalReminderSyncEnabled, forKey: "DayOS.originalReminders") }
    }
    var originalCalendarWrites = UserDefaults.standard.bool(forKey: "DayOS.originalCalendarWrites") {
        didSet { UserDefaults.standard.set(originalCalendarWrites, forKey: "DayOS.originalCalendarWrites") }
    }

    func reconcileApple(_ remote: Record, writer: Bool, batch: AppleImportBatch? = nil, reconcileAlert: ((inout Record) throws -> Void)? = nil, apply: (Record) throws -> Record?, remove: (Record) throws -> Void) throws {
        if let batch, batch.workspaceVersion != workspaceVersion || batch.stateVersion != stateVersion { return }
        let workingState = batch?.state ?? state
        let hasConflict = batch?.unresolvedIDs.contains(remote.id) ?? unresolved.contains(where: { $0.local.id == remote.id || $0.server.id == remote.id })
        guard workingState.recoveryRequired != true, !syncing, !hasConflict else { return }
        let pending: Mutation?
        if let batch { pending = batch.pendingByID[remote.id] }
        else { pending = state.pending.last { $0.record.id == remote.id } }
        guard endpoint.isEmpty || pending == nil else { return }
        func digest(_ record: Record) throws -> String {
            Capture.stableID("baseline", String(decoding: try JSONEncoder().encode(record.originalAppleValues), as: UTF8.self))
        }
        let observed = try digest(remote)
        guard var local = pending?.record ?? batch?.recordsByID[remote.id] ?? state.records[remote.id] else {
            var imported = remote
            imported.appleBaseline = observed
            if let batch { batch.stage([imported]) } else { try persistEdit(imported) }
            return
        }
        // A copy decision is not permission to overwrite the separately linked original.
        guard !local.hasCalendarCopyReview, local.purged != true, !blockedRecordIDs.contains(local.id) else { return }
        let current = try digest(local)
        let canWrite = writer && (endpoint.isEmpty || connected)
        let before = local
        local.appleRecurringReminder = remote.appleRecurringReminder
        local.appleRecurringEvent = remote.appleRecurringEvent
        var acknowledged = remote
        var history: Record?
        switch AppleReconciliation.decide(local, current: current, observed: observed, canWrite: canWrite) {
        case .importApple:
            if AppleReconciliation.shouldArchiveCompletion(before, next: remote, current: current) {
                let id = Capture.stableID("reminder-completion", local.id + "|" + local.due)
                let existing: Record?
                let queued: Mutation?
                if let batch { existing = batch.recordsByID[id]; queued = batch.pendingByID[id] }
                else { existing = state.records[id]; queued = state.pending.last(where: { $0.record.id == id }) }
                if existing == nil && queued == nil {
                    var completed = Record(id: id, kind: "task", title: local.title, body: local.body,
                                           project: local.project, due: local.due, done: true,
                                           source: "Apple Reminder completion", created: local.completedAt ?? Date().ISO8601Format())
                    completed.profile = local.profile
                    completed.completedAt = local.completedAt
                    completed.appleCompletionOf = local.id
                    history = completed
                }
            }
            acceptAppleValues(remote, into: &local)
            local.deleted = false
            local.appleDeleteRequested = nil
            local.appleBaseline = observed
        case .removeApple:
            try remove(local)
            local.appleOriginalRemoved = true
            if local.appleLink == nil {
                local.appleDeleteRequested = nil
                local.appleDeleteSeries = nil
            }
        case .writeApple:
            if let refreshed = try apply(local) {
                acknowledged = refreshed
                acceptAppleValues(refreshed, into: &local)
                local.appleBaseline = try digest(refreshed)
            } else {
                local.appleBaseline = current
            }
        case .wait:
            return
        case .conflict:
            // Repeated scans of the same unresolved Apple version must not create more edits.
            if local.appleObserved == observed, local.appleResolution == nil, local.appleIssue != nil,
               local.appleRecurringEvent == before.appleRecurringEvent, local.appleRecurringReminder == before.appleRecurringReminder { return }
            local.appleObserved = observed
            local.appleResolution = nil
            // Keep the comparison short and the original values in their respective stores.
            if local.deleted && local.appleRecurringReminder == true && local.appleDeleteSeries != true {
                local.appleIssue = "Confirm removal of the entire Apple Reminders series."
            } else {
                local.appleIssue = local.deleted
                    ? "Apple changed since the last sync. Review this item before removing it."
                    : remote.originalAppleDifferences(from: local).joined(separator: "\n").prefix(1800).description
            }
            if local != before {
                if let batch { batch.stage([local]) } else { try persistEdit(local) }
            }
            return
        }
        local.source = acknowledged.source
        local.appleIdentity = acknowledged.appleIdentity
        if reconcileAlert != nil, let oldContainer = before.appleContainer, oldContainer != acknowledged.appleContainer {
            // A moved original must establish a new list-specific alarm baseline.
            local.appleAlarmBaseline = ""; local.appleAlarmReview = ""
        }
        local.appleContainer = acknowledged.appleContainer
        local.appleRecurringEvent = acknowledged.appleRecurringEvent
        local.appleFutureEvents = nil
        local.appleObserved = nil
        local.appleIssue = nil
        local.appleResolution = nil
        if !local.deleted, canWrite, let reconcileAlert { try reconcileAlert(&local) }
        if local != before {
            if let batch { batch.stage(history.map { [$0, local] } ?? [local]) }
            else if let history { try persistEdits([history, local]) }
            else { try persistEdit(local) }
        }
    }

    private func acceptAppleValues(_ observed: Record, into local: inout Record) {
        local.title = observed.title
        local.body = observed.body
        if local.kind == "event" {
            local.start = observed.start
            local.end = observed.end
            // Legacy records may intentionally leave this field unspecified. Apple’s
            // `false` is not evidence that the old DayOS value was explicitly false.
            if local.allDay != nil || observed.allDay == true { local.allDay = observed.allDay }
            local.calendarOverride = nil
        } else {
            local.due = observed.due
            local.done = observed.done
        }
    }

    var appleConflicts: [Record] { projection.appleIssues }
    var conflictAttentionCount: Int { projection.conflictAttentionCount }
    var allWorkspaceRecords: [Record] { projection.all }
    var pendingRecordIDs: Set<String> { projection.pendingRecordIDs }
    var blockedRecordIDs: Set<String> { projection.blockedRecordIDs }

    func refreshSources() async {
        guard !sourceRefreshBusy, state.recoveryRequired != true else { return }; sourceRefreshBusy = true; defer { sourceRefreshBusy = false }
        var messages: [String] = []
        if calendarAutoImport || originalCalendarWrites { do { try await calendarImport.refresh(self); messages.append("Apple Calendar checked") } catch { messages.append("Apple Calendar: \(error.localizedDescription)") } }
        await appleCalendar.refresh(store: self)
        #if os(macOS)
        if mailAutoImport { do { let n = try importRecords(try await MailImport.read()); messages.append("Mail: \(n) changes") } catch { messages.append("Mail: \(error.localizedDescription)") } }
        #endif
        if !messages.isEmpty { sourceStatus = messages.joined(separator: " · ") }
        await refreshTickStatus()
    }
    @ObservationIgnored private var reminderRefreshBusy = false
    @ObservationIgnored private var reminderRefreshQueued = false
    @ObservationIgnored private var reminderRefreshForce = false
    func refreshTaskNotifications(force: Bool = false) async {
        if reminderRefreshBusy { reminderRefreshQueued = true; reminderRefreshForce = reminderRefreshForce || force; return }
        reminderRefreshBusy = true
        defer {
            reminderRefreshBusy = false
            if reminderRefreshQueued {
                let nextForce = reminderRefreshForce
                reminderRefreshQueued = false; reminderRefreshForce = false
                Task { await self.refreshTaskNotifications(force: nextForce) }
            }
        }
        let workspace = workspaceVersion
        let previousCoverage = appleReminders.covered
        await appleReminders.refresh(store: self, force: force)
        guard workspace == workspaceVersion, TaskReminders.enabled else { return }
        // A verified alarm from an earlier scan is not proof that an unacknowledged
        // paired mutation (or an offline writer) is represented in Apple.
        let pending = pendingRecordIDs
        let localFallback = reminderRecords.filter { record in
            (!endpoint.isEmpty && (!connected || pending.contains(record.id))) || !appleReminders.covers(record)
        }
        await TaskReminders.refresh(records: localFallback, force: force || previousCoverage != appleReminders.covered)
    }
    func refreshAppleCalendar() async { await appleCalendar.refresh(store: self) }
    var records: [Record] { projection.visible }
    var reminderRecords: [Record] {
        guard state.recoveryRequired != true else { return [] }
        return records.filter { $0.kind == "task" && !blockedRecordIDs.contains($0.id) && !pendingPurges.contains($0.id) && $0.appleIssue == nil }
    }
    var unresolved: [Conflict] { projection.unresolved }
    var activeOverview: Record? {
        let overviews = records.filter { $0.kind == "overview" }.sorted { $0.created > $1.created }
        let selected = records.first { $0.id == "active-overview" }?.body
        return overviews.first { $0.id == selected } ?? overviews.first
    }
    init() throws {
        let localCache = try LocalCache()
        let loaded = try localCache.load()
        cache = localCache; state = loaded; projection = WorkspaceProjection(state: loaded)
        endpoint = UserDefaults.standard.string(forKey: "DayOS.endpoint") ?? ""
        token = try Keychain.read()
        if state.recoveryRequired == true { status = "Sync paused · review workspace recovery" }
    }
    // Persist the complete next state before publishing it to SwiftUI.
    private func publish(_ next: SyncState, projection prepared: WorkspaceProjection) {
        stateVersion &+= 1
        if projection != prepared { projection = prepared }
        state = next
    }
    private func commit(_ next: SyncState) throws {
        guard next != state else { return }
        try cache.save(next)
        let projectionChanged = next.records != state.records || next.pending != state.pending || next.conflicts != state.conflicts
        publish(next, projection: projectionChanged ? WorkspaceProjection(state: next) : projection)
    }
    // Prepare the JSON/diff and read model away from the UI actor. Only SwiftData's
    // final transaction stays on its owning actor. Reapply to the latest state if a user edits during preparation.
    private func commitSync<T: Sendable>(_ transform: @escaping @Sendable (inout SyncState) -> T) async throws -> T {
        for _ in 0..<3 {
            guard state.recoveryRequired != true else { throw SyncTransportError.historyChanged }
            let base = state, generation = stateVersion
            let (proposed, plan, prepared, result) = try await Task.detached(priority: .utility) {
                var next = base
                let result = transform(&next)
                return (next, try LocalCache.prepare(from: base, to: next), WorkspaceProjection(state: next), result)
            }.value
            guard generation == stateVersion else { continue }
            if proposed != state {
                try cache.apply(plan, state: proposed)
                publish(proposed, projection: prepared)
            }
            return result
        }
        // Bounded retries: ongoing local editing must not starve durable acknowledgments.
        guard state.recoveryRequired != true else { throw SyncTransportError.historyChanged }
        var next = state; let result = transform(&next); try commit(next); return result
    }
    func beginAppleImportBatch() -> AppleImportBatch { AppleImportBatch(state: state, workspaceVersion: workspaceVersion, stateVersion: stateVersion) }
    func finishAppleImportBatch(_ batch: AppleImportBatch) throws {
        guard batch.workspaceVersion == workspaceVersion, batch.stateVersion == stateVersion else { throw AppError(message: "Workspace changed during Calendar import.") }
        guard batch.state != state else { return }
        try commit(batch.state)
        requestSync()
    }
    func requestSync() {
        guard !endpoint.isEmpty, !state.pending.isEmpty, !syncRequested, !syncing, !calendarImport.isBusy else { return }
        syncRequested = true
        Task {
            await Task.yield()
            syncRequested = false
            await sync()
        }
    }
    func configure(endpoint text: String, token key: String) async throws {
        let url = try APIClient.validatedURL(text)
        guard !syncing else { throw AppError(message: "Wait for the current sync to finish.") }
        syncing = true; defer { syncing = false }
        guard endpoint.isEmpty || (try? APIClient.validatedURL(endpoint)) == url else { throw AppError(message: "This local workspace is already paired with another server. Do not send its private data elsewhere. Use the original server address or a fresh installation.") }
        guard key.count >= 32 else { throw AppError(message: "Enter the device token created on your server.") }
        _ = try await APIClient(endpoint: url, token: key).changes(after: 0)
        try Keychain.save(key); token = key; endpoint = url.absoluteString
        UserDefaults.standard.set(endpoint, forKey: "DayOS.endpoint")
    }
    func configureLocalPairing() async {
        #if os(iOS)
        guard let file = Bundle.main.url(forResource: "LocalPairing", withExtension: "plist") else { return }
        do {
            let data = try Data(contentsOf: file)
            struct Pairing: Decodable { let endpoint: String; let token: String }
            let pairing = try PropertyListDecoder().decode(Pairing.self, from: data)
            let url = try APIClient.validatedURL(pairing.endpoint)
            guard token != pairing.token || (try? APIClient.validatedURL(endpoint)) != url else { return }
            try await configure(endpoint: pairing.endpoint, token: pairing.token)
        } catch {
            status = "Pairing failed · \(error.localizedDescription)"
        }
        #endif
    }
    private func client() throws -> APIClient {
        guard !endpoint.isEmpty, !token.isEmpty else { throw AppError(message: "Not paired") }
        return APIClient(endpoint: try APIClient.validatedURL(endpoint), token: token)
    }
    // The throwing path lets draft editors keep errors inline instead of presenting a global alert.
    func persistEdit(_ record: Record) throws {
        try persistEdits([record])
    }
    func persistEdits(_ records: [Record]) throws {
        guard !records.contains(where: { state.records[$0.id]?.purged == true || $0.purged == true }) else {
            throw AppError(message: "This item was permanently removed.")
        }
        // A conversion is pinned to its authoritative revision. Do not coalesce or
        // queue successors until its receipt arrives (including bridge refreshes).
        guard !records.contains(where: { updated in state.pending.contains { $0.record.id == updated.id && $0.record.conversionIntent != nil } }) else {
            throw AppError(message: "Wait for the pending type conversion to sync before editing this item.")
        }
        var next = state
        var pendingIndices = Dictionary(next.pending.enumerated().map { ($0.element.record.id, $0.offset) }, uniquingKeysWith: { _, new in new })
        for record in records {
            let previousCount = next.pending.count
            next.edit(record, coalescingAt: pendingIndices[record.id])
            if next.pending.count > previousCount { pendingIndices[record.id] = next.pending.count - 1 }
        }
        let previousRecords = Dictionary(uniqueKeysWithValues: state.allRecords.map { ($0.id, $0) })
        let changedReminder = records.contains { updated in
            guard updated.kind == "task" || previousRecords[updated.id]?.kind == "task" else { return false }
            if previousRecords[updated.id]?.kind != updated.kind { return true }
            guard let previous = previousRecords[updated.id] else { return true }
            return previous.done != updated.done || previous.deleted != updated.deleted || TaskReminders.stamp(previous) != TaskReminders.stamp(updated) || previous.appleApproved != updated.appleApproved || previous.appleTarget != updated.appleTarget
        }
        try commit(next)
        requestSync()
        if changedReminder { Task { await refreshTaskNotifications(force: true) } }
    }
    @discardableResult func edit(_ record: Record) -> Bool {
        do { try persistEdit(record); return true }
        catch { notice = "Could not save: \(error.localizedDescription)"; return false }
    }
    func canEditCurrent(_ record: Record) -> Bool {
        state.recoveryRequired != true && record.conversionIntent == nil && !record.deleted && record.purged != true && record.appleIssue == nil && !blockedRecordIDs.contains(record.id) && !pendingPurges.contains(record.id) && records.contains(record)
    }
    func canActOnReminder(_ record: Record) -> Bool {
        record.kind == "task" && !record.done && canEditCurrent(record)
    }
    @discardableResult func toggleReminderCompletion(_ record: Record) -> Bool {
        guard record.kind == "task", canEditCurrent(record) else { notice = "Task changed or needs review."; return false }
        if !record.done { return applyReminderAction(record, delete: false) }
        var updated = record; updated.done = false
        return edit(updated)
    }
    @discardableResult func applyReminderAction(_ record: Record, delete: Bool) -> Bool {
        guard canActOnReminder(record) else { notice = "Task changed or needs review."; return false }
        var updated = delete ? record.confirmedDeletion : record
        if !delete { updated.done = true; updated.reminderSnoozedUntil = "" }
        guard edit(updated) else { return false }
        Task { await refreshTaskNotifications(force: true) }
        return true
    }
    @discardableResult func snoozeReminder(_ record: Record, until: Date?) -> Bool {
        guard canActOnReminder(record), until.map({ $0 > Date() }) ?? true else { return false }
        var updated = record
        updated.reminderSnoozedUntil = until.map { $0.ISO8601Format() } ?? ""
        guard edit(updated) else { return false }
        Task { await refreshTaskNotifications(force: true) }
        return true
    }
    // An editor opened before recovery must not overwrite the restored workspace.
    func saveDraft(_ record: Record, workspaceVersion: UUID) -> Bool {
        guard state.recoveryRequired != true else {
            notice = "Workspace recovery is required before saving this draft."
            return false
        }
        guard self.workspaceVersion != workspaceVersion else { return edit(record) }
        do {
            var next = state
            next.preserveOpenDraft(record)
            try commit(next)
            notice = "This form was opened before workspace recovery. Your draft is saved in Recovery for review."
            return true
        } catch {
            notice = "Could not preserve the draft: \(error.localizedDescription)"
            return false
        }
    }
    // Stable import IDs preserve local revisions, calendar overrides and deletion tombstones.
    func importRecords(_ incoming: [Record]) throws -> Int {
        var next = state; let existing = Dictionary(uniqueKeysWithValues: next.allRecords.map { ($0.id, $0) }); var count = 0
        var pendingIndices = Dictionary(next.pending.enumerated().map { ($0.element.record.id, $0.offset) }, uniquingKeysWith: { _, new in new })
        for var r in incoming {
            r.fitImportedTextToWireLimits()
            if let old = existing[r.id] {
                if old.deleted { continue }
                if old.kind == "event" && old.calendarOverride == true { continue }
                r.revision = old.revision; r.created = old.created; r.completedAt = old.completedAt
                r.profile = old.profile; r.recurrence = old.recurrence; r.appleLink = old.appleLink; r.appleApproved = old.appleApproved; r.appleTarget = r.appleTarget ?? old.appleTarget
                if old.kind == "event", old.allDay == nil, r.allDay == false { r.allDay = nil }
                if r.kind == "source" { r.project = old.project }
                guard r != old else { continue }
                // Don't silently replace a user-edited imported record. Preserve the source as a separate capture if needed.
                if old.source != r.source { continue }
            } else if let old = next.records[r.id], old.deleted { continue }
            let index = pendingIndices[r.id]
            let previousCount = next.pending.count
            next.edit(r, coalescingAt: index)
            if next.pending.count > previousCount { pendingIndices[r.id] = next.pending.count - 1 }
            count += 1
        }
        if count > 0 { try commit(next); requestSync() }
        return count
    }
    func saveGeneration(_ records: [Record], overview: Record) throws {
        var next = state
        var pendingIndices = Dictionary(next.pending.enumerated().map { ($0.element.record.id, $0.offset) }, uniquingKeysWith: { _, new in new })
        for var record in records {
            record.fitImportedTextToWireLimits()
            let previousCount = next.pending.count
            next.edit(record, coalescingAt: pendingIndices[record.id])
            if next.pending.count > previousCount { pendingIndices[record.id] = next.pending.count - 1 }
        }
        var setting = self.records.first { $0.id == "active-overview" } ??
            Record(id: "active-overview", kind: "setting", title: "Active overview")
        setting.body = overview.id
        next.edit(setting, coalescingAt: pendingIndices[setting.id])
        try commit(next)
        requestSync()
    }
    func selectOverview(_ r: Record) {
        var setting = records.first { $0.id == "active-overview" } ?? Record(id: "active-overview", kind: "setting", title: "Active overview")
        setting.body = r.id; _ = edit(setting)
    }
    // Pull first, persist attempted IDs, flush a bounded batch, then pull remote changes again.
    func sync(writeLimit: Int = 100, preparingCalendarImport: Bool = false) async {
        guard !syncing, (!calendarImport.isBusy || preparingCalendarImport), state.recoveryRequired != true, !endpoint.isEmpty, !token.isEmpty else { return }
        let priorReminders = reminderRecords.map { ($0.id, TaskReminders.stamp($0)) }
        let priorMap = Dictionary(uniqueKeysWithValues: priorReminders)
        syncing = true; defer {
            syncing = false
            let currentMap = Dictionary(uniqueKeysWithValues: reminderRecords.map { ($0.id, TaskReminders.stamp($0)) })
            if priorMap != currentMap { Task { await self.refreshTaskNotifications(force: true) } }
        }
        do {
            let api = try client()
            if state.needsHistoryOnboarding {
                _ = try await api.changes(after: 0)
                try pauseForRecovery()
                return
            }
            try await pull(api)
            // Durably freeze the whole write window once. This avoids one SwiftData save per
            // 24 records while keeping every unsent payload immutable and replayable.
            let frozen = state.pendingBatch(limit: writeLimit)
            if !frozen.isEmpty, state.history != nil {
                var marked = state; marked.markAttempted(frozen); try commit(marked)
                var offset = 0
                var acknowledged: [(Mutation, SyncResult)] = []
                var denied: [(Mutation, RecoveryItem.Rejection, String?)] = []
                var failure: Error?
                var pushHistory = state.history
                while offset < frozen.count {
                    do {
                        try Task.checkCancellation()
                        let end = min(offset + 48, frozen.count)
                        let batch = Array(frozen[offset..<end])
                        guard let history = pushHistory else { break }
                        let sent = await syncWorker.send(batch, using: api, history: history)
                        pushHistory = sent.history
                        acknowledged.append(contentsOf: sent.acknowledged)
                        denied.append(contentsOf: sent.denied.map { ($0.mutation, $0.rejection, $0.reason) })
                        if state.recoveryRequired == true {
                            failure = SyncTransportError.historyChanged
                        } else if let sendFailure = sent.failure {
                            switch sendFailure {
                            case .historyChanged: failure = SyncTransportError.historyChanged
                            case .cancelled: failure = CancellationError()
                            case .request(let message): failure = AppError(message: message)
                            }
                        }
                        if failure == nil, offset + batch.count < frozen.count { await Task.yield() }
                        offset = end
                    } catch { failure = error }
                    if failure != nil { break }
                    await Task.yield()
                }
                // Apply all receipts in one durable transaction. Unanswered IDs remain
                // attempted and immutable, so cancellation or a lost response is replayable.
                if !acknowledged.isEmpty || !denied.isEmpty {
                    let acknowledgedBatch = acknowledged
                    let deniedBatch = denied
                    let count = try await commitSync { next in
                        next.acceptBatch(acknowledgedBatch)
                        return deniedBatch.reduce(0) { $0 + next.quarantine($1.0, rejection: $1.1, reason: $1.2) }
                    }
                    if count > 0 { notice = "\(count) edit(s) moved to Recovery for review. Other records can still sync." }
                }
                if let failure { throw failure }
            }
            try await pull(api)
            if !connected { connected = true }
            let message = "Synced \(Date().formatted(date: .omitted, time: .shortened))"
            if status != message { status = message }
        } catch SyncTransportError.historyChanged {
            pauseAfterHistoryChange()
        } catch is CancellationError { } catch { connected = false; status = "Offline or sync unavailable · \(error.localizedDescription)" }
    }
    private func pull(_ api: APIClient) async throws {
        var more = true
        while more {
            try Task.checkCancellation()
            let page = try await syncWorker.changes(using: api, after: state.cursor, history: state.history)
            guard page.reset != true else { throw SyncTransportError.historyChanged }
            if page.cursor == state.cursor && page.changes.isEmpty && page.history == state.history && !page.more { return }
            _ = try await commitSync { $0.apply(page) }
            more = page.more
        }
    }
    private(set) var pendingPurges: Set<String> = []
    @ObservationIgnored private var purgeTickets: [String: UUID] = [:]
    func schedulePurge(_ record: Record) { scheduleCleanup([record]) }
    func scheduleCleanup(_ records: [Record], before: String? = nil, completed: Bool = false) {
        let selected = records.filter { $0.purged != true && !pendingPurges.contains($0.id) && ($0.deleted || (completed && $0.kind == "task" && $0.done)) }
        guard !selected.isEmpty else { return }
        let ticket = UUID(), version = workspaceVersion
        for record in selected { pendingPurges.insert(record.id); purgeTickets[record.id] = ticket }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self else { return }
            for record in selected where self.purgeTickets[record.id] == ticket {
                self.pendingPurges.remove(record.id); self.purgeTickets.removeValue(forKey: record.id)
                guard self.workspaceVersion == version else { continue }
                await self.purge(record, before: before, completed: completed)
            }
        }
    }
    func undoPurge(_ id: String) {
        pendingPurges.remove(id); purgeTickets.removeValue(forKey: id)
    }
    func purge(_ record: Record, before: String? = nil, completed: Bool = false) async {
        guard !syncing, connected, state.recoveryRequired != true, let history = state.history,
              state.records[record.id] == record, (record.deleted || (completed && record.kind == "task" && record.done)), record.purged != true,
              !state.pending.contains(where: { $0.record.id == record.id }),
              !unresolved.contains(where: { $0.local.id == record.id || $0.server.id == record.id }),
              !state.recoveryQueue.contains(where: { $0.local.id == record.id }) else {
            notice = "Sync and resolve any pending changes before permanently removing this item."
            return
        }
        let workspace = workspaceVersion
        syncing = true
        defer { syncing = false }
        do {
            let result = try await client().purge(id: record.id, expected: record.revision, history: history, before: before, completed: completed)
            guard workspace == workspaceVersion, let removed = result.record, removed.id == record.id,
                  removed.deleted, removed.purged == true else {
                notice = "The workspace changed. Refresh before reviewing this item again."
                return
            }
            var next = state
            next.history = result.history
            next.applyRecord(removed)
            try commit(next)
        } catch SyncTransportError.historyChanged {
            pauseAfterHistoryChange()
        } catch {
            notice = "Could not permanently remove this item. Refresh and resolve linked Apple items or conflicts first."
        }
    }

    func compactStorage() async {
        guard !syncing, connected, state.pending.isEmpty, state.recoveryRequired != true, let history = state.history else { notice = "Sync before compacting storage."; return }
        syncing = true; defer { syncing = false }
        do { try await client().compact(history: history); notice = "Server database compacted. Local storage reuses freed space after sync." }
        catch SyncTransportError.historyChanged { pauseAfterHistoryChange() }
        catch { notice = "Could not compact server storage. Retry later." }
    }
    func resolve(_ c: Conflict, choice: String) async {
        guard !syncing, state.recoveryRequired != true, let history = state.history else {
            notice = "Sync is unavailable. Check the connection or review workspace recovery."
            return
        }
        guard state.conflicts[c.id] == c else {
            notice = "This conflict changed. Review the current versions before choosing."
            return
        }
        syncing = true; defer { syncing = false }
        do {
            let result = try await client().resolve(Resolution(id: c.id, choice: choice, expected: c.server.revision), history: history)
            var next = state; next.applyResolution(result); try commit(next)
            if result.conflict?.resolved != true { notice = "The server version changed. Review the updated differences." }
        } catch SyncTransportError.historyChanged {
            pauseAfterHistoryChange()
        } catch let error as DayOSHTTPError where error.status == 400 || error.status == 409 {
            notice = "Resolution not saved: \(error.localizedDescription). Refreshing the current versions."
            // Runs after this call's defer clears `syncing`, so sync() is not refused.
            Task { await self.sync() }
        } catch { notice = "Resolution not saved: \(error.localizedDescription)" }
    }

    private func pauseForRecovery() throws {
        var next = state
        next.recoveryRequired = true
        try commit(next)
        connected = false
        status = "Sync paused · review workspace recovery"
    }

    private func pauseAfterHistoryChange() {
        do { try pauseForRecovery() }
        catch {
            connected = false
            state.recoveryRequired = true
            stateVersion &+= 1
            status = "Sync paused · could not save recovery state"
            notice = error.localizedDescription
        }
    }

    func loadRestoredWorkspace() async {
        guard !syncing, state.recoveryRequired == true else { return }
        syncing = true
        defer { syncing = false }
        do {
            let api = try client()
            var snapshot = SyncState()
            var more = true
            while more {
                try Task.checkCancellation()
                let page = try await api.changes(after: snapshot.cursor, history: snapshot.history)
                guard page.reset != true else { throw SyncTransportError.historyChanged }
                snapshot.apply(page)
                more = page.more
            }
            var next = state
            next.reconcile(with: snapshot)
            try commit(next)
            workspaceVersion = UUID()
            TaskReminders.rotateWorkspaceProof()
            connected = true
            status = "Workspace loaded · review recovered versions"
        } catch SyncTransportError.historyChanged {
            notice = "Server history changed while loading. Your workspace is still preserved; try again."
        } catch is CancellationError {
        } catch {
            notice = "Could not load the workspace: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func chooseRecovery(_ item: RecoveryItem, choice: RecoveryItem.Choice, shown: Record?, replacement: Record? = nil) -> Bool {
        do {
            var next = state
            guard next.chooseRecovery(item.id, choice: choice, shown: shown, replacement: replacement) else {
                notice = "This record changed or has a pending edit. Review the current version and try again."
                return false
            }
            try commit(next)
            return true
        } catch {
            notice = "Could not save your recovery choice: \(error.localizedDescription)"
            return false
        }
    }
}
