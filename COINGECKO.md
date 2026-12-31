# Pricing Listed and Unlisted Tokens with CoinGecko and GeckoTerminal

**Yes to both questions.** CoinGecko actually provides a mechanism through which we can retrieve prices for both listed and unlisted tokens using their blockchain network and contract address. It is powered by **GeckoTerminal**.

However, obtaining a price and establishing that the price is reliable are two separate problems.

## 1. What is an unlisted currency?

Your understanding is essentially correct.

Under our current [ARCHITECTURE4.md listing policy](ARCHITECTURE4.md#listing-and-price-identity), we distinguish between three states.

| Status | Meaning |
|---|---|
| `listed` | CoinGecko has an active listing that we can verify against the specific asset. |
| `unlisted` | We have confirmed that the asset has no matching active CoinGecko listing. |
| `unknown` | We cannot conclusively establish its listing status. |

A token can be actively traded on decentralized exchanges without having a CoinGecko coin ID.

For example, someone could deploy a new ERC-20 token called XYZ and immediately establish a liquidity pool on Uniswap. The token would have a market price even if CoinGecko had never formally listed it.

## 2. How can we obtain prices for unlisted currencies?

CoinGecko provides the following [GeckoTerminal-powered endpoint](https://docs.coingecko.com/demo/reference/onchain-simple-price).

```http
GET /onchain/simple/networks/{network}/token_price/{addresses}
```

We supply the network and one or more token contract addresses.

For example, querying Ethereum USDC:

```bash
curl "https://api.coingecko.com/api/v3/onchain/simple/networks/eth/token_price/0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48?include_24hr_vol=true&include_total_reserve_in_usd=true" \
  -H "x-cg-demo-api-key: $COINGECKO_API_KEY"
```

The same endpoint can be used for an unlisted ERC-20 token, provided GeckoTerminal has indexed a suitable liquidity pool.

We can retrieve several useful metrics.

| Field | Purpose |
|---|---|
| `token_prices` | Current USD price |
| `h24_volume_usd` | Trading volume over the past 24 hours |
| `h24_price_change_percentage` | Price movement over the past 24 hours |
| `total_reserve_in_usd` | Available reserve information |
| `last_trade_timestamp` | Time of the most recent trade |

No CoinGecko coin ID is required for this lookup.

## 3. Can we use GeckoTerminal for listed currencies too?

**Yes.** We could use the same endpoint for both listed and unlisted tokens.

There is an important difference in how the prices are calculated.

| Feature | Standard CoinGecko API | GeckoTerminal API |
|---|---|---|
| Listed tokens | Yes | Yes, where indexed |
| Unlisted tokens | No | Yes, where indexed |
| Native currencies without contracts | Yes | Generally requires a token representation |
| Lookup by contract address | Yes | Yes |
| Price source | Global exchange aggregation | Selected on-chain liquidity pool |
| Network-specific pricing | No | Yes |
| Liquidity information | Limited through simple price endpoint | Yes |
| Last trade timestamp | No, provides update time | Yes |
| Demo batch size | 515 addresses | 30 addresses |
| Analyst plan batch size | 515 addresses | 100 addresses |

Sources: [CoinGecko standard token pricing](https://docs.coingecko.com/demo/reference/simple-token-price) and [GeckoTerminal token pricing](https://docs.coingecko.com/demo/reference/onchain-simple-price).

## 4. Is GeckoTerminal potentially better for our application?

In some respects, yes.

One of our fundamental architectural decisions is that every currency representation on every network is an independent asset.

Consider the following hypothetical prices.

| Asset | CoinGecko global price | GeckoTerminal local price |
|---|---:|---:|
| AVAX on Avalanche | $5.50 | $5.50 |
| Wrapped AVAX on Ethereum | $5.50 | $5.48 |
| Wrapped AVAX on Polygon | $5.50 | $4.70 |

A local market could experience a liquidity shortage or a bridge-related loss of confidence.

If we used a shared global price, we could overestimate the realizable value of a contribution on Polygon.

GeckoTerminal provides useful evidence about the actual market available to that particular asset.

This aligns well with our network-specific asset model.

## 5. How reliable are prices for unlisted currencies?

This is the principal concern.

Imagine someone creates a new token called XYZ with a total supply of 1 billion tokens.

They establish a liquidity pool containing:

```text
10 XYZ
10 USDC
```

The initial pool price is:

```text
1 XYZ = $1
```

This implies a fully diluted valuation of $1 billion, despite the pool containing only $10 worth of USDC.

Suppose someone wants to create a round requiring 5 XYZ per contributor.

| Measurement | Value |
|---|---:|
| Reported XYZ price | $1.00 |
| Contribution | 5 XYZ |
| Apparent contribution value | $5.00 |
| Realizable value through this pool | ~$3.33 |
| Recoverable percentage | ~66.67% |

The realizable value assumes a constant-product liquidity pool with no trading fees.

A reported market price can therefore be mathematically accurate while being economically unsuitable for our platform.

## 6. How would we establish reliable pricing?

I would combine several independent checks.

### A. Reference pricing

Retrieve the token's current market price from GeckoTerminal.

### B. Liquidity verification

Evaluate:

- Total liquidity.
- Liquidity in the relevant trading pair.
- Pool age.
- Trading volume.
- Number of recent trades.
- Time since the last trade.
- Price stability.
- Distribution of liquidity across independent pools.

### C. Historical price verification

Compare the current price against historical observations.

For example:

| Observation | Price |
|---|---:|
| Current price | $1.00 |
| 1-hour average | $0.99 |
| 24-hour average | $0.98 |
| 7-day average | $1.02 |

A time-weighted average price (TWAP) can make short-lived price manipulation more expensive. [Uniswap's oracle documentation](https://developers.uniswap.org/docs/protocols/v2/concepts/oracles) explains how liquidity and observation duration affect manipulation resistance.

### D. Actual exchange verification

This is the check we already have in our architecture.

Use the [0x Swap API](https://docs.0x.org/evm/0x-swap-api/guides/swap-tokens-with-0x-swap-api) to establish how much USDC we could obtain for the actual contribution amount.

```text
Recoverability =
    Minimum quoted USDC proceeds
    ÷ Reference USD valuation
```

Assuming a 99% recoverability requirement and a $5 minimum:

| Reference value | Minimum proceeds | Recoverability | Eligible |
|---:|---:|---:|:---:|
| $10.00 | $9.98 | 99.8% | ✅ |
| $10.00 | $9.90 | 99.0% | ✅ |
| $10.00 | $9.50 | 95.0% | ❌ |
| $10.00 | $3.33 | 33.3% | ❌ |
| $5.00 | $4.99 | 99.8% | ❌ |

We would independently verify that the 3% maintenance fee is economically convertible.

One important qualification is that GeckoTerminal and 0x may derive their prices from the **same underlying liquidity pool**. Agreement between these two services alone cannot establish independent price reliability.

## 7. Could we eliminate standard CoinGecko pricing entirely?

For ERC-20 and SPL tokens with sufficient on-chain liquidity, potentially.

However, I would retain both pricing mechanisms because they provide complementary information.

```text
                Asset
                  │
         Network + Identifier
                  │
                  ▼
          Pricing Service
                  │
       ┌──────────┴──────────┐
       ▼                     ▼
    CoinGecko           GeckoTerminal
    Global price        Local price
       │                     │
       └──────────┬──────────┘
                  ▼
         Price verification
                  │
                  ▼
            0x Swap API
         Realizable proceeds
                  │
                  ▼
       Denomination eligibility
```

For unlisted currencies, the global CoinGecko price would be unavailable. We would compensate with stronger liquidity, historical and independent market verification requirements.

For native currencies such as BTC and ETH, I would continue using standard CoinGecko pricing. A wrapped representation introduces additional assumptions.

## 8. What about API consumption?

This is one disadvantage of using GeckoTerminal universally.

Suppose we monitor 1,000 ERC-20 tokens on a single network and refresh their prices hourly.

| Pricing mechanism | Addresses per request | Requests per hour | Requests per 30 days |
|---|---:|---:|---:|
| CoinGecko standard | 515 | 2 | 1,440 |
| GeckoTerminal Demo | 30 | 34 | 24,480 |
| GeckoTerminal Analyst | 100 | 10 | 7,200 |

This assumes full batches and successful requests. Supporting multiple networks increases consumption because batches must be separated by network.

The GeckoTerminal Demo scenario alone would exceed CoinGecko's [10,000 monthly free credits](https://www.coingecko.com/en/api/pricing).

## 9. My recommendation

I would make one architectural distinction between **listing eligibility** and **pricing methodology**.

These should be independently configurable.

```toml
[assets]
allow_unlisted_assets = false

[pricing]
listed_token_provider = "coingecko"
unlisted_token_provider = "geckoterminal"
native_currency_provider = "coingecko"

minimum_recoverability_bps = 9900
require_liquidity_verification = true
require_fee_conversion_quote = true
```

We could subsequently enable unlisted currencies once their verification infrastructure is implemented and validated.

The more interesting possibility is that **we could eventually eliminate CoinGecko listing status as a mandatory admission requirement**.

A sufficiently liquid, technically verified, actively traded unlisted currency could be more economically trustworthy than a listed currency with negligible liquidity.

I would retain the listing requirement for our initial deployment, while designing the verification system so that listing status can eventually become one piece of evidence among several rather than a permanent prerequisite.

---

# Native Currencies, Contract Addresses, and CoinGecko Pricing

**Generally, no.** Native currencies are implemented directly by their blockchain's protocol. Their balances and transfers are managed by the blockchain itself.

ERC-20 tokens, on the other hand, are implemented through smart contracts deployed at specific addresses.

## 1. Native currencies on our supported networks

| Network | Native currency | Contract address |
|---|---|---|
| Ethereum | ETH | None |
| Base | ETH | None |
| Arbitrum | ETH | None |
| Optimism | ETH | None |
| Unichain | ETH | None |
| Avalanche | AVAX | None |
| Monad | MON | None |
| Polygon PoS | POL | Special system contract |
| Arc | USDC | Special ERC-20 interface |
| Solana | SOL | None |
| Bitcoin | BTC | None |

There are two particularly interesting exceptions.

**Polygon PoS** exposes its native POL balance through a [system contract](https://docs.polygon.technology/pos/reference/contracts/genesis-contracts).

```text
0x0000000000000000000000000000000000001010
```

**Arc** exposes its native USDC balance through an [ERC-20 interface](https://developers.circle.com/wallets/tokens).

```text
0x3600000000000000000000000000000000000000
```

Both interfaces represent the underlying native currency balance.

## 2. What about wrapped currencies?

Wrapping a native currency produces a token representation with a contract address or mint.

| Native currency | Wrapped equivalent | Has token address |
|---|---|:---:|
| ETH | WETH | ✅ |
| AVAX | WAVAX | ✅ |
| POL | WPOL | ✅ |
| MON | WMON | ✅ |
| SOL | WSOL | ✅ |
| BTC | WBTC | ✅ |

For example, [WETH on Ethereum](https://ethereum.org/what-is-ether/) has the following contract address.

```text
0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2
```

ETH and WETH are independently transferable assets.

## 3. What about the `0xeeee...` address?

Some exchange APIs use the following address to represent native currency.

```text
0xeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
```

This is a placeholder defined by [ERC-7528](https://eips.ethereum.org/EIPS/eip-7528). It allows APIs to represent native ETH in fields that ordinarily require a token contract address.

## 4. How does this affect our architecture?

Our existing [ARCHITECTURE4.md](ARCHITECTURE4.md#the-ruleset-selects-the-asset) already accommodates this distinction.

| Network | Currency | Asset type | `token_address` |
|---|---|---|---|
| Ethereum | ETH | Native | `NULL` |
| Ethereum | WETH | ERC-20 | `0xC02a...6Cc2` |
| Ethereum | USDC | ERC-20 | `0xA0b8...eB48` |
| Avalanche | AVAX | Native | `NULL` |
| Avalanche | WAVAX | ERC-20 | `0xB31f...66c7` |
| Solana | SOL | Native | `NULL` |
| Bitcoin | BTC | Native | `NULL` |

I would retain this convention and handle special interfaces and API placeholders through network and provider adapters.

## 5. How does this affect CoinGecko pricing?

This is precisely why we cannot universally rely on contract-address-based pricing.

For native currencies, we can use CoinGecko's [coin ID pricing endpoint](https://docs.coingecko.com/demo/reference/simple-price).

```http
GET /simple/price?ids=ethereum,bitcoin,solana&vs_currencies=usd
```

For ERC-20 and SPL tokens, we can use network and contract or mint addresses.

Consequently, even if we adopted GeckoTerminal for every supported token, I would retain a separate native currency pricing mechanism.

---

# Primary Pricing by Asset Type and Independent Price Verification

Yes. **Using CoinGecko's Simple API for native currencies and GeckoTerminal for all token contracts would be the conceptually cleanest separation based on asset type.**

It would also simplify our eventual support for unlisted currencies considerably.

There is, however, an important trade-off concerning price reliability.

## 1. Proposed pricing architecture

We would have exactly two pricing paths.

| Asset type | Pricing API | Lookup identifier |
|---|---|---|
| Native currency | CoinGecko Simple | CoinGecko coin ID |
| ERC-20 token | GeckoTerminal | Network + contract address |
| SPL token | GeckoTerminal | Network + mint address |

The pricing service would become relatively straightforward.

```text
                  Asset
                    │
           Is native currency?
              ┌─────┴─────┐
             Yes          No
              │            │
         CoinGecko    GeckoTerminal
              │            │
          Coin ID     Network + Address
              │            │
              └─────┬──────┘
                    │
                USD Price
```

### Native currencies

```http
GET /simple/price
```

We could retrieve all seven of our native currency prices in a single request.

### Tokens

```http
GET /onchain/simple/networks/{network}/token_price/{addresses}
```

We would batch tokens according to their network.

| Asset | Pricing mechanism |
|---|---|
| ETH on Ethereum | CoinGecko Simple |
| ETH on Base | CoinGecko Simple |
| BTC on Bitcoin | CoinGecko Simple |
| SOL on Solana | CoinGecko Simple |
| USDC on Ethereum | GeckoTerminal |
| USDC on Polygon | GeckoTerminal |
| WBTC on Ethereum | GeckoTerminal |
| Wrapped AVAX on Polygon | GeckoTerminal |
| Arbitrary XYZ on Base | GeckoTerminal |

Arc USDC would require our existing special handling because its native and ERC-20 interfaces share the same underlying balance.

## 2. What architectural advantages would this provide?

I see several meaningful advantages.

### A. Listed and unlisted tokens share the same pricing mechanism

We would eliminate this conditional logic.

```go
if asset.Listed {
    return coinGecko.GetTokenPrice(asset)
}

return geckoTerminal.GetTokenPrice(asset)
```

And replace it with:

```go
if asset.IsNative() {
    return coinGecko.GetNativePrice(asset)
}

return geckoTerminal.GetTokenPrice(asset)
```

Listing status becomes entirely independent of pricing methodology.

### B. CoinGecko coin IDs become optional for tokens

Every token already has the information required for a GeckoTerminal lookup.

- Network.
- Contract address or mint address.

We could retain CoinGecko coin IDs for listing verification, metadata and independent price corroboration.

### C. Network-specific pricing

This is particularly attractive given our architecture.

We already consider USDC on Ethereum, USDC on Avalanche and USDC on Polygon to be independent assets.

GeckoTerminal would give us a local market price for each representation, consistent with that model.

### D. Additional market information

The [GeckoTerminal pricing endpoint](https://docs.coingecko.com/demo/reference/onchain-simple-price) can also provide:

- 24-hour trading volume.
- 24-hour price change.
- Total liquidity reserves.
- Last trade timestamp.

These are useful inputs for our automated currency verification process.

## 3. How significant is the 30-address limitation?

Potentially less significant than it initially appears for our launch configuration.

Assume that we refresh prices hourly across our ten Circle-supported networks, plus one shared native currency request.

| Tokens per network | Total tokens | Requests per hour | Requests per 30 days |
|---:|---:|---:|---:|
| 5 | 50 | 11 | 7,920 |
| 10 | 100 | 11 | 7,920 |
| 20 | 200 | 11 | 7,920 |
| 30 | 300 | 11 | 7,920 |
| 50 | 500 | 21 | 15,120 |
| 100 | 1,000 | 41 | 29,520 |
| 200 | 2,000 | 71 | 51,120 |
| 500 | 5,000 | 171 | 123,120 |

These calculations assume an even distribution of tokens across networks and requests containing up to 30 addresses.

CoinGecko currently provides the following [monthly API allowances](https://www.coingecko.com/en/api/pricing).

| Plan | Monthly credits | GeckoTerminal batch size |
|---|---:|---:|
| Demo | 10,000 | 30 |
| Basic | 100,000 | 30 |
| Analyst | 500,000 | 100 |

The Analyst plan would allow us to refresh 1,000 tokens distributed evenly across ten networks using just 11 requests per hour.

Our [existing pricing configuration](ARCHITECTURE4.md#reference-price-schedule) already budgets for 11 regular price requests per hour.

**We could initially support up to 30 active tokens per network without increasing that request budget**, assuming GeckoTerminal coverage and sufficient remaining credits for catalog updates, retries and other queries.

## 4. What is the disadvantage?

The most significant disadvantage is the potential loss of an independent global reference price.

[CoinGecko's standard token pricing API](https://docs.coingecko.com/demo/reference/simple-token-price) returns an aggregated global market price.

GeckoTerminal selects a local liquidity pool based on liquidity and trading activity.

Consider this hypothetical scenario.

| Measurement | XYZ price |
|---|---:|
| CoinGecko global price | $1.00 |
| GeckoTerminal local price | $0.50 |
| 0x executable exchange price | $0.499 |

Using the GeckoTerminal price as our reference:

```text
Recoverability = $0.499 / $0.50
               = 99.8%
```

Using the global CoinGecko price as our reference:

```text
Recoverability = $0.499 / $1.00
               = 49.9%
```

Both GeckoTerminal and 0x could be observing the same compromised or illiquid market.

This is especially relevant to our existing 99% recoverability requirement.

## 5. Could we address this without sacrificing architectural simplicity?

Yes. I would separate **primary pricing** from **independent price verification**.

```text
              Primary Pricing
                     │
          ┌──────────┴──────────┐
          │                     │
    Native currency         Token contract
          │                     │
      CoinGecko            GeckoTerminal
          │                     │
          └──────────┬──────────┘
                     │
                USD Price
                     │
                     ▼
          Independent Verification
                     │
          ├── Global market price
          ├── Historical prices
          ├── Independent liquidity pools
          ├── Trading volume
          └── Exchange quotes
                     │
                     ▼
          Denomination Eligibility
```

For listed tokens, we could periodically retrieve standard CoinGecko prices as an independent corroboration check, subject to verifying market-source independence. Its 515-address batch capacity makes this relatively inexpensive.

For unlisted tokens, we would require sufficient alternative evidence before automatic admission.

## 6. Recommended configuration

I would consider the following configuration.

```toml
[assets]
allow_unlisted_assets = false

[pricing]
native_provider = "coingecko"
token_provider = "geckoterminal"

native_batch_size = 515
token_batch_size = 30

reference_price_refresh_interval = "1h"
reference_price_ttl = "1h"

[verification]
require_price_corroboration = true
require_liquidity_verification = true
require_fee_conversion_quote = true
minimum_recoverability_bps = 9900
```

Enabling unlisted currencies later would leave the primary pricing architecture unchanged. We would still need to implement and validate their alternative corroboration requirements.

## 7. My recommendation

I would favor your proposed separation, with independent price corroboration retained.

| Responsibility | Mechanism |
|---|---|
| Native currency pricing | CoinGecko Simple API |
| Token pricing | GeckoTerminal API |
| Listing verification | CoinGecko catalog |
| Global price corroboration | CoinGecko Simple API, where available |
| Local liquidity verification | GeckoTerminal |
| Realizable exchange proceeds | 0x or another exchange provider |
| Technical compatibility | Existing asset verification pipeline |

The conceptual model becomes very clean.

**How we price an asset depends on its technical type. Whether we accept an asset depends on its verification results. Whether we require a CoinGecko listing depends on our admission policy.**

Those three decisions can evolve independently.

---

# Global Price Corroboration for Listed Tokens Using Batched CoinGecko IDs

Yes. I would favor your second suggestion — **enable global price corroboration only for assets with a verified CoinGecko coin ID.**

There is an important optimization here. We can potentially provide global price corroboration for every listed asset **without making a single additional API request.**

## 1. Batch listed tokens alongside native currencies

CoinGecko's [Simple Price API](https://docs.coingecko.com/demo/reference/simple-price) supports up to 515 coin IDs per request, regardless of their networks or whether they represent native currencies or tokens.

We already need to call this endpoint for native currencies.

We could simply include our listed tokens in the same request.

```http
GET /simple/price
    ?ids=bitcoin,ethereum,solana,avalanche-2,usd-coin,tether,chainlink
    &vs_currencies=usd
    &include_last_updated_at=true
```

Furthermore, we can deduplicate CoinGecko IDs across networks.

| Asset | CoinGecko ID |
|---|---|
| USDC on Ethereum | `usd-coin` |
| USDC on Base | `usd-coin` |
| USDC on Polygon | `usd-coin` |
| USDC on Avalanche | `usd-coin` |
| USDC on Solana | `usd-coin` |

Assuming these mappings have been verified, all five assets consume just one of our 515 available IDs.

## 2. We could eliminate the Simple Token Price endpoint entirely

CoinGecko's [Simple Token Price API](https://docs.coingecko.com/demo/reference/simple-token-price) accepts contract addresses but returns the aggregated global market price.

Since we already maintain the association between assets and CoinGecko coin IDs through our listing verification process, I see little reason to use this endpoint for routine pricing.

We would have just two pricing endpoints.

| Endpoint | Responsibility | Batch capacity |
|---|---|---:|
| `/simple/price` | Native prices and listed token global reference prices | 515 IDs |
| `/onchain/simple/networks/{network}/token_price/{addresses}` | Network-specific token prices | 30 addresses |

The [on-chain endpoint](https://docs.coingecko.com/demo/reference/onchain-simple-price) supports 100 addresses on Analyst plans and above.

## 3. API request consumption

Assume ten token-supporting networks, hourly refreshes, up to 30 tracked tokens per network and fewer than 515 unique CoinGecko IDs.

| Strategy | Requests/hour | Requests/30 days |
|---|---:|---:|
| No global corroboration | 11 | 7,920 |
| Global corroboration by contract address | 21 | 15,120 |
| Global corroboration by coin ID | 11 | 7,920 |

These figures exclude catalog refreshes, retries and exceptional requests.

Global corroboration by coin ID fits within our [existing pricing request budget](ARCHITECTURE4.md#reference-price-schedule).

## 4. Do we actually need global price corroboration?

I agree with your efficient-market assumption for established, liquid assets under normal market conditions. Arbitrage generally encourages prices to converge across markets.

However, the circumstances where that assumption breaks down are particularly relevant to our automated asset registration system.

- Compromised bridges.
- Suspended deposits or withdrawals.
- Insufficient local liquidity.
- Manipulated liquidity pools.
- Wrapped assets losing their backing.
- Network-specific market disruptions.

Consider a hypothetical token.

| Measurement | Price |
|---|---:|
| CoinGecko global price | $1.00 |
| GeckoTerminal network price | $0.80 |
| 0x executable price | $0.798 |

Our existing 99% recoverability requirement produces very different results depending on the reference.

| Reference | Recoverability | Result |
|---|---:|---|
| Network price | 99.75% | Pass |
| Global price | 79.80% | Fail |

The network price and executable quote could agree because both are observing the same distressed market.

CoinGecko's [global price methodology](https://www.coingecko.com/en/methodology) aggregates multiple markets where available, although we cannot assume that its underlying sources are always independent of GeckoTerminal's.

I would therefore retain global corroboration as an additional safeguard, particularly given its negligible incremental request cost at launch.

## 5. Recommended configuration

I would introduce a configuration option with three modes.

```toml
[pricing]
native_provider = "coingecko"
token_provider = "geckoterminal"

global_price_corroboration = "listed"

coin_id_batch_size = 515
token_address_batch_size = 30

reference_price_refresh_interval = "1h"
reference_price_ttl = "1h"

[verification]
allow_unlisted_assets = false
minimum_recoverability_bps = 9900
```

| Mode | Behavior |
|---|---|
| `off` | Retrieve global prices only for native currencies. |
| `listed` | Retrieve global prices for native currencies and all verified listed tokens. |
| `required` | Require an approved global reference price for every eligible asset. |

Under `listed`, an unavailable or stale global price for a listed token would temporarily defer admission. Unlisted tokens would remain subject to their separate verification requirements if we eventually enable them.

I would also make the maximum permitted divergence between local and global prices configurable, independently of our 99% recoverability requirement.

## 6. Recommended architecture

```text
                 Tracked Assets
                       │
          ┌────────────┴────────────┐
          │                         │
    Native currencies         Token contracts
          │                         │
          │                   GeckoTerminal
          │                         │
          │                   Network price
          │                         │
          │                  Has CoinGecko ID?
          │                      │       │
          │                     Yes      No
          │                      │       │
          └──────────┬───────────┘       │
                     │                   │
              CoinGecko Simple           │
              Deduplicated IDs           │
                     │                   │
                Global price             │
                     │                   │
                     └─────────┬─────────┘
                               │
                     Asset verification
                               │
                     Exchange verification
                               │
                    Denomination eligibility
```

My recommendation would be to launch with **`global_price_corroboration = "listed"`**, retain GeckoTerminal as the primary pricing mechanism for all tokens, and eliminate routine calls to `/simple/token_price/{platform}` altogether.

This gives us network-specific pricing, global price corroboration, a straightforward path toward supporting unlisted currencies, and essentially the same API consumption as disabling corroboration entirely at our anticipated launch scale.
