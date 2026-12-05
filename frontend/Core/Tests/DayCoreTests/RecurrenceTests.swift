import Foundation
import Testing
@testable import DayCore

struct RecurrenceTests {
    private let zone = TimeZone(identifier: "America/Detroit")!
    private func analyze(_ records: [Record], now: String = "2026-12-02T21:15:00Z") -> [RecurrenceAnalysis.Candidate] {
        RecurrenceAnalysis.analyze(records, now: PlannerDates.instant(now)!, timeZone: zone)
    }
    private func events(_ days: [String], title: String = "Exercise", source: String = "Calendar: Personal") -> [Record] {
        days.enumerated().map { i, d in Record(id: "event-\(i)-\(source)", kind: "event", title: title, start: d + "T08:45:00-05:00", source: source) }
    }
    @Test func screenshotWeekdayPatternStaysTentative() throws {
        let records = events(["2026-11-26","2026-11-27","2026-11-30","2026-12-01","2026-12-02","2026-12-03"], title: "💪 Exercise")
        let c = try #require(analyze(records).first)
        #expect(c.pattern == "Weekdays · Mon–Fri")
        #expect(c.historicalDays == 5 && c.occurrences.count == 6)
        #expect(c.occurrences.map(\.gapDays) == [nil,1,3,1,1,1])
        #expect(c.approximateTime == "08:45" && c.occurrences.last?.future == true)
        #expect(c.confidence == "Low" && c.rule == nil && c.nextDate == nil)
    }
    @Test func repeatedWeekdaysSuggestRuleAndAlreadyScheduledDate() throws {
        let days = ["2026-11-16","2026-11-17","2026-11-18","2026-11-19","2026-11-20","2026-11-23","2026-11-24","2026-11-25","2026-11-26","2026-11-27","2026-11-30","2026-12-01","2026-12-02","2026-12-03"]
        var rows = events(days, title: "Workout"); rows[1].title = "💪 Work out"
        let c = try #require(analyze(rows).first)
        #expect(c.confidence == "High" && c.rule == "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR")
        #expect(c.historicalDays == 13 && c.nextDate == "2026-12-03")
        #expect(c.variations.count == 2 && c.irregularities.contains { $0.contains("already represented") })
    }
    @Test func weeklyAndMonthlyAndBiweeklyRules() throws {
        let weekly = try #require(analyze(events(["2026-11-09","2026-11-16","2026-11-23","2026-11-30"])).first)
        #expect(weekly.rule == "FREQ=WEEKLY;BYDAY=MO" && weekly.nextDate == "2026-12-07")
        let monthly = try #require(analyze(events(["2026-09-15","2026-10-15","2026-11-15"])).first)
        #expect(monthly.rule == "FREQ=MONTHLY;BYMONTHDAY=15" && monthly.nextDate == "2026-12-15")
        let biweekly = try #require(analyze(events(["2026-11-02","2026-11-16","2026-11-30"])).first)
        #expect(biweekly.rule == "FREQ=WEEKLY;INTERVAL=2;BYDAY=MO" && biweekly.nextDate == "2026-12-14")
    }
    @Test func dailyAndFutureOnlyAndSingleDates() throws {
        let daily = try #require(analyze(events(["2026-11-26","2026-11-27","2026-11-28","2026-11-29","2026-11-30","2026-12-01","2026-12-02"])).first)
        #expect(daily.rule == "FREQ=DAILY" && daily.nextDate == "2026-12-03")
        #expect(analyze(events(["2026-11-26"])).isEmpty)
        let future = try #require(analyze(events(["2026-12-03","2026-12-04","2026-12-07"])).first)
        #expect(future.historicalDays == 0 && future.rule == nil)
    }
    @Test func gapsTimesAndContextPreventFalseMerges() throws {
        var a = events(["2026-11-02","2026-11-16","2026-11-23"],title: "Study Java")
        a[1].start = "2026-11-16T13:00:00-05:00"
        let b = events(["2026-11-02","2026-11-09"], title:"Study Java",source:"Calendar: School")
        let c = events(["2026-11-02","2026-11-09"], title:"Study Java 2")
        // fixture IDs must be unique
        let cUnique = c.enumerated().map { i,r in var x=r;x.id="other-\(i)";return x }
        let results = analyze(a+b+cUnique)
        #expect(results.count == 3)
        #expect(results.allSatisfy { $0.rule == nil })
        #expect(results.first?.approximateTime == nil)
    }
    @Test func tasksDueCompletionAndLinkedCalendarOccurrence() throws {
        let e = events(["2026-11-16","2026-11-23","2026-11-30"])
        let linked = CalendarTaskDetection.task(from: e[0])
        let due = ["2026-11-16","2026-11-23","2026-11-30"].enumerated().map { i,d in Record(id:"task-\(i)",kind:"task",title:"Homework",project:"CS",due:d) }
        var other = due[0]; other.id="math";other.project="math"
        var deleted = due[0]; deleted.id="deleted";deleted.deleted=true;deleted.due="2026-11-09"
        let results = analyze(e+[linked,other,deleted]+due)
        #expect(results.count == 2)
        #expect(results.allSatisfy { $0.occurrences.count == 3 })
        let homework = try #require(results.first { $0.title == "Homework" })
        #expect(homework.approximateTime == nil && homework.rule == "FREQ=WEEKLY;BYDAY=MO")
        #expect(homework.occurrences.map(\.date) == ["2026-11-16","2026-11-23","2026-11-30"])
    }
    @Test func daylightSavingKeepsLocalTimingAndDayGaps() throws {
        let r = ["2026-10-25T08:45:00-04:00","2026-11-01T08:45:00-05:00","2026-11-08T08:45:00-05:00"].enumerated().map { i,d in Record(id:"dst-\(i)",kind:"event",title:"Exercise",start:d) }
        let c = try #require(analyze(r).first)
        #expect(c.approximateTime == "08:45" && c.occurrences.map(\.gapDays) == [nil,7,7])
    }
    @Test func confirmedCompletionFallbackAndNoCreatedDateInference() throws {
        var a = Record(id:"a",kind:"task",title:"Laundry",done:true);a.completedAt="2026-11-16T15:00:00Z"
        var b = a;b.id="b";b.completedAt="2026-11-23T15:00:00Z"
        var c = a;c.id="c";c.completedAt="2026-11-30T15:00:00Z"
        let undated = Record(id:"d",kind:"task",title:"Laundry",created:"2026-11-29T15:00:00Z")
        let result = try #require(analyze([a,b,c,undated]).first)
        #expect(result.context.contains("Recorded completion") && result.historicalDays == 3)
    }
    @Test func stableReviewIdentityAndDifferentDetails() throws {
        let rows = events(["2026-11-16", "2026-11-23", "2026-11-30"])
        let c = try #require(analyze(rows).first)
        #expect(c.id == "recurrence-review-82a77270a41ba93a")
        #expect(analyze(Array(rows.dropFirst())).first?.id == c.id)
        var decision = RecurrenceAnalysis.reviewRecord(for: c, decision: "dismissed", records: rows)
        #expect(decision.kind == "setting" && decision.id == c.id)
        #expect(RecurrenceAnalysis.decision(for: c, records: rows + [decision]) == "dismissed")
        decision.revision = 9
        let restored = RecurrenceAnalysis.reviewRecord(for: c, decision: "unreviewed", records: rows + [decision])
        #expect(restored.revision == 9 && restored.body == "unreviewed")
        var other = rows[0]; other.id = "other"; other.body = "Different details"
        #expect(analyze(rows + [other]).first?.occurrences.count == 3)
        #expect(analyze(rows + [decision]) == analyze(rows))
    }
    @Test func sameDayDistinctTimesAreTentativeNotDuplicates() throws {
        var rows = events(["2026-11-16", "2026-11-16"])
        #expect(analyze(rows).isEmpty)
        rows[1].start = "2026-11-16T18:00:00-05:00"
        let c = try #require(analyze(rows).first)
        #expect(c.confidence == "Low" && c.rule == nil && c.occurrences.count == 2)
    }
    @Test func activityGroupsCountUniqueOccurrencesWithoutMergingReviewIdentity() throws {
        let rows = events(["2026-11-02", "2026-11-09", "2026-11-16"], title: "Workout")
        let first = try #require(analyze(rows).first)
        let second = RecurrenceAnalysis.Candidate(id: "recurrence-review-other", title: "💪 Work out", variations: first.variations, context: first.context, occurrences: first.occurrences, historicalDays: first.historicalDays, pattern: first.pattern, confidence: first.confidence, irregularities: first.irregularities, approximateTime: first.approximateTime, rule: first.rule, nextDate: first.nextDate)
        let groups = RecurrenceAnalysis.activityGroups([first, second])
        let group = try #require(groups.first)
        #expect(groups.count == 1 && group.candidates.map(\.id) == [first.id, second.id].sorted())
        #expect(group.occurrenceCount == 3)
    }
    @Test func activityGroupsSortByNextOccurrenceDate() throws {
        let base = try #require(analyze(events(["2026-12-01", "2026-12-08"], title: "Holiday")).first)
        func candidate(_ title: String, _ date: String) -> RecurrenceAnalysis.Candidate {
            var occurrence = base.occurrences[0]
            occurrence = .init(id: title, title: title, date: date, time: nil, future: true, gapDays: nil, kind: "event")
            return .init(id: "review-\(title)", title: title, variations: [title], context: "Calendar", occurrences: [occurrence], historicalDays: 1, pattern: "Annual", confidence: "Low", irregularities: [], approximateTime: nil, rule: nil, nextDate: nil)
        }
        let groups = RecurrenceAnalysis.activityGroups([candidate("Christmas", "2026-12-25"), candidate("April Fools", "2026-04-01"), candidate("Birthday", "2026-02-03")])
        #expect(groups.map(\.title) == ["Birthday", "April Fools", "Christmas"])
    }
}
