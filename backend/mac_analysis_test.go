package main

import (
	"errors"
	"testing"
	"time"
)

// Synthetic regression coverage; run locally before release.
func TestMacAnalysisLifecycle(t *testing.T) {
	s := testService(t)
	_, history, err := s.history()
	if err != nil {
		t.Fatal(err)
	}
	job := Record{ID: "mlx-request-one", Kind: "setting", Model: "MLX", Title: "Mac analysis request", Created: macTime(time.Now())}
	first := submit(t, s, Mutation{ID: "request-one", Record: job})
	if first.Record == nil || macState(*first.Record).Status != "queued" {
		t.Fatal(first)
	}
	job.ID = "mlx-request-two"
	second := submit(t, s, Mutation{ID: "request-two", Record: job})
	if second.Record == nil || macState(*second.Record).Status != "cancelled" {
		t.Fatal(second)
	}
	if _, err := s.macAction(macCommand{Action: "heartbeat", Worker: "mac-one", Capability: "ready"}, history); err != nil {
		t.Fatal(err)
	}
	claimed, err := s.macAction(macCommand{Action: "claim", ID: first.Record.ID, Worker: "mac-one"}, history)
	if err != nil || claimed.Record == nil {
		t.Fatal(claimed, err)
	}
	attempt := macState(*claimed.Record).Attempt
	if _, err := s.macAction(macCommand{Action: "claim", ID: first.Record.ID, Worker: "mac-one"}, history); !errors.Is(err, errMacState) {
		t.Fatal("duplicate claim", err)
	}
	if _, err := s.macAction(macCommand{Action: "cancel", ID: first.Record.ID}, history); err != nil {
		t.Fatal(err)
	}
	if _, err := s.macAction(macCommand{Action: "complete", ID: first.Record.ID, Worker: "mac-one", Attempt: attempt}, history); !errors.Is(err, errMacState) {
		t.Fatal("late result accepted", err)
	}
	retry := macCommand{Action: "retry", ID: first.Record.ID, Attempt: "mlx-request-retry"}
	a, err := s.macAction(retry, history)
	if err != nil || a.Record == nil || macState(*a.Record).Status != "queued" {
		t.Fatal(a, err)
	}
	b, err := s.macAction(retry, history)
	if err != nil || b.Record == nil || b.Record.ID != a.Record.ID || b.Record.Revision != a.Record.Revision {
		t.Fatal(b, err)
	}
}
