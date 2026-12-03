import SwiftUI
import DayCore
import VisionKit
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct CaptureDraft: Identifiable {
    let id = UUID()
    let data: Data
    let text: String
    let workspace: UUID
}

struct CaptureReviewView: View {
    let store: AppStore
    let draft: CaptureDraft
    let onSaved: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var message = ""
    init(store: AppStore, draft: CaptureDraft, onSaved: @escaping (String) -> Void) {
        self.store = store; self.draft = draft; self.onSaved = onSaved
        _text = State(initialValue: draft.text)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LiveTextPreview(data: draft.data).frame(height: 260)
                        .accessibilityLabel("Original image. Use Live Text to select and copy text where supported.")
                    Text("Review the extracted text").font(.headline)
                    Text("Correct or remove anything you do not want to sync. Only the approved text is saved; the image stays on this device. You can analyze the saved source locally from Inbox.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    TextEditor(text: $text).frame(minHeight: 220)
                        .padding(4).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.secondary.opacity(0.35)) }
                        .accessibilityLabel("Extracted text")
                    Text("\(text.utf8.count) of 200,000 bytes").font(.caption).foregroundStyle(.secondary)
                    if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
                }.padding()
            }.navigationTitle("Review image capture")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save to Inbox") { save() }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.utf8.count > 200_000)
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }
    private func save() {
        guard draft.workspace == store.workspaceVersion, store.state.recoveryRequired != true else { message = "Workspace changed. Reopen capture after recovery."; return }
        let approved = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = Capture.stableID("ocr", approved)
        // Deduplicate across native and web captures; never resurrect deleted sources.
        if store.state.allRecords.contains(where: { $0.id == id }) {
            onSaved("This text was already captured."); dismiss(); return
        }
        do {
            let n = try store.importRecords([Record(id: id, kind: "source", title: "Image capture", body: approved, source: "On-device Vision OCR")])
            onSaved(n > 0 ? "Text saved to Inbox. Open it and choose Analyze locally to review task suggestions." : "Already imported.")
            dismiss()
        } catch { message = error.localizedDescription }
    }
}

// Apple Photos-style text selection on supported devices, backed by VisionKit.
// The editable Vision transcript remains available if Live Text is unsupported.
#if os(iOS)
@MainActor private struct LiveTextPreview: UIViewRepresentable {
    let data: Data
    @MainActor final class Coordinator {
        var task: Task<Void, Never>?
        let analyzer = ImageAnalyzer()
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView(image: UIImage(data: data))
        view.contentMode = .scaleAspectFit
        view.isUserInteractionEnabled = true
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if ImageAnalyzer.isSupported, let image = view.image {
            let interaction = ImageAnalysisInteraction()
            view.addInteraction(interaction)
            interaction.preferredInteractionTypes = .textSelection
            let analyzer = context.coordinator.analyzer
            context.coordinator.task = Task { @MainActor in
                guard let analysis = try? await analyzer.analyze(image, configuration: .init([.text])), !Task.isCancelled else { return }
                interaction.analysis = analysis
            }
        }
        return view
    }
    func updateUIView(_ uiView: UIImageView, context: Context) {}
    static func dismantleUIView(_ uiView: UIImageView, coordinator: Coordinator) { coordinator.task?.cancel() }
}
#else
@MainActor private struct LiveTextPreview: NSViewRepresentable {
    let data: Data
    @MainActor final class Coordinator {
        var task: Task<Void, Never>?
        let analyzer = ImageAnalyzer()
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.image = NSImage(data: data)
        view.imageScaling = .scaleProportionallyUpOrDown
        if ImageAnalyzer.isSupported, let image = view.image {
            let overlay = ImageAnalysisOverlayView()
            overlay.frame = view.bounds
            overlay.autoresizingMask = [.width, .height]
            overlay.trackingImageView = view
            view.addSubview(overlay)
            overlay.preferredInteractionTypes = .textSelection
            let analyzer = context.coordinator.analyzer
            context.coordinator.task = Task { @MainActor in
                guard let analysis = try? await analyzer.analyze(image, orientation: .up, configuration: .init([.text])), !Task.isCancelled else { return }
                overlay.analysis = analysis
            }
        }
        return view
    }
    func updateNSView(_ nsView: NSImageView, context: Context) {}
    static func dismantleNSView(_ nsView: NSImageView, coordinator: Coordinator) { coordinator.task?.cancel() }
}
#endif
