# Provider-agnostic payment architecture for 1F91D

Yes. **I think a provider-agnostic architecture is the right direction for 1F91D**, particularly because we ultimately want to support multiple cryptocurrencies and blockchain networks.

I would take your proposed architecture one step further by separating three independent concepts.

- **Network** — Where the transaction occurs.
- **Asset** — What is being transferred.
- **Provider** — How 1F91D interacts with the network.

Ethereum exists independently of Circle. USDC on Ethereum also exists independently of Circle's wallet infrastructure. We should reflect that distinction in our database.

## 1. Recommended architecture

```text
                        1F91D
                          │
        ┌─────────────────┴─────────────────┐
        │          Business Logic           │
        │                                   │
        │  Proposals       Endorsements     │
        │  Lobbies         Matches          │
        │  Rounds          Authorizations   │
        │  Judgments       Accounting       │
        └─────────────────┬─────────────────┘
                          │
                  Payment Service
                          │
          ┌───────────────┴───────────────┐
          │                               │
    Network Adapters                Provider Adapters
          │                               │
          ├── EVM                         ├── Circle
          ├── Solana                      ├── BitGo
          ├── Aptos                       ├── Fireblocks
          └── Bitcoin                     └── Other providers
```

The network adapter understands the blockchain's technical characteristics. The provider adapter understands the provider's API.

For example, if we switch from Circle to Fireblocks for Ethereum, Ethereum's transaction model, address validation, token contracts and payment verification rules remain the same.

Only the provider integration needs to change, assuming the replacement supports the required operations.

## 2. Which networks could we support through Circle?

I checked Circle's current documentation for developer-controlled wallets. Your list of nine EVM networks is correct.

| Network | Family | Circle identifier | Native currency | Managed transfers |
|---|---|---|---|---|
| Ethereum | EVM | `ETH` | ETH | Yes |
| Polygon PoS | EVM | `MATIC` | POL | Yes |
| Base | EVM | `BASE` | ETH | Yes |
| Avalanche | EVM | `AVAX` | AVAX | Yes |
| Optimism | EVM | `OP` | ETH | Yes |
| Monad | EVM | `MONAD` | MON | Yes |
| Unichain | EVM | `UNI` | ETH | Yes |
| Arbitrum | EVM | `ARB` | ETH | Yes |
| Arc | EVM | `ARC` | USDC | Yes |
| Solana | Solana | `SOL` | SOL | Yes |
| Aptos | Aptos | `APTOS` | APT | Yes |
| NEAR | NEAR | `NEAR` | NEAR | No |
| Other EVM networks | EVM | `EVM` | Varies | No |
| Bitcoin | Bitcoin | — | BTC | Unsupported |

Circle handles transaction broadcasting, indexing and balance retrieval on its fully supported networks.

NEAR and other EVM networks have signing-only limitations that require additional infrastructure on our end.

**That gives us 11 networks to target with Circle alone.**

