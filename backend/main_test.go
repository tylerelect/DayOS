package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"sync"
	"testing"
)

const testToken = "0123456789012345678901234567890123456789012345678901234567890123"

func testService(t *testing.T) *service {
	t.Helper()
	db, e := openDB(filepath.Join(t.TempDir(), "db.sqlite"))
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(db.close)
	return &service{db: db, tokens: []string{testToken}}
}
func task(id, title string) Record {
	return Record{ID: id, Kind: "task", Title: title, Created: "2026-11-30T00:00:00Z"}
}
func submit(t *testing.T, s *service, m Mutation) Result {
	t.Helper()
	r, e := s.mutate(m, "")
	if e != nil {
		t.Fatal(e)
	}
	return r
}
func TestMutationRetryAndConflict(t *testing.T) {
	s := testService(t)
	a := submit(t, s, Mutation{ID: "first", Record: task("one", "Original")})
	if a.Record == nil || a.Record.Revision != 1 {
		t.Fatalf("%+v", a)
	}
	b := submit(t, s, Mutation{ID: "first", Record: task("one", "Original")})
	if b.Record.Revision != a.Record.Revision {
		t.Fatal("retry added revision")
	}
	r := *a.Record
	r.Title = "Mac"
	mac := submit(t, s, Mutation{ID: "mac", Base: r.Revision, Record: r})
	r.Title = "iPad"
	ipad := submit(t, s, Mutation{ID: "ipad", Base: r.Revision, Record: r})
	if ipad.Conflict == nil || ipad.Conflict.Server.Title != "Mac" || ipad.Conflict.Local.Title != "iPad" {
		t.Fatalf("%+v", ipad)
	}
	v, e := s.resolve(ipad.Conflict.ID, "local", mac.Record.Revision, "")
	if e != nil || v.Conflict == nil || !v.Conflict.Resolved || v.Record.Title != "iPad" {
		t.Fatalf("%+v %v", v, e)
	}
	retry, e := s.resolve(ipad.Conflict.ID, "local", mac.Record.Revision, "")
	if e != nil || !retry.Conflict.Resolved || retry.Record != nil {
		t.Fatal("resolution retry changed record")
	}
	old, e := s.record("one")
	if e != nil || old.Title != "iPad" {
		t.Fatal(old, e)
	}
}

func TestReminderSnoozeSyncPreservesLegacyAndClearsExplicitly(t *testing.T) {
	s := testService(t)
	created := submit(t, s, Mutation{ID: "snooze-create", Record: task("snooze", "Task")})
	snoozed := *created.Record
	snoozed.ReminderSnoozedUntil = "2026-12-05T12:30:00Z"
	snoozed.reminderSnoozePresent = true
	snoozed = mustSaveRecord(t, s, snoozed)
	stale := *created.Record
	staleResult := submit(t, s, Mutation{ID: "stale-legacy", Base: stale.Revision, Record: stale})
	if staleResult.Record == nil || staleResult.Conflict != nil || staleResult.Record.ReminderSnoozedUntil != snoozed.ReminderSnoozedUntil {
		t.Fatalf("stale legacy equivalent write lost snooze: %+v", staleResult)
	}

	// A legacy client omits the new field; unrelated edits retain it.
	legacyJSON := `{"id":"snooze","kind":"task","title":"Legacy edit","body":"","project":"","due":"","start":"","end":"","done":false,"source":"","model":"","created":"2026-11-30T00:00:00Z","revision":` + strconv.FormatInt(snoozed.Revision, 10) + `}`
	var legacy Record
	if err := json.Unmarshal([]byte(legacyJSON), &legacy); err != nil {
		t.Fatal(err)
	}
	legacySaved := submit(t, s, Mutation{ID: "legacy-edit", Base: snoozed.Revision, Record: legacy})
	if legacySaved.Record == nil || legacySaved.Record.ReminderSnoozedUntil != snoozed.ReminderSnoozedUntil {
		t.Fatalf("legacy edit lost snooze: %+v", legacySaved.Record)
	}

	// Explicit null is a supported clear representation for API clients.
	clearJSON := `{"id":"snooze","kind":"task","title":"Legacy edit","body":"","project":"","due":"","start":"","end":"","done":false,"source":"","model":"","created":"2026-11-30T00:00:00Z","revision":` + strconv.FormatInt(legacySaved.Record.Revision, 10) + `,"reminderSnoozedUntil":null}`
	var cleared Record
	if err := json.Unmarshal([]byte(clearJSON), &cleared); err != nil {
		t.Fatal(err)
	}
	clearResult := submit(t, s, Mutation{ID: "clear-snooze", Base: legacySaved.Record.Revision, Record: cleared})
	if clearResult.Record == nil || clearResult.Record.ReminderSnoozedUntil != "" {
		t.Fatalf("explicit clear retained snooze: %+v", clearResult.Record)
	}
}

