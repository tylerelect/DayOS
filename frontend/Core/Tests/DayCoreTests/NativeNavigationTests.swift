import Foundation
import Testing
@testable import DayCore

@MainActor
struct NativeNavigationTests {
    private let workspace = UUID()
    private func candidate() throws -> RecurrenceAnalysis.Candidate {
        let records = ["2026-11-09", "2026-11-16", "2026-11-23", "2026-11-30"].enumerated().map { index, date in
            Record(id: "event-\(index)", kind: "event", title: "Exercise", start: date + "T08:45:00-05:00")
        }
        return try #require(RecurrenceAnalysis.analyze(records, now: Date(timeIntervalSince1970: 1796245200), timeZone: TimeZone(identifier: "America/Detroit")!).first)
    }
    private func open(_ nav: NativeNavigation, _ c: RecurrenceAnalysis.Candidate, records: [Record] = [], lane: NativeNavigation.Lane = .home) {
        nav.setPath([.recurrence(c)], lane: lane, records: records, workspaceVersion: workspace)
    }
    @Test func independentTabPathsAndStableWorkTab() {
        let nav = NativeNavigation()
        #expect(nav.tab == .home && nav.work == .academics)
        nav.setPath([.section(.tasks)], lane: .home, records: [], workspaceVersion: workspace)
        nav.selectTab(.work)
        nav.work = .projects
        #expect(nav.tab == .work && nav.work == .projects)
        nav.work = .academics
        nav.selectTab(.settings)
        nav.setPath([.section(.trash)], lane: .settings, records: [], workspaceVersion: workspace)
        nav.selectTab(.home)
        #expect(nav.path(.home) == [.section(.tasks)])
        nav.selectTab(.settings)
        #expect(nav.path(.settings) == [.section(.trash)])
    }
    @Test func evidenceAndSyncKeepDraftAndOriginalRevision() throws {
        let nav = NativeNavigation(), c = try candidate()
        var original = RecurrenceAnalysis.reviewRecord(for: c, decision: "unreviewed", records: [])
        original.revision = 7
        open(nav, c, records: [original])
        nav.choose(.reviewed)
        var changed = original; changed.body = "dismissed"; changed.revision = 12
        nav.setPath([.recurrence(c), .evidence, .occurrence(c.occurrences[0])], lane: .home, records: [changed], workspaceVersion: workspace)
        nav.setPath([.recurrence(c)], lane: .home, records: [changed], workspaceVersion: workspace)
        #expect(nav.review?.decision == .reviewed && nav.review?.isDirty == true)
        #expect(!nav.asksToDiscard)
        var queued = SyncState()
        nav.saveReview(workspaceVersion: workspace, recoveryRequired: false) { for record in $0 { queued.edit(record) } }
        #expect(queued.pending.count == 2)
        #expect(queued.pending.contains { $0.record.id == c.id + "-series" })
        #expect(queued.pending.first?.base == 7)
        #expect(queued.pending.first?.record.kind == "setting")
        #expect(queued.pending.first?.record.body == "reviewed")
        #expect(nav.path(.home).isEmpty)
        open(nav, c, records: queued.allRecords)
        #expect(nav.review?.decision == .reviewed && nav.review?.isDirty == false)
    }
    @Test func failedSaveRetainsDraftAndRecoveryDoesNotWrite() throws {
        struct DiskError: Error {}
        let nav = NativeNavigation(), c = try candidate()
        open(nav, c); nav.choose(.dismissed)
        nav.saveReview(workspaceVersion: workspace, recoveryRequired: false) { _ in throw DiskError() }
        #expect(nav.saveError != nil && nav.review?.isDirty == true)
        #expect(nav.path(.home) == [.recurrence(c)])
        var writes = 0
        nav.saveReview(workspaceVersion: UUID(), recoveryRequired: false) { _ in writes += 1 }
        nav.saveReview(workspaceVersion: workspace, recoveryRequired: true) { _ in writes += 1 }
        #expect(writes == 0 && nav.review?.decision == .dismissed)
        nav.saveReview(workspaceVersion: workspace, recoveryRequired: false) { _ in writes += 1 }
        #expect(writes == 1 && nav.review == nil)
    }
    @Test func saveRecurringSeriesLinksOccurrencesAndProfile() throws {
        let nav = NativeNavigation(), c = try candidate()
        let occurrences = c.occurrences.map { occurrence in
            Record(id: occurrence.id, kind: "event", title: occurrence.title, start: occurrence.date + "T08:45:00-05:00", end: occurrence.date + "T09:45:00-05:00")
        }
        open(nav, c, records: occurrences)
        nav.chooseCategory(.habit)
        nav.choose(.reviewed)
        nav.editSeries(title: "Morning exercise", profile: .work, appleApproved: true)
        var queued = SyncState()
        nav.saveReview(workspaceVersion: workspace, recoveryRequired: false) { for record in $0 { queued.edit(record) } }
        let saved = queued.allRecords
        let series = try #require(saved.first { $0.id == c.id + "-series" })
        #expect(series.kind == "task" && series.model == "habit")
        #expect(series.profile == "Work" && series.appleApproved == true)
        #expect(series.recurrence == c.rule && series.title == "Morning exercise")
        #expect(occurrences.allSatisfy { item in saved.first(where: { $0.id == item.id })?.parent == series.id })
    }
    @Test func ignoreDoesNotDeleteButConfirmedDeletionQueuesAppleIntent() throws {
        let nav = NativeNavigation(), c = try candidate()
        let source = Record(id: c.occurrences[0].id, kind: "event", title: "Synthetic original")
        open(nav, c, records: [source])
        nav.choose(.dismissed)
        var saved: [Record] = []
        nav.saveReview(workspaceVersion: workspace, recoveryRequired: false) { saved = $0 }
        #expect(saved.count == 1 && saved.first?.body == "dismissed")
        #expect(saved.allSatisfy { !$0.deleted && $0.appleDeleteRequested != true })

        open(nav, c, records: [source] + saved)
        nav.choose(.deleted)
        nav.saveReview(workspaceVersion: workspace, recoveryRequired: false) { saved = $0 }
        let removed = try #require(saved.first { $0.id == source.id })
        #expect(removed.deleted && removed.appleDeleteRequested == true)
    }

