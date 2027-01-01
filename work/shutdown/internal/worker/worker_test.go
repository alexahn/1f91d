package worker

import (
	"context"
	"errors"
	"testing"
)

func TestRunFinishesClaimCommittedDuringShutdown(t *testing.T) {
	intake, stop := context.WithCancel(t.Context())
	defer stop()
	var claims, completed int
	err := Run(intake, t.Context(), func(context.Context) (Job, error) {
		claims++
		stop()
		return func(active context.Context) error {
			completed++
			return active.Err()
		}, nil
	})
	if err != nil || claims != 1 || completed != 1 {
		t.Fatalf("Run returned %v, claims = %d, completed = %d", err, claims, completed)
	}
}

func TestRunDoesNotDispatchAfterForcedCancellation(t *testing.T) {
	active, cancel := context.WithCancel(t.Context())
	defer cancel()
	err := Run(t.Context(), active, func(context.Context) (Job, error) {
		cancel()
		return func(context.Context) error {
			t.Fatal("started job after forced cancellation")
			return nil
		}, nil
	})
	if !errors.Is(err, context.Canceled) {
		t.Fatalf("Run returned %v, want cancellation", err)
	}
}
