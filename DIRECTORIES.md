# 1F91D · Recommended Go directory structure

For 1F91D, I recommend a **modular monolith, organized by business domain, using a single Go module and a single deployable binary**.

This fits the architecture we've outlined in [ARCHITECTURE1.md](ARCHITECTURE1.md) and [BRAINSTORM.md](BRAINSTORM.md). We can scale horizontally by running multiple instances of the same program while retaining transactional consistency through PostgreSQL.

We should also organize the existing documentation before we accumulate more of it.

## 1. Recommended directory structure

```text
1f91d/
├── cmd/
│   └── 1f91d/
│       └── main.go
│
├── internal/
│   ├── app/
│   ├── config/
│   ├── auth/
│   ├── identity/
│   ├── signature/
│   ├── proposal/
│   ├── lobby/
│   ├── match/
│   ├── round/
│   ├── judgment/
│   ├── report/
│   │
│   ├── payment/
│   │   ├── service.go
│   │   ├── routing.go
│   │   ├── accounting.go
│   │   ├── deposit.go
│   │   ├── settlement.go
│   │   ├── refund.go
│   │   ├── reconciliation.go
│   │   │
│   │   ├── networks/
│   │   │   ├── adapter.go
│   │   │   ├── evm/
│   │   │   ├── solana/
│   │   │   ├── aptos/
│   │   │   └── bitcoin/
│   │   │
│   │   └── providers/
│   │       ├── adapter.go
│   │       ├── circle/
│   │       ├── bitgo/
│   │       ├── fireblocks/
│   │       └── fixture/
│   │
│   ├── httpapi/
│   │   ├── router.go
│   │   ├── middleware/
│   │   └── v1/
│   │
│   ├── worker/
│   ├── postgres/
│   └── telemetry/
│
├── api/
│   └── openapi.yaml
│
├── migrations/
│   ├── 000001_registry.up.sql
│   ├── 000002_proposals.up.sql
│   ├── 000003_lobbies.up.sql
│   ├── 000004_rounds.up.sql
│   └── 000005_payments.up.sql
│
├── seeds/
│   ├── development/
│   ├── staging/
│   └── production/
│
├── tests/
│   ├── integration/
│   ├── acceptance/
│   ├── concurrency/
│   └── load/
│
├── deployments/
│   ├── docker/
│   └── compose.yaml
│
├── scripts/
│
├── docs/
│   ├── architecture/
│   ├── product/
│   ├── payments/
│   ├── research/
│   ├── decisions/
│   └── archive/
│
├── .github/
│   └── workflows/
│
├── .env.example
├── .gitignore
├── Dockerfile
├── Makefile
├── go.mod
├── go.sum
├── MANIFESTO.md
└── README.md
```

This is the structure I would grow toward. We don't need to create every directory before we begin implementation.

## 2. Organize Go packages by business domain

The most important decision is how we organize `internal/`. Each package should own a clearly defined part of the business.

| Package | Responsibility |
|---|---|
| `app` | Application initialization, dependency wiring and cross-domain commands |
| `config` | Configuration loading and validation |
| `auth` | Challenges, sessions and authentication |
| `identity` | Signing identities and identity representations |
| `signature` | Message construction and signature verification |
| `proposal` | Publication, revisions, funding targets and progress |
| `lobby` | Discovery, matchmaking, memberships and seat allocation |
| `match` | Pairings, mutual endorsements and review deadlines |
| `round` | Round lifecycle, authorizations and state transitions |
| `judgment` | Judge assignments, decisions and explanations |
| `report` | Spending reports and project results |
| `payment` | Wallets, deposits, accounting, refunds and settlement |
| `httpapi` | HTTP endpoints, serialization and middleware |
| `worker` | Background jobs, scheduling and recovery |
| `postgres` | Connection management, transaction helpers and database infrastructure |
| `telemetry` | Logging, metrics and tracing |

Go's `internal/` directory also prevents external projects from directly importing our implementation packages.

### Inside a package

For example, our proposal package could look like this.

```text
internal/proposal/
├── proposal.go
├── revision.go
├── target.go
├── progress.go
├── service.go
├── repository.go
├── postgres.go
├── errors.go
├── proposal_test.go
├── service_test.go
└── testdata/
```