func TestReminderSnoozeRequiresTimestamp(t *testing.T) {
	r := task("snooze-invalid", "Task")
	r.ReminderSnoozedUntil = "tomorrow"
	if validRecord(r) {
		t.Fatal("accepted invalid snooze timestamp")
	}
	r.ReminderSnoozedUntil = "2026-12-05T12:30:00Z"
	if !validRecord(r) {
		t.Fatal("rejected valid snooze timestamp")
	}
}
func TestConflictResolutionStale(t *testing.T) {
	s := testService(t)
	r := submit(t, s, Mutation{ID: "a", Record: task("t", "A")})
	v := *r.Record
	v.Title = "B"
	b := submit(t, s, Mutation{ID: "b", Base: v.Revision, Record: v})
	v.Title = "C"
	c := submit(t, s, Mutation{ID: "c", Base: v.Revision, Record: v})
	d := *b.Record
	d.Title = "D"
	latest := submit(t, s, Mutation{ID: "d", Base: d.Revision, Record: d})
	result, e := s.resolve(c.Conflict.ID, "local", b.Record.Revision, "")
	if e != nil || result.Conflict.Resolved || result.Conflict.Server.Revision != latest.Record.Revision {
		t.Fatalf("stale resolution not rejected %+v %v", result, e)
	}
}

func TestStaleEquivalentWriteDoesNotCreateConflictOrReplaceAppleMetadata(t *testing.T) {
	s := testService(t)
	created := submit(t, s, Mutation{ID: "equiv-create", Record: task("equiv", "Same")})
	server := *created.Record
	server.AppleIdentity = "original-event"
	server.AppleBaseline = "baseline-v2"
	server = mustSaveRecord(t, s, server)
	stale := *created.Record
	stale.Revision = created.Record.Revision
	result := submit(t, s, Mutation{ID: "equiv-stale", Base: created.Record.Revision, Record: stale})
	if result.Conflict != nil || result.Record == nil || result.Record.Revision != server.Revision {
		t.Fatalf("equivalent stale mutation became conflict: %+v", result)
	}
	if result.Record.AppleIdentity != server.AppleIdentity || result.Record.AppleBaseline != server.AppleBaseline {
		t.Fatalf("server Apple metadata was overwritten: %+v", result.Record)
	}
}

