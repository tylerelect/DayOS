import SwiftUI
import DayCore

struct RootView: View {
    let store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: SectionID? = .today
    @State private var editing: Record?
    @State private var showSettings = false
    @State private var postponing: Record?
    enum SectionID: String, CaseIterable, Identifiable {
        case today = "Today", tasks = "Tasks", academics = "Academics", trash = "Recently Deleted", projects = "Projects", calendar = "Calendar", inbox = "Inbox", overviews = "Overviews", conflicts = "Conflicts", recovery = "Recovery"
        var id: String { rawValue }
        var icon: String { switch self { case .academics: "book-search"; case .trash: "trash"; case .today: "sun"; case .tasks: "list-todo"; case .projects: "folder"; case .calendar: "calendar-days"; case .inbox: "inbox"; case .overviews: "layout-dashboard"; case .conflicts: "git-merge"; case .recovery: "rotate-ccw" } }
        var kind: String? { switch self { case .tasks: "task"; case .projects: "project"; case .calendar: "event"; case .inbox: "source"; case .overviews: "overview"; default: nil } }
    }
    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(SectionID.allCases) { section in Label { Text(section.rawValue) } icon: { navigationIcon(section.icon) }.tag(section) }
            }
            .navigationTitle("DayOS")
            .toolbar { settingsButton }
        } detail: {
            detail.id(store.workspaceVersion).navigationTitle((selection ?? .today).rawValue)
                .toolbar {
                    ToolbarItem { Button("Sync", systemImage: "arrow.clockwise") { Task { await store.sync() } }.disabled(store.state.recoveryRequired == true || store.endpoint.isEmpty) }
                    ToolbarItem { settingsButton }
                }
                .safeAreaInset(edge: .bottom) {
                    SyncStatusBar(store: store)
                }
        }
        .onChange(of: store.state.recoveryRequired, initial: true) { _, required in
            if required == true { selection = .recovery }
        }
        .onChange(of: store.postponeID, initial: true) { _, id in
            if let id, let r = store.records.first(where: { $0.id == id && !$0.done }) { postponing = r; store.postponeID = nil }
        }
        .sheet(item: $postponing) { PostponeView(store: store, record: $0) }
        .sheet(item: $editing) { record in RecordEditor(store: store, draft: record) }
        .sheet(isPresented: $showSettings) { SettingsView(store: store) }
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
            await store.configureLocalPairing()
            while !Task.isCancelled {
                await store.sync()
                await store.refreshTaskNotifications()
                do { try await Task.sleep(for: .seconds(store.connected ? 1 : 5)) } catch { break }
            }
        }
    }
    private var settingsButton: some View {
        Button { showSettings = true } label: {
            navigationIcon("cog")
        }
        .accessibilityLabel("Settings")
    }
    private func navigationIcon(_ name: String) -> some View {
        Image(name)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }
    @ViewBuilder private var detail: some View {
        switch selection ?? .today {
        case .academics: AcademicsView(store: store, edit: { editing = $0 })
        case .trash: List(store.state.allRecords.filter(\.deleted).sorted { $0.title < $1.title }) { record in
            HStack { Text(record.title); Spacer(); Button("Restore") { var r = record; r.deleted = false; _ = store.edit(r) } }
        }
        case .today: TodayView(store: store, edit: { editing = $0 })
        case .calendar: PlannerCalendar(store: store, edit: { editing = $0 })
        case .recovery: RecoveryView(store: store)
        case .conflicts: ConflictView(store: store)
        case .overviews: RecordList(store: store, kind: "overview", edit: { editing = $0 })
        default:
            if let kind = (selection ?? .today).kind { RecordList(store: store, kind: kind, edit: { editing = $0 }) }
        }
    }
}
