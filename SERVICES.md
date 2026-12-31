# Caching and Background Workers for Price, Liquidity and Gas Services

Yes. I think this is a good design for 1F91D. I particularly like separating polling from the price service and giving all three services a consistent caching strategy.

I would make a few refinements.

## 1. Services

Each service should be an independent Go package with its own in-memory cache, expiration policy and refresh mechanism.

| Service | Cache key | Source on cache miss or expiration | Suggested cache lifetime |
|---|---|---|---|
| Price | `asset_id` | PostgreSQL | 5 minutes |
| Liquidity | `sell_asset_id`, `buy_asset_id`, `sell_units` | [0x Swap API](#10-0x-swap-api-defaults-and-the-liquidity-cache-key) | 15 minutes |
| Gas | [`asset_id`](#8-gas-cost-history-across-route-policy-changes) | PostgreSQL transaction history | 15 minutes |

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

### Estimating settlement costs by outcome

Use the **latest 100 comparable rounds across all available history**. Include `COMPLETED`, `REFUNDED` and eligible [`SETTLED_WITH_SKIPS` rounds](ARCHITECTURE5.md#comparable-gas-history). Require [compatible execution settings](#8-gas-cost-history-across-route-policy-changes) and a finalized execution cost before applying the configurable sample limit. A round in [`FINALIZING`](ARCHITECTURE5.md#finalizing-a-round) still occupies capacity and contributes no sample. A rolling 30-day view can help monitor costs. Inactive assets keep their older observations.

For `SETTLED_WITH_SKIPS`, require positive measured gas usage or, on Solana, a positive measured network fee. Ignore skipped submissions and exceptional returns. If both consolidation and payout were skipped, the round contributes no sample. Defer rounds with missing usage evidence.

[Currency ramping](ARCHITECTURE5.md#currency-ramping) counts every `COMPLETED` and `REFUNDED` round. A `SETTLED_WITH_SKIPS` round counts once when [`rounds.cached_pool_cost_usd`](ARCHITECTURE5.md#cached-pool-cost) is positive. The ramp uses lifetime history across routes. The finalization guard requires coverage for every executed pool step. Read the cached amount directly for USD costs and use individual receipts for gas units, usage checks and diagnostics.

Refunds usually cost less than a successful settlement. Averaging raw costs would lower the estimate whenever refunds became more frequent, even if settlement costs stayed constant. Apply a multiplier to each round’s total to estimate what a successful settlement would have cost. This lets infrequently traded assets use refund history as well as successful rounds.

#### Initial multipliers for Ethereum USDC

The [gas planning estimates](GAS2.md#gas-for-a-complete-round) assume two fresh Circle smart contract accounts and [batched payouts](ARCHITECTURE4.md#circle-payout-batch). A double refund sends one transfer from each wallet.

| Round outcome | Estimated gas | Multiplier | Normalized gas |
|---|---:|---:|---:|
| Successful settlement | 800,000 | 1.0 | 800,000 |
| Single refund | 360,000 | 2.2 | 792,000 |
| Double refund | 720,000 | 1.1 | 792,000 |
| `SETTLED_WITH_SKIPS` with measured usage | Actual gas used | 2.0 | Twice the actual gas used |

Both refund multipliers bring the estimate to 792,000 gas, 1% below the planned 800,000. For `SETTLED_WITH_SKIPS`, double the measured total whether only consolidation ran, only the payout ran or one of two refunds ran. A paid refund alongside a skip uses 2.0 alone. Calibrate these assumptions per route, especially for unbatched payouts.

#### Calculation and reporting

The cached execution cost includes actual network and sponsorship charges for paid attempts and retries. An atomic batch incurs one charge even when it covers three recipients. Apply the multiplier once to the round total. Estimate full-round gas units separately using the same multiplier. Each sampled round carries equal weight.

```text
round_cost = rounds.cached_pool_cost_usd
normalized_round_cost = round_cost × outcome_multiplier
estimated_round_cost = sum(normalized_round_costs) / sample_count
```

**Preserve actual expenses.** Use normalized costs only to estimate successful settlement costs. Use the original charges for financial reporting and profitability calculations. Retain the actual mean, median and 95th percentile by outcome for calibration and [reserve planning](ARCHITECTURE4.md#reserve-before-spending). Refunds earn no maintenance revenue.

For ordinary EVM transactions, execution cost is `gas_used × effective_gas_price`. Include any separately charged rollup data fee once. For sponsored smart accounts, use the individual operation's [`actualGasCost`](https://eips.ethereum.org/EIPS/eip-7769) when available. A bundled transaction may include unrelated operations.

Record the sample count and the oldest and newest completion times. For diagnostics, retain the mean, median and 95th percentile of individual transaction costs. Track average gas consumed separately from gas prices to distinguish changes in execution requirements from changes in network prices. See [historical transaction analysis](GAS2.md#7-using-our-own-historical-transaction-data).

If the combined sample is empty or insufficient, use a provider estimate such as Circle’s `estimateFee` or an applicable Anvil simulation. Keep [live fee checks](ARCHITECTURE4.md#circle-gas-station) before commitment and submission even when the historical sample is full.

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

All three services use network-specific asset IDs. The same convention applies to price, liquidity and gas.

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

Keep the [normalized settlement estimate](#estimating-settlement-costs-by-outcome) and the actual costs by outcome in one cache entry for the asset and payment route. The operation and outcome do not need separate cache keys.

```go
type RoundCostStatistics struct {
    AverageRoundCost Money
    MedianRoundCost  Money
    P95RoundCost     Money
    SampleCount      int
    OldestRoundAt    time.Time
    NewestRoundAt    time.Time
}

type GasStatistics struct {
    AverageConsolidationCost Money
    AveragePayoutCost        Money
    NormalizedSettlement     RoundCostStatistics
    ActualSettlement         RoundCostStatistics
    ActualSingleRefund       RoundCostStatistics
    ActualDoubleRefund       RoundCostStatistics
    ActualSettledWithSkips   RoundCostStatistics
    UpdatedAt                time.Time
}
```

### 5. My revised recommendation

I would simplify the original table as follows.

| Service | Cache key | Source on cache miss or expiration | Suggested cache lifetime |
|---|---|---|---|
| Price | `asset_id` | PostgreSQL | 5 minutes |
| Liquidity | `sell_asset_id`, `buy_asset_id`, `sell_units` | [0x Swap API](#10-0x-swap-api-defaults-and-the-liquidity-cache-key) | 15 minutes |
| Gas | `asset_id` | PostgreSQL transaction history | 15 minutes |

The gas service exposes `GetGas(assetID)` and resolves the active payment route internally. Each asset has one cache entry. The service checks that the cached statistics apply to the selected route before returning them.

## 8. Gas cost history across route policy changes

**Use `asset_id` as the gas cache key.** Changing a business eligibility rule should preserve access to comparable transaction history.

### Why filtering by route policy loses useful observations

The [route policy schema](ARCHITECTURE4.md#market-evidence-and-route-policy) makes the recoverability threshold immutable. Changing it creates a new policy. Consider two successive policies for the same asset.

| Parameter | Policy 1 | Policy 2 |
|---|---|---|
| Asset | Ethereum USDC | Ethereum USDC |
| Provider | Circle | Circle |
| Account type | Smart contract account | Smart contract account |
| Gas funding | Sponsored | Sponsored |
| Payout batching | Enabled | Enabled |
| Minimum recoverability | 99% | 98% |
| Completed rounds under this policy | 1,000 | 0 |

PostgreSQL retains all 1,000 rounds. A query restricted to the new `route_policy_id` would return none of them. Both policies execute payments the same way, so the service can draw its usual sample from the earlier rounds. The admission service still needs to reassess eligibility at 98%.

### Which transactions are comparable?

| Parameter | How it affects the historical sample |
|---|---|
| Asset and network | Match `asset_id`, which already determines the network. |
| Wallet provider and account type | Match the provider and wallet configuration used for execution. |
| Gas funding mode | Separate modes when they change execution or which costs the platform pays. |
| Settlement method and payout batching | Separate different transaction sequences, such as three individual payouts and one combined payout. |
| Minimum recoverability, contribution floor and policy version | A change to these fields alone leaves the payment history usable. |
| Treasury target currency | Estimate conversion expenses separately from settlement gas. |

The existing `provider_asset_id` links an asset to a provider, network and account type. It helps identify comparable transactions. The round's pinned policy supplies the funding mode and payout batching settings.

In Go, the cache can store these details with the statistics under a single asset ID.

```go
type GasCacheEntry struct {
    ProviderAssetID  uuid.UUID
    FundingMode      FundingMode
    SettlementMethod SettlementMethod
    PayoutBatch      bool
    Statistics       GasStatistics
    ExpiresAt        time.Time
}

type GasCache map[AssetID]GasCacheEntry
```

### How to refresh the cache

1. Look up the entry by `asset_id`. Store the execution settings used to calculate the statistics alongside the value. Reuse a fresh entry only when those settings match the selected route.
2. On a miss, expiry or incompatible change, select [eligible rounds and their cached costs](#estimating-settlement-costs-by-outcome) for the asset. Join each round to its own policy using `r.route_policy_id = rp.id`, including disabled and superseded policies. Compare the execution settings identified above.
3. Order eligible rounds by completion time descending, breaking ties by round ID descending. Apply one limit (default 100) to distinct rounds across all outcomes. Apply the [route’s multipliers](#initial-multipliers-for-ethereum-usdc) and compute one settlement estimate. Group the original costs by outcome for diagnostics.
4. Replace the entry for `asset_id` only if the execution settings still match when the refresh completes. A change to recoverability alone leaves the cached gas statistics valid.

If several routes become active for one asset, the service can keep separate statistics for each execution configuration within that asset's entry.

## 9. Swap context for liquidity checks

**Swap context** means the additional request settings that can change the proceeds, available routes or validity of a liquidity check for the same asset pair and amount. It is shorthand for the settings we send to the exchange. The service can derive them from its configuration and the request.

For example, two requests to sell 100 XYZ for USDC may allow 0.5% and 1% slippage respectively. Even if both return the same expected proceeds, their minimum proceeds can differ. Reusing the second response for the first request could give the admission service the wrong minimum.

| Setting | Why it matters |
|---|---|
| Provider, account and request type | Keep indicative `/price` results separate from firm `/quote` responses. |
| Taker and recipient, when supplied | The taker is the wallet selling the asset. Balance and allowance checks concern that wallet. The recipient identifies who receives the proceeds. |
| Slippage tolerance | Changes how much the output can fall below the expected amount. |
| Fees and permitted liquidity sources | Can change the net proceeds and which trading routes the provider considers. |

The [0x indicative price reference](https://docs.0x.org/api-reference/evm-ap-is/swap/allowanceholder-getprice) describes these request parameters. The [exchange cache rules](ARCHITECTURE4.md#cache-and-recheck-rules) describe when evidence can be reused.

For a dedicated indicative price cache with fixed settings, use **`(sell_asset_id, buy_asset_id, sell_units)`**. Express `sell_units` in the input asset's smallest units. Include settings that vary between requests in the key. Invalidate affected entries when a fixed setting changes.

Minimum recoverability is an admission rule. If the threshold changes from 99% to 98% and the exchange request stays identical, the admission service can evaluate the new threshold against the same unexpired proceeds.

## 10. 0x Swap API defaults and the liquidity cache key

Yes. I think we can simplify the liquidity service considerably. The 0x Swap API supports exactly the kind of minimal request you're describing.

There is one consideration regarding the default slippage tolerance.

### 1. Which parameters do we need to specify?

According to the [0x Swap API documentation](https://docs.0x.org/api-reference/evm-ap-is/swap/allowanceholder-getprice), I would recommend the following for our indicative liquidity checks.

| Parameter | Required | Our approach |
|---|---|---|
| `chainId` | Yes | Derive from asset |
| `sellToken` | Yes | Derive from sell asset |
| `buyToken` | Yes | Derive from buy asset |
| `sellAmount` | Yes, for our use case | Specify transaction amount |
| `taker` | No | Omit |
| `recipient` | No | Omit |
| `slippagePpm` | No | Initially omit |
| `swapFeeRecipient` | No | Omit |
| `swapFeePpm` | No | Omit |
| `swapFeeToken` | No | Omit |
| `includedSources` | No | Omit |
| `excludedSources` | No | Omit |
| `gasPrice` | No | Omit |

This leaves us with just four request parameters.

```http
GET /swap/allowance-holder/price
    ?chainId=1
    &sellToken=0x...
    &buyToken=0x...
    &sellAmount=100000000
```

Omitting our own trading fee parameters still allows 0x to charge applicable provider fees, which we should account for in the response.

### 2. Taker and recipient

Your understanding is correct for actual treasury exchanges.

| | Liquidity check | Treasury exchange |
|---|---|---|
| Endpoint | `/price` | `/quote` |
| Taker | Omitted | Treasury wallet |
| Recipient | Omitted | Treasury wallet by default |
| Transaction execution | No | Yes, after validation |

For liquidity checks, omitting the taker is particularly useful because we may be evaluating a currency that our treasury has never held.

For actual exchanges, [0x requires the taker](https://docs.0x.org/api-reference/evm-ap-is/swap/allowanceholder-getquote) and defaults the recipient to the taker. We would also need to handle the transaction origin appropriately for smart contract wallets.

We should retain the separate executable maintenance-fee quote check defined in our architecture.

### 3. One consideration regarding slippage

The [default 0x slippage tolerance](https://docs.0x.org/api-reference/evm-ap-is/swap/allowanceholder-getprice) is **1%**.

This is significant because our current minimum recoverability requirement is **99%**.

Consider the following illustrative example.

| Metric | Value |
|---|---:|
| Reference value | $100.00 |
| Expected swap proceeds | $99.80 |
| Slippage tolerance | 1% |
| Minimum swap proceeds | $98.802 |
| Recoverability using minimum proceeds | 98.802% |
| Eligible | No |

Even a relatively liquid asset could fail our recoverability requirement because the slippage allowance consumes the entire permissible difference.

I would start with the provider default as you suggest and measure how frequently this happens. We can subsequently assess whether to adjust slippage tolerance or recoverability.

### 4. Recommended cache keys

With that approach, I would remove swap context from our initial cache key entirely.

| Service | Cache key | Cache lifetime |
|---|---|---|
| Price | `asset_id` | 5 minutes |
| Liquidity | `sell_asset_id`, `buy_asset_id`, `sell_units` | 15 minutes |
| Gas | `asset_id` | 15 minutes |

The liquidity cache would exclusively store indicative prices. Executable quotes would remain separate and subject to their own validation and expiration requirements.

**I would adopt this simpler design.** We can introduce additional cache dimensions when we actually have a requirement for varying those parameters between requests.
