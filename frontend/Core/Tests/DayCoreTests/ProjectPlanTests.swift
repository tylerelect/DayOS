import Foundation
import Testing
@testable import DayCore

struct ProjectPlanTests {
    @Test func exactAndAggregatePlanning() throws {
        let input = "A\tLesson 1\t1\t1\t20\t\nA\tLesson 2\t1\t0\t40\t\nB\tModule\t2\t1\t60\t20"
        var plan = ProjectPlan(); plan.items = try #require(ProjectPlan.parse(input))
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = try #require(TimeZone(identifier: "America/Detroit"))
        let now = try #require(PlannerDates.calendarInstant("2026-12-03", calendar: calendar))
        let m = plan.metrics(deadline: "2026-12-07", today: now, calendar: calendar)
        #expect(m.count == 4 && m.completed == 2 && m.days == 3)
        #expect(m.totalMinutes == 180 && m.remainingMinutes == 140 && m.dailyMinutes == 47)
        #expect(!m.estimated)
        #expect(ProjectPlan.parse(plan.tsv) == plan.items)
        plan.items[2].setCompleted(0)
        #expect(plan.items[2].completedMinutes == nil)
        #expect(plan.metrics(deadline: "2026-12-02", today: now, calendar: calendar).dailyMinutes == nil)
        plan.extraPerLesson = true; plan.speedPercent = 200
        #expect(plan.metrics(deadline: "", today: now, calendar: calendar).remainingMinutes == 140)
    }
    @Test func customWeekdaysAndCapacity() throws {
        var p = ProjectPlan(); p.extraMinutes = 0
        p.items = try #require(ProjectPlan.parse("A\tCourse\t1\t0\t140"))
        p.weekdayMask = 0b0100101; p.studyDays = 3; p.dailyCapacity = 60
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = try #require(TimeZone(identifier: "America/Detroit"))
        let today = try #require(PlannerDates.calendarInstant("2026-12-03", calendar: calendar))
        let m = p.metrics(deadline: "2026-12-07", today: today, calendar: calendar)
        #expect(p.valid && m.days == 2 && m.dailyMinutes == 70 && m.shortfall == 20 && m.requiredStudyDays == 3)
        #expect(m.forecast == PlannerDates.calendarInstant("2026-12-09", calendar: calendar))
        p.toggleWeekday(5); #expect(p.studyDays == 2 && p.valid)
        p.dailyCapacity = 0; #expect(p.metrics(deadline: "2026-12-07", today: today, calendar: calendar).forecast == nil)
        p.weekdayMask = 0; #expect(!p.valid)
    }
    @Test func screenshotSectionText() throws {
        let text = "Section 8: Subnetting\n0 / 16 | 1hr 37min\nSection 1: Welcome\n7 / 7 | 29min\nSection 9: Cropped"
        let result = try #require(ProjectPlan.sectionSummaries(text))
        #expect(result.items.map(\.minutes) == [29,97] && result.items.map(\.completed) == [7,0] && result.skipped == 1)
        #expect(ProjectPlan.sectionSummaries(text + "\nSection 8: Subnetting\n1 / 16 | 97min") == nil)
        #expect(ProjectPlan.sectionSummaries("Section 2: Bad\n2 / 1 | 2min") == nil)
    }
    @Test func validationAndWireRoundTrip() throws {
        #expect(ProjectPlan.parse("A\tBad\t2\t3\t60") == nil)
        #expect(ProjectPlan.parse("A\tBad\t2\t1\t60\t61") == nil)
        var record = Record(kind: "project", title: "Course")
        var plan = ProjectPlan(); plan.items = try #require(ProjectPlan.parse("A\tModule\t4\t1\t120")); record.projectPlan = plan
        #expect(plan.metrics(deadline: "").estimated)
        let encoded = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(Record.self, from: encoded) == record)
        var updated = record; updated.projectPlan?.items[0].setCompleted(2)
        #expect(updated.differences(from: record).contains(where: { $0.hasPrefix("Project plan:") }))
        var state = SyncState(); state.edit(record); state.markAttempted(try #require(state.pending.first).id); state.edit(updated)
        #expect(state.pending.count == 2)
        #expect(state.pending[0].record.projectPlan == record.projectPlan)
    }
}

