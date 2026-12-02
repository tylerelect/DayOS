import SwiftUI
import DayCore

struct GenerationDetailsView: View {
    let store: AppStore
    let overview: Record
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Overview") {
                    Text(overview.title).font(.headline)
                    Text(overview.body).textSelection(.enabled)
                    LabeledContent("Model", value: overview.model)
                    LabeledContent("Generated", value: overview.created)
                }
                if let provenance = store.provenance(for: overview) {
                    Section("Generation details") {
                        LabeledContent("Device", value: provenance.device)
                        LabeledContent("Sources captured", value: provenance.capturedAt)
                        LabeledContent("Prompt fingerprint", value: String(provenance.promptFingerprint.prefix(12)))
                        if provenance.macRequestID != nil { Text("Generated from a Mac analysis request.") }
                    }
                    Section("Source versions") {
                        let visibleByID = Dictionary(uniqueKeysWithValues: store.records.map { ($0.id, $0) })
                        ForEach(provenance.sources) { source in
                            let current = store.state.records[source.id]
                            let visible = visibleByID[source.id]
                            VStack(alignment: .leading, spacing: 4) {
                                Text(visible?.title ?? source.id)
                                Text(source.focused ? "Focused source · revision \(source.revision)" : "Revision \(source.revision)")
                                    .font(.caption).foregroundStyle(.secondary)
                                if let visible {
                                    if PlanningEngine.sourceFingerprint(visible) != source.fingerprint {
                                        Text("Changed since generation").font(.caption).foregroundStyle(.secondary)
                                    }
                                } else {
                                    Text(current?.deleted == true ? "Deleted since generation" : "Unavailable on this device")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else {
                    Text("Source version details are unavailable for this overview.").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Generation details")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 400)
        #endif
    }
}
