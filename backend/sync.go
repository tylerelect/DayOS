package main

import (
	"crypto/sha256"

	"encoding/hex"
	"encoding/json"
	"errors"
	"reflect"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

type Record struct {
	ID                     string `json:"id"`
	Kind                   string `json:"kind"`
	Title                  string `json:"title"`
	Body                   string `json:"body"`
	Project                string `json:"project"`
	Due                    string `json:"due"`
	Start                  string `json:"start"`
	End                    string `json:"end"`
	Done                   bool   `json:"done"`
	CompletedAt            string `json:"completedAt,omitempty"`
	Parent                 string `json:"parent,omitempty"`
	EstimatedMinutes       int    `json:"estimatedMinutes,omitempty"`
	Priority               string `json:"priority,omitempty"`
	AllDay                 *bool  `json:"allDay,omitempty"`
	CalendarOverride       bool   `json:"calendarOverride,omitempty"`
	Profile                string `json:"profile,omitempty"`
	Recurrence             string `json:"recurrence,omitempty"`
	AppleCopyBaseline      string `json:"appleCopyBaseline,omitempty"`
	AppleCopyRemoved       bool   `json:"appleCopyRemoved,omitempty"`
	AppleIdentity          string `json:"appleIdentity,omitempty"`
	AppleContainer         string `json:"appleContainer,omitempty"`
	AppleObserved          string `json:"appleObserved,omitempty"`
	AppleIssue             string `json:"appleIssue,omitempty"`
	AppleResolution        string `json:"appleResolution,omitempty"`
	AppleBaseline          string `json:"appleBaseline,omitempty"`
	AppleRecurringEvent    *bool  `json:"appleRecurringEvent,omitempty"`
	AppleFutureEvents      bool   `json:"appleFutureEvents,omitempty"`
	AppleCompletionOf      string `json:"appleCompletionOf,omitempty"`
	AppleRecurringReminder *bool  `json:"appleRecurringReminder,omitempty"`
	AppleDeleteSeries      bool   `json:"appleDeleteSeries,omitempty"`
	AppleOriginalRemoved   bool   `json:"appleOriginalRemoved,omitempty"`
	AppleDeleteRequested   bool   `json:"appleDeleteRequested,omitempty"`
	AppleLink              string `json:"appleLink,omitempty"`
	AppleApproved          bool   `json:"appleApproved,omitempty"`
	AppleTarget            string `json:"appleTarget,omitempty"`
	Deleted                bool   `json:"deleted"`
	Purged                 bool   `json:"purged,omitempty"`
	Source                 string `json:"source"`
	Model                  string `json:"model"`
	Created                string `json:"created"`
	Revision               int64  `json:"revision"`
}
type Mutation struct {
	ID     string `json:"id"`
	Base   int64  `json:"base"`
	Record Record `json:"record"`
}
type Conflict struct {
	ID       string `json:"id"`
	Local    Record `json:"local"`
	Server   Record `json:"server"`
	Resolved bool   `json:"resolved"`
}
type Result struct {
	History  string    `json:"history,omitempty"`
	Record   *Record   `json:"record,omitempty"`
	Conflict *Conflict `json:"conflict,omitempty"`
}
type Change struct {
	Record   *Record   `json:"record,omitempty"`
	Conflict *Conflict `json:"conflict,omitempty"`
}
type Page struct {
	History string   `json:"history"`
	Cursor  int64    `json:"cursor"`
	Changes []Change `json:"changes"`
	More    bool     `json:"more"`
	Reset   bool     `json:"reset,omitempty"`
}
type service struct {
	mu         sync.Mutex
	db         *database
	tokens     []string
	tick       *tickConnector
	macWorkers map[string]macWorker
}

// conflictValue excludes server revisions and bridge bookkeeping, never user record content.
func conflictValue(r Record) Record {
	r.Revision = 0
	r.Created = ""
	if r.AllDay != nil && !*r.AllDay {
		r.AllDay = nil
	}
	if r.Priority == "none" {
		r.Priority = ""
	}
	for _, value := range []*string{&r.Due, &r.Start, &r.End} {
		if parsed, err := time.Parse(time.RFC3339Nano, *value); err == nil {
			*value = parsed.UTC().Format(time.RFC3339Nano)
		}
	}
	r.AppleCopyBaseline = ""
	r.AppleIdentity, r.AppleContainer, r.AppleObserved = "", "", ""
	r.AppleIssue, r.AppleResolution, r.AppleBaseline = "", "", ""
	// Keep user-facing link choices, recurrence scope, completion history, and delete intent meaningful.
	return r
}

func equivalentRecord(a, b Record) bool { return reflect.DeepEqual(conflictValue(a), conflictValue(b)) }

func conflictPairKey(c Conflict) string {
	a, b := encode(conflictValue(c.Local)), encode(conflictValue(c.Server))
	if b < a {
		a, b = b, a
	}
	return c.Local.ID + "\x00" + a + "\x00" + b
}

// Resolve semantically empty and duplicate conflicts in-place, preserving both submitted snapshots.
func (s *service) reconcileRedundantConflicts() error {
	rows, err := s.db.query("SELECT payload FROM conflicts")
	if err != nil {
		return err
	}
	seen := make(map[string]bool)
	for _, row := range rows {
		c, err := decode[Conflict](row[0])
		if err != nil {
			return err
		}
		if c.Resolved {
			continue
		}
		key := conflictPairKey(c)
		if equivalentRecord(c.Local, c.Server) || seen[key] {
			c.Resolved = true
			if err := s.saveConflict(c); err != nil {
				return err
			}
			continue
		}
		seen[key] = true
	}
	return nil
}

var idPattern = regexp.MustCompile(`^[a-zA-Z0-9_-]{1,128}$`)

func validRecord(r Record) bool {
	if r.AppleCopyRemoved && (!r.Deleted || r.AppleLink != "" || r.AppleCopyBaseline != "" || r.AppleDeleteRequested || r.AppleApproved) {
		return false
	}
	if r.Purged {
		return false
	}
	if r.Priority != "" && r.Kind != "task" {
		return false
	}
	switch r.Priority {
	case "", "none", "low", "medium", "high":
	default:
		return false
	}
	if r.AppleCompletionOf != "" && (r.Kind != "task" || !idPattern.MatchString(r.AppleCompletionOf) || r.AppleCompletionOf == r.ID) {
		return false
	}
	if r.AppleFutureEvents && (r.Kind != "event" || r.Deleted || r.AppleRecurringEvent == nil || !*r.AppleRecurringEvent || r.AppleBaseline == "") {
		return false
	}
	if len(r.AppleCopyBaseline) > 100 || len(r.AppleIdentity) > 100 || len(r.AppleObserved) > 100 || len(r.AppleContainer) > 100 || len(r.AppleIssue) > 8000 ||
		(r.AppleResolution != "" && r.AppleResolution != "apple" && r.AppleResolution != "dayos") {
		return false
	}
	if r.AppleTarget != "" && r.AppleTarget != "calendar" && r.AppleTarget != "reminders" {
		return false
	}
	if (r.AllDay != nil || r.CalendarOverride) && r.Kind != "event" {
		return false
	}
	if r.AllDay != nil && *r.AllDay {
		a, ae := time.Parse("2006-01-02", r.Start)
		b, be := time.Parse("2006-01-02", r.End)
		if ae != nil || be != nil || !b.After(a) {
			return false
		}
	}
	switch r.Kind {
	case "task", "subject", "project", "event", "source", "overview", "setting", "suggestion":
	default:
		return false
	}
	return len(r.AppleBaseline) <= 100 && idPattern.MatchString(r.ID) && len(r.Title) <= 1000 && len(r.Body) <= 200000 && len(r.Project) <= 256 && len(r.Source) <= 1000 && len(r.Model) <= 256 && len(r.Due) <= 100 && len(r.Start) <= 100 && len(r.End) <= 100 && len(r.Created) <= 100 && len(r.CompletedAt) <= 100 && (r.Parent == "" || idPattern.MatchString(r.Parent)) && r.EstimatedMinutes >= 0 && r.EstimatedMinutes <= 525600 && (r.Profile == "" || r.Profile == "School" || r.Profile == "Work" || r.Profile == "Personal") && len(r.Recurrence) <= 256 && len(r.AppleLink) <= 256
}
func encode(v any) string {
	b, e := json.Marshal(v)
	if e != nil {
		panic(e)
	}
	return string(b)
}
func decode[T any](v string) (T, error) { var t T; e := json.Unmarshal([]byte(v), &t); return t, e }
func (s *service) next() (int64, error) {
	r, e := s.db.query("UPDATE sequence SET n=n+1 RETURNING n")
	if e != nil {
		return 0, e
	}
	n, e := strconv.ParseInt(r[0][0], 10, 64)
	if e != nil {
		return 0, e
	}
	_, e = s.db.query("INSERT INTO sync_history(seq, token) VALUES(?, lower(hex(randomblob(16))))", r[0][0])
	return n, e
}

var errHistoryMismatch = errors.New("workspace history changed")

func (s *service) checkHistory(history string) error {
	if history == "" {
		return nil // Bootstrap reads and internal callers already operating on this database.
	}
	seq, token, ok := strings.Cut(history, ":")
	n, err := strconv.ParseInt(seq, 10, 64)
	if !ok || err != nil || n < 0 || len(token) != 32 {
		return errHistoryMismatch
	}
	rows, err := s.db.query("SELECT 1 FROM sync_history WHERE seq=CAST(? AS INTEGER) AND token=?", seq, token)
	if err != nil {
		return err
	}
	if len(rows) == 0 {
		return errHistoryMismatch
	}
	return nil
}

func (s *service) history() (int64, string, error) {
	rows, err := s.db.query("SELECT n, token FROM sequence JOIN sync_history ON seq=n")
	if err != nil {
		return 0, "", err
	}
	if len(rows) != 1 {
		return 0, "", errors.New("missing workspace history")
	}
	n, err := strconv.ParseInt(rows[0][0], 10, 64)
	return n, rows[0][0] + ":" + rows[0][1], err
}
func (s *service) record(id string) (Record, error) {
	r, e := s.db.query("SELECT payload FROM records WHERE id=?", id)
	if e != nil {
		return Record{}, e
	}
	if len(r) == 0 {
		return Record{ID: id}, nil
	}
	return decode[Record](r[0][0])
}
func (s *service) saveRecord(r Record) (Record, error) {
	if purged, e := s.isPurged(r.ID); e != nil {
		return r, e
	} else if purged {
		return r, errPurged
	}
	old, e := s.record(r.ID)
	if e != nil {
		return r, e
	}
	// Older clients omit priority when editing tasks; preserve it unless the new client explicitly sends "none".
	if r.Priority == "" && r.Kind == "task" && old.Kind == "task" {
		r.Priority = old.Priority
	}
	// Legacy clients omit the original-item baseline while editing other fields.
	if r.AppleBaseline == "" {
		r.AppleBaseline = old.AppleBaseline
	}
	// The authorized Apple bridge explicitly acknowledges a successful copy removal.
	// A missing field from an older client is not acknowledgement.
	if r.Deleted && old.AppleCopyRemoved && r.AppleLink == "" && !r.AppleDeleteRequested && !r.AppleApproved {
		r.AppleCopyRemoved = true
	}
	if r.AppleCopyRemoved {
		r.AppleCopyBaseline = ""
	} else if r.AppleCopyBaseline == "" {
		r.AppleCopyBaseline = old.AppleCopyBaseline
	}
	if r.AppleIdentity == "" {
		r.AppleIdentity = old.AppleIdentity
	}
	if r.AppleContainer == "" {
		r.AppleContainer = old.AppleContainer
	}
	if r.AppleRecurringEvent == nil {
		r.AppleRecurringEvent = old.AppleRecurringEvent
	}
	if r.AppleCompletionOf == "" {
		r.AppleCompletionOf = old.AppleCompletionOf
	}
	if r.Deleted {
		if old.AppleOriginalRemoved {
			r.AppleOriginalRemoved = true
		}
		r.AppleFutureEvents = false
	}
	if r.AppleRecurringReminder == nil {
		r.AppleRecurringReminder = old.AppleRecurringReminder
	}
	if !r.Deleted {
		r.AppleCopyRemoved = false
		r.AppleDeleteSeries = false
		r.AppleOriginalRemoved = false
		r.AppleDeleteRequested = false
	}
	// Completion time is server-owned; older clients can omit the field.
	r.CompletedAt = ""
	if r.Kind == "task" && r.Done {
		if old.Done {
			r.CompletedAt = old.CompletedAt
		} else {
			r.CompletedAt = time.Now().UTC().Format(time.RFC3339)
			if old.Kind == "" && r.AppleCompletionOf != "" {
				original, err := s.record(r.AppleCompletionOf)
				if err != nil {
					return r, err
				}
				if original.Kind == "task" && original.Done && original.Due == r.Due && original.Due != "" &&
					original.AppleRecurringReminder != nil && *original.AppleRecurringReminder && original.CompletedAt != "" {
					r.CompletedAt = original.CompletedAt
				}
			}
		}
	}
	n, e := s.next()
	if e != nil {
		return r, e
	}
	r.Revision = n
	_, e = s.db.query("INSERT INTO records(id,seq,payload) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET seq=excluded.seq,payload=excluded.payload", r.ID, strconv.FormatInt(n, 10), encode(r))
	return r, e
}
func (s *service) saveConflict(c Conflict) error {
	n, e := s.next()
	if e != nil {
		return e
	}
	_, e = s.db.query("INSERT INTO conflicts(id,seq,payload) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET seq=excluded.seq,payload=excluded.payload", c.ID, strconv.FormatInt(n, 10), encode(c))
	return e
}

// transaction keeps revision increments, records, and mutation receipts atomic.
func (s *service) transaction(f func() error) error {
	if _, e := s.db.query("BEGIN IMMEDIATE"); e != nil {
		return e
	}
	if e := f(); e != nil {
		s.db.query("ROLLBACK")
		return e
	}
	if _, e := s.db.query("COMMIT"); e != nil {
		s.db.query("ROLLBACK")
		return e
	}
	return nil
}

// mutate checks the database history and base revision before accepting an edit.
// Replaying an identical mutation returns its receipt; stale edits are preserved as conflicts.
func (s *service) mutate(m Mutation, history string) (res Result, e error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	e = s.transaction(func() error {
		if err := s.checkHistory(history); err != nil {
			return err
		}
		if purged, err := s.isPurged(m.Record.ID); err != nil {
			return err
		} else if purged {
			return errPurged
		}
		hash := sha256.Sum256([]byte(encode(m)))
		fingerprint := hex.EncodeToString(hash[:])
		r, err := s.db.query("SELECT payload,request_hash FROM receipts WHERE id=?", m.ID)
		if err != nil {
			return err
		}
		if len(r) > 0 {
			if r[0][1] != fingerprint {
				return errDuplicateMutation
			}
			res, err = decode[Result](r[0][0])
			return err
		}
		old, err := s.record(m.Record.ID)
		if err != nil {
			return err
		}
		if isMacID(m.Record.ID) && old.Revision != 0 {
			return errMacState
		}
		if old.Revision != m.Base {
			local := m.Record
			if local.Priority == "" && local.Kind == "task" && old.Kind == "task" {
				local.Priority = old.Priority
			}
			if equivalentRecord(local, old) {
				res.Record = &old
			} else {
				c := Conflict{ID: m.ID, Local: local, Server: old}
				rows, err := s.db.query("SELECT payload FROM conflicts")
				if err != nil {
					return err
				}
				for _, row := range rows {
					known, err := decode[Conflict](row[0])
					if err != nil {
						return err
					}
					if !known.Resolved && conflictPairKey(known) == conflictPairKey(c) {
						c = known
						break
					}
				}
				if c.ID == m.ID {
					if err = s.saveConflict(c); err != nil {
						return err
					}
				}
				res.Conflict = &c
			}
		} else {
			var v Record
			if isMacID(m.Record.ID) {
				v, err = s.newMacRequest(m.Record, time.Now().UTC())
			} else {
				v, err = s.saveRecord(m.Record)
			}
			if err != nil {
				return err
			}
			res.Record = &v
		}
		_, err = s.db.query("INSERT INTO receipts(id,payload,request_hash) VALUES(?,?,?)", m.ID, encode(res), fingerprint)
		return err
	})
	if e == nil {
		_, res.History, e = s.history()
	}
	return
}

var errMissing = errors.New("conflict not found")
var errDuplicateMutation = errors.New("mutation ID already used for another payload")

// resolve revalidates the server revision before applying an explicit conflict choice.
func (s *service) resolve(id, choice string, expected int64, history string) (res Result, e error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	e = s.transaction(func() error {
		if err := s.checkHistory(history); err != nil {
			return err
		}
		rows, err := s.db.query("SELECT payload FROM conflicts WHERE id=?", id)
		if err != nil {
			return err
		}
		if len(rows) == 0 {
			return errMissing
		}
		c, err := decode[Conflict](rows[0][0])
		if err != nil {
			return err
		}
		if purged, err := s.isPurged(c.Local.ID); err != nil {
			return err
		} else if purged {
			return errPurged
		}
		if c.Resolved {
			res.Conflict = &c
			return nil
		}
		current, err := s.record(c.Local.ID)
		if err != nil {
			return err
		}
		if current.Revision != expected || current.Revision != c.Server.Revision {
			c.Server = current
			res.Conflict = &c
			return s.saveConflict(c)
		}
		if choice == "local" && isMacID(c.Local.ID) {
			return errMacState
		}
		if choice == "local" {
			v, err := s.saveRecord(c.Local)
			if err != nil {
				return err
			}
			res.Record = &v
		}
		c.Resolved = true
		res.Conflict = &c
		return s.saveConflict(c)
	})
	if e == nil {
		_, res.History, e = s.history()
	}
	return
}

// changes returns a bounded revision-ordered page; the history identifier detects restores.
func (s *service) changes(after int64, history string) (Page, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	p := Page{Cursor: after, Changes: []Change{}}
	if e := s.checkHistory(history); e != nil {
		return p, e
	}
	if e := s.transaction(s.reconcileRedundantConflicts); e != nil {
		return p, e
	}
	maxSeq, latest, e := s.history()
	if e != nil {
		return p, e
	}
	p.History = latest
	if after > maxSeq {
		p.Cursor = 0
		p.Reset = true
		return p, nil
	}
	rows, e := s.db.query("SELECT seq,payload,kind FROM (SELECT seq,payload,'r' AS kind FROM records UNION ALL SELECT seq,payload,'c' AS kind FROM conflicts) WHERE seq>CAST(? AS INTEGER) ORDER BY seq LIMIT 51", strconv.FormatInt(after, 10))
	if e != nil {
		return p, e
	}
	if len(rows) > 50 {
		p.More = true
		rows = rows[:50]
	}
	bytes := 0
	for _, r := range rows {
		if bytes+len(r[1]) > 1<<20 && len(p.Changes) > 0 {
			p.More = true
			break
		}
		bytes += len(r[1])
		p.Cursor, _ = strconv.ParseInt(r[0], 10, 64)
		var c Change
		if r[2] == "r" {
			v, e := decode[Record](r[1])
			if e != nil {
				return p, e
			}
			c.Record = &v
		} else {
			v, e := decode[Conflict](r[1])
			if e != nil {
				return p, e
			}
			c.Conflict = &v
		}
		p.Changes = append(p.Changes, c)
	}
	return p, nil
}
