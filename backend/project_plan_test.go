package main

import ("testing"; "strconv"; "time")

func TestProjectPlanSyncAndLegacyProtection(t *testing.T) {
	s := testService(t)
	p := &ProjectPlan{Enabled: true, ExtraMinutes: 30, SpeedPercent: 100, StudyDays: 5, Items: []ProjectWorkItem{{Section: "A", Title: "Lesson", Count: 2, Completed: 1, Minutes: 60}}}
	record := Record{ID: "course", Kind: "project", Title: "Study", Due: "2026-12-07", ProjectPlan: p}
	if !validRecord(record) {
		t.Fatal("valid plan rejected")
	}
	first := submit(t, s, Mutation{ID: "course-create", Record: record}).Record
	if first.ProjectPlan == nil || first.ProjectPlan.Items[0].Completed != 1 {
		t.Fatal(first)
	}
	legacy := *first
	legacy.ProjectPlan = nil
	legacy.Due = ""
	legacy.Title = "Renamed"
	second := submit(t, s, Mutation{ID: "course-legacy", Base: first.Revision, Record: legacy}).Record
	if second.ProjectPlan == nil || second.Due != record.Due {
		t.Fatal("legacy edit erased plan")
	}
	edit := *second
	changed := *second.ProjectPlan
	changed.Items = append([]ProjectWorkItem{}, changed.Items...)
	changed.Items[0].Completed = 2
	edit.ProjectPlan = &changed
	third := submit(t, s, Mutation{ID: "course-progress", Base: second.Revision, Record: edit}).Record
	if third.ProjectPlan.Items[0].Completed != 2 {
		t.Fatal(third)
	}
	conflict := submit(t, s, Mutation{ID: "course-stale", Base: second.Revision, Record: *second}).Conflict
	if conflict == nil || conflict.Local.ProjectPlan.Items[0].Completed != 1 || conflict.Server.ProjectPlan.Items[0].Completed != 2 {
		t.Fatal("plan conflict lost evidence")
	}
	legacy.Title = "Older offline title"
	c := submit(t, s, Mutation{ID: "course-older", Base: first.Revision, Record: legacy}).Conflict
	if c == nil || c.Local.ProjectPlan.Items[0].Completed != 2 {
		t.Fatal("older edit lost plan")
	}
}
func TestProjectPlanValidation(t *testing.T) {
	p := ProjectPlan{Enabled: true, ExtraMinutes: 30, SpeedPercent: 100, StudyDays: 5, Items: []ProjectWorkItem{{Title: "Lesson", Count: 1, Minutes: 5}}}
	r := Record{ID: "course", Kind: "project", Title: "Course", ProjectPlan: &p}
	if !validRecord(r) {
		t.Fatal("valid")
	}
	r.Due = "2026-02-30"
	if validRecord(r) {
		t.Fatal("invalid date")
	}
	r.Due = ""
	r.Kind = "task"
	if validRecord(r) {
		t.Fatal("plan on task")
	}
	r.Kind = "project"
	p.Items[0].Completed = 2
	if validRecord(r) {
		t.Fatal("invalid completion")
	}
	p.Items[0].Completed = 0
	p.Items[0].Minutes = -1
	if validRecord(r) {
		t.Fatal("negative minutes")
	}
	p.Items[0].Minutes = 5
	p.Items[0].CompletedMinutes = new(int)
	*p.Items[0].CompletedMinutes = 1
	if validRecord(r) {
		t.Fatal("invalid credited runtime")
	}
}

func TestCustomProjectAvailabilityLegacyProtection(t *testing.T) {
	s := testService(t)
	mask, capacity := 37, 60
	p := &ProjectPlan{Enabled: true, ExtraMinutes: 30, SpeedPercent: 100, StudyDays: 3, WeekdayMask: &mask, DailyCapacity: &capacity, Items: []ProjectWorkItem{}}
	r := Record{ID: "availability", Kind: "project", Title: "Course", ProjectPlan: p}
	if !validRecord(r) {
		t.Fatal("valid custom availability rejected")
	}
	first := submit(t, s, Mutation{ID: "availability-create", Record: r}).Record
	legacy := *first
	copyPlan := *legacy.ProjectPlan
	legacy.ProjectPlan = &copyPlan
	copyPlan.WeekdayMask = nil
	copyPlan.DailyCapacity = nil
	copyPlan.StudyDays = 5
	second := submit(t, s, Mutation{ID: "availability-legacy", Base: first.Revision, Record: legacy}).Record
	if second.ProjectPlan.WeekdayMask == nil || *second.ProjectPlan.WeekdayMask != 37 || *second.ProjectPlan.DailyCapacity != 60 || second.ProjectPlan.StudyDays != 3 {
		t.Fatal("legacy settings lost")
	}
	reset := *second
	resetPlan := *second.ProjectPlan
	reset.ProjectPlan = &resetPlan
	defaultMask, zero := 31, 0
	resetPlan.WeekdayMask = &defaultMask
	resetPlan.DailyCapacity = &zero
	resetPlan.StudyDays = 5
	third := submit(t, s, Mutation{ID: "availability-reset", Base: second.Revision, Record: reset}).Record
	if *third.ProjectPlan.WeekdayMask != 31 || *third.ProjectPlan.DailyCapacity != 0 {
		t.Fatal("explicit reset failed")
	}
	bad := 128
	resetPlan.WeekdayMask = &bad
	if validRecord(reset) {
		t.Fatal("invalid mask accepted")
	}
}

