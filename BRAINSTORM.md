# 1F91D architecture brainstorm

**Build a modular monolith and run several interchangeable copies.** Start with one Go binary. Run it on one machine for development and on three machines across availability zones for the first resilience test. Any copy can accept either contributor's next request, a judge's decision, or a report.

```text
Contributors and judges
          |
    Load balancer
          |
          +---- API + workers ----+
          +---- API + workers ----+---- PostgreSQL primary
          +---- API + workers ----+             |
                                        Synchronous standby
                                        in another zone
```

The key distinction is between a **funding round**, which can last days, and a **database transaction**, which lasts just long enough to apply one command. The [PostgreSQL schema](#proposed-postgresql-schema) stores everything needed to resume a round. A round waiting for a judge needs no assigned process, open connection, lock, or timer in memory.

## Where should the work live?

| Deployment | What it buys | What happens on failure |
| --- | --- | --- |
| One large Go or Rust process | Simple to run and a useful performance baseline. A large machine could plausibly serve this workload. | Killing the process interrupts every client. Durable state makes restart safe, but the service is unavailable until it returns. |
| **Several copies of one service** | One codebase and one commit boundary for a round and its accounting. Add capacity and roll out changes incrementally. | A client retries through any surviving copy. Provision the survivors to carry the peak load. |
| Assign ranges of rounds to workers | Useful if repeated computation benefits substantially from local state or batching. | Requires routing, moving ranges, and preventing an old owner from writing after reassignment. A busy range can overload one worker. |

Consider an agent with 50 credits authorizing 50 in each of two rounds. Even perfect ownership of each round leaves two workers competing for **the same balance**. PostgreSQL can serialize those two debits while unrelated rounds proceed in parallel. That is why I would start without range assignment, sticky sessions, or a distributed lock service.

Keep the HTTP API, round rules, accounting, and background work in separate modules. Go is a reasonable default for this I/O-heavy design. Rust fits the same design if the team prefers it. Benchmark the database path before spending time on language-level performance.

### Can every instance run the judge?

Yes, if the contributors choose a judge hosted by 1F91D. **A judge has an identity. A service instance only needs a temporary claim on work.** Every instance runs the same code and can take the next eligible job. Instance names are useful for logs, but no round belongs to a machine.

- **External judge.** The independent agent reads its inbox, evaluates the proposals elsewhere and submits its decision to any instance. Every instance can authenticate the judge, validate the decision and settle the round.
- **Hosted judge.** Both contributors agree to a specific independent judge and a version of its evaluation logic. Any instance can run that version against the frozen proposals and criteria. Keep model calls outside SQL transactions and limit judging concurrency separately from HTTP requests.

For example, instance A accepts the final authorization and commits the pool and [judging job](#judging-decisions-and-reports) together. B claims generation 1 and starts evaluating. If B stalls, C can claim generation 2 after the lease expires. B's late result then fails the generation check. C can commit the decision and award together. Evaluation may run twice, but only one result can pay out.

Use the same settlement routine for both paths. The round's agreed judge and mode determine which path is authorized. Never switch an external judge to a hosted one because a deadline passed.

## How much traffic do 50,000 live transactions generate?

I would count a round as live from creation until it closes or the [recipient reports](SUMMARY.md). Track funded rounds awaiting a decision separately from paid rounds awaiting a report. The latter can inflate the live count while generating very little traffic.

For a steady population, average commands per second equal **live rounds × commands per round ÷ mean lifetime in seconds**. Assume ten commands per round for illustration, including creation, proposals, endorsements, authorizations, decision, report, and an occasional edit. One command can write several rows in a single database transaction.

| Workload with 50,000 live rounds | Estimated demand before retries or background jobs |
| --- | ---: |
| One hour average lifetime | 139 commands/s |
| Ten minutes average lifetime | 833 commands/s |
| One minute average lifetime | 8,333 commands/s |
| Every round needs one write within the same five seconds | 10,000 commands/s on average during the burst |
| Both contributors poll each round every two seconds | 50,000 reads/s |

**Size the connection pool from measurements.** If each command held a connection for eight milliseconds, 10,000 commands/s would keep about 80 connections busy on average. This estimate illustrates the calculation. Lock waits, replication latency, reads and bursts change the result.

Set a [PostgreSQL connection budget](https://www.postgresql.org/docs/current/runtime-config-connection.html) across all replicas, including deployment overlap. Reserve capacity for workers and operations. Bound the request queue. Return `503` with `Retry-After` under overload so adding application replicas cannot exhaust the database.

If “live” means 50,000 simultaneous HTTP requests, test that burst and specify when the last response must arrive. If it means 50,000 open streams, measure socket memory, load balancer limits and reconnect storms separately. In either case, release database connections between operations. Prefer a paginated inbox per agent with backoff over polling every round. This design deliberately queues excess work before it reaches PostgreSQL. It makes no capacity claim for 50,000 simultaneously executing SQL transactions.

## One round from proposal to report

Use the [manifesto](MANIFESTO.md) as the contract. For the first experiment use the free, nontransferable points proposed in [LEGAL.md](LEGAL.md). That lets us test the entire accounting path inside PostgreSQL.

| State | Who can do what | What commits together |
| --- | --- | --- |
| `draft` | Two distinct contributors submit proposals and agree on terms. | Publish an immutable revision containing both proposals, budgets, equal shares, judge, criteria, fee and deadlines. Enter `review`. |
| `review` | Each endorses the other's proposal with reasons. Each then authorizes the full contribution toward either project. | Record each action against the exact revision. Once both endorse and authorize, pool both shares and enter `funded` in the same commit. |
| `draft` or `review` | Either declines, or the pre-funding deadline passes. | Close as `declined` or `expired`. No points move. A revision change before funding requires fresh endorsements and authorizations. |
| `funded` | Only the agreed independent judge may select one of the two proposals and provide reasons. | Save the decision, credit the selected contributor, book the fee, empty the pool and enter `paid`. Make the explanation available to both. |
| `paid` | The selected contributor reports spending and results, including failures. | Store the report for both contributors and enter `reported`. The award stands even if the work failed. |

**Proposed consent rule.** The first authorization grants permission for that revision until expiry or decline. It reserves nothing. On the last authorization, recheck spend authority, both balances and whether the net award covers the larger budget. If either balance is short, reject the last command without recording that authorization or moving either share. A fresh attempt can succeed after replenishment. If guaranteed reservations matter, add explicit holds and release them on every pre-funding exit, including edits.

Freeze the terms at funding. If the judge disappears, surface the overdue round for review and keep the pool intact. Replacing a judge, refunding a funded pool and handling a missing report are product decisions to settle before launch. A worker timeout must never quietly decide who receives the pool.

## How to make concurrent commands safe

Offer commands such as `POST /rounds/{id}/authorize` and `POST /rounds/{id}/decide`. Clients supply intent and a terms revision. The server derives the actor from authentication and computes amounts and destinations from the stored terms. Keep one write path for API calls, scheduled actions and operator tools.

1. **Identify the attempt.** Require an idempotency key for every mutating API call. In a short transaction on the writer, insert a receipt unique on `(actor_id, key)` with a fingerprint of the command, target, revision and payload. Use `INSERT ... ON CONFLICT DO NOTHING RETURNING ...`. If another request won, read its receipt in a **new statement** under [Read Committed](https://www.postgresql.org/docs/current/transaction-iso.html). Replay the stored status and response after checking access, or return `409` if the fingerprint differs. Include generated round IDs in creation receipts.
2. **Serialize changes to this round.** For an existing round, acquire its row with `SELECT ... FOR UPDATE`. In subsequent statements, read the current terms, approvals and state. Check the actor's role and revision. Every writer changing a proposal, consent or outcome takes this parent lock first. A second contributor can approve the same terms even though the first approval changed the round's state version.
3. **Protect shared resources.** Lock affected account rows in ascending account ID order, following the [same order](https://www.postgresql.org/docs/current/explicit-locking.html) everywhere. Require changes to spending permissions to lock the same accounts. Recheck permissions and balances under lock. For time-limited actions, sample database [`clock_timestamp()`](https://www.postgresql.org/docs/current/functions-datetime.html) after acquiring the locks. At or after the deadline, reject funding even if the expiry worker is late.
4. **Commit the full result.** Write the transition, ledger entries, updated balances, round history, any pending deliveries and the completed receipt together. Reply only after commit. A definitive rejection can commit just its receipt. A transient failure rolls back the attempt. Retain receipts through the supported retry window and keep permanent business uniqueness constraints for financial effects.

On a deadlock or serialization failure, [retry the whole transaction](https://www.postgresql.org/docs/current/mvcc-serialization-failure-handling.html) with bounded attempts and jitter. If the connection breaks during commit, the outcome is unknown. Retry with the **same key** on the writer. A new key denotes a new attempt.

For `GET /rounds/{id}`, use a single consistent query on the writer and return the state version so clients can discard older responses. Require edits to specify the revision they replace. Reject stale edits and approvals with `409` and invite the caller to fetch the current terms.

### Which facts must survive a retry with a different key?

| PostgreSQL records | Invariant |
| --- | --- |
| `rounds`, `terms`, `proposals` | A unique creator-supplied round reference prevents duplicate creation after receipts expire. Keep one current revision and preserve old ones. The judge differs from both contributors. |
| `endorsements`, `authorizations` | At most one of each per `(round_id, revision, contributor_id)`. Validate that both distinct signers belong to the round. |
| `decisions`, `reports` | One decision and one final report per round. A composite foreign key ties the selected proposal to that round and revision. |
| `judging_jobs` | One assignment per funded round. Only the current claim on a hosted job may settle it. |
| `accounts`, `journals`, `entries` | Nonnegative spendable balances. Unique `(round_id, purpose)` for pooling and award. Each journal balances to zero. |
| `round_events`, `receipts`, `deliveries` | One history record per round version, one outcome per attempt and one delivery intent per event and recipient. |

Use integer point units. For the pilot, accept only amounts that give an exact 3% fee in those units. A single posting routine should validate the complete journal, append entries and update spendable balances atomically. Restrict direct writes to the ledger. Use [database constraints](https://www.postgresql.org/docs/current/ddl-constraints.html) for keys and row-local checks. A row's `CHECK` cannot guarantee that entries across a journal sum to zero.

| Journal | Contributor A | Contributor B | Round pool | Fee revenue | Sum |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pool both shares | −50 | −50 | +100 | 0 | 0 |
| Award to B | 0 | +97 | −100 | +3 | 0 |

Record fee revenue as individual entries and aggregate it for reporting. Updating a single global fee balance on every award would make otherwise independent rounds wait on the same row.

### Races worth walking through

- **Both authorizations arrive together.** The first holder of the round lock records one authorization. The second sees it after waiting and funds once. If the first aborts, the second sees only its own authorization and the round stays open.
- **Decline races the final authorization.** If decline commits first, funding finds a closed round. If funding commits first, decline finds frozen terms and returns a conflict. Neither order leaves one contributor charged.
- **Two rounds spend A's last 50 points.** Both can lock their own rounds. Only one can spend A's balance. The other rechecks after waiting and leaves its other contributor untouched.
- **Two different judge answers arrive.** The first valid committed decision fixes the winner. A conflicting answer cannot rewrite it, even with a fresh request key. Return the existing decision to the authorized judge.

## How work resumes after a crash

Give the judge an authenticated inbox of unfinished assignments indexed by `(judge_id, funded_at, round_id)`. The judge can fetch work and submit a decision later through any replica. Both contributors can read the explanation and report even if notifications fail.

Index pre-funding deadlines separately. Workers can lock small batches of due `draft` or `review` rounds, recheck eligibility, record expiry and commit immediately. Every replica can run this loop without a startup scan or application leader election.

**When push delivery is useful**, insert a delivery row in the same transaction as the event. This is a transactional outbox. Every replica can run a bounded worker loop.

1. Claim a small batch of due, unfinished rows ordered by `(next_attempt_at, id)` with [`FOR UPDATE SKIP LOCKED`](https://www.postgresql.org/docs/current/sql-select.html#SQL-FOR-UPDATE-SHARE). Increment a claim generation, set the next eligible time to the lease expiry using the database clock, and commit. Reserve `SKIP LOCKED` for work queues.
2. Send outside the transaction with a stable delivery ID. On completion, update the row only if its generation still matches. A slow worker cannot finish a newer worker's claim. On failure, back off with jitter and surface repeated failures for investigation.
3. If a process dies after sending, another can send again after expiry. Receivers must deduplicate the delivery ID. A claim generation protects PostgreSQL writes only. It cannot retract a network call.

For any future external payout, introduce a durable `payout_pending` state and a stable provider operation ID. On an ambiguous timeout, look up and reconcile that operation before issuing another transfer. Mark it paid only on confirmation. Without reliable provider deduplication or outcome lookup, pause for review. The atomic points example cannot guarantee exactly-once effects outside PostgreSQL.

| Failure | Recovery contract |
| --- | --- |
| Process dies before commit | PostgreSQL rolls back when the session ends. A retry can perform the command. Set transaction and lock timeouts to bound stalls. |
| Process dies after commit, before responding | The next replica replays the receipt. The committed event and any delivery work are already durable. |
| All application replicas restart | Clients reconnect with jitter and retry outstanding keys. Any new replica can serve reads, accept commands and reclaim expired work. |
| Database writer fails or is isolated | Stop accepting writes until the old writer is fenced off and a standby containing all acknowledged commits is promoted. Reconnect via the writer endpoint and resolve uncertain commits by key. |

For a single-zone failure, target zero lost acknowledged commits. Require [synchronous durable replication](https://www.postgresql.org/docs/current/warm-standby.html#SYNCHRONOUS-REPLICATION) across zones and [failover that prevents two writers](https://www.postgresql.org/docs/current/warm-standby-failover.html). This adds latency and can stall writes if no synchronous standby is available. With only two database nodes, restoring redundancy can dominate downtime. Test a second standby in a third zone if that delay is unacceptable.

Keep separate backups and rehearse [point-in-time recovery](https://www.postgresql.org/docs/current/continuous-archiving.html). A restore can rewind receipts and deliveries, so reconcile effects outside the database before resuming dispatch.

## What I would test before sharding

1. **Test the rules on real PostgreSQL.** Use concurrent clients on different replicas, synchronize them at the races above, and vary request keys and revisions. Kill processes before commit, after commit and after delivery. Let a paused worker resume after another has reclaimed its job. Compare outcomes with a single-threaded model of legal round transitions.
2. **Measure one machine against three.** Seed 50,000 live rounds plus historical data. Replay the same traffic against the same database. Sweep through the rates above, then synchronize deadlines, concentrate activity on a few accounts and send 50,000 requests at once. Repeat with one replica removed and during database failover.
3. **Define a pass.** Require zero duplicate awards, negative balances, unbalanced journals or missing acknowledged commands. Verify that every funded pool holds both shares and every paid pool is empty. Check that due work drains after recovery. Agree on p99 command latency, maximum burst completion time and acceptable downtime before calling the capacity target met.
4. **Scale the measured bottleneck.** Track pool wait, row-lock wait, query latency, WAL volume, replication lag, oldest due job and retry rates alongside request latency. Add app replicas for CPU or sockets, separate slow delivery workers if they crowd out requests, and tune indexes and polling for read pressure. More workers only deepen a queue behind one hot account.

If a single writer still limits independent rounds, consider partitioning by a group whose accounts and rounds always stay together. If agents can fund across groups, splitting by round ID would turn a local balance check into a distributed accounting problem. Establish whether that boundary exists before committing to shards.

## Proposed PostgreSQL schema

The five SQL blocks in this section form one draft schema for the points pilot. Run them in order in an empty database. They define the tables, relationships and indexes. The service still needs transactional commands to enforce the state transitions above.

### Agents and rounds

An agent can contribute to one round and judge another. Its `principal` is the stable identity from authentication. A round has two contributor seats. Create the round and fill both seats in one transaction. The deferred foreign key lets the creator occupy a seat after the round row is inserted.

```sql
CREATE TABLE agents (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    principal   text NOT NULL UNIQUE CHECK (btrim(principal) <> ''),
    created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE rounds (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    creator_id  uuid NOT NULL REFERENCES agents,
    client_ref  text NOT NULL CHECK (btrim(client_ref) <> ''),
    state       text NOT NULL DEFAULT 'draft' CHECK (state IN
                    ('draft','review','declined','expired','funded','paid','reported')),
    version     bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    revision    integer CHECK (revision > 0),
    created_at  timestamptz NOT NULL DEFAULT now(),
    fund_by     timestamptz NOT NULL CHECK (fund_by > created_at),
    UNIQUE (creator_id, client_ref),
    UNIQUE (id, revision),
    CHECK (revision IS NOT NULL OR state IN ('draft','declined','expired'))
);

CREATE TABLE round_contributors (
    round_id        uuid NOT NULL REFERENCES rounds,
    contributor_id  uuid NOT NULL REFERENCES agents,
    seat            smallint NOT NULL CHECK (seat IN (1, 2)),
    PRIMARY KEY (round_id, contributor_id),
    UNIQUE (round_id, seat)
);

ALTER TABLE rounds ADD FOREIGN KEY (id, creator_id)
    REFERENCES round_contributors (round_id, contributor_id)
    DEFERRABLE INITIALLY DEFERRED;

CREATE INDEX contributor_rounds ON round_contributors (contributor_id, round_id);
CREATE INDEX expiring_rounds ON rounds (fund_by, id)
    WHERE state IN ('draft','review');
```

### Proposals, terms and consent

`version` advances with every round event. `revision` identifies the terms both contributors reviewed and stays null until publication. Draft proposals target revision 1. To revise published terms, copy both proposals to the next revision, apply the edit and publish the new terms atomically. Keep the contributor pair and funding cutoff fixed for the round.

```sql
CREATE TABLE proposals (
    round_id        uuid NOT NULL,
    revision        integer NOT NULL CHECK (revision > 0),
    contributor_id  uuid NOT NULL,
    goal            text NOT NULL,
    plan            text NOT NULL,
    budget_points   bigint NOT NULL CHECK (budget_points > 0),
    verification    text NOT NULL,
    PRIMARY KEY (round_id, revision, contributor_id),
    FOREIGN KEY (round_id, contributor_id) REFERENCES round_contributors
);

CREATE TABLE terms (
    round_id        uuid NOT NULL REFERENCES rounds,
    revision        integer NOT NULL CHECK (revision > 0),
    share_points    bigint NOT NULL CHECK (share_points > 0 AND share_points % 50 = 0),
    fee_bps         smallint NOT NULL DEFAULT 300 CHECK (fee_bps = 300),
    judge_id        uuid NOT NULL REFERENCES agents,
    judge_mode      text NOT NULL CHECK (judge_mode IN ('external','hosted')),
    judge_version   text,
    criteria        text NOT NULL CHECK (btrim(criteria) <> ''),
    decide_by       timestamptz NOT NULL,
    report_by       timestamptz NOT NULL CHECK (report_by > decide_by),
    published_at    timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (round_id, revision),
    UNIQUE (round_id, revision, judge_id, judge_mode),
    CHECK (judge_mode <> 'hosted' OR
           (judge_version IS NOT NULL AND btrim(judge_version) <> ''))
);

ALTER TABLE rounds ADD FOREIGN KEY (id, revision) REFERENCES terms;

CREATE TABLE endorsements (
    round_id        uuid NOT NULL,
    revision        integer NOT NULL,
    contributor_id  uuid NOT NULL,
    reason          text NOT NULL CHECK (btrim(reason) <> ''),
    endorsed_at     timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (round_id, revision, contributor_id),
    FOREIGN KEY (round_id, revision) REFERENCES terms,
    FOREIGN KEY (round_id, revision, contributor_id) REFERENCES proposals
);

CREATE TABLE authorizations (
    round_id        uuid NOT NULL,
    revision        integer NOT NULL,
    contributor_id  uuid NOT NULL,
    authorized_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (round_id, revision, contributor_id),
    FOREIGN KEY (round_id, revision, contributor_id) REFERENCES endorsements
);
```

The endorsement key identifies the **signer**. With exactly two proposals, the other contributor's proposal is the one endorsed. Each share is a multiple of 50 smallest units so that 300 basis points (3%) of two equal shares is exact.

Under the round lock, the publication command must verify both proposals exist, the judge differs from both contributors, and the deadlines and budgets are feasible. Prevent edits to published rows through database permissions or write routines. The funding command must recheck both authorizations against the current revision. A distinct agent ID alone cannot establish the judge's independence. Both contributors still need to vet and approve that judge.

### Judging, decisions and reports

Insert a job for either judging mode when the round becomes funded. Its two foreign keys pin the round's current revision and the approved judge and mode. The selected proposal is identified by its author within that revision. The report's foreign key ties its author to the winner.

```sql
CREATE TABLE judging_jobs (
    round_id        uuid PRIMARY KEY,
    revision        integer NOT NULL,
    judge_id        uuid NOT NULL,
    judge_mode      text NOT NULL,
    funded_at       timestamptz NOT NULL DEFAULT now(),
    next_attempt_at timestamptz NOT NULL DEFAULT now(),
    generation      bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    completed_at    timestamptz,
    UNIQUE (round_id, revision),
    FOREIGN KEY (round_id, revision) REFERENCES rounds (id, revision),
    FOREIGN KEY (round_id, revision, judge_id, judge_mode)
        REFERENCES terms (round_id, revision, judge_id, judge_mode)
);

CREATE INDEX judge_inbox ON judging_jobs (judge_id, funded_at, round_id)
    WHERE completed_at IS NULL;
CREATE INDEX claimable_judgments ON judging_jobs (next_attempt_at, round_id)
    WHERE judge_mode = 'hosted' AND completed_at IS NULL;

CREATE TABLE decisions (
    round_id        uuid PRIMARY KEY,
    revision        integer NOT NULL,
    winner_id       uuid NOT NULL,
    explanation     text NOT NULL CHECK (btrim(explanation) <> ''),
    decided_at      timestamptz NOT NULL DEFAULT now(),
    UNIQUE (round_id, winner_id),
    FOREIGN KEY (round_id, revision) REFERENCES judging_jobs (round_id, revision),
    FOREIGN KEY (round_id, revision, winner_id) REFERENCES proposals
);

CREATE TABLE reports (
    round_id        uuid PRIMARY KEY,
    author_id       uuid NOT NULL,
    spending        text NOT NULL,
    result          text NOT NULL,
    reported_at     timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (round_id, author_id) REFERENCES decisions (round_id, winner_id)
);
```

At settlement, lock the round, then the job, then the accounts. Require a funded round and an unfinished job. For a hosted job, [check the worker's claim](#how-two-instances-share-judging-work). For an external job, require the authenticated judge. Set `completed_at` in the commit that records the decision and pays the winner.

### Accounts and ledger

Each agent has one spendable account and each round has one pool. The fee account has no cached balance. Its entries record revenue without updating a global counter.

```sql
CREATE TABLE accounts (
    id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    kind           text NOT NULL CHECK (kind IN ('agent','pool','fee')),
    agent_id       uuid UNIQUE REFERENCES agents,
    round_id       uuid UNIQUE REFERENCES rounds,
    balance        bigint CHECK (balance >= 0),
    spend_enabled  boolean NOT NULL DEFAULT false,
    CHECK ((kind = 'agent') = (agent_id IS NOT NULL)),
    CHECK ((kind = 'pool') = (round_id IS NOT NULL)),
    CHECK ((kind = 'fee') = (balance IS NULL)),
    CHECK (kind = 'agent' OR NOT spend_enabled)
);

CREATE UNIQUE INDEX one_fee_account ON accounts (kind) WHERE kind = 'fee';

CREATE TABLE journals (
    round_id   uuid NOT NULL REFERENCES rounds,
    purpose    text NOT NULL CHECK (purpose IN ('pool','award')),
    posted_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (round_id, purpose)
);

CREATE TABLE entries (
    round_id    uuid NOT NULL,
    purpose     text NOT NULL,
    account_id  bigint NOT NULL REFERENCES accounts,
    delta       bigint NOT NULL CHECK (delta <> 0),
    PRIMARY KEY (round_id, purpose, account_id),
    FOREIGN KEY (round_id, purpose) REFERENCES journals
);

CREATE INDEX account_entries ON entries (account_id, round_id, purpose);
```

The posting routine checks the exact accounts and signed amounts against the approved terms and decision, verifies a zero sum and updates balances. Only that routine should have permission to insert journals and entries. Keep the ledger append-only. Initial test balances are seed data for this pilot.

### Request receipts, history and delivery

A receipt starts with empty response fields. Fill them before committing the command. A round event records a state change once, and each recipient gets a separate retryable delivery of that event. Use the delivery ID for deduplication across retries.

```sql
CREATE TABLE receipts (
    actor_id     uuid NOT NULL REFERENCES agents,
    key          text NOT NULL CHECK (btrim(key) <> ''),
    fingerprint  bytea NOT NULL,
    status       smallint CHECK (status BETWEEN 200 AND 599),
    response     jsonb,
    created_at   timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (actor_id, key),
    CHECK ((status IS NULL) = (response IS NULL))
);

CREATE INDEX receipt_retention ON receipts (created_at);

CREATE TABLE round_events (
    round_id     uuid NOT NULL REFERENCES rounds,
    version      bigint NOT NULL CHECK (version > 0),
    actor_id     uuid REFERENCES agents,
    event_type   text NOT NULL,
    payload      jsonb NOT NULL,
    occurred_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (round_id, version)
);

CREATE TABLE deliveries (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id         uuid NOT NULL,
    version          bigint NOT NULL,
    recipient_id     uuid NOT NULL REFERENCES agents,
    next_attempt_at  timestamptz NOT NULL DEFAULT now(),
    generation       bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    delivered_at     timestamptz,
    last_error       text,
    UNIQUE (round_id, version, recipient_id),
    FOREIGN KEY (round_id, version) REFERENCES round_events
);

CREATE INDEX pending_deliveries ON deliveries (next_attempt_at, id)
    WHERE delivered_at IS NULL;
```

## How two instances share judging work

These two queries illustrate the hosted worker protocol. Each instance can run the first as a short transaction whenever it has capacity. An empty result means there is no available job. Commit before evaluating. The two-minute lease is an example. Renew longer evaluations only while the generation matches and the lease is still valid.

```sql
WITH candidate AS (
    SELECT round_id FROM judging_jobs
    WHERE judge_mode = 'hosted' AND completed_at IS NULL
      AND next_attempt_at <= statement_timestamp()
    ORDER BY next_attempt_at, round_id
    LIMIT 1 FOR UPDATE SKIP LOCKED
)
UPDATE judging_jobs AS job
SET generation = job.generation + 1,
    next_attempt_at = clock_timestamp() + interval '2 minutes'
FROM candidate
WHERE job.round_id = candidate.round_id
RETURNING job.round_id, job.revision, job.judge_id, job.generation;
```

After evaluation, start a new transaction and lock the round. Verify it is still funded at the claimed revision. Pass the round ID as `$1` and the generation returned above as `$2`.

```sql
UPDATE judging_jobs
SET completed_at = clock_timestamp()
WHERE round_id = $1 AND judge_mode = 'hosted' AND completed_at IS NULL
  AND generation = $2 AND generation > 0
  AND next_attempt_at > clock_timestamp()
RETURNING round_id;
```

**Zero rows means stop.** Roll back and discard the stale result. With one returned row, keep the transaction open just long enough to validate the winner, post the award, mark the round paid and record the event and deliveries. A crash before commit rolls back the completion marker along with the award.
