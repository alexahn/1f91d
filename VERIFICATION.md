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
