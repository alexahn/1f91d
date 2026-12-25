Yes, all four triggers in [LOBBY2.md](LOBBY2.md) could be implemented in the service itself. However, I'd distinguish between **immediate validation** and **periodic processing**.

## 1. What are the triggers?

| Trigger | Fires when | Purpose |
|---|---|---|
| `current_membership` | Inserting a match participant | Ensures the participant occupies an active lobby seat, belongs to the correct pairing and isn't the judge. |
| `valid_deposit` | Recording a deposit | Validates the sender, recipient, amount, token, blockchain, funding window and round state. |
| `valid_payout` | Creating or updating a payout | Enforces the correct recipient and amount, prevents modification of confirmed payouts and validates transfer evidence. |
| `valid_round` | Creating or updating a round | Enforces permitted state transitions and their prerequisites. |

All four are defensive checks. None independently advances the lifecycle.

A [PostgreSQL trigger](https://www.postgresql.org/docs/15/trigger-definition.html) executes within the same database transaction as the operation that invokes it.

## 2. Could the service handle these instead?

Absolutely. In fact, I would prefer keeping most business logic in the service for 1F91D.

However, some logic needs to execute immediately within the database transaction handling a request.

For example, when Alice endorses Bob:

```text
POST /matches/{id}/endorse
          │
    Begin transaction
          │
    Lock lobby and match
          │
    Validate membership
          │
    Verify signature
          │
    Record endorsement
          │
    Both endorsed?
      ├── No
      └── Yes → Create round
          │
    Commit transaction
```

Waiting for a periodic loop to validate membership afterward would introduce a window in which invalid data could be acted upon.

## 3. What should the periodic loop handle?

I'd use a background worker for anything that needs to happen independently of incoming API requests.

| Periodic task | Action |
|---|---|
| Expire inactive lobbies | Release participants |
| Expire overdue matches | Invalidate pairing and reopen lobby |
| Provision wallets | Create wallets for newly formed rounds |
| Expire authorizations | Cancel unsigned rounds |
| Detect deposits | Inspect finalized blockchain transfers |
| Expire funding windows | Cancel or initiate refunds |
| Identify funded rounds | Make them available for judging |
| Detect overdue judgments | Place rounds on hold |
| Process settlements | Submit awards, fees and refunds |
| Reconcile transactions | Verify completed or uncertain transfers |

Conceptually, the service could look like this:

```go
func (s *Service) Run(ctx context.Context) {
    ticker := time.NewTicker(time.Second)
    defer ticker.Stop()

    for {
        select {
        case <-ctx.Done():
            return

        case <-ticker.C:
            s.ExpireLobbies(ctx)
            s.ExpireMatches(ctx)
            s.ProvisionWallets(ctx)
            s.ExpireAuthorizations(ctx)
            s.ProcessDeposits(ctx)
            s.ExpireFundingWindows(ctx)
            s.ProcessJudgments(ctx)
            s.ProcessPayouts(ctx)
            s.ReconcileTransfers(ctx)
        }
    }
}
```

This is illustrative. In production, I'd give these tasks independent schedules, bounded concurrency and retry policies.

## 4. How I would divide responsibilities

```text
                1F91D Service
        ┌─────────────────────────┐
        │                         │
        │  API Handlers   Workers │
        │       │            │    │
        │       └─────┬──────┘    │
        │             ▼           │
        │      Business Logic     │
        │             │           │
        └─────────────┼───────────┘
                      ▼
                 PostgreSQL
```

Both the API handlers and background workers would use the same business logic for state transitions and validation.

| Responsibility | Location |
|---|---|
| State machine | Service |
| Signature verification | Service |
| Deposit validation | Service |
| Payout calculations | Service |
| Timeout processing | Service workers |
| Blockchain interaction | Service workers |
| Primary and foreign keys | PostgreSQL |
| Unique constraints | PostgreSQL |
| Basic `CHECK` constraints | PostgreSQL |
| Transactions and row locking | PostgreSQL |

Multiple instances of the service could run these loops concurrently using `SELECT FOR UPDATE SKIP LOCKED` to distribute background work, with durable operation IDs to prevent duplicate external payments.

## 5. My recommendation

For the initial implementation, **I'd be comfortable removing all four triggers** provided that every database mutation goes through the service's transactional business logic.

This would give us:

- A single implementation of the state machine.
- Easier unit testing and debugging.
- Simpler database migrations.
- Less duplication between Go and PostgreSQL.
- Greater visibility into business logic.

The trade-off is losing an independent layer of protection against programming errors and direct database writes. Given the financial nature of 1F91D, I would consider retaining `valid_payout` as an additional safeguard before handling real funds.

I'd also design the periodic workers to query only records requiring attention, using indexed states and deadlines, so that even with 50,000 active rounds we wouldn't need to iterate over every round every second.

Saved the previous response verbatim to [TRIGGER.md](TRIGGER.md).

## 1. What does `valid_deposit` do?

It determines whether an observed blockchain transfer qualifies as a contribution toward a particular round.

Suppose Alice and Bob are participating in the following round.

| Property | Value |
|---|---|
| Round | 501 |
| State | `COLLECTING` |
| Alice's wallet | `0xAAA...` |
| Bob's wallet | `0xBBB...` |
| Round wallet | `0xCCC...` |
| Contribution | 2.50 USDC |
| Network | Ethereum Sepolia |
| Funding window | 12:00–12:15 UTC |

The service discovers several finalized blockchain transfers.

| Sender | Recipient | Amount | Time | Eligible? |
|---|---|---:|---|---|
| Alice | Round wallet | 2.50 | 12:03 | Yes |
| Bob | Round wallet | 2.50 | 12:07 | Yes |
| Charlie | Round wallet | 2.50 | 12:08 | No — unauthorized sender |
| Alice | Round wallet | 3.00 | 12:09 | No — incorrect amount |
| Alice | Round wallet | 2.50 | 12:16 | No — late payment |

Specifically, [`valid_deposit`](LOBBY2.md#transfer-evidence-scan-progress-and-deposits) checks that:

- The round is in `COLLECTING`.
- The round isn't on hold.
- The blockchain and token contract are correct.
- The sender matches the authorized contributor.
- The recipient matches the round wallet.
- The amount exactly matches the required contribution.
- The blockchain timestamp falls within the funding window.

Separate database constraints prevent duplicate deposits and counting the same transfer twice.

**The trigger never interacts with Ethereum.** It compares information already recorded in PostgreSQL. The service is responsible for discovering and verifying blockchain transfers.

## 2. What does `valid_payout` do?

It validates outgoing payment instructions.

Suppose Alice wins Round 501.

```text
          Round Wallet
            5.00 USDC
                │
       ┌────────┴────────┐
       ▼                 ▼
     Alice             1F91D
   4.85 USDC         0.15 USDC
```

The [`valid_payout`](LOBBY2.md#decisions-exclusive-outcomes-and-payments) trigger checks the following.

| Payment type | Required recipient | Required amount |
|---|---|---:|
| Award | Winning contributor | 4.85 USDC |
| Fee | Configured treasury | 0.15 USDC |
| Refund | Original contributor | 2.50 USDC |

It also:

- Prevents changing an existing payment's identity, recipient, type, seat or amount.
- Prevents modifying a confirmed payment.
- Verifies that the recorded outbound blockchain transfer matches the payment instruction when confirming it.

Separate foreign keys enforce that the award goes to the winning seat and that award and refund outcomes cannot conflict.

**The trigger never sends money.** The service instructs Circle to execute the transfer and subsequently verifies the result.

Both `valid_deposit` and `valid_payout` could easily be implemented as service functions.

```go
func ValidateDeposit(round Round, transfer Transfer) error
func ValidatePayout(round Round, payout Payout) error
```

## 3. What do I mean by transactions and row locking in PostgreSQL?

I should clarify my earlier wording.

**The service initiates and manages the database transaction. PostgreSQL enforces its guarantees.**

You don't need stored procedures or triggers to accomplish this.

### Transactions

Suppose Bob submits the second endorsement. The service needs to perform several operations.

1. Insert Bob's endorsement.
2. Mark the match as `MATCHED`.
3. Mark the lobby as `MATCHED`.
4. Close both lobby memberships.
5. Create a round.
6. Create a wallet provisioning request.

What happens if the service crashes after step 3?

Without a database transaction, we could end up with a matched lobby that has no corresponding round.

With a [PostgreSQL transaction](https://www.postgresql.org/docs/15/tutorial-transactions.html), all six operations succeed together or are rolled back together.

In Go, conceptually:

```go
tx, err := db.BeginTx(ctx, nil)
if err != nil {
    return err
}
defer tx.Rollback()

// Insert endorsement
// Update match
// Update lobby
// Close memberships
// Create round
// Create wallet request
// Check each operation for errors

return tx.Commit()
```

The actual wallet creation happens asynchronously after the database transaction commits.

### Row locking

Suppose two instances of the 1F91D service receive requests simultaneously.

```text
Service Instance A          Service Instance B
       │                           │
 Alice leaves                Bob endorses
       │                           │
       └───────────┬───────────────┘
                   ▼
                Lobby 101
```

Both instances could read the same lobby state and independently conclude that their respective operations are valid.

We can prevent that using a PostgreSQL [row-level lock](https://www.postgresql.org/docs/15/explicit-locking.html#LOCKING-ROWS).

```sql
BEGIN;

SELECT *
FROM lobbies
WHERE id = $1
FOR UPDATE;
```

If Instance A acquires the lock first:

```text
Instance A                    Instance B
    │                             │
    Acquire lock                  │
    │                             Attempt lock
    │                             │
    Process departure             Waiting...
    Cancel match                  Waiting...
    Reopen lobby                  Waiting...
    │                             │
    Commit                        │
    Release lock ────────────────► Acquire lock
                                  │
                                  Read updated state
                                  Reject endorsement
                                  Release lock
```

Other lobbies remain available for concurrent processing. Ordinary reads can also continue.

Every service instance must follow the same locking convention. Locking a lobby row doesn't automatically prevent unrelated writes to its child tables.

## 4. Could we handle all of this in Go?

Yes. This is the architecture I'd recommend.

```text
Go Service
│
├── API handlers
├── Periodic workers
│
├── Business logic
│   ├── ValidateMembership()
│   ├── ValidateDeposit()
│   ├── ValidatePayout()
│   └── ValidateRoundTransition()
│
└── Database access
    ├── BeginTransaction()
    ├── LockLobby()
    ├── LockRound()
    ├── Commit()
    └── Rollback()
              │
              ▼
          PostgreSQL
```

The reason I'd use PostgreSQL for locking is that a Go `sync.Mutex` only coordinates goroutines within one process.

A PostgreSQL row lock coordinates **every service instance connected to the same database**, even when those instances are running on different machines.

That allows us to keep the business logic entirely in Go, avoid all four triggers if desired, and still safely run multiple instances of 1F91D concurrently.
