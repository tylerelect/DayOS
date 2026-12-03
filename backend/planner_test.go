package main

import (
	"testing"
	"time"
)

func TestAcademicAndCompletionRecords(t *testing.T) {
	s := testService(t)
	subject := Record{ID: "subject-one", Kind: "subject", Title: "Computer science"}
	submit(t, s, Mutation{ID: "subject-create", Record: subject})
	r := Record{ID: "study-one", Kind: "task", Title: "Review Java", Project: subject.ID, Parent: "assignment-one", EstimatedMinutes: 90, Start: "2026-12-01T12:00:00Z", End: "2026-12-01T13:30:00Z"}
	created := submit(t, s, Mutation{ID: "study-create", Record: r}).Record
	if created.Parent != r.Parent || created.EstimatedMinutes != 90 || created.CompletedAt != "" {
		t.Fatal(created)
	}
	done := *created
	done.Done = true
	result := submit(t, s, Mutation{ID: "study-complete", Base: done.Revision, Record: done}).Record
	if _, err := time.Parse(time.RFC3339, result.CompletedAt); err != nil {
		t.Fatal(err)
	}
	edited := *result
	edited.Title = "Renamed"
	edited.CompletedAt = ""
	saved := submit(t, s, Mutation{ID: "study-rename", Base: edited.Revision, Record: edited}).Record
	if saved.CompletedAt != result.CompletedAt {
		t.Fatal("completion date changed")
	}
	reopened := *saved
	reopened.Done = false
	latest := submit(t, s, Mutation{ID: "study-reopen", Base: reopened.Revision, Record: reopened}).Record
	if latest.CompletedAt != "" {
		t.Fatal("reopened task retained completion stamp")
	}
}

func TestAllDayEventRoundTrip(t *testing.T) {
	s := testService(t)
	yes := true
	event := Record{ID: "all-day", Kind: "event", Title: "Holiday", Start: "2026-12-02", End: "2026-12-03", AllDay: &yes, CalendarOverride: true}
	if !validRecord(event) {
		t.Fatal("valid all-day event rejected")
	}
	saved := submit(t, s, Mutation{ID: "all-day-create", Record: event}).Record
	if saved.AllDay == nil || !*saved.AllDay || !saved.CalendarOverride || saved.Start != event.Start {
		t.Fatal(saved)
	}
	event.End = event.Start
	if validRecord(event) {
		t.Fatal("zero-day event accepted")
	}
	event.End = "2026-12-03"
	event.Kind = "task"
	if validRecord(event) {
		t.Fatal("all-day flag accepted on task")
	}
}

func TestSeriesMetadataValidation(t *testing.T) {
	record := Record{ID: "series-1", Kind: "task", Title: "Morning run", Profile: "Work", Recurrence: "FREQ=WEEKLY;BYDAY=MO", AppleApproved: true, AppleLink: "event-identifier"}
	if !validRecord(record) {
		t.Fatal("valid recurring series rejected")
	}
	record.Profile = "Family"
	if validRecord(record) {
		t.Fatal("unknown profile accepted")
	}
}

func TestTaskPriorityRoundTripLegacyPreservationAndValidation(t *testing.T) {
	s := testService(t)
	task := Record{ID: "priority-task", Kind: "task", Title: "Study", Priority: "high"}
	created := submit(t, s, Mutation{ID: "priority-create", Record: task}).Record
	if created.Priority != "high" {
		t.Fatalf("priority was not stored: %+v", created)
	}

	// Older clients omit priority when they save other task edits.
	legacy := *created
	legacy.Revision = 0
	legacy.Priority = ""
	legacy.Title = "Study edited by old client"
	saved := submit(t, s, Mutation{ID: "priority-legacy-edit", Base: created.Revision, Record: legacy}).Record
	if saved.Priority != "high" {
		t.Fatalf("legacy edit erased priority: %+v", saved)
	}
	staleLegacy := *created
	staleLegacy.Title = "Offline old-client edit"
	staleLegacy.Priority = ""
	conflict := submit(t, s, Mutation{ID: "priority-legacy-conflict", Base: created.Revision, Record: staleLegacy}).Conflict
	if conflict == nil || conflict.Local.Priority != "high" {
		t.Fatalf("legacy conflict lost unchanged priority: %+v", conflict)
	}

	cleared := *saved
	cleared.Priority = "none"
	cleared.Revision = 0
	cleared = *submit(t, s, Mutation{ID: "priority-clear", Base: saved.Revision, Record: cleared}).Record
	if cleared.Priority != "none" {
		t.Fatalf("explicit None did not clear priority: %+v", cleared)
	}

	for _, value := range []string{"low", "medium", "high", "none"} {
		if !validRecord(Record{ID: "valid-priority", Kind: "task", Priority: value}) {
			t.Errorf("valid task priority %q rejected", value)
		}
	}
	if validRecord(Record{ID: "bad-priority", Kind: "task", Priority: "urgent"}) {
		t.Error("unknown priority accepted")
	}
	if validRecord(Record{ID: "event-priority", Kind: "event", Priority: "high"}) {
		t.Error("priority accepted on non-task record")
	}
}
