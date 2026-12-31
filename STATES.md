# Proposed Round Finalization, Transaction Cost Tracking, and Currency Ramping

Yes, I think your proposal makes sense. I particularly like separating the round's outcome from whether we have successfully collected its transaction expenses.

## 1. What are `payment_submissions` and `pending_submissions`?

Your assumption is correct. These concern **outbound transactions from our round wallets**.

`payment_submissions` is a database table containing instructions to execute outbound payments. For example, a successful round might have these two records.

| ID | Purpose | State | Estimated fee |
|---|---|---|---:|
| 101 | Consolidation | `verified` | $0.75 |
| 102 | Payout | `submitted` | $1.20 |

`pending_submissions` is simply a PostgreSQL index on that table.

```sql
CREATE INDEX pending_submissions
ON payment_submissions (next_check_at, round_id)
WHERE state IN ('ready','in_flight','submitted','unknown');
```

It allows the payment worker to efficiently find transactions that still require attention.

Imagine the following sequence of events.

1. We successfully consolidate the funds and record the transaction expense.
2. We submit the payout transaction.
3. We receive a webhook indicating that the payout succeeded.
4. We independently verify that the correct amounts were transferred to the correct recipients.
5. We attempt to retrieve the transaction expense, but it is unavailable.

At this point, our records look like this.

| Purpose | State | Actual expense |
|---|---|---:|
| Consolidation | `verified` | $0.75 |
| Payout | `verified` | `NULL` |

Both transactions have been verified. Neither qualifies for the `pending_submissions` index anymore.

**The question is how we remember to retrieve the missing expense later.**

That's what `FINALIZING` solves. The same payment worker can perform two independent searches.

- Find pending payment submissions that require execution or verification.
- Find finalizing rounds that require expense collection.

The latter is supported by the `due_finalizations` index on `rounds`.

We don't need another worker. We simply need another query. The payment worker will never attempt to execute the already verified payout again.

## 2. Bitcoin transaction expenses

You've identified a weakness in my earlier recommendation. I was focused on calculating the platform's net execution cost, which obscures the actual cost of Bitcoin transactions.

I prefer your proposed reporting model.