| File | Purpose |
|---|---|
| `proposal.go` | Core types and proposal-specific rules |
| `revision.go` | Revision management |
| `target.go` | Accepted assets and funding targets |
| `progress.go` | Funding progress calculations |
| `service.go` | Business operations |
| `repository.go` | Storage interfaces required by the package |
| `postgres.go` | PostgreSQL implementation |
| `errors.go` | Domain-specific errors |

I would keep related SQL queries close to the domain that owns them. Otherwise, a centralized database package can eventually become responsible for understanding the entire application.

These filenames are conventions. Smaller packages might only need two or three files.

## 3. Keep the payment architecture extensible

I would preserve the network and provider separation we established in [NETWORKS.md](NETWORKS.md).

```text
                       Payment Service
                              │
               ┌──────────────┴──────────────┐
               │                             │
        Network Adapter              Provider Adapter
               │                             │
       ┌───────┼────────┐           ┌────────┼────────┐
       │       │        │           │        │        │
      EVM   Solana   Bitcoin      Circle   BitGo   Fireblocks
```

These are two independent dimensions of extensibility.

| Change | Where it belongs |
|---|---|
| Support another EVM-compatible network | Network registry and EVM configuration |
| Support Bitcoin | `payment/networks/bitcoin/` |
| Integrate BitGo | `payment/providers/bitgo/` |
| Integrate another wallet provider | New provider package |
| Support another existing token standard deployment | Asset registry |
| Change the platform fee policy | Payment accounting and rulesets |
| Add a refund policy | Payment and round rules |

We should be able to introduce a new wallet provider without modifying matchmaking, proposal ownership or judging.

I would also implement the `fixture/` provider first. It would simulate wallet creation, deposits, failures, delayed confirmations and payouts so we can test the entire application without transferring real assets.

## 4. Separate application logic from execution

The HTTP server and background workers should invoke the same business operations.

```text
                    cmd/1f91d/main.go
                            │
                       internal/app
                            │
                 ┌──────────┴──────────┐
                 │                     │
              HTTP API              Workers
                 │                     │
                 └──────────┬──────────┘
                            │
                    Command handlers
                            │
              ┌─────────────┼─────────────┐
              │             │             │
            Lobby         Round        Payment
              │             │             │
              └─────────────┼─────────────┘
                            │
                        PostgreSQL
```

For example, the second endorsement requires several operations to succeed together.

1. Validate the endorsement.
2. Close the match.
3. Close the lobby.
4. Select the payment provider.
5. Create the round.
6. Queue wallet provisioning.
7. Record the event and command result.

I would coordinate this operation in `internal/app/endorse.go`, with the domain packages implementing their respective rules and all database writes sharing one transaction.

This approach avoids circular package dependencies and preserves the atomic transitions defined in our architecture. External provider calls happen after the transaction commits.

### Background workers

```text
internal/worker/
├── worker.go
├── scheduler.go
├── expiration.go
├── provisioning.go
├── deposits.go
├── settlement.go
├── reconciliation.go
└── judgment.go
```

Initially, every application instance can run both HTTP handlers and workers.

Eventually, we could support separate execution modes.

```bash
1f91d serve
1f91d serve --role=api
1f91d serve --role=worker
```

This gives us the ability to scale API requests and background processing independently while maintaining one codebase.

## 5. Organize our existing documentation

We currently have 20 Markdown files in the repository root, including several generations of architecture proposals.

I would reorganize them as follows.

```text
1f91d/
├── README.md
├── MANIFESTO.md
│
└── docs/
    ├── README.md
    │
    ├── product/
    │   ├── summary.md
    │   └── proposals.md
    │
    ├── architecture/
    │   ├── overview.md
    │   ├── lifecycle.md
    │   ├── api.md
    │   ├── transactions.md
    │   ├── database.md
    │   └── acceptance-tests.md
    │
    ├── payments/
    │   ├── networks.md
    │   ├── providers.md
    │   ├── currencies.md
    │   ├── bitcoin.md
    │   ├── solana.md
    │   └── usdc.md
    │
    ├── research/
    │   ├── legal.md
    │   ├── signatures.md
    │   └── triggers.md
    │
    ├── decisions/
    │   ├── 0001-modular-monolith.md
    │   ├── 0002-postgresql.md
    │   ├── 0003-one-asset-per-round.md
    │   └── 0004-provider-independence.md
    │
    └── archive/
        ├── brainstorm.md
        ├── lobby.md
        ├── lobby2.md
        ├── lobby3.md
        ├── schema1.md
        └── architecture1.md
```

