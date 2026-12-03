package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/url"
	"os"
	"strings"
	"sync"
	"time"
	"unicode/utf8"
)

// The official Open API omits some task states. Never infer completion or deletion from absence.
type tickProject struct {
	ID   string `json:"id"`
	Name string `json:"name"`
	Kind string `json:"kind"`
}
type tickTask struct {
	ProjectID string `json:"projectId"`
	ID        string `json:"id"`
	Title     string `json:"title"`
	Content   string `json:"content"`
	Desc      string `json:"desc"`
	Due       string `json:"dueDate"`
	Status    int    `json:"status"`
	Priority  int    `json:"priority"`
}
type tickProjectData struct {
	Project tickProject `json:"project"`
	Tasks   []tickTask  `json:"tasks"`
}
type tickStatus struct {
	PublishEnabled bool   `json:"publishEnabled"`
	Enabled        bool   `json:"enabled"`
	Running        bool   `json:"running"`
	LastSuccess    string `json:"lastSuccess"`
	Message        string `json:"message"`
}
type tickConnector struct {
	mu              sync.Mutex
	status          tickStatus
	lastAttempt     time.Time
	refreshRequests chan struct{}
	tokenFile       string
	allowPublish    bool
	baseURL         string
	client          *http.Client
	s               *service
}

func newTickConnector(s *service, tokenFile string) *tickConnector {
	return &tickConnector{s: s, tokenFile: tokenFile, refreshRequests: make(chan struct{}, 1), baseURL: "https://api.ticktick.com/open/v1", client: &http.Client{Transport: outboundTransport(), Timeout: 20 * time.Second, CheckRedirect: func(_ *http.Request, _ []*http.Request) error { return http.ErrUseLastResponse }}, status: tickStatus{Enabled: tokenFile != "", Message: "Waiting for first import"}}
}
func outboundTransport() *http.Transport {
	tr := http.DefaultTransport.(*http.Transport).Clone()
	tr.Proxy = nil // Do not send provider credentials through environment-configured proxies.
	tr.MaxResponseHeaderBytes = 64 << 10
	tr.MaxConnsPerHost = 2
	return tr
}
func (t *tickConnector) snapshot() tickStatus {
	t.mu.Lock()
	defer t.mu.Unlock()
	status := t.status
	status.PublishEnabled = status.Enabled && t.allowPublish
	return status
}
func (t *tickConnector) get(ctx context.Context, token, path string, v any) error {
	req, e := http.NewRequestWithContext(ctx, http.MethodGet, t.baseURL+path, nil)
	if e != nil {
		return e
	}
	return t.readResponse(req, token, v)
}

type tickHTTPError int

func (e tickHTTPError) Error() string { return fmt.Sprintf("TickTick returned HTTP %d", e) }

func (t *tickConnector) readResponse(req *http.Request, token string, v any) error {
	req.Header.Set("Authorization", "Bearer "+token)
	resp, e := t.client.Do(req)
	if e != nil {
		return errors.New("TickTick connection failed")
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return tickHTTPError(resp.StatusCode)
	}
	data, e := io.ReadAll(io.LimitReader(resp.Body, 16<<20+1))
	if e != nil || len(data) > 16<<20 {
		return errors.New("TickTick response too large or unreadable")
	}
	if e = json.Unmarshal(data, v); e != nil {
		return errors.New("TickTick response was not understood")
	}
	return nil
}

// The official filter endpoint uses POST for a read-only query. No task data is sent.
func (t *tickConnector) completed(ctx context.Context, token string, projects []string) ([]tickTask, error) {
	body, err := json.Marshal(struct {
		Projects []string `json:"projectIds"`
		Status   []int    `json:"status"`
	}{Projects: projects, Status: []int{2}})
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, t.baseURL+"/task/filter", bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	var tasks []tickTask
	if err := t.readResponse(req, token, &tasks); err != nil {
		switch err {
		case tickHTTPError(http.StatusBadRequest), tickHTTPError(http.StatusForbidden), tickHTTPError(http.StatusNotFound), tickHTTPError(http.StatusMethodNotAllowed):
			return nil, nil // Older or restricted accounts can still use project-data import.
		default:
			return nil, err
		}
	}
	if len(tasks) > 200 {
		return nil, errors.New("TickTick completed-task filter exceeded its documented limit")
	}
	return tasks, nil
}

