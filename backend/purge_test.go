package main

import (
	"errors"
	"strings"
	"testing"
)

func TestPurgeRedactsAndPermanentlyRejectsRecord(t *testing.T) {
	s := testService(t)
	created := submit(t, s, Mutation{ID: "create", Record: task("private", "Private title")})
	deleted := *created.Record
	deleted.Deleted = true
	deletedResult := submit(t, s, Mutation{ID: "soft-delete", Base: deleted.Revision, Record: deleted})
	deleted = *deletedResult.Record
	if err := s.saveConflict(Conflict{ID: "resolved", Local: deleted, Server: deleted, Resolved: true}); err != nil {
		t.Fatal(err)
	}
	if _, err := s.db.query("INSERT INTO tick_shadow(id,payload) VALUES(?,?)", deleted.ID, encode(deleted)); err != nil {
		t.Fatal(err)
	}
	if _, err := s.db.query("INSERT INTO receipts(id,payload,request_hash) VALUES(?,?,?)", "old-conflict-receipt", encode(Result{Conflict: &Conflict{ID: "resolved", Local: deleted, Server: deleted, Resolved: true}}), "hash"); err != nil {
		t.Fatal(err)
	}
	_, history, err := s.history()
	if err != nil {
		t.Fatal(err)
	}
	purged, err := s.purge(deleted.ID, deleted.Revision, history)
	if err != nil || purged.Record == nil || !purged.Record.Purged || !purged.Record.Deleted || purged.Record.Kind != "task" || purged.Record.Title != "" {
		t.Fatalf("purge: %+v %v", purged, err)
	}
	_, history, err = s.history()
	if err != nil {
		t.Fatal(err)
	}
	retry, err := s.purge(deleted.ID, deleted.Revision, history)
	if err != nil || retry.Record == nil || retry.Record.Revision != purged.Record.Revision {
		t.Fatalf("purge retry: %+v %v", retry, err)
	}
	if _, err := s.purge(deleted.ID, deleted.Revision+1, history); !errors.Is(err, errPurgeStale) {
		t.Fatalf("wrong retry key accepted: %v", err)
	}
	if _, err := s.mutate(Mutation{ID: "create", Record: task("private", "Private title")}, history); !errors.Is(err, errPurged) {
		t.Fatalf("old mutation replay accepted: %v", err)
	}
	if err := s.importTick(task("private", "Reimported"), false); err != nil {
		t.Fatalf("purged TickTick item stopped import: %v", err)
	}
	rows, err := s.db.query("SELECT payload FROM conflicts WHERE id='resolved'")
	if err != nil || len(rows) != 1 || strings.Contains(rows[0][0], "Private title") {
		t.Fatalf("conflict was not scrubbed: %v %v", rows, err)
	}
	rows, err = s.db.query("SELECT payload FROM receipts WHERE id='old-conflict-receipt'")
	if err != nil || len(rows) != 1 || strings.Contains(rows[0][0], "Private title") {
		t.Fatalf("receipt was not scrubbed: %v %v", rows, err)
	}
	rows, err = s.db.query("SELECT 1 FROM tick_shadow WHERE id='private'")
	if err != nil || len(rows) != 0 {
		t.Fatalf("TickTick shadow remained: %v %v", rows, err)
	}
	if validRecord(Record{ID: "x", Kind: "task", Purged: true}) {
		t.Fatal("client-supplied purge marker accepted")
	}
}

