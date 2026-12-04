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
    @State private var showSettings = false
    @State private var postponing: Record?
    @State private var reminderSnoozing: Record?
    @State private var notificationMenu: TaskReminderDelegate.Request?
    @State private var notificationDeletion: TaskReminderDelegate.Request?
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
        .onChange(of: store.postponeID, initial: true) { _, id in
            if let id, let r = store.records.first(where: { $0.id == id && !$0.done }) { postponing = r; store.postponeID = nil }
        }
        .onChange(of: store.reminderSnoozeID, initial: true) { _, id in
            guard let id else { return }
            if let r = store.records.first(where: { $0.id == id && $0.kind == "task" && !$0.done && !$0.deleted && $0.appleIssue == nil }),
               !store.unresolved.contains(where: { $0.local.id == id || $0.server.id == id }) { reminderSnoozing = r }
            store.reminderSnoozeID = nil
        }
        .onChange(of: store.reminderSnoozeID) { _, _ in drainNotificationRequest() }
        .onChange(of: TaskReminders.delegate.requests, initial: true) { _, requests in
            guard !requests.isEmpty else { return }
            queuedNotificationRequests.append(contentsOf: requests)
            TaskReminders.delegate.requests = []
            drainNotificationRequest()
        }
        .onChange(of: scenePhase) { _, _ in drainNotificationRequest() }
        .onChange(of: store.state.recoveryRequired) { _, _ in drainNotificationRequest() }
        .onChange(of: store.notice) { _, _ in drainNotificationRequest() }
        .onChange(of: editing?.id) { _, _ in drainNotificationRequest() }
        .onChange(of: showSettings) { _, _ in drainNotificationRequest() }
        .onChange(of: postponing?.id) { _, _ in drainNotificationRequest() }
        .onChange(of: reminderSnoozing?.id) { _, _ in drainNotificationRequest() }
        .onChange(of: navigation.review?.candidate.id) { _, _ in drainNotificationRequest() }
        .onChange(of: navigation.review?.isDirty) { _, _ in drainNotificationRequest() }
        .onChange(of: navigation.asksToDiscard) { _, _ in drainNotificationRequest() }
        .onChange(of: notificationMenu) { _, _ in drainNotificationRequest() }
        .onChange(of: notificationDeletion) { _, _ in drainNotificationRequest() }
        .confirmationDialog(notificationMenu.flatMap(notificationRecord)?.title ?? "Task actions", isPresented: Binding(get: { notificationMenu != nil }, set: { if !$0 { notificationMenu = nil } }), titleVisibility: .visible, presenting: notificationMenu) { request in
            Button("Mark complete") { performNotificationAction("dayos.yes", request: request) }
            Button("Postpone") { performNotificationAction("dayos.postpone", request: request) }
            Button("Delete…", role: .destructive) { notificationDeletion = request; notificationMenu = nil }
            Button("Cancel", role: .cancel) { notificationMenu = nil }
        }
        .confirmationDialog(notificationDeletion.flatMap(notificationRecord)?.appleDeletionTitle ?? "Delete this task?", isPresented: Binding(get: { notificationDeletion != nil }, set: { if !$0 { notificationDeletion = nil } }), titleVisibility: .visible, presenting: notificationDeletion) { request in
            Button("Delete task", role: .destructive) { performNotificationAction("dayos.delete", request: request) }
            Button("Cancel", role: .cancel) { notificationDeletion = nil }
        } message: { request in
            Text(notificationRecord(request)?.appleRecurringReminder == true ? "This requests deletion of the linked Apple Reminders series after confirmation." : notificationRecord(request)?.hasLinkedAppleItem == true ? "This requests deletion of the linked Apple item after confirmation." : "This marks the task deleted in DayOS.")
        }
        .sheet(item: $reminderSnoozing) { ReminderSnoozeView(store: store, record: $0).modifier(ThemeTint()) }
        .sheet(item: $postponing) { PostponeView(store: store, record: $0).modifier(ThemeTint()) }
        .sheet(item: $editing) { record in RecordEditor(store: store, draft: record).modifier(ThemeTint()) }
        .sheet(isPresented: $showSettings) { SettingsView(store: store).modifier(ThemeTint()) }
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
            .toolbar { settingsButton }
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
        case .calendar: PlannerCalendar(store: store, edit: { editing = $0 })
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
        guard TaskReminders.enabled, store.state.recoveryRequired != true,
              let record = store.records.first(where: { $0.id == request.id }), record.kind == "task", !record.done, !record.deleted,
              record.appleIssue == nil, TaskReminders.stamp(record) == request.stamp,
              !store.unresolved.contains(where: { $0.server.id == request.id || $0.local.id == request.id }) else { return nil }
        return record
    }

    private func drainNotificationRequest() {
        guard scenePhase == .active, store.state.recoveryRequired != true,
              editing == nil, !showSettings, postponing == nil, reminderSnoozing == nil,
              store.postponeID == nil, store.reminderSnoozeID == nil,
              navigation.review == nil, !navigation.asksToDiscard, store.notice == nil,
              notificationMenu == nil, notificationDeletion == nil else { return }
        while !queuedNotificationRequests.isEmpty {
            let request = queuedNotificationRequests.removeFirst()
            guard notificationRecord(request) != nil else { continue }
            switch request.action {
            case UNNotificationDefaultActionIdentifier: notificationMenu = request; return
            case "dayos.postpone": store.reminderSnoozeID = request.id; return
            case "dayos.delete": notificationDeletion = request; return
            case "dayos.yes": performNotificationAction("dayos.yes", request: request)
            default: continue
            }
        }
    }

    private func performNotificationAction(_ action: String, request: TaskReminderDelegate.Request) {
        defer { notificationMenu = nil; notificationDeletion = nil }
        guard var record = notificationRecord(request) else { return }
        switch action {
        case "dayos.yes": record.done = true
        case "dayos.delete": record = record.confirmedDeletion
        case "dayos.postpone": store.reminderSnoozeID = record.id; return
        default: return
        }
        guard store.edit(record) else { return }
        Task { await store.sync(); await store.refreshTaskNotifications(force: true) }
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
