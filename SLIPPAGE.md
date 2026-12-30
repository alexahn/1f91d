# Slippage Tolerance and Recoverability in 1F91D’s 0x Swap API Integration

Yes, I was referring to the `slippageBps` query parameter. And you're correct that **100 Bps equals 1%**.

However, we should keep `recoverability_bps` and `slippageBps` independent because they measure two different things.

## 1. What is Bps?

Bps stands for **basis points**, a standard financial unit for expressing percentages. One basis point equals 0.01%.

| Basis points (Bps) | Percentage | Parts per million (PPM) |
|---:|---:|---:|
| 1 | 0.01% | 100 |
| 10 | 0.10% | 1,000 |
| 50 | 0.50% | 5,000 |
| 100 | 1% | 10,000 |
| 500 | 5% | 50,000 |
| 9,900 | 99% | 990,000 |
| 10,000 | 100% | 1,000,000 |

Incidentally, [0x has deprecated `slippageBps`](https://docs.0x.org/api-reference/evm-ap-is/swap/allowanceholder-getprice) in favor of `slippagePpm`, which provides greater precision. The two parameters are mutually exclusive.

We can continue using basis points internally and convert them when communicating with 0x.

## 2. What is the difference between recoverability and slippage?

| | Recoverability | Slippage |
|---|---|---|
| Parameter | `recoverability_bps` | `slippageBps` |
| Defined by | 1F91D | 0x Swap API request |
| Reference | Market value of the asset | Expected proceeds of the swap |
| Purpose | Minimum acceptable recovery of market value | Maximum acceptable deterioration during execution |
| Example | 99% | 1% |

Suppose CoinGecko tells us that 100 XYZ is worth $100.

We ask 0x how much USDC we could obtain by selling those 100 XYZ.

0x determines that the expected proceeds are 98 USDC because of trading fees, available liquidity and price impact.

We specify a slippage tolerance of 1%.

| Metric | Value |
|---|---:|
| CoinGecko reference value | $100.00 |
| Expected swap proceeds | 98.00 USDC |
| Maximum slippage | 1% |
| Minimum swap proceeds | 97.02 USDC |
| Expected recoverability | 98% |
| Minimum recoverability | 97.02% |

Assuming USDC is worth $1, this asset would fail our 99% recoverability requirement.

**0x has no knowledge of our CoinGecko reference price or our recoverability requirement.** It can return a perfectly valid quote that fails our eligibility criteria.

## 3. Should we pass `recoverability_bps` as `slippageBps`?

No. That would have a particularly undesirable consequence.

```text
recoverability_bps = 9900
slippageBps       = 9900
```

We would be telling 0x that we are willing to tolerate **99% slippage**.

A swap expected to return 100 USDC could potentially return as little as 1 USDC.

We might instead consider calculating the complement.

```text
slippage_bps = 10000 - recoverability_bps
             = 10000 - 9900
             = 100
```

However, even this does not guarantee 99% recoverability because the expected swap proceeds might already be below the reference value.

I would configure these independently.

## 4. What does the API return when slippage exceeds our tolerance?

There are two distinct stages.

### When requesting a price or quote

Suppose we request a price with 1% slippage tolerance.

The following is a simplified illustrative response for USDC, which has six decimal places.

```json
{
    "liquidityAvailable": true,
    "buyAmount": "100000000",
    "minBuyAmount": "99000000"
}
```

| Field | Meaning |
|---|---|
| `liquidityAvailable` | A trading route is available |
| `buyAmount` | Expected proceeds of 100 USDC |
| `minBuyAmount` | Minimum acceptable proceeds of 99 USDC |

The API cannot know how much the market will move between obtaining the quote and executing the transaction. It establishes the minimum acceptable output.

If there is insufficient liquidity to obtain a quote, [0x returns `liquidityAvailable: false`](https://docs.0x.org/docs/introduction/faq).

### When executing the transaction

Suppose the market moves after we receive the executable quote.

| Actual available proceeds | Slippage | Transaction result |
|---|---:|---|
| 101.00 USDC | Favorable | Succeeds |
| 100.00 USDC | 0% | Succeeds |
| 99.50 USDC | 0.5% | Succeeds |
| 99.00 USDC | 1% | Succeeds |
| 98.99 USDC | 1.01% | Reverts |
| 95.00 USDC | 5% | Reverts |

These outcomes assume there are no other transaction failures.

If the output falls below `minBuyAmount`, [the transaction reverts on-chain](https://docs.0x.org/evm/0x-swap-api/additional-topics/pool-fees). The exchange does not occur, but we can still incur [gas expenses](https://ethereum.org/en/developers/docs/gas/).

## 5. How should we implement this in 1F91D?

I would retain our existing recoverability calculation.

```text
recoverability_passed =
    min_buy_amount × 10000 >= reference_amount × recoverability_bps
```

Both amounts must be expressed in the same currency and base units.

We should use the actual `minBuyAmount` returned by 0x. We should never deduct slippage a second time.

I would consider the following configuration when testing our liquidity and eligibility checks.

```toml
[pricing]
minimum_recoverability_bps = 9900

[exchange]
slippage_bps = 50
```

This would give us a 99% recoverability requirement and a 0.5% slippage tolerance.

| Reference value | Expected proceeds | Minimum proceeds | Eligible by recoverability |
|---:|---:|---:|:---:|
| $100 | $100.00 | $99.500 | Yes |
| $100 | $99.80 | $99.301 | Yes |
| $100 | $99.50 | $99.0025 | Yes |
| $100 | $99.40 | $98.903 | No |
| $100 | $99.00 | $98.505 | No |

These are illustrative calculations. The appropriate tolerance needs to be established through testing.

My recommendation is to keep **recoverability as an admission policy and slippage as an exchange policy**. We can initially use 0x's default 1% tolerance if preferred, but we should measure its effect on denomination eligibility before committing to it.

## 6. Hourly reference prices, 80% recoverability and 0x swap slippage

I understand your concern about hourly price updates, and I think relaxing the recoverability requirement is reasonable. However, there is an important distinction between **price movement, price impact and slippage** that affects how we should implement this.

### 1. What does the 0x API return if slippage exceeds `slippageBps`?

**The `/price` endpoint does not reject a price simply because the asset has fallen by more than your specified slippage tolerance.**

Suppose we make the following request. For readability, XYZ and USDC stand in for their token contract addresses.

```http
GET https://api.0x.org/swap/allowance-holder/price
    ?chainId=1
    &sellToken=XYZ
    &buyToken=USDC
    &sellAmount=100000000
    &slippageBps=100
```

Assume these conditions.

- An hour ago, CoinGecko valued our XYZ at $100.
- Since then, XYZ has fallen by 30%.
- The current exchange value is $70.
- We specified a slippage tolerance of 1%.

The API could return the following simplified response.

```json
{
    "liquidityAvailable": true,
    "buyAmount": "70000000",
    "minBuyAmount": "69300000"
}
```

| Field | Value |
|---|---:|
| Our cached reference value | $100.00 |
| Current expected proceeds (`buyAmount`) | $70.00 |
| Slippage tolerance | 1% |
| Minimum proceeds (`minBuyAmount`) | $69.30 |
| Recoverability | 69.3% |

**The API successfully returns a price despite the asset losing 30% of its value.**

It has no knowledge of our cached $100 reference value.

The [0x price endpoint](https://docs.0x.org/api-reference/evm-ap-is/swap/allowanceholder-getprice) uses the slippage parameter to establish acceptable deterioration relative to its own current exchange estimate.

### 2. So when does slippage actually exceed the tolerance?

Slippage occurs between obtaining a quote and executing the swap.

```text
12:00:00   CoinGecko reference price       $100.00
               │
               │ Asset loses 30%
               ▼
12:45:00   0x expected swap proceeds        $70.00
           0x minimum swap proceeds         $69.30
               │
               │ Market continues moving
               ▼
12:45:10   Actual available proceeds        $68.00
```

In this example, the executable swap would revert because $68 is below the required $69.30 minimum.

| Situation | Result |
|---|---|
| Asset has fallen 30% since our last CoinGecko update | 0x can return a normal price |
| Significant price impact from selling a large amount | 0x can return a normal price with lower proceeds |
| Insufficient liquidity to find a route | 0x returns `liquidityAvailable: false` |
| Proceeds fall below `minBuyAmount` during execution | The swap reverts on-chain |

The distinction is documented in the [0x FAQ](https://docs.0x.org/docs/introduction/faq) and [minimum output documentation](https://docs.0x.org/evm/0x-swap-api/additional-topics/pool-fees).

Because our liquidity service only requests indicative prices, it never reaches the execution stage.

### 3. Should recoverability equal 10000 − slippageBps?

No. That relationship only holds when the expected swap proceeds exactly equal our reference value, ignoring rounding.

We can approximate the relationship with these two calculations.

```text
minimum_proceeds =
    expected_proceeds × (1 − slippage_tolerance)

recoverability =
    minimum_proceeds / reference_value
```

Consider a cached reference value of $100.

| Current exchange value | Slippage tolerance | Minimum proceeds | Recoverability |
|---:|---:|---:|---:|
| $110 | 1% | $108.90 | 108.90% |
| $100 | 1% | $99.00 | 99.00% |
| $95 | 1% | $94.05 | 94.05% |
| $90 | 1% | $89.10 | 89.10% |
| $85 | 1% | $84.15 | 84.15% |
| $80 | 1% | $79.20 | 79.20% |
| $70 | 1% | $69.30 | 69.30% |

In practice, we should always use the returned `minBuyAmount` directly.

### 4. Should we change `recoverability_bps` to 8000?

I think **8000 is a reasonable initial value to evaluate**, given our hourly pricing schedule, provided we understand what we are permitting.

Our existing 99% requirement leaves very little room for the combined effects of these factors.

- Market price movement between hourly updates.
- Exchange trading fees.
- Price impact.
- Slippage tolerance.
- Differences between global CoinGecko prices and network-specific exchange prices.

With your proposed 80% requirement and the default 1% slippage tolerance, our eligibility results would look like this.

| Cached reference | Current exchange value | Minimum proceeds | Eligible by recoverability |
|---:|---:|---:|:---:|
| $100 | $110 | $108.90 | Yes |
| $100 | $100 | $99.00 | Yes |
| $100 | $95 | $94.05 | Yes |
| $100 | $90 | $89.10 | Yes |
| $100 | $85 | $84.15 | Yes |
| $100 | $81 | $80.19 | Yes |
| $100 | $80 | $79.20 | No |
| $100 | $75 | $74.25 | No |

This would accommodate approximately a **19.19% decline** in expected exchange value before failing the recoverability check.

There is one downside. An asset whose market price has remained perfectly stable but whose liquidity is so poor that exchanging it costs 19% of its value could also qualify. We should consider whether we are comfortable with that.

### 5. Why we shouldn't set `slippageBps` to 2000

Suppose we configure both parameters as follows.

```toml
recoverability_bps = 8000
slippage_bps = 2000
```

We would obtain these results.

| Cached reference | Current exchange value | Minimum proceeds | Eligible by recoverability |
|---:|---:|---:|:---:|
| $100 | $100 | $80 | Yes |
| $100 | $99 | $79.20 | No |
| $100 | $95 | $76 | No |
| $100 | $90 | $72 | No |
| $100 | $85 | $68 | No |

Ironically, we would be back to our original problem. Even a 1% decline in market value could make the denomination ineligible.

We would also be authorizing potentially severe execution losses during actual exchanges.

### 6. My recommendation for 1F91D

I would start with the following configuration for testing.

```toml
[pricing]
reference_price_refresh_interval = "1h"
reference_price_ttl = "1h"
minimum_recoverability_bps = 8000

[liquidity]
cache_ttl = "15m"
```

I would continue omitting the slippage parameter when requesting indicative prices, allowing 0x to use its documented default of 1%.

Our admission service would then perform the following checks independently.

| Check | Requirement |
|---|---|
| Liquidity | `liquidityAvailable = true` |
| Recoverability | Minimum proceeds ≥ 80% of reference value |
| Contribution floor | Minimum proceeds ≥ 5 USDC |
| Profitability | Maintenance-fee proceeds cover operating costs and required margin |

We would also need to revise our existing 90% early price recheck threshold in [ARCHITECTURE4.md](ARCHITECTURE4.md#cache-and-recheck-rules), since it currently assumes a 99% recoverability requirement.

**The important point is that recoverability protects us against discrepancies between our cached reference price and the current exchange value. Slippage protects us against adverse changes between obtaining an exchange quote and executing it.**

They solve two different problems, and I would keep them independent.

## 7. Configuring a shared slippage tolerance for 0x prices and quotes

Yes, I think that's the simplest approach. I would call it `exchange_slippage_bps` so that the unit is explicit and consistent with `recoverability_bps`.

### 1. Recommended configuration

```toml
[pricing]
reference_price_refresh_interval = "1h"
reference_price_ttl = "1h"
minimum_recoverability_bps = 8000

[liquidity]
cache_ttl = "15m"

[exchange]
slippage_bps = 100
```

| Configuration | Initial value | Meaning |
|---|---:|---|
| `minimum_recoverability_bps` | 8000 | Recover at least 80% of the reference value |
| `slippage_bps` | 100 | Tolerate up to 1% execution slippage |

### 2. Use the same configuration for all exchange requests

| Operation | Endpoint | Slippage |
|---|---|---:|
| Contribution liquidity check | `/price` | 1% |
| Maintenance-fee liquidity check | `/price` | 1% |
| Maintenance-fee executable assessment | `/quote` | 1% |
| Treasury exchange | `/quote` | 1% |

This ensures our admission calculations reflect the same slippage tolerance we intend to use during execution.

Since [0x has deprecated `slippageBps`](https://docs.0x.org/api-reference/evm-ap-is/swap/allowanceholder-getprice), our exchange adapter would convert basis points to parts per million.

```go
slippagePpm := config.Exchange.SlippageBps * 100
```

We would explicitly send `slippagePpm=10000` with every request.

### 3. Does this affect our liquidity cache key?

No. Since slippage is a global configuration variable, our cache key remains

```text
(sell_asset_id, buy_asset_id, sell_units)
```

If we change the configured slippage, we invalidate the affected cached liquidity results and dependent eligibility assessments.

**I would adopt this design.** It gives us explicit control over slippage, removes dependence on provider defaults, and allows us to adjust the tolerance independently of recoverability as we accumulate operational experience.
