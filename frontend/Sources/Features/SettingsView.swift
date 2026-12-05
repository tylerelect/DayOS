import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import DayCore

struct SettingsView: View {
    let store: AppStore
    var embedded = false
    var page: NativeNavigation.SettingsPage? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var endpoint = ""
    @State private var token = ""
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var fileKind = "chat"
    @State private var working = false
    @State private var captureDraft: CaptureDraft?
    @State private var status = ""
    @State private var notificationStatus = ""
    @State private var revertingNotificationToggle = false
    @State private var notificationChangeID = UUID()
    @State private var reminders = TaskReminders.enabled
    @AppStorage("DayOS.mode") private var mode = "School"
    var body: some View {
        if let page { detail(page) }
        else if embedded { settingsForm }
        else {
            NavigationStack { settingsForm.modifier(SyncToolbar(store: store)) }
            #if os(macOS)
            .frame(minWidth: 320, minHeight: 400)
            #endif
        }
    }
    private typealias Page = NativeNavigation.SettingsPage
    @ViewBuilder private func link(_ page: Page, icon: String) -> some View {
        if embedded {
            NavigationLink(value: NativeNavigation.Route.settings(page)) { Label(page.rawValue, image: icon) }
        } else {
            NavigationLink(value: page) { Label(page.rawValue, image: icon) }
        }
    }
    private var settingsForm: some View {
        List {
            Section("Sync status") {
                SyncStatusBar(store: store, detailed: true)
                link(.pairing, icon: "rotate-ccw")
            }
            Section("Appearance") { link(.theme, icon: "cog") }
            Section("Storage") { NavigationLink { StorageCleanupView(store: store) } label: { Label("Storage cleanup", image: "trash") } }
            Section("Workspace") {
                if embedded {
                    NavigationLink(value: NativeNavigation.Route.section(.conflicts)) {
                        Label("Conflicts", image: "git-merge")
                    }.badge(store.conflictAttentionCount)
                    NavigationLink(value: NativeNavigation.Route.section(.recovery)) {
                        Label("Recovery", image: "rotate-ccw")
                    }.badge(store.recoveryBadgeCount)
                    NavigationLink(value: NativeNavigation.Route.section(.trash)) { Label("Recently Deleted", image: "trash") }
                } else {
                    NavigationLink { ConflictView(store: store).navigationTitle("Conflicts") } label: { Label("Conflicts", image: "git-merge") }.badge(store.conflictAttentionCount)
                    NavigationLink { RecoveryView(store: store).navigationTitle("Recovery") } label: { Label("Recovery", image: "rotate-ccw") }.badge(store.recoveryBadgeCount)
                    NavigationLink { RecentlyDeletedView(store: store).navigationTitle("Recently Deleted") } label: { Label("Recently Deleted", image: "trash") }
                }
            }
            Section("Import & pairing") {
                link(.calendar, icon: "calendar-days")
                link(.ticktick, icon: "list-todo")
                link(.reminders, icon: "list-todo")
                link(.chat, icon: "inbox")
                link(.capture, icon: "inbox")
                #if os(macOS)
                link(.mail, icon: "inbox")
                #endif
            }
            Section("Preferences") {
                Toggle("Show all profiles", isOn: Binding(get: { store.showAllProfiles }, set: { store.setShowAllProfiles($0) }))
                Toggle("Show School", isOn: Binding(get: { store.shownProfiles.contains("School") }, set: { store.setProfileVisible("School", $0) })).disabled(store.showAllProfiles)
                Toggle("Show Work", isOn: Binding(get: { store.shownProfiles.contains("Work") }, set: { store.setProfileVisible("Work", $0) })).disabled(store.showAllProfiles)
                Toggle("Show Personal", isOn: Binding(get: { store.shownProfiles.contains("Personal") }, set: { store.setProfileVisible("Personal", $0) })).disabled(store.showAllProfiles)
                Picker("Mode", selection: $mode) {
                    ForEach(["School", "Work", "Personal"], id: \.self) { Text($0) }
                }
                link(.notifications, icon: "cog")
                link(.intelligence, icon: "layout-dashboard")
                link(.macAnalysis, icon: "layout-dashboard")
            }
        }
        .navigationTitle("Settings")
        .navigationDestination(for: Page.self) { page in detail(page) }
        .toolbar {
            if !embedded { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    // Keep import state on the hub so asynchronous work survives page navigation.
    @ViewBuilder private func detail(_ page: Page) -> some View {
        if page == .macAnalysis { MacRequestList(store: store) } else {
        Form {
            switch page {
            case .macAnalysis: EmptyView()
            case .theme: ThemeSettings()
            case .pairing:
                Section {
                    TextField("HTTPS server URL", text: $endpoint, prompt: Text("https://192.0.2.10:8000")).autocorrectionDisabled()
                    SecureField("Device token", text: $token)
                    Button("Pair / update token") {
                        Task { await run { try await store.configure(endpoint: endpoint, token: token); token = ""; await store.sync(); return "Paired. \(store.status)" } }
                    }.disabled(token.isEmpty || working)
                    #if os(iOS)
                    Toggle("Sync in the background", isOn: Binding(get: { store.backgroundSyncEnabled }, set: { store.setBackgroundSync($0) }))
                    if store.backgroundSyncEnabled {
                        Text("iOS chooses when to sync with your DayOS server. \(store.backgroundSyncStatus)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    #endif
                    Text("HTTPS + trusted certificate").font(.caption).foregroundStyle(.secondary)
                }
            case .calendar:
                Section {
                    Button { Task { await run { try await store.calendarImport.refresh(store); return "Apple Calendar checked." } } } label: { Label("Import Apple Calendar", image: "calendar-days") }.disabled(working)
                    Toggle("Auto-import calendar while app is active", isOn: Binding(get: { store.calendarAutoImport }, set: { store.setCalendarAuto($0) }))
                    Button(store.calendarImport.availableCalendars.isEmpty ? "Load calendars to ignore" : "Refresh calendar list") {
                        Task { await run { try await store.calendarImport.loadCalendars(); return "Calendar list updated." } }
                    }.disabled(working)
                    if !store.calendarImport.availableCalendars.isEmpty {
                        ForEach(store.calendarImport.availableCalendars) { calendar in
                            Toggle("\(calendar.title) · \(calendar.source)", isOn: Binding(
                                get: { store.calendarImport.ignoredContainers.contains(calendar.id) },
                                set: { store.calendarImport.setIgnored($0, calendar: calendar) }
                            ))
                        }
                    }
                    Text("Ignored calendars are skipped on this device. Existing DayOS records stay unchanged.").font(.caption).foregroundStyle(.secondary)
                    Toggle("Sync edits and confirmed deletions to original calendar events", isOn: Bindable(store).originalCalendarWrites)
                    Toggle("Allow approved DayOS events to sync to Apple Calendar", isOn: Binding(get: { store.calendarWritesEnabled }, set: { store.setCalendarWrites($0) }))
                    Text("Import reads the previous 21 days and next 2 years. Allow original changes on one Apple device. Approve each new copy separately.").font(.caption).foregroundStyle(.secondary)
                    NavigationLink("Review missing calendar events") {
                        MissingCalendarEventsView(store: store)
                    }
                    if !store.calendarImport.ambiguous.isEmpty {
                        DisclosureGroup("Calendar identity review (\(store.calendarImport.ambiguous.count))") {
                            Text("These items could not be safely matched across devices. No ambiguous item was imported or removed. Check duplicate calendar names or events in Apple Calendar, then refresh.")
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach(Array(Set(store.calendarImport.ambiguous)).sorted(), id: \.self) { Text($0).font(.caption) }
                        }
                    }
                    Text(store.appleCalendar.status).font(.caption).foregroundStyle(.secondary)
                    Button("Sync approved events now") { Task { await store.refreshAppleCalendar() } }.disabled(!store.calendarWritesEnabled)
                }
            case .ticktick:
                Section {
                    Text("TickTick: " + store.tickStatusText).font(.caption)
                    Button("Check TickTick status") { Task { await store.refreshTickStatus() } }
                    Button("Import TickTick now") { Task { await store.refreshTickNow() } }
                    Text("Pair DayOS with your server first. TickTick uses a server-side personal API token or OAuth token. Move Inbox tasks to a regular list if they are not visible.").font(.caption)
                }
            case .reminders:
                Section {
                    Picker("Reminder integration", selection: Binding(get: { store.appleReminders.mode }, set: { value in
                        Task { await store.appleReminders.setMode(value); await store.refreshTaskNotifications(force: true) }
                    })) {
                        ForEach(AppleReminderBridge.Mode.allCases) { mode in Text(mode.rawValue).tag(mode) }
                    }
                    Toggle("Sync original reminders across lists on this writer", isOn: Bindable(store).originalReminderSyncEnabled)
                    Text("Create a list named DayOS in Apple Reminders under iCloud. Enable Sync on one Apple device. Approve each task or series in its editor to create a copy. Enable original reminder sync to import and update reminders in other lists.").font(.caption)
                    if store.originalReminderSyncEnabled {
                        NavigationLink("Review missing Apple reminders") { MissingAppleRemindersView(store: store) }
                    }
                    Text(store.appleReminders.status).font(.caption).foregroundStyle(.secondary)
                    Button("Sync Apple Reminders now") { Task { await store.sync(); await store.refreshTaskNotifications(force: true) } }
                        .disabled(store.appleReminders.mode == .off)
                    Text("Calendar event alarms remain editable in Apple Calendar; DayOS does not synchronize event alarm sets. Managed reminder alarm removal that is ambiguous remains a review case.").font(.caption).foregroundStyle(.secondary)
                    Text("Verified future alarms on managed copies may replace local alerts. An authorized original-reminder writer can reconcile a saved single absolute alarm without changing the deadline. Recurring, read-only, location-based, relative and multiple alarms stay in Apple. Supported conflicting saved alarms can be reviewed in Conflicts; unsupported alarm sets require manual review in Apple Reminders. Temporary Apple notification Snooze is not exposed as a reliable saved alarm. DayOS keeps local fallback alerts for originals and uncertain coverage; duplicate alerts are possible. Disabling integration retains Apple items.").font(.caption).foregroundStyle(.secondary)
                }
            case .chat:
                Section {
                    Link("Export ChatGPT history", destination: URL(string: "https://chatgpt.com/#settings/DataControls")!)
                    Text("Export all your chats, unzip the export, then select conversations.json. Current-branch text is split into bounded records. Attachments are not imported. DayOS cannot directly sign in to read chats.").font(.caption)
                    Button("Import ChatGPT conversations.json", systemImage: "doc") { fileKind = "chat"; importing = true }.disabled(working)
                }
            case .capture:
                Section {
                    PhotosPicker(selection: $photo, matching: .images) { Label("Extract text from Photos", systemImage: "photo") }.disabled(working)
                    Button("Extract text from image file", systemImage: "doc.viewfinder") { fileKind = "image"; importing = true }.disabled(working)
                    Text("Scan assignment screenshots, messages or notes. Both options use Apple Vision on device. Review and edit the text or select it with Live Text before saving to Inbox.").font(.caption)
                }
            case .notifications:
                Section {
                    Toggle("Task follow-up notifications", isOn: $reminders)
                        .onChange(of: reminders) { _, value in
                            if revertingNotificationToggle {
                                revertingNotificationToggle = false
                                return
                            }
                            let changeID = UUID()
                            notificationChangeID = changeID
                            Task {
                                guard notificationChangeID == changeID else { return }
                                let allowed = await TaskReminders.setEnabled(value)
                                guard notificationChangeID == changeID else { return }
                                if value && !allowed {
                                    revertingNotificationToggle = true
                                    reminders = false
                                    notificationStatus = "Notifications are blocked. Allow DayOS notifications in system settings before enabling this option."
                                } else {
                                    notificationStatus = value ? "Notifications enabled." : "Notifications disabled; existing DayOS alerts were removed."
                                    await store.refreshTaskNotifications(force: true)
                                }
                            }
                        }
                    if !notificationStatus.isEmpty {
                        Text(notificationStatus).font(.caption).foregroundStyle(.secondary)
                    }
                }
            case .intelligence:
                Section {
                    Text("Apple Intelligence generates on the current device. On Mac, Deep analysis uses a separately started MLX server at 127.0.0.1:8080. Both save results to the shared workspace.")
                    Text("AI output is advisory; task suggestions require review.").font(.caption).foregroundStyle(.secondary)
                }
            case .mail:
                Section {
                    #if os(macOS)
                    Button("Import Apple Mail", systemImage: "envelope") { Task { await run { let records = try await MailImport.read(); return "\(try store.importRecords(records)) changed emails queued." } } }.disabled(working)
                    Toggle("Auto-import Mail while Mac app is active", isOn: Binding(get: { store.mailAutoImport }, set: { store.setMailAuto($0) }))
                    Text("Experimental read-only capture from recognizable Inbox and Sent folders in configured Mail accounts. Last 14 days, up to 100 messages per folder.").font(.caption).foregroundStyle(.secondary)
                    #endif
                }
            }
            if page != .theme {
                Section("Status") {
                    if working { ProgressView() }
                    Text(status.isEmpty ? store.status : status).textSelection(.enabled)
                    Text(store.sourceStatus).font(.caption)
                }
            }
        }
        .navigationTitle(page.rawValue)
        .task {
            guard page == .reminders else { return }
            await store.refreshTaskNotifications(force: true)
        }
        .sheet(item: $captureDraft) { draft in
            CaptureReviewView(store: store, draft: draft) { status = $0 }
        }
        .onAppear { if !store.endpoint.isEmpty { endpoint = store.endpoint } }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task { await run { guard let data = try await item.loadTransferable(type: Data.self) else { throw AppError(message: "Could not load image.") }; return try await capture(data) }; photo = nil }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: fileKind == "chat" ? [.json] : [.image]) { result in
            let selectedKind = fileKind
            Task { await run {
                let url = try result.get(); let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= (selectedKind == "chat" ? 100_000_000 : 25_000_000) else { throw AppError(message: "File is too large.") }
                let data = try Data(contentsOf: url)
                if selectedKind == "chat" { let records = try await Capture.chatGPT(data); return "\(try store.importRecords(records)) changed conversations queued." }
                return try await capture(data)
            } }
        }
    }
    }
    @MainActor private func run(_ operation: () async throws -> String) async {
        guard !working else { return }; working = true; defer { working = false }
        do { status = try await operation() } catch { status = error.localizedDescription }
    }
    @MainActor private func capture(_ data: Data) async throws -> String {
        let workspace = store.workspaceVersion
        let text = try await Capture.recognize(data)
        guard workspace == store.workspaceVersion else { throw AppError(message: "Workspace changed during capture. Try again after recovery.") }
        captureDraft = CaptureDraft(data: data, text: text, workspace: workspace)
        return "Review the extracted text before importing."
    }
}

private struct MissingCalendarEventsView: View {
    let store: AppStore
    @State private var deletion: Record?
    @State private var error = ""

    var body: some View {
        List {
            if !error.isEmpty { Text(error).foregroundStyle(.secondary) }
            if store.calendarImport.missing.isEmpty {
                ContentUnavailableView("No missing events to review", systemImage: "checkmark.circle")
            }
            ForEach(store.calendarImport.missing) { record in
                VStack(alignment: .leading) {
                    Text(record.title)
                    Text(record.source).font(.caption).foregroundStyle(.secondary)
                    Button("Remove from DayOS…", role: .destructive) { deletion = record }
                        .confirmationDialog("Remove this event from DayOS?", isPresented: Binding(
                            get: { deletion?.id == record.id },
                            set: { if !$0 { deletion = nil } }
                        )) {
                            Button("Remove from DayOS", role: .destructive) {
                                Task {
                                    do { try await store.calendarImport.confirmMissing(record, app: store); error = "" }
                                    catch { self.error = error.localizedDescription }
                                }
                            }
                        } message: {
                            Text("Confirm only if you deleted this event in Apple Calendar. Any separately linked DayOS copy will also be removed when its integration syncs.")
                        }
                }
            }
        }
        .navigationTitle("Missing calendar events")
        .task { await refresh() }
        .refreshable { await refresh() }
    }

    private func refresh() async {
        do { try await store.calendarImport.refresh(store); error = "" }
        catch { self.error = error.localizedDescription }
    }
}

private struct StorageCleanupView: View {
    let store: AppStore
    @State private var cutoff = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @State private var completed = false
    @State private var confirm = false
    @State private var reviewed: [Record] = []
    @State private var reviewedBefore = ""
    @State private var reviewedCompleted = false
    private var before: String { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f.string(from: cutoff) }
    private var candidates: [Record] {
        store.state.allRecords.filter { r in
            guard r.purged != true, r.id != "active-overview", r.kind != "setting", !store.pendingPurges.contains(r.id) else { return false }
            let date = r.deleted ? r.created : (r.kind == "task" && r.done && completed && r.source != "DayOS milestone" && (r.recurrence ?? "").isEmpty ? (r.completedAt ?? "") : "")
            return date.count >= 10 && String(date.prefix(10)) < before
        }
    }
    var body: some View {
        Form {
            Section("Retention") {
                DatePicker("Records older than", selection: $cutoff, in: ...Date(), displayedComponents: .date)
                Toggle("Include completed task history", isOn: $completed)
                Text("By default only already-deleted records are eligible, using their creation date. Completed task cleanup uses the completion date. Linked items and conflicts may be skipped. Backups are not erased.").font(.footnote)
                Button("Review cleanup (\(candidates.count))", role: .destructive) { reviewed = candidates; reviewedBefore = before; reviewedCompleted = completed; confirm = true }.disabled(store.syncing || candidates.isEmpty)
                if !store.pendingPurges.isEmpty {
                    Button("Undo pending removal (\(store.pendingPurges.count))") { for id in store.pendingPurges { store.undoPurge(id) } }
                }
            }
            Section("Server database") {
                Button("Compact server storage") { Task { await store.compactStorage() } }.disabled(store.syncing || !store.pendingPurges.isEmpty)
                Text("Synced devices replace removed content with minimal deletion markers; the local database may reuse space without shrinking immediately.").font(.footnote)
            }
        }.navigationTitle("Storage cleanup")
        .confirmationDialog("Permanently remove selected old records?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Remove \(reviewed.count) records", role: .destructive) {
                store.scheduleCleanup(reviewed, before: reviewedBefore, completed: reviewedCompleted)
            }
        } message: { Text("Undo is available for five seconds in Storage cleanup and Recently Deleted.")
        }
    }
}
