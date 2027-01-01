// Package app coordinates the lifetime of HTTP requests and background workers.
package app

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/http"
	"time"

	"github.com/alexahn/1f91d/work/shutdown/internal/worker"
)

// Application runs one polling loop per worker. Close releases shared resources
// after HTTP and workers have drained. It must respect the remaining deadline.
type Application struct {
	Handler         http.Handler
	Workers         []worker.Claim
	ShutdownTimeout time.Duration
	Close           func(context.Context) error
}

// Run owns listener (nil for workers only). Cancel ctx to drain the application.
// A fatal service error also drains its peers. After the shared deadline Run
// cancels active work and returns an error even if a dependency refuses to stop.
func (a Application) Run(ctx context.Context, listener net.Listener) error {
	if a.ShutdownTimeout <= 0 || (listener == nil && len(a.Workers) == 0) ||
		(listener != nil && a.Handler == nil) {
		if listener != nil {
			listener.Close()
		}
		return errors.New("require a positive shutdown timeout and an HTTP handler or workers")
	}
	intake, stop := context.WithCancel(ctx)
	defer stop()
	active, cancel := context.WithCancel(context.WithoutCancel(ctx))
	defer cancel()

	// Each service reports exactly once, even if Run has already timed out.
	results := make(chan error, len(a.Workers)+1)
	services := len(a.Workers)
	var server *http.Server
	if listener != nil {
		services++
		server = &http.Server{
			ReadHeaderTimeout: 5 * time.Second,
			IdleTimeout:       time.Minute,
			BaseContext:       func(net.Listener) context.Context { return active },
			Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				// Existing connections can race listener shutdown.
				if intake.Err() != nil {
					http.Error(w, "shutting down", http.StatusServiceUnavailable)
					return
				}
				a.Handler.ServeHTTP(w, r)
			}),
		}
		go func() {
			err := server.Serve(listener)
			if errors.Is(err, http.ErrServerClosed) {
				err = nil
			}
			results <- err
		}()
	}
	for i, claim := range a.Workers {
		go func() {
			err := worker.Run(intake, active, claim)
			if err != nil {
				err = fmt.Errorf("worker %d: %w", i, err)
			}
			results <- err
		}()
	}

	var result error
	select {
	case <-intake.Done():
	case result = <-results:
		services--
		stop()
	}
	drain, release := context.WithTimeout(active, a.ShutdownTimeout)
	defer release()
	if server != nil {
		// Serve returns as soon as the listener closes. Shutdown waits for
		// handlers while workers finish their current jobs concurrently.
		err := server.Shutdown(drain)
		if errors.Is(err, context.DeadlineExceeded) {
			cancel()
			return errors.Join(result, err, server.Close())
		}
		result = errors.Join(result, err)
	}
	for range services {
		select {
		case err := <-results:
			result = errors.Join(result, err)
		case <-drain.Done():
			return errors.Join(result, drain.Err())
		}
	}
	if a.Close != nil && drain.Err() == nil {
		// Some resources (including database pools) lack a context-aware Close.
		go func() { results <- a.Close(drain) }()
		select {
		case err := <-results:
			result = errors.Join(result, err)
		case <-drain.Done():
		}
	}
	return errors.Join(result, drain.Err())
}
