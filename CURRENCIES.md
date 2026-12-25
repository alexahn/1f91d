Yes. I think the **overall architecture is flexible enough to support multiple currencies, but the current database schema is too tightly coupled to USDC and Ethereum.**

I'd make a few architectural changes now, even if we initially support only USDC.

## 1. What already works across currencies?

Most of our architecture in [LOBBY2.md](LOBBY2.md) is independent of the currency being used.

| Component | Currency-independent? |
|---|---|
| Proposals | Mostly |
| Lobbies | Yes |
| Matches | Yes |
| Endorsements | Yes |
| Authorization workflow | Yes |
| Round lifecycle | Yes |
| Judging | Yes |
| Departure logic | Yes |
| Race condition handling | Yes |
| Wallet provisioning | No |
| Deposit verification | No |
| Payment execution | No |
| Signature verification | No |
| Funding progress | Needs modification |

The fundamental business model remains unchanged.

```text
Lobby
  │
Match
  │
Round
  │
  ├── USDC
  ├── ETH
  ├── BTC
  └── Future currencies
```

## 2. What is currently preventing this?

### A. Hardcoded blockchain and token

Our current `rulesets` table explicitly restricts the network and token.

```sql
chain_id bigint NOT NULL CHECK (chain_id = 11155111),

token wallet_address NOT NULL CHECK
    (token = '0x1c7d4b196cb0c7b01d743fbc6116a902379c7238')
```

I'd replace these with an `asset_id` referencing a supported assets table.

```sql
CREATE TABLE assets (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    symbol            text NOT NULL,
    network           text NOT NULL,
    asset_type        text NOT NULL,
    contract_address  text,
    decimals          smallint NOT NULL,
    enabled           boolean NOT NULL DEFAULT false
);
```

Example records:

| Symbol | Network | Asset type | Decimals |
|---|---|---|---:|
| USDC | Ethereum | ERC-20 | 6 |
| USDC | Base | ERC-20 | 6 |
| ETH | Ethereum | Native | 18 |
| BTC | Bitcoin | Native | 8 |

This also allows us to support the same currency on multiple networks.

### B. Amount representation

We already use integer base units, which is a good decision. However, `bigint` becomes problematic with Ethereum.

| Currency | Smallest unit | Units per currency |
|---|---|---:|
| USDC | Micro-USDC | 1,000,000 |
| BTC | Satoshi | 100,000,000 |
| ETH | Wei | 1,000,000,000,000,000,000 |

