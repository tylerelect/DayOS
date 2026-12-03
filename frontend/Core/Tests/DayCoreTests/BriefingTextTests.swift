import Testing
@testable import DayCore

struct BriefingTextTests {
    @Test func hidesCalendarEnumerationAndLowValueModelFiller() {
        let input = "Today's schedule: Lights Off (2026-12-01 03:00-03:00 UTC) and 💪 Exercise (2026-12-01 13:45-15:00 UTC). Evening: integrated behavioral health (2026-12-01 17:00-17:30 UTC)."
        let result = BriefingText.cleanForDisplay(input + " Record 215 contains no new information. Missing context: project assignments and task dependencies.")
        #expect(result == "No additional priorities or next steps. See Today for your schedule.")
    }

    @Test func removesWireIdentifiers() {
        let id = "event-" + String(repeating: "a", count: 64)
        #expect(BriefingText.cleanForDisplay("Finish report (\(id)).") == "Finish report.")
        #expect(BriefingText.cleanForDisplay("Draft (2d49162d-fefe-49c0-b4ba-1320267e5683).") == "Draft.")
    }

    @Test func removesUnparenthesizedTimesAndKeepsDueDates() {
        let result = BriefingText.cleanForDisplay("Priorities: Finish the report. Due Dec 2, 2026. Meeting 5:30 PM–6:00 PM UTC.")
        #expect(result.contains("Due Dec 2, 2026"))
        #expect(result.contains("Priorities: Finish the report.") && result.contains("Due Dec 2, 2026."))
        #expect(!result.contains("5:30") && !result.contains("6:00") && !result.contains("UTC"))
    }
}
