import SwiftUI

@main
@MainActor
struct DayOSApp: App {
    @State private var store: AppStore?
    private let startupError: String?
    #if os(iOS)
    @Environment(\.scenePhase) private var scenePhase
    #endif
    init() {
        do { let appStore = try AppStore(); _store = State(initialValue: appStore); startupError = nil; TaskReminders.install(store: appStore) }
        catch { _store = State(initialValue: nil); startupError = error.localizedDescription }
    }
    var body: some Scene {
        WindowGroup {
            if let store { RootView(store: store)
                .modifier(ThemeTint()) }
            else { ContentUnavailableView("Workspace unavailable", systemImage: "externaldrive.badge.exclamationmark", description: Text(startupError ?? "The local database could not be opened. No data has been erased.")) }
        }
        #if os(iOS)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Task { await store?.scheduleBackgroundSync() } }
        }
        .backgroundTask(.appRefresh(BackgroundSync.identifier)) {
            await store?.runBackgroundSync()
        }
        #endif
    }
}
