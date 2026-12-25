# 1F91D wallet providers

[Wallet APIs](#bitcoin-and-ethereum-wallet-apis) · [Pricing comparison](#provider-pricing-and-round-economics) · [BitGo self-custody](#bitgo-self-custody-for-bitcoin-rounds) · [BitGo costs and limits](#bitgo-free-self-custody-costs-and-limits)

## Bitcoin and Ethereum wallet APIs

Yes. In fact, there are providers that support **both Bitcoin and Ethereum through a single API**, and one of them closely matches the architecture we designed in [LOBBY3.md](LOBBY3.md).

I'd consider three providers.

| Provider | Bitcoin | Ethereum | USDC | Multiple BTC receiving addresses |
|---|---|---|---|---|
| [Fireblocks](https://developers.fireblocks.com/reference/create-vault-wallet) | Yes | Yes | Yes | Yes |
| [BitGo](https://developers.bitgo.com/docs/wallets-create-addresses) | Yes | Yes | Yes | Yes |
| [Circle](https://developers.circle.com/wallets/supported-blockchains) | No | Yes | Yes | N/A |

### 1. Fireblocks — Closest match to our architecture

Fireblocks has three relevant concepts.

- **Vault account** — A container for wallets.
- **Vault wallet** — A wallet for a particular asset within a vault account.
- **Deposit address** — A receiving address belonging to a wallet.

Their [wallet documentation](https://developers.fireblocks.com/reference/create-vault-wallet) explicitly describes the distinction we discussed between Bitcoin and Ethereum. Bitcoin wallets support multiple deposit addresses, while standard Ethereum vault wallets have one deposit address.

#### Creating a Bitcoin round

**Step 1. Create a vault account.**

```http
POST /v1/vault/accounts
```

```json
{
  "name": "1F91D-Round-501"
}
```

[Create vault account API](https://developers.fireblocks.com/api-reference/vaults/create-a-new-vault-account)

**Step 2. Create a Bitcoin wallet.**

```http
POST /v1/vault/accounts/{vaultAccountId}/BTC
```

This returns a wallet with its first receiving address, which we assign to Alice.

[Create vault wallet API](https://developers.fireblocks.com/api-reference/vaults/create-a-new-vault-wallet)

**Step 3. Create a second receiving address.**

```http
POST /v1/vault/accounts/{vaultAccountId}/BTC/addresses
```

```json
{
  "description": "Round 501 - Seat 2"
}
```

We assign this address to Bob.

[Create deposit address API](https://developers.fireblocks.com/api-reference/vaults/create-new-asset-deposit-address)

The resulting structure is exactly what we want.

```text
Vault Account: Round 501
└── Bitcoin Wallet
    ├── Address 1 → Alice
    └── Address 2 → Bob
```

#### Creating an Ethereum round

```http
POST /v1/vault/accounts
POST /v1/vault/accounts/{vaultAccountId}/ETH
```

```text
Vault Account: Round 502
└── Ethereum Wallet
    └── Address 1
        ├── Alice
        └── Bob
```

The same provider handles both provisioning strategies.

Fireblocks also supports idempotency keys for wallet and address creation, with a documented 24-hour validity period. We'd retain our own permanent provisioning records for reconciliation beyond that window.

### 2. BitGo — Another strong candidate

BitGo also supports creating wallets and generating multiple receiving addresses under each wallet.

#### Create a Bitcoin wallet

```http
POST /api/v2/btc/wallet/generate
```

#### Generate receiving addresses

```http
POST /api/v2/btc/wallet/{walletId}/address
```

#### Create an Ethereum wallet

```http
POST /api/v2/eth/wallet/generate
```

BitGo documents support for an unlimited number of receiving addresses for Bitcoin wallets.

One architectural difference is that its standard wallet generation endpoint uses BitGo Express, a locally running service that handles client-side key generation and signing.

- [Generate wallet API](https://developers.bitgo.com/reference/expresswalletgenerate)
- [Create address API](https://developers.bitgo.com/reference/v2walletnewaddress)
- [Bitcoin address types](https://developers.bitgo.com/docs/utxo-address-types)

### 3. Circle — Still a good choice for Ethereum

We've already researched Circle extensively in [USDC.md](USDC.md).

Circle supports creating developer-controlled Ethereum wallets through its REST API.

```http
POST https://api.circle.com/v1/w3s/developer/wallets
```

```json
{
  "idempotencyKey": "550e8400-e29b-41d4-a716-446655440000",
  "walletSetId": "YOUR_WALLET_SET_ID",
  "entitySecretCiphertext": "ENCRYPTED_ENTITY_SECRET",
  "blockchains": ["ETH-SEPOLIA"],
  "accountType": "EOA",
  "count": 1,
  "metadata": [
    {
      "refId": "round-501"
    }
  ]
}
```

The response includes the wallet ID and receiving address.

That wallet can receive both native ETH and ERC-20 tokens such as USDC.

However, Bitcoin is currently absent from Circle's supported blockchain list.

[Circle wallet creation API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-wallet) · [Supported blockchains](https://developers.circle.com/wallets/supported-blockchains)

### 4. How this fits our Go architecture

I'd preserve our provider abstraction so that we can use different providers simultaneously.

```text
                 1F91D
                   │
             Round Manager
                   │
            Wallet Provider
            /      │       \
           /       │        \
        Circle  Fireblocks  BitGo
          │        │          │
       ETH/USDC   BTC        BTC/ETH
```

For example:

```go
type WalletProvider interface {
    CreateWallet(
        ctx context.Context,
        roundID string,
        asset Asset,
    ) (Wallet, error)

    CreateReceivingAddress(
        ctx context.Context,
        walletID string,
        operationID string,
    ) (Address, error)

    GetTransfers(
        ctx context.Context,
        walletID string,
    ) ([]Transfer, error)

    SendPayment(
        ctx context.Context,
        payment Payment,
    ) (Transaction, error)
}
```

The provisioning worker selects the provider based on the asset configuration.

Our existing `round_wallets` table already has `provider` and `provider_ref` fields, which is useful here.

### 5. My recommendation

I'd investigate Fireblocks and BitGo further before committing to a provider.

The most important remaining question is **how much it costs to provision and maintain a dedicated wallet for every round**.

For example, at 100,000 rounds per month, our architecture could require:

| Resource | Monthly volume |
|---|---:|
| Wallets created | 100,000 |
| Bitcoin receiving addresses, if exclusively BTC | 200,000 |
| Incoming contributions | 200,000 |
| Potential outbound payment instructions | 200,000 |

Enterprise subscription fees, wallet creation costs, minimum commitments, transaction fees, API rate limits and provider eligibility could materially affect our economics.

For the initial prototype, I'd continue with Circle and Ethereum Sepolia. For Bitcoin support, **Fireblocks would be my first candidate to evaluate**, particularly because its vault wallet and deposit address model aligns so closely with our current architecture.

I verified the documented API capabilities, but haven't established commercial pricing, account eligibility or live provisioning limits for our use case.

## Provider pricing and round economics

Saved the previous response verbatim to [PROVIDERS.md](PROVIDERS.md).

I researched the published pricing for all three providers. Their pricing models are considerably different, and those differences could have significant implications for 1F91D.

### 1. Pricing overview

| Provider | Starting price | Pricing model | Bitcoin | Ethereum |
|---|---:|---|---|---|
| **Circle** | Free | Monthly active wallets | No | Yes |
| **Fireblocks** | $999/month | Subscription + outbound transaction volume | Yes | Yes |
| **BitGo** | Free self-service accounts | Negotiated commercial pricing | Yes | Yes |

These are wallet infrastructure costs. Blockchain transaction fees are additional.

### 2. Circle

Circle has the most transparent pay-as-you-go pricing.

| Monthly active wallets | All-included | Signing API only |
|---|---:|---:|
| First 1,000 | Free | Free |
| 1,001–5,000 | $0.050 | $0.038 |
| 5,001–10,000 | $0.047 | $0.035 |
| 10,001–25,000 | $0.040 | $0.030 |
| 25,001–50,000 | $0.035 | $0.026 |
| 50,001–100,000 | $0.030 | $0.023 |
| 100,001–250,000 | $0.025 | $0.015 |
| Above 250,000 | $0.020 | $0.012 |

Pricing is progressive. All-included covers wallet creation, key management, signing, broadcasting and blockchain indexing.

An important detail for our architecture is that **creating a wallet counts as monthly activity**, even if neither contributor subsequently deposits anything.

Circle also offers a $0.01 rebate for eligible paid all-included wallets maintaining at least 10 USDC throughout the month. Our temporary round wallets are unlikely to qualify.

[Official Circle pricing](https://www.circle.com/wallets) · [Developer services fee schedule](https://help.circle.com/support/en/developer-services-product-fee-schedule?id=kb_article_view&sysparm_article=KB0010546)

#### Estimated monthly costs for 1F91D

Assuming one new active wallet per round:

| Monthly rounds | All-included | Signing only |
|---:|---:|---:|
| 1,000 | $0 | $0 |
| 5,000 | $200 | $152 |
| 10,000 | $435 | $327 |
| 25,000 | $1,035 | $777 |
| 50,000 | $1,910 | $1,427 |
| 100,000 | $3,410 | $2,577 |
| 250,000 | $7,160 | $4,827 |
| 1,000,000 | $22,160 | $13,827 |

The signing-only column is a pricing comparison. Availability depends on the blockchain and product configuration. I'd budget using all-included pricing for Ethereum.

### 3. Fireblocks

Fireblocks publishes two primary pricing categories.

| Feature | Essentials | Custom |
|---|---|---|
| Monthly subscription | $999 | From $3,000 equivalent |
| Annual commitment | Up to six months on Essentials | From $36,000 annually |
| Included outbound volume | $1 million quarterly | Negotiated |
| Overage rate | 0.20% | Negotiated |
| API and SDK access | Included | Included |
| Workspaces | 2 | Negotiated |
| Users | 5 | Negotiated |
| Dynamic embedded wallets | 5,000 | Negotiated |

[Official Fireblocks pricing](https://www.fireblocks.com/pricing)

There are two important qualifications.

- The $999 Essentials plan is available for up to six months.
- The 5,000 embedded wallets listed are a separate product category. I couldn't establish a published limit or per-wallet charge for the vault wallets we'd use for funding rounds.

#### Estimated monthly costs for 1F91D

Assume every round contains $5 in assets and the entire pool counts toward outbound volume.

| Monthly rounds | Monthly outbound volume | Essentials estimated monthly cost |
|---:|---:|---:|
| 1,000 | $5,000 | $999 |
| 5,000 | $25,000 | $999 |
| 10,000 | $50,000 | $999 |
| 25,000 | $125,000 | $999 |
| 50,000 | $250,000 | $999 |
| 100,000 | $500,000 | $1,332 |
| 250,000 | $1,250,000 | $2,832 |
| 1,000,000 | $5,000,000 | $10,332 |

These are illustrative monthly averages based on the published quarterly allowance and overage rate. They assume Fireblocks permits our provisioning volume under that plan.

We'd need commercial confirmation before relying on these estimates.

### 4. BitGo

BitGo is particularly interesting because its official billing documentation states that **self-service accounts with self-custody wallets are currently free of charge**.

However, its commercial services have a more complicated pricing structure.

| Fee | Pricing model |
|---|---|
| Self-service self-custody accounts | Free |
| Commercial Wallet-as-a-Service | Contract-dependent |
| Asset custody | Percentage of average assets held |
| Outgoing transactions | Percentage of outbound asset value |
| Monthly minimum | Contract-dependent |
| Blockchain network fees | Additional |

BitGo's documentation provides an illustrative transaction pricing agreement.

| Monthly transaction volume | Illustrative rate |
|---|---:|
| First $1 million | 0.25% |
| Above $1 million | 0.20% |

These are example contractual rates, **not guaranteed public pricing**.

[BitGo billing methodology](https://www.bitgo.com/resources/billing-methodology/) · [BitGo Wallet-as-a-Service](https://www.bitgo.com/products/wallet-as-a-service/)

I couldn't verify whether the free self-service accounts permit automated commercial provisioning of hundreds of thousands of wallets per month.

That is something worth investigating because it could materially change our provider selection.

### 5. How these costs affect our 3% platform fee

Let's use our original funding model.

| Item | Amount |
|---|---:|
| Alice's contribution | $2.50 |
| Bob's contribution | $2.50 |
| Total pool | $5.00 |
| Platform fee | $0.15 |
| Winning award | $4.85 |

Assuming all rounds successfully settle:

| Monthly rounds | Platform revenue | Circle cost | Fireblocks Essentials estimate |
|---:|---:|---:|---:|
| 1,000 | $150 | $0 | $999 |
| 5,000 | $750 | $200 | $999 |
| 10,000 | $1,500 | $435 | $999 |
| 25,000 | $3,750 | $1,035 | $999 |
| 50,000 | $7,500 | $1,910 | $999 |
| 100,000 | $15,000 | $3,410 | $1,332 |
| 250,000 | $37,500 | $7,160 | $2,832 |
| 1,000,000 | $150,000 | $22,160 | $10,332 |

At 100,000 rounds per month:

```text
Platform revenue                 $15,000
                                 ───────
Circle wallet infrastructure     $ 3,410
Remaining                        $11,590

Fireblocks Essentials estimate   $ 1,332
Remaining                        $13,668
```

These remaining amounts exclude network fees, infrastructure, failed rounds, compliance and other operating expenses. Fireblocks' introductory pricing is also time-limited.

### 6. An interesting difference between pricing models

Circle becomes comparatively attractive as the contribution amount increases because its wallet pricing is independent of the transaction amount.

Fireblocks becomes comparatively attractive when there are many low-value rounds, assuming its wallet provisioning limits accommodate us.

Consider 100,000 monthly rounds of different sizes.

| Pool per round | Platform revenue | Circle | Fireblocks Essentials estimate |
|---:|---:|---:|---:|
| $1 | $3,000 | $3,410 | $999 |
| $5 | $15,000 | $3,410 | $1,332 |
| $10 | $30,000 | $3,410 | $2,332 |
| $50 | $150,000 | $3,410 | $10,332 |
| $100 | $300,000 | $3,410 | $20,332 |
| $1,000 | $3,000,000 | $3,410 | $200,332 |

This illustrates why our provider abstraction in `LOBBY3.md` is valuable. We could eventually select providers based on both the blockchain and the economics of a particular class of rounds.

### 7. My recommendation

| Development stage | Provider |
|---|---|
| Initial prototype | Circle |
| Ethereum and USDC launch | Circle |
| Bitcoin prototype | BitGo |
| High-volume production | Evaluate negotiated Fireblocks and BitGo pricing |

I'd particularly investigate BitGo's free self-custody offering before entering an enterprise agreement.

The most consequential unanswered pricing question is whether Fireblocks and BitGo allow us to create a completely new wallet for every funding round at scale without additional per-wallet charges.

If they do, our current one-wallet-per-round architecture could be economically attractive even for relatively small contributions.

## BitGo self-custody for Bitcoin rounds

BitGo's self-custody offering is particularly interesting for 1F91D because **we would control the wallet keys while BitGo provides wallet infrastructure, transaction monitoring and co-signing services.**

Wallet creation would involve both our own infrastructure and BitGo's servers.

### 1. What exactly is free?

BitGo's [official billing documentation](https://www.bitgo.com/resources/billing-methodology/) explicitly states:

> BitGo, Inc. offers self-custody wallets through self-service accounts. BitGo, Inc. offers these accounts free of charge.

However, there are some important qualifications.

| Feature | Availability |
|---|---|
| Self-service self-custody account | Free |
| Bitcoin wallets | Supported |
| Ethereum wallets | Supported |
| Multiple Bitcoin receiving addresses | Supported |
| REST API | Available, subject to developer access |
| Local key generation | Supported |
| Blockchain transaction fees | Additional |
| Unlimited commercial wallet provisioning | Unconfirmed |

BitGo reserves discretion over developer platform access, usage limits and pricing under its [services agreement](https://www.bitgo.com/legal/services-agreement/).

I haven't found confirmation that the free offering covers our proposed commercial volume of 100,000 wallets per month.

### 2. How does BitGo self-custody work?

For a standard Bitcoin multisignature wallet, BitGo uses a **2-of-3 signature model**.

Each wallet has three keys.

| Key | Controlled by | Purpose |
|---|---|---|
| User key | 1F91D | Normal transaction signing |
| Backup key | 1F91D | Disaster recovery |
| BitGo key | BitGo | Transaction co-signing |

Any two keys can authorize a transaction.

```text
                Bitcoin Wallet
                       │
          ┌────────────┼────────────┐
          │            │            │
       User Key    Backup Key    BitGo Key
          │            │            │
          └──────┬─────┘            │
                 │                  │
              1F91D              BitGo
```

During ordinary operation, we would use our user key and BitGo's key.

If BitGo became unavailable, we could recover funds using our user key and backup key, provided we retained the necessary recovery material.

BitGo cannot independently move our funds using its key alone.

[BitGo wallet architecture](https://developers.bitgo.com/docs/wallets-overview)

### 3. Would we create wallets locally?

**Partially, yes.**

BitGo provides a component called **BitGo Express**, which runs locally on our infrastructure and exposes a REST API.

This is particularly convenient because we're considering Go for our backend.

```text
┌────────────────────────────────────┐
│       Our Infrastructure           │
│                                    │
│          1F91D Service             │
│               │                    │
│          Local REST API            │
│               │                    │
│         BitGo Express              │
│               │                    │
└───────────────┼────────────────────┘
                │
              HTTPS
                │
                ▼
         BitGo Cloud API
                │
                ▼
        Bitcoin Blockchain
```

BitGo Express performs client-side cryptographic operations, including key generation and transaction signing.

Our Go service communicates with it using ordinary HTTP requests within a secured environment.

BitGo provides an official Docker image for Express. [BitGo developer quick start](https://developers.bitgo.com/docs/get-started-quick-start)

### 4. What happens when we create a Bitcoin wallet?

During the `PROVISIONING` state, our service would call the local BitGo Express API.

For example, using Bitcoin Testnet4:

```http
POST http://localhost:3080/api/v2/tbtc4/wallet/generate
```

```json
{
  "label": "1F91D-Round-501",
  "passphrase": "<WALLET_PASSPHRASE>",
  "enterprise": "<ENTERPRISE_ID>",
  "multisigType": "onchain",
  "type": "hot"
}
```

The standard generation process performs the following operations.

| Step | Operation | Location |
|---|---|---|
| 1 | Generate user key | Local |
| 2 | Encrypt user key | Local |
| 3 | Generate backup key | Local |
| 4 | Upload encrypted user key and public backup key | BitGo |
| 5 | Generate BitGo signing key | BitGo |
| 6 | Register wallet using all three public keys | BitGo |
| 7 | Return wallet information and initial receiving address | Our service |

BitGo does not receive our unencrypted private user key or private backup key in this standard flow.

[Generate wallet API](https://developers.bitgo.com/reference/expresswalletgenerate) · [Create wallets documentation](https://developers.bitgo.com/docs/wallets-create-wallets)

A simplified response might look like:

```json
{
  "id": "wallet_501",
  "label": "1F91D-Round-501",
  "coin": "tbtc4",
  "receiveAddress": {
    "address": "tb1qaaa..."
  }
}
```

The actual response contains additional information, including key material that must be handled securely.

We could assign this initial receiving address to Alice.

### 5. Would we generate receiving addresses locally?

Bitcoin receiving addresses can be derived locally from the wallet's public key information.

However, with BitGo's standard workflow, we'd request an additional address through its API so that BitGo registers and monitors it.

```http
POST /api/v2/tbtc4/wallet/{walletId}/address
```

An illustrative response:

```json
{
  "id": "address_502",
  "address": "tb1qbbb...",
  "wallet": "wallet_501",
  "chain": 20,
  "index": 1
}
```

We would assign this address to Bob.

```text
            Round 501
          Bitcoin Wallet
                │
         ┌──────┴──────┐
         │             │
     tb1qaaa...     tb1qbbb...
         ▲             ▲
         │             │
       Alice          Bob
```

BitGo documents unlimited receiving addresses for Bitcoin wallets. It also provides a mechanism for independently verifying that a receiving address belongs to a particular self-custody wallet using its public keys.

[Create addresses](https://developers.bitgo.com/docs/wallets-create-addresses) · [Verify address ownership](https://developers.bitgo.com/reference/expresswalletiswalletaddress)

Creating a Bitcoin receiving address requires no on-chain transaction or Bitcoin network fee.

### 6. How would contributors deposit funds?

Once both addresses have been provisioned, the existing architecture in [LOBBY3.md](LOBBY3.md) applies.

```text
             PROVISIONING
                   │
          Create Bitcoin wallet
          Obtain two addresses
                   │
                   ▼
              AUTHORIZING
                   │
       Both contributors sign
                   │
                   ▼
               COLLECTING
                   │
          ┌────────┴────────┐
          │                 │
    Alice deposits     Bob deposits
       0.007 BTC         0.007 BTC
          │                 │
          └────────┬────────┘
                   ▼
                 FUNDED
```

Alice and Bob do not need BitGo accounts. They can send Bitcoin from their existing wallets.

Our service would monitor deposits through BitGo's API and verify the blockchain transaction evidence against the signed payment instructions.

### 7. How would we distribute the winnings?

Suppose Alice wins.

| Payment | Amount |
|---|---:|
| Alice's contribution | 0.007 BTC |
| Bob's contribution | 0.007 BTC |
| Total pool | 0.014 BTC |
| Alice's award | 0.01358 BTC |
| Platform fee | 0.00042 BTC |

Assuming network fees are funded separately, the settlement process would look like this:

```text
             1F91D Service
                   │
          Validate judge decision
                   │
          Construct payout request
                   │
                   ▼
             BitGo Express
                   │
          Sign with our user key
                   │
                   ▼
               BitGo API
                   │
          Evaluate wallet policies
          Apply second signature
          Broadcast transaction
                   │
                   ▼
            Bitcoin Network
                   │
            ┌──────┴──────┐
            ▼             ▼
          Alice         1F91D
       0.01358 BTC   0.00042 BTC
```

Our backup key would never participate in routine transactions.

BitGo supports transaction policies and approval requirements that could provide additional safeguards around outgoing payments. [Withdrawal documentation](https://developers.bitgo.com/docs/withdraw-overview)

### 8. What would we store in PostgreSQL?

Our existing wallet architecture accommodates this reasonably well.

#### `round_wallets`

| Field | Example |
|---|---|
| `round_id` | `501` |
| `provider` | `bitgo` |
| `provider_ref` | `wallet_501` |
| `network` | `bitcoin:mainnet` |
| `state` | `succeeded` |

#### `receiving_addresses`

| Round | Slot | Address |
|---|---|---|
| 501 | 1 | `bc1qaaa...` |
| 501 | 2 | `bc1qbbb...` |

I'd additionally store references to the secure key management infrastructure.

```text
1F91D Infrastructure
├── PostgreSQL
│   ├── Wallet IDs
│   ├── Receiving addresses
│   ├── Transaction references
│   └── Key management references
│
├── Isolated signing service
│   ├── BitGo Express
│   └── Protected signing credentials
│
└── Independent recovery storage
    └── Backup keys and recovery material
```

I would keep private keys and wallet passphrases out of the ordinary application database.

### 9. What are the operational disadvantages?

There are several trade-offs compared with a managed developer-controlled wallet provider such as Circle.

| Responsibility | BitGo self-custody | Circle developer-controlled |
|---|---|---|
| Wallet creation API | Yes | Yes |
| Local signing infrastructure | BitGo Express or SDK | Managed signing infrastructure |
| Client key management | Our responsibility | Managed infrastructure with developer credentials |
| Backup and recovery | Our responsibility | Provider-specific recovery model |
| Bitcoin support | Yes | No |
| Published free offering | Self-service accounts | First 1,000 monthly active wallets |

The most significant issue for our architecture is key management.

If we create a separate Bitcoin wallet for every round:

| Monthly rounds | New wallets | New receiving addresses |
|---:|---:|---:|
| 1,000 | 1,000 | 2,000 |
| 10,000 | 10,000 | 20,000 |
| 100,000 | 100,000 | 200,000 |
| 1,000,000 | 1,000,000 | 2,000,000 |

With independently generated wallet keys, we'd also accumulate significant recovery material.

BitGo's published default authenticated API limit is 360 requests per minute, and one Express operation can generate several underlying API requests. Higher limits can be requested. [BitGo rate limits](https://developers.bitgo.com/reference/rate-limits)

### 10. An architectural alternative worth considering

BitGo's ability to generate unlimited Bitcoin receiving addresses introduces another possibility.

**What if we created a single Bitcoin wallet for the entire platform and generated two unique receiving addresses for every round?**

```text
             1F91D Bitcoin Wallet
                      │
       ┌──────────────┼──────────────┐
       │              │              │
    Round 501      Round 502      Round 503
     /     \        /     \        /     \
    A       B      C       D      E       F
```

At 100,000 rounds per month:

| Resource | Wallet per round | Shared wallet |
|---|---:|---:|
| Bitcoin wallets | 100,000 | 1 |
| Receiving addresses | 200,000 | 200,000 |
| Independent wallet recovery sets | 100,000 | 1 |
| Deposit attribution | Straightforward | Straightforward |
| Fund isolation | Stronger | Requires internal accounting |
| Impact of compromised wallet keys | Potentially one round | Potentially all rounds |

This would reduce provisioning and key management complexity considerably. However, it would introduce the need for strict UTXO management to ensure that funds belonging to one round never accidentally finance another round's settlement.

I'd retain our existing **one wallet per round** design for the prototype until we understand BitGo's actual commercial limits.

### 11. My recommendation

I'd prototype BitGo using their test environment and BitGo Express.

The questions I'd want answered before committing to production are:

1. Does the free self-service account permit commercial API usage for our funding model?
2. Is there a maximum number of wallets per enterprise?
3. Are wallet creation and receiving address generation individually billable?
4. Can we automate backup and recovery management at our anticipated scale?
5. Does BitGo permit our particular method of pooling and distributing contributor funds?

If the free offering supports our use case, BitGo could be a very attractive Bitcoin provider.

The fundamental trade-off is that **we could substantially reduce provider fees in exchange for taking on more responsibility for key management, recovery and signing infrastructure.**

## BitGo free self-custody costs and limits

**Potentially, yes.** We could plausibly build the entire Bitcoin workflow using BitGo's free self-custody offering, with blockchain transaction fees and our own infrastructure being the only expenses.

However, BitGo's public documentation doesn't guarantee free commercial API usage at our anticipated scale.

I did find some encouraging additional information.

### 1. What could we get for free?

| Capability | Supported | Free offering |
|---|---|---|
| Self-custody account | Yes | Confirmed |
| BitGo Express running locally | Yes | No separate software fee identified |
| Local private key generation | Yes | No separate fee identified |
| Local transaction signing | Yes | No separate fee identified |
| Unlimited Bitcoin wallets | Yes | Commercial pricing unconfirmed |
| Unlimited receiving addresses | Yes | Commercial pricing unconfirmed |
| Deposit monitoring | Yes | Commercial pricing unconfirmed |
| Webhook notifications | Yes | Commercial pricing unconfirmed |
| BitGo transaction co-signing | Yes | Commercial pricing unconfirmed |
| Transaction broadcasting | Yes | Network fees apply |
| Testnet development | Yes | Free test coins available |
| Advanced transaction policies | Yes | Commercial pricing unconfirmed |

Sources include [BitGo billing methodology](https://www.bitgo.com/resources/billing-methodology/), [wallet types](https://developers.bitgo.com/docs/wallet-types), [webhooks](https://developers.bitgo.com/docs/webhooks-overview) and [developer environments](https://developers.bitgo.com/docs/get-started-environments).

### 2. BitGo actually supports unlimited wallets

This is something I overlooked in my previous response.

BitGo's [official wallet documentation](https://developers.bitgo.com/docs/wallet-types) explicitly states:

> Within your BitGo enterprise, you can create an unlimited number of segregated wallets for each asset.

It also supports [unlimited Bitcoin receiving addresses](https://developers.bitgo.com/docs/utxo-address-types).

This makes our proposed architecture particularly attractive.

| Monthly rounds | Wallets created | Receiving addresses |
|---:|---:|---:|
| 1,000 | 1,000 | 2,000 |
| 10,000 | 10,000 | 20,000 |
| 100,000 | 100,000 | 200,000 |
| 1,000,000 | 1,000,000 | 2,000,000 |

There is still a distinction between unlimited wallet capacity and unlimited free commercial usage.

### 3. What would we definitely need to pay for?

#### Bitcoin network fees

These fees go to Bitcoin miners. They apply independently of our wallet provider.

| Operation | Bitcoin network fee | Paid by |
|---|---|---|
| Create round wallet | None | — |
| Create Alice's receiving address | None | — |
| Create Bob's receiving address | None | — |
| Sign authorization message | None | — |
| Alice deposits funds | Yes | Alice |
| Bob deposits funds | Yes | Bob |
| Monitor deposits | None | — |
| Distribute award and platform fee | Yes | 1F91D, assuming our current fee policy |
| Refund a contribution | Yes | 1F91D, assuming our current fee policy |

Because Bitcoin supports multiple transaction outputs, we can distribute the award and collect our platform fee in a single transaction.

[Bitcoin transaction documentation](https://developer.bitcoin.org/devguide/transactions.html) · [BitGo fee estimation](https://developers.bitgo.com/docs/withdraw-estimate-fees)

#### Our own infrastructure

We would also be responsible for operating the following components.

- Go backend
- PostgreSQL database
- BitGo Express
- Secure key storage
- Independent recovery storage
- Monitoring and backups

We wouldn't necessarily need to operate our own Bitcoin node.

### 4. What might BitGo charge us for?

BitGo's [Services Agreement, sections 11 and 12](https://www.bitgo.com/legal/services-agreement/) gives it discretion over developer access, usage limits and applicable fees.

Potential expenses include:

- Commercial API access
- Increased API rate limits
- Contractual transaction fees
- Premium technical support
- Service-level guarantees
- Monthly subscription minimums

I couldn't establish that any of these are mandatory for our use case.

Importantly, the transaction percentages discussed previously (0.25% and 0.20%) are illustrative contractual pricing examples. We shouldn't automatically apply them to free self-custody accounts.

### 5. Could we operate within the default API limits?

BitGo's [published rate limits](https://developers.bitgo.com/reference/rate-limits) allow 360 authenticated API requests per minute.

Assuming an illustrative 20 underlying API requests per completed round:

| Monthly rounds | Average requests per minute | Within default limit |
|---:|---:|---|
| 1,000 | 0.46 | Yes |
| 10,000 | 4.63 | Yes |
| 100,000 | 46.30 | Yes |
| 500,000 | 231.48 | Yes |
| 1,000,000 | 462.96 | No |

These calculations assume a 30-day month with evenly distributed traffic. Actual API consumption, retries, monitoring and peak demand would need to be measured.

Nevertheless, 100,000 rounds per month appears technically achievable within the default rate limit.

### 6. What would our economics look like?

Suppose we have a $100 funding round and charge our existing 3% platform fee.

Assume BitGo charges us nothing and the Bitcoin settlement transaction costs $0.50.

| Item | Amount |
|---|---:|
| Alice's contribution | $50.00 |
| Bob's contribution | $50.00 |
| Total pool | $100.00 |
| Winner's award | $97.00 |
| Gross platform revenue | $3.00 |
| BitGo fees | $0.00 |
| Bitcoin settlement fee | −$0.50 |
| **Platform revenue after settlement costs** | **$2.50** |

The network fee is hypothetical and would fluctuate. Our current architecture would also need a separately funded fee reserve to preserve the exact signed award, platform fee and refund amounts.

### 7. My recommendation

I'd proceed with BitGo Express and its test environment for the prototype, retaining our existing one-wallet-per-round architecture.

Before committing to production, I'd ask BitGo three specific questions.

1. Can a commercial application use free self-service self-custody accounts to programmatically create 100,000 Bitcoin wallets and 200,000 receiving addresses per month?
2. Are wallet creation, address generation, webhooks, transaction co-signing and broadcasting included without additional BitGo fees?
3. Does BitGo permit our business model of pooling contributions, distributing awards according to a judge's decision and collecting a 3% platform fee?

**If BitGo confirms all three, we could potentially operate without paying BitGo anything at all.** Our primary transaction expenses would then be Bitcoin network fees.
