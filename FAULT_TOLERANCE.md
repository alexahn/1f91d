# Fault tolerance in 1F91D — Graceful shutdown and crash recovery

**Our current architecture already supports most of the goals in [SHUTDOWN.md](SHUTDOWN.md) and [CRASH_RECOVERY.md](CRASH_RECOVERY.md).** I would keep the implementation relatively simple and concentrate the recovery logic in a few shared mechanisms.

The extensive documentation reflects the number of scenarios we need to consider. Many of them can use the same implementation.

## 1. How much does our current design support?

| Requirement | Current design | Additional complexity |
| --- | --- | --- |
| Graceful HTTP shutdown | Working Go example | Low |
| Graceful worker shutdown | Working Go example | Low |
| Prevent duplicate API commands | `command_receipts` | Low |
| Recover interrupted database transactions | PostgreSQL transactions | Low |
| Resume unfinished jobs | Durable jobs and scheduling | Low |
| Prevent stale workers from updating records | Leases and generation numbers | Low |
| Recover missed webhooks | Durable inbox and history scanning | Moderate |
| Recover interrupted Circle transfers | Submission UUID and reconciliation | Moderate |
| Recover interrupted BitGo transactions | Spend plans and input reservations | Moderate |
| Recover interrupted treasury swaps | Persistent operations and allocations | Moderate |
| Recover incomplete financial accounting | Finalization and expense reconciliation | Moderate |
| Recover interrupted AI requests | Proposed LLM request accounting | Moderate |

Most of these capabilities are already specified in [ARCHITECTURE5.md](ARCHITECTURE5.md). The production implementations remain to be written.

## 2. Graceful shutdown is relatively straightforward

I would retain the approach demonstrated in [work/shutdown](work/shutdown/).

Every application instance needs two contexts.

| Context | When it is canceled |
| --- | --- |
| Intake context | Immediately upon receiving SIGTERM or SIGINT |
| Active work context | When the shutdown deadline expires or work finishes |

Every worker follows essentially the same pattern.

```go
for intake.Err() == nil {
    job, err := claim(intake)
    if err != nil {
        return err
    }

    if err := job(active); err != nil {
        return err
    }
}
```

The actual [worker implementation](work/shutdown/internal/worker/worker.go) adds cancellation and error handling.

Individual domain services can remain largely unaware of application shutdown. They just need to respect their contexts and persist their results correctly.

## 3. Crash recovery can follow three common patterns

### Pattern A — Database-only operations

Examples include endorsements, authorizations, judgments and round transitions.

```text
BEGIN
    Validate and lock records
    Apply business changes
    Create subsequent work
    Record command receipt
COMMIT
```

PostgreSQL provides atomicity. Our command receipts handle retries when the commit succeeds but the response is lost.

Our existing design already covers this well.

### Pattern B — External read operations

Examples include CoinGecko prices, gas estimates, balance checks and transaction status queries.

```text
Fetch external data
        ↓
Validate response
        ↓
Save result in PostgreSQL
```

If the process crashes, repeat the request while respecting freshness requirements and provider quotas.

We generally don't need a sophisticated recovery mechanism for these operations.

### Pattern C — External operations with side effects

Examples include wallet creation, transfers, refunds, approvals and swaps.

```text
Commit operation and stable request ID
                ↓
         Call external API
                ↓
        Commit the result
```

If the process crashes between the two commits, the reconciliation worker investigates the original operation.

This is where most of the additional care belongs.

## 4. Circle transfers are a particularly good example

Our existing `payment_submissions` table already contains almost everything needed for the basic recovery workflow.

| Column | Purpose |
| --- | --- |
| `id` | Initial Circle idempotency key |
| `state` | Current execution status |
| `provider_ref` | Circle transaction ID |
| `tx_id` | Blockchain transaction identifier |
| `generation` | Protect against stale workers |
| `lease_until` | Detect abandoned work |
| `next_check_at` | Schedule reconciliation |

Circle explicitly supports [idempotent transfer requests](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-transfer).

If the server crashes after submitting a transfer, the recovery worker can investigate the original submission, retrieve its transaction details or safely repeat the same request when Circle's idempotency guarantee applies.

**An expired lease must never automatically authorize another payment.**

The primary addition I would make is a small managed-provider attempt history that preserves immutable request details and previous attempts, as discussed in [Storage gaps](CRASH_RECOVERY.md#storage-gaps).

## 5. What I would avoid introducing

I don't see a need at this stage for any of the following.

- Kafka or RabbitMQ.
- Temporal or another workflow orchestration platform.
- Distributed transactions.
- A separate recovery service.
- A universal state machine for every external API request.

PostgreSQL, ordinary Go workers and our existing reconciliation architecture are sufficient foundations.

## 6. My recommendation

I would standardize four reusable components.

| Component | Responsibility |
| --- | --- |
| Application lifecycle | Signals, cancellation and graceful shutdown |
| Worker framework | Polling, claiming, leases and generation checks |
| Transaction helper | Atomic database changes and command idempotency |
| Provider operation helper | Durable request identities, attempt recording and recovery |

Provider adapters would remain responsible for their specific lookup, retry and verification rules.

I would also accept manual reconciliation for rare situations where automatic recovery cannot establish what happened safely.

**Correctness must survive an abrupt process termination.** Graceful shutdown reduces the frequency of interrupted operations. Durable database records, idempotency and reconciliation provide the actual protection.

Our current architecture is already largely aligned with that principle.
