package main

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"net/http"
	"strings"
	"time"
)

const macPrefix = "mlx-request-"
const macQueueTTL = 24 * time.Hour
const macRunTTL = 5 * time.Minute
const macWorkerTTL = 90 * time.Second

type macJob struct {
	Status         string `json:"status"`
	Updated        string `json:"updated"`
	Worker         string `json:"worker,omitempty"`
	Attempt        string `json:"attempt,omitempty"`
	Deadline       string `json:"deadline,omitempty"`
	LeaseUntil     string `json:"leaseUntil,omitempty"`
	Result         string `json:"result,omitempty"`
	Error          string `json:"error,omitempty"`
	RetryOf        string `json:"retryOf,omitempty"`
	ActiveRevision int64  `json:"activeRevision,omitempty"`
}
type macWorker struct {
	ID         string `json:"id"`
	Seen       string `json:"seen"`
	Capability string `json:"capability"`
	Busy       bool   `json:"busy"`
}
type macCommand struct {
	Action     string   `json:"action"`
	ID         string   `json:"id,omitempty"`
	Worker     string   `json:"worker,omitempty"`
	Attempt    string   `json:"attempt,omitempty"`
	Capability string   `json:"capability,omitempty"`
	Busy       bool     `json:"busy,omitempty"`
	Error      string   `json:"error,omitempty"`
	Records    []Record `json:"records,omitempty"`
}
type macResponse struct {
	Record  *Record     `json:"record,omitempty"`
	Workers []macWorker `json:"workers"`
}

var errMacState = errors.New("analysis request changed or is unavailable")

func isMacID(id string) bool { return strings.HasPrefix(id, macPrefix) }
func isMacRequest(r Record) bool {
	return isMacID(r.ID) && r.Kind == "setting" && r.Model == "MLX" && !r.Deleted
}
func macTime(t time.Time) string      { return t.UTC().Format(time.RFC3339Nano) }
func parseMacTime(v string) time.Time { t, _ := time.Parse(time.RFC3339Nano, v); return t }
func macState(r Record) macJob {
	if j, e := decode[macJob](r.Body); e == nil && j.Status != "" {
		return j
	}
	j := macJob{Status: "queued", Updated: r.Created}
	if r.Done {
		if r.Body == "" {
			j.Status = "cancelled"
		} else {
			j.Status = "completed"
			j.Result = r.Body
		}
	}
	return j
}
func (j macJob) active() bool             { return j.Status == "queued" || j.Status == "processing" }
func macRecord(r Record, j macJob) Record { r.Body = encode(j); r.Done = !j.active(); return r }
func (s *service) macRequests() ([]Record, error) {
	rows, e := s.db.query("SELECT payload FROM records WHERE id GLOB 'mlx-request-*'")
	if e != nil {
		return nil, e
	}
	out := []Record{}
	for _, row := range rows {
		r, e := decode[Record](row[0])
		if e != nil {
			return nil, e
		}
		if isMacRequest(r) {
			out = append(out, r)
		}
	}
	return out, nil
}

