import Foundation
import DayCore
#if os(iOS)
import UIKit
#endif

extension AppStore {
    var macAnalysisRequests: [Record] {
        records.filter(MacAnalysisRequest.contains).sorted { left, right in
            if left.done != right.done { return !left.done }
            return left.created > right.created
        }
    }

    var activeMacRequest: Record? { macAnalysisRequests.first { MacAnalysisRequest.state($0).status.active } }

    func requestMacAnalysis(regenerating overview: Record?) {
        guard activeMacRequest == nil, state.recoveryRequired != true else { return }
        guard !endpoint.isEmpty else { macActionError = "Pair DayOS with your server first."; return }
        macActionError = nil
        _ = edit(MacAnalysisRequest.make(regenerating: overview?.id))
    }

    func changeMacRequest(_ request: Record, retry: Bool) async {
        guard !macActionBusy else { return }
        macActionBusy = true; defer { macActionBusy = false }
        macActionError = nil
        let command = MacCommand(action: retry ? "retry" : "cancel", id: request.id,
                                 attempt: retry ? MacAnalysisRequest.make(regenerating: nil).id : nil)
        do {
            await sync()
            _ = try await sendMacCommand(command)
            await sync()
        } catch {
            macActionError = "Could not \(retry ? "retry" : "cancel") the request: \(error.localizedDescription). Check the connection and refresh."
            await sync()
        }
    }

    func provenance(for overview: Record) -> GenerationProvenance? {
        let id = GenerationProvenance.recordID(for: overview.id)
        guard let record = records.first(where: { $0.id == id && $0.kind == "setting" }) else { return nil }
        return try? JSONDecoder().decode(GenerationProvenance.self, from: Data(record.body.utf8))
    }

    func generate(deep: Bool, focused: Record? = nil, request: Record? = nil) async {
        guard !generating, state.recoveryRequired != true else { return }
        #if !os(macOS)
        guard request == nil, !deep else { return }
        #endif
        generating = true; defer { generating = false }
        if !syncing { await sync() }
        let workspace = workspaceVersion
        guard state.recoveryRequired != true else { return }
        var initialRequest: Record?
        if let request {
            do { initialRequest = try await claimMacRequest(request) }
            catch { macActionError = "Could not start analysis: \(error.localizedDescription). Refresh the request and try again."; await sync(); return }
        }
        let selected = focused.flatMap { candidate in records.first { $0.id == candidate.id } }
        if focused != nil && selected == nil {
            if let initialRequest { try? await finishMacRequest(initialRequest, error: "The source is no longer available.") }
            else { notice = "The source is no longer available." }
            return
        }
        let snapshot = records
        let input = PlanningEngine.context(records: snapshot, deep: deep, focused: selected)
        let prompt = input.text
        do {
            let result: PlanResult
            #if os(macOS)
            if deep { result = try await PlanningEngine.mlx(prompt) }
            else { result = try await PlanningEngine.apple(prompt) }
            #else
            result = try await PlanningEngine.apple(prompt)
            #endif
            try Task.checkCancellation()
            guard workspace == workspaceVersion, state.recoveryRequired != true else {
                throw AppError(message: "The workspace changed while generating. Review recovery and try again.")
            }
            let rawSummary = result.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawSummary.isEmpty else { throw AppError(message: "The model returned an empty overview.") }
            let summary = BriefingText.cleanForDisplay(rawSummary)
            let fingerprint = PlanningEngine.fingerprint(prompt)
            let overview = Record(kind: "overview", title: "Daily overview · \(Date().formatted(date: .abbreviated, time: .shortened))",
                                  body: String(summary.prefix(16000)),
                                  source: "\(input.sources.count) records · snapshot \(fingerprint.prefix(12))",
                                  model: String(result.model.prefix(100)))
            #if os(macOS)
            let device = "Mac"
            #else
            let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
            #endif
            let provenance = GenerationProvenance(capturedAt: input.capturedAt.ISO8601Format(), device: device,
                                                   promptFingerprint: fingerprint, sources: input.sources,
                                                   macRequestID: initialRequest?.id)
            let provenanceBody = String(decoding: try JSONEncoder().encode(provenance), as: UTF8.self)
            let metadata = Record(id: GenerationProvenance.recordID(for: overview.id), kind: "setting",
                                  title: "Generation sources", body: provenanceBody, source: overview.id)
            guard provenanceBody.utf8.count <= 200000 else { throw AppError(message: "Generation metadata exceeds the sync limit.") }
            var additions = [overview, metadata]
            var known = Set(records.filter { ["task", "event", "suggestion"].contains($0.kind) }.map { SuggestionEvidence.normalized($0.title) })
            for action in result.actions.prefix(5) {
                let title = String(action.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240))
                guard let source = snapshot.first(where: { $0.id == action.sourceID && $0.kind == "source" }),
                      input.sources.contains(where: { $0.id == source.id }),
                      records.contains(source),
                      SuggestionEvidence.isSupported(title: title, quote: action.evidence, source: source),
                      known.insert(SuggestionEvidence.normalized(title)).inserted else { continue }
                let date = SuggestionEvidence.explicitDue(action.due, source: source)
                let reason = String(action.reason.prefix(3000)) + "\n\nSource: " + source.title + "\nEvidence: “" + String(action.evidence.prefix(500)) + "”"
                additions.append(Record(kind: "suggestion", title: title, body: reason, due: date, source: overview.id, model: overview.model))
            }
            if let initialRequest {
                for i in additions.indices { additions[i].fitImportedTextToWireLimits() }
                try await finishMacRequest(initialRequest, additions: additions)
            } else { try saveGeneration(additions, overview: overview) }
        } catch {
            if let initialRequest {
                let message = error is CancellationError ? "Generation interrupted." : String(error.localizedDescription.prefix(450))
                if workspace == workspaceVersion && state.recoveryRequired != true {
                    do { try await finishMacRequest(initialRequest, error: message) }
                    catch { macActionError = "Could not confirm the analysis outcome. Refresh request status; an unfinished attempt expires automatically." }
                }
                await sync()
            } else if !(error is CancellationError) { notice = "Generation failed: \(error.localizedDescription). Existing overviews were preserved." }
        }
    }
    func acceptSuggestion(_ suggestion: Record) {
        let id = "task-" + suggestion.id
        if !records.contains(where: { $0.id == id }) {
            let task = Record(id: id, kind: "task", title: suggestion.title, body: suggestion.body, due: suggestion.due, start: suggestion.start, end: suggestion.end, source: "Approved AI suggestion")
            guard edit(task) else { return }
        }
        var updated = suggestion; updated.done = true; _ = edit(updated)
    }
}
