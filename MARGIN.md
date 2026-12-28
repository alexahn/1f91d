# Tracking Circle Gas Station Expenses and Profit Margins per Round

Yes. I think this makes a lot of sense. **We can use Circle Gas Station while maintaining our own record of the gas expenses incurred by each round.**

In fact, Circle exposes more transaction fee information than I initially expected. We could collect most of this information through our existing transaction monitoring infrastructure.

## 1. Circle provides transaction fee information

Circle's [Get a transaction API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/get-transaction) provides the following endpoint.

```http
GET /v1/w3s/transactions/{id}
```

The response includes several useful fields.

| Field | Description |
|---|---|
| `id` | Circle transaction identifier |
| `blockchain` | Network where the transaction occurred |
| `walletId` | Circle wallet identifier |
| `txHash` | Blockchain transaction hash |
| `refId` | Our supplied reference identifier |
| `estimatedFee` | Estimated transaction expenses |
| `networkFee` | Network fee in the native currency |
| `networkFeeInUSD` | Network fee expressed in USD |
| `state` | Transaction status |

The `networkFeeInUSD` field is particularly useful because it provides a common currency for comparing expenses across networks.

## 2. We could collect this information through webhooks

Even better, Circle's [outbound transaction webhook](https://developers.circle.com/api-reference/wallets/common/transactions-outbound) includes both `networkFee` and `networkFeeInUSD`.

An illustrative notification might contain:

```json
{
    "notificationType": "transactions.outbound",
    "notification": {
        "outboundTransactionId": "transaction-uuid",
        "blockchain": "BASE",
        "walletId": "wallet-uuid",
        "refId": "payment-submission-uuid",
        "state": "COMPLETE",
        "networkFee": "0.00001",
        "networkFeeInUSD": "0.03",
        "txHash": "0x...",
        "userOpHash": "0x..."
    }
}
```

This means we could collect transaction expenses automatically without necessarily inducing additional API calls.

We would use the transaction API for reconciliation when notifications are missing or incomplete.

## 3. Can we obtain the actual gas used?

Yes, for sponsored EVM transactions there is an additional source of information.

Circle's outbound webhook includes a `userOpHash` field. Using an ERC-4337-compatible RPC provider, we can retrieve the operation receipt using:

```text
eth_getUserOperationReceipt
```

The receipt includes:

| Field | Description |
|---|---|
| `actualGasUsed` | Actual gas units consumed |
| `actualGasCost` | Actual amount paid by the account or Paymaster |
| `paymaster` | Sponsoring smart contract |
| `success` | Whether the operation succeeded |