A PostgreSQL `bigint` can represent only approximately **9.22 ETH** when denominated in wei. [PostgreSQL numeric types](https://www.postgresql.org/docs/current/datatype-numeric.html) · [Ethereum denominations](https://ethereum.org/en/developers/docs/intro-to-ether/)

I'd introduce a common amount type.

```sql
CREATE DOMAIN asset_amount AS numeric(78, 0)
    CHECK (VALUE >= 0);
```

We already use this precision for `finalized_transfers`. I'd extend it to contributions, targets, awards, fees and refunds.

### C. Wallet addresses

Our current schema assumes every wallet has an Ethereum-compatible address.

```sql
CREATE DOMAIN wallet_address AS text
    CHECK (VALUE ~ '^0x[0-9a-f]{40}$');
```

Bitcoin addresses have different formats.

I'd move address validation into the service's blockchain-specific implementation and store addresses as text associated with their network.

### D. Transfer identification

Currently, we identify transfers using:

```sql
UNIQUE (chain_id, tx_hash, log_index)
```

That works for ERC-20 transfer events.

Different blockchain assets require different identification methods.

| Asset | Transfer identifier |
|---|---|
| USDC | Transaction hash + event log index |
| Native ETH, direct transfers | Transaction hash |
| BTC | Transaction ID + output index (`vout`) |

Bitcoin transactions can contain multiple inputs and outputs, which also complicates our assumption that a transfer has exactly one sender. [Bitcoin transaction documentation](https://developer.bitcoin.org/devguide/transactions.html) · [Ethereum transactions](https://ethereum.org/en/developers/docs/transactions/)

I'd generalize the transfer identifier and let each blockchain implementation determine how to construct it.

## 3. Bitcoin introduces an interesting architectural difference

Currently, we assume Alice's wallet serves all the following purposes.

- Authentication
- Signing endorsements
- Signing authorizations
- Sending contributions
- Receiving awards
- Receiving refunds

Bitcoin makes this assumption less practical.

I'd consider separating contributor identity from payment destinations.

```text
Contributor
├── Signing identity
├── Contribution wallet
├── Award address
└── Refund address
```

For Bitcoin, we could also provision a distinct deposit address for each seat under the round wallet.

```text
             Round Wallet
             /          \\
    Deposit Address A   Deposit Address B
            ▲                  ▲
            │                  │
          Alice               Bob
```

This allows us to attribute deposits without relying on identifying a unique sender from a Bitcoin transaction. Refund destinations would be explicitly included in the signed agreement. [Bitcoin payment processing](https://developer.bitcoin.org/devguide/payment_processing.html)

## 4. How I would structure the Go service

I'd introduce a blockchain interface.

```go
type Blockchain interface {
    ProvisionWallet(ctx context.Context, round Round) (Wallet, error)

    ValidateAddress(address string) error

    GetTransfers(ctx context.Context, wallet Wallet) ([]Transfer, error)

    VerifyTransfer(ctx context.Context, transfer Transfer) error

    SendPayment(ctx context.Context, payment Payment) (string, error)

    GetPaymentStatus(ctx context.Context, id string) (Status, error)
}
```

Then implement it separately for each supported blockchain.

```text
1F91D Service
│
├── Lobby Manager
├── Match Manager
├── Round Manager
├── Authorization Manager
├── Settlement Manager
│
└── Blockchain Interface
    │
    ├── Ethereum
    │   ├── Native ETH
    │   └── ERC-20 (USDC)
    │
    ├── Base
    │   └── ERC-20 (USDC)
    │
    └── Bitcoin
        └── Native BTC
```

Each implementation would handle its own wallet provider, transaction fees, confirmation requirements, transfer discovery and payment execution.

The round manager would continue using the same lifecycle regardless of the underlying currency.

## 5. Should contributors be able to use different currencies in the same round?

I'd initially enforce **one asset per round**.

| Round | Alice | Bob | Allowed |
|---|---:|---:|---|
| 101 | 2.50 USDC | 2.50 USDC | Yes |
| 102 | 0.01 ETH | 0.01 ETH | Yes |
| 103 | 0.001 BTC | 0.001 BTC | Yes |
| 104 | 2.50 USDC | 0.001 ETH | No |

Supporting mixed currencies within a round introduces exchange rates, price volatility, conversion fees and more complicated refund policies.

The matchmaking API could simply expose an asset filter.

```http
GET /lobbies?asset=BTC
GET /lobbies?asset=ETH
GET /lobbies?asset=USDC&network=ethereum
```

## 6. What about proposals funded through multiple currencies?

This is potentially the more interesting design problem.

Suppose Alice's proposal receives the following awards.

| Round | Award |
|---|---:|
| 101 | 4.85 USDC |
| 102 | 0.02 ETH |
| 103 | 0.001 BTC |

Our current `proposal_progress` view would incorrectly sum these amounts together.

I'd initially track funding progress separately by asset.

```text
Proposal P1
├── USDC received: 4.85
├── ETH received:  0.02
└── BTC received:  0.001
```

If we eventually want a unified USD-denominated funding target, we could record exchange rates at the time each award settles.

## 7. My recommendation

I'd make the following changes before implementing the service.

- Introduce a supported `assets` table.
- Associate each ruleset with an asset.
- Use `numeric(78, 0)` for monetary amounts.
- Remove Ethereum-specific address constraints.
- Separate signing identities from payment addresses.
- Introduce a blockchain interface in Go.
- Make transfer identification blockchain-specific.
- Track proposal funding by asset.
- Require both contributors to use the same asset and network.

**I would still launch the prototype with USDC alone.** However, I'd design the database and service interfaces to accommodate other currencies from the beginning.

Adding native ETH afterward should be relatively straightforward. Bitcoin would require more substantial work because of its different transaction model, but it shouldn't require redesigning the lobby, matchmaking or round architecture.
