# 1F91D · Integration and end-to-end testing for workers and payment lifecycles

I think we can make end-to-end payment tests surprisingly easy to write,
provided we design our workers with testability in mind from the beginning.

The key architectural decision is to **separate worker execution from worker
scheduling**.

This would allow us to execute the same workers in production and testing
while giving our tests precise control over when each worker runs.

## 1. What I would like our tests to look like

Imagine being able to write the following integration test.

```go
func TestRoundSettlement(t *testing.T) {
	env := testutil.NewEnvironment(t)

	alice := env.NewContributor()
	bob := env.NewContributor()
	judge := env.NewJudge()

	round := env.CreateMatchedRound(alice, bob, judge)

	env.AssertRoundState(round, "PROVISIONING")

	// Provision the wallet and resolve payment instructions.
	env.SubmitPaymentPreferences(round, alice, bob)
	env.RunProvisioningWorker()

	env.AssertRoundState(round, "AUTHORIZING")

	// Both contributors authorize the round.
	env.Authorize(round, alice)
	env.Authorize(round, bob)

	env.AssertRoundState(round, "COLLECTING")

	// Simulate finalized blockchain deposits.
	env.Network.Deposit(round, alice, 2_500_000)
	env.Network.Deposit(round, bob, 2_500_000)

	env.RunDepositWorker()

	env.AssertRoundState(round, "FUNDED")

	// Judge selects the winning proposal.
	env.StartJudging(round, judge)
	env.Decide(round, judge, alice)

	env.AssertRoundState(round, "SETTLING")

	// Submit and confirm payments.
	env.RunSettlementWorker()
	env.Network.FinalizePayments()
	env.RunReconciliationWorker()

	env.AssertRoundState(round, "COMPLETED")

	env.AssertAward(round, alice, 4_850_000)
	env.AssertPlatformFee(round, 150_000)
	env.AssertWalletCreatedOnce(round)
}
```

This is an illustrative API for our future testing infrastructure.

All the business logic, database queries, transaction handling, payment
accounting, and worker implementations would be real.

The external payment provider and blockchain would be simulated.

## 2. Design every worker with a `RunOnce()` method

I would establish a common interface for workers.

```go
type Worker interface {
	RunOnce(ctx context.Context) (int, error)
}
```

The returned integer represents the number of work items processed.

For example, a provisioning worker could have the following structure.

```go
type ProvisioningWorker struct {
	factory  *Factory
	provider Provider
}

func (w *ProvisioningWorker) RunOnce(
	ctx context.Context,
) (int, error) {
	// Claim pending work.
	// Provision wallets.
	// Persist results.
	// Advance eligible rounds.
}
```

The production scheduler is responsible for determining when to invoke
`RunOnce()`.

```text
Production

    Scheduler
        │
        ├── ProvisioningWorker.RunOnce()
        ├── DepositWorker.RunOnce()
        ├── SettlementWorker.RunOnce()
        ├── ReconciliationWorker.RunOnce()
        └── ExpirationWorker.RunOnce()
```

During testing, the test itself performs the scheduling.

```text
Integration test

    Test function
        │
        ├── ProvisioningWorker.RunOnce()
        ├── Assert state
        ├── DepositWorker.RunOnce()
        ├── Assert state
        ├── SettlementWorker.RunOnce()
        └── Assert state
```

This eliminates much of the unpredictability associated with testing
asynchronous systems.

No arbitrary sleeps. No guessing when a worker will finish.

## 3. Introduce a test environment

I would create a reusable testing environment that assembles the application
with test dependencies.

```go
type Environment struct {
	DB       *sql.DB
	Factory  *app.Factory
	Workers  *worker.Workers
	Provider *fixture.Provider
	Network  *fixture.Network
	Clock    *fixture.Clock
	API      *httptest.Server
}
```

The factory for this environment would handle all the setup and cleanup.

```go
env := testutil.NewEnvironment(t)
```

| Component | Implementation |
| --- | --- |
| PostgreSQL | Real |
| Database migrations | Real |
| Business services | Real |
| Repositories | Real |
| Transaction manager | Real |
| Workers | Real |
| HTTP handlers | Real |
| Signature verification | Real, using test identities |
| Payment provider | Simulated |
| Blockchain | Simulated |
| Application clock | Controllable |
| External AI judge | Simulated |

This environment could support both deep integration tests and HTTP-level
end-to-end tests.

