import SwiftUI
import DayCore

struct TickPublishView: View {
    let store: AppStore
    let record: Record
    @Environment(\.dismiss) private var dismiss
    @State private var projects: [TickPublishProject] = []
    @State private var project = ""
    @State private var message = ""
    @State private var sending = false
    @State private var submitted = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Preview") {
                    Text(record.title).font(.headline)
                    if !record.body.isEmpty { Text(record.body).textSelection(.enabled) }
                    Text("Your title and details will be sent to the selected TickTick list as a new task. Dates and other fields stay in DayOS.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Destination") {
                    Picker("TickTick list", selection: $project) {
                        Text("Choose a list").tag("")
                        ForEach(projects) { Text($0.name).tag($0.id) }
                    }
                    .disabled(sending)
                    Button("Publish new copy") {
                        Task { await publish() }
                    }
                    .disabled(project.isEmpty || sending || submitted)
                    if sending { ProgressView() }
                    if !message.isEmpty { Text(message) }
                }
            }
            .navigationTitle("Copy to TickTick")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task {
                do {
                    projects = try await store.tickPublishProjects()
                    if projects.isEmpty { message = "No eligible TickTick lists are available." }
                } catch {
                    message = "Could not load TickTick lists. Check the server connection and permissions."
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 400)
        #endif
    }

    private func publish() async {
        guard !sending, !submitted, !project.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            switch try await store.publishTickCopy(record, project: project) {
            case .published:
                submitted = true
                message = "This copy was published to TickTick."
            case .uncertain:
                submitted = true
                message = "TickTick did not confirm the result. Check the destination list. DayOS will not send this copy again."
            case .denied:
                message = "TickTick denied the copy. Check the token permissions and destination list."
            }
        } catch {
            message = error.localizedDescription
        }
    }
}
