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
