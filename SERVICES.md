# Caching and Background Workers for Price, Liquidity and Gas Services

Yes. I think this is a good design for 1F91D. I particularly like separating polling from the price service and giving all three services a consistent caching strategy.

I would make a few refinements.

## 1. Services

Each service should be an independent Go package with its own in-memory cache, expiration policy and refresh mechanism.

| Service | Cache key | Source on cache miss or expiration | Suggested cache lifetime |
|---|---|---|---|
| Price | Asset | PostgreSQL | 5 minutes |
| Liquidity | Asset pair, network and amount | 0x Swap API | 1 minute |
| Gas | Asset, payment route and operation | PostgreSQL transaction history | 15 minutes |

These are initial, configurable cache lifetimes.

All three services would follow the same general pattern.

```text
Request
   │
   ▼
Check local memory
   │
   ├── Fresh ──────────────► Return cached result
   │
   └── Missing or expired
            │
            ▼
       Retrieve data
            │
            ▼
       Update cache
            │
            ▼
       Return result
```

I'd also use Go's `singleflight` package to ensure that 100 simultaneous requests for the same expired entry cause only one refresh per application instance.

## 2. Workers

I agree with having two classes of workers.

| Worker class | Behavior | Examples |
|---|---|---|
| Singleton | One active instance across the deployment | Price polling, currency catalog synchronization |
| Concurrent | Multiple instances processing independent jobs | Deposits, payouts, refunds, judgments, wallet provisioning |

I would coordinate singleton workers through PostgreSQL using renewable leases and generation numbers. Every application instance could attempt to acquire leadership, allowing another instance to take over automatically after a failure.

Concurrent workers could continue using the PostgreSQL `FOR UPDATE SKIP LOCKED` approach already described in our architecture.

I'd implement these as two execution strategies in a common worker framework.

## 3. Price service