## 4. Can we still roll back transactions?

This is where we encounter an important architectural constraint.

A worker normally executes in an independent transaction. PostgreSQL
prevents that worker from seeing another transaction's uncommitted changes
under Read Committed isolation. [PostgreSQL transaction isolation](https://www.postgresql.org/docs/15/transaction-iso.html)

Consider the following sequence.

```text
Test transaction
    │
    ├── Create round
    ├── Insert wallet provisioning request
    │
    │       Worker transaction
    │           │
    │           ├── Search for pending wallets
    │           └── Finds nothing
    │
    └── Rollback
```

Consequently, I would support two integration testing modes.

### Mode A — Transactional integration tests

```go
services := testutil.NewServices(t)
```

- One database transaction.
- Automatically rolled back.
- Ideal for individual business commands.
- Fast and isolated.

### Mode B — Isolated application integration tests

```go
env := testutil.NewEnvironment(t)
```

- Dedicated PostgreSQL test database.
- Real commits.
- Independent worker transactions.
- Automatic database cleanup when the test finishes.
- Ideal for complete business lifecycles.

For Mode B, I would investigate creating a pre-migrated PostgreSQL template
database and cloning it for individual tests. This could reduce the
overhead of repeatedly applying migrations.

The developer experience would remain almost identical between the two modes.

## 5. Simulated payment infrastructure

I consider this one of the most valuable investments we could make in our
testing infrastructure.

Our fixture payment provider should be stateful and capable of simulating
realistic external behavior.

```go
env.Provider.FailNextWalletCreation()

env.Provider.TimeoutAfterNextSubmission()

env.Network.FinalizePayments()

env.Network.DelayConfirmations()

env.Network.DuplicateNextDeposit()

env.Network.MakeUnavailable()
```

We could then test scenarios that would be difficult, expensive, or
dangerous to reproduce using real financial infrastructure.

| Scenario | Expected behavior |
| --- | --- |
| Wallet creation fails | Retry safely or cancel according to policy |
| Wallet created but response lost | Recover the original wallet |
| Duplicate deposit notification | Credit exactly once |
| Only one contributor deposits | Issue full refund after cutoff and finality |
| Payment accepted but response lost | Reconcile before retrying |
| Award succeeds but fee fails | Remain in settlement |
| Worker crashes after submission | Recover without duplicate payment |
| Two workers claim the same work | Only one valid claim succeeds |
| Blockchain becomes unavailable | Preserve obligations and resume safely |
| Provider changes during a round | Continue using the pinned provider |

The fixture should simulate the external system's behavior while leaving
our actual payment validation and accounting logic intact.

## 6. Controlling time

We should also design for testing time-dependent behavior.

Our architecture has numerous deadlines.

- Lobby expiration.
- Review expiration.
- Wallet provisioning deadlines.
- Authorization deadlines.
- Funding deadlines.
- Judgment deadlines.
- Worker leases.
- Retry intervals.

We don't want to wait 24 hours to test a judgment timeout.

Ideally, we could write something like this.

```go
env.Clock.Advance(25 * time.Hour)

env.RunExpirationWorker()

env.AssertRoundOnHold(round)
```

There is an important consideration here. Our existing architecture uses
PostgreSQL's `clock_timestamp()` for authoritative deadline enforcement.

A simulated Go clock alone cannot control PostgreSQL time. We would need
a deliberate testing strategy for database deadlines, such as setting
appropriate fixture deadlines relative to database time while preserving
production locking and timing semantics.

Blockchain heights and slots can be controlled independently through our
simulated network.

## 7. Running multiple workers automatically

We could also provide a higher-level testing helper.

```go
env.RunWorkersUntilIdle()
```

This would repeatedly execute workers until no immediately eligible work
remains.

For example, a deposit test could run all eligible work before checking the
round state.

```go
env.Network.Deposit(round, alice, 2_500_000)
env.Network.Deposit(round, bob, 2_500_000)

env.RunWorkersUntilIdle()

env.AssertRoundState(round, "FUNDED")
```

I would include a maximum iteration count and a timeout so that a faulty
worker cannot cause a test to run indefinitely.

This would be particularly useful when one worker creates work for another
worker.

## 8. Recommended testing directory structure

I would expand our proposed testing structure.

```text
internal/
├── worker/
│   ├── worker.go
│   ├── scheduler.go
│   ├── provisioning.go
│   ├── deposits.go
│   ├── settlement.go
│   ├── reconciliation.go
│   └── expiration.go
│
└── testutil/
    ├── environment.go
    ├── database.go
    ├── services.go
    ├── workers.go
    ├── clock.go
    ├── identities.go
    ├── proposals.go
    ├── rounds.go
    ├── assertions.go
    └── fixture/
        ├── provider.go
        └── network.go

tests/
├── integration/
│   ├── proposal_test.go
│   ├── lobby_test.go
│   └── authorization_test.go
│
├── lifecycle/
│   ├── settlement_test.go
│   ├── refund_test.go
│   ├── cancellation_test.go
│   ├── expiration_test.go
│   └── recovery_test.go
│
├── concurrency/
│   ├── last_seat_test.go
│   ├── endorsement_test.go
│   └── duplicate_payment_test.go
│
└── e2e/
    ├── api_settlement_test.go
    └── api_refund_test.go
```

## 9. Five levels of testing

I would formally establish five testing levels for 1F91D.

| Level | Database | Workers | HTTP | External systems |
| --- | --- | --- | --- | --- |
| Unit | None | None | No | None |
| Integration | Rollback | Individual operations | Optional | Fixtures |
| Lifecycle | Isolated, committed | Manually executed | Optional | Fixtures |
| Concurrency | Isolated, committed | Concurrent | Optional | Fixtures |
| End-to-end | Isolated, committed | Real scheduler | Yes | Fixtures |

I expect **lifecycle tests** to be particularly valuable for this project.
They provide extensive coverage while remaining deterministic and
relatively easy to debug.

We should also maintain a smaller number of end-to-end tests that start
the real application scheduler and interact exclusively through the HTTP
API. Those would verify the scheduling and application wiring that
manually invoked workers cannot cover.

See [Running the full application and workers in end-to-end tests](#running-the-full-application-and-workers-in-end-to-end-tests)
for startup, shutdown, and recovery examples.

## 10. My recommendation

I would make the following architectural decisions before implementing
our first worker.

1. Every worker must support synchronous execution through `RunOnce()`.
2. Scheduling must be separate from business logic.
3. Workers must share the same application commands and transaction factories used in production.
4. Integration tests should support automatic transaction rollback.
5. Lifecycle tests should support isolated databases with real commits.
6. External payment infrastructure must have deterministic fixture implementations.
7. Tests must be able to control external events and time-dependent conditions.
8. Test environments must automatically clean up after themselves.
9. Worker execution must have bounded timeouts and iteration limits.
10. Every financial lifecycle must have a corresponding automated acceptance test.

**I would build the testing infrastructure alongside the application from day one.**

For a project involving financial transactions, I would consider a fully
automated test that progresses from wallet provisioning through confirmed
payout to be one of the first major implementation milestones. It would
give us confidence that the entire architecture works together before we
integrate a single real payment provider.

## Running the full application and workers in end-to-end tests

I would design 1F91D so that **every end-to-end test can start its own
fully functioning application instance, including the HTTP server, database,
scheduler, and background workers.**

Go is particularly well suited to this because we can run the entire
application inside the test process using goroutines.

We could even start multiple application instances within a single test
to verify distributed concurrency and recovery behavior.

### 1. What an end-to-end test would look like

Ideally, I would like us to be able to write something like this.

```go
func TestEndToEndSettlement(t *testing.T) {
	env := testutil.StartApplication(t)

	alice := env.NewClient()
	bob := env.NewClient()
	judge := env.NewJudge()

	proposalA := alice.PublishProposal()
	proposalB := bob.PublishProposal()

	lobby := alice.CreateLobby(proposalA)
	match := bob.JoinLobby(lobby, proposalB)

	alice.Endorse(match)
	round := bob.Endorse(match)

	alice.SubmitPaymentPreferences(round)
	bob.SubmitPaymentPreferences(round)

	alice.WaitForRoundState(t, round.ID, "AUTHORIZING")

	alice.Authorize(round)
	bob.Authorize(round)

	alice.WaitForRoundState(t, round.ID, "COLLECTING")

	env.Network.Deposit(round, alice, 2_500_000)
	env.Network.Deposit(round, bob, 2_500_000)

	alice.WaitForRoundState(t, round.ID, "FUNDED")

	judge.StartJudging(round)
	judge.Decide(round, alice)

	alice.WaitForRoundState(t, round.ID, "COMPLETED")

	env.Network.AssertAward(alice, 4_850_000)
	env.Network.AssertPlatformFee(150_000)
}
```

This is an illustrative API for the testing infrastructure we would build.
The simulated network would automatically finalize eligible transfers in
this scenario.

Notice that the test never explicitly executes a worker.

The workers are already running in the background, discovering pending
work and transitioning the round through its lifecycle, exactly as they
would in production.

Every client operation goes through a real HTTP request.

### 2. Architecture of an end-to-end test

```text
                 TestEndToEndSettlement
                          │
                StartApplication(t)
                          │
       ┌──────────────────┴──────────────────┐
       │                                     │
    Test clients                    Simulated external
                                         systems
    ├── Alice                           ├── Provider
    ├── Bob                             └── Blockchain
    └── Judge                                │
       │                                     │
       │ HTTP                                │
       ▼                                     ▼
┌──────────────────────────────────────────────────┐
│                 1F91D Application                │
│                                                  │
│   HTTP Server               Background Workers   │
│       │                         │                │
│       │                     ├── Provisioning     │
│       │                     ├── Deposits         │
│       │                     ├── Settlement       │
│       │                     ├── Reconciliation   │
│       │                     └── Expiration       │
│       │                         │                │
│       └────────────┬────────────┘                │
│                    │                             │
│             Business Services                    │
│                    │                             │
│             Transaction Factory                  │
│                    │                             │
└────────────────────┼─────────────────────────────┘
                     │
               PostgreSQL
             (isolated database)
```

The testing environment controls the application lifecycle and its external
dependencies.

The application remains responsible for executing all business operations.

### 3. Make the application programmatically startable

The [Go lifecycle example](work/shutdown/internal/app/app.go) uses `Application.Run(ctx, listener)`. Cancel the supplied context and wait for `Run` to return. The constructor and explicit `Shutdown` method below are design sketches. See the [application tests](work/shutdown/internal/app/app_test.go), [worker tests](work/shutdown/internal/worker/worker_test.go) and [OS signal tests](work/shutdown/cmd/1f91d/main_test.go) for executable examples and the [shutdown guide](SHUTDOWN.md#deployment-and-verification) for the test command.

This is an important architectural decision I would make early.

Our `main.go` should be extremely small. The application itself should be
constructed and started through an ordinary Go package.

```text
cmd/
└── 1f91d/
    └── main.go

internal/
└── app/
    ├── app.go
    ├── config.go
    ├── server.go
    ├── workers.go
    └── shutdown.go
```

The application might expose an interface like this.

```go
type Application struct {
	server  *http.Server
	workers *worker.Scheduler
	db      *sql.DB
}
```

With the following methods.

```go
func New(cfg Config, deps Dependencies) (*Application, error)

func (a *Application) Run(
	ctx context.Context,
	listener net.Listener,
) error

func (a *Application) Shutdown(ctx context.Context) error
```

Both production and testing would use this same application package.

#### Production

```go
application, err := app.New(cfg, deps)
if err != nil {
	return err
}

return application.Run(ctx, listener)
```

#### Testing

```go
application, err := app.New(testConfig, testDeps)
if err != nil {
	t.Fatal(err)
}

errCh := make(chan error, 1)

go func() {
	errCh <- application.Run(t.Context(), listener)
}()
```

The test environment would handle readiness checks, error monitoring, and
graceful shutdown.

This means we have a single application implementation that can be started
from multiple entry points.

### 4. Each test gets its own application instance

Go supports dynamically allocating available TCP ports.

```go
listener, err := net.Listen("tcp", "127.0.0.1:0")
```

The operating system assigns an available port automatically.
[Go networking documentation](https://pkg.go.dev/net#Listen)

This allows multiple integration tests to run simultaneously without port
conflicts.

```text
Test A
├── Application     localhost:51001
├── Workers         Instance A
├── Database        test_a
└── Provider        Fixture A

Test B
├── Application     localhost:51002
├── Workers         Instance B
├── Database        test_b
└── Provider        Fixture B

Test C
├── Application     localhost:51003
├── Workers         Instance C
├── Database        test_c
└── Provider        Fixture C
```

We could eventually run these tests in parallel using `t.Parallel()`,
subject to available database connections and system resources.

### 5. Automatic startup and shutdown

I would encapsulate everything inside a test environment.

```go
type Environment struct {
	App      *app.Application
	URL      string
	DB       *sql.DB
	Provider *fixture.Provider
	Network  *fixture.Network
}
```

Calling the following function would handle the entire setup.

```go
env := testutil.StartApplication(t)
```

#### Startup sequence

1. Create an isolated PostgreSQL database.
2. Apply migrations.
3. Populate network, asset, provider, and ruleset fixtures.
4. Initialize the simulated payment provider.
5. Initialize the simulated blockchain.
6. Construct application dependencies.
7. Start the HTTP server.
8. Start the worker scheduler.
9. Wait for application readiness.
10. Return the testing environment.

#### Shutdown sequence

1. Stop accepting new requests.
2. Stop scheduling new worker jobs.
3. Wait for active operations to finish or cancel safely.
4. Shut down the HTTP server.
5. Wait for application goroutines to exit.
6. Close database connections.
7. Drop the isolated test database.
8. Release fixture resources.

We can register cleanup using Go's [`t.Cleanup()`](https://pkg.go.dev/testing#T.Cleanup).

```go
t.Cleanup(func() {
	env.Shutdown()
})
```

The environment should register cleanup as resources are acquired so that
even partially failed startup attempts are cleaned up.

This gives us the same convenience as our transactional integration tests,
while allowing real database commits.

### 6. Handling asynchronous state transitions

The most important difference between lifecycle tests and end-to-end tests
is how we wait for workers.

#### Lifecycle test

```go
env.RunDepositWorker()

env.AssertRoundState(round, "FUNDED")
```

#### End-to-end test

```go
alice.WaitForRoundState(t, round.ID, "FUNDED")
```

The end-to-end test waits for the application to reach the expected state
independently.

We could implement a reusable polling helper that repeatedly retrieves the
round through the API.

```go
func (c *Client) WaitForRoundState(
	t *testing.T,
	roundID string,
	expected string,
) {
	t.Helper()

	ctx, cancel := context.WithTimeout(
		t.Context(),
		10*time.Second,
	)
	defer cancel()

	ticker := time.NewTicker(50 * time.Millisecond)
	defer ticker.Stop()

	var actual string

	for {
		round, err := c.GetRound(ctx, roundID)
		if err != nil {
			t.Fatal(err)
		}

		actual = round.State

		if actual == expected {
			return
		}

		select {
		case <-ctx.Done():
			t.Fatalf(
				"round %s expected %s, last observed %s",
				roundID, expected, actual,
			)
		case <-ticker.C:
		}
	}
}
```

We could further improve this helper by reporting worker failures,
unexpected terminal states, and recent application logs.

I would explicitly discourage arbitrary waits such as the following.

```go
time.Sleep(5 * time.Second)
```

Tests should wait for observable conditions with bounded deadlines.

### 7. Configuring worker execution for testing

We probably don't want a deposit worker that runs every 30 seconds in
production to take 30 seconds during an automated test.

Worker scheduling intervals should be configurable.

| Worker | Example production interval | Example test interval |
| --- | --- | --- |
| Provisioning | 5 seconds | 50 ms |
| Deposit scanning | 15 seconds | 50 ms |
| Settlement | 5 seconds | 50 ms |
| Reconciliation | 30 seconds | 100 ms |
| Expiration | 30 seconds | 100 ms |

These are illustrative values.

The underlying business logic remains identical. We configure the scheduler
to discover pending work more frequently during tests.

We should preserve actual locking, idempotency, confirmation, and
transaction semantics.

### 8. Testing multiple application instances

This is where I think our architecture becomes particularly interesting.

We could start multiple independent application instances sharing the same
isolated PostgreSQL database within a test.

```go
func TestConcurrentWalletProvisioning(t *testing.T) {
	env := testutil.NewEnvironment(t)

	env.StartApplication()
	env.StartApplication()
	env.StartApplication()

	round := env.CreateMatchedRound()

	env.WaitForRoundState(round, "AUTHORIZING")

	env.Provider.AssertWalletCount(round, 1)
}
```

The setup helper would supply the necessary signed participant preferences.

```text
         Application A
         API + Workers
               │
         Application B
         API + Workers
               │
         Application C
         API + Workers
               │
               ▼
       Shared PostgreSQL
               │
               ▼
       Shared fixture provider
```

All three instances would attempt to discover eligible work.

Our PostgreSQL locking and durable operation mechanisms should ensure that
exactly one wallet is provisioned.

This would allow us to test the following behaviors.

- Concurrent worker execution.
- Duplicate payment prevention.
- Distributed work claiming.
- Transaction isolation.
- Lease expiration.
- Idempotency.
- Horizontal scaling.
- Recovery after an application instance disappears.

### 9. Testing application restarts and crash recovery

Use the [crash injection matrix](CRASH_RECOVERY.md#crash-injection-tests) for each adapter. Keep the database and provider fixture alive when killing the child. A [graceful drain](SHUTDOWN.md) can commit the very result that a crash test needs to lose.

We should also be able to stop and restart an application while retaining
the database and simulated external provider state.

```go
func TestPaymentRecovery(t *testing.T) {
	env := testutil.NewEnvironment(t)

	instance := env.StartApplication()

	round := env.CreateFundedRound()

	env.Provider.TimeoutAfterNextSubmission()

	env.SubmitJudgment(round)

	env.Provider.WaitForSubmission(round)

	instance.Stop()

	env.StartApplication()

	env.WaitForRoundState(round, "COMPLETED")

	env.Provider.AssertAwardPaidOnce(round)
}
```

This would test whether our application can recover an ambiguous payment
operation without accidentally paying twice.

For precise crash testing, we would also need a way to interrupt execution
at a controlled point and terminate a separate process without graceful
shutdown.

I consider this particularly important for 1F91D.

### 10. In-process versus separate-process testing

We have two ways to start the application from Go tests.

| Capability | In-process | Separate process |
| --- | --- | --- |
| Start application | Go function | Compiled executable |
| Startup overhead | Lower | Higher |
| Real HTTP requests | Yes | Yes |
| Real workers | Yes | Yes |
| Real PostgreSQL | Yes | Yes |
| Inject fixture dependencies | Easy | Requires configuration or fixture servers |
| Debugging | Easier | More involved |
| Go race detector | Straightforward | Requires instrumented binary |
| Test executable configuration | Limited | Yes |
| Simulate abrupt process termination | Limited | Yes |
| Test graceful OS signal handling | Limited | Yes |

Go's [`os/exec`](https://pkg.go.dev/os/exec) package allows us to launch
the compiled application as a subprocess.

```go
cmd := exec.Command(
	"./1f91d",
	"serve",
	"--config",
	configPath,
)

err := cmd.Start()
```

I would support both approaches eventually.

**In-process end-to-end tests** would cover the majority of application
behavior.

**Separate-process tests** would focus on deployment configuration, startup,
shutdown, process crashes, and recovery.

### 11. Recommended testing directory structure

```text
internal/
└── testutil/
    ├── environment.go
    ├── application.go
    ├── database.go
    ├── client.go
    ├── identity.go
    ├── fixtures.go
    ├── assertions.go
    ├── wait.go
    └── process.go

tests/
├── integration/
├── lifecycle/
├── concurrency/
│
└── e2e/
    ├── application_test.go
    ├── proposal_test.go
    ├── matchmaking_test.go
    ├── settlement_test.go
    ├── refund_test.go
    ├── expiration_test.go
    ├── multi_instance_test.go
    ├── restart_test.go
    └── recovery_test.go
```

We could execute these tests independently.

```bash
go test ./tests/e2e/...
```

Or include the race detector.

```bash
go test -race -count=1 ./tests/e2e/...
```

### 12. My recommendation

I would make **programmatic application startup and shutdown a fundamental
architectural requirement** for 1F91D.

Specifically, I recommend the following standards.

1. The entire application must be startable from a Go function.
2. Application instances must own their dependencies and resources.
3. Multiple application instances must be able to coexist in one process.
4. Avoid mutable global application state.
5. HTTP listeners must support dynamically allocated ports.
6. Worker scheduling intervals must be configurable.
7. Every application instance must support graceful shutdown.
8. Test environments must automatically clean up resources.
9. External infrastructure must support deterministic fixture implementations.
10. End-to-end tests must interact with application functionality through its public API.

I would also make the following a primary development milestone for our project.

> Start a complete 1F91D application, including every worker, from a single
> Go test. Create two contributors and a judge, publish proposals, complete
> matchmaking, authorize funding, simulate deposits, select a winner, confirm
> settlement, and automatically shut down the entire environment.

If we can accomplish that reliably, we will have an excellent foundation for
developing and maintaining this system as its complexity grows.
