import SwiftUI
import DayCore
import UserNotifications
#if os(iOS)
import UIKit
#endif

struct RootView: View {
    let store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var navigation = NativeNavigation()
    @State private var editing: Record?
    /// Saved record a calendar drag started from; only used for the matching `editing` draft.
    @State private var editingBase: Record?
    @State private var showSettings = false
    @State private var postponing: Record?
    @State private var reminderSnoozing: Record?
    @State private var notificationMenu: TaskReminderDelegate.Request?
    @State private var notificationNextSnooze: Record?
    @State private var notificationWorkspace: UUID?
    @State private var notificationDeleting = false
    @State private var notificationError: String?
    @State private var queuedNotificationRequests: [TaskReminderDelegate.Request] = []
    @AppStorage("DayOS.mode") private var mode = "School"

    typealias SectionID = NativeNavigation.Section

    private var isPhone: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            #if os(iOS)
            if isPhone { phoneTabs } else { splitView }
            #else
            splitView
            #endif
        }
        .onChange(of: store.state.recoveryRequired, initial: true) { _, required in
            if required == true { navigation.requestRecovery(phone: isPhone) }
        }
        .onChange(of: mode, initial: true) { _, value in
            navigation.work = value == "School" ? .academics : .projects
        }
        .alert("Discard changes?", isPresented: Binding(get: { navigation.asksToDiscard }, set: { navigation.asksToDiscard = $0 })) {
            Button("Keep Editing", role: .cancel) { navigation.keepEditing() }
            Button("Discard Changes", role: .destructive) { navigation.discardChanges(records: store.state.allRecords, workspaceVersion: store.workspaceVersion) }
        } message: { Text("Your unsaved recurrence review decision will be lost.") }
        .onChange(of: store.postponeID, initial: true) { _, _ in drainNotificationRequest() }
        .onChange(of: store.reminderSnoozeID, initial: true) { _, _ in drainNotificationRequest() }
        .onChange(of: TaskReminders.delegate.requests, initial: true) { _, requests in
            guard !requests.isEmpty else { return }
            for request in requests where !queuedNotificationRequests.contains(where: { $0.sameAction(as: request) }) && notificationMenu?.sameAction(as: request) != true { queuedNotificationRequests.append(request) }
            TaskReminders.delegate.requests = []
            drainNotificationRequest()
        }
        .onChange(of: scenePhase) { _, _ in drainNotificationRequest() }
        .onChange(of: store.state.recoveryRequired) { _, _ in drainNotificationRequest() }
        .onChange(of: store.notice) { _, _ in drainNotificationRequest() }
        .onChange(of: navigation.review?.candidate.id) { _, _ in drainNotificationRequest() }
        .onChange(of: navigation.review?.isDirty) { _, _ in drainNotificationRequest() }
        .onChange(of: navigation.asksToDiscard) { _, _ in drainNotificationRequest() }
        .sheet(item: $notificationMenu, onDismiss: {
            if let next = notificationNextSnooze, notificationWorkspace == store.workspaceVersion, store.canActOnReminder(next) { reminderSnoozing = next }
            notificationNextSnooze = nil; notificationWorkspace = nil
            drainNotificationRequest()
        }) { request in
            NavigationStack {
                Form {
                    Text(notificationRecord(request)?.title ?? "Task changed").font(.headline)
                    if let record = notificationRecord(request) {
                        let originalTime = PlannerDates.instant(record.start) ?? PlannerDates.calendarInstant(record.due)
                        if let originalTime {
                            LabeledContent("Originally scheduled", value: originalTime.formatted(date: .complete, time: .shortened))
                        } else if !record.due.isEmpty {
                            LabeledContent("Originally due", value: PlannerDates.display(record.due))
                        }
                    }
                    if notificationDeleting {
                        Text(notificationRecord(request)?.appleDeletionTitle ?? "Delete task?")
                        if notificationRecord(request)?.hasLinkedAppleItem == true { Text("The linked Apple item or series will be removed only by an authorized writer.") }
                        Button("Confirm deletion", role: .destructive) { performNotificationAction("dayos.delete", request: request) }
                        Button("Back") { notificationDeleting = false }
                    } else {
                        Button("Mark complete") { performNotificationAction("dayos.yes", request: request) }.tint(.green)
                        Button("Postpone") { performNotificationAction("dayos.postpone", request: request) }
                        Button("Delete…", role: .destructive) { notificationDeleting = true }
                    }
                    if let notificationError { Text(notificationError).foregroundStyle(.red) }
                }.navigationTitle("Task actions").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { notificationMenu = nil } } }
            }.modifier(ThemeTint())
        }
        .sheet(item: $reminderSnoozing, onDismiss: drainNotificationRequest) { ReminderSnoozeView(store: store, record: $0).modifier(ThemeTint()) }
        .sheet(item: $postponing, onDismiss: drainNotificationRequest) { PostponeView(store: store, record: $0).modifier(ThemeTint()) }
        .sheet(item: $editing, onDismiss: { editingBase = nil; drainNotificationRequest() }) { record in RecordEditor(store: store, draft: record, original: editingBase.flatMap { $0.id == record.id ? $0 : nil } ?? record).modifier(ThemeTint()) }
        .sheet(isPresented: $showSettings, onDismiss: drainNotificationRequest) { SettingsView(store: store).modifier(ThemeTint()) }
        .alert("DayOS", isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) { Button("OK", role: .cancel) { store.notice = nil } } message: { Text(store.notice ?? "") }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await store.refreshSources()
                do { try await Task.sleep(for: .seconds(300)) } catch { break }
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await store.refreshMacStatus()
                do { try await Task.sleep(for: .seconds(30)) } catch { break }
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await store.configureLocalPairing()
            while !Task.isCancelled {
                await store.sync()
                await store.refreshTaskNotifications()
                do { try await Task.sleep(for: .seconds(store.connected ? (store.state.pending.isEmpty ? 3 : 1) : 5)) } catch { break }
            }
        }
    }

    #if os(iOS)
    /// Stable tags preserve each tab's independent NavigationStack, including
    /// when the label and icon of the work tab change.
    private var phoneTabs: some View {
        TabView(selection: Binding(get: { navigation.tab }, set: { navigation.selectTab($0) })) {
            Tab(value: NativeNavigation.Tab.home) {
                stack(.home) {
                    TodayView(store: store, edit: { editing = $0 }, openPlan: { openPlan($0, lane: .home) }, phoneHome: true)
                        .navigationTitle("Home")
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { settingsButton } }
                }
            } label: { Label("Home", image: "house") }

            Tab(value: NativeNavigation.Tab.tasks) {
                stack(.tasks) { sectionView(.tasks).navigationTitle("Tasks") }
            } label: { Label("Tasks", image: "list-todo") }

            Tab(value: NativeNavigation.Tab.work) {
                stack(.work) {
                    sectionView(navigation.work)
                        .navigationTitle(navigation.work.rawValue)
                        .toolbar {
                            ToolbarItem(placement: .primaryAction) {
                                Menu {
                                    Picker("Section", selection: Binding(get: { navigation.work }, set: { navigation.work = $0 })) {
                                        Label("Academics", image: "book-search").tag(SectionID.academics)
                                        Label("Projects", image: "folder").tag(SectionID.projects)
                                    }
                                } label: {
                                    Label(navigation.work.rawValue, image: navigation.work.icon)
                                }
                                .accessibilityLabel("Switch Academics or Projects")
                                .accessibilityValue(navigation.work.rawValue)
                                .accessibilityIdentifier("work-section-switcher")
                            }
                        }
                }
            } label: { Label(navigation.work.rawValue, image: navigation.work.icon) }

            Tab(value: NativeNavigation.Tab.calendar) {
                stack(.calendar) { sectionView(.calendar).navigationTitle("Calendar") }
            } label: { Label("Calendar", image: "calendar-days") }

        }
        .tabBarMinimizeBehavior(.never)
    }
    #endif

    private var splitView: some View {
        NavigationSplitView {
            List(selection: Binding(get: { navigation.section }, set: { navigation.selectSection($0) })) {
                ForEach(SectionID.allCases) { section in
                    Label { Text(section.rawValue) } icon: { navigationIcon(section.icon) }.tag(section)
                }
            }
            .navigationTitle("DayOS")
            .toolbar { createMenu; settingsButton }
        } detail: {
            stack(.split) {
                sectionView(navigation.section ?? .today)
                    .navigationTitle((navigation.section ?? .today).rawValue)
                    .toolbar {
                        ToolbarItem { settingsButton }
                    }
            }
        }
    }

    private func stack<Content: View>(_ lane: NativeNavigation.Lane, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack(path: Binding(get: { navigation.path(lane) }, set: { navigation.setPath($0, lane: lane, records: store.state.allRecords, workspaceVersion: store.workspaceVersion) })) {
            content()
                .refreshable { await store.refreshSources(); await store.sync() }
                .modifier(SyncToolbar(store: store))
                .navigationDestination(for: NativeNavigation.Route.self) { route in
                    destination(route)
                        .refreshable { await store.refreshSources(); await store.sync() }
                }
        }
    }

    @ViewBuilder private func destination(_ route: NativeNavigation.Route) -> some View {
        switch route {
        case .settings(let page):
            SettingsView(store: store, embedded: true, page: page)
        case .section(let section):
            sectionView(section).navigationTitle(section.rawValue)
        case .recurrence(let candidate):
            RecurrenceReview(store: store, navigation: navigation, candidate: candidate)
        case .dailyPlan(let rawCategory):
            if let category = TodayView.PlanCategory(rawValue: rawCategory) {
                DailyPlanDetail(store: store, category: category, edit: { editing = $0 })
            } else { ContentUnavailableView("Plan unavailable", systemImage: "calendar") }
        case .project(let id):
            ProjectDetailView(store: store, id: id, edit: { editing = $0 })
        case .evidence:
            if let candidate = navigation.review?.candidate { RecurrenceEvidence(candidate: candidate) }
        case .occurrences:
            if let candidate = navigation.review?.candidate {
                List { RecurrenceOccurrenceLinks(candidate: candidate) }.navigationTitle("Occurrences")
            }
        case .occurrence(let occurrence):
            RecurrenceOccurrenceDetail(store: store, occurrence: occurrence, edit: { editing = $0 })
        }
    }

    private var createMenu: some View {
        Menu {
            Button("Calendar event") { let now = Date(); editing = Record(kind: "event", title: "", start: now.ISO8601Format(), end: now.addingTimeInterval(3600).ISO8601Format()) }
            Button("Reminder / task") { editing = Record(kind: "task", title: "") }
            Button("Project") { editing = Record(kind: "project", title: "") }
        } label: { Label("Create", systemImage: "plus") }
        .accessibilityLabel("Create")
    }

    private var settingsButton: some View {
        Button { showSettings = true } label: {
            navigationIcon("cog")
                .overlay(alignment: .topTrailing) {
                    let count = store.conflictAttentionCount + store.recoveryBadgeCount
                    if count > 0 {
                        Text(count > 99 ? "99+" : String(count)).font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white).padding(3).background(.red, in: Capsule())
                            .offset(x: 7, y: -7).accessibilityHidden(true)
                    }
                }
        }
        .accessibilityLabel("Settings")
        .accessibilityIdentifier("settings-button")
        .accessibilityValue("\(store.conflictAttentionCount + store.recoveryBadgeCount) workspace issues")
    }

    private func navigationIcon(_ name: String) -> some View {
        Image(name).renderingMode(.template).resizable().scaledToFit()
            .frame(width: 18, height: 18).accessibilityHidden(true)
    }

    @ViewBuilder private func sectionView(_ section: SectionID) -> some View {
        switch section {
        case .academics: AcademicsView(store: store, edit: { editing = $0 })
        case .trash: RecentlyDeletedView(store: store)
        case .today: TodayView(store: store, edit: { editing = $0 }, openPlan: { openPlan($0, lane: .split) })
        case .calendar: PlannerCalendar(store: store, edit: { editingBase = nil; editing = $0 }, move: { editingBase = $0; editing = $1 })
        case .recovery: RecoveryView(store: store)
        case .conflicts: ConflictView(store: store)
        case .tasks: RecordList(store: store, kind: "task", edit: { editing = $0 })
        case .projects: RecordList(store: store, kind: "project", edit: { editing = $0 })
        case .inbox: RecordList(store: store, kind: "source", edit: { editing = $0 })
        case .overviews: RecordList(store: store, kind: "overview", edit: { editing = $0 })
        }
    }

    private func openPlan(_ category: String, lane: NativeNavigation.Lane) {
        navigation.setPath(navigation.path(lane) + [.dailyPlan(category)], lane: lane, records: store.state.allRecords, workspaceVersion: store.workspaceVersion)
    }

    private func notificationRecord(_ request: TaskReminderDelegate.Request) -> Record? {
        guard TaskReminders.enabled, request.workspaceProof == TaskReminders.workspaceProof(store), request.workspace == nil || request.workspace == store.workspaceVersion,
              notificationWorkspace == nil || notificationWorkspace == store.workspaceVersion,
              let record = store.records.first(where: { $0.id == request.id }), store.canActOnReminder(record),
              TaskReminders.stamp(record) == request.stamp else { return nil }
        return record
    }

    private func drainNotificationRequest() {
        guard scenePhase == .active, store.state.recoveryRequired != true,
              editing == nil, !showSettings, postponing == nil, reminderSnoozing == nil,
              navigation.review == nil, !navigation.asksToDiscard, store.notice == nil,
              notificationMenu == nil, notificationWorkspace == nil else { return }
        if let id = store.reminderSnoozeID {
            store.reminderSnoozeID = nil
            if let record = store.records.first(where: { $0.id == id }), store.canActOnReminder(record) { reminderSnoozing = record; return }
        }
        if let id = store.postponeID {
            store.postponeID = nil
            // Event moves are guarded by kind, not the task-only reminder predicate.
            if let record = store.records.first(where: { $0.id == id }), store.canEditCurrent(record) && (record.kind == "event" || store.canActOnReminder(record)) { postponing = record; return }
        }
        while !queuedNotificationRequests.isEmpty {
            let request = queuedNotificationRequests.removeFirst()
            guard let record = notificationRecord(request) else { continue }
            if request.action == "dayos.postpone" { reminderSnoozing = record; return }
            if request.action == "dayos.yes" {
                var changed = record; changed.done = true; changed.reminderSnoozedUntil = ""
                do { try store.persistEdit(changed); Task { await store.refreshTaskNotifications(force: true) }; continue }
                catch { notificationError = "Could not save: \(error.localizedDescription)" }
            } else { notificationError = nil }
            notificationWorkspace = store.workspaceVersion
            notificationDeleting = request.action == "dayos.delete"
            notificationMenu = request
            return
        }
    }

    private func performNotificationAction(_ action: String, request: TaskReminderDelegate.Request) {
        guard var record = notificationRecord(request) else { notificationError = "Task changed or needs review. Cancel and reopen it."; return }
        switch action {
        case "dayos.yes": record.done = true; record.reminderSnoozedUntil = ""
        case "dayos.delete": record = record.confirmedDeletion
        case "dayos.postpone": notificationNextSnooze = record; notificationMenu = nil; return
        default: return
        }
        do {
            try store.persistEdit(record)
            notificationMenu = nil
            Task { await store.refreshTaskNotifications(force: true) }
        } catch { notificationError = "Could not save: \(error.localizedDescription)" }
    }

}

