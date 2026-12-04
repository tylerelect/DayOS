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
    ConversionIntent string `json:"conversionIntent,omitempty"` // one-shot v1:<old kind>:<revision>; never stored canonically
    StudyTimeZone string `json:"studyTimeZone,omitempty"` // IANA civil-day zone for new study bookings
	ReminderSnoozedUntil   string       `json:"reminderSnoozedUntil,omitempty"`
	reminderSnoozePresent  bool         `json:"-"`
	AppleAlarmBaseline *string `json:"appleAlarmBaseline,omitempty"`
	AppleAlarmIssue *string `json:"appleAlarmIssue,omitempty"`
	AppleAlarmReview *string `json:"appleAlarmReview,omitempty"`
	ProjectPlan            *ProjectPlan `json:"projectPlan,omitempty"`
	ID                     string       `json:"id"`
	Kind                   string       `json:"kind"`
	Title                  string       `json:"title"`
	Body                   string       `json:"body"`
	Project                string       `json:"project"`
	Due                    string       `json:"due"`
	Start                  string       `json:"start"`
	End                    string       `json:"end"`
	Done                   bool         `json:"done"`
	CompletedAt            string       `json:"completedAt,omitempty"`
	Parent                 string       `json:"parent,omitempty"`
	EstimatedMinutes       int          `json:"estimatedMinutes,omitempty"`
	Priority               string       `json:"priority,omitempty"`
	AllDay                 *bool        `json:"allDay,omitempty"`
	CalendarOverride       bool         `json:"calendarOverride,omitempty"`
	Profile                string       `json:"profile,omitempty"`
	Recurrence             string       `json:"recurrence,omitempty"`
	AppleCopyBaseline      string       `json:"appleCopyBaseline,omitempty"`
	AppleCopyRemoved       bool         `json:"appleCopyRemoved,omitempty"`
	AppleIdentity          string       `json:"appleIdentity,omitempty"`
	AppleContainer         string       `json:"appleContainer,omitempty"`
	AppleObserved          string       `json:"appleObserved,omitempty"`
	AppleIssue             string       `json:"appleIssue,omitempty"`
	AppleResolution        string       `json:"appleResolution,omitempty"`
	AppleBaseline          string       `json:"appleBaseline,omitempty"`
	AppleRecurringEvent    *bool        `json:"appleRecurringEvent,omitempty"`
	AppleFutureEvents      bool         `json:"appleFutureEvents,omitempty"`
	AppleCompletionOf      string       `json:"appleCompletionOf,omitempty"`
	AppleRecurringReminder *bool        `json:"appleRecurringReminder,omitempty"`
	AppleDeleteSeries      bool         `json:"appleDeleteSeries,omitempty"`
	AppleOriginalRemoved   bool         `json:"appleOriginalRemoved,omitempty"`
	AppleDeleteRequested   bool         `json:"appleDeleteRequested,omitempty"`
	AppleLink              string       `json:"appleLink,omitempty"`
	AppleApproved          bool         `json:"appleApproved,omitempty"`
	AppleTarget            string       `json:"appleTarget,omitempty"`
	Deleted                bool         `json:"deleted"`
	Purged                 bool         `json:"purged,omitempty"`
	Source                 string       `json:"source"`
	Model                  string       `json:"model"`
	Created                string       `json:"created"`
	Revision               int64        `json:"revision"`
}

func (r *Record) UnmarshalJSON(data []byte) error {
	type recordAlias Record
	var decoded recordAlias
	if err := json.Unmarshal(data, &decoded); err != nil {
		return err
	}
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(data, &fields); err != nil {
		return err
	}
	*r = Record(decoded)
	_, r.reminderSnoozePresent = fields["reminderSnoozedUntil"]
	return nil
}

