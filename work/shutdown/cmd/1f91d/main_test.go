package main

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"syscall"
	"testing"
	"time"

	"github.com/alexahn/1f91d/work/shutdown/internal/app"
	"github.com/alexahn/1f91d/work/shutdown/internal/worker"
)

func TestServeSignals(t *testing.T) {
	if os.Getenv("TEST_1F91D_SIGNAL_CHILD") == "1" {
		// Use the actual signal entry point. The parent controls when the
		// committed job may finish, independently of the stop signal.
		application := app.Application{
			ShutdownTimeout: 30 * time.Second,
			Workers: []worker.Claim{func(poll context.Context) (worker.Job, error) {
				return func(active context.Context) error {
					fmt.Println("working")
					<-poll.Done()
					fmt.Println("draining")
					if _, err := os.Stdin.Read(make([]byte, 1)); err != nil {
						return err
					}
					return active.Err()
				}, nil
			}},
			Close: func(ctx context.Context) error {
				fmt.Println("closed")
				return ctx.Err()
			},
		}
		if err := serve(application, nil); err != nil {
			t.Fatal(err)
		}
		return
	}
	for _, tc := range []struct {
		name   string
		signal os.Signal
		force  bool
	}{
		{"interrupt", os.Interrupt, false},
		{"terminate", syscall.SIGTERM, false},
		{"second signal", os.Interrupt, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx, cancel := context.WithTimeout(t.Context(), 10*time.Second)
			defer cancel()
			cmd := exec.CommandContext(ctx, os.Args[0], "-test.run=^TestServeSignals$")
			cmd.Env = append(os.Environ(), "TEST_1F91D_SIGNAL_CHILD=1")
			cmd.Stderr = os.Stderr
			stdout, err := cmd.StdoutPipe()
			if err != nil {
				t.Fatal(err)
			}
			stdin, err := cmd.StdinPipe()
			if err != nil {
				t.Fatal(err)
			}
			if err := cmd.Start(); err != nil {
				t.Fatal(err)
			}
			defer func() {
				if cmd.ProcessState == nil {
					cancel()
					cmd.Wait()
				}
			}()
			lines := bufio.NewScanner(stdout)
			expect := func(want string) {
				t.Helper()
				if !lines.Scan() || lines.Text() != want {
					t.Fatalf("expected child to report %q, got %q (%v)", want, lines.Text(), lines.Err())
				}
			}
			expect("working")
			if err := cmd.Process.Signal(tc.signal); err != nil {
				t.Fatal(err)
			}
			expect("draining")
			if tc.force {
				if err := cmd.Process.Signal(syscall.SIGTERM); err != nil {
					t.Fatal(err)
				}
				err := cmd.Wait()
				exit, ok := errors.AsType[*exec.ExitError](err)
				if !ok || exit.Sys().(syscall.WaitStatus).Signal() != syscall.SIGTERM {
					t.Fatalf("second signal did not force exit: %v", err)
				}
				return
			}
			if _, err := stdin.Write([]byte{1}); err != nil {
				t.Fatal(err)
			}
			expect("closed")
			if err := cmd.Wait(); err != nil {
				t.Fatal(err)
			}
		})
	}
}