func TestChangesSafelyResolvesEquivalentAndDuplicateConflicts(t *testing.T) {
	s := testService(t)
	base := task("dedupe", "Same")
	local := base
	local.Revision = 4
	local.Created = "device-created-time"
	local.AppleIdentity = "device-link-a"
	server := base
	server.Revision = 7
	server.Created = "server-created-time"
	server.AppleIdentity = "device-link-b"
	first := Conflict{ID: "equivalent-one", Local: local, Server: server}
	second := Conflict{ID: "equivalent-two", Local: local, Server: server}
	if err := s.transaction(func() error {
		if err := s.saveConflict(first); err != nil {
			return err
		}
		return s.saveConflict(second)
	}); err != nil {
		t.Fatal(err)
	}

	meaningfulLocal := local
	meaningfulLocal.Title = "Edited title"
	duplicateA := Conflict{ID: "duplicate-a", Local: meaningfulLocal, Server: server}
	duplicateB := Conflict{ID: "duplicate-b", Local: meaningfulLocal, Server: server}
	historyLocal := local
	historyLocal.CompletedAt = "2026-12-03T12:00:00Z"
	historyServer := server
	historyServer.CompletedAt = "2026-12-03T13:00:00Z"
	historyConflict := Conflict{ID: "completion-history", Local: historyLocal, Server: historyServer}
	if err := s.transaction(func() error {
		if err := s.saveConflict(duplicateA); err != nil {
			return err
		}
		if err := s.saveConflict(duplicateB); err != nil {
			return err
		}
		return s.saveConflict(historyConflict)
	}); err != nil {
		t.Fatal(err)
	}

	if _, err := s.changes(0, ""); err != nil {
		t.Fatal(err)
	}
	for _, id := range []string{"equivalent-one", "equivalent-two", "duplicate-b"} {
		rows, err := s.db.query("SELECT payload FROM conflicts WHERE id=?", id)
		if err != nil {
			t.Fatal(err)
		}
		c, err := decode[Conflict](rows[0][0])
		if err != nil {
			t.Fatal(err)
		}
		if !c.Resolved {
			t.Errorf("redundant conflict %s remains unresolved", id)
		}
		if c.Local.Title != (map[string]string{"equivalent-one": "Same", "equivalent-two": "Same", "duplicate-b": "Edited title"})[id] {
			t.Errorf("conflict evidence was changed for %s: %+v", id, c)
		}
	}
	rows, err := s.db.query("SELECT payload FROM conflicts WHERE id='duplicate-a'")
	if err != nil {
		t.Fatal(err)
	}
	kept, err := decode[Conflict](rows[0][0])
	if err != nil || kept.Resolved {
		t.Fatalf("genuine conflict did not remain actionable: %+v %v", kept, err)
	}
	rows, err = s.db.query("SELECT payload FROM conflicts WHERE id=?", historyConflict.ID)
	if err != nil {
		t.Fatal(err)
	}
	kept, err = decode[Conflict](rows[0][0])
	if err != nil || kept.Resolved {
		t.Fatalf("completion history conflict was hidden: %+v %v", kept, err)
	}
}

func TestRepeatedEquivalentConflictUsesExistingUnresolvedConflict(t *testing.T) {
	s := testService(t)
	created := submit(t, s, Mutation{ID: "dedupe-create", Record: task("same-conflict", "Base")})
	current := *created.Record
	current.Title = "Server edit"
	current = mustSaveRecord(t, s, current)
	local := *created.Record
	local.Title = "Submitted edit"
	first := submit(t, s, Mutation{ID: "same-conflict-a", Base: created.Record.Revision, Record: local})
	local.AppleIdentity = "new-device-link"
	second := submit(t, s, Mutation{ID: "same-conflict-b", Base: created.Record.Revision, Record: local})
	if first.Conflict == nil || second.Conflict == nil || first.Conflict.ID != second.Conflict.ID {
		t.Fatalf("equivalent conflict was duplicated: first=%+v second=%+v", first, second)
	}
	rows, err := s.db.query("SELECT payload FROM conflicts")
	if err != nil || len(rows) != 1 {
		t.Fatalf("want one preserved conflict; got %d, %v", len(rows), err)
	}
}