func TestPurgeRequiresDeletedAndRejectsAppleCopyOrHistory(t *testing.T) {
	s := testService(t)
	r := submit(t, s, Mutation{ID: "create", Record: task("apple", "Apple title")}).Record
	_, history, _ := s.history()
	if _, err := s.purge(r.ID, r.Revision, history); !errors.Is(err, errPurgeBlocked) {
		t.Fatalf("active record purged: %v", err)
	}
	deleted := *r
	deleted.Deleted = true
	deleted.AppleCopyBaseline = "copy-fingerprint"
	deleted.AppleLink = "event-id"
	deleted.AppleDeleteRequested = true
	deleted = *submit(t, s, Mutation{ID: "delete", Base: r.Revision, Record: deleted}).Record
	_, history, _ = s.history()
	if _, err := s.purge(deleted.ID, deleted.Revision, history); !errors.Is(err, errPurgeBlocked) {
		t.Fatalf("unacknowledged Apple copy purged: %v", err)
	}
	linkedHistory := task("completion", "Completion title")
	linkedHistory.AppleCompletionOf = deleted.ID
	if _, err := s.mutate(Mutation{ID: "completion", Record: linkedHistory}, history); err != nil {
		t.Fatal(err)
	}
	_, history, _ = s.history()
	if _, err := s.purge(deleted.ID, deleted.Revision, history); !errors.Is(err, errPurgeBlocked) {
		t.Fatalf("record with completion history purged: %v", err)
	}
}

func TestAppleCopyRemovalAcknowledgementAllowsPurge(t *testing.T) {
	s := testService(t)
	r := task("apple-copy", "Linked copy")
	r.AppleCopyBaseline = "copy-fingerprint"
	r.AppleLink = "copy-id"
	r.AppleApproved = true
	r = *submit(t, s, Mutation{ID: "copy-create", Record: r}).Record
	r.Deleted = true
	r.AppleDeleteRequested = true
	r = *submit(t, s, Mutation{ID: "copy-delete", Base: r.Revision, Record: r}).Record
	r.AppleLink = ""
	r.AppleCopyBaseline = ""
	r.AppleApproved = false
	r.AppleDeleteRequested = false
	r.AppleCopyRemoved = true
	if !validRecord(r) {
		t.Fatal("valid removal acknowledgement rejected")
	}
	r = *submit(t, s, Mutation{ID: "copy-ack", Base: r.Revision, Record: r}).Record
	if r.AppleCopyBaseline != "" || !r.AppleCopyRemoved {
		t.Fatal("stale copy baseline retained")
	}
	_, history, _ := s.history()
	if _, err := s.purge(r.ID, r.Revision, history); err != nil {
		t.Fatal(err)
	}
}

func TestRetentionCleanupPreservesHistoryByDefault(t *testing.T) {
	s := testService(t)
	old := task("retention-old", "Old deleted")
	old.Created = "2000-01-01T00:00:00Z"
	old.Deleted = true
	old = *submit(t, s, Mutation{ID: "retention-create", Record: old}).Record
	done := task("retention-completed", "Historical accomplishment")
	done.Done = true
	done = *submit(t, s, Mutation{ID: "retention-done", Record: done}).Record
	// Set a synthetic historic completion without using a client-supplied completion timestamp.
	done.CompletedAt = "2000-01-01T00:00:00Z"
	if _, err := s.db.query("UPDATE records SET payload=? WHERE id=?", encode(done), done.ID); err != nil {
		t.Fatal(err)
	}
	_, proof, _ := s.history()
	if _, err := s.purgeBefore(done.ID, done.Revision, proof, "2001-01-01", false); !errors.Is(err, errPurgeBlocked) {
		t.Fatalf("history removed without opt-in: %v", err)
	}
	if _, err := s.purgeBefore(old.ID, old.Revision, proof, "1999-01-01", false); !errors.Is(err, errPurgeBlocked) {
		t.Fatalf("newer record removed: %v", err)
	}
	if _, err := s.purgeBefore(old.ID, old.Revision, proof, "2001-01-01", false); err != nil {
		t.Fatal(err)
	}
	if _, err := s.purgeBefore(done.ID, done.Revision, proof, "2001-01-01", true); err != nil {
		t.Fatal(err)
	}
	if _, err := s.mutate(Mutation{ID: "retention-stale", Base: done.Revision, Record: done}, proof); !errors.Is(err, errPurged) {
		t.Fatalf("purged record resurrected: %v", err)
	}
}
