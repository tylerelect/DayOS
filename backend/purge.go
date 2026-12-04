package main

import (
	"errors"
	"strconv"
	"time"
)

var (
	errPurged       = errors.New("record was permanently removed")
	errPurgeBlocked = errors.New("record still has linked data or conflicts")
	errPurgeStale   = errors.New("record revision changed")
)

func (s *service) isPurged(id string) (bool, error) {
	r, err := s.db.query("SELECT 1 FROM purged_ids WHERE id=?", id)
	return len(r) != 0, err
}

func redactedRecord(id, kind string, revision int64) Record {
	return Record{ID: id, Kind: kind, Deleted: true, Purged: true, Revision: revision}
}

func redactConflict(c *Conflict, id string) bool {
	changed := false
	if c.Local.ID == id {
		c.Local = redactedRecord(id, c.Local.Kind, c.Local.Revision)
		changed = true
	}
	if c.Server.ID == id {
		c.Server = redactedRecord(id, c.Server.Kind, c.Server.Revision)
		changed = true
	}
	return changed
}

func referencesCompletion(r Record, id string) bool { return r.AppleCompletionOf == id }

func (s *service) hasCompletionHistory(id string) (bool, error) {
	rows, err := s.db.query("SELECT payload FROM records UNION ALL SELECT payload FROM tick_shadow")
	if err != nil {
		return false, err
	}
	for _, row := range rows {
		r, err := decode[Record](row[0])
		if err != nil {
			return false, err
		}
		if referencesCompletion(r, id) {
			return true, nil
		}
	}
	rows, err = s.db.query("SELECT payload FROM conflicts")
	if err != nil {
		return false, err
	}
	for _, row := range rows {
		c, err := decode[Conflict](row[0])
		if err != nil {
			return false, err
		}
		if referencesCompletion(c.Local, id) || referencesCompletion(c.Server, id) {
			return true, nil
		}
	}
	rows, err = s.db.query("SELECT payload FROM receipts")
	if err != nil {
		return false, err
	}
	for _, row := range rows {
		res, err := decode[Result](row[0])
		if err != nil {
			return false, err
		}
		if (res.Record != nil && referencesCompletion(*res.Record, id)) ||
			(res.Conflict != nil && (referencesCompletion(res.Conflict.Local, id) || referencesCompletion(res.Conflict.Server, id))) {
			return true, nil
		}
	}
	return false, nil
}

func (s *service) scrubPurgePayloads(id string) error {
	rows, err := s.db.query("SELECT id,payload FROM conflicts")
	if err != nil {
		return err
	}
	conflicts := make([]Conflict, 0, len(rows))
	for _, row := range rows {
		c, err := decode[Conflict](row[1])
		if err != nil {
			return err
		}
		if (c.Local.ID == id || c.Server.ID == id) && !c.Resolved {
			return errPurgeBlocked
		}
		if redactConflict(&c, id) {
			conflicts = append(conflicts, c)
		}
	}
	for _, c := range conflicts {
		if err := s.saveConflict(c); err != nil {
			return err
		}
	}

	rows, err = s.db.query("SELECT id,payload FROM receipts")
	if err != nil {
		return err
	}
	for _, row := range rows {
		res, err := decode[Result](row[1])
		if err != nil {
			return err
		}
		changed := false
		if res.Record != nil && res.Record.ID == id {
			v := redactedRecord(id, res.Record.Kind, res.Record.Revision)
			res.Record = &v
			changed = true
		}
		if res.Conflict != nil && redactConflict(res.Conflict, id) {
			changed = true
		}
		if changed {
			if _, err = s.db.query("UPDATE receipts SET payload=? WHERE id=?", encode(res), row[0]); err != nil {
				return err
			}
		}
	}
	_, err = s.db.query("DELETE FROM tick_shadow WHERE id=?", id)
	return err
}

// purge requires a prior soft deletion and writes a redacted, sequenced tombstone.
func (s *service) purge(id string, expected int64, history string) (Result, error) {
	return s.purgeBefore(id, expected, history, "", false)
}

func (s *service) purgeBefore(id string, expected int64, history, before string, completed bool) (res Result, err error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	err = s.transaction(func() error {
		if err := s.checkHistory(history); err != nil {
			return err
		}
		rows, err := s.db.query("SELECT expected FROM purged_ids WHERE id=?", id)
		if err != nil {
			return err
		}
		if len(rows) > 0 {
			if rows[0][0] != strconv.FormatInt(expected, 10) {
				return errPurgeStale
			}
			v, err := s.record(id)
			if err != nil {
				return err
			}
			res.Record = &v
			return nil
		}
		old, err := s.record(id)
		if err != nil {
			return err
		}
		if old.Revision == 0 {
			return errMissing
		}
		if old.Revision != expected {
			return errPurgeStale
		}
		if before != "" {
			cutoff, e := time.Parse("2006-01-02", before)
			if e != nil || cutoff.After(time.Now()) {
				return errPurgeBlocked
			}
			stamp := old.Created
			if !old.Deleted {
				if !completed || old.Kind != "task" || !old.Done || old.Source == "DayOS milestone" || old.Recurrence != "" || old.AppleIdentity != "" || old.AppleLink != "" || old.AppleBaseline != "" || old.AppleCopyBaseline != "" || old.AppleApproved || old.AppleIssue != "" {
					return errPurgeBlocked
				}
				stamp = old.CompletedAt
			}
			if len(stamp) < 10 {
				return errPurgeBlocked
			}
			date, e := time.Parse("2006-01-02", stamp[:10])
			if e != nil || !date.Before(cutoff) {
				return errPurgeBlocked
			}
		} else if !old.Deleted || completed {
			return errPurgeBlocked
		}
		if id == "active-overview" || (before != "" && old.Kind == "setting") {
			return errPurgeBlocked
		}
		if referenced, err := s.hasCompletionHistory(id); err != nil {
			return err
		} else if referenced {
			return errPurgeBlocked
		}
		// A cleared AppleLink and request acknowledge copy removal; source identity still
		// needs explicit original-item removal acknowledgement.
		if old.AppleLink != "" || old.AppleCopyBaseline != "" || old.AppleDeleteRequested ||
			((old.AppleIdentity != "" || old.AppleBaseline != "" || old.AppleContainer != "") && !old.AppleOriginalRemoved) {
			return errPurgeBlocked
		}
		if err := s.scrubPurgePayloads(id); err != nil {
			return err
		}
		n, err := s.next()
		if err != nil {
			return err
		}
		v := redactedRecord(id, old.Kind, n)
		if _, err = s.db.query("INSERT INTO records(id,seq,payload) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET seq=excluded.seq,payload=excluded.payload", id, strconv.FormatInt(n, 10), encode(v)); err != nil {
			return err
		}
		if _, err = s.db.query("INSERT INTO purged_ids(id,expected,revision) VALUES(?,?,?)", id, strconv.FormatInt(expected, 10), strconv.FormatInt(n, 10)); err != nil {
			return err
		}
		res.Record = &v
		return nil
	})
	if err == nil {
		_, res.History, err = s.history()
	}
	return
}