Your proposed approach fits our existing [reference price schedule](ARCHITECTURE4.md#reference-price-schedule) very well.

```text
CoinGecko
    │
    ▼
Price Worker (singleton)
    │
    ▼
PostgreSQL
    │
    ├──► Price Service — Instance A
    ├──► Price Service — Instance B
    └──► Price Service — Instance C
```

The price service would never contact CoinGecko directly. This makes external API consumption predictable regardless of how many application instances we run.

I would distinguish three configuration parameters.

| Parameter | Suggested initial value |
|---|---:|
| Worker polling interval | 1 hour |
| Local cache lifetime | 5 minutes |
| Maximum acceptable price age | 75 minutes |

This gives the worker some tolerance for delayed responses and retries.

If PostgreSQL has no sufficiently recent price, the service should enqueue a refresh request and return a pending result. Reading an old database record must never renew its underlying validity.

## 4. Liquidity service

The most important refinement here is that **liquidity depends on the amount being exchanged**.

Consider these hypothetical results.

| Amount sold | Reference value | Minimum proceeds | Recoverability |
|---|---:|---:|---:|
| 10 XYZ | $10 | $9.99 | 99.9% |
| 100 XYZ | $100 | $99.50 | 99.5% |
| 1,000 XYZ | $1,000 | $960 | 96% |
| 10,000 XYZ | $10,000 | $7,500 | 75% |

Each amount needs its own cache entry.

I would use the [0x Swap API](https://docs.0x.org/evm/0x-swap-api/guides/swap-tokens-with-0x-swap-api) `/price` endpoint for indicative liquidity checks on supported networks, preserving `/quote` for final executable conversion checks.

The service should return the expected proceeds and minimum proceeds, leaving the admission service to determine whether recoverability meets our requirements.

## 5. Gas service

I like your idea of using the last *n* rounds. It builds directly on our research in [GAS2.md](GAS2.md#7-using-our-own-historical-transaction-data).

I would initially use the **last 100 comparable rounds within the previous 30 days** and calculate several statistics.

| Metric | Purpose |
|---|---|
| Average transaction cost | Expected operating expense |
| Median transaction cost | Typical expense |
| 95th-percentile transaction cost | Conservative budgeting |
| Average gas consumed | Detect changes in execution requirements |
| Sample count | Assess confidence |

For ordinary EVM transactions, calculate each transaction's actual execution cost individually.

```text
transaction_cost = gas_used × effective_gas_price

average_cost = sum(transaction_costs) / transaction_count
```

For sponsored smart accounts, use the individual operation's `actualGasCost` where available, since a blockchain transaction can contain multiple unrelated operations. [ERC-7769](https://eips.ethereum.org/EIPS/eip-7769)

I would also calculate total costs per round by summing its individual transactions, keeping payouts and refunds separate.

There are two important exceptions.

- **New assets** have no historical data. Use our existing Anvil and provider estimation strategy until sufficient observations accumulate.
- **Current network congestion** can differ substantially from historical averages. Retain live fee estimation before submitting actual transactions.

Historical expenses are particularly useful for determining which denominations we should offer.

## 6. Recommended Go structure

```text
internal/
├── price/
│   ├── service.go
│   ├── repository.go
│   └── coingecko.go
├── liquidity/
│   ├── service.go
│   └── zerox.go
├── gas/
│   ├── service.go
│   ├── repository.go
│   └── estimator.go
├── admission/
│   └── service.go
├── cache/
│   └── cache.go
└── worker/
    ├── worker.go
    ├── singleton.go
    ├── concurrent.go
    ├── price.go
    ├── settlement.go
    └── refund.go
```

The admission service would consume all three services.

```text
                Admission Service
                        │
          ┌─────────────┼─────────────┐
          ▼             ▼             ▼
       Price        Liquidity        Gas
       Service       Service       Service
          │             │             │
          ▼             ▼             ▼
      PostgreSQL     0x API       PostgreSQL
```

I would keep the eligibility rules, minimum contribution requirements, recoverability thresholds and profitability calculations in the admission service. Each underlying service would simply supply the information needed to make those decisions.

**Overall, I would adopt your design.** It fits our modular monolith, supports horizontal scaling, minimizes external API consumption and avoids introducing another infrastructure dependency such as Redis. PostgreSQL and local memory should be sufficient initially.

I would also preserve our existing architectural guarantee that once a round starts accepting contributions, failures in these three services cannot prevent settlement or refunds.

## 7. Revised cache keys for price, liquidity and gas services

Yes, the `assets` table already includes `network_id`, and you're right that my original table was inconsistent.

### 1. Does an asset already identify its network?

Yes. In [ARCHITECTURE4.md](ARCHITECTURE4.md#L1619), we have:

```sql
CREATE TABLE assets (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    network_id     uuid NOT NULL,
    family         text NOT NULL,
    symbol         text NOT NULL,
    name           text NOT NULL,
    asset_type     text NOT NULL,
    token_address  payment_address,
    decimals       smallint NOT NULL,
    ...
);
```

For example, these are three distinct assets.

| Asset ID | Symbol | Network |
|---|---|---|
| A1 | USDC | Ethereum |
| A2 | USDC | Base |
| A3 | USDC | Solana |

Consequently, **we can omit network from all three cache keys** because `asset_id` already determines the network.

We still need the network when communicating with external providers, but we can derive it from the asset.

### 2. Why does liquidity require an asset pair?

Liquidity describes our ability to exchange one asset for another. The destination asset influences the result.

For example, consider three hypothetical swaps on Ethereum.

| Sell asset | Buy asset | Sell amount | Recoverability |
|---|---|---:|---:|
| XYZ | USDC | 100 | 99.8% |
| XYZ | ETH | 100 | 99.2% |
| XYZ | USDT | 100 | 97.5% |

All three involve the same input asset and amount, yet they have different liquidity.

Our architecture also requires two independent liquidity checks.

- **Contribution liquidity** checks whether a contribution can be converted into USDC.
- **Maintenance-fee liquidity** checks whether the platform fee can be converted into the configured treasury currency.

Those destination assets could differ.

If we always exchanged into USDC, we could simplify the cache key to `(asset_id, amount)`. Given our configurable treasury currency, I would retain `(sell_asset_id, buy_asset_id, amount)` along with any swap-specific settings that affect the result.

### 3. What do I mean by payment route?

A payment route describes how we execute a payment for an asset.

For example, the same Ethereum USDC transfer could theoretically be executed through different wallet configurations.

| Asset | Provider | Account type | Gas funding |
|---|---|---|---|
| Ethereum USDC | Circle | Smart Contract Account | Sponsored |
| Ethereum USDC | Circle | Externally Owned Account | Direct |
| Ethereum USDC | Another provider | Smart Contract Account | Direct |

These configurations can have different transaction costs, even though the asset and network are identical.

Our existing `route_policies` table captures these distinctions through its provider mapping, funding mode, settlement method and batching configuration.

### 4. What do I mean by operation?

An operation is the purpose of the transaction being performed.

We already distinguish these in the `payment_submissions.purpose` column.

| Operation | Description |
|---|---|
| `consolidate` | Combine the two contributors' funds |
| `award` | Pay the winner |
| `maintenance_fee` | Pay the platform |
| `judge_fee` | Pay the judge |
| `award_and_fees` | Execute combined payments |
| `refund` | Return a contributor's funds |

Different operations may consume different amounts of gas. For example, a combined three-recipient payout could consume substantially more gas than a single refund.

However, **if our objective is to determine the average cost of an entire round, we don't necessarily need operation in the cache key.**

We could instead cache a structure containing all the relevant statistics for that asset and payment route.

```go
type GasStatistics struct {
    AverageConsolidationCost Money
    AveragePayoutCost        Money
    AverageRefundCost        Money
    AverageRoundCost         Money
    P95RoundCost             Money
    SampleCount              int
    UpdatedAt                time.Time
}
```

### 5. My revised recommendation

I would simplify the original table as follows.

| Service | Cache key | Source on cache miss or expiration | Suggested cache lifetime |
|---|---|---|---|
| Price | `asset_id` | PostgreSQL | 5 minutes |
| Liquidity | `sell_asset_id`, `buy_asset_id`, `amount`, swap context | 0x Swap API | 1 minute |
| Gas | `route_policy_id` | PostgreSQL transaction history | 15 minutes |

Since `route_policy_id` already identifies the asset, network and payment configuration, it is sufficient for retrieving statistics grouped by route.

We could still expose a simple `GetGas(assetID)` method that internally resolves the active payment route.

This keeps the interfaces simple while ensuring that we don't accidentally combine historical transaction costs from incompatible payment configurations.
