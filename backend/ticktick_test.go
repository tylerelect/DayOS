package main

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"slices"
	"sync/atomic"
	"testing"
)

func TestTickTickImportsOnlyExplicitKnownCompletions(t *testing.T) {
	s := testService(t)
	var finished atomic.Bool
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/project":
			io.WriteString(w, `[{"id":"p1","name":"Work","kind":"TASK"}]`)
		case r.Method == http.MethodGet && r.URL.Path == "/project/p1/data":
			if finished.Load() {
				io.WriteString(w, `{"tasks":[]}`)
			} else {
				io.WriteString(w, `{"tasks":[{"id":"done","title":"Completes"},{"id":"missing","title":"Missing"},{"id":"conflict","title":"Original"}]}`)
			}
		case r.Method == http.MethodPost && r.URL.Path == "/task/filter":
			var query struct {
				Projects []string `json:"projectIds"`
				Status   []int    `json:"status"`
			}
			err := json.NewDecoder(r.Body).Decode(&query)
			if err != nil || !slices.Equal(query.Projects, []string{"p1"}) || !slices.Equal(query.Status, []int{2}) {
				t.Errorf("unexpected completion query: %v %v", query, err)
			}
			if finished.Load() {
				io.WriteString(w, `[{"id":"done","projectId":"p1","title":"Completes","status":2},
					{"id":"conflict","projectId":"p1","title":"Original","status":2},
					{"id":"unknown","projectId":"p1","title":"Old archived task","status":2},
					{"id":"missing","projectId":"another-list","title":"Other project","status":2}]`)
			} else {
				io.WriteString(w, `[]`)
			}
		default:
			t.Errorf("unexpected provider call: %s %s", r.Method, r.URL.Path)
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer provider.Close()
	token := filepath.Join(t.TempDir(), "token")
	if err := os.WriteFile(token, []byte("test"), 0600); err != nil {
		t.Fatal(err)
	}
	c := newTickConnector(s, token)
	c.baseURL = provider.URL
	if _, err := c.pull(context.Background()); err != nil {
		t.Fatal(err)
	}

	local, err := s.record(tickID("task", "conflict"))
	if err != nil {
		t.Fatal(err)
	}
	local.Title = "Edited in DayOS"
	write := submit(t, s, Mutation{ID: "local-conflict", Base: local.Revision, Record: local})
	finished.Store(true)
	if _, err := c.pull(context.Background()); err != nil {
		t.Fatal(err)
	}
	done, err := s.record(tickID("task", "done"))
	if err != nil || !done.Done {
		t.Fatal(done, err)
	}
	missing, err := s.record(tickID("task", "missing"))
	if err != nil || missing.Done || missing.Deleted || missing.Kind == "" {
		t.Fatal(missing, err)
	}
	unknown, err := s.record(tickID("task", "unknown"))
	if err != nil || unknown.Kind != "" {
		t.Fatal(unknown, err)
	}
	page, err := s.changes(write.Record.Revision, "")
	if err != nil || !slices.ContainsFunc(page.Changes, func(change Change) bool {
		return change.Conflict != nil && change.Conflict.Local.Done &&
			change.Conflict.Server.Title == "Edited in DayOS" && !change.Conflict.Server.Done
	}) {
		t.Fatal(page, err)
	}
}