Sources include [Circle supported blockchains](https://developers.circle.com/wallets/supported-blockchains), [Circle Wallets infrastructure](https://developers.circle.com/wallets) and [native token identifiers](https://developers.circle.com/wallets/tokens).

## 3. Provider-agnostic database schema

I would introduce the following tables.

```text
networks
    │
    ├── assets
    │
    └── provider_networks ─── providers
              │
              └── provider_assets
                        │
                        └── round_wallets
```

### `networks`

This table describes networks independently of any provider.

```sql
CREATE TABLE networks (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    identifier      text NOT NULL UNIQUE,
    name            text NOT NULL,
    family          text NOT NULL,
    environment     text NOT NULL CHECK (
        environment IN ('mainnet', 'testnet')
    ),
    native_symbol   text NOT NULL,
    enabled         boolean NOT NULL DEFAULT false
);
```

Example records:

| Identifier | Name | Family | Native symbol |
|---|---|---|---|
| `eip155:1` | Ethereum | evm | ETH |
| `eip155:137` | Polygon | evm | POL |
| `eip155:8453` | Base | evm | ETH |
| `eip155:42161` | Arbitrum | evm | ETH |
| `solana:mainnet` | Solana | solana | SOL |
| `aptos:mainnet` | Aptos | aptos | APT |
| `bitcoin:mainnet` | Bitcoin | bitcoin | BTC |

The non-EVM identifiers above are illustrative internal registry keys.

Notice that there is no `circle_identifier` or provider-specific capability in this table.

### `assets`

Each asset belongs to a particular network.

```sql
CREATE TABLE assets (
    id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    network_id         uuid NOT NULL REFERENCES networks,
    symbol             text NOT NULL,
    name               text NOT NULL,
    asset_type         text NOT NULL CHECK (
        asset_type IN (
            'native',
            'erc20',
            'spl_token',
            'aptos_fungible_asset'
        )
    ),
    token_address      text,
    decimals           smallint NOT NULL
                       CHECK (decimals BETWEEN 0 AND 77),
    enabled            boolean NOT NULL DEFAULT false,

    CHECK (
        (asset_type = 'native') =
        (token_address IS NULL)
    ),

    UNIQUE NULLS NOT DISTINCT (
        network_id, token_address
    ),

    UNIQUE (id, network_id)
);
```

Example records, using abbreviated identifiers:

| ID | Symbol | Network | Type | Decimals |
|---|---|---|---|---:|
| A1 | ETH | Ethereum | native | 18 |
| A2 | USDC | Ethereum | erc20 | 6 |
| A3 | USDC | Base | erc20 | 6 |
| A4 | USDC | Polygon | erc20 | 6 |
| A5 | POL | Polygon | native | 18 |
| A6 | SOL | Solana | native | 9 |
| A7 | USDC | Solana | spl_token | 6 |
| A8 | APT | Aptos | native | 8 |
| A9 | USDC | Aptos | aptos_fungible_asset | 6 |
| A10 | BTC | Bitcoin | native | 8 |

I'd rename our existing `contract_address` field to `token_address` so it can accommodate contract addresses, Solana mint addresses and Aptos asset metadata addresses.

### `providers`

```sql
CREATE TABLE providers (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name        text NOT NULL UNIQUE,
    adapter     text NOT NULL,
    enabled     boolean NOT NULL DEFAULT false
);
```

| Name | Adapter | Enabled |
|---|---|---|
| Circle | `circle` | Yes |
| BitGo | `bitgo` | No |
| Fireblocks | `fireblocks` | No |

The adapter identifies the corresponding implementation in our Go service.

API credentials would reside in dedicated secret storage.

### `provider_networks`

This is where I would move most of the capabilities from your proposed `networks` table.

```sql
CREATE TABLE provider_networks (
    id                         uuid PRIMARY KEY
                               DEFAULT gen_random_uuid(),

    provider_id                uuid NOT NULL REFERENCES providers,
    network_id                 uuid NOT NULL REFERENCES networks,

    provider_identifier        text NOT NULL,
    account_type               text NOT NULL,

    supports_wallet_creation   boolean NOT NULL DEFAULT false,
    supports_transfers         boolean NOT NULL DEFAULT false,
    supports_broadcasting      boolean NOT NULL DEFAULT false,
    supports_monitoring        boolean NOT NULL DEFAULT false,
    supports_balance_queries   boolean NOT NULL DEFAULT false,
    supports_acceleration      boolean NOT NULL DEFAULT false,
    supports_cancellation      boolean NOT NULL DEFAULT false,
    supports_typed_signing     boolean NOT NULL DEFAULT false,

    enabled                    boolean NOT NULL DEFAULT false,

    UNIQUE (provider_id, network_id, account_type),
    UNIQUE (id, network_id)
);
```

Example configuration:

| Provider | Network | Provider identifier | Transfers | Broadcasting |
|---|---|---|---|---|
| Circle | Ethereum | `ETH` | Yes | Yes |
| Circle | Polygon | `MATIC` | Yes | Yes |
| Circle | Base | `BASE` | Yes | Yes |
| Circle | Solana | `SOL` | Yes | Yes |
| Circle | Aptos | `APTOS` | Yes | Yes |
| Circle | NEAR | `NEAR` | No | No |

This distinction is important because two providers can offer different capabilities for the same blockchain.

For example, Circle currently doesn't support accelerating or cancelling Arbitrum transactions. Another provider might support those operations.

[Circle blockchain-specific limitations](https://developers.circle.com/wallets/supported-blockchains)

### `provider_assets`

Providers may also support different assets on the same network and use their own identifiers for those assets.

```sql
CREATE TABLE provider_assets (
    id                    uuid PRIMARY KEY
                          DEFAULT gen_random_uuid(),

    provider_network_id   uuid NOT NULL,
    network_id            uuid NOT NULL,
    asset_id              uuid NOT NULL,

    provider_token_id     text,

    supports_deposits     boolean NOT NULL DEFAULT false,
    supports_withdrawals  boolean NOT NULL DEFAULT false,

    priority              integer NOT NULL DEFAULT 100,
    enabled               boolean NOT NULL DEFAULT false,

    FOREIGN KEY (provider_network_id, network_id)
        REFERENCES provider_networks (id, network_id),

    FOREIGN KEY (asset_id, network_id)
        REFERENCES assets (id, network_id),

    UNIQUE (provider_network_id, asset_id),
    UNIQUE (id, asset_id)
);
```

Circle, for example, assigns UUIDs to tokens. Other providers can use entirely different identifiers.

[Circle token IDs](https://developers.circle.com/wallets/tokens)

The `priority` field allows us to express a preferred provider for each asset.

| Asset | Network | Provider | Priority |
|---|---|---|---:|
| USDC | Ethereum | Circle | 1 |
| USDC | Ethereum | Fireblocks | 2 |
| USDC | Ethereum | BitGo | 3 |
| USDC | Solana | Circle | 1 |
| BTC | Bitcoin | BitGo | 1 |
| BTC | Bitcoin | Fireblocks | 2 |

These are illustrative routing preferences, subject to verifying each provider's supported assets and account capabilities.

## 4. How would provider selection work?

Consider the following round.

```text
Round 501
Asset: USDC
Network: Ethereum
Contribution: 50 USDC per contributor
```

During `PROVISIONING`, our service would find a compatible provider.

```sql
SELECT
    pa.id,
    p.adapter,
    pn.provider_identifier,
    pa.provider_token_id
FROM provider_assets pa
JOIN provider_networks pn
    ON pn.id = pa.provider_network_id
JOIN providers p
    ON p.id = pn.provider_id
JOIN assets a
    ON a.id = pa.asset_id
JOIN networks n
    ON n.id = a.network_id
WHERE pa.asset_id = $1
  AND n.enabled
  AND a.enabled
  AND p.enabled
  AND pn.enabled
  AND pa.enabled
  AND pn.supports_wallet_creation
  AND pn.supports_transfers
  AND pn.supports_broadcasting
  AND pn.supports_monitoring
  AND pn.supports_balance_queries
  AND pa.supports_deposits
  AND pa.supports_withdrawals
ORDER BY pa.priority, pa.id
LIMIT 1;
```

This automatically excludes signing-only integrations such as NEAR.

The service would additionally verify that the selected integration supports the round's wallet layout, fee policy, deposit verification and refund requirements.

## 5. Should `round_wallets` know about the provider?

**Yes. This is the one distinction I would make regarding complete provider independence.**

The financial agreement should be provider-agnostic. The operational records must retain information about which provider created and controls access to the wallet.

I would replace the existing `provider` text field in `round_wallets` with a reference to `provider_assets`.

```sql
CREATE TABLE round_wallets (
    round_id             uuid PRIMARY KEY,
    asset_id             uuid NOT NULL,
    provider_asset_id    uuid NOT NULL,
    provider_ref         text,

    -- Existing provisioning and retry fields omitted.

    FOREIGN KEY (round_id, asset_id)
        REFERENCES rounds (id, asset_id),

    FOREIGN KEY (provider_asset_id, asset_id)
        REFERENCES provider_assets (id, asset_id),

    UNIQUE (provider_asset_id, provider_ref)
);
```

This is a simplified excerpt. We would retain the existing state management, leases, reconciliation logic and address constraints from `LOBBY3.md`, adapting them to the new network registry.

The provider selection would be frozen before making the first wallet creation request.

## 6. Can we switch providers whenever we want?

For **new rounds**, yes.

For existing rounds, there are important limitations.

Suppose we initially use Circle.

| Round | Asset | Provider | State |
|---|---|---|---|
| 501 | USDC on Ethereum | Circle | FUNDED |
| 502 | USDC on Ethereum | Circle | COLLECTING |
| 503 | USDC on Ethereum | Circle | AUTHORIZING |

We subsequently decide to switch to Fireblocks.

| Round | Asset | Provider | State |
|---|---|---|---|
| 501 | USDC on Ethereum | Circle | FUNDED |
| 502 | USDC on Ethereum | Circle | COLLECTING |
| 503 | USDC on Ethereum | Circle | AUTHORIZING |
| 504 | USDC on Ethereum | Fireblocks | PROVISIONING |
| 505 | USDC on Ethereum | Fireblocks | PROVISIONING |

Existing rounds continue using Circle until settlement. New rounds use Fireblocks.

There are three reasons for this.

- The contributors may have already signed the round's receiving address.
- Funds may already reside in the provisioned wallet.
- The replacement provider may have no ability to sign transactions from the original wallet.

Circle's developer-controlled wallets use managed key infrastructure. We cannot assume that an existing wallet is transferable to another provider. [Circle wallet infrastructure](https://developers.circle.com/wallets)

An ambiguous wallet creation or payment request must also be reconciled with its original provider before any replacement operation is considered.

Our `enabled` configuration should consequently govern eligibility for **new business**. Existing financial obligations must remain serviceable.

## 7. How would I implement this in Go?

I would split the current `Blockchain` interface in `LOBBY3.md` into two interfaces.

### Network adapter

```go
type NetworkAdapter interface {
    ValidateAddress(
        asset Asset,
        address string,
    ) error

    VerifySource(
        ctx context.Context,
        proof SourceProof,
    ) error

    VerifyDeposit(
        ctx context.Context,
        payment PaymentInstruction,
        evidence TransferEvidence,
    ) error

    VerifyPayout(
        ctx context.Context,
        payout Payout,
        evidence TransferEvidence,
    ) error

    IsFinalized(
        ctx context.Context,
        evidence TransferEvidence,
    ) (bool, error)
}
```

### Provider adapter

```go
type ProviderAdapter interface {
    CreateWallet(
        ctx context.Context,
        request WalletRequest,
    ) (Wallet, error)

    CreateReceivingAddress(
        ctx context.Context,
        request AddressRequest,
    ) (Address, error)

    GetBalance(
        ctx context.Context,
        wallet Wallet,
        asset Asset,
    ) (Balance, error)

    ListTransfers(
        ctx context.Context,
        request TransferRequest,
    ) (TransferBatch, error)

    SubmitPayment(
        ctx context.Context,
        request PaymentRequest,
    ) (Operation, error)

    GetOperation(
        ctx context.Context,
        operationID string,
    ) (Operation, error)
}
```

The resulting directory structure could look like this.

```text
internal/
├── lobby/
├── match/
├── round/
├── proposal/
├── authorization/
├── judgment/
│
└── payment/
    ├── service.go
    ├── routing.go
    ├── accounting.go
    │
    ├── networks/
    │   ├── adapter.go
    │   ├── evm/
    │   ├── solana/
    │   ├── aptos/
    │   └── bitcoin/
    │
    └── providers/
        ├── adapter.go
        ├── circle/
        ├── bitgo/
        └── fireblocks/
```

The Circle adapter can internally contain network-specific implementations where its API requires them.

We should also allow an independent blockchain data provider to supply verification evidence if the wallet provider's transaction history doesn't expose everything required by our validation rules.

## 8. Can we support all the coins available through Circle?

I would design the architecture to accommodate all **fungible** assets supported by Circle.

Circle currently supports the following token standards.

| Network family | Supported fungible assets |
|---|---|
| EVM | Native currencies and ERC-20 tokens |
| Solana | SOL and SPL tokens |
| Aptos | APT and Fungible Assets |

Circle also supports EVM NFTs, which I would exclude from our funding model.

[Circle supported token standards](https://developers.circle.com/wallets/supported-blockchains)

We could initially populate our asset registry with the following.

| Network | Native currency | USDC | EURC |
|---|---|---|---|
| Ethereum | ETH | Yes | Yes |
| Polygon | POL | Yes | — |
| Base | ETH | Yes | Yes |
| Avalanche | AVAX | Yes | Yes |
| Optimism | ETH | Yes | — |
| Monad | MON | Yes | — |
| Unichain | ETH | Yes | — |
| Arbitrum | ETH | Yes | — |
| Arc | USDC | Yes | — |
| Solana | SOL | Yes | Yes |
| Aptos | APT | Yes | — |

These are the mainnet assets explicitly listed in Circle's [token ID reference](https://developers.circle.com/wallets/tokens). Additional supported fungible tokens could be registered independently.

That gives us **25 distinct network-specific assets** to start with, accounting for Arc's native USDC overlap.

There are a few technical considerations.

### Arc

Arc uses USDC as its native gas currency. Its native USDC interface uses 18 decimals, while its ERC-20 interface uses six decimals. Both access the same underlying balance.

We must avoid counting that balance twice. I would initially use the ERC-20 interface for round accounting and handle native gas separately with explicit precision conversion. [Arc integration documentation](https://docs.arc.io/integrate)

### Solana

Circle requires Associated Token Accounts (ATAs) for SPL token transfers. Provisioning and payout validation must account for their existence and potential creation costs.

### Aptos

Circle supports native currency and Fungible Asset transfers, with limitations around secondary asset storage and contract execution.

### Other tokens

I would require explicit asset approval before enabling a token for matchmaking.

Tokens with transfer taxes, rebasing balances or unusual transfer behavior can violate our existing requirement that contributors deposit an exact amount and winners receive an exact award.

Supporting a token standard technically doesn't guarantee compatibility with our financial rules.

## 9. What changes would be necessary in LOBBY3.md?

The majority of our existing architecture survives.

| Component | Required changes |
|---|---|
| Proposals | Minimal |
| Proposal targets | Retain asset references |
| Lobbies | None beyond asset eligibility |
| Matchmaking | None |
| Endorsements | None |
| Rounds | Retain one asset per round |
| Authorizations | Generalize network-specific payment instructions |
| Judgments | None |
| Networks | Introduce network registry |
| Assets | Generalize token types and network references |
| Providers | Introduce provider configuration |
| Wallet provisioning | Introduce provider selection |
| Receiving addresses | Generalize address allocation policies |
| Transfer evidence | Support additional transaction identifier formats |
| Deposit validation | Delegate network-specific verification |
| Payout validation | Delegate network-specific verification |
| Refunds | Delegate network-specific execution |
| Proposal progress | Remain independent of provider |

For example, the current `hash32` type used for transaction identifiers would need to be generalized because Solana uses a 64-byte transaction signature as its transaction identifier. [Solana transaction structure](https://solana.com/docs/core/transactions/transaction-structure)

I'd also retain the proposed `asset_groups` abstraction from [SOLANA.md](SOLANA.md) for optionally aggregating proposal progress across equivalent assets.

## 10. Is the additional abstraction worth it?

Absolutely, particularly because we're already planning to support multiple blockchain families.

| Benefit | Practical consequence |
|---|---|
| Provider independence | Switch providers for new rounds through configuration |
| Pricing flexibility | Select a more economical provider |
| Network expansion | Add networks without redesigning the business schema |
| Asset expansion | Register compatible tokens without changing business logic |
| Provider redundancy | Route new rounds away from unavailable providers |
| Bitcoin support | Introduce BitGo independently of Circle |
| Testing | Implement a local simulated provider |
| Historical integrity | Preserve the provider originally responsible for each operation |

The cost is additional configuration, adapter implementations and integration testing. I think the benefits justify that complexity.

## 11. Recommended implementation order

| Phase | Implementation | Coverage |
|---|---|---|
| 1 | Provider-agnostic database schema | All planned network families |
| 2 | Circle provider and EVM network adapter | Nine EVM networks |
| 3 | Solana network adapter | Solana |
| 4 | Aptos network adapter | Aptos |
| 5 | BitGo provider and Bitcoin network adapter | Bitcoin |
| 6 | Additional provider integrations | Redundancy and pricing flexibility |

I would initially develop and test on Base Sepolia with USDC, progressively enabling each asset and network after testing deposits, payouts, refunds, fee funding and reconciliation.

**My recommendation is to make the network and asset part of the financial agreement, while making the provider an internal operational decision.**

Alice and Bob should care that they are participating in a round denominated in USDC on Ethereum, depositing into an agreed address, under agreed terms. Whether 1F91D happens to use Circle, BitGo or Fireblocks to administer that wallet should have no effect on their financial agreement.