// Preserve explicit clear through conflict storage and mutation receipts. Legacy omission remains omitted.
func (r Record) MarshalJSON() ([]byte,error) {
	type recordAlias Record
	if r.reminderSnoozePresent && r.ReminderSnoozedUntil == "" {
		return json.Marshal(struct { recordAlias; Clear string `json:"reminderSnoozedUntil"` }{recordAlias(r), ""})
	}
	return json.Marshal(recordAlias(r))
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
	mu                  sync.Mutex
	db                  *database
	tokens              []string
	tick                *tickConnector
	macWorkers          map[string]macWorker
	lastConflictCleanup string // max conflict sequence after a successful cleanup transaction
}

// conflictValue excludes server revisions and bridge bookkeeping, never user record content.
func conflictValue(r Record) Record {
	r.Revision = 0
	r.Created = ""
	r.reminderSnoozePresent = false
	// Older event clients omitted allDay; preserve that ambiguity.
	if r.AllDay != nil && !*r.AllDay && r.Kind != "event" {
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
	// A review, its pin and its explicit decision are actionable, not housekeeping.
	if r.AppleIssue == "" && r.AppleResolution == "" {
		r.AppleCopyBaseline = ""
		r.AppleIdentity, r.AppleContainer, r.AppleObserved, r.AppleBaseline = "", "", "", ""
	}
	// Keep user-facing link choices, recurrence scope, completion history, and delete intent meaningful.
	return r
}

func equivalentRecord(a, b Record) bool { return reflect.DeepEqual(conflictValue(a), conflictValue(b)) }

func conflictPairKey(c Conflict) string {
	// Direction matters: the submitted version and the server version are not interchangeable.
	return encode([2]Record{conflictValue(c.Local), conflictValue(c.Server)})
}

// Resolve semantically empty and duplicate conflicts in-place, preserving both submitted snapshots.
func (s *service) reconcileRedundantConflicts(conflictAfter, recordAfter string) error {
	// Reconsider all open versions of an affected record together, so a new
	// duplicate is compared to the older surviving version as well.
	rows, err := s.db.query(`WITH affected(id) AS (
		SELECT json_extract(payload, '$.local.id') FROM conflicts WHERE seq>CAST(? AS INTEGER)
		UNION SELECT id FROM records WHERE seq>CAST(? AS INTEGER)
	) SELECT c.payload, COALESCE(r.payload, '') FROM affected a
	JOIN conflicts c ON json_extract(c.payload, '$.local.id')=a.id
	LEFT JOIN records r ON r.id=a.id
	WHERE json_extract(c.payload, '$.resolved')=0 ORDER BY c.seq`, conflictAfter, recordAfter)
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
		// Also retire a conflict whose proposed content is already present on the server.
		alreadyApplied := false
		if row[1] != "" {
			current, err := decode[Record](row[1])
			if err != nil {
				return err
			}
			alreadyApplied = !current.Purged && equivalentRecord(c.Local, current)
		}
		if equivalentRecord(c.Local, c.Server) || alreadyApplied || seen[key] {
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

func validOriginalAlarmValue(v string, baseline bool) bool {
	if v == "v1:none" {
		return true
	}
	if baseline && (v == "" || v == "v1:unsupported" || v == "v1:inactive") {
		return true
	}
	if len(v) > 100 || !strings.HasPrefix(v, "v1:") {
		return false
	}
	_, err := time.Parse(time.RFC3339Nano, strings.TrimPrefix(v, "v1:"))
	return err == nil
}

func validRecord(r Record) bool {
    if r.StudyTimeZone != "" {
        if r.Kind != "task" || r.Source != projectStudySource || len(r.StudyTimeZone)>100 || r.StudyTimeZone == "Local" { return false }
        if _,err := time.LoadLocation(r.StudyTimeZone); err != nil { return false }
    }
    if r.ConversionIntent != "" {
        parts := strings.Split(r.ConversionIntent, ":")
        if len(parts) != 3 || parts[0] != "v1" || !((parts[1] == "task" && r.Kind == "event") || (parts[1] == "event" && r.Kind == "task")) { return false }
        if revision, err := strconv.ParseInt(parts[2], 10, 64); err != nil || revision <= 0 { return false }
    }
    if r.AppleAlarmReview != nil {
        if r.Kind != "task" || len(*r.AppleAlarmReview) > 512 { return false }
        if *r.AppleAlarmReview != "" {
            parts := strings.Split(*r.AppleAlarmReview, "|")
            if len(parts) != 6 || parts[0] != "v1" || !validOriginalAlarmValue(parts[1], true) || !validOriginalAlarmValue(parts[2], false) || !validOriginalAlarmValue(parts[3], false) || !idPattern.MatchString(parts[4]) || (parts[5] != "" && parts[5] != "apple" && parts[5] != "dayos") { return false }
        }
    }
	if r.AppleAlarmBaseline != nil {
		v := *r.AppleAlarmBaseline
		if r.Kind != "task" || len(v)>100 { return false }
		if v != "" && v != "v1:none" && v != "v1:unsupported" && v != "v1:inactive" {
			if !strings.HasPrefix(v,"v1:") { return false }
			if _,err:=time.Parse(time.RFC3339Nano,strings.TrimPrefix(v,"v1:")); err!=nil { return false }
		}
	}
	if r.AppleAlarmIssue != nil && (r.Kind != "task" || len(*r.AppleAlarmIssue)>2000) { return false }
	if r.ReminderSnoozedUntil != "" {
		if r.Kind != "task" || len(r.ReminderSnoozedUntil) > 100 {
			return false
		}
		if _, err := time.Parse(time.RFC3339Nano, r.ReminderSnoozedUntil); err != nil {
			return false
		}
	}
	if r.ProjectPlan != nil && (r.Kind != "project" || !r.ProjectPlan.valid(r.Due)) {
		return false
	}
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
// Deliberately narrow: no linked, generated, recurring, completed, or child records.
func convertibleRecord(r Record) bool {
    return (r.Kind == "task" || r.Kind == "event") && (r.Source == "Manual" || r.Source == "Web") && r.Model == "" && !r.Done && !r.Deleted && !r.Purged && r.CompletedAt == "" && r.Parent == "" && r.Recurrence == "" && !r.AppleApproved && r.AppleLink == "" && r.AppleIdentity == "" && r.AppleContainer == "" && r.AppleBaseline == "" && r.AppleCopyBaseline == "" && r.AppleObserved == "" && r.AppleIssue == "" && r.AppleResolution == "" && r.AppleAlarmBaseline == nil && r.AppleAlarmIssue == nil && r.AppleAlarmReview == nil && r.AppleRecurringEvent == nil && r.AppleRecurringReminder == nil && r.AppleCompletionOf == "" && !r.AppleFutureEvents && !r.AppleDeleteRequested && !r.AppleDeleteSeries && !r.AppleOriginalRemoved && !r.AppleCopyRemoved && !r.CalendarOverride
}
func (s *service) validateConversion(old, next Record) error {
    if old.Revision <= 0 || !convertibleRecord(old) || !convertibleRecord(next) || old.Kind == next.Kind || next.ConversionIntent != "v1:"+old.Kind+":"+strconv.FormatInt(old.Revision,10) || next.Revision != old.Revision || old.Source != next.Source || old.Title != next.Title || old.Body != next.Body || old.Project != next.Project || old.Profile != next.Profile || old.Created != next.Created || next.AppleTarget != "" { return errKindChange }
    rows, err := s.db.query(`SELECT id FROM records WHERE json_extract(payload,'$.parent')=? LIMIT 1`, old.ID)
    if err != nil { return err }; if len(rows) != 0 { return errKindChange }
    if next.Kind == "event" && (next.Due != "" || next.EstimatedMinutes != 0 || next.Priority != "" || next.ReminderSnoozedUntil != "" || !next.reminderSnoozePresent) { return errKindChange }
    if next.Kind == "event" || next.Start != "" || next.End != "" {
        a, ae := time.Parse(time.RFC3339Nano,next.Start); b, be := time.Parse(time.RFC3339Nano,next.End)
        if next.Kind == "event" && next.AllDay != nil && *next.AllDay { a,ae=time.Parse("2006-01-02",next.Start);b,be=time.Parse("2006-01-02",next.End) }
        if ae != nil || be != nil || !b.After(a) { return errKindChange }
    }
    return nil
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
	if old.Kind != "" && old.Kind != r.Kind {
        if err := s.validateConversion(old,r); err != nil { return r,err }
        r.ConversionIntent = "" // receipt retains request; canonical record does not retain intent
    } else if r.ConversionIntent != "" { return r,errKindChange }
    // Existing approved study tasks may be completed/deleted, but cannot evade booking
    // validation by changing their source or project. Recheck changed live intervals.
    if old.Source == projectStudySource && (r.Source != old.Source || r.Kind != old.Kind || r.Project != old.Project) { return r,errStudyBooking }
    if r.StudyTimeZone == "" { r.StudyTimeZone = old.StudyTimeZone }
    if old.StudyTimeZone != "" && r.StudyTimeZone != old.StudyTimeZone { return r,errStudyBooking }
    if r.Source == projectStudySource && old.Kind == "" && (r.Done || r.Deleted) { return r,errStudyBooking }
    if r.Source == projectStudySource && !r.Done && !r.Deleted && (old.Kind == "" || old.Source != r.Source || old.Done || old.Deleted || old.Start != r.Start || old.End != r.End || old.Due != r.Due || old.EstimatedMinutes != r.EstimatedMinutes || old.StudyTimeZone != r.StudyTimeZone) {
        if err := s.validateStudyBooking(r); err != nil { return r,err }
    }
    if !r.reminderSnoozePresent {
        r.ReminderSnoozedUntil = old.ReminderSnoozedUntil
    }
	r.reminderSnoozePresent = false
	// Older clients cannot express plan removal. An explicit disabled plan is required.
	if r.ProjectPlan == nil && r.Kind == "project" && old.ProjectPlan != nil {
		r.ProjectPlan = old.ProjectPlan
		r.Due = old.Due
	}
	if r.AppleAlarmBaseline == nil { r.AppleAlarmBaseline = old.AppleAlarmBaseline }
	if r.AppleAlarmIssue == nil { r.AppleAlarmIssue = old.AppleAlarmIssue }
	if r.AppleAlarmReview == nil { r.AppleAlarmReview = old.AppleAlarmReview }
	if !preserveProjectSettings(r.ProjectPlan, old.ProjectPlan) { return r, errLegacyWorkload }
    if !validRecord(r) { return r, errMergedRecord }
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
	if r.Kind == "task" && r.Done != old.Done {
		if r.Done && r.AppleAlarmBaseline != nil { inactive := "v1:inactive"; r.AppleAlarmBaseline = &inactive }
		if until, err := time.Parse(time.RFC3339Nano,r.ReminderSnoozedUntil); r.Done || (err == nil && !until.After(time.Now())) { r.ReminderSnoozedUntil = "" }
	}
    if r.Kind == "task" && (r.Done || r.Deleted) {
        empty := ""
        if r.AppleAlarmReview != nil { r.AppleAlarmReview = &empty }
        if r.AppleAlarmIssue != nil { r.AppleAlarmIssue = &empty }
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
    if !validRecord(r) { return r,errMergedRecord }
	// Same-revision identical saves should not create a new feed revision.
	r.Revision = old.Revision
	old.reminderSnoozePresent = false
	if old.Kind != "" && reflect.DeepEqual(r, old) {
		return old, nil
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
				// Previously explicit empty was encoded as omitted. Keep already-attempted
				// clears replayable without changing their historical receipt.
				legacy := m
				legacy.Record.reminderSnoozePresent = false
				oldHash := sha256.Sum256([]byte(encode(legacy)))
				if !m.Record.reminderSnoozePresent || m.Record.ReminderSnoozedUntil != "" || r[0][1] != hex.EncodeToString(oldHash[:]) { return errDuplicateMutation }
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
            if old.Kind == "" || local.Kind == old.Kind {
            if local.StudyTimeZone == "" { local.StudyTimeZone = old.StudyTimeZone }
            if !local.reminderSnoozePresent {
				local.ReminderSnoozedUntil = old.ReminderSnoozedUntil
			}
			local.reminderSnoozePresent = true
			if local.AppleAlarmBaseline == nil { local.AppleAlarmBaseline = old.AppleAlarmBaseline }
			if local.AppleAlarmIssue == nil { local.AppleAlarmIssue = old.AppleAlarmIssue }
			if local.AppleAlarmReview == nil { local.AppleAlarmReview = old.AppleAlarmReview }
			if local.ProjectPlan == nil && local.Kind == "project" && old.ProjectPlan != nil {
				local.ProjectPlan = old.ProjectPlan
				local.Due = old.Due
			}
			if !preserveProjectSettings(local.ProjectPlan, old.ProjectPlan) { return errLegacyWorkload }
            if !validRecord(local) { return errMergedRecord }
			if local.Priority == "" && local.Kind == "task" && old.Kind == "task" {
				local.Priority = old.Priority
			}
            }
			if equivalentRecord(local, old) {
				res.Record = &old
			} else {
				c := Conflict{ID: m.ID, Local: local, Server: old}
				rows, err := s.db.query("SELECT payload FROM conflicts WHERE json_extract(payload, '$.resolved')=0 AND json_extract(payload, '$.local.id')=? ORDER BY seq", c.Local.ID)
				if err != nil {
					return err
				}
				for _, row := range rows {
					known, err := decode[Conflict](row[0])
					if err != nil {
						return err
					}
					if !known.Resolved && conflictPairKey(known) == conflictPairKey(c) {
						// Keep original evidence. A stale choice will still be revalidated.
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

var errLegacyWorkload = errors.New("workload metadata needs review")
var errMergedRecord = errors.New("merged record is invalid; review current data")
var errKindChange = errors.New("type conversion is stale, unsupported or needs explicit review")
var errStudyBooking = errors.New("study booking overlaps a commitment or is invalid")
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
            if c.Local.ConversionIntent != "" || (current.Kind != "" && c.Local.Kind != current.Kind) { return errKindChange }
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
	// A cheap indexed watermark avoids decoding all conflicts on every poll/page.
	// Include record changes: another device may have applied a previously proposed edit.
	watermark, e := s.db.query("SELECT COALESCE((SELECT MAX(seq) FROM conflicts),0), COALESCE((SELECT MAX(seq) FROM records),0)")
	if e != nil {
		return p, e
	}
	key := strings.Join(watermark[0], ":")
	if key != s.lastConflictCleanup {
		conflictAfter, recordAfter := "0", "0"
		if oldConflict, oldRecord, ok := strings.Cut(s.lastConflictCleanup, ":"); ok {
			// A restored/replaced database can move a watermark backwards. Rescan on regression.
			oc, _ := strconv.ParseInt(oldConflict, 10, 64)
			or, _ := strconv.ParseInt(oldRecord, 10, 64)
			nc, _ := strconv.ParseInt(watermark[0][0], 10, 64)
			nr, _ := strconv.ParseInt(watermark[0][1], 10, 64)
			if nc >= oc && nr >= or {
				conflictAfter, recordAfter = oldConflict, oldRecord
			}
		}
		if e := s.transaction(func() error { return s.reconcileRedundantConflicts(conflictAfter, recordAfter) }); e != nil {
			return p, e
		}
		watermark, e = s.db.query("SELECT COALESCE((SELECT MAX(seq) FROM conflicts),0), COALESCE((SELECT MAX(seq) FROM records),0)")
		if e != nil {
			return p, e
		}
		s.lastConflictCleanup = strings.Join(watermark[0], ":")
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