func mustSaveRecord(t *testing.T, s *service, r Record) Record {
	t.Helper()
	var saved Record
	if err := s.transaction(func() error { var err error; saved, err = s.saveRecord(r); return err }); err != nil {
		t.Fatal(err)
	}
	return saved
}
func TestConcurrentMutations(t *testing.T) {
	s := testService(t)
	var wg sync.WaitGroup
	for i := 0; i < 80; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			id := fmt.Sprintf("task-%d", i)
			if _, e := s.mutate(Mutation{ID: "m-" + id, Record: task(id, id)}, ""); e != nil {
				t.Error(e)
			}
		}(i)
	}
	wg.Wait()
	cursor := int64(0)
	count := 0
	for {
		p, e := s.changes(cursor, "")
		if e != nil {
			t.Fatal(e)
		}
		for _, c := range p.Changes {
			if c.Record == nil || c.Record.Revision <= cursor {
				t.Fatal("invalid cursor")
			}
			count++
		}
		cursor = p.Cursor
		if !p.More {
			break
		}
	}
	if count != 80 || cursor != 80 {
		t.Fatal(count, cursor)
	}
	p, e := s.changes(999, "")
	if e != nil || !p.Reset {
		t.Fatal("restore cursor reset failed")
	}
}
func TestPersistenceAndDeletion(t *testing.T) {
	path := filepath.Join(t.TempDir(), "db")
	db, e := openDB(path)
	if e != nil {
		t.Fatal(e)
	}
	s := &service{db: db}
	r := submit(t, s, Mutation{ID: "create", Record: task("one", "A")})
	v := *r.Record
	v.Deleted = true
	del := submit(t, s, Mutation{ID: "delete", Base: v.Revision, Record: v})
	db.close()
	db, e = openDB(path)
	if e != nil {
		t.Fatal(e)
	}
	defer db.close()
	s.db = db
	p, e := s.changes(r.Record.Revision, "")
	if e != nil || len(p.Changes) != 1 || !p.Changes[0].Record.Deleted || p.Cursor != del.Record.Revision {
		t.Fatal(p, e)
	}
	q, e := db.query("PRAGMA integrity_check")
	if e != nil || q[0][0] != "ok" {
		t.Fatal(q, e)
	}
}
func TestHTTPAuthValidationAndWeb(t *testing.T) {
	s := testService(t)
	h := s.handler()
	run := func(method, path, token, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, bytes.NewBufferString(body))
		if token != "" {
			r.Header.Set("Authorization", "Bearer "+token)
			_, history, _ := s.history()
			r.Header.Set("DayOS-History", history)
		}
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		return w
	}
	if w := run("GET", "/api/sync/changes?after=0", "", ""); w.Code != 401 {
		t.Fatal(w.Code)
	}
	if w := run("GET", "/api/sync/changes?after=-1", testToken, ""); w.Code != 400 {
		t.Fatal(w.Code)
	}
	if w := run("POST", "/api/sync/mutations", testToken, `{"id":"oops","base":0,"record":{"id":"bad!","kind":"task"}}`); w.Code != 400 {
		t.Fatal(w.Code)
	}
	if w := run("POST", "/api/sync/mutations", testToken, `{"x":true}`); w.Code != 400 {
		t.Fatal(w.Code)
	}
	m := Mutation{ID: "one", Record: task("one", "<script>not HTML</script>")}
	b, _ := json.Marshal(m)
	if w := run("POST", "/api/sync/mutations", testToken, string(b)); w.Code != 200 {
		t.Fatal(w.Code, w.Body.String())
	}
	w := run("GET", "/api/sync/changes?after=0", testToken, "")
	var p Page
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &p) != nil || len(p.Changes) != 1 {
		t.Fatal(w.Code, w.Body.String())
	}
	w = run("GET", "/", "", "")
	if w.Code != 200 || w.Header().Get("Content-Security-Policy") == "" || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal(w.Code, w.Header())
	}
	if w = run("GET", "/../../etc/passwd", "", ""); w.Code == 200 {
		t.Fatal("unexpected file access")
	}
}
func TestTickTickMockAndConflict(t *testing.T) {
	s := testService(t)
	title := "Original"
	remote := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer tick-token" {
			t.Error("missing provider auth")
		}
		switch r.URL.Path {
		case "/project":
			fmt.Fprint(w, `[{"id":"p1","name":"Work","kind":"TASK"}]`)
		case "/project/p1/data":
			fmt.Fprintf(w, `{"tasks":[{"id":"t1","title":%q,"status":0,"dueDate":"2026-12-01T12:00:00+0000"}]}`, title)
		default:
			w.WriteHeader(404)
		}
	}))
	defer remote.Close()
	file := filepath.Join(t.TempDir(), "token")
	if e := os.WriteFile(file, []byte("tick-token"), 0600); e != nil {
		t.Fatal(e)
	}
	c := newTickConnector(s, file)
	c.baseURL = remote.URL
	c.refresh(context.Background())
	if c.snapshot().LastSuccess == "" {
		t.Fatal(c.snapshot())
	}
	r, e := s.record(tickID("task", "t1"))
	if e != nil || r.Title != "Original" || r.Due != "2026-12-01" {
		t.Fatal(r, e)
	}
	p, _ := s.changes(0, "")
	c.refresh(context.Background())
	q, _ := s.changes(p.Cursor, "")
	if len(q.Changes) != 0 {
		t.Fatal("duplicate import changed database")
	}
	r.Title = "Local edit"
	local := submit(t, s, Mutation{ID: "local-edit", Base: r.Revision, Record: r})
	title = "Remote edit"
	c.refresh(context.Background())
	p, e = s.changes(local.Record.Revision, "")
	if e != nil || len(p.Changes) != 1 || p.Changes[0].Conflict == nil || p.Changes[0].Conflict.Local.Title != "Remote edit" {
		t.Fatal(p, e)
	}
	r, e = s.record(r.ID)
	if e != nil || r.Title != "Local edit" {
		t.Fatal("local edit lost")
	}
}