Source: [ERC-7769 JSON-RPC specification](https://eips.ethereum.org/EIPS/eip-7769).

This distinction is important because multiple smart wallet operations can be bundled into a single blockchain transaction. Using the entire blockchain transaction's gas expense could cause us to overestimate the cost of an individual round.

## 4. Circle Gas Station also provides a dashboard

Circle provides a dashboard for monitoring sponsored transactions.

According to its [Gas Station policy documentation](https://developers.circle.com/wallets/gas-station/policy-management), we can view and filter sponsored transactions for each configured policy.

We could use this dashboard and Circle's invoices to reconcile our internal accounting.

One detail I would verify during integration is whether `networkFeeInUSD` is consistently populated for sponsored transactions and matches the amount Circle ultimately invoices. The public documentation establishes the field's availability, but I couldn't confirm that guarantee or a dedicated per-transaction Gas Station billing API.

I would therefore distinguish estimated, observed and reconciled expenses.

## 5. How much is each round costing us?

Suppose we have our standard two-wallet round.

```text
Alice contributes       100 XYZ
Bob contributes         100 XYZ
                        ───────
Total                   200 XYZ

Winner                  190 XYZ
Judge                     4 XYZ
Platform                  6 XYZ
```

Our current architecture requires four outgoing transfers for a successful ERC-20 round.

Assuming hypothetical transaction expenses:

| Transaction | Network fee | Circle 5% fee | Total |
|---|---:|---:|---:|
| Wallet consolidation | $0.040 | $0.002 | $0.042 |
| Winner payout | $0.060 | $0.003 | $0.063 |
| Judge payout | $0.040 | $0.002 | $0.042 |
| Platform fee collection | $0.040 | $0.002 | $0.042 |
| **Total** | **$0.180** | **$0.009** | **$0.189** |

Circle charges a [5% processing fee on sponsored gas expenses](https://developers.circle.com/wallets/gas-station/billing), plus applicable taxes.

Suppose XYZ is worth $0.12 at settlement.

| Financial metric | Amount |
|---|---:|
| Total round value | $24.00 |
| Platform fee revenue | $0.720 |
| Network expenses | −$0.180 |
| Gas Station processing fee | −$0.009 |
| Allocated wallet expenses | −$0.100 |
| Estimated conversion expenses | −$0.020 |
| **Estimated contribution profit** | **$0.411** |
| **Contribution margin** | **57.08%** |

This example excludes applicable taxes and other general operating expenses. Revenue remains an estimate until we realize the value of the collected XYZ.

## 6. Proposed database design

We already have a [`payment_submissions`](ARCHITECTURE3.md#L2348) table that associates each payment with a round.

I would introduce a separate table for recording transaction expenses.

### `transaction_expenses`

| Field | Type | Description |
|---|---|---|
| `id` | UUID | Expense identifier |
| `round_id` | UUID | Associated round |
| `submission_id` | UUID | Associated payment submission, when applicable |
| `provider_id` | UUID | Wallet provider |
| `network_id` | UUID | Blockchain network |
| `provider_transaction_id` | TEXT | Circle transaction identifier |
| `tx_hash` | TEXT | Blockchain transaction hash |
| `user_op_hash` | TEXT | ERC-4337 operation identifier, when applicable |
| `sponsored` | BOOLEAN | Whether gas was sponsored |
| `gas_used` | NUMERIC | Actual gas units consumed |
| `network_fee_units` | NUMERIC | Native currency expense in base units |
| `network_fee_usd` | NUMERIC | Network expense in USD |
| `sponsorship_fee_usd` | NUMERIC | Provider sponsorship fee |
| `tax_usd` | NUMERIC | Applicable taxes |
| `status` | TEXT | Estimated, observed or reconciled |
| `incurred_at` | TIMESTAMPTZ | Expense timestamp |
| `reconciled_at` | TIMESTAMPTZ | Billing reconciliation timestamp |

We should also capture wallet deployment expenses, failed transactions that consume gas, refunds and other chargeable operations.

Each actual charge should be recorded exactly once, even when Circle delivers duplicate webhook notifications.

### `round_financials`

I would initially implement this as a PostgreSQL view aggregating our underlying financial records.

| Field | Description |
|---|---|
| `round_id` | Round identifier |
| `asset_id` | Contribution asset |
| `pool_value_usd` | Total round value |
| `platform_fee_units` | Platform revenue in the original asset |
| `platform_fee_value_usd` | Reference value of platform revenue |
| `realized_revenue_usd` | Revenue realized through treasury conversion |
| `network_expenses_usd` | Total network expenses |
| `sponsorship_expenses_usd` | Total sponsorship fees |
| `wallet_expenses_usd` | Allocated wallet infrastructure expenses |
| `conversion_expenses_usd` | Allocated exchange expenses |
| `total_expenses_usd` | Combined direct expenses |
| `estimated_profit_usd` | Estimated contribution profit |
| `realized_profit_usd` | Realized contribution profit |

Separating estimated and realized profitability is particularly important because we intend to accumulate platform fees before converting them.

## 7. What metrics should we aggregate?

I would collect financial statistics hourly, daily and monthly, similar to our proposed API usage monitoring.

| Metric | Purpose |
|---|---|
| Average gas expense per round | Establish operating costs |
| Median gas expense per round | Understand typical expenses |
| 95th percentile gas expense | Establish conservative admission thresholds |
| Maximum gas expense | Identify unusual transactions |
| Average revenue per round | Measure monetization |
| Average profit per round | Measure sustainability |
| Percentage of profitable rounds | Measure admission policy effectiveness |
| Refund expenses | Measure unsuccessful round costs |
| Estimated vs. actual gas expenses | Measure estimation accuracy |
| Estimated vs. realized revenue | Measure conversion performance |

We should group these statistics by:

- Network
- Asset
- Denomination
- Wallet provider
- Wallet account type
- Transaction purpose

## 8. We could use these metrics to improve pricing automatically

This is where I think the design becomes particularly interesting.

Instead of indefinitely relying on estimated transaction expenses to establish minimum denominations, we could gradually incorporate our actual historical expenses.

Suppose we observe the following hypothetical costs.

| Network | Average round expense | 95th percentile expense |
|---|---:|---:|
| Base | $0.05 | $0.12 |
| Arbitrum | $0.08 | $0.18 |
| Polygon | $0.03 | $0.08 |
| Ethereum | $2.50 | $6.00 |

Assuming we want our platform fee to cover twice the 95th percentile expense, we could calculate:

```text
Minimum contribution =
    (95th percentile round expense × 2) / 0.06
```

The denominator is 0.06 because we collect 3% of two equal contributions.

| Network | Calculated minimum per participant | With a $10 global floor |
|---|---:|---:|
| Base | $4.00 | $10.00 |
| Arbitrum | $6.00 | $10.00 |
| Polygon | $2.67 | $10.00 |
| Ethereum | $200.00 | $200.00 |

We could feed this information back into the pricing service, subject to sufficient sample sizes, current gas estimates and configurable safety margins.

```text
              Pricing Service
                     │
             Eligible denominations
                     │
                   Rounds
                     │
                  Settlement
                     │
              Expense collection
                     │
              Financial metrics
                     │
              Cost evaluation
                     │
                     └──────► Pricing Service
```

## 9. My recommendation

I would adopt Circle Gas Station together with mandatory transaction expense collection and round-level financial reporting.

This would give us three distinct financial evaluations.

| Stage | Evaluation |
|---|---|
| Admission | Can we reasonably expect this round to be profitable? |
| Settlement | How much did the round actually cost us? |
| Treasury conversion | How much profit did we ultimately realize? |

None of these accounting activities should interfere with an existing round's payout or refund obligations.

**Circle Gas Station can simplify how we pay transaction expenses while our own accounting infrastructure determines whether those expenses are economically sustainable.**

---

# Measuring Monthly Platform Profitability with API Usage and Provider Expenses

Yes. I think this is a sensible simplification for our initial implementation. We can defer the per-round expense accounting proposed in `MARGIN.md` until we have a business reason to introduce it.

I would initially focus on **monthly platform profitability**, with one addition to your proposal. We still need to account for aggregate Gas Station expenses, since wallet provisioning and gas sponsorship are billed separately.

## 1. What information do we actually need?

| Financial metric | Source |
|---|---|
| Platform fees collected | Existing `payouts` table |
| Wallets provisioned | Existing `wallet_provisioning` table |
| Wallet infrastructure expenses | Circle billing |
| Gas sponsorship expenses | Circle Gas Station billing |
| API consumption | Internal API usage counters |
| API subscription expenses | Provider billing |
| Currency conversion expenses | Treasury transactions |

We already possess much of the necessary infrastructure.

## 2. Proposed database design

I would introduce two tables, with slightly different responsibilities from those you suggested.

### `api_usage`

Aggregate API activity hourly across all external providers.

| Field | Type |
|---|---|
| `provider` | TEXT |
| `endpoint` | TEXT |
| `hour` | TIMESTAMPTZ |
| `request_count` | BIGINT |
| `success_count` | BIGINT |
| `failure_count` | BIGINT |
| `rate_limit_count` | BIGINT |
| `credits_consumed` | BIGINT |

This would support Circle, CoinGecko, 0x and any future external API.

Daily and monthly statistics could be derived through SQL aggregation.

### `provider_expenses`

Record aggregate financial expenses associated with each provider and billing period.

| Field | Type |
|---|---|
| `id` | UUID |
| `provider` | TEXT |
| `expense_type` | TEXT |
| `period_start` | DATE |
| `period_end` | DATE |
| `quantity` | NUMERIC |
| `amount_usd` | NUMERIC |
| `status` | TEXT |
| `invoice_reference` | TEXT |
| `created_at` | TIMESTAMPTZ |

Possible expense types:

- `wallet_provisioning`
- `gas_sponsorship`
- `api_subscription`
- `api_overage`
- `exchange_fee`
- `infrastructure`

I would support `estimated` and `reconciled` expense statuses.

This gives us the flexibility to introduce additional providers and expense categories without creating additional tables.

## 3. Do we need a separate `wallet_expenses` table?

I don't think so.

Our existing [`wallet_provisioning`](ARCHITECTURE3.md#L1494) table already records:

- Wallet ID
- Provider ID
- Network ID
- Provisioning state
- Wallet purpose
- Creation timestamp

I would add a `provisioned_at` timestamp recording successful provisioning.

We could then derive monthly provisioning statistics directly from that table.

There is one subtlety. [Circle charges for monthly active wallets](https://help.circle.com/support/en/developer-services-product-fee-schedule?id=kb_article_view&sysparm_article=KB0010546). A wallet created on December 31 and used for settlement on January 1 could count toward both months.

Provisioning counts should therefore provide a useful estimate, with Circle's actual billing providing reconciliation.

## 4. Calculating platform revenue

Our existing [`payouts`](ARCHITECTURE3.md#L2455) table already distinguishes platform revenue using:

```sql
kind = 'maintenance_fee'
AND state = 'confirmed'
```

We would need to capture the USD valuation of each collected platform fee at the time of receipt.

For example:

| Round | Platform fee | Reference price | Revenue |
|---|---:|---:|---:|
| R1 | 0.60 USDC | $1.00 | $0.60 |
| R2 | 6 XYZ | $0.12 | $0.72 |
| R3 | 0.001 ETH | $3,000 | $3.00 |
| **Total** | | | **$4.32** |

This would allow us to distinguish estimated revenue from revenue subsequently realized through treasury conversion.

## 5. Monthly profitability report

Suppose we have the following hypothetical monthly activity.

| Operational metric | Quantity |
|---|---:|
| Completed rounds | 10,000 |
| Wallets provisioned | 20,000 |
| CoinGecko API calls | 9,000 |
| Circle API calls | 150,000 |
| 0x API calls | 25,000 |

Our financial report might look like this.

| Financial metric | Amount |
|---|---:|
| Platform fee revenue | $6,000 |
| Circle wallet expenses | −$835 |
| Circle Gas Station expenses | −$450 |
| CoinGecko subscription | −$35 |
| Exchange expenses | −$50 |
| Server infrastructure | −$150 |
| **Total expenses** | **$1,520** |
| **Estimated operating profit** | **$4,480** |
| **Estimated operating margin** | **74.67%** |

*Illustrative figures, excluding taxes and other unrecorded operating expenses.*

We could derive this through a PostgreSQL view called `monthly_financials`.

## 6. What do we lose by simplifying?

We would initially have limited visibility into:

- Profitability by individual round.
- Profitability by denomination.
- Profitability by network.
- Profitability by asset.
- Actual versus estimated gas expenses per round.

I think these are acceptable limitations during the initial launch, although aggregate profitability could conceal losses on particular networks.

## 7. My recommendation

I would initially implement:

| Component | Implementation |
|---|---|
| `wallet_provisioning` | Existing table with `provisioned_at` |
| `payouts` | Existing table with associated USD valuations |
| `api_usage` | New table |
| `provider_expenses` | New table |
| `monthly_financials` | PostgreSQL view |
| `transaction_expenses` | Defer |
| `round_financials` | Defer |

I would still preserve Circle's transaction identifiers and fee information from incoming webhooks wherever available, since this could allow us to introduce detailed historical expense analysis later without additional API calls.

**Initially, the most important financial question is whether the platform as a whole is profitable.** Once we have sufficient transaction volume, we can introduce more granular accounting to understand which networks, assets and denominations are contributing to or detracting from that profitability.

---

# Tracking Transaction Expenses and Reconciling Circle Gas Station Invoices

Yes. I would retain `transaction_expenses` in our initial implementation. My previous recommendation to defer it assumed that aggregate billing information would be sufficient, but that would leave us dependent on Circle's billing cycle to determine our profitability.

## 1. Does Circle provide a Gas Station balance API?

**I couldn't find a publicly documented API for retrieving the current Gas Station balance, accumulated charges or remaining sponsorship allowance.**

Circle Gas Station operates on a postpaid billing model. We don't deposit money into a gas account beforehand.

According to [Circle's official fee schedule](https://help.circle.com/support/en/developer-services-product-fee-schedule?id=kb_article_view&sysparm_article=KB0010546):

- Circle accumulates network transaction expenses.
- Circle adds a 5% processing fee and applicable taxes.
- The default invoicing threshold is $100.
- Outstanding balances exceeding 120% of the payment threshold can result in sponsorship suspension.

Circle also provides a [Gas Station dashboard](https://developers.circle.com/wallets/gas-station/policy-management) where we can view sponsored transactions and configure spending limits.

However, we would benefit from maintaining our own running expense totals independently.

## 2. How do we collect gas expenses?

Fortunately, we already need to monitor outgoing transactions through Circle's API and webhooks.

Circle exposes the following information through its [outbound transaction notifications](https://developers.circle.com/api-reference/wallets/common/transactions-outbound).

| Field | Purpose |
|---|---|
| `outboundTransactionId` | Identify the transaction |
| `walletId` | Identify the sending wallet |
| `blockchain` | Identify the network |
| `networkFee` | Network expense in native currency |
| `networkFeeInUSD` | Network expense in USD |
| `userOpHash` | Identify an ERC-4337 operation |
| `txHash` | Identify the blockchain transaction |

We could collect these fields automatically as part of our existing transaction processing.

For missing information, we could use the [Get a transaction API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/get-transaction).

```http
GET /v1/w3s/transactions/{id}
```

We should verify during integration that sponsored transactions consistently populate the fee fields and reconcile them against Circle's actual invoices.

## 3. A simplified `transaction_expenses` table

I would simplify the table we previously proposed in [MARGIN.md](MARGIN.md#L143).

| Field | Type | Description |
|---|---|---|
| `id` | UUID | Expense identifier |
| `submission_id` | UUID | Associated payment submission, if applicable |
| `provider_id` | UUID | Wallet provider |
| `network_id` | UUID | Blockchain network |
| `provider_transaction_id` | TEXT | Provider transaction identifier |
| `network_fee_units` | NUMERIC | Native currency expense |
| `network_fee_usd` | NUMERIC | Network expense in USD |
| `sponsorship_fee_usd` | NUMERIC | Gas sponsorship expense |
| `incurred_at` | TIMESTAMPTZ | Expense timestamp |
| `created_at` | TIMESTAMPTZ | Record creation timestamp |

We could derive the round and transaction purpose through the associated `payment_submissions` record.

We should also retain chargeable failed transactions and prevent duplicate expense records when webhooks are redelivered. Missing fee information should remain unknown until reconciled.

## 4. Estimating our Gas Station bill

Suppose we aggregate the following hypothetical expenses during the current month.

| Network | Transactions | Network fees | Circle fees | Total |
|---|---:|---:|---:|---:|
| Ethereum | 50 | $30.00 | $1.50 | $31.50 |
| Base | 2,000 | $20.00 | $1.00 | $21.00 |
| Arbitrum | 1,000 | $15.00 | $0.75 | $15.75 |
| Polygon | 500 | $5.00 | $0.25 | $5.25 |
| **Total** | **3,550** | **$70.00** | **$3.50** | **$73.50** |

Assuming no previous unpaid charges, payments or taxes, we could estimate:

| Metric | Amount |
|---|---:|
| Gas Station expenses | $73.50 |
| Default invoicing threshold | $100.00 |
| Estimated amount until next invoice | $26.50 |

We could maintain this information in real time without repeatedly querying Circle for a balance. The actual outstanding balance would also require tracking invoices and payments.

## 5. Revised database architecture

I would now recommend three tables.

| Table | Responsibility |
|---|---|
| `api_usage` | Hourly API consumption statistics |
| `transaction_expenses` | Individual blockchain transaction expenses |
| `provider_expenses` | Provider invoices, subscriptions and other aggregate expenses |

Alongside our existing tables:

| Table | Responsibility |
|---|---|
| `wallet_provisioning` | Wallet creation statistics |
| `payment_submissions` | Outgoing transaction tracking |
| `payouts` | Platform fee revenue |

And two PostgreSQL views:

| View | Responsibility |
|---|---|
| `daily_financials` | Daily revenue, expenses and estimated profit |
| `monthly_financials` | Monthly revenue, expenses and estimated profit |

We would reconcile the accumulated `transaction_expenses` against Circle's Gas Station invoices in `provider_expenses`, taking care to count the gas expense only once.

## 6. My recommendation

I would retain the simplified monthly profitability approach while collecting individual transaction expenses from the beginning.

This gives us several advantages:

- Real-time gas expenditure estimates.
- Independent monitoring of Gas Station usage.
- Daily and monthly profitability estimates.
- Historical gas expenses by network.
- The ability to introduce per-round profitability reporting later.
- Independent reconciliation of Circle invoices.

**We can defer granular financial reporting while still collecting the underlying financial data.** That gives us a relatively simple initial implementation without sacrificing the information we will need as the platform grows.

---

# Atomic API Usage Counters and Concurrent Updates in PostgreSQL

## Recording API usage independently of business transactions

Yes, on both counts. PostgreSQL supports atomic increments natively, and I would execute API usage collection independently of our business transactions.

### 1. Atomic increments in PostgreSQL

PostgreSQL already supports atomic increments through an ordinary `UPDATE` statement.

```sql
UPDATE api_usage
SET request_count = request_count + 1
WHERE provider = 'coingecko'
  AND endpoint = '/simple/token_price'
  AND hour = date_trunc('hour', now());
```

If 100 concurrent goroutines execute this statement against an existing row, and all transactions succeed, the counter increases by exactly 100.

PostgreSQL handles the necessary row locking internally. We don't need a Go mutex, an explicit `SELECT FOR UPDATE` or a distributed lock.

### 2. What if the row doesn't exist yet?

Since we are aggregating API usage hourly, the first API call of every hour will need to create a new record.

PostgreSQL provides an atomic operation for this through [`INSERT ... ON CONFLICT DO UPDATE`](https://www.postgresql.org/docs/15/sql-insert.html), commonly called an **UPSERT**.

I would define our initial table as follows.

```sql
CREATE TABLE api_usage (
    provider          text NOT NULL,
    endpoint          text NOT NULL,
    hour              timestamptz NOT NULL,
    request_count     bigint NOT NULL DEFAULT 0,
    success_count     bigint NOT NULL DEFAULT 0,
    failure_count     bigint NOT NULL DEFAULT 0,
    rate_limit_count  bigint NOT NULL DEFAULT 0,
    credits_consumed  bigint NOT NULL DEFAULT 0,

    PRIMARY KEY (provider, endpoint, hour)
);
```

We could then execute a single statement after each API request.

```sql
INSERT INTO api_usage AS u (
    provider, endpoint, hour, request_count,
    success_count, failure_count,
    rate_limit_count, credits_consumed
)
VALUES (
    $1, $2, date_trunc('hour', $3::timestamptz, 'UTC'), 1,
    $4, $5, $6, $7
)
ON CONFLICT (provider, endpoint, hour) DO UPDATE
SET request_count    = u.request_count + 1,
    success_count    = u.success_count + EXCLUDED.success_count,
    failure_count    = u.failure_count + EXCLUDED.failure_count,
    rate_limit_count = u.rate_limit_count + EXCLUDED.rate_limit_count,
    credits_consumed = u.credits_consumed + EXCLUDED.credits_consumed;
```

The parameters would represent:

| Parameter | Description |
|---|---|
| `$1` | Provider identifier |
| `$2` | Normalized endpoint |
| `$3` | API request timestamp |
| `$4` | 1 if successful, otherwise 0 |
| `$5` | 1 if unsuccessful, otherwise 0 |
| `$6` | 1 if rate-limited, otherwise 0 |
| `$7` | API credits consumed |

All counters are incremented atomically within the same statement.

### 3. Independent transactions

Your reasoning is correct.

Suppose we execute the following sequence:

```text
BEGIN
    Create lobby
    Request CoinGecko price
    Increment API usage
    Validate denomination
    Validation fails
ROLLBACK
```

The API usage increment would be rolled back, even though CoinGecko already consumed an API credit.

That would produce inaccurate statistics.

Fortunately, PostgreSQL automatically executes an individual statement within its own implicit transaction when it is issued outside an explicit transaction.

[PostgreSQL transaction documentation](https://www.postgresql.org/docs/15/tutorial-transactions.html)

Therefore, we don't even need to explicitly issue `BEGIN` and `COMMIT` for API usage collection.

### 4. Implementation in Go

Assuming we use `pgxpool`, I would have the API usage collector retain a reference to the database connection pool.

```go
type UsageCollector struct {
    db *pgxpool.Pool
}
```

The collector would execute its increment directly through the pool.

```go
_, err := c.db.Exec(ctx, incrementUsageSQL,
    provider,
    endpoint,
    requestedAt,
    success,
    failure,
    rateLimited,
    credits,
)
```

The important distinction is which database interface we use.

| Method | Transaction behavior |
|---|---|
| `tx.Exec()` | Participates in the existing transaction |
| `pool.Exec()` | Executes independently through the connection pool |

The [pgxpool documentation](https://pkg.go.dev/github.com/jackc/pgx/v5/pgxpool#Pool.Exec) confirms that `Exec` acquires a connection, executes the statement and returns the connection to the pool.

Our existing architecture already places external API calls outside business transactions. I would preserve that approach.

```text
External API request
        │
        ▼
Receive response or error
        │
        ▼
Atomic API usage increment
(independently committed)
        │
        ▼
Business transaction
        │
   ┌────┴────┐
   │         │
 COMMIT   ROLLBACK
```

Either outcome preserves the committed API usage increment.

### 5. Where should we implement usage collection?

I would implement this in a shared HTTP transport within our Go monolith.

```text
           Pricing Service
           Wallet Service
           Exchange Service
                  │
                  ▼
          HTTP Instrumentation
                  │
         ┌────────┴────────┐
         │                 │
    External API      Usage Collector
         │                 │
    CoinGecko          PostgreSQL
    Circle             api_usage
    0x
```

This would ensure that every external HTTP request is accounted for, including failed requests, retries and rate-limited requests.

Individual services would have no responsibility for manually incrementing their usage counters.

### 6. What happens if usage collection fails?

I would establish the following initial policy.

- Use an independent, short-lived context for recording usage so caller cancellation doesn't automatically cancel the increment.
- Log and monitor usage collection failures.
- Avoid interrupting payouts or refunds because statistics collection failed.
- Reconcile internal statistics against provider dashboards.

An independent transaction protects us against business transaction rollbacks. It cannot guarantee that every external request is recorded if the application crashes or PostgreSQL becomes unavailable. Blindly retrying an increment after an ambiguous database timeout can also double-count it.

If we eventually require exactly-once accounting, we could introduce durable request identifiers and deduplication.

### 7. My recommendation

I would start with **one atomic PostgreSQL UPSERT per external API request, executed independently through the connection pool**.

At our anticipated initial request volume, this should be perfectly reasonable. We can introduce in-memory aggregation and periodic batch writes later if database contention becomes measurable.

I tested the proposed UPSERT using PGlite, including counter accumulation, hourly rollover and preservation across a subsequent business transaction rollback. All passed. Concurrent increment safety follows from PostgreSQL's documented UPSERT guarantees.

## How PostgreSQL handles concurrent increments and row locks

You're correct that the row is locked while it is being updated. However, **PostgreSQL automatically makes the second transaction wait until the first transaction releases its lock.** It already provides the queuing behavior you're describing.

### 1. What happens when two goroutines execute concurrently?

Suppose `request_count` is initially `100`, and two goroutines simultaneously execute:

```sql
UPDATE api_usage
SET request_count = request_count + 1
WHERE provider = 'coingecko'
  AND endpoint = '/simple/token_price'
  AND hour = date_trunc('hour', now());
```

Under PostgreSQL's default isolation level, `READ COMMITTED`, the following happens.

| Step | Goroutine A | Goroutine B | Committed count |
|---|---|---|---:|
| 1 | Executes UPDATE | Executes UPDATE | 100 |
| 2 | Acquires row lock | Waiting | 100 |
| 3 | Increments to 101 | Waiting | 100 |
| 4 | Commits and releases lock | Waiting ends | 101 |
| 5 | | Acquires row lock | 101 |
| 6 | | Increments to 102 | 101 |
| 7 | | Commits and releases lock | 102 |

Both operations succeed.

The important detail is that PostgreSQL applies the second increment to the **updated version of the row** after the first transaction commits.

This behavior is explicitly documented in [PostgreSQL's transaction isolation documentation](https://www.postgresql.org/docs/15/transaction-iso.html).

### 2. What if 1,000 goroutines execute simultaneously?

Conceptually, PostgreSQL manages the contention like this.

```text
Goroutine 1 ──────┐
Goroutine 2 ──────┤
Goroutine 3 ──────┤
Goroutine 4 ──────┤
       ...        ├────► PostgreSQL
Goroutine 999 ────┤          │
Goroutine 1000 ───┘          ▼
                       Row lock
                           │
                      Increment
                           │
                        Commit
                           │
                     Release lock
                           │
                      Next waiter
```

Assuming all 1,000 statements successfully commit:

```text
Initial request_count     100
Concurrent increments   1,000
                        ─────
Final request_count     1,100
```

PostgreSQL serializes conflicting updates to the same row. Updates to independent rows can proceed concurrently.

### 3. When would we actually lose increments?

We could lose increments if we implemented the operation using separate reads and writes in Go.

For example:

```go
count := getRequestCount()
count++
setRequestCount(count)
```

This introduces a race condition.

| Step | Goroutine A | Goroutine B |
|---|---|---|
| 1 | Reads 100 | |
| 2 | | Reads 100 |
| 3 | Calculates 101 | |
| 4 | | Calculates 101 |
| 5 | Writes 101 | |
| 6 | | Writes 101 |

The final count would be 101, even though two increments occurred.

Keeping the arithmetic inside the SQL statement prevents this lost update.

```sql
SET request_count = request_count + 1
```

### 4. Does this also apply to UPSERT?

Yes. This is why I recommend using PostgreSQL's `ON CONFLICT DO UPDATE` operation for our API usage collection.

```sql
INSERT INTO api_usage (
    provider,
    endpoint,
    hour,
    request_count
)
VALUES (
    $1,
    $2,
    date_trunc('hour', now()),
    1
)
ON CONFLICT (provider, endpoint, hour)
DO UPDATE SET
    request_count = api_usage.request_count + 1;
```

This also handles the situation where two goroutines attempt to create the first record of a new hour simultaneously.

| Step | Goroutine A | Goroutine B |
|---|---|---|
| 1 | Attempts INSERT | Attempts INSERT |
| 2 | Inserts record | Waits for conflicting transaction |
| 3 | Commits with count 1 | Detects conflict |
| 4 | | Increments count to 2 |
| 5 | | Commits |

PostgreSQL explicitly guarantees the atomic insert-or-update behavior of this operation, even under high concurrency, provided there are no independent errors.

[PostgreSQL INSERT documentation](https://www.postgresql.org/docs/15/sql-insert.html)

### 5. Are there circumstances where the operation could fail?

Yes. Waiting for a row lock does not guarantee unconditional success.

| Circumstance | Behavior |
|---|---|
| Row locked by another transaction | Wait |
| Lock released normally | Continue |
| Lock timeout exceeded | Error |
| Statement timeout exceeded | Error |
| Deadlock detected | One transaction is aborted |
| Database connection lost | Error or uncertain outcome |
| `REPEATABLE READ` serialization conflict | Error |
| `SERIALIZABLE` serialization conflict | Error |

By default, PostgreSQL waits indefinitely for conflicting row locks to be released, assuming no deadlock or applicable timeout.

[PostgreSQL row-level locking documentation](https://www.postgresql.org/docs/15/explicit-locking.html)

### 6. My recommendation for 1F91D

I would use the following configuration and implementation strategy.

| Property | Recommendation |
|---|---|
| Operation | `INSERT ... ON CONFLICT DO UPDATE` |
| Isolation level | `READ COMMITTED` |
| Transaction | Independent implicit transaction |
| Connection | PostgreSQL connection pool |
| Explicit row locking | Unnecessary |
| Go mutex | Unnecessary |
| Application-level increment queue | Unnecessary initially |
| Aggregation interval | Hourly |

We could introduce application-level batching later if we encounter significant database contention.

**PostgreSQL already provides the concurrency control we need for atomic counter increments.** We can safely run multiple goroutines and even multiple instances of our Go monolith against the same PostgreSQL database without implementing our own locking or queuing mechanism for these counters.