I would split the current 121 KB `ARCHITECTURE1.md` into the living architecture documents above, preserving the original in the archive. Once implementation begins, executable SQL migrations should become the authoritative database schema.

### Architecture Decision Records

I particularly recommend adopting **Architecture Decision Records (ADRs)** in `docs/decisions/`.

Each significant architectural decision gets a short document recording its context, decision and consequences.

For example, `0003-one-asset-per-round.md` would explain why a round cannot combine USDC on Ethereum with USDC on Solana, even though a proposal can count both toward a shared funding target.

This will help future contributors understand why decisions were made without reading every historical brainstorming document.

## 6. Testing strategy

Unit tests should live alongside their Go implementation. Tests spanning multiple packages or requiring infrastructure belong in the top-level `tests/` directory.

```text
tests/
├── integration/
│   ├── postgres_test.go
│   ├── authentication_test.go
│   └── payment_test.go
│
├── acceptance/
│   ├── lifecycle_test.go
│   ├── refund_test.go
│   └── settlement_test.go
│
├── concurrency/
│   ├── last_seat_test.go
│   ├── endorsement_test.go
│   ├── authorization_test.go
│   └── duplicate_payment_test.go
│
└── load/
    ├── matchmaking.js
    └── rounds.js
```

For 1F91D, I would make concurrency tests a first-class part of the project from the beginning. The acceptance scenarios already documented in [ARCHITECTURE1.md](ARCHITECTURE1.md#7-acceptance-tests) provide an excellent starting point.

## 7. What I would avoid

| Pattern | Reason |
|---|---|
| Multiple Go modules | Adds dependency and version management overhead prematurely |
| A top-level `pkg/` directory | We have no public Go libraries to distribute yet |
| Global `models/`, `controllers/` and `services/` directories | Scatters related business logic across the repository |
| A general-purpose `utils/` package | Encourages unrelated dependencies and unclear ownership |
| One microservice per business domain | Complicates transactions spanning lobbies, matches, rounds and payments |
| A separate implementation per blockchain token | Duplicates network and payment logic |
| Creating every future package immediately | Introduces abstractions before we understand their requirements |

## 8. Where I would start

For our first implementation, I would create a smaller subset of the proposed structure.

```text
1f91d/
├── cmd/1f91d/
├── internal/
│   ├── app/
│   ├── config/
│   ├── auth/
│   ├── proposal/
│   ├── lobby/
│   ├── match/
│   ├── round/
│   ├── payment/
│   │   └── providers/fixture/
│   ├── httpapi/
│   ├── worker/
│   └── postgres/
├── migrations/
├── seeds/
│   ├── development/
│   ├── staging/
│   └── production/
├── tests/
├── docs/
├── go.mod
├── Makefile
├── MANIFESTO.md
└── README.md
```

**My recommended implementation order** is documentation organization, Go application initialization, PostgreSQL migrations, identity and authentication, proposals, matchmaking, rounds, simulated payments, and finally external payment integrations.

That gives us a path to testing a complete funding lifecycle before introducing the complexity of real blockchain infrastructure.

## 9. Schema migrations and environment seeds

Keep numbered schema changes in `migrations/`. Store network definitions, native assets and expected provider mappings as numbered SQL files in `seeds/<environment>/`. Development uses testnets and production uses mainnets. Reserve `seeds/staging/` for a future staging deployment, as described in [ENVIRONMENTS.md](./ENVIRONMENTS.md).

During deployment, apply the shared migrations first, then apply pending seeds from the one directory matching the target database's environment. Track seed versions separately from schema versions, including the environment in the seed history. Reject an unknown or mismatched environment before writing data. Add a new numbered file for later changes and preserve applied files.

Let PostgreSQL generate network UUIDs. Resolve a network in later seeds by its unique `networks.identifier` and use the resulting `id` for foreign keys. Check that each required lookup resolves exactly one row. Keep new networks disabled until verification and preserve operational settings on existing records. See the [network registry](./ARCHITECTURE4.md#network-and-provider-registry) for the identity constraints.
