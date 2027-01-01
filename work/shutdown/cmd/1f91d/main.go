// Command 1f91d serves the API and runs configured workers.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/alexahn/1f91d/work/shutdown/internal/app"
)

func main() {
	if err := run(os.Args[1:]); err != nil {
		slog.Error("service stopped", "error", err)
		os.Exit(1)
	}
}

func run(args []string) error {
	if len(args) == 0 || args[0] != "serve" {
		return errors.New("usage: 1f91d serve [-listen address] [-shutdown-timeout duration]")
	}
	flags := flag.NewFlagSet("serve", flag.ContinueOnError)
	addr := flags.String("listen", ":8080", "HTTP listen address")
	timeout := flags.Duration("shutdown-timeout", 25*time.Second, "total time to drain HTTP and workers")
	if err := flags.Parse(args[1:]); err != nil {
		return err
	}
	if flags.NArg() != 0 || *timeout <= 0 {
		return errors.New("expected a positive shutdown timeout and no positional arguments")
	}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /readyz", func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
	})
	listener, err := net.Listen("tcp", *addr)
	if err != nil {
		return fmt.Errorf("listen: %w", err)
	}
	return serve(app.Application{Handler: mux, ShutdownTimeout: *timeout}, listener)
}

func serve(application app.Application, listener net.Listener) error {
	signals := make(chan os.Signal, 1)
	signal.Notify(signals, os.Interrupt, syscall.SIGTERM)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	done := make(chan error, 1)
	go func() { done <- application.Run(ctx, listener) }()
	select {
	case err := <-done:
		signal.Stop(signals)
		return err
	case sig := <-signals:
		// Restore default handling so another signal can force process exit.
		signal.Stop(signals)
		cancel()
		slog.Info("draining HTTP and workers", "signal", sig, "timeout", application.ShutdownTimeout)
		return <-done
	}
}