struct RecentlyDeletedView: View {
    let store: AppStore
    @State private var removing: Record?
    var body: some View {
        List(store.state.allRecords.filter { $0.purged != true && ($0.deleted || store.pendingPurges.contains($0.id)) }.sorted { $0.title < $1.title }) { record in
            HStack {
                Text(record.title)
                Spacer()
                if store.pendingPurges.contains(record.id) {
                    Button("Undo (5 seconds)") { store.undoPurge(record.id) }
                } else {
                Button("Restore") { var r = record; r.deleted = false; _ = store.edit(r) }
                Button("Remove permanently…", role: .destructive) { removing = record }
                    .confirmationDialog("Permanently remove this item?", isPresented: Binding(
                        get: { removing?.id == record.id },
                        set: { if !$0 && removing?.id == record.id { removing = nil } }
                    ), titleVisibility: .visible, presenting: removing) { selected in
                        Button("Remove permanently", role: .destructive) { store.schedulePurge(selected); removing = nil }
                    } message: { _ in
                        Text("Removes its content from the active workspace after a five-second Undo window. Offline devices, Recovery, and backups may retain copies. Linked Apple items must be resolved first.")
                    }
                }
            }
        }
    }
}

private extension NativeNavigation.Section {
    var icon: String {
        switch self {
        case .academics: "book-search"
        case .trash: "trash"
        case .today: "sun"
        case .tasks: "list-todo"
        case .projects: "folder"
        case .calendar: "calendar-days"
        case .inbox: "inbox"
        case .overviews: "layout-dashboard"
        case .conflicts: "git-merge"
        case .recovery: "rotate-ccw"
        }
    }
}

/// Keep status in the navigation toolbar, leaving the tab bar unobstructed.
struct SyncToolbar: ViewModifier {
    let store: AppStore
    var showOnLeading = true
    func body(content: Content) -> some View {
        content.toolbar {
            #if os(iOS)
            if showOnLeading {
                ToolbarItem(placement: .topBarLeading) { indicator }
                    .sharedBackgroundVisibility(.hidden)
            }
            #else
            ToolbarItem(placement: .navigation) { indicator }
            #endif
        }
    }
    private var indicator: some View {
        let status = SyncStatusBar(store: store)
        return Button { Task { await store.sync() } } label: {
            status.fixedSize(horizontal: true, vertical: false)
        }
            .buttonStyle(.plain)
            .disabled(store.endpoint.isEmpty || store.state.recoveryRequired == true)
            .accessibilityLabel(status.text)
            .accessibilityHint("Sync now")
    }
}
