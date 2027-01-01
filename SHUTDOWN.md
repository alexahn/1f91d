# Graceful shutdown of the API and workers

The runnable example lives in [`work/shutdown/`](work/shutdown/) with its own [Go module](work/shutdown/go.mod). The [command](work/shutdown/cmd/1f91d/main.go) serves `GET /readyz`. The [application](work/shutdown/internal/app/app.go) can run an HTTP handler, [worker loops](work/shutdown/internal/worker/worker.go), or both. The example has no business routes, database connection or domain workers. The [crash recovery inventory](CRASH_RECOVERY.md) covers the business operations specified in [Architecture 5](ARCHITECTURE5.md).

## Run and stop

From the repository root, build the example and run the binary directly so it receives the signal.

```sh
mise exec -- go -C work/shutdown build -o /tmp/1f91d ./cmd/1f91d
/tmp/1f91d serve -listen 127.0.0.1:8080 -shutdown-timeout 25s
```

Check `curl -f http://127.0.0.1:8080/readyz` from another terminal. Press Ctrl-C or send `kill -TERM <pid>` to the server. The default address is `:8080`. Readiness currently checks HTTP admission only. When adding dependencies, validate their configuration and readiness before serving or claiming affected work.

| Event | Behavior |
| --- | --- |
| First `SIGINT` or `SIGTERM` | Stop intake, start one drain deadline and restore normal signal handling. Exit 0 on clean completion. |
| Programmatic cancellation of `Application.Run` | Same drain. Tests and embedded callers cancel the supplied context and wait for `Run` to return. Only the command handles OS signals. |
| Fatal listener, polling or job error | Stop intake and drain peers. Return the error. A cleanup error also makes the command exit nonzero. |
| Grace period expires | Cancel active contexts, force remaining HTTP connections closed and exit nonzero. A blocked driver or goroutine can outlive `Run` until process exit. Treat unfinished work as a crash. |
| Further interrupt or termination signal during signal-initiated drain | Normal OS handling can terminate the process immediately. |
| `SIGKILL`, host loss, unrecovered panic or forced restart | Assume no cleanup, final writes, lease release or log flush. Follow [restart procedure](CRASH_RECOVERY.md#restart-procedure). |

## Drain order

1. **Close admission.** Cancel the intake context. This wakes blocked polls, timers and claim queries. Requests racing shutdown on an existing connection get `503`, including probes and webhook deliveries, or lose the connection. The HTTP listener closes and idle connections are retired by [`Server.Shutdown`](https://pkg.go.dev/net/http#Server.Shutdown).
2. **Finish accepted work concurrently.** Request contexts still respect client disconnects. A process signal alone leaves them and the current jobs alive. A claim racing shutdown must roll back or return its already committed job to drain. A lost claim commit response needs recovery by durable ID. No worker polls again after observing cancellation.
3. **Finish durable writes.** Complete or roll back the command, inbox insert or job result. Retain lease renewal for active jobs until the result or safe handoff commits. Check ownership and generation even on shutdown. Keep subsequent work in PostgreSQL for another process. Never wait for the entire queue, blockchain finality or a future billing report.
4. **Join and close.** Wait for HTTP shutdown, the serving loop and every worker loop. Returning from `Serve` alone can leave handlers running. Use `Application.Close` to flush bounded telemetry, close remote clients and finally release the database pool. It runs once after a successful join, with the remaining time. Skip shared cleanup if active work outlives the deadline.
5. **Bound the whole sequence.** The default 25 seconds is shared by all stages. A fresh drain context avoids inheriting the canceled intake signal. At expiry there is no guaranteed time to record `unknown`. Recovery must also recognize expired `in_flight` rows. A canceled request may already have taken effect.

## Adding a worker

Register a `worker.Claim` in `Application.Workers` for each concurrent slot. A worker-only process passes a nil listener. A claim function waits for due work using its context, acquires one bounded unit and returns a `worker.Job`. The job receives the active context. Propagate it to lease renewal, external I/O and result writes. Give each remote call a shorter timeout that leaves time to record ambiguity. Stop and join any child goroutines and processes before returning.

- For remote work, commit the operation and lease before dispatch. Use the [durable operation protocol](CRASH_RECOVERY.md#durable-operation-protocol). A failed renewal blocks new external actions and stale writes. Do not unlock an unresolved payment for fresh dispatch during cleanup.
- For singleton polls, stop scheduling additional batches. Finish or checkpoint the current bounded batch. Relinquish leadership only under the current owner and generation after its work stops, or let the lease expire.
- For purely local work, return a job that runs the whole short transaction, including selection and locking. Never return a row lock from a committed claim to use later. See [round checks](ARCHITECTURE5.md#scheduling-round-checks).
- Persist retryable outcomes and backoff before returning success to the loop. A returned error signals a service failure. Keep sensitive payloads and raw provider errors out of returned process errors.
- The server currently uses ordinary HTTP. If adding hijacked connections or independent streams, explicitly stop and join them before closing shared dependencies. HTTP shutdown alone cannot account for them.

## Deployment and verification

Run the binary as the container entry point or configure the supervisor to forward signals and wait. Give the application less time than the platform's termination allowance. The [Fly example](DEPLOYMENT.md#3-example-deployment-configuration) allows 30 seconds for the 25-second drain. [Fly describes this allowance as best effort](https://docs.fly.io/reference/configuration#kill_timeout-option). Keep signers and BitGo Express available to draining clients where possible. Treat a disappearing dependency as a possible lost response.

Run the example's tests from the repository root.

```sh
mise exec -- go -C work/shutdown test -race -count=1 ./...
```

- The [signal tests](work/shutdown/cmd/1f91d/main_test.go) use an isolated process for interrupts, termination and a second signal.
- The [application tests](work/shutdown/internal/app/app_test.go) hold an HTTP request and a job across cancellation, check idle polling and cleanup order, and exercise deadlines and service failures.
- The [worker tests](work/shutdown/internal/worker/worker_test.go) check claims that commit during shutdown and prevent dispatch after forced cancellation.

Before enabling each integration, run the separate [crash injection cases](CRASH_RECOVERY.md#crash-injection-tests) against persistent fixtures.
