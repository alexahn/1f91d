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

Prefer the `cached_` prefix for values copied or aggregated from other rows
to speed up reads. For example, [`rounds.cached_pool_cost_usd`](ARCHITECTURE5.md#cached-pool-cost)
stores the sum of qualifying transaction expenses. Document the source records,
when to refresh the value, and how to rebuild it. Keep ordinary names for
columns PostgreSQL generates from the same row, such as
`transaction_expenses.total_usd`.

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

See [Transactional test isolation and service factories](#transactional-test-isolation-and-service-factories)
for the rollback policy and examples of database integration tests.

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

This section describes the earlier proposal to choose between factories and
shared services by domain. For the revised recommendation, see
[A consistent dependency injection convention across domains](#a-consistent-dependency-injection-convention-across-domains).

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

## A consistent dependency injection convention across domains

Consistency is particularly valuable in a project like 1F91D, where we
expect to have many domains, services, and external integrations.

My previous recommendation optimized each service individually. We also
need to consider how easy the entire codebase will be to understand and
maintain.

If developers constantly have to decide between `NewService()`,
`factory.NewService()`, `factory.ForRound()`, and an existing shared service,
we have introduced unnecessary cognitive overhead.

### 1. A consistent factory pattern

We could establish a convention where every domain that provides services
exposes a factory.

```go
type Factory struct {
	store Store
}

func NewFactory(store Store) *Factory {
	return &Factory{
		store: store,
	}
}

func (f *Factory) NewService() *Service {
	return &Service{
		store: f.store,
	}
}
```

Every domain follows the same convention.

```go
proposalFactory := proposal.NewFactory(store)
lobbyFactory := lobby.NewFactory(store)
matchFactory := match.NewFactory(store)
paymentFactory := payment.NewFactory(store, providers, networks)
```

Wherever we need a service, the experience is predictable.

```go
proposalService := proposalFactory.NewService()
lobbyService := lobbyFactory.NewService()
matchService := matchFactory.NewService()
paymentService := paymentFactory.NewService()
```

Dependencies are configured once during application initialization.

### 2. Consistent directory structure

Every service-oriented domain could follow the same organizational convention.

```text
internal/
├── proposal/
│   ├── factory.go
│   ├── service.go
│   ├── repository.go
│   └── postgres.go
├── lobby/
│   ├── factory.go
│   ├── service.go
│   ├── repository.go
│   └── postgres.go
├── match/
│   ├── factory.go
│   ├── service.go
│   ├── repository.go
│   └── postgres.go
└── payment/
    ├── factory.go
    ├── service.go
    ├── repository.go
    ├── postgres.go
    ├── networks/
    └── providers/
```

Once you understand one domain, you have a good idea of how every other
domain works.

### 3. The tradeoff

There are two consistent approaches worth considering.

| Consideration | Universal constructors | Universal factories |
| --- | --- | --- |
| Consistency | Excellent | Excellent |
| Boilerplate | Minimal | Moderate |
| Dependency visibility | Excellent | Excellent with explicit factory dependencies |
| Repeated construction | Requires supplying dependencies | Convenient |
| Conditional construction | Requires additional logic | Naturally supported |
| Transaction-scoped construction | Requires explicit wiring | Convenient |
| Testing | Straightforward | Straightforward |
| Learning curve | Very low | Low |

The strongest argument for universal factories is that they establish a
consistent place for construction logic to evolve.

The strongest argument for universal constructors is that most stateless
services only need to be constructed once during application startup.

### 4. Revised recommendation

I recommend **one dependency injection convention across all domains**.
I favor constructor injection as the default for 1F91D.

We can eliminate repeated dependency wiring by constructing services once
during startup and injecting those services wherever needed.

```go
proposalService := proposal.NewService(store)
lobbyService := lobby.NewService(store)
matchService := match.NewService(store)
paymentService := payment.NewService(store, providers, networks)
```

Even the payment service can resolve its network and provider internally
through its injected registries. It doesn't need to be reconstructed for
every round.

That gives us a single convention across the entire application.

If we expect frequent creation of short-lived, transaction-scoped services,
I would favor the universal factory approach.

**I would make consistency a first-class architectural principle for 1F91D.**
A developer should be able to move between any two domains and immediately
understand how dependencies are supplied, how services are created, and
where business logic belongs.

## Shared services and transaction-scoped repositories

For 1F91D, I anticipate **moderate conditional construction, extensive
transaction-scoped operations, and relatively little transaction-scoped
service construction**.

That distinction influences which pattern I would recommend.

### 1. Conditional construction

Most of our services will have predictable dependencies. The exceptions
primarily involve external integrations.

| Domain | Conditional construction | Reason |
| --- | --- | --- |
| Authentication | Low | Stable authentication infrastructure |
| Identity | Low | Consistent identity management |
| Signature verification | High | Different signing schemes |
| Proposal | Very low | Consistent business rules |
| Lobby | Very low | Consistent lifecycle |
| Matchmaking | Low | Potential matching strategies |
| Round | Low | Consistent state machine |
| Payment | High | Multiple networks and providers |
| Judgment | Moderate | Potential judging implementations |
| Reporting | Very low | Consistent reporting workflow |
| PostgreSQL | Very low | Shared database infrastructure |
| Telemetry | Very low | Configured at startup |

Even within payments, we can initialize adapters at startup and select an
existing implementation at runtime.

```go
provider, err := providers.Get(round.ProviderID)
if err != nil {
	return err
}

network, err := networks.Get(round.NetworkID)
if err != nil {
	return err
}
```

This is a natural use of the **registry pattern**. We don't necessarily
need to construct a new payment service for every round.

### 2. Transaction-scoped construction

Our architecture relies heavily on transactional consistency. Nearly every
significant business operation will involve a database transaction.

| Operation | Transaction required | Multiple domains involved |
| --- | --- | --- |
| Publish proposal | Yes | Yes |
| Create lobby | Yes | Yes |
| Join lobby | Yes | Yes |
| Leave lobby | Yes | Yes |
| Endorse proposal | Yes | Yes |
| Create round | Yes | Yes |
| Authorize payment | Yes | Yes |
| Record deposit | Yes | Yes |
| Submit judgment | Yes | Yes |
| Initiate settlement | Yes | Yes |
| Process refund | Yes | Yes |
| Confirm payout | Yes | Yes |
| Browse proposals | Generally no explicit transaction | No |
| Retrieve lobby | Generally no explicit transaction | No |

Consider what happens when the second participant endorses a proposal.
We need to [commit these changes together](ARCHITECTURE1.md#creating-a-round-and-opening-collection).

1. Record the endorsement.
2. Close the match.
3. Close the lobby.
4. End both memberships.
5. Select and pin a payment provider.
6. Create the round.
7. Queue wallet provisioning.
8. Record the corresponding events and command receipt.

All of these operations must share the same database transaction.
This is a compelling use case for a **transaction-scoped factory**.

### 3. What a transaction-scoped factory might look like

We could initialize our dependencies once when the application starts.

```go
factory := app.NewFactory(db, providers, networks)
```

Then we could construct transaction-scoped services whenever we execute a
business command.

```go
return factory.WithTransaction(ctx, func(s *Services) error {
	if err := s.Match.Endorse(ctx, endorsement); err != nil {
		return err
	}

	if err := s.Lobby.Close(ctx, lobbyID); err != nil {
		return err
	}

	return s.Round.Create(ctx, matchID)
})
```

This is a simplified illustration of the promotion transaction.
The factory would be responsible for the following steps.

- Begin the transaction.
- Construct repositories using the same transaction.
- Supply those repositories to the services.
- Commit on success.
- Roll back on failure.
- Return transaction errors to the caller.

The application command would remain responsible for business rules,
locking order, idempotency, and coordinating the complete transition.

External provider calls would still happen after the transaction commits.

### 4. Shared services with transaction-scoped repositories

We could keep services long-lived and pass transaction-scoped repositories
into their operations.

```go
return db.WithTransaction(ctx, func(tx *Repositories) error {
	if err := matchService.Endorse(ctx, tx, endorsement); err != nil {
		return err
	}

	if err := lobbyService.Close(ctx, tx, lobbyID); err != nil {
		return err
	}

	return roundService.Create(ctx, tx, matchID)
})
```

This preserves explicit transaction ownership while allowing services to
remain stateless. Both approaches are viable.

### 5. How the approaches compare for 1F91D

| Consideration | Shared services | Transaction-scoped service factories |
| --- | --- | --- |
| Dependency injection consistency | High | High |
| Transaction visibility | Explicit in method calls | Explicit at construction |
| Repeated transaction arguments | More | Fewer |
| Construction boilerplate | Less | More |
| Accidental use of the wrong database connection | Requires discipline | Easier to prevent by construction |
| Cross-domain coordination | Good | Very good |
| Service lifecycle simplicity | Excellent | Good |

### 6. Recommendation

The [revised recommendation for 1F91D](#7-revised-recommendation-for-1f91d)
below takes automatic test rollback into account.

Given how frequently 1F91D will use transactions, I recommend three
mechanisms.

| Pattern | Responsibility |
| --- | --- |
| **Dependency injection** | Supply long-lived infrastructure dependencies at startup. |
| **Registry** | Resolve network, provider, and signature implementations. |
| **Transaction factory** | Construct repositories bound to a single database transaction. |

I would start with **shared services and transaction-scoped repository
factories**. If we find ourselves repeatedly passing transaction dependencies
through multiple layers, we have a strong justification for adopting
transaction-scoped service factories throughout the application.

**The most compelling reason to adopt factories in 1F91D is transactional
consistency.** Our financial architecture makes accidentally executing a
database operation outside its intended transaction a particularly
consequential mistake. A well-designed factory can make that mistake
significantly harder to commit.

## Transactional test isolation and service factories

I recommend **transactional test isolation** as the default strategy for
our database integration tests. This is a particularly good argument for
transaction-scoped dependency injection.

### 1. How transactional test isolation works

Every transactional integration test gets its own database transaction.

```text
Begin transaction
    │
    ├── Create test data
    ├── Execute business logic
    ├── Query resulting database state
    ├── Assert expected results
    │
    └── Roll back transaction
         ├── Test passed
         └── Test failed
```

PostgreSQL allows a transaction to see its own uncommitted changes. This
means we can perform real database operations, exercise constraints and
triggers, and verify the results before discarding the changes.
[PostgreSQL transaction isolation](https://www.postgresql.org/docs/15/transaction-iso.html)

This gives us several advantages.

- Tests can use real PostgreSQL.
- Tests can create their own fixtures.
- Tests require very little cleanup code.
- Failed tests don't leave their transactional changes behind.
- Tests can be run repeatedly without rebuilding the database.

### 2. What our tests should look like

Ideally, writing a test should be this simple.

```go
func TestCreateProposal(t *testing.T) {
	services := testutil.NewServices(t)
	ctx := t.Context()

	proposal, err := services.Proposal.Create(ctx, input)
	if err != nil {
		t.Fatal(err)
	}

	result, err := services.Proposal.Get(ctx, proposal.ID)
	if err != nil {
		t.Fatal(err)
	}

	if result.Title != input.Title {
		t.Errorf("got %q, want %q", result.Title, input.Title)
	}
}
```

The developer writing the test doesn't need to think about opening a
transaction, constructing repositories, injecting dependencies, committing
or rolling back, or deleting test data. The testing infrastructure handles
all of that.

### 3. Implementing automatic rollback

Go provides [`t.Cleanup()`](https://pkg.go.dev/testing#T.Cleanup) for this
purpose. It registers a function that runs when the test and its subtests
finish, including when a test calls `t.Fatal()`.

Using `database/sql`, our test helper could look something like this.

```go
func NewServices(t *testing.T) *app.Services {
	t.Helper()

	tx, err := testDB.Begin()
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(func() {
		if err := tx.Rollback(); err != nil {
			t.Errorf("rollback test transaction: %v", err)
		}
	})

	return factory.NewServices(tx)
}
```

Every invocation constructs a new collection of services whose repositories
share the same transaction.

```text
                  Test
                    │
             NewServices(t)
                    │
             Begin transaction
                    │
                 Factory
                    │
       ┌────────────┼────────────┐
       │            │            │
    Proposal      Lobby        Match
    Service       Service      Service
       │            │            │
       └────────────┼────────────┘
                    │
             Shared transaction
                    │
               PostgreSQL
                    │
               t.Cleanup()
                    │
                 Rollback
```

Application services must never independently commit the transaction or
bypass it by accessing the connection pool directly.
[Go transaction guidance](https://go.dev/doc/database/execute-transactions)

### 4. Using the same factory in production and testing

We can use exactly the same service construction logic in production and
testing.

#### Production

```go
return factory.WithTransaction(ctx, func(s *Services) error {
	_, err := s.Proposal.Create(ctx, input)
	return err
})
```

#### Testing

```go
func TestCreateProposal(t *testing.T) {
	s := testutil.NewServices(t)

	_, err := s.Proposal.Create(t.Context(), input)
	if err != nil {
		t.Fatal(err)
	}
}
```

These examples illustrate the construction pattern with a simplified
service API.

| Responsibility | Production | Testing |
| --- | --- | --- |
| Begin transaction | Transaction manager | Test helper |
| Construct services | Factory | Same factory |
| Construct repositories | Factory | Same factory |
| Execute business logic | Same implementation | Same implementation |
| Success | Commit | Rollback |
| Failure | Rollback | Rollback |

No production service needs to know whether it's running inside a test.

### 5. Which architecture is easier to test?

| Consideration | Shared services | Transaction-scoped service factories |
| --- | --- | --- |
| Unit testing | Excellent | Excellent |
| Integration testing | Good | Excellent |
| Automatic rollback | Easy with injected repositories | Easy |
| Test fixture construction | Good | Excellent |
| Cross-domain testing | Good | Excellent |
| Transaction isolation by construction | Requires explicit discipline | Strong |
| Test readability | Good | Excellent |
| Implementation complexity | Lower | Slightly higher |

Both approaches support transactional test isolation. **I favor
transaction-scoped service factories for this testing experience.** They
allow us to create an entire transaction-bound application environment
with a single function call.

### 6. Some tests will still need to commit

Our architecture places considerable emphasis on concurrency, race
conditions, and financial consistency. Some of those behaviors require
multiple independent transactions observing committed state.

I would establish three categories of tests.

| Test category | Database | Commit policy |
| --- | --- | --- |
| Unit tests | None | None |
| Transactional integration tests | Real PostgreSQL | Always roll back |
| Concurrency and lifecycle tests | Isolated PostgreSQL | Commit when required |

Examples of tests that will need real commits include the following.

- Two agents simultaneously attempting to join the last available seat.
- Both contributors endorsing at the same time.
- A cancellation racing against the second authorization.
- A background worker processing a newly committed payment request.
- An application restarting after a successful transaction.
- A client retrying a command after losing the original response.

These tests should run against isolated test databases with explicit
cleanup.

Database rollback cannot undo external API calls or blockchain transfers.
Our fixture providers will be essential here.

### 7. Revised recommendation for 1F91D

The requirement for automatic rollback changes how I weigh the
alternatives. I now favor a **consistent transaction-scoped service factory
pattern** for our transactional business domains.

I would establish the following standards.

1. Initialize long-lived infrastructure dependencies once during application startup.
2. Use factories to construct transaction-scoped services and repositories.
3. Keep transaction ownership outside individual business services.
4. Ensure all repositories participating in a command share the same transaction.
5. Provide a standard `testutil.NewServices(t)` helper.
6. Automatically roll back transactional integration tests regardless of their outcome.
7. Reserve committed database tests for behavior that requires committed state.
8. Use the same service factories in production and testing.

The additional construction boilerplate seems worthwhile given how central
PostgreSQL transactions are to this project.

**I would make writing an isolated integration test as easy as writing a
unit test.** If our architecture accomplishes that, developers will be much
more inclined to test actual database behavior throughout development.
