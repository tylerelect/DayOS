import Foundation
import Testing
@testable import DayCore

private func fixtureHash(_ namespace: String, _ value: String) -> String {
    var hash: UInt64 = 14695981039346656037
    for byte in value.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
    return namespace + "-" + String(repeating: String(format: "%016llx", hash), count: 4)
}

struct CalendarImportPlannerTests {
    typealias Planner = CalendarImportPlanner
    private func event(_ index: Int = 0, device: String = "a", calendar: String = "Personal", external: String = "external-1", title: String = "Meeting", local: Bool = false, occurrence: String = "", rules: String = "") -> Planner.EventSnapshot {
        let calendarID = "calendar-\(device)-\(calendar)"
        return .init(index: index, source: "Calendar: iCloud/\(calendar)", providerTitle: "iCloud",
                     sourceKey: CalendarIdentity.portableSource(localIdentifier: "account-\(device)", title: "iCloud", type: "1", localOnly: local),
                     legacySourceKey: "account-\(device)", localOnly: local, calendarID: calendarID, calendar: calendar, calendarType: "1",
                     externalID: external, localID: "event-\(device)-\(index)", title: title, body: "Notes", start: "2026-12-03T15:00:00Z", end: "2026-12-03T16:00:00Z",
                     allDay: false, recurring: !occurrence.isEmpty, occurrence: occurrence, legacyOccurrence: occurrence, legacyPortableOccurrence: occurrence,
                     rules: rules, legacyContainer: fixtureHash("container", calendarID))
    }
    private func scope(_ e: Planner.EventSnapshot) -> Planner.Scope {
        (e.sourceKey, e.providerTitle, e.calendar, e.calendarType, e.legacyContainer, e.localOnly ? e.calendarID : e.calendar, e.localOnly)
    }
    private func plan(_ events: [Planner.EventSnapshot], _ records: [Record], scopes: [Planner.Scope]? = nil) -> Planner.ScanResult {
        Planner.match(events, records: records, calendars: scopes ?? events.first.map { [scope($0)] } ?? [], start: .distantPast, end: .distantFuture, hash: fixtureHash)
    }
    private func acknowledge(_ e: Planner.EventSnapshot) -> Record {
        var r = Planner.makeRecord(e, hash: fixtureHash)
        r.appleBaseline = Planner.baseline(r, hash: fixtureHash)
        r.revision = 1
        return r
    }
    @Test func unchangedCrossDeviceImportAndChangedTitle() throws {
        let old = acknowledge(event())
        let repeated = plan([event(device: "b")], [old])
        #expect(repeated.items.isEmpty && repeated.missing.isEmpty && repeated.ambiguous.isEmpty)
        let changed = plan([event(device: "b", title: "Changed")], [old])
        #expect(changed.items.count == 1)
        #expect(changed.items.first?.record.id == old.id)
        #expect(changed.items.first?.record.title == "Changed")
    }
    @Test func separateOccurrencesAndDistinctSameContent() {
        let a = event(occurrence: "2026-12-03T15:00:00Z", rules: "daily")
        let old = acknowledge(a)
        let same = event(device: "b", occurrence: a.occurrence, rules: "weekly")
        let other = event(1, device: "b", occurrence: "2026-12-04T15:00:00Z", rules: "weekly")
        #expect(Planner.makeRecord(same, hash: fixtureHash).id == old.id)
        #expect(Planner.makeRecord(other, hash: fixtureHash).id != old.id)
        let separate = plan([event(), event(1, external: "external-2")], [])
        #expect(separate.items.count == 2)
    }
    @Test func renamedCalendarRetainsExistingRecord() {
        let old = acknowledge(event())
        let result = plan([event(device: "b", calendar: "Renamed")], [old])
        #expect(result.items.first?.record.id == old.id)
        #expect(result.missing.isEmpty && result.ambiguous.isEmpty)
    }
    @Test func ignoredCalendarSkipsImportAndPreservesExistingDayOSRecord() {
        let regular = event(calendar: "Personal", external: "meeting")
        let holiday = event(calendar: "Holidays", external: "holiday")
        let existingHoliday = acknowledge(holiday)
        let ignored = existingHoliday.appleContainer ?? ""
        let result = Planner.match([regular, holiday], records: [existingHoliday],
            calendars: [scope(regular), scope(holiday)], start: .distantPast, end: .distantFuture,
            hash: fixtureHash, ignoredContainers: [ignored])
        #expect(result.items.map(\.record.title) == [regular.title])
        #expect(result.missing.isEmpty)
        #expect(result.ambiguous.isEmpty)
    }
    @Test func ambiguousScopesAndLocalCalendarsStaySeparate() {
        let a = event()
        let old = acknowledge(a)
        let result = plan([a], [old], scopes: [scope(a), scope(a)])
        #expect(result.items.isEmpty && result.missing.isEmpty && !result.ambiguous.isEmpty)
        let local = acknowledge(event(local: true))
        let second = plan([event(device: "b", local: true)], [local])
        #expect(second.items.count == 1 && second.items.first?.record.id != local.id)
        #expect(second.missing.isEmpty)
    }
    @Test func weakIdentifierChangesRequireReview() {
        let old = acknowledge(event(external: ""))
        let changed = plan([event(device: "b", external: "", title: "Changed")], [old])
        #expect(changed.items.isEmpty && changed.missing.isEmpty && !changed.ambiguous.isEmpty)
    }
    @Test func legacyIdentityMigrationPreservesID() {
        let e = event()
        var old = acknowledge(e)
        old.id = "legacy-record"
        old.appleIdentity = fixtureHash("original-event", e.externalID)
        old.appleContainer = e.legacyContainer
        let result = plan([event(device: "b")], [old])
        #expect(result.items.first?.record.id == old.id)
        #expect(result.missing.isEmpty)
    }
    @Test func tenThousandSharedRecordsReimportWithoutNewOperations() {
        let events = (0..<10_000).map { event($0, external: "shared-\($0)") }
        let records = events.map(acknowledge)
        let other = (0..<10_000).map { event($0, device: "b", external: "shared-\($0)") }
        let result = plan(other, records)
        #expect(result.items.isEmpty && result.missing.isEmpty && result.ambiguous.isEmpty)
    }
    // Source-only regression fixture (not executed in the handoff session).
    @Test func allDayKeysAcceptMidnightAndLastSecondEnds() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        let dec3 = try #require(utc.date(from: DateComponents(year: 2026, month: 12, day: 3)))
        let dec5 = try #require(utc.date(from: DateComponents(year: 2026, month: 12, day: 5)))
        let midnight = Planner.allDayKeys(start: dec3, end: dec5, calendar: utc)
        #expect(midnight.start == "2026-12-03" && midnight.end == "2026-12-05")
        let lastSecond = Planner.allDayKeys(start: dec3, end: dec5.addingTimeInterval(-1), calendar: utc)
        #expect(lastSecond.start == "2026-12-03" && lastSecond.end == "2026-12-05")
        let zeroLength = Planner.allDayKeys(start: dec3, end: dec3, calendar: utc)
        #expect(zeroLength.start == "2026-12-03" && zeroLength.end == "2026-12-04")
    }
    // Source-only regression fixture (not executed in the handoff session).
    @Test func sameTitleAndTimeWithDistinctExternalIDsStayDistinct() {
        let result = plan([event(0, external: "external-a"), event(1, external: "external-b")], [])
        #expect(result.items.count == 2)
        #expect(Set(result.items.map(\.record.id)).count == 2)
        #expect(result.ambiguous.isEmpty)
    }
}