func tickID(kind, id string) string {
	h := sha256.Sum256([]byte(id))
	return "tick-" + kind + "-" + hex.EncodeToString(h[:])
}
func clipText(s string, n int) string {
	if len(s) <= n {
		return s
	}
	for n > 0 && !utf8.RuneStart(s[n]) {
		n--
	}
	return s[:n]
}
func tickDue(s string) string {
	if len(s) >= 10 {
		if _, e := time.Parse("2006-01-02", s[:10]); e == nil {
			return s[:10]
		}
	}
	return ""
}
func tickRecords(p tickProject, tasks []tickTask) []Record {
	now := time.Now().UTC().Format(time.RFC3339)
	pid := tickID("project", p.ID)
	records := []Record{{ID: pid, Kind: "project", Title: clipText(p.Name, 1000), Source: "TickTick", Created: now}}
	for _, task := range tasks {
		if r, ok := tickTaskRecord(pid, now, task); ok {
			records = append(records, r)
		}
	}
	return records
}

func tickTaskRecord(projectID, now string, task tickTask) (Record, bool) {
	if task.ID == "" || strings.TrimSpace(task.Title) == "" {
		return Record{}, false
	}
	notes := strings.TrimSpace(task.Content + "\n" + task.Desc)
	if task.Priority > 0 {
		notes += fmt.Sprintf("\nTickTick priority: %d", task.Priority)
	}
	return Record{ID: tickID("task", task.ID), Kind: "task", Title: clipText(task.Title, 1000),
		Body: clipText(notes, 200000), Project: projectID, Due: tickDue(task.Due), Done: task.Status == 2,
		Source: "TickTick", Created: now}, true
}
func sameContent(a, b Record) bool {
	a.Revision = 0
	b.Revision = 0
	a.CompletedAt = ""
	b.CompletedAt = ""
	a.Created = ""
	b.Created = ""
	return a == b
}
func (s *service) importTick(r Record, knownOnly bool) error {
	if !validRecord(r) {
		return errors.New("invalid imported TickTick record")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.transaction(func() error {
		if purged, e := s.isPurged(r.ID); e != nil {
			return e
		} else if purged {
			return nil
		}
		rows, e := s.db.query("SELECT payload FROM tick_shadow WHERE id=?", r.ID)
		if e != nil {
			return e
		}
		if knownOnly && len(rows) == 0 {
			return nil
		}
		old, e := s.record(r.ID)
		if e != nil {
			return e
		}
		if old.Created != "" {
			r.Created = old.Created
		}
		var prior Record
		if len(rows) > 0 {
			prior, e = decode[Record](rows[0][0])
			if e != nil {
				return e
			}
			if sameContent(prior, r) {
				return nil
			}
		}
		if old.Revision == 0 || sameContent(old, prior) {
			if _, e = s.saveRecord(r); e != nil {
				return e
			}
		} else if !sameContent(old, r) {
			// Keep the local workspace untouched; provider version is the incoming candidate.
			n, e := s.next()
			if e != nil {
				return e
			}
			c := Conflict{ID: fmt.Sprintf("tick-conflict-%d", n), Local: r, Server: old}
			if e = s.saveConflict(c); e != nil {
				return e
			}
		}
		_, e = s.db.query("INSERT INTO tick_shadow(id,payload) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET payload=excluded.payload", r.ID, encode(r))
		return e
	})
}
func (t *tickConnector) refresh(ctx context.Context) { t.refreshWithLimit(ctx, false) }
func (t *tickConnector) refreshWithLimit(ctx context.Context, manual bool) {
	t.mu.Lock()
	if !t.status.Enabled || t.status.Running || (manual && time.Since(t.lastAttempt) < 30*time.Second) {
		t.mu.Unlock()
		return
	}
	t.status.Running = true
	t.lastAttempt = time.Now()
	t.mu.Unlock()
	ctx, cancel := context.WithTimeout(ctx, 2*time.Minute)
	defer cancel()
	count, e := t.pull(ctx)
	t.mu.Lock()
	defer t.mu.Unlock()
	t.status.Running = false
	if e != nil {
		t.status.Message = e.Error()
		switch e {
		case tickHTTPError(http.StatusUnauthorized):
			t.status.Message += " · OAuth token expired or invalid; reauthorize on server"
		case tickHTTPError(http.StatusForbidden):
			t.status.Message += " · verify tasks:read permission"
		case tickHTTPError(http.StatusTooManyRequests):
			t.status.Message += " · provider rate limit; retry later"
		}
		log.Printf("TickTick import: %s", e)
		return
	}
	t.status.LastSuccess = time.Now().UTC().Format(time.RFC3339)
	t.status.Message = fmt.Sprintf("Read-only import: %d records checked; missing tasks preserved", count)
	if count == 0 {
		t.status.Message += " · No accessible lists; move Inbox tasks into a regular TickTick list"
	}
}
func (t *tickConnector) readToken() (string, error) {
	b, err := os.ReadFile(t.tokenFile)
	if err != nil {
		return "", errors.New("TickTick token file is unavailable")
	}
	token := strings.TrimSpace(string(b))
	if token == "" {
		return "", errors.New("TickTick token is empty")
	}
	return token, nil
}

func (t *tickConnector) pull(ctx context.Context) (int, error) {
	token, e := t.readToken()
	if e != nil {
		return 0, e
	}
	var projects []tickProject
	if e = t.get(ctx, token, "/project", &projects); e != nil {
		return 0, e
	}
	if len(projects) > 500 {
		return 0, errors.New("TickTick project limit exceeded")
	}
	count := 0
	projectIDs := make([]string, 0, len(projects))
	listed := make(map[string]bool, len(projects))
	seen := make(map[string]bool)
	store := func(r Record, knownOnly bool) error {
		if ctx.Err() != nil {
			return errors.New("TickTick refresh time limit reached")
		}
		if count >= 10000 {
			return errors.New("TickTick refresh record limit exceeded")
		}
		if err := t.s.importTick(r, knownOnly); err != nil {
			return errors.New("TickTick record could not be stored")
		}
		count++
		return nil
	}
	for _, p := range projects {
		if !idPattern.MatchString(p.ID) || p.Kind == "NOTE" {
			continue
		}
		projectIDs = append(projectIDs, p.ID)
		listed[p.ID] = true
		var data tickProjectData
		if e = t.get(ctx, token, "/project/"+url.PathEscape(p.ID)+"/data", &data); e != nil {
			return count, e
		}
		if len(data.Tasks) > 10000 {
			return count, errors.New("TickTick task limit exceeded")
		}
		for _, r := range tickRecords(p, data.Tasks) {
			if r.Kind == "task" {
				seen[r.ID] = true
			}
			if err := store(r, false); err != nil {
				return count, err
			}
		}
	}
	if len(projectIDs) == 0 {
		return count, nil
	}
	completed, err := t.completed(ctx, token, projectIDs)
	if err != nil {
		return count, err
	}
	now := time.Now().UTC().Format(time.RFC3339)
	for _, task := range completed {
		if task.Status != 2 || !listed[task.ProjectID] {
			continue
		}
		r, ok := tickTaskRecord(tickID("project", task.ProjectID), now, task)
		if !ok || seen[r.ID] {
			continue
		}
		seen[r.ID] = true
		if err := store(r, true); err != nil {
			return count, err
		}
	}
	return count, nil
}
func (t *tickConnector) requestRefresh() tickStatus {
	t.mu.Lock()
	defer t.mu.Unlock()
	if t.status.Enabled && !t.status.Running && time.Since(t.lastAttempt) >= 30*time.Second {
		select {
		case t.refreshRequests <- struct{}{}:
			t.status.Message = "Refresh queued"
		default:
		}
	}
	status := t.status
	status.PublishEnabled = status.Enabled && t.allowPublish
	return status
}
func (t *tickConnector) run(ctx context.Context) {
	if !t.snapshot().Enabled {
		return
	}
	t.refresh(ctx)
	timer := time.NewTicker(5 * time.Minute)
	defer timer.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-timer.C:
			t.refresh(ctx)
		case <-t.refreshRequests:
			t.refreshWithLimit(ctx, true)
		}
	}
}
