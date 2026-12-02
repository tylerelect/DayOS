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
