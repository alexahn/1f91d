# Development, Production and End-to-End Transaction Testing for 1F91D

I would start with **two application environments, development and production**, and introduce staging later if we need a shared environment for validating releases.

**We can test the entire transaction lifecycle without spending real currency.** Our existing [ARCHITECTURE3.md](ARCHITECTURE3.md#network-coverage) already anticipates using Circle with Base Sepolia for this purpose.

## 1. Application environments

| Configuration | Development | Production |
|---|---|---|
| API | `localhost:8080` | `api.1f91d.com` |
| PostgreSQL | Local database | Production database |
| Circle credentials | Testnet API key | Mainnet API key |
| Blockchain | Base Sepolia | Base |
| Chain ID | `84532` | `8453` |
| Currency | Test USDC | USDC |
| Gas | Test ETH | ETH |
| Signing deployment | `development.1f91d` | `1f91d.com` |
| Treasury wallets | Testnet wallets | Mainnet wallets |
| Financial risk | No real funds | Real funds |

Circle supports developer-controlled wallets on both networks and provides separate [testnet and mainnet API credentials](https://developers.circle.com/api-reference/keys). [Supported blockchains](https://developers.circle.com/wallets/supported-blockchains).

## 2. Testing actual blockchain transactions

Circle provides a [free testnet faucet](https://faucet.circle.com/) that currently distributes **20 test USDC per address every two hours**. We can also obtain free test ETH for transaction fees through the [Base Sepolia faucets](https://docs.base.org/get-started/get-funds).

We could therefore execute the following complete round using actual blockchain transactions.

```text
Alice ── 5 test USDC ──► Wallet A
Bob   ── 5 test USDC ──► Wallet B

Wallet B ── 5 test USDC ──► Wallet A

Wallet A
    ├── 9.50 test USDC ──► Winner
    ├── 0.30 test USDC ──► Maintenance
    └── 0.20 test USDC ──► Judge
```

This would exercise actual wallet provisioning, transaction broadcasting, deposit monitoring, blockchain finality, consolidation and settlement. We could also test judge subscriptions and refunds.

## 3. Three complementary testing strategies

I would support three testing strategies within development.

| Strategy | Purpose | Real currency required |
|---|---|---|
| Fixtures | Automated integration tests, concurrency, failures and retries | No |
| Local blockchain forks | Verify deployed ERC-20 contracts against mainnet state using Anvil | No |
| Public testnets | Genuine provider integration and end-to-end blockchain transactions | No |

Fixtures would handle everyday automated testing, consistent with [TESTING.md](TESTING.md). Public testnets would validate our actual payment infrastructure.

Testnets cannot establish production liquidity, actual transaction costs or every aspect of mainnet provider behavior. Those require separate validation.

## 4. Managing configuration

I would use the same Go application, workers, database schema and business logic across both environments, with configuration supplied at startup.

```dotenv
APP_ENV=development
DEPLOYMENT_ID=development.1f91d
DATABASE_URL=postgres://localhost/1f91d_development
NETWORK_ENV=testnet
PAYMENT_PROVIDER=circle
CIRCLE_API_KEY=...
```

I would enforce several safeguards.

- Separate databases, credentials, signing keys and wallets.
- Development cannot broadcast to mainnet.
- Production cannot accept testnet assets.
- Signed commands cannot be replayed across environments.
- Testnet financial activity cannot contribute to production reputation or proposal progress.
- Development can use deterministic pricing fixtures because test tokens have no meaningful market value.

Our existing `networks.environment` field already distinguishes `mainnet` and `testnet`. **We do not need an additional environments table.**

## 5. My recommendation

Make completing an entire round on Base Sepolia our first external integration milestone.

We should be able to develop and validate virtually the entire application before purchasing any cryptocurrency. Once that works reliably, we can conduct a tightly controlled, low-value mainnet validation before opening production to contributors.

---

# Testing Currency Exchange and Pricing Logic for 1F91D

We can test almost all our pricing and exchange logic **without spending real currency**. However, I would treat this slightly differently from testing ordinary cryptocurrency transfers.

Testnets are useful for transferring currencies, but their liquidity and exchange rates aren't representative of real markets. Fortunately, we can combine real market data, simulated transactions and deterministic test fixtures.

## 1. Testing strategies

I would introduce four complementary testing strategies within development.

| Strategy | What we test | Real currency required |
|---|---|---|
| Fixtures | Pricing calculations, eligibility and failure scenarios | No |
| Live market data | Actual CoinGecko prices and exchange liquidity | No |
| Local mainnet forks | Actual exchange contract execution | No |
| Controlled mainnet transactions | Complete production integration | Yes |

## 2. Testing pricing logic with fixtures

Following our existing [testing architecture](TESTING.md), I would make pricing and exchange providers interchangeable.

```go
type PricingProvider interface {
    GetPrices(ctx context.Context, assets []Asset) ([]Price, error)
}

type ExchangeProvider interface {
    GetPrice(ctx context.Context, request SwapRequest) (Price, error)
    GetQuote(ctx context.Context, request SwapRequest) (Quote, error)
}
```

We could supply arbitrary prices, liquidity and exchange quotes through fixture implementations while using the same eligibility calculations as production.

For example, suppose XYZ has a reference price of 0.12 USDC, with a minimum contribution of 10 USDC and 99% minimum recoverability.

| Contribution | Reference value | Minimum exchange proceeds | Recoverability | Expected result |
|---|---:|---:|---:|---|
| 50 XYZ | $6.00 | $5.98 | 99.67% | Reject |
| 100 XYZ | $12.00 | $11.95 | 99.58% | Pass |
| 200 XYZ | $24.00 | $23.85 | 99.38% | Pass |
| 500 XYZ | $60.00 | $55.00 | 91.67% | Defer |
| 1,000 XYZ | $120.00 | $80.00 | 66.67% | Reject |

These results assume the separate platform fee conversion check passes.

Fixtures could also simulate the following conditions.

- Sudden currency depreciation.
- Insufficient exchange liquidity.
- Expired prices and quotes.
- Increased network transaction fees.
- CoinGecko and 0x outages.
- API rate limits and exhausted request budgets.
- Concurrent requests for the same denomination.
- Stablecoin depegging.

These tests could run automatically on every code change.

## 3. Testing with real market data

**We can query mainnet pricing and liquidity providers from development without holding any cryptocurrency.**

CoinGecko provides actual market prices through its [token price API](https://docs.coingecko.com/demo/reference/simple-token-price).

Similarly, the [0x Swap API](https://docs.0x.org/evm/0x-swap-api/guides/swap-tokens-with-0x-swap-api) provides two useful endpoints.

| Endpoint | Purpose | Executes a transaction |
|---|---|---|
| `/swap/allowance-holder/price` | Indicative exchange pricing | No |
| `/swap/allowance-holder/quote` | Executable exchange quote | No |

For example, we could evaluate 100 XYZ on Base mainnet.

```text
CoinGecko
    └── XYZ reference price

0x Swap API
    ├── 100 XYZ → USDC
    └──   6 XYZ → ETH
                 │
                 ▼
          Pricing Service
                 │
                 ▼
       Eligible or ineligible
```

The 6 XYZ represents our 3% maintenance fee on the combined 200 XYZ pool.

We can perform both economic checks without executing either exchange.

One limitation is that [0x warns against consistently requesting quotes without executing trades](https://0x.org/pricing). I would use indicative prices for routine integration testing, fixtures for repeated automated tests and limited firm-quote validation subject to provider approval.

## 4. Testing actual exchanges with Anvil

This is where our existing [ERC-20 verification strategy](ERC-20.md) becomes particularly useful.

[Anvil supports forking an existing blockchain](https://getfoundry.sh/anvil/forking/) and executing transactions against a local copy of its state.

```text
Base Mainnet
    │
    │ Read blockchain state
    ▼
Local Anvil Fork
    │
    ├── Simulated treasury wallet
    ├── Deployed token contracts
    ├── Deployed exchange contracts
    └── Existing liquidity pools
```

We could test a USDC-to-ETH exchange entirely within the local fork in seven steps.

1. Fork Base mainnet at a specific block.
2. Provision a simulated treasury wallet with 100 USDC and sufficient ETH.
3. Obtain compatible exchange transaction data.
4. Execute any necessary token approval locally.
5. Execute the USDC-to-ETH swap locally.
6. Verify the resulting balances, minimum proceeds and gas consumption.
7. Reset the fork.

No transaction would be broadcast to mainnet, and no real funds would be spent.

This also lets us test exchange failures, insufficient allowances, slippage and transaction reverts. Some routes involving off-chain liquidity providers or expiring quotes may require additional fixtures.

## 5. Can we use Base Sepolia for exchanges?

There is a limitation here. The current [0x supported chains list](https://docs.0x.org/docs/introduction/supported-chains) includes Base mainnet but does not list Base Sepolia.

I would therefore avoid making public testnet exchange support a dependency of development.

We can use Base Sepolia for actual round transactions while supplying simulated economic data for its test tokens.

## 6. Development configuration

I would make each external dependency independently configurable.

| Component | Automated tests | Development | Production |
|---|---|---|---|
| Database | PostgreSQL | PostgreSQL | PostgreSQL |
| Wallet provider | Fixture | Circle testnet | Circle mainnet |
| Blockchain | Fixture | Base Sepolia / Anvil | Base mainnet |
| Reference pricing | Fixture | CoinGecko / fixture | CoinGecko |
| Exchange pricing | Fixture | 0x / fixture | 0x |
| Exchange execution | Fixture | Anvil / fixture | Approved mainnet integration |

An important safeguard is that mainnet market data must remain distinguishable from testnet asset data. We should explicitly configure any simulated pricing relationships and prevent development from signing or broadcasting mainnet transactions.

## 7. The most important integration test

Given the latest decisions in [PRICING.md](PRICING.md#round-admission-hourly-batch-pricing-and-recoverability-checks), I would prioritize the following scenario.

1. Establish a profitable contribution denomination.
2. Create a lobby and successfully admit both contributors.
3. Authorize the round and open collection.
4. Simulate a 90% collapse in the currency's market value.
5. Simulate complete loss of exchange liquidity.
6. Complete both deposits.
7. Judge and settle the round.
8. Verify that all three recipients receive their exact authorized amounts.
9. Verify that treasury conversion can remain pending.
10. Verify that subsequent rounds using the now-ineligible denomination cannot open collection.

This establishes one of our most important financial invariants.

**Pricing and exchange availability determine whether we accept a new financial obligation. Once collection opens, subsequent market conditions cannot prevent us from fulfilling that obligation.**

## 8. My recommendation

I would retain our two application environments and introduce independently configurable pricing and exchange providers.

We should be able to test nearly everything through fixtures, real market data and local blockchain forks. I would reserve actual cryptocurrency expenditure for a small, controlled mainnet validation of the complete treasury conversion integration before enabling it in production.

---

# Testing Circle Wallets with Base Sepolia and Anvil

**Base Sepolia can interact directly with Circle testnet wallets. Anvil can interact with a local simulation of those wallets**, with some additional possibilities for transaction signing.

## 1. Base Sepolia and Circle

Circle's testnet wallets are actual blockchain wallets. When we create a developer-controlled wallet using `BASE-SEPOLIA`, Circle creates a wallet that can transact on Base Sepolia.

Circle [officially supports Base Sepolia](https://developers.circle.com/wallets/supported-blockchains) for both externally owned accounts (EOAs) and smart contract accounts (SCAs).

```text
1F91D Development
        │
        ▼
Circle Wallets API
        │
        ▼
Base Sepolia Blockchain
    ├── Alice's wallet
    ├── Bob's wallet
    ├── Round wallet A
    ├── Round wallet B
    ├── Judge wallet
    └── Platform treasury
```

This allows us to test the complete round lifecycle using genuine blockchain transactions, including transfers from wallets operated independently of Circle.

## 2. Anvil and Circle

Anvil operates a local blockchain. We can [fork Base Sepolia](https://getfoundry.sh/anvil/forking/) at a particular block and obtain its blockchain state, including the balances associated with our Circle wallet addresses.

```text
Base Sepolia
    └── Circle wallet A
          Balance: 100 test USDC
                │
                │ Fork
                ▼
Local Anvil
    └── Same wallet address
          Balance: 100 simulated USDC
```

We could then simulate transactions from that address using [Anvil's account impersonation functionality](https://www.getfoundry.sh/anvil/index.html).

However, the two blockchain states would subsequently evolve independently.

| Operation | Base Sepolia | Anvil fork |
|---|---|---|
| Read Circle wallet balances at the fork block | Yes | Yes |
| Transfer tokens to the wallet | Yes | Yes, locally |
| Execute simulated exchanges | Subject to liquidity | Yes, given suitable liquidity |
| Circle observes transactions | Yes | No |
| Circle generates transaction webhooks | Yes, when configured | No |
| Changes affect the public testnet | Yes | No |

## 3. Can Circle sign transactions for Anvil?

Potentially, yes.

Circle provides a [transaction signing API](https://developers.circle.com/wallets/sign-transactions) for developer-controlled EOAs that allows us to obtain a signed transaction and broadcast it ourselves.

This could enable the following architecture.

```text
1F91D
    │
    ├── Prepare transaction using Anvil state
    │
    ├── Request signature from Circle
    │
    └── Broadcast signed transaction to Anvil
```

We would need to validate chain ID compatibility and ensure that transactions intended for local simulation cannot be replayed on a public network.

I would initially avoid this additional complexity. Local simulated wallets are sufficient for testing exchange execution.

## 4. What I would recommend for 1F91D

I would use two complementary blockchain configurations within development.

| Configuration | Circle integration testing | Exchange integration testing |
|---|---|---|
| Blockchain | Base Sepolia | Anvil fork of Base mainnet |
| Wallet provider | Circle testnet | Local Anvil wallets |
| Currency | Test USDC | Simulated mainnet USDC |
| Liquidity | Testnet liquidity | Mainnet liquidity at fork block |
| Wallet provisioning | Circle API | Local adapter |
| Transaction execution | Circle API | Local RPC |
| Real funds required | No | No |

The reason I would fork **Base mainnet for exchange testing** is that it gives us access to deployed production token contracts, exchange contracts and liquidity pools. Forking Base Sepolia would reproduce its limited testnet liquidity.

Both configurations could run the same Go application, payment workers, pricing service, exchange service and PostgreSQL schema.

This is another good reason to maintain our existing separation between network adapters, wallet providers and exchange providers. We can substitute individual infrastructure components while exercising the same application logic.

---

# Circle Testnet Wallet Costs and Gas Station Sponsorship on Base Sepolia

**Yes, Circle testnet wallets are free, and we can execute transactions without spending real money.** Circle also provides automatic gas sponsorship on supported testnets.

## 1. Wallet creation costs

Circle explicitly states that access to its testnet is free in its [Wallets FAQ](https://help.circle.com/support/en/circle-wallets-faqs?id=kb_article_view&sysparm_article=KB0010611).

| Operation | Testnet | Mainnet |
|---|---|---|
| Wallet creation | Free | Subject to wallet pricing |
| Receiving USDC | Free | Subject to wallet pricing |
| Sending USDC | Test ETH for gas | Real ETH for gas |
| Gas Station | Default testnet sponsorship | Billable sponsorship |

We can therefore provision two independent wallets per round during development without incurring real wallet charges, subject to Circle's service limits.

## 2. Is gas free?

Base Sepolia still requires gas, but gas is denominated in test ETH, which we can obtain for free.

We have two options.

### Option A — Obtain free test ETH

We can use the [Circle Developer Console faucet](https://faucet.circle.com/) to obtain test ETH and test USDC.

We could fund our development operating wallet and distribute test ETH to individual round wallets.

### Option B — Use Circle Gas Station (recommended)

Circle automatically creates a default Gas Station policy for testnet accounts.

This means eligible wallets can execute transactions without holding ETH themselves. Circle handles the sponsorship automatically, subject to daily limits.

See [Gas Station policy management](https://developers.circle.com/wallets/gas-station/policy-management) and [Sending gasless transactions](https://developers.circle.com/wallets/gas-station/send-a-gasless-transaction).

## 3. Which wallet type should we use?

There is an important architectural consideration. Circle Gas Station requires **smart contract accounts (SCAs)** on EVM networks.

| Capability on Base | EOA | SCA |
|---|---|---|
| Receive USDC | Yes | Yes |
| Send USDC | Yes | Yes |
| Circle Gas Station | No | Yes |
| Requires its own ETH for ordinary transfers | Yes | No, when sponsored |
| Developer-controlled | Yes | Yes |

[Circle Gas Station documentation](https://developers.circle.com/wallets/gas-station).

I would therefore use developer-controlled SCAs for our Base Sepolia round wallets.

```json
{
  "blockchains": ["BASE-SEPOLIA"],
  "accountType": "SCA",
  "count": 2
}
```

## 4. What this means for our architecture

With Gas Station enabled, our successful round would look like this.

```text
Alice ── 5 USDC ──► Wallet A
Bob   ── 5 USDC ──► Wallet B

Wallet B ── 5 USDC ──► Wallet A     [Sponsored]

Wallet A
    ├── 9.50 USDC ──► Winner         [Sponsored]
    ├── 0.30 USDC ──► Platform       [Sponsored]
    └── 0.20 USDC ──► Judge          [Sponsored]
```

Our platform would not need to distribute ETH to either round wallet. Independently operated contributor wallets would remain responsible for their own sending fees.

## 5. What about production?

Circle Gas Station is also available on Base mainnet. Circle bills the platform for sponsored gas plus a **5% processing fee** under its published [billing policy](https://developers.circle.com/wallets/gas-station/billing).

This has an interesting implication for our previous discussions in `EXCHANGE.md` and `PRICING.md`.

**If we use Circle Gas Station in production, we may not need to convert platform fees into ETH at all.**

We could retain treasury revenue in USDC and reimburse Circle through its supported billing mechanism. We would still need to account for gas expenses when evaluating denomination profitability.

## 6. My recommendation

I would use Circle Gas Station from the beginning for both development and production, wherever supported.

This would simplify several aspects of our architecture.

- Eliminate individual gas-funding transactions.
- Avoid residual ETH balances in retired round wallets.
- Reduce operating wallet management.
- Potentially eliminate mandatory treasury-to-gas currency conversions.
- Allow development and production to exercise the same sponsorship workflow.

I would retain the operating wallet and exchange provider abstractions for networks and providers that require them.

---

# CoinGecko and 0x API Keys for Local Development and Swap Testing

**Both CoinGecko and 0x provide free API keys that we can use for local development.** Neither provides a dedicated sandbox comparable to Circle's testnet environment for our intended use.

| Feature | CoinGecko | 0x | Circle |
|---|---|---|---|
| Free API access | ✅ | ✅ | ✅ |
| Dedicated development plan | Demo | Standard (free) | Testnet |
| Real market data | ✅ | ✅ | — |
| Base Sepolia support for our use case | ❌ | ❌ | ✅ |
| Local development | ✅ | ✅ | ✅ |
| Requires real funds for API queries | No | No | No |

## 1. CoinGecko

CoinGecko offers a free **Demo API** plan.

| Feature | Demo plan |
|---|---|
| Monthly cost | $0 |
| Monthly API credits | 10,000 |
| Rate limit | 100 requests/minute |
| API keys | 1 |
| Data freshness | Starting at 60 seconds |
| Market data | Real |

[CoinGecko pricing](https://www.coingecko.com/en/api/pricing) · [Demo API authentication](https://docs.coingecko.com/demo/reference/authentication)

The Demo and Pro APIs use different endpoints and authentication headers.

| | Development | Production |
|---|---|---|
| Base URL | `https://api.coingecko.com/api/v3` | `https://pro-api.coingecko.com/api/v3` |
| Authentication | `x-cg-demo-api-key` | `x-cg-pro-api-key` |

We could test a real price lookup locally.

```bash
curl "https://api.coingecko.com/api/v3/simple/price?ids=ethereum,usd-coin&vs_currencies=usd" \
  -H "x-cg-demo-api-key: $COINGECKO_API_KEY"
```

This returns actual market prices, which is ideal for testing our pricing service.

## 2. 0x

0x provides a free Standard plan with approximately five requests per second. We can create separate API keys for development and production through its dashboard.

[0x API key creation](https://docs.0x.org/docs/introduction/quickstart/getting-started) · [Rate limits](https://docs.0x.org/docs/developer-resources/rate-limits)

Both environments would communicate with the same API.

```text
https://api.0x.org
```

We could test the following operations locally.

| Endpoint | Requires real funds to query |
|---|---|
| `GET /swap/allowance-holder/price` | No |
| `GET /swap/allowance-holder/quote` | No |
| `GET /gasless/price` | No |
| `GET /gasless/quote` | No |
| `POST /gasless/submit` | Yes, for a real trade |

An executable quote may report insufficient balances or allowances for an unfunded wallet.

One important limitation is that [0x's supported network matrix](https://docs.0x.org/docs/introduction/supported-chains) includes Base mainnet but does not list Base Sepolia.

Additionally, [0x warns](https://0x.org/pricing) that consistently requesting quotes without executing trades can result in usage restrictions.

## 3. How would we test actual swaps?

This is where our existing Anvil architecture becomes particularly useful.

We can fork Base mainnet locally, giving us access to deployed token contracts, exchange contracts and liquidity pools at the forked block.

```text
CoinGecko Demo API
        │
        ▼
  Real market prices
        │
        ▼
   Local Go application
        │
        ├── 0x API
        │      └── Real exchange quotes
        │
        └── Anvil
               └── Local swap execution
```

We could request real swap instructions from 0x and execute compatible transactions against our local fork without spending real currency.

[Anvil documentation](https://www.getfoundry.sh/anvil/index.html)

The Gasless API requires different testing because 0x broadcasts the transaction itself. We would mock its submission and settlement responses during local development and reserve a controlled mainnet test for final integration verification.

## 4. Recommended environment configuration

I would maintain our existing two-environment architecture.

| Component | Development | Production |
|---|---|---|
| Circle | Testnet | Mainnet |
| CoinGecko | Demo API | Pro API |
| 0x | Separate free API key | Production API key |
| Wallet integration | Base Sepolia | Base |
| Exchange execution | Anvil | Mainnet |
| Gasless submission | Mock | Live |
| Automated tests | Fixtures | — |

Our development configuration could look like this.

```dotenv
APP_ENV=development
NETWORK_ENV=testnet

CIRCLE_API_KEY=...

COINGECKO_API_KEY=...
COINGECKO_API_URL=https://api.coingecko.com/api/v3

ZEROX_API_KEY=...
ZEROX_API_URL=https://api.0x.org

ANVIL_RPC_URL=http://127.0.0.1:8545

ALLOW_MAINNET_BROADCAST=false
ALLOW_GASLESS_SUBMISSION=false
```

The application should enforce those restrictions independently of API credentials and keep production signing credentials unavailable to development.

**We should be able to develop and test nearly the entire application without spending real currency or purchasing API subscriptions.** The remaining exception is final verification of production transaction broadcasting, sponsorship and third-party swap execution.
