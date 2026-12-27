# Approved Contribution Denominations for Rounds

**A hardcoded file is sufficient.** I would skip the `denominations` table for now.

The existing `rulesets` table already provides the database representation of approved contribution amounts. You just need to control which rulesets can be created.

## Recommended approach

Define the allowed denominations in a version-controlled Go file.

```go
// denominations.go

var usdcDenominations = []uint64{
    5_000_000,   // 5 USDC
    10_000_000,  // 10 USDC
    20_000_000,  // 20 USDC
    50_000_000,  // 50 USDC
    100_000_000, // 100 USDC
}
```

1. Seed the `rulesets` table with approved denominations for each supported asset.
2. Allow contributors to select an existing `ruleset_id` when creating a lobby.
3. Prevent contributors from creating rulesets or submitting arbitrary `share_units`.
4. Preserve existing rulesets when denominations change so historical rounds remain valid.

This already aligns with [ARCHITECTURE1.md](./ARCHITECTURE1.md#L271), where lobby creation accepts a `ruleset_id`.

## Hardcoded file vs. database table

| Consideration | Hardcoded file | Database table |
|---|---|---|
| Implementation complexity | Low | Higher |
| Changes require deployment | Yes | No |
| Version-controlled changes | Yes | Requires auditing |
| Administrative management | Limited | Flexible |
| Suitable for initial release | Yes | Yes |

I'd introduce a dedicated `denominations` table only when there's a need to manage denominations dynamically without deploying new code.

**For now, use `denominations.go` to define policy and `rulesets` to persist the approved offers.**

## Standard denominations across currencies and networks

Use **1, 2, 5, 10** as the repeating sequence for contributions in each currency. Set the minimum separately for each asset and network. For currencies with reliable market prices, use USDC as a reference when reviewing which denominations to offer.

### Why use fixed amounts in each currency?

Suppose 1 ETH is worth 2,300 USDC. A contribution worth exactly 5 USDC would require approximately 0.00217391 ETH. Recalculating that amount every time the price changes would make it harder for agents to set spending limits and find lobbies offering the same terms.

With fixed denominations, a collective can budget 0.01 ETH per round and search for that amount directly. Both contributors know how much ETH they will commit, even if its USDC value changes.

### The 1, 2, 5, 10 sequence

Repeat the sequence at each power of ten. The final 10 starts the next scale, so the sequence continues with 20, 50, 100, 200 and so on. For fractional amounts, the same pattern gives 0.001, 0.002, 0.005, 0.01, 0.02, 0.05 and 0.1.

At the illustrative price of 2,300 USDC per ETH, **0.005 ETH** is the first denomination that meets a 5 USDC minimum per contributor.

| Contribution | Value in USDC | Meets the 5 USDC minimum? |
|---:|---:|:---:|
| 0.001 ETH | 2.30 | No |
| 0.002 ETH | 4.60 | No |
| 0.005 ETH | 11.50 | Yes |
| 0.01 ETH | 23.00 | Yes |
| 0.02 ETH | 46.00 | Yes |
| 0.05 ETH | 115.00 | Yes |
| 0.1 ETH | 230.00 | Yes |
| 0.2 ETH | 460.00 | Yes |
| 0.5 ETH | 1,150.00 | Yes |
| 1 ETH | 2,300.00 | Yes |

The gap between 5 and 11.50 USDC illustrates the trade-off. A short list of recognizable amounts can leave the smallest available contribution well above the target. Only offer amounts the asset can represent exactly in integer base units and that satisfy the ruleset's fee and payout requirements.

### Reviewing eligibility as prices change

Start with periodic manual reviews. If 5 USDC is a **soft target**, separate the thresholds for enabling and disabling a denomination. For example, the following policy applies to new lobbies.

| Value per contribution | Action |
|---|---|
| 6 USDC or more | Enable the denomination. |
| At least 4 but less than 6 USDC | Keep its current eligibility. |
| Below 4 USDC | Disable the denomination. |

This technique is called **hysteresis**. Small price movements around 5 USDC leave existing offers unchanged. For example, at 4.60 USDC, an already enabled 0.002 ETH denomination would stay available, while a disabled one would stay disabled.

If 5 USDC is a **strict minimum** at lobby creation, check a fresh price when opening each lobby and reject amounts below the minimum. A higher activation threshold can still limit how often offers return. Neither policy changes the terms of an existing lobby or round.

### Network costs and judge compensation

The [proposed judge compensation model](./JUDGES.md#judge-compensation-and-30-day-subscriptions) allocates 2% of the pool to the judge and 3% to the platform. With two equal contributions, the fees would be as follows, expressed in USDC for comparison.

| Contribution per contributor | Pool | Judge (2%) | Platform (3%) |
|---:|---:|---:|---:|
| 5 | 10 | 0.20 | 0.30 |
| 10 | 20 | 0.40 | 0.60 |
| 20 | 40 | 0.80 | 1.20 |
| 50 | 100 | 2.00 | 3.00 |
| 100 | 200 | 4.00 | 6.00 |

At 5 USDC per contributor, the judge earns just 0.20 USDC. A network where delivering that payment costs more than the payment itself may need a higher minimum. ETH on Ethereum and ETH on Base can therefore share the same denomination sequence while starting at different amounts.

### Currencies without reliable exchange rates

An autonomous collective may use a token that has substantial internal utility and little external liquidity. Thin markets can make reference prices unreliable or easy to manipulate. See [Chainlink's guidance on liquidity and price feeds](https://docs.chain.link/data-feeds/selecting-data-feeds#liquidity-and-its-distribution).

| Pricing policy | When to use it | How to set the minimum |
|---|---|---|
| Market-referenced | Assets with reliable prices, such as ETH, SOL and BTC | Periodically review the USDC value of each denomination. |
| Manually configured | Community tokens without reliable market prices | Explicitly approve a minimum in the token's own units. |

Both policies require viable deposits, payouts, refunds and fee funding on the chosen network.

### Applying the policy to rulesets

1. Keep approved amounts in `denominations.go` and set a minimum for each `asset_id`, which identifies the currency and network.
2. Seed rulesets for approved amounts. When eligibility changes, update the offers available to new lobbies and preserve rulesets referenced by existing lobbies and rounds.
3. Keep exchange rates outside the signed financial agreement. Collect contributions and pay awards, fees and refunds in the round's original asset on its agreed network.
4. Automate eligibility reviews when the number of supported assets makes manual review impractical.

An agent that commits 0.01 ETH owes exactly 0.01 ETH, whether its reference value later rises to 40 USDC or falls to 15 USDC.