Consider our existing [Bitcoin example](ARCHITECTURE5.md#bitcoin-miner-fees).

| Accounting entry | Amount |
|---|---:|
| Total pool | 1,000,000 sats |
| Winner allocation | 950,000 sats |
| Judge allocation | 20,000 sats |
| Gross platform revenue | 30,000 sats |
| Consolidation expense | −500 sats |
| Payout expense | −1,000 sats |
| **Net platform revenue** | **28,500 sats** |

We should record the full 1,500 sats of transaction expenses and their USD equivalents in `cached_pool_cost_usd`.

For refunds, we should similarly record the miner fee while identifying that the refund recipient bears that expense. This distinction allows us to calculate both actual network costs and platform profitability correctly.

Regarding `feeString`, we should absolutely capture it when supplied. BitGo's [transfer API](https://developers.bitgo.com/reference/v2walletgettransfer) also exposes it, although the field is nullable. I would retain our existing verification using transaction inputs minus outputs as an independent check, consistent with BitGo's [webhook guidance](https://developers.bitgo.com/docs/webhooks-wallet).

## 3. Tracking when a round entered its current state

I would use `state_entered_at`.

```sql
state_entered_at timestamptz NOT NULL DEFAULT now()
```

We can automatically maintain it through our existing round transition trigger.

```sql
IF NEW.state IS DISTINCT FROM OLD.state THEN
    NEW.state_entered_at := now();
END IF;
```

This gives us a reusable mechanism for identifying rounds that have spent too long in any particular state.

Importantly, retries would leave this timestamp unchanged.

## 4. Finalization timeout

I prefer your proposal over my previous suggestion of excluding overdue `FINALIZING` rounds from ramping. Your approach preserves a much simpler definition of an active round.

I would introduce two columns.

```sql
state_entered_at timestamptz NOT NULL DEFAULT now(),
finalized boolean NOT NULL DEFAULT false
```

`finalized` becomes `true` only when all required finalization work has succeeded. It stays `false` while work is pending and if the round closes at the deadline with work outstanding.

The state transitions would work as follows.

| Condition | Resulting state | `finalized` |
|---|---|---|
| All payout expenses collected | `COMPLETED` | `true` |
| All refund expenses collected | `REFUNDED` | `true` |
| All applicable expenses collected with skips | `SETTLED_WITH_SKIPS` | `true` |
| Payout expense collection times out | `COMPLETED` | `false` |
| Refund expense collection times out | `REFUNDED` | `false` |
| Expense collection times out with skips | `SETTLED_WITH_SKIPS` | `false` |

The timeout would be configurable, defaulting to 24 hours from entry into `FINALIZING`.

This timeout would apply exclusively to expense collection. An unverified payment could never be considered successful merely because 24 hours had elapsed.

For late evidence, I propose using the same finalization checks that run before the deadline. A verified expense can trigger those checks again for a settled round with `finalized = false`. If all checks pass, record the complete actual cost and set `finalized = true` atomically. Preserve the settlement outcome, `state_entered_at` and `finished_at`. Duplicate notifications cannot repeat the transition or release capacity again.

## 5. Using estimated expenses as a fallback

I think having two classes of cost information is perfectly reasonable, provided we preserve the distinction throughout the system.

We already obtain estimates before submitting transactions. We should preserve the estimate associated with each executed transaction.

For example, after 24 hours we might have the following information.

| Transaction | Estimated | Actual | Best available |
|---|---:|---:|---:|
| Consolidation | $0.80 | $0.75 | $0.75 |
| Payout | $1.20 | Unknown | $1.20 |
| **Total** | **$2.00** | **Unknown** | **$1.95** |

We can report $1.95 as the provisional cost of this round.

I would keep `cached_pool_cost_usd` reserved for complete, actual expenses and derive the provisional cost separately. This prevents estimated expenses from accidentally entering reports that expect actual expenses.

We should also preserve estimates per executed transaction so that estimates covering multiple future transactions aren't counted twice.

## 6. How this affects ramping and gas history

This is where I would be slightly more conservative.

I recommend the following rules.

| Round condition | Occupies ramping slot | Advances ramping | Included in gas history |
|---|:---:|:---:|:---:|
| Active | Yes | No | No |
| `FINALIZING` | Yes | No | No |
| Finalized `COMPLETED` | No | Yes | Yes |
| Finalized `REFUNDED` | No | Yes | Yes |
| Finalized `SETTLED_WITH_SKIPS`, positive cost | No | Yes | Yes |
| Finalized `SETTLED_WITH_SKIPS`, zero cost | No | No | No |
| Any unfinalized terminal round | No | No | No |

Suppose we onboard a new currency.

- The first round enters `FINALIZING` after every required pool payment has been verified or permanently skipped. Some actual expenses are still missing.
- If expenses are still missing after 24 hours, the round closes with `finalized = false`. The [usual outcome rule](ARCHITECTURE5.md#finalization-work) still applies. Any permanent pool skip yields `SETTLED_WITH_SKIPS`. Otherwise, an award yields `COMPLETED` and a refund yields `REFUNDED`.
- We can immediately start another round.
- Our maximum active round count remains one.
- Our maximum increases to two as soon as any round qualifies, even if its expenses arrive after it closes. A `SETTLED_WITH_SKIPS` round qualifies only when its complete actual pool cost is positive.

The reason I would resist advancing ramping using estimates is that we could theoretically reach 64 completed rounds and remove all restrictions without ever having observed a single actual transaction expense.

There is still some financial exposure if expense collection continually fails. We could execute another round every 24 hours, so the original $8 lifetime loss assumption wouldn't be guaranteed. I would monitor repeated finalization failures and consider automatically suspending an asset if they persist.

**My recommendation is to adopt your 24-hour timeout, introduce `state_entered_at` and `finalized`, preserve estimated expenses for provisional reporting, and require actual expenses for ramping advancement and gas history.**

That gives us a bounded finalization period, accurate accounting, and no additional round states.

I haven't changed `ARCHITECTURE5.md` yet, since we're still evaluating how estimated costs should influence these decisions.

## 7. Keeping settlement terminal while finalization continues

Updated [STATES.md](STATES.md) to use `finalized` throughout.

### Can a terminal state have outgoing transitions?

Strictly speaking, a terminal state has no outgoing transitions within its state machine. You can certainly design a state machine that permits reopening, but those states would then be reopenable states.

In our particular architecture, I think reopening presents some practical problems.

- `FINALIZING` occupies a ramping slot, which may have already been allocated to another round.
- `finished_at` is immutable once assigned.
- `state_entered_at` would reset, potentially restarting the 24-hour deadline.
- Round wallets are retired upon reaching a terminal state.
- Other services may have already acted upon the round's completion.

We would need special handling for several of these concerns.

### An alternative using state machine semantics

I agree with your underlying concern about introducing special code to patch incomplete rounds.

I think we can address it by recognizing that we already have **two state machines**, with the second being extremely simple.

**Round lifecycle**

```text
                    ┌── COMPLETED
                    │
FINALIZING ─────────┼── REFUNDED
                    │
                    └── SETTLED_WITH_SKIPS
```

**Finalization lifecycle**

```text
finalized = false ──────► finalized = true
```

The second state machine has exactly one permitted transition. It is irreversible.

We can define a single operation called `attempt_finalization()` that is invoked by several events.

- A round entering `FINALIZING`.
- A scheduled finalization retry.
- A webhook supplying new expense information.
- A reconciliation process discovering missing expenses.

All four use the same validation and finalization logic.

### How this would work

| Current state | Event | Resulting state | `finalized` |
|---|---|---|---|
| `FINALIZING` | All requirements satisfied | `COMPLETED` | `true` |
| `FINALIZING` | Deadline exceeded with missing expenses | `COMPLETED` | `false` |
| `COMPLETED` | Missing expenses subsequently collected | `COMPLETED` | `true` |
| `COMPLETED` | Duplicate notification | `COMPLETED` | `true` |

The same rules apply to `REFUNDED` and `SETTLED_WITH_SKIPS`.

We could enforce the permitted transitions through database triggers, just as we currently enforce round state transitions.

A webhook would never directly set `finalized = true`. It would supply evidence that triggers the standard finalization process. That process would independently determine whether all requirements have been satisfied.

**The important distinction is that settlement can be terminal while finalization remains incomplete.**

I think this gives us the benefits of your proposal without sacrificing terminal state guarantees or introducing a separate mechanism for patching data.

I've documented this as a proposal in `STATES.md`. I haven't changed `ARCHITECTURE5.md` yet.

## 8. Proposed periodic checks for data that arrives without a webhook

The 24-hour deadline limits how long a round holds a ramping slot. The payment worker can keep checking for missing evidence after settlement. This matters when one source sends a webhook and another makes data available later through an API.

| Time | Event | Worker action |
|---|---|---|
| Hour 24 | A refund round still lacks two required records. | Close as `REFUNDED` with `finalized = false`, release the slot and schedule a later check. |
| Hour 26 | A webhook supplies the first record. | Verify and save it. Keep the scheduled check because the second record is still missing. |
| Hour 32 | The second record appears in an API without a notification. | No event reaches the worker. |
| Next scheduled check | The worker retrieves the second record. | Verify it and run `attempt_finalization()` against all saved evidence. If every check passes, commit the actual cost and `finalized = true` together and stop polling. |

The [current worker schedule](ARCHITECTURE5.md#finalization-work) only covers `FINALIZING`. To continue polling after closure, extend the `finalize_after` constraint and `due_finalizations` index to include unfinalized `COMPLETED`, `REFUNDED` and `SETTLED_WITH_SKIPS` rounds. Exclude cancelled rounds and respect review holds.

Use a slower retry schedule after closure. Fetch only missing evidence, respect each source's availability window and back off between attempts. A webhook can trigger an earlier check. Both paths should recheck the saved evidence under the round lock so concurrent attempts can finalize only once. Neither path reopens settlement, changes its timestamps, consumes another slot or sends a payment.

## 9. Independent financial finalization without the `FINALIZING` round state

I think removing `FINALIZING` is worth seriously considering. In fact, the more we have refined this design, the less necessary that state has become.

Originally, we introduced `FINALIZING` to guarantee that a terminal round had complete financial information. Once we introduced the `finalized` boolean and permitted terminal rounds to have incomplete financial information, we effectively relaxed that guarantee.

### 1. A simpler architecture

We could return to our original round state machine.

```text
                    ┌── COMPLETED
SETTLING ───────────┤
                    └── SETTLED_WITH_SKIPS

                    ┌── REFUNDED
REFUNDING ──────────┤
                    └── SETTLED_WITH_SKIPS
```

And maintain an independent finalization lifecycle.

```text
finalized = false ──────► finalized = true
```

The responsibilities become quite clear.

| Component | Responsibility |
|---|---|
| Payment worker | Execute and verify transactions |
| Round state machine | Determine whether settlement has concluded |
| Finalization worker | Collect and validate required financial information |
| Gas service | Consume eligible finalized rounds |
| Currency ramping | Count eligible finalized rounds |

We would retain the following fields.

```sql
finalized boolean NOT NULL DEFAULT false,
cached_pool_cost_usd numeric,
finalize_after timestamptz
```

I would also retain `state_entered_at` for general observability, although finalization would no longer depend on it.

### 2. Addressing API limits

I wouldn't periodically iterate through every unfinalized round. We can continue using our existing scheduling mechanism with a slightly different partial index.

```sql
CREATE INDEX due_finalizations
ON rounds (finalize_after, id)
WHERE finalized = false
  AND state IN (
      'completed',
      'refunded',
      'settled_with_skips'
  )
  AND hold_reason IS NULL;
```

Each unsuccessful attempt would schedule the next attempt using exponential backoff.

An illustrative retry schedule might look like this.

| Attempt | Delay before next attempt |
|---|---:|
| 1 | 30 seconds |
| 2 | 1 minute |
| 3 | 5 minutes |
| 4 | 15 minutes |
| 5 | 1 hour |
| 6 | 6 hours |
| 7+ | 24 hours |

We would additionally:

- Only request missing information.
- Reuse previously collected and verified information.
- Allow webhooks to trigger immediate finalization attempts.
- Enforce shared provider-specific request budgets across worker instances.
- Prioritize payment execution and verification over historical expense collection.
- Alert operators about persistently unsuccessful finalizations.

The provider budgets are particularly important. Exponential backoff alone cannot guarantee that we respect API limits when thousands of rounds require finalization.

Our existing architecture already describes shared provider capacity management, so this fits naturally.

### 3. There is another problem with removing FINALIZING

This is actually my biggest concern, given the original motivation for currency ramping.

Suppose we onboard a new asset with zero finalized rounds, and expense collection is temporarily unavailable. Assume each round takes five minutes.

| Time | Completed rounds | Finalized rounds | Maximum active rounds |
|---|---:|---:|---:|
| 00:00 | 0 | 0 | 1 |
| 00:05 | 1 | 0 | 1 |
| 00:10 | 2 | 0 | 1 |
| 01:00 | 12 | 0 | 1 |
| 12:00 | 144 | 0 | 1 |
| 24:00 | 288 | 0 | 1 |

We have successfully restricted concurrency to one round, but we have potentially executed 288 rounds without learning anything about their actual transaction costs.

At $8 of platform exposure per round, that could represent **$2,304 of exposure**.

This is something that our proposed `FINALIZING` state with a 24-hour timeout substantially mitigated.

### 4. How I would solve this

I would consider introducing a separate admission restriction for unfinalized rounds.

For example, we could introduce a configurable asset field.

```sql
max_unfinalized_rounds integer
```

When ramping is enabled, we would enforce two conditions before admitting a new round.

1. The number of active rounds must be below the calculated ramping limit.
2. The number of settled but unfinalized rounds must be below the configured limit.

The consequences of different configurations are straightforward.

| Maximum unfinalized rounds | Behavior |
|---:|---|
| 1 | Wait for financial information before admitting another round on a new asset |
| 2 | Tolerate one missing round's financial information |
| 5 | Tolerate a larger financial information backlog |
| `NULL` | No additional restriction |

This would require careful consideration because a persistent provider failure could once again prevent new rounds from being admitted. We could address that through operator intervention or a separately defined admission policy.

The advantage is that this becomes an explicit financial risk control that can be configured independently of the round lifecycle.

### 5. Comparison

| Property | With `FINALIZING` | Without `FINALIZING` |
|---|---|---|
| Settlement independent of expense collection | No, until timeout | Yes |
| Supports periodic retries | Yes | Yes |
| Supports delayed webhooks | Yes | Yes |
| Supports passive data sources | Yes | Yes |
| Requires finalization timeout | Yes | No |
| Preserves terminal states | Yes | Yes |
| Prevents incomplete gas samples | Yes | Yes |
| Slows repeated rounds during expense outages | Yes | Requires separate control |
| Round state machine complexity | Higher | Lower |

### 6. My recommendation

I would remove `FINALIZING` and retain `finalized`.

I would keep the finalization worker, scheduled retries, webhook-triggered attempts, actual expense requirements and provider request budgets.

The 24-hour deadline could become an **operational alert threshold**. A round remaining unfinalized for more than 24 hours would warrant investigation without requiring a state transition.

I would also consider the unfinalized round admission restriction separately before committing to the design.

Ultimately, I think your original architecture was closer to what we want. What it was missing was an explicit, enforceable indication that all required financial information had been collected. The `finalized` boolean gives us that capability.

I haven't changed either document yet.

## 10. Round state transitions, webhook processing, and finalization retries

I like your proposed hybrid retry strategy. It gives `FINALIZING` a meaningful purpose while allowing us to continue collecting missing financial information indefinitely without excessive API usage.

I've reviewed `ARCHITECTURE5.md` to answer your questions. What follows describes our current architectural design. We haven't implemented the Go workers yet.

### 1. What actually advances the state of a round?

We currently have an **event-driven architecture supplemented by scheduled workers**.

There are three primary sources of state transitions.

| Source | Example |
|---|---|
| API requests | A contributor authorizes a round or a judge submits a decision. |
| Webhook processing | A deposit, consolidation, payout or refund is confirmed. |
| Scheduled workers | A deadline expires, an outstanding transaction requires verification or missing expense data becomes available. |

All three can advance a round through the same underlying transition logic.

We don't have a single worker periodically iterating over every active round and determining what to do with each one.

Instead, we have specialized workers looking for specific outstanding work.

This is important because it means that most of our state transitions can happen almost immediately after the corresponding event occurs.

### 2. How do webhooks work?

Our current [webhook architecture](ARCHITECTURE5.md#webhook-delivery) works as follows.

```text
              Circle / BitGo
                     │
                     ▼
            Webhook HTTP handler
                     │
             Verify signature
                     │
                     ▼
           webhook_notifications
                     │
              Commit to database
                     │
              Return HTTP 200
                     │
                     ▼
              Webhook worker
                     │
            Identify transaction
                     │
           Verify payment evidence
                     │
             Lock affected round
                     │
            Recheck current state
                     │
                     ▼
          Apply financial changes
          Apply state transition
          Record round event
          Mark webhook processed
                     │
                     ▼
                   Commit
```

The HTTP handler has a deliberately limited responsibility. It authenticates the webhook and persists it.

The webhook worker processes it asynchronously and can invoke the payment logic that advances the round.

**Yes, processing a webhook can directly cause a state transition.** We don't need to wait for another periodic round evaluation afterward.

When further verification is required, the webhook worker can also schedule specific additional work.

### 3. When does an outbound webhook arrive relative to FINALIZING?

Typically, it would arrive while we are still in `SETTLING` or `REFUNDING`.

Consider a successful round using consolidation and a batched payout.

#### Step 1. The judge submits a decision

```text
JUDGING → SETTLING
```

We create the consolidation and payout instructions in `payment_submissions`.

#### Step 2. The payment worker executes consolidation

```text
Round state: SETTLING
```

We submit the transaction to Circle and wait for confirmation.

#### Step 3. Circle sends a consolidation webhook

The webhook worker verifies the transaction and records the consolidation expense if available.

```text
Round state: SETTLING
```

We remain in `SETTLING` because the payout is still outstanding.

The payout is now eligible for execution.

#### Step 4. The payment worker executes the payout

```text
Round state: SETTLING
```

We submit the payout transaction.

#### Step 5. Circle sends a payout webhook

The webhook worker verifies the payout and determines that all required pool transactions have been resolved.

```text
SETTLING → FINALIZING
```

**Processing this webhook can be the very thing that causes us to enter `FINALIZING`.**

#### Step 6. Attempt finalization immediately

If both transaction expenses are available, we can immediately transition again.

```text
FINALIZING → COMPLETED
```

Our existing architecture even allows these two transitions to occur within the same database transaction.

```text
SETTLING → FINALIZING → COMPLETED
```

In that scenario, an external observer might never actually see the round in `FINALIZING`.

However, if an expense is missing, we commit `FINALIZING` and schedule the next attempt.

The same principle applies to refunds.

### 4. Can a webhook arrive after we have entered FINALIZING?

Absolutely.

Webhook delivery is asynchronous. Notifications can be delayed, duplicated or delivered out of order.

For example, a scheduled payment verification might discover that a payout succeeded before its webhook arrives.

By the time we receive the webhook, the round could already be in any of the following states.

| Current state | Appropriate action |
|---|---|
| `SETTLING` | Verify outstanding payment and evaluate settlement progress. |
| `REFUNDING` | Verify outstanding refund and evaluate refund progress. |
| `FINALIZING` | Record missing evidence and attempt finalization. |
| Terminal, `finalized = false` | Record missing evidence and attempt finalization. |
| Terminal, `finalized = true` | Deduplicate the event or reconcile legitimate expense corrections. |

A delayed webhook must never regress the state of a round or cause an already verified payment to be executed again.

### 5. What happens if someone deposits before COLLECTING?

We actually have a fairly comprehensive design for this already.

Our wallets are created and registered for transaction discovery during `PROVISIONING`, before we enter `AUTHORIZING`.

Consequently, we can discover incoming transactions even before collection officially begins.

Consider the following timeline.

| Time | Event | Round state |
|---|---|---|
| 12:00 | Both wallets provisioned | `AUTHORIZING` |
| 12:01 | Alice deposits 5 USDC | `AUTHORIZING` |
| 12:02 | Alice authorizes | `AUTHORIZING` |
| 12:03 | Bob authorizes | `COLLECTING` |
| 12:04 | Alice's deposit webhook arrives | `COLLECTING` |

Should Alice's deposit count?

**No.** Assuming her transaction was included on-chain at 12:01, it occurred before the authorized collection window.

We determine eligibility using canonical blockchain evidence. For EVM networks, we use the block timestamp. For Bitcoin and Solana, we use the applicable signed block-height or slot interval.

The webhook arrival time does not determine payment eligibility.

Under our existing [transfer tracking rules](ARCHITECTURE5.md#tracking-every-transfer), we would:

1. Record the incoming transfer in `round_receipts`.
2. Classify it as an early payment in `transfer_exceptions`.
3. Create a separate return obligation using the authorized refund instructions.
4. Leave the round's state unchanged.

If we don't yet have the required signed refund instructions, we retain the obligation until we obtain them.

Alice would still need to make a qualifying deposit during the collection window.

This also means an early payment cannot cause the round to transition from `AUTHORIZING` to `COLLECTING`. Only the required authorizations and associated checks can do that.

### 6. What triggers each round state transition?

Here is a consolidated view of the existing design, incorporating your proposed finalization timeout.

| Current state | Next state | Trigger |
|---|---|---|
| `PROVISIONING` | `AUTHORIZING` | Provisioning completes and terms are ready |
| `PROVISIONING` | `CANCELLED` | Failure or deadline |
| `AUTHORIZING` | `COLLECTING` | Second valid authorization and successful eligibility checks |
| `AUTHORIZING` | `CANCELLED` | Decline or deadline |
| `COLLECTING` | `FUNDED` | Second qualifying deposit verified |
| `COLLECTING` | `CANCELLED` | Deadline with zero qualifying deposits |
| `COLLECTING` | `REFUNDING` | Deadline with one qualifying deposit |
| `FUNDED` | `JUDGING` | Judge begins work |
| `FUNDED` | `REFUNDING` | Decision deadline expires |
| `JUDGING` | `SETTLING` | Valid judge decision accepted |
| `JUDGING` | `REFUNDING` | Decision deadline expires |
| `SETTLING` | `FINALIZING` | All required payments verified or permanently skipped |
| `REFUNDING` | `FINALIZING` | All required refunds verified or permanently skipped |
| `FINALIZING` | `COMPLETED` | Award finalization succeeds or times out |
| `FINALIZING` | `REFUNDED` | Refund finalization succeeds or times out |
| `FINALIZING` | `SETTLED_WITH_SKIPS` | Finalization succeeds or times out with permanent skips |

Collection deadline transitions additionally require sufficient blockchain history coverage to establish that we haven't missed any eligible deposits.

### 7. What if a webhook never arrives?

This is where scheduled workers become important.

We already have several independently scheduled sources of work.

| Table or index | Purpose |
|---|---|
| `due_webhooks` | Process outstanding webhook notifications |
| `pending_submissions` | Execute or verify outstanding outbound transactions |
| `inbound_streams` | Discover incoming transactions through shared blockchain history |
| `due_inbound_scans` | Verify specific incoming transfers and history ranges |
| `due_finalizations` | Retry missing financial information |
| `funding_cutoff` | Identify collection deadlines |
| `internal_judging_queue` | Process internal judging assignments |

For example, if Circle never sends us a payout webhook, our payment worker can still discover that the transaction succeeded through its scheduled verification of outstanding submissions.

Both paths converge on the same reconciliation logic.

```text
Webhook processing ───────────┐
                              │
Scheduled verification ───────┼──► Reconcile payment
                              │           │
Blockchain history ───────────┘           ▼
                                   Update evidence
                                          │
                                          ▼
                                  Evaluate transition
```

We lock the round and recheck its current state before applying changes. This protects us against multiple workers attempting to process the same event concurrently.

### 8. Your proposed finalization retry strategy

I would adopt your approach exactly, with a configurable maximum backoff exponent to prevent intervals from eventually becoming impractically large.

#### While in FINALIZING

- Attempt finalization immediately upon entry.
- Retry at a configurable fixed interval.
- Allow incoming webhooks to trigger additional immediate attempts.
- After the configurable 24-hour deadline, enter the appropriate terminal state with `finalized = false` if information remains incomplete.

#### While terminal with finalized = false

Use exponential backoff measured in seconds.

Let:

- `I` be the fixed retry interval in seconds.
- `n₀` be the initial exponential backoff exponent.
- `k` be the number of unsuccessful scheduled attempts since entering the terminal state.

The initial exponent is:

\[
n_0 = \lfloor \log_2(I) \rfloor + 1
\]

The retry delay is:

\[
D(k) = 2^{n_0+k}
\]

This guarantees that the first exponential delay is strictly greater than the fixed interval.

| Fixed interval | Initial exponent | First exponential delay |
|---|---:|---:|
| 30 seconds | 5 | 32 seconds |
| 60 seconds | 6 | 64 seconds |
| 64 seconds | 7 | 128 seconds |
| 300 seconds | 9 | 512 seconds |
| 600 seconds | 10 | 1,024 seconds |

For a one-minute fixed interval, the subsequent schedule would be:

| Attempt | Exponent | Delay |
|---:|---:|---:|
| 1 | 6 | 64 seconds |
| 2 | 7 | 128 seconds |
| 3 | 8 | 256 seconds |
| 4 | 9 | 512 seconds |
| 5 | 10 | 1,024 seconds |
| 6 | 11 | 2,048 seconds |
| 7 | 12 | 4,096 seconds |
| 8 | 13 | 8,192 seconds |
| 9 | 14 | 16,384 seconds |
| 10 | 15 | 32,768 seconds |
| 11 | 16 | 65,536 seconds |
| 12 | 17 | 131,072 seconds |

I would suggest a configurable maximum exponent of 16 or 17. Once reached, the worker continues retrying at that interval.

We would retain these fields on `rounds`.

```sql
state_entered_at timestamptz NOT NULL DEFAULT now(),
finalized boolean NOT NULL DEFAULT false,
finalize_after timestamptz,
finalization_backoff_exponent integer,
cached_pool_cost_usd numeric
```

An incoming webhook providing new evidence could trigger immediate finalization without resetting or unnecessarily incrementing the scheduled backoff exponent.

### 9. My recommendation for the implementation

I would centralize the business logic into operations such as the following.

```go
ReconcilePayment(...)
ReconcileDeposit(...)
AttemptFinalization(...)
```

These operations could be invoked by webhook workers, scheduled workers and recovery processes. Each operation would determine which transitions are permitted based on the current database state and verified evidence.

The caller shouldn't need to know whether the round is currently in `SETTLING`, `REFUNDING`, `FINALIZING` or an eligible terminal state before submitting evidence for reconciliation.

**The source of an event should determine when we attempt to make progress. The state machine should determine what progress is permitted.**

This is largely consistent with our existing architecture. The main additions would be your hybrid retry schedule, the finalization deadline, the `finalized` boolean and support for continued finalization after settlement.

I haven't modified the architecture documents yet.

## 11. Background workers and centralized round progression with `AdvanceRound()`

Yes. I think there is considerable value in having a **round worker responsible for progressing rounds through their lifecycle**.

In particular, I like the idea that someone unfamiliar with our codebase could open a single Go file and understand how a round progresses from `PROVISIONING` to `COMPLETED`.

### 1. What workers do we currently have?

We haven't implemented the Go application yet, but reviewing [ARCHITECTURE5.md](ARCHITECTURE5.md), [DIRECTORIES.md](DIRECTORIES.md) and [SERVICES.md](SERVICES.md), we have the following planned background responsibilities.

Some of these can share a worker. They don't necessarily require independent goroutines or processes.

#### Round lifecycle and payments

| Worker | Responsibility |
|---|---|
| Expiration | Expire lobbies, matches, authorizations and overdue rounds |
| Wallet provisioning | Create wallets and receiving addresses |
| Webhook | Process incoming provider notifications |
| Blockchain discovery | Monitor shared blockchain history for transfers |
| Deposit | Verify and classify incoming transfers |
| Judgment | Execute internal judge assignments |
| Settlement | Execute consolidation, awards and fees |
| Refund | Execute refunds and exceptional returns |
| Reconciliation | Verify outstanding, uncertain and completed transactions |
| Finalization | Collect missing transaction expense information |
| Network fee | Periodically retrieve current network fee parameters |
| Return review | Review outstanding nonqualifying deposits and return obligations |

#### Currency and market data

| Worker | Responsibility |
|---|---|
| Currency discovery | Discover assets and provider mappings |
| Listing | Synchronize the CoinGecko catalog |
| Verification | Verify asset and payment route compatibility |
| Pricing | Periodically retrieve reference prices |
| Admission | Evaluate denominations, liquidity, gas costs and economic eligibility |

#### Other operations

| Worker | Responsibility |
|---|---|
| Subscription | Monitor judge subscription payments and expiration |
| Treasury reconciliation | Identify and reconcile received platform revenue |
| Treasury conversion | Convert earned assets into the configured treasury currency |
| Accounting | Reconcile financial valuations, expenses and provider invoices |
| Monitoring | Detect operational failures, stalled jobs and capacity problems |

That's approximately **22 logical responsibilities**, although the architecture already groups several of them together. For example, the payment worker currently owns finalization.

### 2. The problem with our current approach

Consider where someone would have to look to understand how a round progresses.

```text
Provisioning worker    → AUTHORIZING
Authorization handler  → COLLECTING
Deposit worker         → FUNDED
Judgment worker        → JUDGING
Decision handler       → SETTLING
Expiration worker      → REFUNDING
Settlement worker      → FINALIZING
Finalization worker    → COMPLETED
```

Even if all these components share validation functions, the logic determining **when a round should advance** could become distributed throughout the application.

This becomes increasingly difficult to reason about as we introduce more conditions, such as:

- Currency ramping
- Transaction cost recovery
- Permanent payment skips
- Authorization deadlines
- Settlement delays
- Finalization timeouts

I think your suggestion addresses a legitimate architectural concern.

### 3. Introducing a round worker

I would consider centralizing round progression into a single operation called `AdvanceRound()`.

Conceptually, it could look something like this.

```go
func (s *Service) AdvanceRound(
    ctx context.Context,
    round *Round,
) error {
    switch round.State {
    case Provisioning:
        return s.advanceProvisioning(ctx, round)

    case Authorizing:
        return s.advanceAuthorizing(ctx, round)

    case Collecting:
        return s.advanceCollecting(ctx, round)

    case Funded:
        return s.advanceFunded(ctx, round)

    case Judging:
        return s.advanceJudging(ctx, round)

    case Settling:
        return s.advanceSettling(ctx, round)

    case Refunding:
        return s.advanceRefunding(ctx, round)

    case Finalizing:
        return s.advanceFinalizing(ctx, round)
    }

    return nil
}
```

Each function would contain the conditions for progressing out of its respective state.

For example, `advanceCollecting()` would be responsible for determining:

- Have both contributors deposited?
- Has the collection deadline passed?
- Have we verified complete blockchain coverage through the deadline?
- Should we enter `FUNDED`, `REFUNDING` or `CANCELLED`?
- Should we remain in `COLLECTING`?

The deposit worker would simply be responsible for discovering, verifying and recording deposits.

### 4. How would this interact with webhooks?

I would propose the following architecture.

```text
     API requests       Webhooks       Scheduled workers
          │                 │                  │
          ▼                 ▼                  ▼
     Authorizations     Transactions       Observations
     Decisions          Deposits           Expenses
          │                 │                  │
          └─────────────────┼──────────────────┘
                            │
                            ▼
                     AdvanceRound()
                            │
                    Evaluate conditions
                            │
                    Apply transitions
                            │
                    Schedule new work
                            │
                          Commit
```

We could invoke `AdvanceRound()` whenever something relevant changes.

For example, when processing a deposit webhook:

1. Verify the transaction.
2. Acquire the round lock.
3. Record the qualifying deposit.
4. Invoke `AdvanceRound()`.
5. Commit everything together.

The webhook worker would have no knowledge of the conditions for transitioning into `FUNDED`.

All that knowledge would reside in `advanceCollecting()`.

The same pattern would apply to authorizations, decisions, payout confirmations and expense collection.

### 5. Do we still need a periodic round worker?

**Yes, and I think this is where your suggestion becomes particularly valuable.**

I would introduce a field on `rounds` called `next_check_at`.

```sql
next_check_at timestamptz
```

Along with a partial index.

```sql
CREATE INDEX due_rounds
ON rounds (next_check_at, id)
WHERE next_check_at IS NOT NULL;
```

The round worker could periodically select rounds requiring attention.

```sql
SELECT id
FROM rounds
WHERE next_check_at <= statement_timestamp()
ORDER BY next_check_at, id
LIMIT 100
FOR UPDATE SKIP LOCKED;
```

Each call to `AdvanceRound()` would determine when the round next requires evaluation.

| Current state | Next scheduled evaluation |
|---|---|
| `PROVISIONING` | Provisioning deadline or scheduled recheck |
| `AUTHORIZING` | Authorization deadline |
| `COLLECTING` | Funding deadline or applicable chain-position check |
| `FUNDED` | Decision deadline |
| `JUDGING` | Decision deadline |
| `SETTLING` | Next required settlement evaluation |
| `REFUNDING` | Next required refund evaluation |
| `FINALIZING` | Fixed retry interval or finalization deadline |
| Terminal and unfinalized | Exponential backoff |
| Terminal and finalized | `NULL` |
| `CANCELLED` | `NULL` |

Events could cause immediate evaluation before the scheduled check.

This would allow the round worker to run every second without needing to inspect every active round every second.

External operations would retain their own schedules and durable operation IDs. We would avoid making network calls while holding the round lock.

### 6. Which workers could we consolidate?

With this approach, we could simplify the ownership of several responsibilities.

| Responsibility | Proposed owner |
|---|---|
| Round expiration | Round worker |
| Authorization timeout | Round worker |
| Collection timeout | Round worker |
| Judgment timeout | Round worker |
| Settlement progression | Round worker |
| Refund progression | Round worker |
| Finalization progression | Round worker |
| Finalization retry scheduling | Round worker |
| Actual wallet creation | Provisioning worker |
| Actual transaction execution | Payment worker |
| Transaction verification | Reconciliation worker |
| Blockchain monitoring | Discovery worker |
| Webhook processing | Webhook worker |
| Internal judge inference | Judgment worker |

Lobby and match expiration would remain separate because they precede the creation of a round.

The round worker would coordinate the lifecycle. Specialized workers would continue performing external operations.

### 7. How I would organize the Go code

```text
internal/
├── round/
│   ├── round.go
│   ├── service.go
│   ├── advance.go
│   ├── provisioning.go
│   ├── authorizing.go
│   ├── collecting.go
│   ├── funded.go
│   ├── judging.go
│   ├── settling.go
│   ├── refunding.go
│   └── finalizing.go
│
├── payment/
│   ├── service.go
│   ├── deposit.go
│   ├── settlement.go
│   ├── reconciliation.go
│   └── expenses.go
│
└── worker/
    ├── round.go
    ├── webhook.go
    ├── provisioning.go
    ├── discovery.go
    ├── payment.go
    ├── reconciliation.go
    └── judgment.go
```

The implementation of `worker/round.go` could be relatively small. Its responsibility would be finding due rounds and invoking the shared round progression logic.

### 8. Another significant benefit is testing

Imagine being able to write a lifecycle test like this.

```go
env.Authorize(round, alice)
env.Authorize(round, bob)

env.AssertRoundState(round, Collecting)

env.Deposit(round, alice)
env.Deposit(round, bob)

env.AdvanceRound(round)

env.AssertRoundState(round, Funded)
```

Or testing the finalization timeout independently.

```go
env.AssertRoundState(round, Finalizing)

env.AdvanceTime(24 * time.Hour)
env.AdvanceRound(round)

env.AssertRoundState(round, Completed)
env.AssertFinalized(round, false)
```

We could exercise virtually the entire state machine deterministically without running actual background workers.

### 9. My recommendation

I would adopt your suggestion with one refinement.

**Centralize all round progression in `AdvanceRound()`, and allow both event-driven and periodic execution of that operation.**

This gives us:

- One location defining the round lifecycle.
- Immediate progression following relevant events.
- Automatic recovery through scheduled evaluation.
- Efficient database queries.
- Independent execution of external operations.
- Deterministic lifecycle testing.
- Consistent handling of deadlines and concurrent events.

I would also retain PostgreSQL transition guards as an independent safeguard against invalid transitions.

I think this is a meaningful improvement to our architecture, particularly given how much more sophisticated the round lifecycle has become.

## 12. Database-only round progression and external API usage

**`AdvanceRound()` should issue zero external API calls.** It should operate entirely on information available in PostgreSQL.

This is one of the design principles I would establish for the centralized round state architecture.

### 1. How AdvanceRound() would work

Each state would have a set of conditions that can be evaluated using existing database records.

| Round state | Information checked by `AdvanceRound()` |
|---|---|
| `PROVISIONING` | Have both wallets been provisioned and the required instructions resolved? |
| `AUTHORIZING` | Have both contributors authorized the round? |
| `COLLECTING` | Do both qualifying deposits exist? Has the collection deadline passed? Is scan coverage complete? |
| `FUNDED` | Has the judge claimed the round? Has the decision deadline passed? |
| `JUDGING` | Does a valid decision exist? Has the deadline passed? |
| `SETTLING` | Have consolidation and all payout submissions been verified or permanently skipped? |
| `REFUNDING` | Have all refund submissions been verified or permanently skipped? |
| `FINALIZING` | Does all required expense information exist? Has finalization timed out? |

Every one of these questions can be answered locally.

### 2. Example with COLLECTING

Suppose we have a round in `COLLECTING`.

`AdvanceRound()` could conceptually execute something like this.

```go
func (s *Service) advanceCollecting(
    ctx context.Context,
    round *Round,
) error {
    deposits, err := s.deposits.Count(ctx, round.ID)
    if err != nil {
        return err
    }

    if deposits == 2 {
        return s.transition(ctx, round, Funded)
    }

    if !round.FundingDeadlineReached() {
        return nil
    }

    covered, err := s.scans.CoveredThroughCutoff(ctx, round.ID)
    if err != nil {
        return err
    }

    if !covered {
        return nil
    }

    if deposits == 1 {
        return s.beginRefund(ctx, round)
    }

    return s.transition(ctx, round, Cancelled)
}
```

The deposit count comes from `deposits`. The coverage information comes from `scan_checkpoints`.

Neither requires an external API request.

The coverage check is particularly important because the absence of a deposit record alone cannot establish that someone hasn't paid. We also need evidence that we have successfully examined the relevant blockchain history.

### 3. Who actually makes the API calls?

Specialized workers would continue handling external interactions.

```text
        Circle / BitGo / Blockchain
                     │
                     ▼
          Specialized workers
                     │
                     ▼
                PostgreSQL
                     │
                     ▼
               AdvanceRound()
                     │
                     ▼
            State transitions
            Schedule new work
```

| Worker | External API calls |
|---|---|
| Round | **None** |
| Provisioning | Create wallets and retrieve addresses |
| Webhook processing | Retrieve additional transaction evidence when necessary |
| Blockchain discovery | Retrieve shared transaction history |
| Payment | Estimate fees and execute transactions |
| Reconciliation | Retrieve outstanding transaction information |
| Expense collection | Retrieve missing transaction expenses |
| Judgment | Execute internal judge inference |

`AdvanceRound()` could create durable work requests for these workers when necessary. Those requests would be deduplicated so that repeatedly advancing a round cannot generate duplicate external work.

### 4. What about 10,000 active rounds?

Suppose we have 10,000 rounds in `COLLECTING`, each with two wallets.

If we queried each wallet's transaction history every minute, we would generate:

- 20,000 API requests per minute.
- 1,200,000 API requests per hour.
- 28,800,000 API requests per day.

Our proposed architecture avoids this through [shared transfer discovery](ARCHITECTURE5.md#shared-transfer-discovery), webhooks and targeted reconciliation.

Even if we invoked `AdvanceRound()` on all 10,000 rounds every minute, it would generate **zero direct external API requests**.

Of course, I would still avoid unnecessarily evaluating all 10,000 rounds every minute. That's the purpose of `next_check_at`.

### 5. What about FINALIZING?

This is where I would make a small refinement to my previous suggestion.

I would separate evaluating finalization from collecting expenses.

| Operation | Responsibility | External API calls |
|---|---|---|
| `AdvanceRound()` | Determine whether finalization requirements have been satisfied | No |
| `CollectExpenses()` | Retrieve missing financial information | Yes |

Your fixed-interval and exponential-backoff schedules would govern attempts to collect missing expenses.

When an expense collection worker retrieves new information, it records that information and invokes `AdvanceRound()` within the database transaction.

We would still enforce shared provider rate limits across all expense collection workers. For example, 1,000 unfinalized rounds requiring one API call every minute would generate approximately 16.7 requests per second.

### 6. An architectural rule I would establish

I would explicitly document the following restriction for `AdvanceRound()`.

**Permitted operations**

- Read database records.
- Evaluate business rules.
- Check deadlines.
- Acquire database locks.
- Insert and update database records.
- Schedule durable work.
- Transition round states.
- Record round events.

**Prohibited operations**

- Make external HTTP requests.
- Query blockchain nodes.
- Retrieve live prices or liquidity quotes.
- Submit transactions.
- Invoke external judges.
- Wait for external operations to finish.

This also means we can safely execute `AdvanceRound()` inside a database transaction while holding the round lock.

I think this separation makes the centralized round worker particularly attractive. We get a single location for round progression, predictable database transactions, straightforward testing and independent control over external API consumption.

## 13. A unified reconciliation worker for transaction verification and expense collection

Saved the full response to [STATES.md](STATES.md) under **12. Database-only round progression and external API usage**.

### Reconciliation vs. expense collection

The distinction is primarily what information we are trying to establish.

| | Reconciliation | Expense collection |
|---|---|---|
| Primary question | Did the transaction execute correctly? | How much did the transaction cost? |
| Information | Status, amount, recipient, confirmations | Network fees, sponsorship fees, USD valuation |
| Primary table | `payment_submissions` | `transaction_expenses` |
| Relevant round states | `SETTLING`, `REFUNDING` | `FINALIZING`, unfinalized terminal states |

However, **I don't think we need two separate workers**.

Both responsibilities frequently require retrieving information about the exact same transaction from the exact same provider endpoint.

For example, Circle's transaction endpoint:

```http
GET /v1/w3s/transactions/{id}
```

We can use the response to reconcile both transaction execution and expenses.

### A unified reconciliation worker

I would consolidate these responsibilities into a single reconciliation worker with two sources of scheduled work.

| Work source | Purpose |
|---|---|
| `pending_submissions` | Reconcile outstanding transactions |
| `due_finalizations` | Reconcile missing transaction expenses |

Both would invoke the same underlying reconciliation logic.

```text
    Outstanding transaction    Missing expense
              │                       │
              └───────────┬───────────┘
                          ▼
                ReconcileTransaction()
                          │
                Retrieve missing data
                          │
                Verify available evidence
                          │
                 Update database records
                          │
                    AdvanceRound()
```

If we retrieve a transaction and both its execution and expense information are available, we record both immediately.

If only execution information is available, we record that and retrieve the missing expense information later according to our finalization retry schedule.

Once execution has been verified, subsequent expense reconciliation can never cause the payment to be resubmitted.

### My recommendation

We should have three distinct responsibilities here.

| Worker | Responsibility |
|---|---|
| **Round worker** | Determine what should happen next in the round lifecycle. |
| **Payment worker** | Execute outbound transactions. |
| **Reconciliation worker** | Determine what actually happened and what it cost. |

This is actually closer to what we already describe in [ARCHITECTURE5.md — Expenses and reconciliation](ARCHITECTURE5.md#expenses-and-reconciliation).

I introduced the expense collection worker as a separate conceptual responsibility in my previous response, but I would consolidate it into the reconciliation worker. That reduces duplication, simplifies provider rate limiting and allows us to reuse transaction information efficiently.

## 14. How webhooks and polling work together to advance rounds

Saved the full response to [STATES.md](STATES.md) under **13. A unified reconciliation worker for transaction verification and expense collection**.

Yes, you've understood the architecture correctly.

### 1. The round worker

The round worker runs at a fixed interval, for example every second, and selects rounds that are due for evaluation.

```sql
SELECT id
FROM rounds
WHERE next_check_at <= statement_timestamp()
ORDER BY next_check_at, id
LIMIT 100
FOR UPDATE SKIP LOCKED;
```

It invokes `AdvanceRound()` for each selected round. That operation evaluates the current state using PostgreSQL, potentially advances the round and determines its next scheduled evaluation.

There are no external API calls.

### 2. Other workers

Other workers perform their specialized responsibilities and can also invoke `AdvanceRound()` whenever they obtain new information.

| Worker | External calls | Can invoke `AdvanceRound()` |
|---|---|---|
| Round | No | Yes |
| Provisioning | Yes | Yes |
| Deposit | Yes | Yes |
| Payment | Yes | Yes |
| Reconciliation | Yes | Yes |
| Judgment | Yes | Yes |
| Webhook processing | When necessary | Yes |

API handlers can invoke it as well.

All state progression goes through the same business logic.

### 3. Webhooks and polling are complementary

Your observation about webhooks removing sources of work is particularly important.

Consider an outbound transaction with a scheduled reconciliation.

| Time | Event |
|---|---|
| 12:00:00 | Payment worker submits a payout. |
| 12:00:00 | Reconciliation scheduled for 12:01:00. |
| 12:00:10 | Circle sends a webhook confirming the payout. |
| 12:00:11 | Webhook worker verifies the transaction and records its expenses. |
| 12:00:11 | `AdvanceRound()` progresses the round to completion. |
| 12:01:00 | Reconciliation worker finds no outstanding work for this transaction. |

The submission still exists in `payment_submissions`, but because its state is now `verified`, it no longer qualifies for the `pending_submissions` index.

If the webhook never arrived, the reconciliation worker would discover the transaction's status through polling instead.

If the webhook supplied incomplete information, only the remaining unresolved work would stay scheduled.

### 4. What if polling and a webhook occur simultaneously?

Both workers might retrieve the same external information. However, they would acquire the same round lock and recheck the database state before applying their results.

The second worker would discover that the first had already processed the transaction and avoid duplicating its effects.

There could be an occasional redundant HTTP request, but there should never be a duplicate payment or state transition.

### 5. The resulting architecture

```text
       API requests      Webhooks       Polling
            │                │              │
            ▼                ▼              ▼
       Record commands and verified observations
                            │
                            ▼
                     AdvanceRound()
                            │
                 ┌──────────┴──────────┐
                 ▼                     ▼
          Progress round        Schedule work
                                      │
                                      ▼
                               Worker execution
                                      │
                                      └──► AdvanceRound()
```

I particularly like this architecture because **webhooks provide responsiveness, polling provides recovery, and `AdvanceRound()` provides consistency.**

We can even operate during a complete webhook outage, provided our independent blockchain discovery and reconciliation infrastructure remains available.

One important qualification is that webhooks resolving individual transactions do not eliminate our shared blockchain history scans. Those remain necessary to establish complete coverage and discover transactions for which we never received notifications.
