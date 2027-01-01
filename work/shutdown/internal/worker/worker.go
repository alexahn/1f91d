// Package worker runs bounded, sequential claims against a durable work queue.
package worker

import (
	"context"
	"errors"
)

// Job finishes one committed claim, including lease renewal and recording the
// outcome. Handle retryable failures durably. A returned error stops the service.
type Job func(context.Context) error

// Claim waits for work using the supplied context for polling and acquisition.
// Return a Job only after committing its claim. A claim racing shutdown must
// either roll back or return its committed job for draining.
type Claim func(context.Context) (Job, error)

// Run stops polling when intake ends. Already claimed work has a separate
// lifetime so a signal does not interrupt a provider call or its result write.
func Run(intake, active context.Context, claim Claim) error {
	if claim == nil {
		return errors.New("missing worker claim function")
	}
	for intake.Err() == nil {
		job, err := claim(intake)
		if err != nil {
			if intake.Err() != nil && errors.Is(err, intake.Err()) {
				return nil
			}
			return err
		}
		if job == nil {
			return errors.New("worker claim returned no job")
		}
		if err := active.Err(); err != nil {
			return err
		}
		if err := job(active); err != nil {
			return err
		}
	}
	return nil
}
