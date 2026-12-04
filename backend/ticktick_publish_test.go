package main

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
)

func TestTickTickPublishRequiresOptInReviewAndDoesNotRetry(t *testing.T) {
	var calls atomic.Int32
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == "GET" && r.URL.Path == "/project":
			io.WriteString(w, `[{"id":"list","name":"Test list","kind":"TASK"}]`)
		case r.Method == "POST" && r.URL.Path == "/task":
			var copy map[string]string
			if err := json.NewDecoder(r.Body).Decode(&copy); err != nil ||
				copy["projectId"] != "list" || copy["content"] != "Approved text" || len(copy) != 3 {
				t.Errorf("invalid copy payload: %v %v", copy, err)
			}
			calls.Add(1)
			if copy["title"] == "Ambiguous" {
				w.WriteHeader(http.StatusBadGateway)
				return
			}
			w.WriteHeader(http.StatusCreated)
		default:
			t.Errorf("unexpected provider request %s %s", r.Method, r.URL.Path)
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer provider.Close()
	dir := t.TempDir()
	token := filepath.Join(dir, "token")
	if err := os.WriteFile(token, []byte("mock-provider-token"), 0600); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(dir, "dayos.db")
	open := func(enabled bool) *service {
		db, err := openDB(path)
		if err != nil {
			t.Fatal(err)
		}
		s := &service{db: db, tokens: []string{testToken}}
		s.tick = newTickConnector(s, token)
		s.tick.baseURL, s.tick.allowPublish = provider.URL, enabled
		return s
	}
	s := open(false)
	defer func() { s.db.close() }()
	create := func(id, title string) Result {
		r := task(id, title)
		r.Body = "Approved text"
		return submit(t, s, Mutation{ID: id, Record: r})
	}
	approved := create("ok", "Reviewed")
	uncertain := create("unknown", "Ambiguous")
	run := func(v tickPublishRequest, history string, wantCode int, wantStatus string) {
		t.Helper()
		req := httptest.NewRequest("POST", "/api/ticktick/publish", strings.NewReader(encode(v)))
		req.Header.Set("Authorization", "Bearer "+testToken)
		req.Header.Set("DayOS-History", history)
		w := httptest.NewRecorder()
		s.handler().ServeHTTP(w, req)
		if w.Code != wantCode || (wantStatus != "" && !strings.Contains(w.Body.String(), wantStatus)) {
			t.Fatalf("got %d %s, want %d %q", w.Code, w.Body.String(), wantCode, wantStatus)
		}
	}
	v := tickPublishRequest{ID: approved.Record.ID, Revision: approved.Record.Revision, Project: "list"}
	run(v, approved.History, 403, "")
	s.tick.allowPublish = true
	run(v, "", 428, "")
	run(v, "1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", 412, "")
	stale := v
	stale.Revision++
	run(stale, approved.History, 409, "")
	// Even a client with the current task revision must not publish while a
	// different device has opened a server conflict or an Apple review is pending.
	blocked := create("blocked", "Unresolved task")
	conflicting := *blocked.Record
	conflicting.Title = "Competing draft"
	conflict := submit(t, s, Mutation{ID: "blocked-stale", Record: conflicting})
	if conflict.Conflict == nil {
		t.Fatal("expected a server conflict")
	}
	run(tickPublishRequest{ID: blocked.Record.ID, Revision: blocked.Record.Revision, Project: "list"}, blocked.History, 409, "")
	appleReview := task("apple-review", "Pending Apple review")
	appleReview.Body = "Approved text"
	appleReview.AppleIssue = "Calendar copy changed in Apple: Pending Apple review"
	pending := submit(t, s, Mutation{ID: "apple-review", Record: appleReview})
	run(tickPublishRequest{ID: pending.Record.ID, Revision: pending.Record.Revision, Project: "list"}, pending.History, 409, "")
	if calls.Load() != 0 {
		t.Fatal("provider write without valid approval")
	}
	run(v, approved.History, 200, publishConfirmed)
	run(v, approved.History, 200, publishConfirmed)
	ambiguous := tickPublishRequest{ID: uncertain.Record.ID, Revision: uncertain.Record.Revision, Project: "list"}
	run(ambiguous, uncertain.History, 200, publishUncertain)
	s.db.close()
	s = open(true)
	run(ambiguous, uncertain.History, 200, publishUncertain)
	if calls.Load() != 2 {
		t.Fatalf("provider received %d writes", calls.Load())
	}
}
