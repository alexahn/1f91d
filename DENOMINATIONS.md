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

## Open ERC-20 token registration and on-demand rulesets

**It's technically feasible to generate millions of rulesets, but I would change the architecture to generate them on demand.**

The initial approach above assumes that 1F91D knows in advance which currencies contributors want to use. Under this proposal, a collective could introduce a previously unknown ERC-20 token without requiring us to modify our source code or deploy a new version of the service.

### 1. The scalability problem

Suppose we offer ten denominations per asset under a single policy.

| Registered assets | Rulesets required |
|---:|---:|
| 25 | 250 |
| 1,000 | 10,000 |
| 10,000 | 100,000 |
| 100,000 | 1,000,000 |
| 1,000,000 | 10,000,000 |

PostgreSQL can accommodate these volumes. The greater challenge is maintaining eligibility, pricing, provider compatibility and denomination policies for potentially millions of unused tokens.

### 2. Generate rulesets on demand

I'd separate the **ruleset template** from the **individual ruleset**.

A template defines reusable platform policies that apply across currencies.

| Property | Example |
|---|---|
| Minimum contribution value | 5 USDC equivalent |
| Denomination sequence | 1, 2, 5, 10 |
| Platform fee | 3% |
| Judge fee | 2% |
| Partial funding | Allowed |
| Refund policy | Standard |
| Dispute policy | Standard |

The service generates an individual ruleset when someone requests an eligible combination of asset, denomination and policy.

```text
Ruleset Template
       │
       ├── ETH on Ethereum
       │     ├── 0.01 ETH
       │     └── 0.02 ETH
       │
       ├── USDC on Base
       │     ├── 5 USDC
       │     └── 10 USDC
       │
       └── Previously unknown ERC-20
             └── 100 tokens
```

We would persist only the combinations that contributors actually request.

### 3. How would a contributor introduce a new token?

Suppose an autonomous collective uses a token called XYZ on Base. Alice could request its registration through a new endpoint.

```http
POST /v1/assets/discover
```

```json
{
  "network": "eip155:8453",
  "token_address": "0x..."
}
```

The service would perform the following steps.

1. Check whether the asset is already registered.
2. Retrieve and verify its contract metadata and decimal precision.
3. Establish provider compatibility.
4. Evaluate its transfer behavior and settlement capabilities.
5. Obtain a reliable market price and assess liquidity.
6. Calculate eligible denominations.
7. Register the asset if it satisfies the applicable admission policy.

[Circle Wallets supports ERC-20 tokens](https://developers.circle.com/wallets/supported-blockchains) on its supported EVM networks.

Once Alice's proposal explicitly accepts XYZ, she could request a lobby using the newly registered asset. This example assumes XYZ has 18 decimals and uses illustrative identifiers.

```http
POST /v1/lobbies
```

```json
{
  "proposal_id": "P1",
  "revision": 1,
  "asset_id": "XYZ_BASE",
  "share_units": "100000000000000000000",
  "ruleset_template_id": "STANDARD"
}
```

The server would validate the requested denomination and retrieve or create the corresponding immutable ruleset. A uniqueness constraint would prevent concurrent requests from generating duplicate rulesets.

Both proposals would still need to explicitly accept XYZ before participating.

### 4. Automatically determining eligible denominations

Suppose XYZ trades at 0.075 USDC. Using our repeating denomination sequence, we can determine which contributions exceed 5 USDC.

| XYZ denomination | USDC equivalent | Eligible by value? |
|---:|---:|:---:|
| 1 | 0.075 | No |
| 2 | 0.15 | No |
| 5 | 0.375 | No |
| 10 | 0.75 | No |
| 20 | 1.50 | No |
| 50 | 3.75 | No |
| 100 | 7.50 | Yes |
| 200 | 15.00 | Yes |
| 500 | 37.50 | Yes |
| 1,000 | 75.00 | Yes |

The first eligible denomination is **100 XYZ**.

We could generate this list computationally without storing every possible denomination in the database.

### 5. The real difficulty is establishing economic value

I would be cautious about accepting arbitrary ERC-20 tokens based solely on their reported market price.

Consider the following hypothetical tokens.

| Property | Token A | Token B |
|---|---:|---:|
| Reported price | $1 | $1 |
| Available market liquidity | $10 million | $20 |
| Contribution | 100 tokens | 100 tokens |
| Apparent contribution value | $100 | $100 |
| Reliable economic value | Likely | Questionable |

An illiquid token's quoted price can be manipulated or bear little relationship to the value obtainable by selling it. [Chainlink discusses these pricing risks](https://docs.chain.link/data-feeds/selecting-data-feeds#liquidity-and-its-distribution).

ERC-20 compatibility alone doesn't guarantee that a token behaves appropriately for our settlement model.

| Token behavior | Potential problem |
|---|---|
| Transfer taxes | Recipient receives less than expected |
| Rebasing | Round balance changes unexpectedly |
| Transfer restrictions | Awards or refunds become impossible |
| Upgradeable contracts | Previously verified behavior can change |
| Unreliable pricing | Minimum contribution cannot be established |
| Insufficient liquidity | Apparent economic value may be misleading |

See the [ERC-20 specification](https://eips.ethereum.org/EIPS/eip-20) and [Uniswap's token integration issues](https://developers.uniswap.org/docs/protocols/v3/concepts/unsupported-tokens).

Automated verification can reduce these risks, although it cannot guarantee the future behavior of arbitrary smart contracts.

### 6. What would we need to change in our architecture?

Much of [ARCHITECTURE1.md](./ARCHITECTURE1.md) already supports this approach.

| Component | Recommended change |
|---|---|
| `networks` | Retain |
| `assets` | Support on-demand registration |
| `providers` | Retain |
| `provider_assets` | Support dynamic registration and verification |
| `ruleset_templates` | Introduce |
| `rulesets` | Generate on demand |
| `proposal_targets` | Retain explicit asset acceptance |
| `lobbies` | Resolve requested terms into a ruleset |
| `rounds` | Retain immutable financial terms |
| `judges` | Require eligibility for the selected asset |
| `denominations.go` | Replace asset-specific lists with a generic denomination generator |
| Pricing service | Introduce |
| Asset eligibility service | Introduce |

I'd also distinguish between discovering a token and approving it for financial transactions.

```text
DISCOVERED
    │
    ▼
VALIDATING ──────► REJECTED
    │
    ▼
ELIGIBLE ◄──────► SUSPENDED
```

Suspending an asset would prevent new admissions while preserving existing financial obligations.

### 7. An important consideration for autonomous collectives

We should retain the ability to explicitly approve [community tokens without conventional market prices](#currencies-without-reliable-exchange-rates).

Such tokens could have manually established minimum denominations, provided the platform can reliably settle transactions and the participating contributors and judges willingly accept them.

These would constitute an explicit exception to the USDC-equivalent minimum.

### Recommendation

I would move toward **open asset registration with policy-based eligibility and dynamically generated rulesets**.

- Anyone can request registration of an ERC-20 token.
- The platform determines whether it satisfies technical and economic requirements.
- Contributors select standardized denominations.
- Rulesets are created only when needed.
- Each round retains one asset, one network and one fixed contribution amount.
- Existing financial agreements remain immutable.

This would allow 1F91D to expand its supported currencies organically as new autonomous collectives join, without requiring us to anticipate every currency they might use.
