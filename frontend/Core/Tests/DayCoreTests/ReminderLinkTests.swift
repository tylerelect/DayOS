import Foundation
import Testing
@testable import DayCore

struct ReminderLinkTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var record: Record {
        Record(id: "assignment-1", kind: "task", title: "Study", due: "2027-01-20", start: start.ISO8601Format(), end: start.addingTimeInterval(3600).ISO8601Format())
    }
    @Test func markerRoundTripsAndRejectsUnmanagedURLs() throws {
        let marker = ReminderLink(id: record.id, baseline: ReminderProjection(record))
        #expect(ReminderLink(url: marker.url) == marker)
        #expect(ReminderLink(url: URL(string: "https://example.com/task")) == nil)
        #expect(ReminderLink(url: URL(string: "dayos-reminder://task?id=x&done=2&minute=0")) == nil)
        #expect(ReminderLink(url: URL(string: "dayos-reminder://task?id=x&done=0&minute=999999999999")) == nil)
    }
    @Test func appleCompletionAndReopen() {
        let baseline = ReminderProjection(record)
        let link = ReminderLink(id: record.id, baseline: baseline)
        var completed = baseline; completed.done = true
        #expect(link.merge(dayOS: baseline, apple: completed) == .merged(completed))
        let updated = ReminderLink.apply(completed, to: record)
        #expect(updated.done && updated.start == record.start && updated.due == record.due)
        let next = ReminderLink(id: record.id, baseline: completed)
        #expect(next.merge(dayOS: completed, apple: baseline) == .merged(baseline))
        #expect(!ReminderLink.apply(baseline, to: updated).done)
    }
    @Test func applePostponeMovesSessionAndKeepsDeadline() throws {
        let baseline = ReminderProjection(record)
        let nextEnd = start.addingTimeInterval(7200)
        let apple = ReminderProjection(done: false, date: nextEnd)
        let link = ReminderLink(id: record.id, baseline: baseline)
        #expect(link.merge(dayOS: baseline, apple: apple) == .merged(apple))
        let updated = ReminderLink.apply(apple, to: record)
        #expect(PlannerDates.instant(updated.start) == start.addingTimeInterval(3600))
        #expect(PlannerDates.instant(updated.end) == nextEnd)
        #expect(updated.due == record.due && !updated.done)
        #expect(ReminderProjection(updated) == apple)
    }
    @Test func simultaneousDateEditsConflictButIndependentEditsMerge() {
        let baseline = ReminderProjection(record)
        let local = ReminderProjection(done: false, date: start.addingTimeInterval(5400))
        let remote = ReminderProjection(done: false, date: start.addingTimeInterval(7200))
        let link = ReminderLink(id: record.id, baseline: baseline)
        #expect(link.merge(dayOS: local, apple: remote) == .conflict)
        var checked = baseline; checked.done = true
        var expected = local; expected.done = true
        #expect(link.merge(dayOS: local, apple: checked) == .merged(expected))
        #expect(link.merge(dayOS: local, apple: local) == .merged(local))
        #expect(link.merge(dayOS: baseline, apple: .init(done: false, date: nil)) == .conflict)
    }
    @Test func minutePrecisionAndNoSchedule() {
        let a = ReminderProjection(done: false, date: start.addingTimeInterval(5))
        let b = ReminderProjection(done: false, date: start.addingTimeInterval(35))
        #expect(a == b)
        let empty = ReminderProjection(done: false, date: nil)
        let link = ReminderLink(id: "a", baseline: empty)
        #expect(link.merge(dayOS: empty, apple: empty) == .merged(empty))
        #expect(ReminderLink(url: link.url) == link)
    }
}