func TestDuplicateMutationIDDifferentPayload(t *testing.T) {
	s := testService(t)
	submit(t, s, Mutation{ID: "stable", Record: task("one", "A")})
	_, e := s.mutate(Mutation{ID: "stable", Record: task("one", "B")}, "")
	if e != errDuplicateMutation {
		t.Fatalf("expected ID reuse failure, got %v", e)
	}
	r, e := s.record("one")
	if e != nil || r.Title != "A" {
		t.Fatal(r, e)
	}
}

func TestHistoryMigrationPreservesExistingRecordsAndReceipts(t *testing.T) {
	path := filepath.Join(t.TempDir(), "legacy.db")
	db, err := openDB(path)
	if err != nil {
		t.Fatal(err)
	}
	before := &service{db: db}
	m := Mutation{ID: "existing-write", Record: task("existing", "Before upgrade")}
	saved := submit(t, before, m)
	if _, err := db.query("DROP TABLE sync_history"); err != nil {
		t.Fatal(err)
	}
	db.close()

	db, err = openDB(path)
	if err != nil {
		t.Fatal(err)
	}
	defer db.close()
	upgraded := &service{db: db}
	page, err := upgraded.changes(0, "")
	if err != nil || page.History == "" || page.Cursor != saved.Record.Revision || len(page.Changes) != 1 {
		t.Fatal(page, err)
	}
	ack, err := upgraded.mutate(m, page.History)
	if err != nil || ack.Record == nil || *ack.Record != *saved.Record || ack.History != page.History {
		t.Fatal(ack, err)
	}
}

func TestAppleCompletionHistoryKeepsOriginalTimestamp(t *testing.T) {
	s := testService(t)
	recurring := true
	original := task("original-reminder", "Repeating reminder")
	original.Done = true
	original.Due = "2026-12-03"
	original.AppleRecurringReminder = &recurring
	saved := submit(t, s, Mutation{ID: "complete-original", Record: original}).Record
	saved.CompletedAt = "2026-12-03T16:30:00Z"
	if _, err := s.db.query("UPDATE records SET payload=? WHERE id=?", encode(*saved), saved.ID); err != nil {
		t.Fatal(err)
	}
	history := task("apple-completion", saved.Title)
	history.AppleCompletionOf = saved.ID
	history.Due = saved.Due
	history.Done = true
	archived := submit(t, s, Mutation{ID: "archive-completion", Record: history}).Record
	if archived.CompletedAt != saved.CompletedAt || archived.AppleCompletionOf != saved.ID {
		t.Fatalf("expected saved completion time and source, got %+v", archived)
	}
}

func TestFutureCalendarScopeRequiresLinkedRecurringEvent(t *testing.T) {
	recurring := true
	event := Record{ID: "original-event", Kind: "event", AppleFutureEvents: true}
	if validRecord(event) {
		t.Fatal("unlinked scope request accepted")
	}
	event.AppleBaseline = "test-baseline"
	event.AppleRecurringEvent = &recurring
	if !validRecord(event) {
		t.Fatal("linked recurring event rejected")
	}
	event.Deleted = true
	if validRecord(event) {
		t.Fatal("edit scope accepted on tombstone")
	}
}

func TestActionableAppleReviewNotEquivalent(t *testing.T) {
	local := task("review", "Same")
	local.AppleIssue = "Concurrent Apple edit"
	local.AppleObserved = "pin-a"
	server := local
	server.AppleObserved = "pin-b"
	if equivalentRecord(local, server) {
		t.Fatal("different review pins must not be equivalent")
	}
	server = local
	server.AppleResolution = "dayos"
	if equivalentRecord(local, server) {
		t.Fatal("explicit review choice must not be ignored")
	}
}

