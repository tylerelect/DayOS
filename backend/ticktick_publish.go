package main

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net/http"
	"strings"
)

const (
	publishConfirmed = "published"
	publishUncertain = "uncertain"
	publishDenied    = "denied"
)

type tickPublishRequest struct {
	ID       string `json:"id"`
	Revision int64  `json:"revision"`
	Project  string `json:"project"`
}

var errPublishChanged = errors.New("task changed or is not eligible for publishing")

func (t *tickConnector) publishProjects(ctx context.Context) ([]tickProject, string, error) {
	key, err := t.readToken()
	if err != nil {
		return nil, "", err
	}
	var projects []tickProject
	if err := t.get(ctx, key, "/project", &projects); err != nil {
		return nil, "", err
	}
	if len(projects) > 500 {
		return nil, "", errors.New("TickTick project limit exceeded")
	}
	lists := []tickProject{}
	for _, p := range projects {
		if idPattern.MatchString(p.ID) && p.Kind == "TASK" {
			lists = append(lists, p)
		}
	}
	return lists, key, nil
}

// Reserve before contacting TickTick. An interrupted request remains uncertain and cannot be
// replayed automatically, because the create API does not promise provider-side idempotency.
func (s *service) reservePublish(v tickPublishRequest, history string) (string, Record, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.checkHistory(history); err != nil {
		return "", Record{}, err
	}
	rows, err := s.db.query("SELECT status FROM tick_publish WHERE record_id=? AND project_id=?", v.ID, v.Project)
	if err != nil {
		return "", Record{}, err
	}
	if len(rows) > 0 {
		return rows[0][0], Record{}, nil
	}
	r, err := s.record(v.ID)
	if err != nil {
		return "", r, err
	}
	if r.Revision != v.Revision || r.Kind != "task" || r.Done || r.Deleted || r.Purged || r.AppleIssue != "" || r.Source == "TickTick" || strings.TrimSpace(r.Title) == "" {
		return "", Record{}, errPublishChanged
	}
	// A stale client may not yet know about a conflict created by another device.
	// Check the authoritative conflict list under the same lock as the reservation.
	conflicts, err := s.db.query("SELECT payload FROM conflicts")
	if err != nil {
		return "", Record{}, err
	}
	for _, row := range conflicts {
		c, err := decode[Conflict](row[0])
		if err != nil {
			return "", Record{}, err
		}
		if !c.Resolved && (c.Local.ID == r.ID || c.Server.ID == r.ID) {
			return "", Record{}, errPublishChanged
		}
	}
	_, err = s.db.query("INSERT INTO tick_publish(record_id,project_id,status) VALUES(?,?,?)", v.ID, v.Project, publishUncertain)
	return "", r, err
}

func (t *tickConnector) createCopy(ctx context.Context, key, project string, r Record) string {
	payload := encode(struct {
		Project string `json:"projectId"`
		Title   string `json:"title"`
		Content string `json:"content"`
	}{project, r.Title, r.Body})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, t.baseURL+"/task", bytes.NewBufferString(payload))
	if err != nil {
		return publishDenied
	}
	req.Header.Set("Authorization", "Bearer "+key)
	req.Header.Set("Content-Type", "application/json")
	response, err := t.client.Do(req)
	if err != nil {
		return publishUncertain
	}
	defer response.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(response.Body, 64<<10))
	switch response.StatusCode {
	case http.StatusOK, http.StatusCreated:
		return publishConfirmed
	case http.StatusUnauthorized, http.StatusForbidden, http.StatusNotFound:
		return publishDenied
	default:
		return publishUncertain
	}
}

func (s *service) tickPublishHandler(w http.ResponseWriter, r *http.Request) {
	if s.tick == nil || !s.tick.allowPublish || s.tick.tokenFile == "" {
		write(w, 403, map[string]string{"error": "TickTick copy publishing is disabled"})
		return
	}
	if r.Method == http.MethodGet || r.Method == http.MethodHead {
		projects, _, err := s.tick.publishProjects(r.Context())
		if err != nil {
			write(w, 502, map[string]string{"error": "could not read TickTick lists"})
			return
		}
		write(w, 200, projects)
		return
	}
	var v tickPublishRequest
	if !read(w, r, &v) {
		return
	}
	if !idPattern.MatchString(v.ID) || !idPattern.MatchString(v.Project) || v.Revision <= 0 {
		write(w, 400, map[string]string{"error": "invalid task, revision or destination"})
		return
	}
	history := r.Header.Get("DayOS-History")
	if history == "" {
		write(w, 428, map[string]string{"error": "workspace history required"})
		return
	}
	projects, key, err := s.tick.publishProjects(r.Context())
	if err != nil {
		write(w, 502, map[string]string{"error": "could not read TickTick lists"})
		return
	}
	valid := false
	for _, p := range projects {
		if v.Project == p.ID {
			valid = true
			break
		}
	}
	if !valid {
		write(w, 400, map[string]string{"error": "destination list is unavailable"})
		return
	}
	status, record, err := s.reservePublish(v, history)
	if writeHistoryMismatch(w, err) {
		return
	}
	if errors.Is(err, errPublishChanged) {
		write(w, 409, map[string]string{"error": errPublishChanged.Error()})
		return
	}
	if err != nil {
		write(w, 500, map[string]string{"error": "could not reserve publish"})
		return
	}
	if status == "" {
		status = s.tick.createCopy(r.Context(), key, v.Project, record)
		s.mu.Lock()
		switch status {
		case publishDenied:
			_, err = s.db.query("DELETE FROM tick_publish WHERE record_id=? AND project_id=?", v.ID, v.Project)
		case publishConfirmed:
			_, err = s.db.query("UPDATE tick_publish SET status=? WHERE record_id=? AND project_id=?", status, v.ID, v.Project)
		}
		s.mu.Unlock()
		if err != nil {
			status = publishUncertain
		}
	}
	write(w, 200, map[string]string{"status": status})
}
