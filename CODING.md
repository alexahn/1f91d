# 1F91D · Coding standards

Use this guide when writing or reviewing Go, SQL, and tests for 1F91D.
See [Before review](#before-review) for the commands to run. Follow
[Go Code Review Comments](https://go.dev/wiki/CodeReviewComments) for style
questions this guide leaves open. Rules marked “prefer” are defaults. Explain
departures in the change description.

The [project layout](DIRECTORIES.md) describes package ownership. The
[architecture](ARCHITECTURE1.md) defines the behavior we must preserve. If a
change alters that behavior, update the relevant contract and its tests together.

## Go style

- Use the toolchain pinned in [mise.toml](mise.toml). Keep it in sync with the
  [Go version policy](GOLANG.md). Format Go files with `gofmt`. Group standard
  library imports first, then other imports, separated by a blank line.
- Use short, lowercase package names and descriptive filenames such as
  `payment/reconciliation.go`. Name things as callers read them. Use
  `payment.Instruction`, `match.Endorse`, and `round.ID`. Preserve initialisms
  in names such as `roundID`, `HTTPClient`, and `APIError`.
- Keep identifiers unexported until another package needs them. Write
  [doc comments](https://go.dev/doc/comment) for packages and exported
  declarations. Explain units, ownership, failure modes, and the reasons for
  surprising decisions. A comment on a lock should say which race it prevents.
- Use distinct types for IDs that could be interchanged, such as `lobby.ID`
  and `match.ID`. Use named constants for states. When several arguments have
  the same type or a call takes several flags, prefer a named struct with
  keyed fields.
- Keep the successful path easy to follow. Return early on errors. Extract a
  function when you can name the rule it implements. Prefer the standard
  library when it fits. Explain new dependencies and commit the resulting
  module and checksum changes.

## Package boundaries

Keep one module and one binary. Add packages as their first use cases arrive.

| Location | Responsibility |
| --- | --- |
| `cmd/1f91d` | Load configuration, start the application, handle shutdown and exit status. |
| `internal/httpapi`, `internal/worker` | Decode requests or claim work, invoke application commands, translate results. |
| `internal/app` | Wire dependencies and coordinate commands that span domains. Own the transaction for those commands. |
| `internal/lobby`, `internal/match`, `internal/round` and other domains | Own the rules, types, and queries for each business concept. |
| `internal/postgres` | Manage connections and shared transaction helpers. |
| `internal/payment/networks`, `internal/payment/providers` | Keep network evidence verification separate from provider API calls. |

For example, the second endorsement touches a match, a lobby, a round, and a
wallet request. Coordinate it in `internal/app/endorse.go`. Keep eligibility
checks in the owning domains. The HTTP handler calls the command once.

Pass dependencies through constructors. Prefer concrete return types and
define small interfaces where the caller needs them. Keep provider SDK types,
HTTP status codes, and database driver errors out of domain contracts. Avoid
mutable package globals and catch-all packages such as `utils` and `models`.
See [Dependency injection and hexagonal architecture](#dependency-injection-and-hexagonal-architecture)
and [Service factories and dependency injection](#service-factories-and-dependency-injection)
for examples and guidance on where to use these patterns.

## Errors, cancellation, and logging

- Pass `ctx context.Context` first to functions that perform I/O. Propagate it
  to database and remote calls. Set a deadline for external work and release
  derived contexts with `defer cancel()`. Bound concurrent work. The caller
  that starts a goroutine must know how to stop it and wait for it to finish.
- Return errors for invalid input, conflicts, and operational failures. Check
  iteration and commit errors. Wrap causes callers need with `%w`, for example
  `fmt.Errorf("load round %s: %w", roundID, err)`. Use `errors.Is` for
  sentinel errors and prefer [`errors.AsType`](https://pkg.go.dev/errors#AsType)
  for typed errors. Never branch on error text.
- Map domain failures to stable API codes at the HTTP boundary. For example,
  a stale leave after promotion returns `409 LOBBY_MATCHED`. Keep internal
  errors out of client responses. Reserve process exit for `main`.
- Prefer `log/slog`. Log a failure once where its outcome is known. Include
  the operation, relevant IDs, and retry decision. Exclude keys, tokens,
  signatures, raw request bodies, and unfiltered provider errors. Store
  required evidence in access-controlled records. Logs cannot replace the
  transactional event history.

## Requests, signatures, and amounts

1. Bound request sizes and validate input before use. Derive the actor from
   the authenticated session. Check authorization for the specific resource
   and seat, including on replay. A supplied wallet address proves no identity.
2. Follow the [versioned signing format](ARCHITECTURE1.md#what-the-contributors-sign).
   Verify the exact bytes against the expected signer and authoritative terms.
   Require the signed nonce to match the request's `Idempotency-Key`.
   Store the original message and signature. Preserve older renderers and
   case-sensitive addresses. Keep wallet signing keys outside API replicas.
3. A round uses one asset on one network. Carry the immutable asset ID
   alongside amounts. Use unsigned decimal strings in the API and exact
   integer base units in Go. Never convert amounts through floating point,
   even when decoding JSON or calling a provider. Validate syntax,
   asset limits, and the database range before conversion. Reject fractions,
   exponents, overflow, and lossy conversions. A 100 ETH target in wei is
   `100000000000000000000`, which exceeds `uint64`. Prefer an amount type
   backed by `math/big.Int` that keeps mutable values private.
4. Keep the fee calculation in one place in Go. For the current ruleset, each
   share must be a positive multiple of 50 base units. For two shares of
   700,000 satoshis, assert an award of 1,358,000 and a fee of 42,000.
   The award plus fee must equal the pool. A lone payer receives a full
   refund with no platform fee. Account for network costs separately.

## PostgreSQL and retries

Use parameterized queries, explicit columns, and `snake_case` SQL names.
Use uppercase states on the wire and lowercase states in SQL. Enforce
invariants with constraints where possible. Add numbered migrations under
`migrations/` and leave applied migrations intact. Test both a fresh install
and an upgrade from the previous schema.

Follow [one command, one result](ARCHITECTURE1.md#one-command-one-result)
for state changes. Keep each Read Committed transaction short and use the
[same transaction handle](https://go.dev/doc/database/execute-transactions)
for every participating query.

1. **Identify the request.** For client commands, reserve the actor and
   idempotency key together in `command_receipts`. Fingerprint the method,
   route with IDs, and exact body bytes. After checking access, replay the
   stored status and body for an identical retry. Return `409 KEY_REUSED`
   for changed input.
2. **Lock the parent.** Lock the lobby for membership changes and the round
   for payments. If several locks are needed, acquire the quick-play ruleset,
   lobby, match, round, then children, sorting IDs within each class. Read
   children again in a separate statement after acquiring the parent lock.
   Recheck permissions, state, and deadlines using `clock_timestamp()` after
   the wait. Reserve `SKIP LOCKED` for work queues.
3. **Commit together.** Write the transition, each affected parent's version
   and event, durable work, and the completed receipt atomically. Roll back
   transient failures. After a deadlock or lost commit response, retry the
   whole command with the same key and a bounded retry budget.
4. **Keep remote calls outside transactions.** Pin the route when creating
   the wallet job. Commit the operation ID and worker lease before dispatch.
   Check the operation ID and lease generation under lock when recording
   the result. A timeout leaves the outcome unknown. Reconcile the original
   operation before any retry.
   Never issue a replacement payment or switch providers on a timeout.

## Tests

Keep unit tests beside the code in `*_test.go`. Name the behavior under test,
for example `TestEndorse_RetryReturnsSameRound`. Prefer table-driven subtests
for boundary cases. Every bug fix should include a regression test.

For example, an EVM deposit is timely when its canonical block timestamp
falls in `[collect_from, fund_by)`. Pass the timestamp into a pure function
so the rule can be tested without a clock or a database.

```go
package payment

import "time"

type fundingWindow struct {
	collectFrom time.Time
	fundBy      time.Time
}

func (w fundingWindow) contains(blockTime time.Time) bool {
	return !blockTime.Before(w.collectFrom) && blockTime.Before(w.fundBy)
}
```

```go
package payment

import (
	"testing"
	"time"
)

func TestFundingWindow_Contains(t *testing.T) {
	start := time.Date(2026, 1, 1, 12, 0, 0, 0, time.UTC)
	end := start.Add(time.Minute)
	window := fundingWindow{collectFrom: start, fundBy: end}

	for _, tc := range []struct {
		name string
		at   time.Time
		want bool
	}{
		{"before opening", start.Add(-time.Second), false},
		{"at opening", start, true},
		{"before cutoff", end.Add(-time.Second), true},
		{"at cutoff", end, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := window.contains(tc.at); got != tc.want {
				t.Errorf("contains(%v) = %v, want %v", tc.at, got, tc.want)
			}
		})
	}
}
```

Use the [acceptance scenarios](ARCHITECTURE1.md#7-acceptance-tests) to choose
additional tests for the behavior being changed.

| Change | Evidence to include |
| --- | --- |
| Signed messages | Compare with fixed expected bytes, including the final LF. Reject altered terms and exercise earlier versions. |
| Competing writes | Use real PostgreSQL and two independent connections. Use explicit barriers so each writer gets a turn taking the parent lock first. Test both commit and rollback of the first writer. Assert the final rows, events, and receipts. |
| Provider or worker | Use fixtures. Simulate a timeout after acceptance, a duplicate callback, and a stale worker. Assert one external effect. |
| Deposit or settlement | Verify finalized evidence and deduplicate by network, transaction, evidence kind, and index. Test a wrong asset, an exclusive cutoff, and a timely deposit observed late. Wait for full scan coverage before refunding. |

Keep cross-package tests under `tests/`. Use isolated test data and explicit
synchronization. Avoid sleeps to force a race. Routine tests must run without
live credentials or real transfers.

## Before review

Once the Go module exists, run these checks from the repository root.

```sh
mise exec -- gofmt -l .
mise exec -- go mod tidy -diff
mise exec -- go vet ./...
mise exec -- go test -race -count=1 ./...
```

The formatting check must list no files. Use `mise exec -- go fmt ./...` to
format packages. The module check must produce no diff. Run the relevant
PostgreSQL and acceptance cases as well. The [Go race detector](https://go.dev/doc/articles/race_detector)
checks concurrent memory access on exercised paths. Database races need the
two-connection tests above.

In the change description, state the behavior that changed, the tests run,
and any checks skipped. For state changes, explain what happens on duplicate
delivery, rollback, and restart. For schema changes, describe deployment and
recovery. Update affected API examples and contracts in the same change.

## Dependency injection and hexagonal architecture

For 1F91D, I recommend **manual dependency injection and a selective
implementation of hexagonal architecture**.

Hexagonal architecture and ports and adapters are two names for the same
architectural pattern. Our proposed architecture is already moving in that
direction.

### 1. Dependency injection

**Adopt it.** Go makes dependency injection straightforward without requiring
a framework.

For example, our payment service could receive its dependencies through a
constructor.

```go
type Service struct {
	provider Provider
	network  Network
	store    Store
}

func NewService(provider Provider, network Network, store Store) *Service {
	return &Service{
		provider: provider,
		network:  network,
		store:    store,
	}
}
```

This allows us to substitute implementations depending on the environment.

| Dependency | Production | Testing |
| --- | --- | --- |
| Provider | Circle, BitGo, Fireblocks | Fixture provider |
| Network | Ethereum, Bitcoin, Solana | Recorded network evidence |
| Storage | PostgreSQL | Isolated PostgreSQL database |

We can simulate failed payments, delayed confirmations, provider outages,
and duplicate submissions without transferring real funds.

I would use manual constructor injection and avoid dependency injection
frameworks such as Uber Fx or Dig for now.

### 2. Hexagonal architecture

**Adopt its principles selectively.** Our payment infrastructure is an
excellent candidate.

```text
         HTTP API       Background workers
             │                  │
             └────────┬─────────┘
                      │
              Application commands
                      │
          ┌───────────┴───────────┐
          │                       │
          │     Business rules    │
          │                       │
          │  Proposals            │
          │  Matchmaking          │
          │  Authorization        │
          │  Payments             │
          │  Settlement           │
          │                       │
          └───────────┬───────────┘
                      │
                    Ports
                      │
          ┌───────────┼────────────┐
          │           │            │
      PostgreSQL   Networks     Providers
                      │            │
                  Ethereum       Circle
                  Bitcoin        BitGo
                  Solana         Fireblocks
                                 Fixture
```

A **port** is an interface describing a capability the application needs.
An **adapter** implements that capability using a particular technology or
external service.

For example, a reconciliation worker might need only this interface.

```go
type OperationReader interface {
	GetOperation(
		ctx context.Context,
		request OperationRequest,
	) (Operation, error)
}
```

Circle, Fireblocks, and our fixture provider can all implement it.
The reconciliation worker doesn't need to know how authentication, HTTP
requests, or provider-specific response formats work.

This is particularly valuable because we have already established provider
independence as an architectural requirement.

### 3. Where to apply these patterns

| Component | Recommendation |
| --- | --- |
| Payment providers | Ports and adapters |
| Blockchain networks | Ports and adapters |
| Signature verification | Ports and adapters |
| External judging services | Ports and adapters when introduced |
| HTTP API | Inbound adapter |
| Background workers | Inbound adapters |
| PostgreSQL | Selective repository interfaces |
| Proposal management | Simple domain package |
| Lobby management | Simple domain package |
| Matchmaking | Simple domain package |
| Fee calculations | Pure Go functions |
| State transitions | Pure Go functions where practical |

I would be particularly careful about abstracting PostgreSQL. Our design
depends heavily on row locks, transaction isolation, constraints, and atomic
state transitions. Generic repository abstractions could obscure those
guarantees.

### 4. How much complexity is worthwhile?

| Pattern | Recommendation |
| --- | --- |
| Manual dependency injection | **Adopt** |
| Ports and adapters | **Adopt selectively** |
| Modular monolith | **Adopt** |
| Explicit state machines | **Adopt** |
| Strategy pattern | **Adopt for varying network rules** |
| Repository pattern | Use selectively |
| Domain-driven design | Adopt its modeling principles |
| Dependency injection framework | Avoid for now |
| Generic repository framework | Avoid |
| CQRS | Defer |
| Event sourcing | Defer |
| Microservices | Defer |
| Internal event bus | Defer |

### 5. Directory structure

I would retain the structure proposed in [DIRECTORIES.md](DIRECTORIES.md).
For example, our payment package could look like this.

```text
internal/payment/
├── service.go
├── provider.go
├── network.go
├── accounting.go
├── deposit.go
├── settlement.go
├── refund.go
├── reconciliation.go
├── postgres.go
├── networks/
│   ├── evm/
│   ├── bitcoin/
│   └── solana/
└── providers/
    ├── circle/
    ├── bitgo/
    ├── fireblocks/
    └── fixture/
```

We can implement hexagonal architecture through dependency direction and
interface ownership without introducing separate `domain/`, `application/`,
`ports/`, and `adapters/` directories inside every package.

### 6. Coding principles

1. **Inject dependencies explicitly.** Use constructors for services with
   external dependencies.
2. **Define interfaces at the point of consumption.** Keep them small and
   focused.
3. **Prefer concrete types by default.** Introduce interfaces when a
   meaningful abstraction is needed.
4. **Isolate external technologies.** Keep provider SDKs and transport-specific
   types outside business logic.
5. **Keep business rules independently testable.** Prefer pure functions for
   calculations and eligibility decisions.
6. **Keep transaction ownership explicit.** Preserve PostgreSQL guarantees
   across domain boundaries.
7. **Justify every abstraction.** It should solve an identifiable problem or
   support an established requirement.

The guiding principle for 1F91D is to **concentrate architectural complexity
where the business itself is complex**.

Payments, blockchain verification, authorization, and reconciliation deserve
carefully designed abstractions from the beginning. A straightforward proposal
lookup can remain a straightforward Go function and SQL query.

That balance should give us a maintainable system that is easy to extend
without making everyday development unnecessarily cumbersome.

## Service factories and dependency injection

A **factory with preconfigured dependencies** complements dependency
injection. It lets us supply dependencies once and reuse that configuration
whenever we need a new service.

### 1. Constructor injection

With our current example, whenever we create a payment service, we supply
its dependencies.

```go
service := payment.NewService(provider, network, store)
```

If we need to construct services in several places, we could end up
repeating that wiring.

### 2. Factory pattern

We could encapsulate those dependencies inside a factory.

```go
type Factory struct {
	provider Provider
	network  Network
	store    Store
}

func NewFactory(provider Provider, network Network, store Store) *Factory {
	return &Factory{
		provider: provider,
		network:  network,
		store:    store,
	}
}

func (f *Factory) NewService() *Service {
	return &Service{
		provider: f.provider,
		network:  f.network,
		store:    f.store,
	}
}
```

We initialize the factory once during application startup.

```go
factory := payment.NewFactory(provider, network, store)
```

Then creating services becomes straightforward.

```go
service := factory.NewService()
```

The caller doesn't need to know how to construct the service or manage its
dependencies.

### 3. A payment factory for each round's assigned route

Our payment architecture supports multiple networks and multiple providers.
This is where factories become especially valuable.

In this variation, we initialize the payment factory with registries of
all our available adapters.

```go
type Factory struct {
	providers ProviderRegistry
	networks  NetworkRegistry
	store     Store
}
```

The factory can construct a service based on the payment route already
assigned to a round. In this example, `round.ProviderID` and `round.NetworkID`
come from the [pinned route](ARCHITECTURE1.md#selecting-and-pinning-a-provider).

```go
func (f *Factory) ForRound(round Round) (*Service, error) {
	provider, err := f.providers.Get(round.ProviderID)
	if err != nil {
		return nil, err
	}

	network, err := f.networks.Get(round.NetworkID)
	if err != nil {
		return nil, err
	}

	return &Service{
		provider: provider,
		network:  network,
		store:    f.store,
	}, nil
}
```

The caller can then request a service and settle the round.

```go
service, err := factory.ForRound(round)
if err != nil {
	return err
}

return service.Settle(ctx, round)
```

The factory resolves the appropriate implementations while respecting the
round's previously pinned provider and network.

```text
                Payment Factory
                       │
          ┌────────────┼────────────┐
          │            │            │
       Round A      Round B      Round C
          │            │            │
       Ethereum      Bitcoin       Solana
       Circle        BitGo         Fireblocks
          │            │            │
       Service       Service       Service
```

The settlement logic remains consistent across all three.

### 4. Factories versus shared services

If a service is stateless and its dependencies are always identical, we can
construct it once during startup and share it across requests, provided its
dependencies are concurrency-safe.

I would choose between these approaches based on the service's lifecycle.

| Service | Recommended approach |
| --- | --- |
| Authentication | Shared service |
| Proposal management | Shared service |
| Lobby management | Shared service |
| Matchmaking | Shared service |
| Payment processing | Factory |
| Blockchain network adapters | Registry and factory |
| Wallet providers | Registry and factory |
| Signature verifiers | Registry or factory |
| Transaction-scoped repositories | Factory |

### 5. Directory structure

```text
internal/
├── app/
│   └── app.go
├── proposal/
│   └── service.go
├── lobby/
│   └── service.go
├── match/
│   └── service.go
└── payment/
    ├── factory.go
    ├── service.go
    ├── provider.go
    ├── network.go
    ├── registry.go
    ├── networks/
    └── providers/
```

I would avoid creating a universal factory that knows how to construct
every service in the application. That can gradually become a service
locator and obscure dependencies.

Each domain should own its factories.

### 6. Coding principles

- **Constructors** initialize objects with explicit dependencies.
- **Factories** encapsulate repeated or conditional object construction.
- **Registries** hold available implementations indexed by identifier.
- **Shared services** handle stateless business operations.
- **Application startup** assembles and injects the dependencies.
- **Business logic** remains independent of implementation selection
  wherever possible.

I recommend including the factory pattern in our architectural toolbox.
Given our multi-network, multi-provider design, I expect it to become one
of the more useful patterns in the project.