func TestStudyHistoryCompatibilityAndBooking(t *testing.T) {
	s := testService(t)
	history := []ProjectStudyEntry{{Date: "2026-12-02", Actual: 60, Earned: 45}}
	p := &ProjectPlan{Enabled: true, SpeedPercent: 100, StudyDays: 5, Items: []ProjectWorkItem{{Title: "Course", Count: 1, Minutes: 180}}, History: &history}
	r := Record{ID: "study-course", Kind: "project", Title: "Course", Due: "2026-12-07", ProjectPlan: p}
	first := submit(t, s, Mutation{ID: "study-create", Record: r}).Record
	legacy := *first
	copyPlan := *first.ProjectPlan
	copyPlan.History = nil
	legacy.ProjectPlan = &copyPlan
	second := submit(t, s, Mutation{ID: "study-legacy", Record: legacy, Base: first.Revision}).Record
	if second.ProjectPlan.History == nil || len(*second.ProjectPlan.History) != 1 {
		t.Fatal("history erased")
	}
	invalid := []ProjectStudyEntry{{Date: "2026-12-02", Actual: 60, Earned: 45}, {Date: "2026-12-02", Actual: 60, Earned: 45}}
	copyPlan.History = &invalid
	if validRecord(legacy) {
		t.Fatal("duplicate history date accepted")
	}
	empty := []ProjectStudyEntry{}
	copyPlan.History = &empty
	reset := submit(t, s, Mutation{ID: "study-reset", Record: legacy, Base: second.Revision}).Record
	if reset.ProjectPlan.History == nil || len(*reset.ProjectPlan.History) != 0 {
		t.Fatal("explicit history reset lost")
	}
	book := Record{ID: "book-first", Kind: "task", Title: "Study", Project: r.ID, Source: projectStudySource, Due: "2026-12-03", Start: "2026-12-03T14:00:00Z", End: "2026-12-03T15:00:00Z", EstimatedMinutes: 60}
	result := submit(t, s, Mutation{ID: "book-create", Record: book})
	if result.Record == nil {
		t.Fatal("booking missing")
	}
	replay, err := s.mutate(Mutation{ID: "book-create", Record: book}, "")
	if err != nil || replay.Record == nil || replay.Record.Revision != result.Record.Revision {
		t.Fatal("booking receipt not idempotent", err)
	}
	book.ID = "book-overlap"
	book.Start = "2026-12-03T14:30:00Z"
	book.End = "2026-12-03T15:30:00Z"
	if _, err := s.mutate(Mutation{ID: "book-collision", Record: book}, ""); err != errStudyBooking {
		t.Fatal("overlapping booking accepted", err)
	}
	book.ID = "book-next"
	book.Start = "2026-12-03T15:00:00Z"
	book.End = "2026-12-03T16:00:00Z"
	if _, err := s.mutate(Mutation{ID: "book-adjacent", Record: book}, ""); err != nil {
		t.Fatal("adjacent booking rejected", err)
	}
	allDay := true
	submit(t, s, Mutation{ID: "all-day-create", Record: Record{ID: "all-day", Kind: "event", Title: "Away", Start: "2026-12-04", End: "2026-12-05", AllDay: &allDay}})
	book.ID = "book-all-day"
	book.Due = "2026-12-04"
	book.Start = "2026-12-04T15:00:00Z"
	book.End = "2026-12-04T16:00:00Z"
	if _, err := s.mutate(Mutation{ID: "book-all-day-op", Record: book}, ""); err != errStudyBooking {
		t.Fatal("all-day collision accepted", err)
	}
}

