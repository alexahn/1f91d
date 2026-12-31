# Asset Verification with Anvil

## 1. Does Asset Verification Require Anvil?

**Yes, for ERC-20 tokens under our initial architecture.** Anvil is our preferred simulation engine, although alternatives are permitted.

[ARCHITECTURE4.md, line 471](./ARCHITECTURE4.md#L471) specifies using Anvil initially, with Geth's `eth_simulateV1` as an alternative where supported.

### What do we test with Anvil?

| Verification | Requires Anvil or equivalent simulation |
|---|:---:|
| Contract metadata retrieval | No |
| Circle asset mapping | No |
| CoinGecko asset mapping | No |
| Token transfer behavior | Yes |
| Transfer taxes and restrictions | Yes |
| Deposit and consolidation | Yes |
| Winner payout | Yes |
| Maintenance and judge fee payments | Yes |
| Refunds | Yes |
| Gas consumption | Yes |
| Market pricing | No |
| Economic recoverability | No |

### How does it work?

Suppose someone registers an ERC-20 token on Base.

1. Fork Base mainnet at a specific finalized block using Anvil.
2. Create simulated wallets and provision test balances.
3. Execute the actual deployed token contract locally.
4. Simulate complete rounds for each candidate denomination.
5. Verify exact balance changes, transfer events, fees and settlement outcomes.
6. Record the results in `asset_verifications`.
7. Discard the simulated environment.

No production funds are spent, and no transactions are broadcast to mainnet.

### What about other blockchains?

| Asset | Verification environment |
|---|---|
| ERC-20 | Anvil or equivalent EVM simulation |
| Native EVM currency | EVM simulation and provider integration tests |
| Solana and SPL tokens | Solana-native testing environment |
| Bitcoin | Bitcoin-native testing environment |
| Aptos fungible assets | Aptos-native testing environment |

Anvil also cannot independently verify Circle's actual wallet provisioning, signing, broadcasting or monitoring capabilities. Those require separate provider integration tests.

**Every asset requires technical verification, but only EVM-compatible assets use Anvil.**

We previously covered this in detail in [ERC-20.md](./ERC-20.md#L412). See [CURRENCY2.md, Section 12](./CURRENCY2.md#L912) for open asset registration and automatic mapping to Circle and CoinGecko.

## 2. Do We Need an Anvil Instance per Network?

**No. We don't need a permanently running Anvil instance per network.** We can start instances on demand whenever an ERC-20 asset requires verification.

Anvil accepts an RPC endpoint and a block number when starting a fork. [Anvil forking documentation](https://getfoundry.sh/anvil/forking/)

### Ethereum

```bash
anvil --fork-url "$ETH_MAINNET_RPC_URL" \
      --fork-block-number "$BLOCK_NUMBER"
```

### Base

```bash
anvil --fork-url "$BASE_MAINNET_RPC_URL" \
      --fork-block-number "$BLOCK_NUMBER"
```

### Recommended architecture

I would have our Go verification workers manage Anvil's lifecycle.

```text
        Verification Queue
                │
       ┌────────┴────────┐
       ▼                 ▼
    Worker 1          Worker 2
       │                 │
       ▼                 ▼
  Anvil :8545       Anvil :8546
  Ethereum fork      Base fork
       │                 │
       ▼                 ▼
  Run simulations   Run simulations
       │                 │
       ▼                 ▼
  Save results      Save results
       │                 │
       ▼                 ▼
  Stop Anvil        Stop Anvil
```

Each worker would follow these steps.

1. Claim a pending verification job.
2. Retrieve the network's configured RPC endpoint.
3. Start Anvil at a specific finalized block.
4. Execute all required simulations, resetting state between scenarios.
5. Persist verification results in PostgreSQL.
6. Terminate Anvil.
7. Claim the next job, potentially for another network.

### How many instances do we need?

| Supported EVM networks | Concurrent verification jobs | Anvil instances |
|---:|---:|---:|
| 10 | 0 | 0 |
| 10 | 1 | 1 |
| 10 | 2 | 2 |
| 50 | 2 | 2 |
| 100 | 4 | 4 |

We still need access to an appropriate RPC endpoint for each supported EVM network.

### My recommendation

Start with the following configuration.

```toml
[verification]
max_concurrent_workers = 2
anvil_binary = "anvil"
verification_timeout = "5m"
```

These are proposed initial settings that we can adjust after measuring resource consumption.

Since technical verification results are reusable, we won't need to start Anvil for every round, price refresh or economic policy update.

**The number of Anvil instances should scale with our concurrent verification workload, independently of the number of supported networks or registered assets.**

## 3. Proposed Exemptions from Asset-Specific Verification for Native Currencies

Yes, we can introduce exemptions. I would distinguish between **asset verification** and **payment route verification**.

Native currencies have different verification requirements from arbitrary tokens because their transfer behavior is defined by the blockchain protocol itself.

### Do native currencies require asset verification?

Consider what we're testing when we verify an ERC-20 token.

| Verification | ERC-20 | Native ETH | Bitcoin |
|---|:---:|:---:|:---:|
| Contract implementation | Yes | No | No |
| Transfer taxes | Yes | No | No |
| Contract-imposed transfer limits | Yes | No | No |
| Token blacklisting | Yes | No | No |
| Rebasing behavior | Yes | No | No |
| Upgradeable proxy behavior | Yes | No | No |
| Token-specific transfer simulation | Yes | No | No |
| Wallet provider compatibility | Yes | Yes | Yes |
| Settlement and refund correctness | Yes | Yes | Yes |
| Network fee handling | Yes | Yes | Yes |
| Economic eligibility | Yes | Yes | Yes |

There is little benefit in repeatedly simulating the intrinsic transfer behavior of ETH or BTC.

### What should we test instead?

For native currencies, I would incorporate payment route testing into **network registration and activation**.

For example, when activating Bitcoin through BitGo, we verify the following.

- Wallet creation and recovery.
- Deposit detection.
- UTXO selection.
- Miner fee deductions.
- Minimum output amounts and dust thresholds.
- Award distribution and refunds.

Similarly, when activating Ethereum through Circle, we verify native ETH transfers, gas funding, deposit detection and settlement.

We retain the results and repeat the relevant tests when the integration changes or its verification expires.

### Introduce verification policies

I would use a `verification_mode` field to specify which technical evidence applies. A simple `verification_exempt` boolean would leave that unclear.

| Mode | Behavior |
|---|---|
| `network` | Inherit applicable technical verification from the approved network and provider integration |
| `asset` | Require independent asset-specific technical verification |

The following would be reasonable defaults.

| Asset | Verification mode |
|---|---|
| BTC | `network` |
| ETH | `network` |
| AVAX | `network` |
| Native POL | `network` |
| SOL | `network` |
| USDC (ERC-20) | `asset` |
| USDT (ERC-20) | `asset` |
| Arbitrary ERC-20 | `asset` |
| SPL tokens | `asset` |

Even established ERC-20 stablecoins can have administrative restrictions and upgradeable implementations, so I would retain their asset-specific verification.

### What about economic verification?

I would keep economic eligibility independent of these exemptions.

Bitcoin and ETH must still satisfy the following applicable requirements.

- Current market prices.
- Minimum contribution value.
- Recoverability.
- Transaction costs.
- Profitability.
- Amount-specific settlement feasibility.

### Changes to our architecture

Our [current architecture](./ARCHITECTURE4.md#L443) explicitly requires a technical pass for every provider mapping and denomination, including native currencies.

We would need to revise that requirement and the corresponding SQL views to accept verified network-level evidence for qualifying native assets. Amount-specific limits would still need enforcement.

**My recommendation is to exempt native currencies from independent asset-specific verification and verify their payment behavior as part of network integration.**

This would simplify our verification infrastructure considerably, particularly because we already register native currencies alongside their networks through migrations.

## 4. Testnet Coverage and Proposed Payment Verification Policy

**Yes. All 11 networks in our current launch architecture have provider-supported test environments.** We can perform end-to-end payment integration testing without spending real cryptocurrency.

### Supported test networks

I verified our [network coverage](./ARCHITECTURE4.md#L154) against the current [Circle Wallets documentation](https://developers.circle.com/wallets/supported-blockchains) and [BitGo documentation](https://developers.bitgo.com/docs/get-started-environments).

| Network | Provider | Mainnet identifier | Testnet identifier | Testnet available |
|---|---|---|---|:---:|
| Ethereum | Circle | `ETH` | `ETH-SEPOLIA` | ✅ |
| Polygon PoS | Circle | `MATIC` | `MATIC-AMOY` | ✅ |
| Base | Circle | `BASE` | `BASE-SEPOLIA` | ✅ |
| Avalanche | Circle | `AVAX` | `AVAX-FUJI` | ✅ |
| Optimism | Circle | `OP` | `OP-SEPOLIA` | ✅ |
| Monad | Circle | `MONAD` | `MONAD-TESTNET` | ✅ |
| Unichain | Circle | `UNI` | `UNI-SEPOLIA` | ✅ |
| Arbitrum | Circle | `ARB` | `ARB-SEPOLIA` | ✅ |
| Arc | Circle | `ARC` | `ARC-TESTNET` | ✅ |
| Solana | Circle | `SOL` | `SOL-DEVNET` | ✅ |
| Bitcoin | BitGo | `btc` | `tbtc4` | ✅ |

Additionally, [Circle Gas Station](https://developers.circle.com/wallets/gas-station) supports all ten of our Circle test networks for eligible wallet configurations.

BitGo also provides a [Testnet4 integration guide](https://developers.bitgo.com/docs/get-started-quick-start) using Bitcoin multisignature hot wallets, consistent with our architecture.

### What can we verify without mainnet transactions?

| Verification | Testing mechanism |
|---|---|
| Wallet creation | Testnet |
| Deposit detection | Testnet |
| Transaction signing | Testnet |
| Transaction broadcasting | Testnet |
| Settlement | Testnet |
| Refunds | Testnet |
| Gas sponsorship mechanics | Testnet |
| Bitcoin miner fee deductions | Testnet |
| Provider webhooks | Testnet |
| Transaction recovery | Testnet |
| Actual ERC-20 contract behavior | Anvil mainnet fork |
| Current market prices | Read-only CoinGecko API |
| Exchange liquidity | Read-only exchange API |
| Estimated mainnet transaction costs | Read-only fee estimates |

The remaining uncertainties include production permissions, actual billing, live execution costs and production-specific provider behavior.

### My recommendation

I would revise our verification policy to use the following three required stages and one optional stage.

| Stage | Required | Real cryptocurrency |
|---|:---:|:---:|
| Local simulation and automated tests | Yes | No |
| End-to-end provider testnet integration | Yes | No |
| Read-only mainnet validation | Yes | No |
| Controlled mainnet test transactions | Optional | Yes |

We could mitigate the remaining production risk through conservative initial transaction limits, monitoring and automatic suspension of malfunctioning payment routes.

This would require revising our existing [production activation requirements](./ARCHITECTURE4.md#L4695), which currently mandate controlled mainnet transactions.

**We can make testnet transactions sufficient for payment integration approval and reserve mainnet transactions for actual platform usage.** We should explicitly acknowledge that the first production transaction would also be our first complete validation of the production execution environment.

## 5. Local Asset Verification, SQL Registration Migrations, and Production Checks

We don't need to run the entire technical verification process in production. **For assets we explicitly support, we can perform technical verification locally and register them through SQL migrations.**

I think we should distinguish between three responsibilities.

### Technical verification — Development

We can perform the following during development or CI.

| Verification | Environment |
|---|---|
| Wallet provider compatibility | Testnet |
| Settlement correctness | Testnet |
| Refund correctness | Testnet |
| Network fee handling | Testnet |
| ERC-20 contract behavior | Anvil mainnet fork |
| Bitcoin transaction construction | Regtest and Testnet4 |
| Denomination arithmetic | Local |
| Failure and recovery scenarios | Local and testnet |

Once an asset passes these tests, we retain the verification evidence and approve it for registration.

### Asset registration — SQL migrations

We could organize migrations as follows.

```text
migrations/
    001_create_networks.sql
    002_create_assets.sql
    003_create_provider_assets.sql
    ...
    020_register_ethereum.sql
    021_register_bitcoin.sql
    022_register_base.sql
    023_register_base_usdc.sql
    024_register_ethereum_usdt.sql
```

Each asset registration migration could populate the following tables.

| Table | Purpose |
|---|---|
| `assets` | Asset identity and precision |
| `provider_assets` | Wallet provider mapping |
| `coingecko_assets` | Expected market data mapping |
| `asset_admissions` | Approved admission policy |
| `route_policies` | Economic and settlement configuration |

We could also retain a reference to the reviewed technical verification results. This would require adjusting our current verification schema, which expects verification workers to publish time-limited approvals.

### Operational checks — Production

Some checks must remain current because their results can change independently of our software.

| Check | Reason |
|---|---|
| Market price | Prices fluctuate |
| Exchange liquidity | Liquidity can disappear |
| Recoverability | Exchange proceeds fluctuate |
| Network fees | Gas and miner fees fluctuate |
| Provider availability | Services can experience outages |
| Production configuration | Credentials, permissions and network mappings differ |
| Contract implementation | Upgradeable contracts can change |

These checks can generally be performed through read-only operations without issuing mainnet test transactions.

### What about open asset registration?

This is the main architectural consideration.

We previously decided to support arbitrary currency registration without requiring a new software release.

| Registration model | Technical verification | Registration mechanism |
|---|---|---|
| Curated assets | Development or CI | SQL migration |
| Open registration | Automated verification worker | Dynamic database insertion |
| Hybrid | Both | Both |

Requiring a migration for every new currency would make open registration dependent on developer intervention.

However, even with open registration, we could operate our verification workers in a separate, isolated environment. We wouldn't need to install Anvil on our production application servers. The verification results could be reviewed or validated and imported into production with their supporting evidence.

### My recommendation

I would adopt a **hybrid approach**.

- Register all supported networks through SQL migrations.
- Register all native currencies through SQL migrations.
- Register explicitly supported currencies such as USDC through SQL migrations.
- Perform technical integration testing locally, in CI and on testnets.
- Use isolated verification workers for dynamically discovered assets.
- Keep economic eligibility and operational monitoring in production.

Under this design, production would consume approved technical verification results and continuously evaluate economic eligibility. We would avoid repeating expensive technical simulations simply because an asset is being deployed to production.

The remaining tradeoff is that testnet verification cannot guarantee production-specific provider behavior. We can manage that risk through read-only configuration checks, conservative initial limits and operational monitoring.

---

# Automated Verification and Approval of Native, Issued, Wrapped, and Bridged Assets

Yes, **USDC on Ethereum is an ERC-20 token**, and it can go through our standard ERC-20 verification process.

I think my previous categorization introduced an unnecessary distinction for our architecture.

## 1. What is an issuer-native stablecoin?

The term describes who issues the currency on a particular network. ERC-20 describes its technical implementation.

For example, Circle directly issues USDC on Ethereum. Circle considers this native USDC, even though it is implemented as an ERC-20 contract.

| Currency | Network | Technical implementation | Issuance |
|---|---|---|---|
| ETH | Ethereum | Native coin | Blockchain protocol |
| USDC | Ethereum | ERC-20 | Circle |
| USDC | Avalanche | ERC-20 | Circle |
| USDC.e | Avalanche | ERC-20 | Avalanche Bridge |
| WETH | Ethereum | ERC-20 | Wrapping contract |
| USDC | Solana | SPL | Circle |
| USDC | Arc | Native currency and ERC-20 interface | Circle |

Circle documents this distinction in its [Ethereum USDC documentation](https://www.circle.com/multi-chain-usdc/ethereum) and [comparison of USDC and USDC.e on Avalanche](https://help.circle.com/support/en/usdc-on-avalanche-vs-usdc-e?id=kb_article_view&sysparm_article=KB0010587).

The word *native* is unfortunately overloaded in cryptocurrency terminology.

For our purposes, I would use **network-native currency** when referring to ETH, AVAX, POL and other blockchain-level currencies, and **issuer-issued token** when discussing provenance.

## 2. Can wrapped and bridged currencies undergo our usual automated verification?

**Yes.** A wrapped or bridged ERC-20 token can undergo exactly the same technical verification process as any other ERC-20 token.

Consider the following currencies on Ethereum.

| Currency | ERC-20 | Standard automated verification applicable |
|---|:---:|---|
| USDC | ✅ | ✅ |
| USDT | ✅ | ✅ |
| DAI | ✅ | ✅ |
| WETH | ✅ | ✅ |
| WBTC | ✅ | ✅ |
| Wrapped AVAX | ✅ | ✅ |
| POL | ✅ | ✅ |
| Arbitrary XYZ | ✅ | ✅ |
| ETH | ❌ | Separate native currency verification |

All ERC-20 representations can be evaluated using our existing pipeline.

```text
Discover contract
       │
       ▼
Verify CoinGecko listing
       │
       ▼
Verify contract implementation
       │
       ▼
Verify wallet provider compatibility
       │
       ▼
Simulate deposits and transfers
       │
       ▼
Simulate settlement and refunds
       │
       ▼
Verify pricing and liquidity
       │
       ▼
Verify maintenance fee conversion
       │
       ▼
Determine eligible denominations
```

We don't need an independent registration pipeline for wrapped or bridged assets.

## 3. Is there anything special about wrapped and bridged currencies?

There is an additional economic risk that our existing transfer simulations cannot establish.

Suppose we support wrapped AVAX on Ethereum.

Our automated verification might establish that:

- The token can be received.
- The token can be transferred.
- Circle can manage it.
- The settlement executes correctly.
- The token has sufficient exchange liquidity.
- The maintenance fee covers our expenses.

However, a successful simulation cannot independently establish that the bridge maintaining the wrapped token is solvent or will remain secure.

The wrapped token could lose its backing and consequently its market value.

Similar risks exist for other currencies.

| Currency | External risk |
|---|---|
| USDC | Issuer solvency and reserve management |
| USDT | Issuer solvency and reserve management |
| WBTC | Custodian and underlying BTC reserves |
| Bridged AVAX | Bridge security and backing |
| Arbitrary ERC-20 | Contract administration and market manipulation |

I would treat these as economic risk considerations within our existing verification and monitoring system. I don't think they inherently justify a separate registration mechanism.

## 4. Are there currencies that cannot undergo automatic verification?

Yes. We need to distinguish between the asset's network and its technical standard.

Our launch networks accommodate several different verification mechanisms.

| Asset standard | Examples | Verification mechanism |
|---|---|---|
| Native EVM currency | ETH, AVAX, POL, MON | Native EVM verification |
| ERC-20 | USDC, WETH, WBTC, DAI | ERC-20 verification |
| Native Solana currency | SOL | Solana native verification |
| SPL | Solana USDC, other SPL tokens | SPL verification |
| Native Bitcoin | BTC | Bitcoin UTXO verification |
| ERC-721 | NFTs | Unsupported |
| ERC-1155 | Multi-token contracts | No initial fungible payment adapter |
| Unsupported proprietary standard | Custom token implementations | Requires additional implementation |

The blockchain itself may support thousands of different smart contracts and token behaviors. Our application needs an implemented verification mechanism for each supported technical standard.

## 5. Are there ERC-20 tokens that cannot be registered automatically?

Yes. This is a separate question from whether they can be tested automatically.

Our current [ARCHITECTURE4.md asset verification policy](ARCHITECTURE4.md#discovery-and-approval) distinguishes between automatic verification and automatic approval.

| Condition | Current outcome |
|---|---|
| Recognized, previously reviewed implementation passing all checks | Eligible for automatic admission |
| Established currency | Explicit approval required |
| Unknown proxy implementation | Manual review |
| Unfamiliar contract implementation | Manual review |
| Unverified contract behavior | Manual review |
| Transfer taxes that prevent exact settlement | Rejected |
| Rebasing behavior | Rejected |
| Insufficient liquidity | Ineligible |
| Unprofitable denominations | Ineligible for those amounts |
| Missing CoinGecko listing | Ineligible at launch |

This means that even a conventional ERC-20 token that passes every simulation may require manual approval under our current policy.

**The restriction is based on whether we recognize and trust its implementation.** Being wrapped or bridged does not independently disqualify a currency.

## 6. Do we actually need to distinguish between these currency categories?

I would simplify my previous recommendation.

For payment processing and automated registration, I would primarily distinguish between these technical standards.

```text
Native
ERC-20
SPL
```

The network family determines which native verification implementation to use.

Everything else can be metadata or verification evidence.

| Property | Purpose |
|---|---|
| Network | Determines blockchain |
| Asset standard | Determines verification and transfer implementation |
| Contract address or mint | Establishes precise asset identity |
| CoinGecko ID | Establishes market identity |
| Issuer | Optional provenance information |
| Bridge | Optional provenance and risk information |
| Underlying asset | Optional economic relationship |

We would not need separate transfer implementations for stablecoins, governance tokens, utility tokens, wrapped tokens or bridged tokens that implement the same standard.

## 7. My recommendation

I would adopt a universal currency admission principle:

> Any fungible currency on a supported network may enter automated verification. Admission depends on its technical compatibility, verified identity, implementation review status, market liquidity, settlement reliability and economic viability.

This would allow us to support AVAX on Ethereum, POL on Ethereum, wrapped BTC on Base, or any other compatible representation without introducing currency-specific application logic.

Each representation would remain an independent asset with its own verification results, pricing, denominations and settlement requirements.

**I would not introduce a special registration process for wrapped or bridged currencies.** Our existing architecture already provides most of what we need.
