import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import DayCore

struct SettingsView: View {
    let store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var endpoint = ""
    @State private var token = ""
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var fileKind = "chat"
    @State private var working = false
    @State private var status = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("Server connection") {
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
                    Text("Only HTTPS with a trusted certificate is accepted. The device token is stored in Keychain.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Connected sources") {
                    Button("Import Apple Calendar", systemImage: "calendar") { Task { await run { let records = try await CalendarImport().read(); return "\(try store.importRecords(records)) changed calendar records queued." } } }.disabled(working)
                    Toggle("Auto-import calendar while app is active", isOn: Binding(get: { store.calendarAutoImport }, set: { store.setCalendarAuto($0) }))
                    Text("Add Google, Outlook and iCloud accounts in Apple Calendar first. Import reads the previous 7 and next 90 days; no calendar changes are written back.").font(.caption).foregroundStyle(.secondary)
                    #if os(macOS)
                    Button("Import Apple Mail", systemImage: "envelope") { Task { await run { let records = try await MailImport.read(); return "\(try store.importRecords(records)) changed emails queued." } } }.disabled(working)
                    Toggle("Auto-import Mail while Mac app is active", isOn: Binding(get: { store.mailAutoImport }, set: { store.setMailAuto($0) }))
                    Text("Experimental read-only capture from recognizable Inbox and Sent folders in configured Mail accounts. Last 14 days, up to 100 messages per folder.").font(.caption).foregroundStyle(.secondary)
                    #endif
                    Text("TickTick: " + store.tickStatusText).font(.caption)
                    Button("Check TickTick status") { Task { await store.refreshTickStatus() } }
                    Button("Import ChatGPT conversations.json", systemImage: "doc") { fileKind = "chat"; importing = true }.disabled(working)
                    PhotosPicker(selection: $photo, matching: .images) { Label("Capture screenshot from Photos", systemImage: "photo") }.disabled(working)
                    Button("Capture image file", systemImage: "doc.viewfinder") { fileKind = "image"; importing = true }.disabled(working)
                }
                Section("Local intelligence") {
                    Text("Apple Intelligence generates on the current device. On Mac, Deep analysis uses a separately started MLX server at 127.0.0.1:8080. Both save results to the shared workspace.")
                    Text("AI output is advisory; task suggestions require review.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Status") {
                    if working { ProgressView() }
                    Text(status.isEmpty ? store.status : status).textSelection(.enabled)
                    Text(store.sourceStatus).font(.caption)
                    Text("\(store.records.count) records · \(store.state.pending.count) pending · \(store.unresolved.count) conflicts").font(.caption)
                }
            }.navigationTitle("Settings").toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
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
        }.frame(minWidth: 320, minHeight: 400)
    }
    @MainActor private func run(_ operation: () async throws -> String) async {
        guard !working else { return }; working = true; defer { working = false }
        do { status = try await operation() } catch { status = error.localizedDescription }
    }
    @MainActor private func capture(_ data: Data) async throws -> String {
        let text = try await Capture.recognize(data)
        let id = Capture.stableID("ocr", text)
        let n = try store.importRecords([Record(id: id, kind: "source", title: "Screenshot capture", body: String(text.prefix(40000)), source: "On-device Vision OCR")])
        return n == 0 ? "Already imported." : "Text captured locally. Generate an overview to identify possible tasks."
    }
}
