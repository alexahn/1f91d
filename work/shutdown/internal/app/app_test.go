package app_test

import (
	"context"
	"errors"
	"net"
	"net/http"
	"testing"
	"testing/synctest"
	"time"

	"github.com/alexahn/1f91d/work/shutdown/internal/app"
	"github.com/alexahn/1f91d/work/shutdown/internal/worker"
)

func listen(t *testing.T) net.Listener {
	t.Helper()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	return listener
}

func request(t *testing.T, ctx context.Context, addr string) <-chan error {
	t.Helper()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, "http://"+addr, nil)
	if err != nil {
		t.Fatal(err)
	}
	result := make(chan error, 1)
	go func() {
		res, err := http.DefaultClient.Do(req)
		if err == nil {
			res.Body.Close()
			if res.StatusCode != http.StatusOK {
				err = errors.New(res.Status)
			}
		}
		result <- err
	}()
	return result
}

func TestRunDrainsHTTPAndWorkersBeforeClosingResources(t *testing.T) {
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	intake, stop := context.WithCancel(ctx)
	defer stop()
	listener := listen(t)
	httpStarted := make(chan struct{})
	jobStarted := make(chan struct{})
	polling := make(chan struct{})
	pollStopped := make(chan struct{})
	releaseHTTP := make(chan struct{})
	releaseJob := make(chan struct{})
	var httpFinished, jobFinished, closed bool
	application := app.Application{
		ShutdownTimeout: 3 * time.Second,
		Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			close(httpStarted)
			select {
			case <-releaseHTTP:
				httpFinished = r.Context().Err() == nil
				w.WriteHeader(http.StatusOK)
			case <-r.Context().Done():
				t.Error("handler canceled during drain")
			}
		}),
		Workers: []worker.Claim{
			func(context.Context) (worker.Job, error) {
				return func(active context.Context) error {
					close(jobStarted)
					select {
					case <-releaseJob:
						jobFinished = true
						return active.Err()
					case <-active.Done():
						return active.Err()
					}
				}, nil
			},
			func(poll context.Context) (worker.Job, error) {
				close(polling)
				<-poll.Done()
				close(pollStopped)
				return nil, poll.Err()
			},
		},
		Close: func(drain context.Context) error {
			if !httpFinished || !jobFinished {
				t.Error("closed resources before active work finished")
			}
			closed = true
			return drain.Err()
		},
	}
	done := make(chan error, 1)
	go func() { done <- application.Run(intake, listener) }()
	response := request(t, ctx, listener.Addr().String())
	for _, started := range []chan struct{}{httpStarted, jobStarted, polling} {
		select {
		case <-started:
		case <-ctx.Done():
			t.Fatal("application failed to start")
		}
	}
	stop()
	select {
	case <-pollStopped:
	case <-ctx.Done():
		t.Fatal("polling continued during shutdown")
	}
	close(releaseHTTP)
	if err := <-response; err != nil {
		t.Fatal(err)
	}
	if err := <-request(t, ctx, listener.Addr().String()); err == nil {
		t.Error("accepted a new request during shutdown")
	}
	close(releaseJob)
	if err := <-done; err != nil || !closed {
		t.Fatalf("Run returned %v, resources closed = %v", err, closed)
	}
}

func TestRunForcesSlowHTTPConnectionClosed(t *testing.T) {
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	intake, stop := context.WithCancel(ctx)
	defer stop()
	listener := listen(t)
	canceled := make(chan struct{})
	application := app.Application{
		ShutdownTimeout: 20 * time.Millisecond,
		Handler: http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) {
			stop()
			<-r.Context().Done()
			close(canceled)
		}),
	}
	response := request(t, ctx, listener.Addr().String())
	if err := application.Run(intake, listener); !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("Run returned %v, want deadline error", err)
	}
	select {
	case <-canceled:
	case <-ctx.Done():
		t.Fatal("handler did not observe forced cancellation")
	}
	<-response
}

func TestRunBoundsUnresponsiveWorker(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		ctx, stop := context.WithCancel(t.Context())
		defer stop()
		release := make(chan struct{})
		defer close(release)
		var jobContext context.Context
		application := app.Application{
			ShutdownTimeout: time.Minute,
			Workers: []worker.Claim{func(context.Context) (worker.Job, error) {
				return func(active context.Context) error {
					jobContext = active
					stop()
					<-release
					return nil
				}, nil
			}},
			Close: func(context.Context) error {
				t.Error("closed resources under a running job")
				return nil
			},
		}
		if err := application.Run(ctx, nil); !errors.Is(err, context.DeadlineExceeded) {
			t.Fatalf("Run returned %v, want deadline error", err)
		}
		if jobContext.Err() == nil {
			t.Error("job context still live after deadline")
		}
	})
}

func TestRunReturnsFatalWorkerError(t *testing.T) {
	failure := errors.New("cannot claim work")
	application := app.Application{
		ShutdownTimeout: time.Second,
		Workers: []worker.Claim{func(context.Context) (worker.Job, error) {
			return nil, failure
		}},
	}
	if err := application.Run(t.Context(), nil); !errors.Is(err, failure) {
		t.Fatalf("Run returned %v, want %v", err, failure)
	}
}

func TestRunBoundsCleanup(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		ctx, stop := context.WithCancel(t.Context())
		defer stop()
		release := make(chan struct{})
		defer close(release)
		application := app.Application{
			ShutdownTimeout: time.Minute,
			Workers: []worker.Claim{func(context.Context) (worker.Job, error) {
				return func(context.Context) error {
					stop()
					return nil
				}, nil
			}},
			Close: func(context.Context) error {
				<-release
				return nil
			},
		}
		if err := application.Run(ctx, nil); !errors.Is(err, context.DeadlineExceeded) {
			t.Fatalf("Run returned %v, want deadline error", err)
		}
	})
}