func TestExplicitTypeConversionAndLegacyKindRejection(t *testing.T) {
    s := testService(t)
    original := Record{ID:"convert-me", Kind:"task", Title:"Exercise", Source:"Manual", Due:"2026-12-04", ReminderSnoozedUntil:"2026-12-04T17:00:00Z"}
    first := submit(t,s,Mutation{ID:"convert-create",Record:original}).Record
    next := *first; next.Kind="event"; next.Due=""; next.Start="2026-12-04T15:00:00Z"; next.End="2026-12-04T16:00:00Z"; next.ReminderSnoozedUntil=""; next.reminderSnoozePresent=true
    if _,e:=s.mutate(Mutation{ID:"convert-implicit",Base:first.Revision,Record:next},"");e!=errKindChange { t.Fatal("implicit type change was accepted",e) }
    next.ConversionIntent="v1:task:"+strconv.FormatInt(first.Revision,10)
    op:=Mutation{ID:"convert-explicit",Base:first.Revision,Record:next}
    saved,e:=s.mutate(op,"");if e!=nil||saved.Record==nil||saved.Record.Kind!="event"||saved.Record.ConversionIntent!=""||saved.Record.ReminderSnoozedUntil!="" {t.Fatal("explicit conversion failed",e)}
    replay,e:=s.mutate(op,"");if e!=nil||replay.Record==nil||replay.Record.Revision!=saved.Record.Revision {t.Fatal("conversion receipt not replayable",e)}
    stale,e:=s.mutate(Mutation{ID:"convert-stale",Base:first.Revision,Record:*first},"");if e!=nil||stale.Conflict==nil {t.Fatal("stale task was not preserved for review",e)}
}

// Source-only regression fixture (not executed in the handoff session).
func TestStudyBookingCivilDayDSTAndCapacity(t *testing.T) {
	if _, err := time.LoadLocation("America/New_York"); err != nil { t.Skip("tzdata unavailable") }
	s := testService(t)
	capacity := 60
	p := &ProjectPlan{Enabled: true, SpeedPercent: 100, StudyDays: 7, Items: []ProjectWorkItem{{Title: "Course", Count: 1, Minutes: 3000}}}
	submit(t, s, Mutation{ID: "dst-project", Record: Record{ID: "dst-project", Kind: "project", Title: "Course", Due: "2026-11-30", ProjectPlan: p}})
	// 2026-11-01 is 25 hours long in New York; a whole civil day must be accepted.
	day := Record{ID: "dst-long", Kind: "task", Title: "Study", Project: "dst-project", Source: projectStudySource, StudyTimeZone: "America/New_York", Due: "2026-11-01", Start: "2026-11-01T04:00:00Z", End: "2026-11-02T05:00:00Z", EstimatedMinutes: 1500}
	submit(t, s, Mutation{ID: "dst-long", Record: day})
	// A block crossing local midnight leaves the pinned civil day.
	cross := Record{ID: "dst-cross", Kind: "task", Title: "Study", Project: "dst-project", Source: projectStudySource, StudyTimeZone: "America/New_York", Due: "2026-11-02", Start: "2026-11-03T04:30:00Z", End: "2026-11-03T05:30:00Z", EstimatedMinutes: 60}
	if _, err := s.mutate(Mutation{ID: "dst-cross", Record: cross}, ""); err != errStudyBooking { t.Fatal("cross-midnight booking accepted", err) }
	// Daily capacity counts other same-day reservations for the project.
	plan := *p; plan.DailyCapacity = &capacity
	second := Record{ID: "cap-project", Kind: "project", Title: "Capped", Due: "2026-11-30", ProjectPlan: &plan}
	submit(t, s, Mutation{ID: "cap-project", Record: second})
	first := Record{ID: "cap-first", Kind: "task", Title: "Study", Project: "cap-project", Source: projectStudySource, StudyTimeZone: "America/New_York", Due: "2026-11-03", Start: "2026-11-03T14:00:00Z", End: "2026-11-03T15:00:00Z", EstimatedMinutes: 60}
	booked := submit(t, s, Mutation{ID: "cap-first", Record: first}).Record
	over := first; over.ID = "cap-over"; over.Start = "2026-11-03T16:00:00Z"; over.End = "2026-11-03T16:30:00Z"; over.EstimatedMinutes = 30
	if _, err := s.mutate(Mutation{ID: "cap-over", Record: over}, ""); err != errStudyBooking { t.Fatal("capacity exceeded", err) }
	// Reopening a completed booking is revalidated against current commitments.
	done := *booked; done.Done = true
	closed := submit(t, s, Mutation{ID: "cap-done", Record: done, Base: booked.Revision}).Record
	submit(t, s, Mutation{ID: "cap-busy", Record: Record{ID: "cap-busy", Kind: "event", Title: "Meeting", Start: "2026-11-03T14:30:00Z", End: "2026-11-03T15:30:00Z"}})
	reopen := *closed; reopen.Done = false
	if _, err := s.mutate(Mutation{ID: "cap-reopen", Record: reopen, Base: closed.Revision}, ""); err != errStudyBooking { t.Fatal("reopened overlapping booking accepted", err) }
}