extension ProjectPlanTests {
    @Test func studyHistoryAndSafeMerge() throws {
        var p = ProjectPlan(); p.extraMinutes = 0; p.items = try #require(ProjectPlan.parse("04. IOS\tA\t1\t1\t20\n04. IOS\tB\t1\t0\t40\n05. Transport\tTransport\t2\t0\t60"))
        let rows = try #require(ProjectPlan.parseHistory("2026-12-02\t60\t30\n2026-12-03\t30\t30")); p.history = rows
        #expect(ProjectPlan.parseHistory(p.historyTSV) == rows)
        #expect(ProjectPlan.parseHistory("2026-12-03\t30\t0\n2026-12-03\t10\t0") == nil)
        #expect(ProjectPlan.parseHistory("2026-02-30\t30\t0") == nil)
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = try #require(TimeZone(identifier: "America/Detroit"))
        let now = try #require(PlannerDates.calendarInstant("2026-12-03", calendar: calendar))
        let h = p.studyHistory(deadline: "", today: now, calendar: calendar)
        #expect(h.actual == 90 && h.earned == 60 && h.elapsed == 2)
        #expect(h.forecast == PlannerDates.calendarInstant("2026-12-07", calendar: calendar))
        let incoming = try #require(ProjectPlan.parse("04. IOS\tIOS\t2\t2\t60\n05. Transport\tTransport\t2\t1\t60\n06. New\tNew\t1\t0\t30\n07. New\tNew\t1\t0\t10"))
        let merge = try #require(ProjectPlan.mergeCourseSections(existing: p.items, incoming: incoming))
        #expect(merge.items[0...1] == p.items[0...1] && merge.items[2].completed == 1 && merge.added == 2 && merge.updated == 1)
        // Reviewed import rows: one decision per section, conflicts keep existing values.
        #expect(merge.rows.map(\.key) == ["section:4", "section:5", "section:6", "section:7"])
        #expect(merge.rows.map(\.outcome) == ["conflict", "updated", "added", "added"])
        #expect(merge.rows[0].existing == Array(p.items[0...1]) && merge.rows[0].incoming == [incoming[0]])
        #expect(merge.rows[2].existing.isEmpty)
        let again = try #require(ProjectPlan.mergeCourseSections(existing: merge.items, incoming: incoming))
        #expect(again.items == merge.items && again.added == 0 && again.updated == 0)
        #expect(again.rows.map(\.outcome) == ["conflict", "retained", "retained", "retained"])
        let same = try #require(ProjectPlan.mergeCourseSections(existing: merge.items, incoming: merge.items))
        #expect(same.items == merge.items && same.rows.allSatisfy { $0.outcome == "retained" })
        let wire = try JSONEncoder().encode(p)
        #expect(try JSONDecoder().decode(ProjectPlan.self, from: wire) == p)
    }
    @Test func calendarAwareStudySlots() throws {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = try #require(TimeZone(identifier: "America/Detroit"))
        let now = try #require(PlannerDates.calendarInstant("2026-12-03", calendar: calendar))
        var project = Record(id: "course", kind: "project", title: "Course", due: "2026-12-04")
        var plan = ProjectPlan(); plan.extraMinutes = 0; plan.dailyCapacity = 90; plan.items = try #require(ProjectPlan.parse("A\tCourse\t1\t0\t180")); project.projectPlan = plan
        let busy = Record(kind: "event", title: "Work", start: "2026-12-03T09:30:00-05:00", end: "2026-12-03T10:00:00-05:00")
        var allDay = Record(kind: "event", title: "All day", start: "2026-12-04", end: "2026-12-05"); allDay.allDay = true
        let slots = ProjectStudyScheduler.slots(project: project, records: [busy,allDay], now: now, calendar: calendar, startHour: 9, endHour: 12)
        #expect(slots.map(\.minutes) == [30,60])
        #expect(slots.first?.start == PlannerDates.instant("2026-12-03T09:00:00-05:00"))
        #expect(slots.last?.start == PlannerDates.instant("2026-12-03T10:00:00-05:00"))
        let booked = ProjectStudyScheduler.task(project: project, slot: try #require(slots.first))
        #expect(booked.project == project.id && booked.estimatedMinutes == 30 && booked.source == ProjectStudyScheduler.source)
        let after = ProjectStudyScheduler.slots(project: project, records: [busy,allDay,booked], now: now, calendar: calendar, startHour: 9, endHour: 12)
        #expect(after.map(\.minutes) == [60])
        #expect(after.first?.start == slots.last?.start)
    }
}