// Called inside the existing serialized SQLite transaction. Legacy requests are
// migrated lazily, without discarding completed results or cancelled history.
func (s *service) expireMacRequests(now time.Time) error {
	rows, e := s.macRequests()
	if e != nil {
		return e
	}
	for _, r := range rows {
		j := macState(r)
		changed := false
		if j.Status == "queued" && (parseMacTime(j.Updated).IsZero() || !now.Before(parseMacTime(j.Updated).Add(macQueueTTL))) {
			j.Status = "timedOut"
			j.Error = "The request expired before a Mac approved it."
			changed = true
		}
		if j.Status == "processing" {
			if !now.Before(parseMacTime(j.Deadline)) {
				j.Status = "timedOut"
				j.Error = "The Mac did not finish within five minutes."
				changed = true
			} else if j.LeaseUntil != "" && !now.Before(parseMacTime(j.LeaseUntil)) {
				j.Status = "failed"
				j.Error = "The Mac stopped reporting progress. Reconnect and retry."
				changed = true
			}
		}
		if changed {
			j.Updated = macTime(now)
			if _, e = s.saveRecord(macRecord(r, j)); e != nil {
				return e
			}
		}
	}
	return nil
}
func (s *service) newMacRequest(r Record, now time.Time) (Record, error) {
	if !isMacRequest(r) || r.Done || r.Body != "" {
		return r, errMacState
	}
	if e := s.expireMacRequests(now); e != nil {
		return r, e
	}
	// Preserve the submitted ID for outbox receipts, but never queue a duplicate.
	j := macJob{Status: "queued", Updated: macTime(now)}
	rows, e := s.macRequests()
	if e != nil {
		return r, e
	}
	for _, old := range rows {
		if macState(old).active() {
			j.Status = "cancelled"
			j.Error = "An analysis request already exists."
			break
		}
	}
	return s.saveRecord(macRecord(r, j))
}
func (s *service) macAction(c macCommand, history string) (res macResponse, e error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := time.Now().UTC()
	res.Workers = []macWorker{}
	// Expiry must commit even when a subsequent command is stale.
	if e = s.transaction(func() error {
		if e := s.checkHistory(history); e != nil {
			return e
		}
		return s.expireMacRequests(now)
	}); e != nil {
		return
	}
	if s.macWorkers == nil {
		s.macWorkers = map[string]macWorker{}
	}
	for id, w := range s.macWorkers {
		if !now.Before(parseMacTime(w.Seen).Add(macWorkerTTL)) {
			delete(s.macWorkers, id)
		}
	}
	if c.Action == "heartbeat" {
		if !idPattern.MatchString(c.Worker) || (c.Capability != "ready" && c.Capability != "unavailable" && c.Capability != "disabled") {
			return res, errMacState
		}
		if len(s.macWorkers) >= 64 {
			if _, ok := s.macWorkers[c.Worker]; !ok {
				return res, errMacState
			}
		}
		s.macWorkers[c.Worker] = macWorker{ID: c.Worker, Seen: macTime(now), Capability: c.Capability, Busy: c.Busy}
		if c.Busy {
			e = s.transaction(func() error {
				rows, e := s.macRequests()
				if e != nil {
					return e
				}
				for _, r := range rows {
					j := macState(r)
					if j.Status == "processing" && j.Worker == c.Worker {
						j.LeaseUntil = macTime(now.Add(macWorkerTTL))
						j.Updated = macTime(now)
						if _, e = s.saveRecord(macRecord(r, j)); e != nil {
							return e
						}
					}
				}
				return nil
			})
			if e != nil {
				return res, e
			}
		}
	}
	for _, w := range s.macWorkers {
		res.Workers = append(res.Workers, w)
	}
	if c.Action == "status" || c.Action == "heartbeat" {
		return res, nil
	}
	e = s.transaction(func() error {
		r, e := s.record(c.ID)
		if e != nil {
			return e
		}
		if !isMacRequest(r) {
			return errMacState
		}
		j := macState(r)
		switch c.Action {
		case "claim":
			w, ok := s.macWorkers[c.Worker]
			if j.Status != "queued" || !ok || w.Capability != "ready" || w.Busy {
				return errMacState
			}
			var b [16]byte
			if _, e = rand.Read(b[:]); e != nil {
				return e
			}
			j.Status = "processing"
			j.Worker = c.Worker
			j.Attempt = hex.EncodeToString(b[:])
			j.Deadline = macTime(now.Add(macRunTTL))
			j.LeaseUntil = macTime(now.Add(macWorkerTTL))
			a, e := s.record("active-overview")
			if e != nil {
				return e
			}
			j.ActiveRevision = a.Revision
		case "cancel":
			if j.Status == "cancelled" {
				res.Record = &r
				return nil
			}
			if !j.active() {
				return errMacState
			}
			j.Status = "cancelled"
			j.Error = "Cancelled by user."
		case "retry":
			if j.active() || j.Status == "completed" {
				return errMacState
			}
			// A caller-generated stable retry ID makes lost-response retries idempotent.
			if !isMacID(c.Attempt) || !idPattern.MatchString(c.Attempt) {
				return errMacState
			}
			existing, e := s.record(c.Attempt)
			if e != nil {
				return e
			}
			if existing.Revision != 0 {
				if isMacRequest(existing) && macState(existing).RetryOf == r.ID {
					res.Record = &existing
					return nil
				}
				return errMacState
			}
			rows, e := s.macRequests()
			if e != nil {
				return e
			}
			for _, other := range rows {
				if macState(other).active() {
					res.Record = &other
					return nil
				}
			}
			r.ID = c.Attempt
			r.Revision = 0
			r.Created = macTime(now)
			j = macJob{Status: "queued", RetryOf: c.ID}
		case "fail", "complete":
			if j.Attempt != c.Attempt || j.Worker != c.Worker || c.Attempt == "" {
				return errMacState
			}
			if (c.Action == "complete" && j.Status == "completed") || (c.Action == "fail" && j.Status == "failed") {
				res.Record = &r
				return nil
			}
			if j.Status != "processing" {
				return errMacState
			}
			if c.Action == "fail" {
				if len(c.Error) > 2000 {
					return errMacState
				}
				j.Status = "failed"
				j.Error = c.Error
				break
			}
			// Publish the result, provenance, suggestions and terminal job atomically.
			if len(c.Records) < 2 || len(c.Records) > 7 {
				return errMacState
			}
			overview := c.Records[0]
			if overview.Kind != "overview" || overview.Deleted || overview.Done || !validRecord(overview) {
				return errMacState
			}
			for i, item := range c.Records {
				if !validRecord(item) || item.Deleted || item.Done || item.Revision != 0 || isMacID(item.ID) {
					return errMacState
				}
				if i == 1 && (item.Kind != "setting" || item.ID != "provenance-"+overview.ID || item.Source != overview.ID) {
					return errMacState
				}
				if i > 1 && (item.Kind != "suggestion" || item.Source != overview.ID) {
					return errMacState
				}
				old, e := s.record(item.ID)
				if e != nil {
					return e
				}
				if old.Revision != 0 {
					return errMacState
				}
				if _, e = s.saveRecord(item); e != nil {
					return e
				}
			}
			active, e := s.record("active-overview")
			if e != nil {
				return e
			}
			if active.Revision == j.ActiveRevision {
				active.Kind = "setting"
				active.Title = "Active overview"
				active.Body = overview.ID
				active.Deleted = false
				if _, e = s.saveRecord(active); e != nil {
					return e
				}
			}
			j.Status = "completed"
			j.Result = overview.ID
			j.Error = ""
		default:
			return errMacState
		}
		j.Updated = macTime(now)
		v, e := s.saveRecord(macRecord(r, j))
		if e == nil {
			res.Record = &v
		}
		return e
	})
	return
}
func (s *service) macHandler(w http.ResponseWriter, r *http.Request) {
	history := r.Header.Get("DayOS-History")
	if history == "" {
		write(w, 428, map[string]string{"error": "workspace history required"})
		return
	}
	var c macCommand
	if !read(w, r, &c) {
		return
	}
	if len(c.ID) > 128 || len(c.Attempt) > 128 || len(c.Worker) > 128 {
		write(w, 400, map[string]string{"error": "invalid analysis command"})
		return
	}
	res, e := s.macAction(c, history)
	if writeHistoryMismatch(w, e) {
		return
	}
	if errors.Is(e, errMacState) {
		write(w, 409, map[string]string{"error": "analysis request changed or is unavailable"})
		return
	}
	if e != nil {
		write(w, 500, map[string]string{"error": "analysis service unavailable"})
		return
	}
	write(w, 200, res)
}