func TestLegacyEventAllDayOmissionRemainsUnknown(t *testing.T) {
	no := false
	legacy := Record{ID: "event", Kind: "event", Start: "2026-12-04T09:00:00Z", End: "2026-12-04T10:00:00Z", Created: "device", Revision: 0}
	explicit := legacy
	explicit.AllDay = &no
	explicit.Created, explicit.Revision = "server", 17
	if equivalentRecord(legacy, explicit) {
		t.Fatal("omitted allDay must not be inferred from serialized timestamps")
	}
	if legacy.AllDay != nil {
		t.Fatal("equivalence must not mutate unspecified allDay")
	}
}

func TestIncrementalConflictCleanupAndDirectionalVersions(t *testing.T) {
	s := testService(t)
	a, b := task("directional", "A"), task("directional", "B")
	first := Conflict{ID: "direction-a", Local: a, Server: b}
	reversed := Conflict{ID: "direction-b", Local: b, Server: a}
	if err := s.transaction(func() error {
		if err := s.saveConflict(first); err != nil {
			return err
		}
		return s.saveConflict(reversed)
	}); err != nil {
		t.Fatal(err)
	}
	if _, err := s.changes(0, ""); err != nil {
		t.Fatal(err)
	}
	get := func(id string) Conflict {
		t.Helper()
		rows, err := s.db.query("SELECT payload FROM conflicts WHERE id=?", id)
		if err != nil {
			t.Fatal(err)
		}
		c, err := decode[Conflict](rows[0][0])
		if err != nil {
			t.Fatal(err)
		}
		return c
	}
	if get(first.ID).Resolved || get(reversed.ID).Resolved {
		t.Fatal("opposite proposals must not be deduplicated")
	}
	watermark := s.lastConflictCleanup
	if _, err := s.changes(0, ""); err != nil {
		t.Fatal(err)
	}
	if s.lastConflictCleanup != watermark {
		t.Fatal("unchanged feed churned conflict watermark")
	}
	mustSaveRecord(t, s, a)
	if _, err := s.changes(0, ""); err != nil {
		t.Fatal(err)
	}
	if !get(first.ID).Resolved || get(reversed.ID).Resolved {
		t.Fatal("already applied proposal not reconciled correctly")
	}
}

func TestUnchangedMutationDoesNotAdvanceRecordRevision(t *testing.T) {
	s := testService(t)
	initial := submit(t, s, Mutation{ID: "no-op-create", Record: task("no-op", "Same")})
	next := submit(t, s, Mutation{ID: "no-op-update", Base: initial.Record.Revision, Record: *initial.Record})
	if next.Record == nil || next.Conflict != nil || next.Record.Revision != initial.Record.Revision {
		t.Fatalf("unchanged update churned revision: %+v", next)
	}
}

func storedConflictResolved(t *testing.T, s *service, id string) bool {
	t.Helper()
	rows, err := s.db.query("SELECT payload FROM conflicts WHERE id=?", id)
	if err != nil || len(rows) != 1 {
		t.Fatalf("conflict row missing: %v %v", rows, err)
	}
	c, err := decode[Conflict](rows[0][0])
	if err != nil {
		t.Fatal(err)
	}
	return c.Resolved
}

// Source-only regression fixture (not executed in the handoff session).
func TestResolveCrossKindLocalChoiceBlocked(t *testing.T) {
	s := testService(t)
	first := submit(t, s, Mutation{ID: "kind-create", Record: Record{ID: "kind-me", Kind: "task", Title: "Exercise", Source: "Manual", Due: "2026-12-04"}}).Record
	event := *first
	event.Kind = "event"
	event.Due = ""
	event.Start = "2026-12-04T15:00:00Z"
	event.End = "2026-12-04T16:00:00Z"
	event.reminderSnoozePresent = true
	event.ConversionIntent = "v1:task:" + strconv.FormatInt(first.Revision, 10)
	converted := submit(t, s, Mutation{ID: "kind-convert", Base: first.Revision, Record: event}).Record
	if converted.Kind != "event" {
		t.Fatalf("conversion not saved: %+v", converted)
	}
	stale := *first
	stale.Title = "Exercise renamed"
	conflict := submit(t, s, Mutation{ID: "kind-stale", Base: first.Revision, Record: stale}).Conflict
	if conflict == nil {
		t.Fatal("stale task edit was not kept for review")
	}
	if _, err := s.resolve(conflict.ID, "local", converted.Revision, ""); err != errKindChange {
		t.Fatalf("stale cross-kind local choice accepted: %v", err)
	}
	if storedConflictResolved(t, s, conflict.ID) {
		t.Fatal("refused local choice resolved the conflict")
	}
	result, err := s.resolve(conflict.ID, "server", converted.Revision, "")
	if err != nil || result.Conflict == nil || !result.Conflict.Resolved {
		t.Fatalf("server choice failed: %+v %v", result, err)
	}
	if current, err := s.record("kind-me"); err != nil || current.Kind != "event" || current.Revision != converted.Revision {
		t.Fatalf("server choice changed the record: %+v %v", current, err)
	}
}

