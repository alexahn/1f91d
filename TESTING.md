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
