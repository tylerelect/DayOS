package main

import (
	"math/bits"
	"strings"
	"time"
)

// Rows are either exact individual items or aggregate curriculum sections.
// A nil CompletedMinutes means that the completed runtime is estimated by count.
type ProjectWorkItem struct {
	Section          string `json:"section"`
	Title            string `json:"title"`
	Count            int    `json:"count"`
	Completed        int    `json:"completed"`
	Minutes          int    `json:"minutes"`
	CompletedMinutes *int   `json:"completedMinutes,omitempty"`
}
type ProjectStudyEntry struct {
	Date   string `json:"date"`
	Actual int    `json:"actual"`
	Earned int    `json:"earned"`
}
type ProjectPlan struct {
	History        *[]ProjectStudyEntry `json:"history,omitempty"`
	Enabled        bool                 `json:"enabled"`
	ExtraMinutes   int                  `json:"extraMinutes"`
	ExtraPerLesson bool                 `json:"extraPerLesson"`
	SpeedPercent   int                  `json:"speedPercent"`
	StudyDays      int                  `json:"studyDays"`
	WeekdayMask    *int                 `json:"weekdayMask,omitempty"`
	DailyCapacity  *int                 `json:"dailyCapacity,omitempty"`
	Items          []ProjectWorkItem    `json:"items"`
}

func (p ProjectPlan) valid(due string) bool {
	if due != "" {
		if _, err := time.Parse("2006-01-02", due); err != nil {
			return false
		}
	}
	if p.ExtraMinutes < 0 || p.ExtraMinutes > 1440 || p.SpeedPercent < 50 || p.SpeedPercent > 300 || p.StudyDays < 1 || p.StudyDays > 7 || len(p.Items) > 500 || p.Items == nil {
		return false
	}
	if p.WeekdayMask != nil && (*p.WeekdayMask < 1 || *p.WeekdayMask > 127 || bits.OnesCount(uint(*p.WeekdayMask)) != p.StudyDays) {
		return false
	}
	if p.DailyCapacity != nil && (*p.DailyCapacity < 0 || *p.DailyCapacity > 1440) {
		return false
	}
	if p.History != nil {
		if len(*p.History) > 2000 {
			return false
		}
		seen := map[string]bool{}
		for _, e := range *p.History {
			if _, err := time.Parse("2006-01-02", e.Date); err != nil || strings.HasPrefix(e.Date, "0000") || seen[e.Date] || e.Actual < 1 || e.Actual > 1440 || e.Earned < 0 || e.Earned > 525600 {
				return false
			}
			seen[e.Date] = true
		}
	}
	units, minutes := 0, 0
	for _, row := range p.Items {
		if strings.TrimSpace(row.Title) == "" || len(row.Title) > 500 || len(row.Section) > 500 || strings.ContainsAny(row.Title+row.Section, "\t\r\n") || row.Count < 1 || row.Count > 10000 || row.Completed < 0 || row.Completed > row.Count || row.Minutes < 0 || row.Minutes > 525600 {
			return false
		}
		if row.CompletedMinutes != nil && (*row.CompletedMinutes < 0 || *row.CompletedMinutes > row.Minutes || (row.Completed == 0 && *row.CompletedMinutes != 0) || (row.Completed == row.Count && *row.CompletedMinutes != row.Minutes)) {
			return false
		}
		units += row.Count
		minutes += row.Minutes
		if units > 100000 || minutes > 525600 {
			return false
		}
	}
	return true
}

// Plan-aware older clients omit optional fields. Preserve current settings; an explicit
// mask (including the default first-N mask) or capacity zero resets them intentionally.
func preserveProjectSettings(incoming, old *ProjectPlan) {
	if incoming == nil || old == nil {
		return
	}
	if incoming.WeekdayMask == nil && old.WeekdayMask != nil {
		incoming.WeekdayMask = old.WeekdayMask
		incoming.StudyDays = old.StudyDays
	}
	if incoming.History == nil {
		incoming.History = old.History
	}
	if incoming.DailyCapacity == nil {
		incoming.DailyCapacity = old.DailyCapacity
	}
}

const projectStudySource = "DayOS project study"

// Called only for creation, under the mutation transaction and service lock.
// The client checks local-day/all-day commitments; the server rechecks timed records
// so two concurrent study bookings cannot reserve the same interval unnoticed.
func (s *service) validateStudyBooking(r Record) error {
	if r.Kind != "task" || r.Deleted || r.Done || r.Project == "" {
		return errStudyBooking
	}
	a, ae := time.Parse(time.RFC3339Nano, r.Start)
	b, be := time.Parse(time.RFC3339Nano, r.End)
	if ae != nil || be != nil || !b.After(a) || b.Sub(a) > 24*time.Hour || r.EstimatedMinutes != int(b.Sub(a)/time.Minute) || r.EstimatedMinutes < 1 {
		return errStudyBooking
	}
	p, err := s.record(r.Project)
	if err != nil {
		return err
	}
	if p.Kind != "project" || p.Deleted || p.Purged || p.ProjectPlan == nil || !p.ProjectPlan.Enabled || (p.Due != "" && r.Due > p.Due) {
		return errStudyBooking
	}
	if _, err := time.Parse("2006-01-02", r.Due); err != nil {
		return errStudyBooking
	}
	rows, err := s.db.query(`SELECT payload FROM records WHERE json_extract(payload,'$.kind') IN ('task','event') AND COALESCE(json_extract(payload,'$.deleted'),0)=0 AND COALESCE(json_extract(payload,'$.done'),0)=0 AND COALESCE(json_extract(payload,'$.start'),'')<>''`)
	if err != nil {
		return err
	}
	for _, row := range rows {
		item, err := decode[Record](row[0])
		if err != nil {
			return err
		}
		if item.Purged || item.ID == r.ID {
			continue
		}
		// Explicit civil-date all-day records use an exclusive end. The study
		// task's due is the chosen local calendar date; avoid UTC shifting it.
		if item.Kind == "event" && len(item.Start) == 10 && len(item.End) == 10 && (item.AllDay == nil || *item.AllDay) {
			if item.Start <= r.Due && r.Due < item.End {
				return errStudyBooking
			}
			continue
		}
		start, err := time.Parse(time.RFC3339Nano, item.Start)
		if err != nil {
			continue
		}
		end, err := time.Parse(time.RFC3339Nano, item.End)
		if err != nil {
			minutes := item.EstimatedMinutes
			if minutes < 1 {
				minutes = 60
			}
			end = start.Add(time.Duration(minutes) * time.Minute)
		}
		if start.Before(b) && end.After(a) {
			return errStudyBooking
		}
	}
	return nil
}
