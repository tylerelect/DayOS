import Foundation
import Testing
@testable import DayCore

struct GenerationProvenanceTests {
    @Test func sourceVersionsAndRequestLinkSurviveSyncEncoding() throws {
        let request = MacAnalysisRequest.make(regenerating: "overview-old")
        #expect(MacAnalysisRequest.contains(request))
        #expect(request.source == "overview-old")
        #expect(!request.done)

        let value = GenerationProvenance(capturedAt: "2026-11-30T12:00:00Z", device: "Mac",
                                         promptFingerprint: "prompt",
                                         sources: [.init(id: "source", revision: 12, fingerprint: "evidence", focused: true)],
                                         macRequestID: request.id)
        let metadata = Record(id: GenerationProvenance.recordID(for: "overview-new"), kind: "setting",
                              title: "Generation sources",
                              body: String(decoding: try JSONEncoder().encode(value), as: UTF8.self),
                              source: "overview-new")
        let change = try JSONDecoder().decode(Page.self,
            from: JSONEncoder().encode(Page(cursor: 15, changes: [Change(record: metadata)])))
        var state = SyncState()
        state.apply(change)
        let received = try #require(state.records[metadata.id])
        let decoded = try JSONDecoder().decode(GenerationProvenance.self, from: Data(received.body.utf8))
        #expect(decoded == value)
    }

    @Test func requestIsRecognizedOnlyAsAnExplicitSetting() {
        var request = MacAnalysisRequest.make(regenerating: nil)
        request.kind = "source"
        #expect(MacAnalysisRequest.contains(request) == false)
        request.kind = "setting"
        request.deleted = true
        #expect(MacAnalysisRequest.contains(request) == false)
    }
}
