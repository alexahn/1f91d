# Unified Asset Pricing and Sustainable Contribution Denominations for 1F91D

> **Current policy.** Use [hourly CoinGecko batches for admission](#round-admission-hourly-batch-pricing-and-recoverability-checks) and [monitor CoinGecko and Circle Wallets usage](#api-usage-and-plan-reviews). These sections supersede earlier refresh schedules and provider recommendations.

A unified pricing service within the monolith keeps denomination management and admission policy consistent across all currencies and networks.

I would make one refinement. The minimum contribution should account for network-specific operating costs.

## 1. The economics

The 3% platform fee is calculated on the combined contributions.

| Minimum contribution per participant | Total pool | Platform revenue | Judge revenue |
|---:|---:|---:|---:|
| $5 | $10 | $0.30 | $0.20 |
| $10 | $20 | $0.60 | $0.40 |
| $20 | $40 | $1.20 | $0.80 |
| $50 | $100 | $3.00 | $2.00 |
| $100 | $200 | $6.00 | $4.00 |

The platform revenue must cover:

- Wallet provisioning
- Blockchain transaction fees
- Currency conversion
- Refunded and abandoned rounds
- Infrastructure and database costs
- Monitoring and reconciliation
- Other operational expenses

A $10 minimum gives us a **$0.60 operating budget per successfully settled round**.

## 2. Unified pricing service

I would introduce an `internal/pricing` package within the existing Go monolith.

```text
                  Pricing Service
                         │
             ┌───────────┴───────────┐
             │                       │
         Price Cache          Price Providers
             │                       │
         PostgreSQL          ┌───────┼───────┐
                             │       │       │
                            0x    Oracles   Others
```

Every active asset would have a reference price expressed in USDC.

| Asset | Network | Price in USDC |
|---|---|---:|
| ETH | Ethereum | 2,300.00 |
| ETH | Base | 2,300.00 |
| BTC | Bitcoin | 90,000.00 |
| SOL | Solana | 120.00 |
| USDC | Ethereum | 1.00 |
| XYZ | Base | 0.075 |

*Illustrative prices.*

The cache should be keyed by `asset_id`, which already identifies the exact asset and network.

### Price retrieval

Read the cached price by `asset_id`. On a miss or expiry, queue that asset once for the next [hourly batch](#7-hourly-price-updates-with-a-fixed-request-budget). Keep new admissions that depend on this price pending. Callers share the result and never fetch a reference price individually.

## 3. Dynamic denomination eligibility

Suppose our platform-wide minimum is 10 USDC and XYZ is worth 0.075 USDC.

| Denomination | USDC value | Eligible |
|---:|---:|:---:|
| 1 XYZ | 0.075 | ❌ |
| 2 XYZ | 0.15 | ❌ |
| 5 XYZ | 0.375 | ❌ |
| 10 XYZ | 0.75 | ❌ |
| 20 XYZ | 1.50 | ❌ |
| 50 XYZ | 3.75 | ❌ |
| 100 XYZ | 7.50 | ❌ |
| 200 XYZ | 15.00 | ✅ |
| 500 XYZ | 37.50 | ✅ |
| 1,000 XYZ | 75.00 | ✅ |

We retain our existing `1, 2, 5 × 10ⁿ` denomination generator.

The pricing service simply determines which generated denominations qualify.

**This eliminates the need to maintain a manually configured minimum denomination for every market-priced asset.**

## 4. Where to enforce pricing

I agree with enforcing this at the edges of the platform.

| Operation | Pricing check |
|---|:---:|
| Asset registration | Yes |
| Available denomination discovery | Yes |
| Lobby creation | Yes |
| Lobby joining | Yes |
| Quick play | Yes |
| Promotion to round | Yes |
| Opening deposit collection | Final viability check |
| Deposit processing | No |
| Judging | No |
| Settlement calculations | No |
| Refund calculations | No |

Once collection begins, financial obligations remain fixed regardless of subsequent price movements.

## 5. Network-specific minimums

The main limitation of a universal $5 or $10 minimum is that transaction expenses vary between networks and over time.

I would establish a global minimum with network-specific adjustments.

The break-even calculation is straightforward.

```text
Minimum contribution per participant
    = Estimated operating cost per round / 0.06
```

The denominator is 0.06 because two participants each contribute the same amount and the platform receives 3% of their combined contributions.

| Estimated operating cost | Break-even contribution per participant |
|---:|---:|
| $0.10 | $1.67 |
| $0.30 | $5.00 |
| $0.60 | $10.00 |
| $1.20 | $20.00 |
| $3.00 | $50.00 |

I would include a safety margin in the estimated cost.

The effective minimum becomes:

```text
effective_minimum = max(
    global_minimum_usdc,
    network_minimum_usdc
)
```

We could derive network minimums periodically from observed operating expenses, including the amortized cost of unsuccessful rounds.

## 6. Do we still need individual exchange quotes?

I would reconsider how frequently we require them.

A cached reference price is sufficient for routine denomination filtering. However, arbitrary ERC-20 tokens introduce a distinction between **market value and realizable value**.

A token could have a reported price of $1 while having insufficient liquidity to exchange even $10 worth reliably.

I would separate these responsibilities.

| Service | Responsibility |
|---|---|
| Pricing | Maintain current USDC reference prices |
| Verification | Establish token compatibility, liquidity and exchange viability |
| Denominations | Generate and filter permissible contribution amounts |
| Treasury | Convert accumulated platform fees and replenish operating balances |
| Payments | Execute exact deposits, awards, fees and refunds |

This would allow us to avoid requesting executable exchange quotes for every lobby interaction. Periodic verification would continue to establish that platform fees can actually be converted economically.

## 7. My recommendation

I would adopt the following principles.

- **One unified pricing service** for every supported asset and network.
- **One reference currency**, USDC.
- **One configurable global minimum contribution**, initially 10 USDC per participant.
- Network-specific minimums where operating expenses require them.
- Cached prices with configurable expiration and on-demand refresh.
- Standard denominations generated dynamically.
- Periodic liquidity and exchange viability verification.
- Immutable financial terms once collection begins.

The $10 minimum is a reasonable starting hypothesis that we should validate against actual operating expenses.

**The fundamental principle is that every denomination offered by 1F91D should be economically sustainable for the platform.** We can enforce that primarily through admission policy and continuously validate it against actual revenue and operating costs.

This also keeps pricing concerns largely outside the round lifecycle, which I consider a significant architectural improvement.

---

# Denomination Liquidity and Pricing Checks During Matchmaking

I would simplify our pricing policy and make **liquidity a first-class responsibility of the pricing service**. That gives us a single place to determine whether a particular denomination is economically eligible.

## 1. Why check pricing when joining a lobby?

My original reasoning was that an open lobby could remain available for a considerable period. Our current architecture suggests a 24-hour lobby expiration.

For example:

| Event | XYZ price | Value of 100 XYZ |
|---|---:|---:|
| Alice creates a lobby | $0.12 | $12.00 |
| Bob joins 12 hours later | $0.04 | $4.00 |

The denomination was eligible when Alice created the lobby but has subsequently fallen below our minimum.

However, I think we can handle this more elegantly by having the pricing service maintain the current eligibility of denominations.

When Bob joins, we simply check whether the denomination remains eligible. There is no need to independently request a new exchange quote during the join operation.

## 2. Why check pricing when promoting to a round?

Promotion occurs when both contributors have endorsed each other's proposals. At this point, the platform creates the round and starts provisioning the two wallets.

My reasoning was to avoid incurring platform expenses for an economically unviable round.

I would retain a final eligibility check here, using the pricing service's cached results. We already need to check that the asset and payment provider remain available.

Once the round begins collecting funds, price movements should no longer affect its financial terms.

## 3. What is Quick Play?

Quick Play is our automatic matchmaking mechanism, defined in [ARCHITECTURE3.md](ARCHITECTURE3.md#L684).

```http
POST /v1/lobbies/quick-play
```

Suppose Alice wants to contribute 10 USDC on Base.

```text
Alice requests Quick Play
          │
          ▼
Find oldest compatible open lobby
          │
          ├── Found → Join existing lobby
          │
          └── None  → Create and join new lobby
```

Compatibility includes the ruleset, contribution amount, asset, network and acceptable judge.

It saves Alice from having to browse available lobbies or explicitly decide whether to host one.

Quick Play should inherit the same eligibility checks as ordinary lobby creation and joining.

## 4. Can we obtain liquidity information from the 0x Swap API?

**Yes.** The `/price` endpoint provides several useful fields for this purpose.

```http
GET /swap/allowance-holder/price
```

| Response field | Meaning |
|---|---|
| `liquidityAvailable` | Whether sufficient liquidity exists for the requested swap |
| `buyAmount` | Expected output amount |
| `minBuyAmount` | Minimum output under the specified slippage tolerance |
| `route.fills` | Liquidity sources used to construct the swap |
| `issues.simulationIncomplete` | Whether swap simulation was incomplete |

The [0x FAQ](https://docs.0x.org/docs/introduction/faq) explicitly confirms that insufficient liquidity returns `liquidityAvailable=false`. The [Swap API documentation](https://docs.0x.org/evm/0x-swap-api/guides/swap-tokens-with-0x-swap-api) provides example responses.

There is an important distinction, however. This establishes liquidity for a **specific trade amount**. It doesn't establish that an asset has unlimited liquidity or that a future transaction will receive the same price.

## 5. Liquidity-aware denomination pricing

I would incorporate this directly into our pricing service.

Suppose XYZ has a reference price of $0.12, and our minimum contribution is 10 USDC.

The following values are illustrative.

| Denomination | Reference value | Minimum quoted proceeds | Eligible |
|---|---:|---:|:---:|
| 10 XYZ | $1.20 | $1.19 | ❌ |
| 20 XYZ | $2.40 | $2.38 | ❌ |
| 50 XYZ | $6.00 | $5.95 | ❌ |
| 100 XYZ | $12.00 | $11.85 | ✅ |
| 200 XYZ | $24.00 | $23.50 | ✅ |
| 500 XYZ | $60.00 | $41.00 | ❌ |
| 1,000 XYZ | $120.00 | No liquidity | ❌ |

Notice that 500 XYZ still exceeds our minimum value, but its realizable value is approximately 32% below its reference value. I would reject it for excessive price impact relative to the reference.

This gives us both a **minimum economic denomination and a maximum supported denomination based on liquidity**.

I would propose three configurable admission criteria.

| Criterion | Illustrative policy |
|---|---|
| Minimum realizable value | 10 USDC |
| Maximum deviation from independent reference value | 5% |
| Liquidity available | Required |

We should also reject incomplete or unreliable pricing evidence for automatic admission.

## 6. Revised pricing service

```text
                   Pricing Service
                          │
              ┌───────────┴───────────┐
              │                       │
       Reference Prices        Exchange Quotes
              │                       │
              └───────────┬───────────┘
                          │
                 Economic Evaluation
                          │
                  Eligible Amounts
                          │
                      PostgreSQL
```

I would maintain two cached datasets.

### Asset prices

| Field | Description |
|---|---|
| `asset_id` | Exact asset and network |
| `price_usdc` | Reference price per token |
| `provider_id` | Pricing source |
| `observed_at` | Price observation time |
| `expires_at` | Freshness deadline |

### Denomination liquidity

| Field | Description |
|---|---|
| `asset_id` | Exact asset and network |
| `share_units` | Contribution amount in base units |
| `reference_value_usdc` | Expected market value |
| `estimated_output_usdc` | Expected exchange proceeds |
| `minimum_output_usdc` | Conservative exchange proceeds |
| `liquidity_available` | Whether a route exists |
| `deviation_bps` | Difference from reference valuation |
| `eligible` | Economic eligibility |
| `expires_at` | Freshness deadline |

The pricing service could expose simple internal Go methods.

```go
GetPrice(ctx, assetID)
GetEligibleDenominations(ctx, assetID)
IsDenominationEligible(ctx, assetID, shareUnits)
```

The lobby service would have no knowledge of 0x, exchange rates or liquidity calculations.

## 7. Revised enforcement policy

| Operation | Pricing service interaction |
|---|---|
| Asset registration | Establish price and liquidity |
| Denomination discovery | Return eligible denominations |
| Lobby creation | Require eligible denomination |
| Lobby joining | Check existing eligibility |
| Quick Play | Inherit creation or joining checks |
| Promotion to round | Final cached eligibility check before provisioning |
| Opening collection | Verify payment viability and fee reserves |
| Deposits | None |
| Judging | None |
| Settlement | None for payout calculations |

The pricing service handles expiration and refresh internally. We should perform external requests outside database transactions.

## 8. One additional consideration

I would retain our existing [ERC-20 platform fee verification requirement](ERC-20.md#required-exchange-quote-for-automatic-admission).

A denomination might have a realizable value of 10 USDC, while its corresponding 0.60 USDC platform fee is too small to exchange economically.

These checks serve different purposes:

- **Denomination liquidity:** Can the contributor's asset reasonably be exchanged for sufficient USDC?
- **Platform fee liquidity:** Can 1F91D recover its transaction and operating expenses?

Both can be evaluated by the same pricing service, with separate cached evidence.

**My recommendation is to make the pricing service the authoritative source of economic eligibility for every asset, network and denomination.** The rest of the monolith should simply consume its eligibility decisions. This would substantially simplify matchmaking while preserving our self-sustaining transaction principle.

---

# Denomination Eligibility, Gas Currency Conversion and Settlement Risk

Yes. I think the right design is to make the pricing service responsible for **the economic eligibility of every denomination**, incorporating reference prices, liquidity, exchangeability and operating costs into a single decision.

This also gives us a relatively simple solution to handling denominations that become ineligible.

## 1. Do we need new lobby and round states?

I would avoid adding a `DISABLED` state to either table.

A lobby's lifecycle and its economic eligibility are independent concerns. An `OPEN` lobby can temporarily become unavailable because its denomination is no longer eligible.

For example:

```text
Lobby
├── state: OPEN
├── ruleset_id: S1
└── denomination
    ├── asset: XYZ
    ├── amount: 100
    └── eligible: false
```

The pricing service maintains eligibility. The lobby retains its existing state.

| Lobby state | Denomination becomes ineligible |
|---|---|
| `OPEN` | Hide from discovery and prevent joining |
| `REVIEW` | Prevent promotion to a round |
| `MATCHED` | Leave unchanged |
| `EXPIRED` | Leave unchanged |

If eligibility returns before the lobby expires, it automatically becomes available again.

The existing expiration deadlines continue to apply. Participants should always be able to leave.

This avoids having to update potentially thousands of lobby records whenever an asset's price changes.

## 2. What happens to existing rounds?

I would establish a clear boundary at `COLLECTING`, because once collection opens, someone may have already transferred money.

| Round state | Denomination becomes ineligible |
|---|---|
| `PROVISIONING` | Prevent advancement until recovery or cancellation |
| `AUTHORIZING` | Prevent opening collection until recovery or timeout |
| `COLLECTING` | Honor existing financial terms |
| `FUNDED` | Continue normally |
| `JUDGING` | Continue normally |
| `SETTLING` | Complete all promised payments |
| `REFUNDING` | Complete the full refund |

We already have `hold_reason` in [ARCHITECTURE3.md](ARCHITECTURE3.md#L2087) for situations where payment execution becomes unsafe or technically impossible.

A loss of exchange liquidity alone should not place a funded round on hold.

## 3. What if liquidity disappears at payout?

This is an important distinction between **our obligation to participants and our ability to recover operating expenses**.

Suppose we have a round on Ethereum.

```text
Alice                       100 XYZ
Bob                         100 XYZ
                           ────────
Total                       200 XYZ

Winner                      190 XYZ
Judge                         4 XYZ
Platform                      6 XYZ
```

When the round was created, we verified that 6 XYZ could be exchanged for sufficient ETH.

By the time the judge decides, XYZ has lost all external liquidity.

I would still:

1. Pay the winner 190 XYZ.
2. Pay the judge 4 XYZ.
3. Collect the platform's 6 XYZ.
4. Cover transaction expenses from our existing ETH reserve.
5. Suspend new admissions for XYZ.
6. Retain the 6 XYZ in the treasury until conversion becomes viable.

The platform absorbs the economic loss if conversion never becomes possible.

This is why I would retain our network operating wallets or an equivalent sponsorship arrangement. We must have sufficient gas funding available **before accepting deposits**, independently of whether we can eventually sell the platform fee.

## 4. Where do we obtain the reference price?

I would use an independent pricing provider.

| Provider | Purpose |
|---|---|
| [CoinGecko API](https://docs.coingecko.com/reference/simple-token-price) | Aggregated market prices using network and token contract address |
| [Chainlink Data Feeds](https://docs.chain.link/data-feeds/selecting-data-feeds) | Independent price references for supported assets |
| [0x Swap API](https://docs.0x.org/evm/0x-swap-api/guides/swap-tokens-with-0x-swap-api) | Amount-specific exchange proceeds and available liquidity |

CoinGecko is particularly interesting because it supports querying multiple token contract addresses and returns aggregated prices across active exchanges, together with optional price timestamps.

Consider XYZ again.

```text
CoinGecko reference price       0.12 USDC
Contribution denomination        500 XYZ

Expected market value          60.00 USDC
0x exchange proceeds           41.00 USDC
```

We can calculate the percentage of reference value recoverable through an exchange.

```text
Realizable percentage = Quoted proceeds / Reference value

                      = 41 / 60

                      = 68.33%
```

That denomination would fail our proposed 99% requirement.

For arbitrary tokens without a trustworthy independent reference price, I would prevent automatic admission and require manual review.

## 5. Does 0x provide this percentage automatically?

**No. I specifically checked this in the current 0x documentation.**

The previous version of the API included an `estimatedPriceImpact` field. Version 2 removed it.

The [official 0x explanation of price impact and slippage](https://help.0x.org/articles/3626232596-slippage-price-impact-and-prices-what-integrators-need-to-know) explicitly recommends calculating price impact using external pricing information.

The current API provides:

| Field | Purpose |
|---|---|
| `liquidityAvailable` | Whether a route exists for the requested amount |
| `buyAmount` | Expected exchange proceeds |
| `minBuyAmount` | Minimum acceptable output under the configured slippage tolerance |
| `route.fills` | Liquidity sources |
| `issues.simulationIncomplete` | Whether simulation was incomplete |

Setting a 1% slippage tolerance does **not** guarantee that the exchange proceeds represent 99% of the asset's market value.

For example, a swap quoted at 41 USDC for assets worth 60 USDC could still execute within 1% of that poor quote.

We must independently validate the quoted price.

## 6. Verifying denomination liquidity

I would use your proposed 99% threshold as a configurable starting policy.

Suppose XYZ has an independently established reference price of 0.12 USDC.

| Denomination | Reference value | Quoted proceeds | Recoverable | Eligible |
|---|---:|---:|---:|:---:|
| 10 XYZ | $1.20 | $1.20 | 100% | ❌ |
| 50 XYZ | $6.00 | $5.98 | 99.67% | ❌ |
| 100 XYZ | $12.00 | $11.95 | 99.58% | ✅ |
| 200 XYZ | $24.00 | $23.85 | 99.38% | ✅ |
| 500 XYZ | $60.00 | $41.00 | 68.33% | ❌ |
| 1,000 XYZ | $120.00 | — | No liquidity | ❌ |

*Illustrative values, assuming a minimum contribution of 10 USDC.*

This demonstrates why we should evaluate individual denominations.

The 50 XYZ denomination has excellent liquidity but insufficient value. The 500 XYZ denomination has sufficient reference value but inadequate exchange proceeds.

I would require the conservative minimum proceeds to satisfy both the USDC minimum and the recoverability threshold, with slippage configured accordingly. We should separately flag suspiciously high quotes or inconsistent reference prices.

## 7. Checking gas currency conversion at the same time

I agree with your suggestion. We should perform both checks as part of the same pricing evaluation.

For a 100 XYZ contribution on Ethereum:

```text
                 100 XYZ denomination
                          │
             ┌────────────┴────────────┐
             │                         │
      Contribution check        Platform fee check
             │                         │
       100 XYZ → USDC              6 XYZ → ETH
             │                         │
       Minimum value             Recoverable value
       Market deviation          Operating costs
       Liquidity                 Liquidity
             │                         │
             └────────────┬────────────┘
                          │
                  Eligible denomination
```

The platform fee is 6 XYZ because both participants contribute 100 XYZ.

| Check | Proposed requirement |
|---|---|
| Contribution reference value | At least 10 USDC |
| Contribution realizable value | At least 10 USDC |
| Contribution recoverability | At least 99% |
| Platform fee conversion | Available |
| Platform fee recoverability | At least 99% before separately accounted network expenses |
| Net platform fee proceeds | Cover estimated operating expenses and safety margin |
| Pricing evidence | Fresh and independently validated |

The 99% threshold is a proposed initial value. We should test it against actual exchange conditions, particularly for smaller trades.

Where direct conversion into the gas currency is unavailable, we could evaluate an alternative route.

```text
XYZ → USDC → ETH
```

Both conversion steps, including their associated expenses, would need to be viable.

## 8. Revised pricing service

I would consolidate these responsibilities within the monolith.

```text
internal/
└── pricing/
    ├── service.go
    ├── cache.go
    ├── reference.go
    ├── liquidity.go
    ├── expenses.go
    ├── eligibility.go
    └── providers/
        ├── coingecko/
        ├── chainlink/
        └── zerox/
```

The pricing service would maintain reference prices and denomination-specific eligibility results.

### `denomination_eligibility`

| Field | Description |
|---|---|
| `asset_id` | Exact network-specific asset |
| `share_units` | Contribution amount |
| `reference_value_usdc` | Independent market valuation |
| `quoted_value_usdc` | Expected exchange proceeds |
| `minimum_value_usdc` | Conservative exchange proceeds |
| `recoverability_bps` | Recoverable percentage in basis points |
| `platform_fee_units` | Expected 3% platform fee |
| `fee_asset_id` | Network gas asset |
| `fee_conversion_units` | Expected gas currency proceeds |
| `estimated_operating_cost_usdc` | Estimated total operating expenses |
| `eligible` | Economic eligibility |
| `reason` | Explanation of eligibility failure |
| `evaluated_at` | Evaluation timestamp |
| `expires_at` | Evaluation expiration |

Where eligibility depends on a particular provider route, the result should also identify that route.

## 9. When should we perform these checks?

I would evaluate the contribution and gas currency conversion together whenever cached evidence needs refreshing.

| Event | Pricing service behavior |
|---|---|
| Asset registration | Perform full evaluation |
| Denomination discovery | Return eligible amounts |
| Lobby creation | Check eligibility and refresh if stale |
| Lobby listing | Exclude ineligible denominations |
| Lobby joining | Check eligibility and refresh if stale |
| Quick Play | Check eligibility and refresh if stale |
| Promotion to round | Require fresh eligibility before provisioning |
| Opening collection | Verify eligibility and actual gas reserves |
| Collection onwards | Preserve signed financial obligations |
| Treasury conversion | Obtain a fresh executable exchange quote |

This avoids calling external APIs on every interaction. The pricing service can reuse valid cached evidence and refresh active denominations proactively.

## 10. My recommendation

I would establish four fundamental principles for 1F91D.

1. **Economic eligibility is independent of lifecycle state.** Lobbies and rounds retain their existing states.
2. **Every automatically admitted denomination must have sufficient realizable market value and liquidity.**
3. **Every automatically admitted denomination must generate a platform fee that can reasonably cover its operating expenses.**
4. **Once collection begins, the platform assumes the subsequent market and liquidity risk.** Participants retain their promised financial terms.

Your proposal gives us a strong basis for expecting each round to be self-sustaining. The remaining risk is that market conditions can change between verification and settlement. That is precisely the risk our operating reserves should absorb.

---

# Choosing Reference Price and Liquidity Providers for 1F91D

Yes. **I would use CoinGecko as the primary reference pricing provider for 1F91D**, with Chainlink Data Feeds as an additional independent source and 0x Swap API for exchange liquidity verification.

My earlier classification of 0x as a general pricing provider was too broad. Its `/price` endpoint provides an indicative price for a particular trade amount, which is valuable for determining how much we could actually recover through an exchange.

These are three separate responsibilities.

| Responsibility | Recommended provider |
|---|---|
| Establish market value | CoinGecko |
| Independently verify market value | Chainlink |
| Establish realizable exchange value | 0x |

## 1. CoinGecko vs. Chainlink Data Feeds

| Feature | CoinGecko | Chainlink Data Feeds |
|---|---|---|
| Architecture | Centralized market data API | Decentralized oracle networks |
| Integration | REST API | Blockchain RPC and feed contracts |
| Token coverage | Broad | Limited to published feeds |
| Arbitrary ERC-20 discovery | Supported by contract address where indexed | Requires an existing corresponding feed |
| Batch price requests | Yes | Possible through RPC batching or multicall |
| Historical prices | Yes | Yes |
| Market volume information | Yes | Generally unavailable from price feeds |
| Market capitalization | Yes | Generally unavailable from price feeds |
| Price updates | Periodic | Heartbeat or price deviation thresholds |
| Price aggregation | Multiple exchanges | Typically multiple data providers and oracle nodes |
| Off-chain Go integration | Straightforward | More involved |
| Best suited for 1F91D | General asset pricing | Additional price verification |

Sources: [CoinGecko pricing methodology](https://www.coingecko.com/en/methodology), [Chainlink decentralized data model](https://docs.chain.link/architecture-overview/architecture-decentralized-model?parent=dataFeeds).

## 2. How CoinGecko works

CoinGecko aggregates market information from exchanges, filters anomalous observations and calculates volume-weighted average prices.

For ERC-20 tokens, we can request prices using their contract addresses.

```http
GET /api/v3/simple/token_price/ethereum
    ?contract_addresses=0xAAA...,0xBBB...,0xCCC...
    &vs_currencies=usd
    &include_market_cap=true
    &include_24hr_vol=true
    &include_24hr_change=true
    &include_last_updated_at=true
```

An illustrative response:

```json
{
  "0xaaa...": {
    "usd": 0.12,
    "usd_market_cap": 12000000,
    "usd_24h_vol": 850000,
    "usd_24h_change": -1.23,
    "last_updated_at": 1798000000
  }
}
```

This gives us useful information beyond the current market price.

We can evaluate:

- Market capitalization
- Trading activity
- Price volatility
- Price freshness
- Independent reference valuation

The [CoinGecko token price endpoint](https://docs.coingecko.com/reference/simple-token-price) also supports requesting multiple token prices simultaneously, which is particularly useful for our caching strategy.

For native currencies such as BTC, ETH and SOL, we can use the [CoinGecko simple price endpoint](https://docs.coingecko.com/reference/simple-price).

## 3. How Chainlink works

Chainlink publishes prices through smart contracts deployed on supported blockchain networks.

```text
Market data providers
          │
          ▼
Independent oracle nodes
          │
          ▼
Aggregated price
          │
          ▼
Chainlink feed contract
          │
          ▼
1F91D pricing service
```

Our Go application could call the feed's `latestRoundData()` function through an RPC provider.

```solidity
function latestRoundData()
    external
    view
    returns (
        uint80 roundId,
        int256 answer,
        uint256 startedAt,
        uint256 updatedAt,
        uint80 answeredInRound
    );
```

Reading a feed off-chain does not require submitting a blockchain transaction.

Chainlink updates its feeds according to two conditions:

- **Deviation threshold:** The market price changes sufficiently.
- **Heartbeat threshold:** A configured amount of time has elapsed.

These thresholds vary by feed and network.

[Chainlink Data Feeds documentation](https://docs.chain.link/data-feeds/overview) · [API reference](https://docs.chain.link/data-feeds/api-reference)

The main disadvantage for our application is coverage. A newly registered ERC-20 token may have no corresponding Chainlink feed.

## 4. What about arbitrary ERC-20 tokens?

CoinGecko also provides an on-chain pricing API powered by GeckoTerminal.

```http
GET /api/v3/onchain/simple/networks/{network}/token_price/{addresses}
```

This can provide price information for tokens traded on decentralized exchanges, including tokens without a conventional CoinGecko listing.

It selects a trading pool based on liquidity and activity.

[CoinGecko on-chain token pricing documentation](https://docs.coingecko.com/reference/onchain-simple-price)

However, I would be cautious about using this as our sole reference price. If GeckoTerminal and 0x both derive their prices from the same underlying liquidity pool, they may agree even when that pool's price is manipulated.

The independence of the underlying market data matters as much as the independence of the API providers.

## 5. How I would combine all three

Suppose we are evaluating 500 XYZ on Ethereum.

| Measurement | Provider | Result |
|---|---|---:|
| Reference price | CoinGecko | $0.120 |
| Secondary reference price | Chainlink | $0.119 |
| Expected contribution value | Calculated | $60.00 |
| Minimum exchange proceeds | 0x | $59.65 |
| Recoverability | Calculated | 99.42% |

*Illustrative values assuming USDC is valued at $1.*

This denomination passes our proposed 99% recoverability requirement.

We would separately obtain the platform fee conversion quote for 30 XYZ, representing 3% of the combined 1,000 XYZ pool.

For a precise USDC-denominated valuation, we would also account for the current USDC/USD exchange rate.

## 6. Proposed pricing service architecture

```text
                     Pricing Service
                            │
          ┌─────────────────┼─────────────────┐
          │                 │                 │
      CoinGecko         Chainlink            0x
          │                 │                 │
     Market price    Reference check    Swap liquidity
          │                 │                 │
          └─────────────────┼─────────────────┘
                            │
                   Eligibility evaluation
                            │
                    PostgreSQL cache
                            │
              ┌─────────────┼─────────────┐
              │             │             │
            Assets        Lobbies       Treasury
```

I would separate the Go interfaces accordingly.

```go
type PriceProvider interface {
    GetPrices(
        ctx context.Context,
        assets []Asset,
    ) ([]Price, error)
}

type ExchangeProvider interface {
    GetPrice(
        ctx context.Context,
        request SwapRequest,
    ) (SwapPrice, error)

    GetQuote(
        ctx context.Context,
        request SwapRequest,
    ) (SwapQuote, error)
}
```

CoinGecko and Chainlink would implement `PriceProvider`.

0x would implement `ExchangeProvider`.

## 7. My recommendation

I would introduce the following pricing policy.

| Asset classification | Pricing requirement |
|---|---|
| Established currencies such as BTC and ETH | CoinGecko with Chainlink cross-check where available |
| Established stablecoins | CoinGecko with independent peg verification |
| Listed ERC-20 tokens | CoinGecko reference price and 0x liquidity verification |
| Unlisted ERC-20 tokens | On-chain pricing, independent corroboration and 0x liquidity verification |
| Tokens without trustworthy pricing | Manual review |

I would initially implement **CoinGecko and 0x**, introducing Chainlink as an additional validation provider once the basic pricing infrastructure is established.

This gives us broad market coverage, a straightforward REST-based integration for our Go monolith and two distinct measurements that are essential to our platform's economics.

**CoinGecko tells us what an asset is worth. 0x tells us what we could realistically exchange it for.**

---

# CoinGecko API Pricing, Batching and Usage Estimates for 1F91D

## 1. CoinGecko API pricing

[CoinGecko's official pricing page](https://www.coingecko.com/en/api/pricing) lists the following subscription plans.

| Plan | Monthly billing | Annual billing (per month) | Monthly credits | Requests/min |
|---|---:|---:|---:|---:|
| Demo | Free | Free | 10,000 | 100 |
| Basic | $35 | $29 | 100,000 | 300 |
| Analyst | $129 | $103.20 | 500,000 | 500 |
| Lite | $499 | $399.20 | 2,000,000 | 500 |
| Pro | $999 | $799.20 | 5,000,000 | 1,000 |
| Enterprise | Custom | Custom | Custom | Custom |

The Basic plan includes a commercial license. The free Demo plan is for noncommercial use. [CoinGecko's licensing guidance](https://support.coingecko.com/articles/1043089972-what-are-the-differences-between-commercial-and-custom-licenses) requires attribution for publicly displayed data even on standard paid plans.

### Additional usage

CoinGecko charges **$0.0005 per additional API credit** when overage billing is enabled.

| Additional requests | Cost |
|---:|---:|
| 1,000 | $0.50 |
| 10,000 | $5 |
| 100,000 | $50 |
| 1,000,000 | $500 |

Overage billing is disabled by default.

[CoinGecko overage pricing](https://support.coingecko.com/articles/9375457924-what-are-the-overage-charges-for-Coingecko-api)

## 2. One request equals one credit

This is particularly advantageous for our pricing service.

CoinGecko charges [one credit per successful REST request](https://docs.coingecko.com/reference/authentication), regardless of how many prices are returned. Failed requests count toward rate limits but do not consume monthly credits.

The following endpoints support batching.

| Endpoint | Maximum per request |
|---|---:|
| [`/simple/price`](https://docs.coingecko.com/demo/reference/simple-price) | 515 coin IDs across networks |
| [`/simple/token_price/{id}`](https://docs.coingecko.com/demo/reference/simple-token-price) | 515 contract addresses on one network |

Consequently, obtaining prices for 500 supported ERC-20 tokens on Ethereum could cost **one API credit**.

## 3. Estimated costs for 1F91D

Suppose we refresh all our reference prices in a single batched request.

| Refresh interval | Requests per 30 days | Minimum plan by volume |
|---|---:|---|
| 30 minutes | 1,440 | Free |
| 15 minutes | 2,880 | Free |
| 10 minutes | 4,320 | Free |
| 5 minutes | 8,640 | Free |
| 1 minute | 43,200 | Basic |
| 30 seconds | 86,400 | Basic |
| 10 seconds | 259,200 | Analyst |

This assumes the relevant endpoint supports the selected refresh frequency.

At five-minute intervals, a single batch running continuously for 31 days uses 8,928 credits. That leaves 1,072 of the Demo plan's 10,000 credits for on-demand lookups, asset verification and other successful requests.

## 4. What if we support thousands of tokens?

Suppose we support 5,000 ERC-20 tokens distributed across ten networks, with 500 tokens per network.

Using contract addresses, we would need ten batched requests per refresh cycle.

| Refresh interval | Monthly requests | Plan | Monthly cost |
|---|---:|---|---:|
| 15 minutes | 28,800 | Basic | $35 |
| 10 minutes | 43,200 | Basic | $35 |
| 5 minutes | 86,400 | Basic | $35 |
| 1 minute | 432,000 | Analyst | $129 |

This assumes every token is supported by CoinGecko's standard token pricing endpoint.

Our proposed on-demand caching strategy could reduce consumption substantially, particularly when many registered tokens are inactive.

## 5. Recommended implementation

Use [CoinGecko's active catalog](https://docs.coingecko.com/demo/reference/coins-list) to verify listings and network mappings. Each hour, batch listed token addresses by CoinGecko platform using [`/simple/token_price/{id}`](https://docs.coingecko.com/demo/reference/simple-token-price). Batch native assets by verified coin ID using [`/simple/price`](https://docs.coingecko.com/demo/reference/simple-price). Queue other requested assets for the next run.

Both endpoints provide global reference prices. Keep liquidity and fee conversion checks specific to the network, contract and swap amount even when several assets share one reference price.

## 6. My recommendation

Start with the **free Demo plan for noncommercial development**. Use observed credits, peak request rates and the projected balance at reset to decide when more capacity is necessary. Commercial use requires a paid license even if traffic fits Demo. See [API usage and plan reviews](#api-usage-and-plan-reviews).

---

# Five-Minute Reference Price Updates and On-Demand Liquidity Checks

> Historical proposal. The [hourly schedule](#round-admission-hourly-batch-pricing-and-recoverability-checks) replaces the five-minute examples here and in the following discussion.

I would separate the refresh policies for reference pricing and exchange liquidity.

| Operation | Provider | Refresh strategy |
|---|---|---|
| Reference asset pricing | CoinGecko | Every 5 minutes for active rounds |
| Unlisted ERC-20 pricing | GeckoTerminal | Every 5 minutes for active rounds |
| Denomination liquidity | 0x | On demand with caching |
| Platform fee conversion viability | 0x | During admission and eligibility reassessment |
| Actual platform fee conversion | 0x | Immediately before execution |

I would also investigate a dedicated liquidity data provider if 0x cannot accommodate our verification volume under reasonable commercial terms.

**CoinGecko's pricing is predictable and inexpensive. The more significant architectural concern is whether 0x will accommodate our volume of liquidity checks relative to the number of swaps we actually execute.**

---

# On-Demand Liquidity Checks, Quote Expiration and API Usage Limits

## 1. Why two liquidity checks per denomination?

This comes from our earlier [gas currency conversion proposal](#7-checking-gas-currency-conversion-at-the-same-time).

Suppose two participants each contribute 100 XYZ on Ethereum.

| Liquidity check | Exchange | Purpose |
|---|---|---|
| Contribution liquidity | 100 XYZ → USDC | Verify the contribution can realize its reference value |
| Platform fee liquidity | 6 XYZ → ETH | Verify the 3% platform fee can cover operating expenses |

These checks answer different economic questions. A token could have excellent liquidity against USDC but poor liquidity against ETH.

Both checks can be performed **on demand with caching**. Neither requires scheduled execution.

## 2. Why the five-minute refresh interval?

I incorrectly applied your five-minute reference price refresh interval to liquidity verification in my previous example.

Your intended design is clear.

| Operation | Refresh policy |
|---|---|
| Reference prices for assets in active rounds | Every 5 minutes |
| Reference prices for other assets | On demand with caching |
| Denomination liquidity | On demand with caching |
| Platform fee conversion viability | On demand with caching |
| Actual swap quote | Immediately before execution |

Consequently, my previous calculation of 4,000 requests every five minutes does not apply.

## 3. Are there any API usage problems?

### CoinGecko

I see no immediate issues with the Basic subscription, assuming most supported assets are listed.

| Batched requests per refresh | Monthly credits (31 days) |
|---:|---:|
| 1 | 8,928 |
| 2 | 17,856 |
| 5 | 44,640 |
| 10 | 89,280 |
| 11 | 98,208 |

The [Basic plan](https://www.coingecko.com/en/api/pricing) provides 100,000 monthly credits.

The main consideration is unlisted ERC-20 tokens, because [GeckoTerminal](https://docs.coingecko.com/demo/reference/onchain-simple-price) requires separate requests per network and supports smaller batches.

### 0x Swap API

I see three potential issues.

**A. Concurrent requests**

The [Standard plan](https://docs.0x.org/docs/developer-resources/rate-limits) allows five requests per second across endpoints.

Assuming two uncached checks per denomination:

| Uncached denomination evaluations | API requests | Minimum processing time* |
|---:|---:|---:|
| 1 | 2 | Under 1 second |
| 5 | 10 | 2 seconds |
| 10 | 20 | 4 seconds |
| 50 | 100 | 20 seconds |

*Approximate throughput-based estimates, excluding network latency.*

We can mitigate this with caching, request deduplication and a shared rate limiter.

**B. Quote-to-trade ratio**

This remains my biggest concern. [0x explicitly warns](https://0x.org/pricing) that consistently requesting quotes without executing trades can result in usage restrictions.

It does not publish a specific acceptable ratio.

Our on-demand strategy substantially reduces this risk, although it cannot eliminate it.

**C. Quote expiration**

Our existing [architecture](ARCHITECTURE3.md#verification-evidence-and-eligible-routes) ties automatic ERC-20 verification validity to the earliest required quote expiration.

This could undermine our caching strategy by causing frequent verification expiration. I would separate long-lived asset verification from short-lived economic eligibility, while continuing to require fresh economic evidence before admission.

## 4. My recommendation

I would proceed with your proposed design.

- **CoinGecko Demo for noncommercial development**, with a [plan review](#api-usage-and-plan-reviews) before commercial use or when nearing capacity.
- **0x Swap API Standard initially.**
- Hourly reference price updates for assets in active rounds.
- On-demand liquidity checks with independent cache expiration.
- Deduplication of concurrent requests for identical exchange pairs and amounts.
- Monitoring of API consumption, cache hit rates and quote-to-trade ratios.

I would also confirm with 0x that our admission and liquidity verification use case is acceptable under its Standard plan before production launch.

**With your proposed caching strategy, I see no immediate reason to purchase an enterprise API subscription from either provider.**

---

# Launching with Listed Assets and Enabling Unlisted Assets by Configuration

Yes. I think this is the right approach for 1F91D. It simplifies our initial operations, reduces pricing costs and limits exposure to poorly established tokens while preserving our ability to expand later.

**I would make listing status a configurable admission policy, independent of the platform's underlying asset architecture.**

## 1. Two phases of asset support

| Feature | Phase 1 | Phase 2 |
|---|---|---|
| Listed native currencies | ✅ | ✅ |
| Listed ERC-20 tokens | ✅ | ✅ |
| Unlisted ERC-20 tokens | ❌ | ✅ |
| CoinGecko reference pricing | ✅ | ✅ |
| GeckoTerminal reference pricing | Disabled | Enabled |
| Liquidity verification | ✅ | ✅ |
| Platform fee conversion verification | ✅ | ✅ |
| Automated contract verification | ✅ | ✅ |

For our purposes, I would initially define a listed asset as one with a verified, active CoinGecko listing corresponding to the asset's actual network and contract address, where applicable.

## 2. Platform configuration

We could introduce a single configuration setting.

```toml
[assets]
allow_unlisted_assets = false
```

When we are ready to expand:

```toml
[assets]
allow_unlisted_assets = true
```

Enabling this setting would allow unlisted assets to enter the verification pipeline. They would still need to satisfy every applicable technical and economic requirement.

## 3. Database design

I would ensure that asset identity remains independent of CoinGecko.

For example, our asset pricing metadata could include the following fields.

| Field | Type | Purpose |
|---|---|---|
| `asset_id` | UUID | Internal asset identity |
| `listing_status` | ENUM | `listed`, `unlisted`, `unknown` |
| `coingecko_id` | TEXT NULL | CoinGecko identifier |
| `price_provider` | TEXT | Selected reference pricing provider |
| `listing_checked_at` | TIMESTAMPTZ | Last listing verification |

The distinction between `unlisted` and `unknown` is important. A temporary CoinGecko outage should never cause us to classify an asset as unlisted.

## 4. Asset admission workflow

```text
             Asset registration
                     │
                     ▼
           Verify asset identity
                     │
                     ▼
          Resolve CoinGecko listing
                     │
            ┌────────┴────────┐
            │                 │
          Listed           Unlisted
            │                 │
            │          Check configuration
            │                 │
            │          ┌──────┴──────┐
            │          │             │
            │       Enabled       Disabled
            │          │             │
        CoinGecko  GeckoTerminal   Reject
            │          │
            └────┬─────┘
                 │
                 ▼
       Technical verification
                 │
       Reference price validation
                 │
       Liquidity verification
                 │
       Platform fee verification
                 │
                 ▼
           Asset admission
```

Unknown listing status would defer admission until verification succeeds.

## 5. What happens if a coin becomes delisted?

We should periodically revalidate listing status.

If unlisted assets are disabled and an existing asset becomes delisted, I would:

- Prevent new lobby creation.
- Prevent new participants from joining affected lobbies.
- Prevent promotion to rounds and opening collection.
- Honor existing funded round obligations.
- Continue supporting payouts and refunds.

This fits naturally into our existing economic eligibility architecture without introducing additional lobby or round states.

## 6. Benefits of launching with listed assets only

| Benefit | Impact |
|---|---|
| Simplified reference pricing | One primary pricing provider |
| Efficient batching | Up to 515 token addresses per platform request or 515 native coin IDs per request |
| Reduced API consumption | No GeckoTerminal requests initially |
| Reduced manipulation exposure | More established assets on average |
| Simplified verification | Fewer pricing scenarios |
| Future extensibility | Configuration-controlled expansion |

A CoinGecko listing alone cannot establish token safety or sufficient liquidity, so I would retain all our existing ERC-20 verification requirements.

## 7. My recommendation

I would design and test both admission paths from the beginning, with unlisted asset admission disabled in production.

This includes implementing the GeckoTerminal pricing adapter, nullable external pricing identifiers, listing verification, independent price corroboration and configuration-controlled admission.

We should also ensure that changing the configuration invalidates any affected cached eligibility decisions.

**Our fundamental architectural principle should be that the platform is capable of supporting arbitrary fungible assets, while admission policy determines which assets are permitted to participate.**

This would allow us to expand support for unlisted assets later without requiring a database migration, pricing service redesign or changes to the round lifecycle.

---

# Mapping Networks and Assets to CoinGecko Platform and Coin IDs

CoinGecko provides two API endpoints that allow us to automate almost the entire mapping process.

| Endpoint | Purpose |
|---|---|
| [`/asset_platforms`](https://docs.coingecko.com/reference/asset-platforms-list) | Map our networks to CoinGecko blockchain identifiers |
| [`/coins/list?include_platform=true`](https://docs.coingecko.com/reference/coins-list) | Map our assets to CoinGecko coin IDs using contract addresses |

Our existing [network and asset schema](ARCHITECTURE3.md#L953) already contains the information required to perform these mappings.

## 1. Mapping our networks

Our existing `networks` table contains the following relevant fields.

```sql
id             uuid
identifier     text
name           text
family         text
environment    text
native_symbol  text
```

CoinGecko provides the following endpoint.

```http
GET /api/v3/asset_platforms
```

It returns information including the following fields.

```json
{
    "id": "ethereum",
    "chain_identifier": 1,
    "name": "Ethereum",
    "native_coin_id": "ethereum"
}
```

For EVM networks, we can match the numeric component of our network identifier against CoinGecko's `chain_identifier`.

| Network | Our identifier | CoinGecko platform ID |
|---|---|---|
| Ethereum | `eip155:1` | `ethereum` |
| Base | `eip155:8453` | `base` |
| Solana | `solana:mainnet` | `solana` |

For non-EVM networks, where `chain_identifier` may be null, I would explicitly configure the mapping.

Since we initially support only a small number of networks, I would actually seed and verify all network mappings during deployment.

## 2. Mapping native currencies

CoinGecko's `native_coin_id` field is particularly convenient for this purpose.

| Network | Native currency | CoinGecko coin ID |
|---|---|---|
| Ethereum | ETH | `ethereum` |
| Base | ETH | `ethereum` |
| Arbitrum One | ETH | `ethereum` |
| Optimism | ETH | `ethereum` |
| Solana | SOL | `solana` |
| Bitcoin | BTC | `bitcoin` |

We can use `native_coin_id` as the initial candidate and explicitly verify each mapping, including networks that share a gas currency or require special handling.

Notice that several of our distinct assets can share the same CoinGecko coin ID.

This is advantageous for our pricing service.

## 3. Mapping ERC-20 tokens

This is where the second endpoint becomes particularly useful.

```http
GET /api/v3/coins/list?include_platform=true
```

CoinGecko returns its active coin catalog, including the contract addresses associated with each blockchain.

For example, the [USDC mapping published by CoinGecko](https://www.coingecko.com/learn/arc-chain-price-market-data-api-guide) contains the following information.

```json
{
    "id": "usd-coin",
    "symbol": "usdc",
    "name": "USDC",
    "platforms": {
        "ethereum": "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48",
        "base": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
        "solana": "EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v",
        "arc": "0x3600000000000000000000000000000000000000"
    }
}
```

Our existing `assets` table already contains:

```sql
id             uuid
network_id     uuid
asset_type     text
token_address  payment_address
```

Consequently, we can perform an exact lookup using:

```text
(CoinGecko platform ID, token address) → CoinGecko coin ID
```

For example:

```text
Our asset
    network_id      → Base
    token_address   → 0x833589...2913

Network mapping
    Base            → base

CoinGecko lookup
    base + 0x833589...2913
                    ↓
                 usd-coin
```

We should normalize validated EVM addresses before comparison and preserve case-sensitive addresses on networks such as Solana.

**We should never automatically map an asset using its symbol or name.** Anyone can deploy an ERC-20 token with the symbol `USDC`.

## 4. How many API calls would this require?

Interestingly, we could retrieve the entire active CoinGecko catalog in a single API request.

I would periodically retrieve the catalog and construct an in-memory reverse lookup table in Go.

```go
type TokenKey struct {
    PlatformID string
    Address    string
}

type CoinGeckoCatalog struct {
    Tokens map[TokenKey]string
}
```

The lookup would then be straightforward.

```go
coinID, found := catalog.Tokens[TokenKey{
    PlatformID: platformID,
    Address:    tokenAddress,
}]
```

| Catalog refresh interval | API calls per 30 days |
|---|---:|
| 24 hours | 30 |
| 12 hours | 60 |
| 6 hours | 120 |
| 1 hour | 720 |

I would initially refresh the catalog every six hours.

For newly registered tokens missing from the cached catalog, we could perform an individual lookup using CoinGecko's [coin data by contract address endpoint](https://docs.coingecko.com/reference/coins-contract-address).

```http
GET /api/v3/coins/{platform_id}/contract/{contract_address}
```

This avoids waiting six hours for a newly listed token to become discoverable.

## 5. Proposed database design

I would introduce two additional tables, keeping CoinGecko-specific information outside our immutable `networks` and `assets` tables.

### `coingecko_networks`

```sql
CREATE TABLE coingecko_networks (
    network_id       uuid PRIMARY KEY REFERENCES networks(id),
    platform_id      text UNIQUE,
    native_coin_id   text,
    verified_at      timestamptz NOT NULL
);
```

### `coingecko_assets`

```sql
CREATE TABLE coingecko_assets (
    asset_id          uuid PRIMARY KEY REFERENCES assets(id),
    coin_id           text,
    listing_status    text NOT NULL DEFAULT 'unknown'
                      CHECK (listing_status IN (
                          'listed',
                          'unlisted',
                          'unknown'
                      )),
    checked_at        timestamptz NOT NULL DEFAULT now(),

    CHECK (listing_status <> 'listed' OR coin_id IS NOT NULL)
);

CREATE INDEX coingecko_assets_coin_id
    ON coingecko_assets (coin_id);
```

Importantly, `coin_id` is **neither unique nor mandatory**.

Multiple network-specific assets can share the same CoinGecko coin ID, and unlisted assets can exist without one.

I would also keep these tables separate from `provider_networks` and `provider_assets`, since those tables describe wallet administration and payment capabilities.

## 6. Example mapping results

Suppose we have the following registered assets.

| Asset ID | Network | Asset | CoinGecko coin ID |
|---|---|---|---|
| A1 | Ethereum | ETH | `ethereum` |
| A2 | Base | ETH | `ethereum` |
| A3 | Arbitrum | ETH | `ethereum` |
| A4 | Ethereum | USDC | `usd-coin` |
| A5 | Base | USDC | `usd-coin` |
| A6 | Solana | USDC | `usd-coin` |
| A7 | Solana | SOL | `solana` |
| A8 | Bitcoin | BTC | `bitcoin` |
| A9 | Ethereum | XYZ | `NULL` |

We have nine registered assets, eight listed assets and only four unique CoinGecko coin IDs.

For this catalog the hourly job uses three token requests, one each for Ethereum, Base and Solana. The five native asset rows share three coin IDs and fit in a single additional request.

```http
GET /api/v3/simple/price?ids=ethereum,solana,bitcoin&vs_currencies=usd&include_last_updated_at=true
```

The three USDC contracts share a CoinGecko ID. Keep each platform and address distinct when checking its listing, requesting a price and verifying a local swap. XYZ remains excluded while unlisted assets are disabled.

## 7. Recommended mapping workflow

```text
             Asset registration
                     │
                     ▼
            Resolve network ID
                     │
                     ▼
              Native asset?
                /        \
              Yes         No
               │           │
        Native coin ID   Contract lookup
               │           │
               └─────┬─────┘
                     │
              Mapping found?
                /        \
              Yes         No
               │           │
             Listed    Direct API lookup
               │           │
               │      Confirm listing status
               │           │
               └─────┬─────┘
                     │
             Persist mapping
                     │
             Apply admission policy
```

An unavailable API, ambiguous mapping or incomplete response should result in `unknown`. An established mapping that unexpectedly changes should require re-verification.

## 8. My recommendation

I would implement three independently managed refresh policies.

| Information | Refresh strategy |
|---|---|
| CoinGecko network mappings | During network registration |
| CoinGecko active coin catalog | Every 6 hours |
| Individual asset mapping | During asset registration and catalog reconciliation |
| Active round reference prices | Hourly platform batches for tokens and a separate native coin batch |
| Other reference prices | Queue for the next batch on demand |
| Exchange liquidity | On demand with caching |

This also means that our initial listed-assets-only policy becomes relatively straightforward to enforce.

```text
listing_status = 'listed'
    → Continue verification

listing_status = 'unlisted'
    → Check allow_unlisted_assets

listing_status = 'unknown'
    → Defer verification
```

**The key architectural principle is that our internal asset identity remains authoritative, while CoinGecko provides an external mapping for market valuation and listing verification.** This preserves our ability to introduce alternative pricing providers and support unlisted assets later.

---

# Round Admission, Hourly Batch Pricing and Recoverability Checks

**Use CoinGecko's standard token prices for admission and verify the actual swap on the selected network.** Once collection begins, the platform honors the agreed amounts even if markets move or an API quota runs out.

## 1. Revised pricing policy

| Operation | Provider | Refresh strategy |
|---|---|---|
| Listing verification | CoinGecko active catalog | Every 6 hours |
| Listed token prices | CoinGecko `/simple/token_price/{id}` | Hourly batches of up to 515 addresses per platform |
| Native coin prices | CoinGecko `/simple/price` | Hourly batches of up to 515 distinct coin IDs across networks |
| Other requested assets | Same endpoints | Queue once for the next scheduled batch |
| Denomination liquidity | 0x | On demand with caching |
| Platform fee conversion viability | 0x | On demand with caching |
| Payout recoverability verification | — | Disabled |
| Actual treasury conversion | 0x | Immediately before execution |

For listed tokens, use the [CoinGecko token price endpoint](https://docs.coingecko.com/demo/reference/simple-token-price). The path parameter is the verified CoinGecko asset platform ID. For example, the Demo request for Circle-issued USDC on Base is

```http
GET https://api.coingecko.com/api/v3/simple/token_price/base?contract_addresses=0x833589fcd6edb6e08f4c7c32d4f71b54bda02913&vs_currencies=usd&include_last_updated_at=true
```

The platform and contract identify the token. CoinGecko returns its **global market average**. There is no second global price call for that token. For native assets without a token contract, use [CoinGecko's coin ID endpoint](https://docs.coingecko.com/demo/reference/simple-price). Keep GeckoTerminal disabled at launch and retain it as a future option for unlisted assets.

A local discount can persist even after a fresh global price arrives. Require the exact network, input amount, token and output currency for the 0x liquidity and fee checks. A valid global price alone never authorizes a round.

## 2. Denomination eligibility as an entry gate

I would consolidate our economic requirements into a single eligibility evaluation.

```text
             Requested denomination
                       │
                       ▼
             Network-specific price
                       │
              Above USDC minimum?
                       │
                       ▼
              Sufficient liquidity?
                       │
                       ▼
           Platform fee convertible?
                       │
                       ▼
           Estimated costs covered?
                       │
                       ▼
               Eligible denomination
                       │
             ───── ENTRY GATE ─────
                       │
                       ▼
                 Collection
                       │
                    Funded
                       │
                    Judging
                       │
                   Settlement
                       │
                   Completed
```

After passing the gate, the round would have no further economic dependency on the pricing service.

We would record the eligibility assessment for auditing and subsequent analysis.

## 3. When should the entry gate occur?

I would recommend the following lifecycle.

| Operation | Economic eligibility required |
|---|---|
| Denomination discovery | Yes, cached |
| Lobby creation | Yes, cached |
| Lobby joining | Yes, cached |
| Round promotion | Yes, cached |
| Opening collection | Final valid assessment |
| Receiving deposits | No |
| Judging | No |
| Settlement | No |
| Refunds | No |
| Completed round | No |

Admission reads the latest scheduled price and reuses valid liquidity evidence. If the price is missing or expired, queue the asset for a batch. If only a swap quote has expired, refresh that quote on demand before admission.

I would place the final gate immediately before opening collection because a lobby could remain open for hours before participants agree to the round.

## 4. What happens if recoverability deteriorates?

Suppose we admit the following round.

| Measurement | At admission | At settlement |
|---|---:|---:|
| Individual contribution | 100 XYZ | 100 XYZ |
| XYZ market price | $0.12 | $0.04 |
| Round market value | $24.00 | $8.00 |
| Platform fee | 6 XYZ | 6 XYZ |
| Platform fee market value | $0.72 | $0.24 |
| Transaction expenses | $0.30 | $0.30 |
| Estimated platform profit | $0.42 | −$0.06 |

The round would still settle normally.

- Winner receives 190 XYZ.
- Judge receives 4 XYZ.
- Platform receives 6 XYZ.
- Operating wallet covers transaction expenses.

The platform absorbs the loss.

This means self-sustainability becomes an economic admission objective, with the platform accepting subsequent market risk. We should maintain sufficient operating reserves to accommodate that risk.

## 5. Treasury conversion becomes a separate operation

I would completely decouple platform fee conversion from round settlement.

```text
             Round settlement
                    │
         ┌──────────┼──────────┐
         │          │          │
       Winner     Judge     Treasury
         95%        2%         3%
                               │
                               ▼
                      Accumulate fees
                               │
                               ▼
                      Treasury conversion
                               │
                               ▼
                     Operating wallet
```

This introduces several advantages.

- Payouts can complete regardless of exchange liquidity.
- Platform fees can accumulate across rounds.
- Multiple fees can be converted in a single transaction.
- Conversion gas expenses can be amortized.
- Treasury conversion failures do not interfere with rounds.

The treasury would still obtain a fresh executable exchange quote and enforce execution safeguards before swapping. It would have no obligation to convert immediately after each round.

## 6. API consumption with hourly refreshes

For 500 distinct token addresses spread evenly over ten CoinGecko platforms, each group of 50 fits in one request. The job needs **10 token requests per hour**. If the job also needs ETH or other native prices, add one shared coin ID request per hour. Count USDC and any other required reference assets in the appropriate batches.

| Scheduled work | Calls per day | Credits in 30 days | Credits in 31 days |
|---|---:|---:|---:|
| Token batches on ten platforms | 240 | 7,200 | 7,440 |
| One native coin batch per hour | 24 | 720 | 744 |
| Active catalog every six hours | 4 | 120 | 124 |
| **Scheduled total** | **268** | **8,040** | **8,308** |
| Optional early rechecks, at most one per hour | 24 | 720 | 744 |
| **Total with every early recheck** | **292** | **8,760** | **9,052** |

These estimates assume every scheduled request succeeds. In a 31-day month the [Demo allowance of 10,000 credits](https://www.coingecko.com/en/api/pricing) leaves 1,692 credits before optional rechecks or 948 if all are used. Additional catalog lookups, retries that succeed, extra batches and other uses of the same account share that allowance. When no native prices are needed, the token and catalog baseline is 7,564 credits.

## 7. Hourly price updates with a fixed request budget

One scheduled job owns reference price requests. Include assets in active rounds, assets needed for pending admissions and requests queued since the last run. A missing or expired price leaves new admissions pending until the job supplies a usable price.

1. Map each listed token to its verified CoinGecko platform ID and canonical contract address. Deduplicate addresses within each platform. Keep case-sensitive addresses intact.
2. Batch up to 515 addresses per platform in `contract_addresses`. Deduplicate native coin IDs across networks and batch them separately. Skip empty batches. Split sooner if a request would exceed the HTTP client's or proxy's URL limit.
3. Store the USD reference by `asset_id`, retaining the provider's `last_updated_at` separately from the fetch time. Missing, stale or ambiguous results cannot extend eligibility. For USDC-denominated checks divide the asset's USD value by the current USDC/USD reference.
4. Reuse the results across denominations, lobbies and rounds. A price refresh never triggers a sweep of 0x quotes. Fetch those on demand for the exact swap and respect their own expiration.

```text
Hourly token calls  = sum over platforms of ceil(distinct addresses / token batch size)
Hourly native calls = ceil(distinct native coin IDs / native batch size)
```

The formulas assume full batches fit within URL limits. Measure actual batch sizes and count every split request. Share one hourly request limit and one credit budget across workers using the same subscription. Deduplicate scheduled runs. Reserve capacity for the catalog and the remaining regular updates before admitting optional work. Count retries against the request limit. If capacity runs out, defer optional rechecks first, then queue remaining batches fairly. A missing price can delay a new admission but must never block an existing payout or refund.

## 8. Handling a low quote between hourly updates

**I would use 90% as the threshold for an early price recheck and retain 99% as the initial admission target.** A low ratio can reflect a price move since the hourly update, shallow liquidity, swap fees or the quote's slippage allowance. Lowering the admission target to 90% would allow all of those causes to pass the same test.

Suppose the cached reference value of 100 XYZ is 12 USDC. The current quote gives a minimum of 11.34 USDC, or 94.5% of the cached value. Consider what a fresh reference and a new quote could reveal.

| Scenario | Updated reference | New minimum proceeds | Recoverability | Result |
|---|---:|---:|---:|---|
| Market price fell 5% | 11.40 USDC | 11.34 USDC | 99.47% | Passes the ratio test |
| Market price held steady | 12.00 USDC | 11.34 USDC | 94.50% | Remains ineligible |

Both examples clear a 90% threshold. With the hourly reference alone, we cannot tell them apart. The reverse is also possible. A rising price can hide poor execution against an older, lower reference. The ratio alone cannot establish market depth.

First enforce the absolute requirements. The contribution must clear the configured USDC floor, the required routes must have liquidity and the minimum proceeds from converting the exact 3% fee must cover all estimated costs and the safety margin. A favorable ratio cannot override a failed requirement.

For each required conversion, compare the quoted minimum with the cached reference value of the exact input, expressed in the same output currency. Apply the following policy to new admissions.

| Recoverability | Action |
|---|---|
| At least 99% | Pass this check if the evidence is current. |
| At least 90% but below 99% | Defer admission and queue the relevant pricing addresses for one early batch. |
| Below 90% | Keep the denomination ineligible until the next regular refresh. |

**Allow at most one extra CoinGecko price request per hour across the entire platform.** At half past the hour, if there are pending rechecks and sufficient credits, choose the oldest pending request and fill one compatible token or native coin batch. Reuse fresh references for the other side of the pair. Anything that needs a second request, arrives later or still fails waits for the next regular run. Repeated user requests cannot trigger additional price calls.

When a pending admission is reconsidered, use a valid amount-specific quote or obtain a fresh one on demand. The [0x minimum output](https://docs.0x.org/evm/0x-swap-api/additional-topics/pool-fees) already reflects the slippage allowance. A 1% allowance can use up the entire margin of a 99% recoverability test even before fees. Calibrate the two settings together using observed quotes. The [0x explanation of price impact and slippage](https://help.0x.org/articles/3626232596-slippage-price-impact-and-prices-what-integrators-need-to-know) explains why a quote can still be unfavorable when a route exists.

The optional batch costs at most 744 credits in a 31-day month, already included in the upper estimate in section 6. Track and rate-limit on-demand 0x calls separately.

Setting the extra request budget to zero gives the simplest policy. Every low ratio then waits for the next hourly update. Neither policy triggers a recoverability check after collection opens.

## 9. Proposed launch configuration

This example accommodates ten token batches and one native batch per hour. Catalog calls have a separate schedule and share the monthly allowance. Configure the actual account limits separately so a plan change does not affect eligibility rules.

```toml
[pricing]
reference_price_refresh_interval = "1h"
reference_price_ttl = "1h"
listing_catalog_ttl = "6h"
allow_unlisted_assets = false
token_batch_size = 515
native_batch_size = 515
max_regular_price_requests_per_hour = 11
max_extra_price_requests_per_hour = 1
minimum_recoverability_bps = 9900
early_recheck_minimum_bps = 9000
```

I would also retain on-demand liquidity verification, independent quote expiration, operating reserves and asynchronous treasury conversions.

**The fundamental principle is that pricing and liquidity determine whether the platform should accept a new financial obligation. Once accepted, the platform must fulfill that obligation regardless of subsequent market conditions.**

---

# API Usage and Plan Reviews

Start on **CoinGecko Demo for noncommercial development** and use Circle Wallets' free monthly allowance. Measure usage from the first request. Review capacity before a provider limit interrupts service. A plan change requires an explicit decision.

## What to measure

| Provider | Measure for capacity planning | Measure for cost |
|---|---|---|
| CoinGecko | HTTP attempts per minute, hour and day, batch sizes, queued assets and stale or missing prices | Successful requests, remaining credits and expected usage at the next reset |
| Circle Wallets | HTTP attempts per hour and day, peak requests per minute, retries and throttling by operation | Monthly distinct active wallet addresses and estimated fees beyond the free allowance |

**CoinGecko.** [Demo includes 10,000 monthly credits and 100 requests per minute](https://www.coingecko.com/en/api/pricing). For these [REST requests](https://docs.coingecko.com/reference/authentication), an HTTP 200 consumes one credit regardless of how many prices were returned. HTTP 4xx and 5xx responses consume rate capacity without using monthly credits. Treat timeouts with an unknown provider outcome conservatively until the dashboard confirms usage. [Commercial use requires a paid plan](https://support.coingecko.com/articles/1043089972-what-are-the-differences-between-commercial-and-custom-licenses), even below the traffic limits. Obtain commercial rights before using the data in the fee-earning service. Publicly displaying the data also requires attribution under the standard license.

**Circle Wallets.** [Circle's fee schedule](https://help.circle.com/support/en/developer-services-product-fee-schedule?id=kb_article_view&sysparm_article=KB0010546) includes the first 1,000 monthly active wallet addresses for free, then charges progressively. Creating a wallet, receiving or sending funds, or signing can make an address active. Count a qualifying address once per billing month, even if several calls or days of activity are involved. Repeated balance polling increases traffic without creating more active wallets.

With two distinct new addresses per round, 500 provisioned rounds alone would use the 1,000-address allowance. Include abandoned rounds with provisioned wallets, operating wallets, treasury wallets and earlier wallets active again this month. Monitor network fees and gas sponsorship separately. Crossing Circle's allowance can incur charges automatically.

## Hourly counters and daily reports

Instrument the outbound HTTP clients for both providers. Count each actual attempt, including retries, pagination and polling, once. A cache hit or an inbound webhook makes no outbound request. Track cache hits separately.

- Aggregate by UTC hour, provider, account alias, environment, HTTP method, endpoint template and network where applicable. Use a single `multi_network` label for a shared native batch. Never record API keys, query strings, wallet addresses or request bodies in metric labels.
- Record total attempts, successes, HTTP 429 responses, other 4xx responses, 5xx responses, timeouts and transport failures. Retries are a subset of attempts. For CoinGecko also record credits, addresses or IDs requested, prices returned and the reason for each call, such as scheduled pricing, early recheck or catalog sync.
- Sum the hourly counters into daily totals. Preserve the highest one-minute request count and use a live limiter for short bursts. Keep a separate deduplicated set of qualifying Circle addresses for the billing month. Summing daily unique wallet counts would count returning wallets more than once.
- Combine all workers and credentials drawing from the same provider allowance. Reconcile estimated usage daily with the provider dashboards and align monthly totals with each account's actual reset date. Use the [Circle Developer Console](https://www.circle.com/wallets) to check wallet activity and the [CoinGecko dashboard](https://docs.coingecko.com/demo/reference/authentication) to check credit consumption.

For example, a throttled CoinGecko request followed by a successful retry records two attempts, one retry, one 429 and one credit. A successful Circle request creating two previously unused wallet addresses records one attempt and two new monthly active wallets.

## When to review capacity

Show month-to-date consumption, remaining allowance, projected usage at reset and the estimated exhaustion date. Forecast CoinGecko usage from the remaining scheduled batches plus recent daily consumption from other calls. For Circle, project the daily rate of newly active addresses. Use the following initial alert thresholds and adjust them after observing traffic.

| Trigger | Response |
|---|---|
| 80% of the allowance used | Review consumption by endpoint and remaining days. |
| 90% used or forecast to exhaust the allowance before reset | Notify operators. Review duplicate work, retries and batch utilization. Defer optional CoinGecko rechecks if they would consume capacity needed for regular updates. Estimate Circle charges for the remaining period. |
| Repeated 429 responses or sustained pressure on a rate limit | Investigate bursts and apply backoff. Preserve payment idempotency and reserve capacity for settlement and reconciliation. |

Upgrade CoinGecko when the remaining workload requires more credits or throughput after batching, or when commercial licensing requires it. An alert alone does not change the subscription. On Circle, use the wallet forecast to budget for pay-as-you-go charges. Neither provider's cost threshold changes an existing round's obligations.