// Source-only regression fixture (not executed in the handoff session).
func TestResolveLocalChoiceRevalidatesStudyBooking(t *testing.T) {
	s := testService(t)
	history := []ProjectStudyEntry{{Date: "2026-12-02", Actual: 60, Earned: 45}}
	plan := &ProjectPlan{Enabled: true, SpeedPercent: 100, StudyDays: 5, Items: []ProjectWorkItem{{Title: "Course", Count: 1, Minutes: 180}}, History: &history}
	submit(t, s, Mutation{ID: "resolve-project", Record: Record{ID: "resolve-course", Kind: "project", Title: "Course", Due: "2026-12-07", ProjectPlan: plan}})
	booking := func(id, start, end string) Record {
		return Record{ID: id, Kind: "task", Title: "Study", Project: "resolve-course", Source: projectStudySource, Due: "2026-12-03", Start: start, End: end, EstimatedMinutes: 60}
	}
	submit(t, s, Mutation{ID: "resolve-book-a", Record: booking("study-a", "2026-12-03T14:00:00Z", "2026-12-03T15:00:00Z")})
	b := submit(t, s, Mutation{ID: "resolve-book-b", Record: booking("study-b", "2026-12-03T15:00:00Z", "2026-12-03T16:00:00Z")}).Record
	retitled := *b
	retitled.Title = "Study (renamed)"
	server := submit(t, s, Mutation{ID: "resolve-device-1", Base: b.Revision, Record: retitled}).Record
	moved := *b
	moved.Start = "2026-12-03T14:30:00Z"
	moved.End = "2026-12-03T15:30:00Z"
	conflict := submit(t, s, Mutation{ID: "resolve-device-2", Base: b.Revision, Record: moved}).Conflict
	if conflict == nil {
		t.Fatal("stale move was not kept for review")
	}
	if _, err := s.resolve(conflict.ID, "local", server.Revision, ""); err != errStudyBooking {
		t.Fatalf("local choice skipped study booking validation: %v", err)
	}
	if storedConflictResolved(t, s, conflict.ID) {
		t.Fatal("rejected local choice resolved the conflict")
	}
	if current, _ := s.record("study-b"); current.Start != retitled.Start || current.Revision != server.Revision {
		t.Fatalf("rejected local choice changed the booking: %+v", current)
	}
	if result, err := s.resolve(conflict.ID, "server", server.Revision, ""); err != nil || result.Conflict == nil || !result.Conflict.Resolved {
		t.Fatalf("server choice failed: %+v %v", result, err)
	}
}

// Source-only regression fixture (not executed in the handoff session).
func TestResolveAfterPurgeRejected(t *testing.T) {
	s := testService(t)
	created := submit(t, s, Mutation{ID: "purge-create", Record: task("purge-me", "A")}).Record
	edit := *created
	edit.Title = "B"
	current := submit(t, s, Mutation{ID: "purge-edit", Base: created.Revision, Record: edit}).Record
	stale := *created
	stale.Title = "C"
	conflict := submit(t, s, Mutation{ID: "purge-stale", Base: created.Revision, Record: stale}).Conflict
	if conflict == nil {
		t.Fatal("stale edit was not kept for review")
	}
	if _, err := s.resolve(conflict.ID, "server", current.Revision, ""); err != nil {
		t.Fatal(err)
	}
	deleted := *current
	deleted.Deleted = true
	deleted = *submit(t, s, Mutation{ID: "purge-delete", Base: current.Revision, Record: deleted}).Record
	if _, err := s.purge(deleted.ID, deleted.Revision, ""); err != nil {
		t.Fatal(err)
	}
	if _, err := s.resolve(conflict.ID, "local", deleted.Revision, ""); err != errPurged {
		t.Fatalf("resolution of a purged record accepted: %v", err)
	}
}
