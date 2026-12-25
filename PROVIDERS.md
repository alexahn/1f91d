# 1F91D wallet providers

[Wallet APIs](#bitcoin-and-ethereum-wallet-apis) · [Pricing comparison](#provider-pricing-and-round-economics)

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
