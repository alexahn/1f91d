# Provider-Independent Identifiers for Networks, Currencies, and On-Chain Assets

There are **provider-independent standards for identifying networks and currencies**, although no single standard is universally adopted by every provider.

For our architecture, I would recommend **CAIP-2 for networks and CAIP-19 for on-chain assets**.

## 1. Network identifiers — CAIP-2

[CAIP-2](https://standards.chainagnostic.org/CAIPs/caip-2) defines a standardized blockchain identifier across different blockchain ecosystems.

| Network | CAIP-2 ID | [Circle](https://developers.circle.com/wallets/supported-blockchains) | [Coinbase](https://docs.cdp.coinbase.com/api-reference/v2/rest-api/onchain-data/list-evm-token-balances) |
|---|---|---|---|
| Ethereum | `eip155:1` | `ETH` | `ethereum` |
| Base | `eip155:8453` | `BASE` | `base` |
| Polygon | `eip155:137` | `MATIC` | `polygon` |
| Arbitrum | `eip155:42161` | `ARB` | `arbitrum` |
| Optimism | `eip155:10` | `OP` | `optimism` |

The advantage of CAIP-2 is that it also accommodates non-EVM networks such as Bitcoin and Solana.

## 2. Currency identifiers — CAIP-19

[CAIP-19](https://standards.chainagnostic.org/CAIPs/caip-19) extends CAIP-2 to identify a specific asset on a specific network.

| Asset | CAIP-19 identifier |
|---|---|
| ETH on Ethereum | `eip155:1/slip44:60` |
| USDC on Ethereum | `eip155:1/erc20:0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48` |
| USDC on Base | `eip155:8453/erc20:0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913` |

The contract addresses come from [Circle's token registry](https://developers.circle.com/wallets/tokens).

CAIP-19 is currently in review status, and implementations should normalize addresses according to the relevant network's rules.

## 3. Currency identifiers across networks

This is where we need to distinguish between a **currency** and its **on-chain representation**.

| Identifier | Example | Scope |
|---|---|---|
| ISO 4217 | `USD`, `EUR` | Fiat currency |
| Currency symbol | `USDC`, `USDT` | Display and recognition |
| CAIP-2 | `eip155:1` | Network |
| CAIP-19 | `eip155:1/erc20:0x...` | Asset on a network |
| Circle token ID | UUID | Circle-specific asset |
| [ISO 24165 (DTI)](https://www.iso.org/standard/85546.html) | Registered identifier | Digital tokens and equivalent asset groups |

Currency symbols are **not guaranteed to be unique**. Anyone can deploy a token named USDC.

## 4. Recommended database architecture

I would separate these into four entities.

```text
Currency
  ├── USDC
  ├── USDT
  └── EURC

Network
  ├── Ethereum (eip155:1)
  └── Base (eip155:8453)

NetworkAsset
  ├── USDC + Ethereum
  ├── USDC + Base
  └── EURC + Ethereum

ProviderAssetMapping
  ├── NetworkAsset → Circle token ID
  └── NetworkAsset → Other provider ID
```

| Entity | Recommended identifier |
|---|---|
| Currency | Internal UUID |
| Network | CAIP-2 |
| NetworkAsset | Normalized CAIP-19 |
| ProviderAssetMapping | Provider + external ID |

**My recommendation is to keep our domain model provider-independent.** Maintain our own currency registry, use CAIP standards for network and asset identification, and translate to Circle-specific identifiers at the integration layer.

That would allow us to add or replace wallet providers without restructuring our core database.

## 5. CAIP-2 and CAIP-19 Support in Circle Wallets and CoinGecko

**Neither Circle Wallets nor CoinGecko currently documents native support for CAIP-2 and CAIP-19 as identifiers in their core APIs.** Both provide enough information to build mappings to these standards.

| Feature | Circle Wallets | CoinGecko |
|---|---|---|
| CAIP-2 network identifiers | ❌ | ❌ |
| CAIP-19 asset identifiers | ❌ | ❌ |
| Provider-specific network identifiers | ✅ | ✅ |
| Provider-specific currency identifiers | ✅ | ✅ |
| Token contract addresses | ✅ | ✅ Where available |
| Native currency identification | ✅ | ✅ |

Circle does support CAIP-2 in its separate [x402 Discovery API](https://developers.circle.com/agent-stack/agent-marketplace/discovery-api).

### Circle

Circle uses its own blockchain codes and UUID-based token identifiers.

| Asset | Blockchain | Circle token ID |
|---|---|---|
| ETH | `ETH` | `b18e71aa-c9a9-5f58-a02c-21b2f9e349e1` |
| USDC | `ETH` | `b037d751-fb22-5f0d-bae6-47373e7ae3e3` |
| SOL | `SOL` | `6b141f45-ff18-526a-8d1d-dd964788d05c` |
| USDC | `SOL` | `33ca4ef6-2500-5d79-82bf-e3036139cc29` |

[Circle blockchain identifiers](https://developers.circle.com/wallets/supported-blockchains) · [Circle token identifiers](https://developers.circle.com/wallets/tokens)

### CoinGecko

CoinGecko uses its own string-based identifiers.

| Entity | CoinGecko identifier |
|---|---|
| Ethereum network | `ethereum` |
| Solana network | `solana` |
| ETH currency | `ethereum` |
| SOL currency | `solana` |

CoinGecko also provides endpoints that help automate the mapping process.

| Endpoint | Purpose |
|---|---|
| [`/asset_platforms`](https://docs.coingecko.com/reference/asset-platforms-list) | Network identifiers, numerical chain IDs where available, and native currencies |
| [`/coins/list?include_platform=true`](https://docs.coingecko.com/reference/coins-list) | Currency identifiers and associated network contract addresses |

One additional complication is that CoinGecko's [on-chain API](https://docs.coingecko.com/docs/querying-onchain-data) uses GeckoTerminal's network identifiers, which differ from its standard API identifiers.

### Should we still use CAIP-2 and CAIP-19?

**Yes.** This reinforces the case for maintaining our own provider-independent identifiers.

I would recommend the following architecture.

```text
Network (CAIP-2)
 ├── Circle network identifier
 └── CoinGecko network identifier

Currency (Internal UUID)
 └── CoinGecko currency identifier

NetworkAsset (CAIP-19)
 ├── Circle token identifier
 ├── Contract address (nullable)
 └── Mint address (nullable)
```

This also highlights an important distinction between the two providers.

- **Circle** primarily identifies assets at the network level, since it handles blockchain transactions.
- **CoinGecko** can identify currencies across networks using a single coin ID, since it provides aggregated market data.

I would keep CAIP-2 and CAIP-19 as our canonical identifiers and handle provider-specific translations within each provider's integration layer.

## 6. Mapping Networks and Assets Between Circle and CoinGecko

We can connect Circle and CoinGecko through **the underlying blockchain network and token contract address**, which are independent of either provider.

There are two separate mapping problems to solve.

### Mapping networks

We maintain a small, verified mapping table for the networks we support.

| Network | Our ID (CAIP-2) | Circle ID | CoinGecko platform ID |
|---|---|---|---|
| Ethereum | `eip155:1` | `ETH` | `ethereum` |
| Base | `eip155:8453` | `BASE` | `base` |
| Polygon | `eip155:137` | `MATIC` | `polygon-pos` |
| Arbitrum | `eip155:42161` | `ARB` | `arbitrum-one` |
| Solana | `solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp` | `SOL` | `solana` |

This mapping can be configured when we add support for a new network.

[Circle supported networks](https://developers.circle.com/wallets/supported-blockchains) · [CoinGecko asset platforms](https://docs.coingecko.com/reference/asset-platforms-list)

### Mapping currencies

#### Contract-based tokens

This can largely be automated because both providers expose the underlying token address.

Consider USDC on Ethereum.

| Property | Circle | CoinGecko |
|---|---|---|
| Network | `ETH` | `ethereum` |
| Currency ID | `b037d751-fb22-5f0d-bae6-47373e7ae3e3` | `usd-coin` |
| Symbol | USDC | USDC |
| Contract address | `0xA0b86991...3606eB48` | `0xa0b86991...3606eb48` |

The contract addresses match after EVM address normalization.

We can therefore use the address from Circle in a direct CoinGecko query.

```http
GET /coins/ethereum/contract/0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48
```

CoinGecko returns the corresponding currency information, including its coin ID.

[Circle token registry](https://developers.circle.com/wallets/tokens) · [CoinGecko contract lookup API](https://docs.coingecko.com/reference/coins-contract-address)

#### Native currencies

For native currencies, CoinGecko's [`/asset_platforms`](https://docs.coingecko.com/reference/asset-platforms-list) endpoint provides a `native_coin_id` field where available.

| Network | Circle currency | CoinGecko native coin ID |
|---|---|---|
| Ethereum | ETH | `ethereum` |
| Base | ETH | `ethereum` |
| Solana | SOL | `solana` |

We can verify and store these mappings when registering each network.

### Automating currency discovery

We don't need to manually map thousands of currencies.

CoinGecko provides a [bulk endpoint](https://docs.coingecko.com/reference/coins-list) that returns currency IDs along with their associated networks and token addresses.

```http
GET /coins/list?include_platform=true
```

We can periodically synchronize this catalog and match currencies using the following rules.

| Asset type | Matching criteria |
|---|---|
| Native currency | Verified network + native coin ID |
| ERC-20 token | Verified network + contract address |
| Solana SPL token | Verified network + mint address |

If we cannot establish an exact match, we leave the asset unmapped. We should never fall back to matching by symbol alone.

### How this fits our database

Our existing [ARCHITECTURE4.md](./ARCHITECTURE4.md#listing-and-price-identity) already describes this approach through the following tables.

```text
                     networks
                         │
            ┌────────────┴────────────┐
            │                         │
    provider_networks        coingecko_networks
       Circle IDs              CoinGecko IDs


                      assets
                         │
            ┌────────────┴────────────┐
            │                         │
     provider_assets          coingecko_assets
     Circle token ID          CoinGecko coin ID
```

Both providers reference our internal network and asset UUIDs. We can additionally use CAIP-2 and CAIP-19 as canonical identifiers.

**The key takeaway is that we only need to manually verify the relatively small number of networks we support. Currency mapping can be largely automated through blockchain addresses and CoinGecko's asset catalog.**

## 7. Automating Currency Discovery with CoinGecko and Internal Asset IDs

The missing piece in my previous explanation is **how we establish the initial mapping before we have any CoinGecko identifiers stored in our database.**

We need two different mechanisms.

- **Network discovery** — A one-time verified mapping for each supported network.
- **Currency discovery** — An automated lookup using the network and the blockchain's token address.

CoinGecko actually provides more than just its proprietary identifiers.

### 7.1. Mapping networks

CoinGecko provides the [`GET /asset_platforms`](https://docs.coingecko.com/reference/asset-platforms-list) endpoint, which returns information including the numerical blockchain identifier.

A simplified example of the response would look like this.

```json
[
  {
    "id": "ethereum",
    "chain_identifier": 1,
    "native_coin_id": "ethereum"
  },
  {
    "id": "base",
    "chain_identifier": 8453,
    "native_coin_id": "ethereum"
  },
  {
    "id": "solana",
    "chain_identifier": null,
    "native_coin_id": "solana"
  }
]
```

For EVM networks, we can construct our CAIP-2 identifier directly from `chain_identifier`.

> **Clarification.** [CoinGecko](https://docs.coingecko.com/reference/asset-platforms-list) defines `chain_identifier` as Chainlist's numeric chain ID or `null`. A [CAIP-2 identifier](https://standards.chainagnostic.org/CAIPs/caip-2) has the form `namespace:reference`. For a verified [EIP-155 network](https://namespaces.chainagnostic.org/eip155/caip2), CoinGecko's number supplies the decimal reference. We supply the `eip155` namespace. For example, Ethereum mainnet's `1` becomes `eip155:1`. During registration, compare the number with the expected chain ID from our network registry or a trusted node's `eth_chainId` response converted from hexadecimal. Leave missing or conflicting mappings unverified until resolved.

| CoinGecko ID | Chain identifier | Our CAIP-2 identifier |
|---|---|---|
| ethereum | 1 | `eip155:1` |
| base | 8453 | `eip155:8453` |
| polygon-pos | 137 | `eip155:137` |
| arbitrum-one | 42161 | `eip155:42161` |

For non-EVM networks such as [Solana](https://namespaces.chainagnostic.org/solana/caip2), we explicitly configure and verify the mapping when adding network support.

We then persist the mapping.

**`coingecko_networks`**

| network_id (Internal UUID) | platform_id | native_coin_id |
|---|---|---|
| N1 | ethereum | ethereum |
| N2 | base | ethereum |
| N3 | solana | solana |

The UUIDs are abbreviated throughout these examples.

### 7.2. Mapping currencies

This is the important part.

When fetching CoinGecko's currency list, we must explicitly request platform information.

```http
GET /coins/list?include_platform=true
```

The response includes **the actual blockchain contract addresses**, in addition to CoinGecko's proprietary identifiers.

For example, a simplified USDC entry would look like this.

```json
{
  "id": "usd-coin",
  "symbol": "usdc",
  "name": "USDC",
  "platforms": {
    "ethereum": "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48",
    "base": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913",
    "solana": "EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v"
  }
}
```

[CoinGecko Coins List API](https://docs.coingecko.com/reference/coins-list) · [CoinGecko USDC listing](https://www.coingecko.com/en/coins/usdc) · [Circle USDC addresses](https://developers.circle.com/stablecoins/usdc-contract-addresses)

The `platforms` object gives us everything we need to identify these tokens on our supported networks.

### 7.3. How the actual matching works

Let's take the Ethereum entry.

```json
"ethereum": "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48"
```

**Step 1 — Resolve the internal network.**

```sql
SELECT network_id
FROM coingecko_networks
WHERE platform_id = 'ethereum';
```

The result is `N1`.

**Step 2 — Resolve the internal asset.**

```sql
SELECT id
FROM assets
WHERE network_id = 'N1'
AND token_address =
    '0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48';
```

The result is `A1`.

This assumes addresses have already been validated and normalized according to their respective blockchain's rules.

**Step 3 — Save the association.**

We can now associate internal asset `A1` with CoinGecko's `usd-coin` identifier.

Repeating this process for each platform gives us the following records.

**`assets`**

| id | network_id | symbol | token_address |
|---|---|---|---|
| A1 | N1 | USDC | `0xa0b86991...` |
| A2 | N2 | USDC | `0x833589fc...` |
| A3 | N3 | USDC | `EPjFWdd5...` |

**`coingecko_assets`**

| asset_id | coin_id |
|---|---|
| A1 | usd-coin |
| A2 | usd-coin |
| A3 | usd-coin |

Notice that three distinct internal assets can share the same CoinGecko currency identifier.

### 7.4. What if the currency doesn't exist in our database yet?

This is where automated discovery happens.

```text
Fetch CoinGecko currency catalog
              │
              ▼
Iterate through each currency
              │
              ▼
Iterate through each platform address
              │
              ▼
Do we support this network?
       │               │
       No              Yes
       │               │
      Skip             ▼
              Look up internal asset
              by network + address
                    │
             ┌──────┴──────┐
             │             │
           Exists       Missing
             │             │
             ▼             ▼
          Update       Register new
          mapping      candidate
                           │
                           ▼
                     Verify on-chain
                     identity, decimals,
                     token standard and
                     provider support
                           │
                           ▼
                     Create disabled
                     internal asset
                           │
                           ▼
                     Save CoinGecko
                     mapping
```

Discovering a currency does not automatically authorize it for payments. It still needs to pass our validation and eligibility checks.

This is consistent with our existing [discovery and approval architecture](./ARCHITECTURE4.md#discovery-and-approval).

### 7.5. What about native currencies?

Native currencies are simpler because we already established their mappings during network registration using `native_coin_id`.

| Internal network | Internal asset | Token address | CoinGecko ID |
|---|---|---|---|
| Ethereum | ETH | NULL | ethereum |
| Base | ETH | NULL | ethereum |
| Solana | SOL | NULL | solana |

For these assets, we use the verified network and its native currency designation.

### 7.6. Which identifiers actually connect everything?

| Entity | Matching identifier |
|---|---|
| EVM network | Numerical chain ID |
| Non-EVM network | Explicitly verified network mapping |
| ERC-20 currency | Internal network ID + contract address |
| Solana token | Internal network ID + mint address |
| Native currency | Internal network ID + native designation |

CAIP-2 and CAIP-19 provide a standardized representation of these identities. We can construct them ourselves without requiring either provider to return them.

**The fundamental insight is that we don't need Circle and CoinGecko to agree on their proprietary identifiers. They only need to agree on the underlying blockchain and token address.**

That is the common identifier we use to connect them.

## 8. Mapping EVM and Solana Networks for Automated Currency Discovery

I would suggest a **hybrid approach to network mapping** that allows us to automate currency discovery across both EVM and non-EVM networks.

One small clarification first. Each **network** has a unique CAIP-2 identifier. Each **asset** has a CAIP-19 identifier that incorporates its network's CAIP-2 identifier.

### 8.1. Use network-specific mapping strategies

| Network family | Mapping strategy | Automation |
|---|---|---|
| EVM | Match CoinGecko's `chain_identifier` with our EIP-155 chain ID | Automatic |
| Solana | Explicitly map CoinGecko's `solana` platform ID to our Solana mainnet network | One-time configuration |
| Other non-EVM networks | Explicitly configure their platform mappings | One-time configuration |

For Solana, we can independently establish its CAIP-2 identifier by calling the blockchain's [`getGenesisHash`](https://solana.com/developers/docs/rpc/http/getgenesishash) RPC method and taking the first 32 characters of the result, as defined in the [Solana CAIP-2 specification](https://namespaces.chainagnostic.org/solana/caip2).

### 8.2. Persist all network mappings

Regardless of how we establish the mapping, we store the result in `coingecko_networks`.

| Internal network ID | CAIP-2 | CoinGecko platform ID | Mapping method |
|---|---|---|---|
| N1 | `eip155:1` | `ethereum` | Automatic |
| N2 | `eip155:8453` | `base` | Automatic |
| N3 | `eip155:137` | `polygon-pos` | Automatic |
| N4 | `solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp` | `solana` | Explicit |

The mapping method only matters during network registration.

### 8.3. Automate currency discovery uniformly

Once we have established these network mappings, Solana becomes just as straightforward as Ethereum.

Consider this simplified response from [CoinGecko's currency catalog](https://docs.coingecko.com/reference/coins-list).

```json
{
  "id": "usd-coin",
  "platforms": {
    "ethereum": "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48",
    "solana": "EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v"
  }
}
```

We can resolve both assets using the same database lookup.

```sql
SELECT a.id
FROM assets a
JOIN coingecko_networks cn
    ON cn.network_id = a.network_id
WHERE cn.platform_id = $1
  AND a.token_address = $2;
```

| Parameter | Ethereum USDC | Solana USDC |
|---|---|---|
| `$1` | `ethereum` | `solana` |
| `$2` | Contract address | Mint address |

We normalize Ethereum addresses and preserve the case of Solana addresses. Unmatched assets enter the discovery and validation process.

Native currencies are handled through the verified `native_coin_id` mapping established during network registration.

### 8.4. My recommendation

Given that we are initially targeting only 12 networks, I would actually **explicitly configure all 12 network mappings** and use CoinGecko's `chain_identifier` to automatically validate the EVM mappings.

This gives us predictable behavior across every blockchain family with minimal maintenance overhead.

| Operation | Approach |
|---|---|
| Register supported networks | Manual, one time per network |
| Validate EVM network mappings | Automated |
| Validate Solana network identity | Automated using genesis hash |
| Discover new currencies | Automated |
| Match existing currencies | Automated |
| Retrieve currency prices | Automated |

**We only need to maintain a handful of network mappings to automate the discovery of potentially thousands of currencies.** Solana's missing `chain_identifier` therefore presents very little practical difficulty.

## 9. Seeding the Network Registry from Version-Controlled JSON

> **Superseded proposal.** Section 9 records the earlier JSON approach. [Section 10](#10-go-migrations-and-stable-seed-ids) describes the current decision to use numbered Go migrations for both schema changes and seed data.

I would recommend a **version-controlled JSON configuration file combined with an idempotent database seeding command**.

We would populate the database during deployment, before the application starts. PostgreSQL would be the runtime source of truth.

### 9.1. Comparing the approaches

| Approach | Recommendation | Reason |
|---|---|---|
| JSON loaded on demand | ❌ | Introduces network creation into ordinary application requests |
| JSON loaded at every startup | ⚠️ | Multiple application instances could attempt initialization simultaneously |
| SQL data migrations | ⚠️ | Every new network or mapping change requires another migration |
| Database fixtures | ❌ | Better suited to automated testing |
| JSON + dedicated seed command | ✅ | Version-controlled, repeatable, reviewable and independent of schema changes |

### 9.2. Proposed directory structure

```text
config/
    networks/
        mainnet.json
        testnet.json

migrations/
    001_create_networks.sql
    002_create_assets.sql
    003_create_provider_networks.sql
    004_create_coingecko_networks.sql

cmd/
    server/
    seed/
```

### 9.3. Example `mainnet.json`

I would explicitly define all 12 supported networks, including their external provider mappings.

A simplified example would be:

```json
[
  {
    "name": "Ethereum",
    "family": "evm",
    "caip2": "eip155:1",
    "native_symbol": "ETH",
    "native_decimals": 18,
    "providers": {
      "circle": {
        "network_id": "ETH"
      },
      "coingecko": {
        "platform_id": "ethereum",
        "native_coin_id": "ethereum"
      }
    }
  },
  {
    "name": "Base",
    "family": "evm",
    "caip2": "eip155:8453",
    "native_symbol": "ETH",
    "native_decimals": 18,
    "providers": {
      "circle": {
        "network_id": "BASE"
      },
      "coingecko": {
        "platform_id": "base",
        "native_coin_id": "ethereum"
      }
    }
  },
  {
    "name": "Solana",
    "family": "solana",
    "caip2": "solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp",
    "native_symbol": "SOL",
    "native_decimals": 9,
    "providers": {
      "circle": {
        "network_id": "SOL"
      },
      "coingecko": {
        "platform_id": "solana",
        "native_coin_id": "solana"
      }
    }
  }
]
```

I would leave database UUIDs, credentials and operational activation flags out of this file.

### 9.4. Deployment workflow

```text
Run database migrations
          │
          ▼
Run network seed command
          │
          ├── Read JSON configuration
          ├── Validate network identities
          ├── Verify provider mappings
          ├── Insert missing networks
          ├── Insert missing native assets
          └── Insert verified provider mappings
          │
          ▼
Start application and workers
          │
          ▼
Run automated currency discovery
```

The seed command would populate the following tables from our existing architecture.

| Table | Seeded information |
|---|---|
| `networks` | Network identity and family |
| `assets` | Native currencies |
| `provider_networks` | Circle and BitGo network mappings |
| `provider_assets` | Verified native asset provider mappings |
| `coingecko_networks` | Platform and native currency IDs |
| `coingecko_assets` | Verified native currency listings |

### 9.5. Make seeding idempotent

This is particularly important because we should be able to run the seed command repeatedly.

| Scenario | Behavior |
|---|---|
| Network doesn't exist | Create it disabled |
| Network exists with identical configuration | Do nothing |
| New provider mapping | Register it disabled |
| Existing network identity conflicts | Report an error |
| Network removed from JSON | Preserve existing database records |
| Network previously disabled operationally | Keep it disabled |
| New currency discovered through CoinGecko | Process through currency discovery |

We should never silently overwrite an existing network identity or automatically reactivate a disabled payment route.

This is consistent with the immutable registry design in [ARCHITECTURE4.md](./ARCHITECTURE4.md#network-and-provider-registry).

### 9.6. Adding a new network later

Suppose we decide to support another EVM network using an existing adapter.

1. Add its definition to `mainnet.json`.
2. Review and commit the configuration.
3. Run the seed command during deployment.
4. Verify the network and payment capabilities.
5. Enable the network.
6. Allow currency discovery to populate its supported assets.

No database schema migration would be necessary unless the network introduced new data or processing requirements.

### 9.7. Separation of responsibilities

| Mechanism | Responsibility |
|---|---|
| **Migrations** | Database schema, constraints and structural reference data |
| **JSON configuration** | Supported networks and expected provider mappings |
| **Seed command** | Initial database population and subsequent additions |
| **Currency discovery worker** | Dynamic discovery of non-native currencies |
| **Database** | Runtime state, verified mappings and activation status |
| **Fixtures** | Automated testing and simulated environments |

**My preference is to explicitly configure networks and dynamically discover currencies.** Networks are few, relatively stable and require deliberate integration. Currencies are numerous and continuously changing. This distinction gives us a straightforward initialization process without requiring a deployment every time a new token becomes available.

## 10. Go Migrations and Stable Seed IDs

Define schema changes and seed data in **numbered Go files under `migrations/`**. Apply them in one ordered sequence and record each version once per database. This lets a migration create a table, the next populate it, and later migrations reference those rows. The Go code can execute parameterized SQL inside the migration transaction.

### 10.1. One migration history

```text
migrations/
    001_create_networks.go
    002_seed_networks.go
    003_create_assets.go
    004_seed_native_assets.go
    005_create_providers.go
    006_seed_providers.go
    007_create_provider_networks.go
    008_seed_provider_networks.go
```

In this example, `001_create_networks.go` creates and populates the network family definitions before creating `networks`. Every environment applies the same migration versions and schema. Only the seed rows vary by environment.

### 10.2. Select seed data in Go

The Go migration code reads [`NETWORK_ENV`](./ENVIRONMENTS.md#4-managing-configuration) directly from the process environment. Before applying pending migrations, validate the value against `APP_ENV` and the target database's deployment identity. Development uses `testnet` and production uses `mainnet`. Abort on a missing, unknown or mismatched value.

For example, the network and native asset migrations can use the same Go helper to select the Ethereum network UUID. The UUIDs below are illustrative.

```go
const (
    ethereumMainnetID = "f96b30dc-4a59-4d30-95e5-c4f96031965c"
    ethereumSepoliaID = "9609d9b1-3e2d-47b1-982d-8f79e35a763a"
)

func ethereumNetworkID() (string, error) {
    env, ok := os.LookupEnv("NETWORK_ENV")
    if !ok {
        return "", errors.New("NETWORK_ENV is required")
    }
    switch env {
    case "mainnet":
        return ethereumMainnetID, nil
    case "testnet":
        return ethereumSepoliaID, nil
    default:
        return "", fmt.Errorf("invalid NETWORK_ENV %q", env)
    }
}
```

Changing an environment variable does not rerun a completed migration. Keep each database bound to its original environment.

### 10.3. Assign fixed UUIDs to seeded records

Generate each seed UUID once when authoring the migration and commit it as a named Go constant. Supply it explicitly as the primary key on insert. A later migration can use that same constant as a foreign key without looking up the row by name or symbol.

For example, on mainnet the following two migrations create related rows.

| Migration | Row | Explicit primary key | Foreign key |
|---|---|---|---|
| `002_seed_networks.go` | Ethereum mainnet | `networks.id = ethereumMainnetID` | — |
| `004_seed_native_assets.go` | Native ETH on Ethereum | `assets.id = ethereumMainnetETHID` | `assets.network_id = ethereumMainnetID` |

The asset has its own fixed UUID, for example `const ethereumMainnetETHID = "f6bd4dec-b4f1-434c-9ec6-796253d2742c"`. A subsequent provider mapping can use `ethereumMainnetETHID` as its `asset_id`. Sepolia and its native asset each have distinct UUIDs.

Keep published constants and migration behavior stable. Give new records new IDs and make corrections in a later migration. The database default `gen_random_uuid()` remains available for records created at runtime, including dynamically discovered assets. Section 11 explains the roles of `identifier` and `caip2`.

### 10.4. Migration tradeoffs

| Drawback | Significance for us |
|---|---|
| Adding a network requires a new migration | Minimal. Networks change infrequently. |
| Correcting existing data requires another migration | Acceptable. Provides an audit trail. |
| Environment-specific data requires additional planning | Moderate. Mainnet and testnet registries must remain isolated. |
| Migrations run only once | Acceptable for initial reference data. |
| Rolling back a migration could remove referenced data | Avoid destructive rollbacks once assets are in use. |
| External API verification cannot reliably happen during migration | Perform verification separately before activation. |

### 10.5. What should be seeded through migrations?

| Data | Mechanism |
|---|---|
| Network families | Migration |
| Asset standards | Migration |
| Supported networks | Migration |
| Native currencies | Migration |
| Providers | Migration |
| Expected provider network mappings | Migration |
| Expected CoinGecko network mappings | Migration |
| Dynamically discovered currencies | Discovery worker |
| Current market prices | Pricing worker |
| Verified provider capabilities | Verification process |
| Operational activation flags | Operational management |
| API credentials | Environment secrets |

One adjustment to our existing schema would be necessary if we seed CoinGecko mappings before verification. The `coingecko_networks.verified_at` column currently requires a value. I would make it nullable until verification succeeds.

### 10.6. Adding a new network later

Suppose we decide to support another EVM network. We simply introduce a new migration.

```text
042_add_new_network.go
```

That migration creates the network, native currency and expected provider mappings. Verification and activation happen subsequently.

There is no need to modify previously applied migrations.

### 10.7. Revised recommendation

I would eliminate the JSON configuration files and dedicated seeding command from my previous proposal for the initial registry.

Our existing [ARCHITECTURE4.md](./ARCHITECTURE4.md#network-and-provider-registry) already follows this pattern for `network_families` and `asset_standards`. Extending it to networks and their mappings would be consistent.

**Use migrations for relatively static reference data, background workers for dynamic discovery, and explicit verification for operational activation.**

This gives us version control, automatic initialization, reproducible deployments, and fewer moving parts.

## 11. Distinguishing Internal Network Identifiers from CAIP-2 Identifiers

You're remembering correctly. We previously discussed adding an explicit `caip2` field. I inadvertently conflated the two fields in my recent SQL examples.

I checked the original [NETWORKS.md](./NETWORKS.md) and [ARCHITECTURE4.md](./ARCHITECTURE4.md#network-and-provider-registry). The original intention of `identifier` was to provide a stable, internal network identifier exposed through our APIs and messages.

The confusion arises because our original EVM identifiers already happen to be valid CAIP-2 identifiers.

| Network | Original `identifier` | `caip2` |
|---|---|---|
| Ethereum | `eip155:1` | `eip155:1` |
| Base | `eip155:8453` | `eip155:8453` |
| Solana | `solana:mainnet` | `solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp` |
| Bitcoin | `bitcoin:mainnet` | `bip122:000000000019d6689c085ae165831e93` |

### 11.1. Recommended schema

I would retain both fields, consistent with our earlier discussion.

```sql
CREATE TABLE networks (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    identifier      TEXT NOT NULL UNIQUE,
    caip2           TEXT NOT NULL UNIQUE,
    name            TEXT NOT NULL,
    family          TEXT NOT NULL REFERENCES network_families,
    environment     TEXT NOT NULL CHECK (
        environment IN ('mainnet', 'testnet')
    ),
    native_symbol   TEXT NOT NULL,
    enabled         BOOLEAN NOT NULL DEFAULT false
);
```

Each identifier has a distinct responsibility.

| Field | Purpose |
|---|---|
| `id` | Internal database primary key and foreign key references. Seed migrations supply a fixed UUID. |
| `identifier` | Stable application-specific identifier for APIs and messages |
| `caip2` | Standardized network identifier for interoperability and external provider mapping |

I would also explicitly add a `caip19` field to `assets`, as previously discussed.

**The existing architecture documents have yet to incorporate these two additional fields.** The SQL above illustrates the proposed schema. The numbered Go migrations in [section 10](#10-go-migrations-and-stable-seed-ids) define how to create and populate it.

## 12. Open Asset Registration and Automatic Mapping to Circle and CoinGecko

**The person registering an asset should only need to provide the network and the token's contract address.** Our platform should be responsible for discovering and verifying all other identifiers.

The common identifier connecting Circle and CoinGecko is the underlying blockchain network and token address.

There is, however, an important difference between how Circle and CoinGecko expose their identifiers.

### 12.1. Who provides each identifier?

| Information | Provided by |
|---|---|
| Network identifier | Platform operator through migrations |
| Circle blockchain identifier | Platform operator through migrations |
| CoinGecko platform identifier | Platform operator through migrations |
| Token contract address | User or automated discovery worker |
| Asset name | Blockchain |
| Asset symbol | Blockchain |
| Asset decimals | Blockchain |
| Internal asset UUID | Our database |
| Circle token UUID | Circle, where available |
| CoinGecko coin ID | CoinGecko API |
| Technical approval | Our verification workers |
| Economic eligibility | Our admission workers |

We have already discussed seeding network mappings through migrations in [section 10.5](#105-what-should-be-seeded-through-migrations).

Individual tokens can then be discovered dynamically.

### 12.2. How would a user register an asset?

Suppose someone wants to register USDC on Base.

Our [existing API specification](./ARCHITECTURE4.md#L818) already defines the following endpoint.

```http
POST /assets/discover
```

The signed request would contain these asset details.

```json
{
  "network": "eip155:8453",
  "token_address": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
}
```

The user doesn't need to know anything about Circle, CoinGecko, token decimals or our internal identifiers.

We return `202 Accepted` with a discovery ID while background workers process the request.

### 12.3. Resolve the network

Because we previously registered Base, we already have the following information.

| Property | Value |
|---|---|
| Internal network identifier | `eip155:8453` |
| Network family | `evm` |
| Circle blockchain identifier | `BASE` |
| CoinGecko platform identifier | `base` |
| Native currency | ETH |

We retrieve these values from `networks`, `provider_networks` and `coingecko_networks`.

### 12.4. Resolve the asset through the blockchain

Our verification worker queries the token contract through the network's RPC provider.

For an ERC-20 token, it retrieves the following information.

- `name()`
- `symbol()`
- `decimals()`
- `totalSupply()`
- Deployed contract bytecode
- Proxy implementation, where applicable

For our example, we obtain the following information.

| Property | Value |
|---|---|
| Name | USD Coin |
| Symbol | USDC |
| Decimals | 6 |
| Standard | ERC-20 |

We can now create a disabled record in `assets`, assigning our own UUID once the identity and precision have been verified.

### 12.5. Resolve the CoinGecko identifier

CoinGecko makes this relatively straightforward.

We can use its [Coin Data by Token Address API](https://docs.coingecko.com/reference/coins-contract-address).

```http
GET /coins/base/contract/0x833589fcd6edb6e08f4c7c32d4f71b54bda02913
```

Alternatively, and preferably for bulk discovery, we can periodically retrieve its [complete active currency catalog](https://docs.coingecko.com/reference/coins-list).

```http
GET /coins/list?include_platform=true
```

CoinGecko provides a mapping similar to the following, abbreviated from its [published USDC example](https://www.coingecko.com/learn/arc-chain-price-market-data-api-guide).

```json
{
  "id": "usd-coin",
  "symbol": "usdc",
  "name": "USDC",
  "platforms": {
    "ethereum": "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48",
    "base": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
  }
}
```

We match the platform and contract address and store the result in `coingecko_assets`.

| Column | Value |
|---|---|
| `asset_id` | Our asset UUID |
| `coin_id` | `usd-coin` |
| `listing_status` | `listed` |
| `mapping_version` | `1` |

This process can be fully automated for unambiguous catalog matches.

### 12.6. Resolve the Circle identifier

This is where things get interesting.

Circle publishes a [token ID reference](https://developers.circle.com/wallets/tokens) for native currencies, USDC and EURC.

For our example, Circle provides the following information.

| Property | Value |
|---|---|
| Blockchain | `BASE` |
| Token ID | `aa7bb533-aeb8-535c-bd65-354aed91ea3d` |
| Token address | `0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913` |

However, I couldn't find a documented Circle Wallets endpoint that accepts an arbitrary blockchain and contract address and returns its token UUID directly.

Circle documents obtaining other token IDs through wallet balances and transaction responses.

#### Do we actually need the Circle token UUID?

**We don't necessarily need it to initiate a transfer.**

Circle's [Create a transfer transaction API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-transfer) supports two ways of specifying the token.

**Option A — Circle token UUID**

```json
{
  "tokenId": "aa7bb533-aeb8-535c-bd65-354aed91ea3d"
}
```

**Option B — Blockchain and token address**

```json
{
  "blockchain": "BASE",
  "tokenAddress": "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
}
```

These are alternative token identification fields within a transfer request.

This means we can potentially support arbitrary ERC-20 assets without knowing their Circle UUID in advance, subject to verifying Circle's capabilities for the particular token and payment route.

When Circle subsequently returns token information through its [wallet balance API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/list-wallet-balance), we can verify the network, address and decimals and retain its UUID.

### 12.7. A small adjustment to our existing schema

Our [`provider_assets`](./ARCHITECTURE4.md#L1701) table already makes `provider_token_id` nullable.

```sql
provider_token_id text,
```

This is convenient for open asset registration.

However, our [current immutability trigger](./ARCHITECTURE4.md#L1771) prevents us from updating that field after insertion.

I would modify the trigger to permit a verified, one-time assignment.

| Previous value | New value | Allowed |
|---|---|:---:|
| `NULL` | Verified Circle UUID | Yes |
| Existing UUID | Different UUID | No |
| Existing UUID | `NULL` | No |

A conflicting identifier should trigger investigation.

We should also verify that every required Circle operation works without a token UUID before enabling such a route. Any operation that requires an unavailable UUID would keep that route disabled.

### 12.8. Complete registration workflow

```text
User submits network and token address
                  │
                  ▼
         asset_discoveries
                  │
                  ▼
      Resolve registered network
                  │
                  ▼
      Verify blockchain identity
                  │
                  ▼
         Create asset UUID
                  │
          ┌───────┴────────┐
          ▼                ▼
   Circle adapter     CoinGecko API
          │                │
          ▼                ▼
   provider_assets   coingecko_assets
          │                │
          └───────┬────────┘
                  ▼
       Technical verification
                  │
                  ▼
        Economic assessment
                  │
                  ▼
       Approval where required
                  │
                  ▼
      Publish eligible amounts
```

A failed or ambiguous check leaves the asset unavailable for new agreements. An unlisted asset can remain registered for observation under our current listing policy.

### 12.9. Do we even need users to register assets?

We could support both approaches simultaneously.

| Discovery method | Mechanism |
|---|---|
| Automatic discovery | Periodically retrieve CoinGecko's active catalog and identify tokens deployed on supported networks |
| User-initiated discovery | Accept a signed network and token address |
| Operator-initiated discovery | Register specific assets through administrative tooling |
| Provider discovery | Identify previously unknown assets through verified provider responses |

All four methods should ultimately use the same verification and admission process.

Our existing [ARCHITECTURE4.md](./ARCHITECTURE4.md#L228) already anticipates automated catalog discovery alongside signed user requests.

### 12.10. My recommendation

I would adopt the following division of responsibility.

- **Networks** — Registered through SQL migrations with verified external provider mappings.
- **Native currencies** — Registered alongside their respective networks.
- **Contract-based currencies** — Discovered dynamically through CoinGecko and open user registration.
- **Circle token UUIDs** — Optional provider metadata wherever the required APIs support address-based operation.
- **CoinGecko coin IDs** — Automatically resolved through the platform and token address.
- **Technical and economic approval** — Independently enforced by our platform.

**Open asset registration should require no knowledge of our external service providers.** Anyone should be able to propose an asset using its network and on-chain address, while our platform retains responsibility for establishing its identity, compatibility and economic eligibility.