    @Test func deletingSeriesPreservesCompletedAndPastOccurrences() throws {
        let nav = NativeNavigation(), c = try candidate()
        let past = Record(id: c.occurrences[0].id, kind: "event", title: "Past", start: "2000-01-01T09:00:00Z", end: "2000-01-01T10:00:00Z")
        let completed = Record(id: c.occurrences[1].id, kind: "task", title: "Completed", done: true)
        let future = Record(id: c.occurrences[2].id, kind: "event", title: "Future", start: Date().addingTimeInterval(86400).ISO8601Format(), end: Date().addingTimeInterval(90000).ISO8601Format())
        open(nav, c, records: [past, completed, future]); nav.choose(.deleted)
        var saved: [Record] = []
        nav.saveReview(workspaceVersion: workspace, recoveryRequired: false) { saved = $0 }
        #expect(!saved.contains { $0.id == past.id || $0.id == completed.id })
        #expect(saved.contains { $0.id == future.id && $0.deleted })
    }

    @Test func invalidSeriesDraftDoesNotQueueRecords() throws {
        let nav = NativeNavigation(), c = try candidate()
        open(nav, c); nav.chooseCategory(.task); nav.editSeries(title: String(repeating: "x", count: 1001))
        var writes = 0
        nav.saveReview(workspaceVersion: workspace, recoveryRequired: false) { _ in writes += 1 }
        #expect(writes == 0 && nav.review?.isDirty == true && nav.saveError != nil)
    }
    @Test func cleanBackDirtyBackAndBothDiscardChoices() throws {
        let nav = NativeNavigation(), c = try candidate()
        open(nav, c)
        nav.backFromReview(records: [], workspaceVersion: workspace)
        #expect(nav.path(.home).isEmpty && !nav.asksToDiscard)
        open(nav, c); nav.choose(.dismissed)
        nav.backFromReview(records: [], workspaceVersion: workspace)
        #expect(nav.asksToDiscard && nav.review?.isDirty == true)
        nav.keepEditing()
        #expect(!nav.asksToDiscard && nav.review?.decision == .dismissed)
        nav.backFromReview(records: [], workspaceVersion: workspace)
        // SwiftUI may dismiss the alert binding before invoking its action.
        nav.asksToDiscard = false
        nav.discardChanges(records: [], workspaceVersion: workspace)
        #expect(nav.review == nil && nav.path(.home).isEmpty)
        open(nav, c)
        #expect(nav.review?.decision == .unreviewed)
    }
    @Test func tabSwitchAndRecoveryGuardDirtyReview() throws {
        let nav = NativeNavigation(), c = try candidate()
        open(nav, c); nav.choose(.dismissed)
        nav.setPath([.recurrence(c), .occurrences], lane: .home, records: [], workspaceVersion: workspace)
        nav.selectTab(.calendar)
        #expect(nav.tab == .home && nav.asksToDiscard)
        nav.keepEditing()
        #expect(nav.path(.home).count == 2 && nav.review?.decision == .dismissed)
        nav.requestRecovery(phone: true)
        #expect(nav.asksToDiscard && nav.tab == .home)
        nav.discardChanges(records: [], workspaceVersion: workspace)
        #expect(nav.tab == .home && nav.path(.home) == [.section(.recovery)])
        #expect(nav.review == nil)
        nav.selectTab(.home); open(nav, c)
        nav.selectTab(.work); nav.selectTab(.home)
        #expect(nav.path(.home) == [.recurrence(c)] && nav.review?.isDirty == false)
    }
    @Test func splitSelectionGuardAndCleanRecoveryRoute() throws {
        let nav = NativeNavigation(), c = try candidate()
        open(nav, c, lane: .split); nav.choose(.dismissed)
        nav.selectSection(.calendar)
        #expect(nav.section == .today && nav.asksToDiscard)
        nav.keepEditing()
        nav.selectSection(.calendar)
        nav.discardChanges(records: [], workspaceVersion: workspace)
        #expect(nav.section == .calendar && nav.path(.split).isEmpty)
        nav.requestRecovery(phone: false)
        #expect(nav.section == .recovery)
    }
}
