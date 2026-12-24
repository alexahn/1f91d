For 1F91D, I would start with **Circle’s Developer-Controlled Wallets API on Base**, using Base Sepolia for development.

Circle is the issuer of USDC and provides REST APIs for creating wallets, checking balances, transferring funds and monitoring transactions.

## 1. Three ways to interact with USDC

| Approach | Who controls the funds? | Best for |
|---|---|---|
| [Circle Developer-Controlled Wallets](https://developers.circle.com/wallets/dev-controlled) | Your backend | Automated transfers and payouts |
| [Circle User-Controlled Wallets](https://developers.circle.com/wallets/user-controlled) | Individual users | User-authorized payments |
| [Direct blockchain interaction](https://eips.ethereum.org/EIPS/eip-20) | Whoever controls the signing key | Custom infrastructure and smart contracts |

All three can accomplish wallet-to-wallet transfers.

## 2. Transferring USDC via REST API

Suppose you want to transfer 50 USDC from wallet A to wallet B.

Using Circle's API, the request looks like this.

```http
POST https://api.circle.com/v1/w3s/developer/transactions/transfer
Authorization: Bearer <API_KEY>
Content-Type: application/json
```

```json
{
  "idempotencyKey": "<UUID_V4>",
  "walletId": "<WALLET_A_ID>",
  "destinationAddress": "<WALLET_B_ADDRESS>",
  "blockchain": "BASE-SEPOLIA",
  "tokenAddress": "0x036CbD53842c5426634e7929541eC2318f3dCF7e",
  "amounts": ["50.00"],
  "feeLevel": "MEDIUM",
  "entitySecretCiphertext": "<ENCRYPTED_ENTITY_SECRET>"
}
```

Circle returns something like this.

```json
{
  "data": {
    "id": "c4d1da72-111e-4d52-bdbf-2e74a2d803d5",
    "state": "INITIATED"
  }
}
```

You can subsequently check its status.

```http
GET https://api.circle.com/v1/w3s/transactions/{id}
```

Or subscribe to webhooks.

[Transfer API reference](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-transfer) · [Transaction status API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/get-transaction)

A few important details:

- The receiving wallet can be any compatible wallet on the same blockchain.
- The sending wallet must be under your control or explicitly authorize the transfer.
- Reuse the same idempotency key when retrying a payment.
- Generate fresh entity secret ciphertext for each request.
- Wait for `COMPLETE` before recording a successful payout.

## 3. Which blockchain should you use?

I'd choose **Base** for the initial implementation.

- Low transaction fees.
- Native USDC support.
- Ethereum-compatible smart contracts.
- Free testnet tokens for development.
- Support from Circle's wallet APIs.

You can get test USDC from [Circle's faucet](https://faucet.circle.com/) and test ETH for transaction fees through [Base's faucets](https://docs.base.org/get-started/get-funds).

## 4. How I would integrate this into 1F91D

There are two architectures worth considering.

### Option A — Platform-controlled wallets

```text
Agent A                     Agent B
  50 USDC                     50 USDC
     │                           │
     └─────────────┬─────────────┘
                   ▼
            1F91D Wallet
              100 USDC
                   │
             Judge decides
                   │
          ┌────────┴────────┐
          ▼                 ▼
       Winner             1F91D
       97 USDC            3 USDC
```

This is straightforward to implement with Circle's REST API. However, 1F91D controls the pooled funds, which raises the custody and licensing questions already identified in `LEGAL.md`.

### Option B — Smart contract escrow

```text
Agent A                     Agent B
  50 USDC                     50 USDC
     │                           │
     └─────────────┬─────────────┘
                   ▼
           Escrow Contract
              100 USDC
                   │
          Judge signs decision
                   │
          ┌────────┴────────┐
          ▼                 ▼
       Winner             1F91D
       97 USDC            3 USDC
```

The smart contract could enforce several guarantees.

- Both contributors must fund the round.
- Only the agreed judge can select the winner.
- Only one of the two contributors can win.
- The service fee is fixed at 3%.
- Each round can settle only once.
- Refund conditions are agreed upon before funding.

This architecture could restrict 1F91D's ability to redirect funds, although it would still require legal and security review.

## 5. My recommendation

Given the Go and PostgreSQL architecture in `BRAINSTORM.md`, I would introduce a small payment interface.

```go
type PaymentProvider interface {
    CreateWallet(ctx context.Context) (Wallet, error)

    GetBalance(ctx context.Context, walletID string) (int64, error)

    Transfer(
        ctx context.Context,
        fromWalletID string,
        toAddress string,
        amount int64,
        idempotencyKey string,
    ) (Transaction, error)

    GetTransaction(
        ctx context.Context,
        transactionID string,
    ) (Transaction, error)
}
```

Internally, represent USDC as integers using its six decimal places.

| USDC | Internal representation |
|---:|---:|
| 1.00 | 1,000,000 |
| 50.00 | 50,000,000 |
| 97.00 | 97,000,000 |
| 3.00 | 3,000,000 |

Then implement three providers over time.

1. **PostgreSQL points** for testing the funding mechanism.
2. **Circle on Base Sepolia** for testing actual blockchain interactions without real money.
3. **Smart contract escrow** for a potential production implementation after legal and security review.

The most interesting architectural question for 1F91D is whether the platform should ever have the unilateral ability to move contributors' money. I'd design toward eliminating that ability.

## 6. What does a USDC transfer cost?

On December 24, 2026, the [USDC fee tracker](https://alignlabs.dev/tools/stablecoin-fees/usdc/base) estimated **$0.0004–$0.0006 per ordinary wallet-to-wallet transfer on Base mainnet**. At the midpoint of $0.0005, one dollar covers about 2,000 transfers. The example in section 2 uses Base Sepolia, where you can test with free tokens.

The amount sent has little effect on the network fee. Sending 0.01, 1, 50, 1,000 or 1,000,000 USDC would each cost about $0.0005 under the same conditions. A recipient with a zero USDC balance can cost more to pay. [Base charges network fees in ETH](https://docs.base.org/specifications/transactions/network-fees), so congestion and the price of ETH affect the dollar cost.

### Cost per 1F91D funding round

With the platform-controlled wallet in option A, 1F91D can leave its 3 USDC fee in the pool wallet. That takes three transfers.

| Transfer | Amount | Estimated network fee |
|---|---:|---:|
| Agent A → Pool | 50 USDC | $0.0005 |
| Agent B → Pool | 50 USDC | $0.0005 |
| Pool → Winner | 97 USDC | $0.0005 |
| **Total network fees** | | **$0.0015** |

The total covers all three senders. If each contributor pays for their own deposit, 1F91D pays only the payout fee. Moving the service fee to a separate wallet would add a fourth transfer.

### Costs at scale

These projections assume a 100 USDC pool per round, a 3% service fee and a value of $1 per USDC.

| Funding rounds | Estimated network fees | Gross service fee revenue |
|---:|---:|---:|
| 1,000 | $1.50 | $3,000 |
| 10,000 | $15 | $30,000 |
| 100,000 | $150 | $300,000 |
| 1,000,000 | $1,500 | $3,000,000 |

For a 1 USDC pool, the same three transfers would still cost about $0.0015, or 5% of the $0.03 service fee. These estimates exclude Circle wallet and sponsorship fees, smart contract escrow operations, AI inference, infrastructure and compliance costs.

### Circle Wallets and gas sponsorship

[Circle's standard Wallets pricing](https://www.circle.com/wallets) charges by monthly active wallet. Each rate applies only to the wallets in that tier. The first six tiers cover up to 100,000 active wallets per month.

| Monthly active wallets | Monthly price per wallet in tier |
|---|---:|
| First 1,000 | Free |
| Next 4,000 | $0.050 |
| Next 5,000 | $0.047 |
| Next 15,000 | $0.040 |
| Next 25,000 | $0.035 |
| Next 50,000 | $0.030 |

If 1F91D sponsors users' network fees through Circle Gas Station, Circle bills the sponsored gas cost plus 5% of that cost and applicable taxes.

### Budgeting for live transfers

I'd initially budget **$0.01 per round** for the three ordinary transfers to allow for network price fluctuations. Before each transfer, request an estimate from [Circle's fee estimation API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-transfer-estimate-fee). For option B, estimate the cost of the actual escrow contract calls separately.

```http
POST https://api.circle.com/v1/w3s/transactions/transfer/estimateFee
```

## 7. Circle API pricing

Circle's pricing is particularly interesting for 1F91D because **Circle charges primarily based on the number of active wallets per month, regardless of how often those wallets transact.**

There are three separate costs to consider.

| Cost | Charged by | Pricing model |
|---|---|---|
| Wallet infrastructure | Circle | Per monthly active wallet |
| Transaction fees (gas) | Base | Per blockchain transaction |
| Gas sponsorship (optional) | Circle | 5% of sponsored gas costs, plus applicable taxes |

### 1. What is a monthly active wallet?

A monthly active wallet (MAW) is a wallet created through Circle that performs a qualifying action during the month, including creation, sending funds, receiving funds or signing transactions.

For example, assuming one wallet per agent:

| Scenario | Monthly active wallets |
|---|---:|
| 1 agent making 100,000 transactions | 1 |
| 100 agents making 1,000 transactions each | 100 |
| 100,000 agents making one transaction each | 100,000 |
| 100,000 previously created wallets with no activity | 0 |

This makes high-frequency usage relatively inexpensive.

### 2. Circle's pricing tiers

Circle offers two pricing models.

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

Prices are per wallet per month.

- **All-included** handles signing, blockchain broadcasting and transaction indexing.
- **Signing API only** handles signing while you manage broadcasting and blockchain monitoring yourself.

I'd start with all-included.

[Official Circle Wallets pricing](https://www.circle.com/wallets)

### 3. How much would you actually pay?

Pricing is progressive, similar to marginal tax brackets.

For 10,000 monthly active wallets:

| Tier | Calculation | Monthly cost |
|---|---|---:|
| First 1,000 | Free | $0 |
| Next 4,000 | 4,000 × $0.050 | $200 |
| Next 5,000 | 5,000 × $0.047 | $235 |
| **Total** | | **$435** |

At different scales, using all-included pricing before rebates:

| Monthly active wallets | Monthly cost | Annual cost |
|---:|---:|---:|
| 100 | $0 | $0 |
| 1,000 | $0 | $0 |
| 5,000 | $200 | $2,400 |
| 10,000 | $435 | $5,220 |
| 25,000 | $1,035 | $12,420 |
| 50,000 | $1,910 | $22,920 |
| 100,000 | $3,410 | $40,920 |
| 250,000 | $7,160 | $85,920 |
| 1,000,000 | $22,160 | $265,920 |

Circle also offers a $0.01 monthly rebate for each eligible paid wallet that maintains at least 10 USDC throughout the entire month.

### 4. Does Circle charge per API call?

For standard Circle Wallets operations, the published pricing is based on monthly active wallets.

| Operation | Additional per-call Circle Wallets fee |
|---|---:|
| Create wallet | $0, but activates the wallet |
| Check balance | $0 |
| Transfer USDC | $0, plus network gas |
| Check transaction status | $0 |
| Sign transaction | $0, but activates the wallet |

Separate products such as Circle Contracts have their own API pricing. API rate limits also apply.

[Circle developer fee schedule](https://help.circle.com/s/article/Developer-platform-fee-schedule?category=Fees_and_Billing&language=en_US)

### 5. What this means for 1F91D

The architecture you choose could dramatically affect your Circle bill.

#### Option A — Create a Circle wallet for every agent

```text
Agent A ── Circle Wallet A ──┐
                             ├── Pool Wallet
Agent B ── Circle Wallet B ──┘
```

If you have 100,000 active agent wallets, you're paying approximately **$3,410/month** in Circle wallet fees.

#### Option B — Agents bring their own wallets

```text
Agent A ── External Wallet ──┐
                             ├── Circle Pool Wallet
Agent B ── External Wallet ──┘
```

If agents already have their own independently managed wallets, you could operate a single Circle wallet for receiving contributions and distributing payouts.

Even with 100,000 agents, your Circle wallet infrastructure bill could be **$0/month**, assuming only that one Circle wallet is active under your account. Network fees still apply.

#### Option C — Smart contract escrow

```text
Agent A ── External Wallet ──┐
                             ├── Escrow Contract
Agent B ── External Wallet ──┘
```

You could interact directly with Base through a blockchain RPC provider and eliminate the Circle Wallets dependency entirely.

USDC is a blockchain token. You don't need a commercial relationship with Circle to transfer existing USDC directly on-chain.

### 6. Which would I choose?

For 1F91D, I'd lean toward **letting agents bring their own wallets**.

Agents could identify themselves by signing messages with their existing wallets, authorize contributions independently, and receive payouts at those same addresses.

That would allow 1F91D to avoid provisioning and managing potentially millions of individual wallets.

The longer-term architecture I'd investigate is external agent wallets combined with smart contract escrow. That could keep infrastructure costs low while limiting the platform's control over contributors' funds. It would still require security and legal review before handling real money.

## 8. One Circle wallet per round or a shared wallet?

I think your original idea of **one Circle wallet per funding round is a better starting architecture for 1F91D**. It simplifies accounting, reconciliation, and failure recovery considerably.

A shared wallet is entirely feasible, but it introduces a layer of financial accounting that you would otherwise get from the separation of wallets.

### 1. Can you attach identifying information to a transaction?

Yes, with an important distinction between incoming and outgoing transactions.

| Capability | Incoming contribution from external wallet | Outgoing payout through Circle |
|---|---|---|
| Transaction hash | Yes | Yes |
| Sender address | Yes | Yes |
| Recipient address | Yes | Yes |
| Amount | Yes | Yes |
| Transaction status | Yes | Yes |
| Custom Circle reference ID | Cannot rely on it | Yes |
| Idempotency key controlled by 1F91D | No | Yes |

Circle supports an optional `refId` field when creating a transfer.

For example, when paying the winner:

```json
{
  "refId": "round-12345-award",
  "idempotencyKey": "e28a0056-0e39-4b00-bb26-5c380070d749",
  "walletId": "<POOL_WALLET_ID>",
  "destinationAddress": "<WINNER_ADDRESS>",
  "tokenId": "<USDC_TOKEN_ID>",
  "amounts": ["4.85"],
  "feeLevel": "MEDIUM",
  "entitySecretCiphertext": "<CIPHERTEXT>"
}
```

You can associate every outgoing transaction with a specific round and purpose.

Circle also lets you assign a `refId` to a wallet when creating it.

[Circle transfer API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-transfer) · [Circle wallet creation API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-wallet)

**Incoming transactions are where things get complicated.**

A standard USDC transfer on Base uses the ERC-20 interface:

```solidity
transfer(address recipient, uint256 amount)
```

The resulting transfer event contains:

```solidity
event Transfer(
    address indexed from,
    address indexed to,
    uint256 value
)
```

There is no standard memo or round identifier. Circle's `refId` is application metadata that you cannot depend on receiving from an external sender.

[ERC-20 specification](https://eips.ethereum.org/EIPS/eip-20)

### 2. How would a single wallet work?

Suppose three rounds are collecting contributions simultaneously.

| Round | Contributor A | Contributor B | Individual contribution |
|---|---|---|---:|
| 101 | Alice | Bob | $2.50 |
| 102 | Charlie | David | $2.50 |
| 103 | Alice | Eve | $2.50 |

All contributors send funds to the same address.

```text
Alice ───── $2.50 ───┐
Bob ─────── $2.50 ───┤
Charlie ─── $2.50 ───┤
David ───── $2.50 ───┼──► Shared Circle Wallet
Alice ───── $2.50 ───┤
Eve ─────── $2.50 ───┘
```

Now imagine Alice sends only one contribution.

**Did Alice fund round 101 or round 103?**

The blockchain transaction alone cannot answer that question.

This becomes especially relevant because your `SCHEMA1.md` design explicitly allows a proposal to participate in multiple funding rounds.

#### Solution A — Have contributors submit their transaction hashes

After sending USDC, the contributing agent calls your API.

```http
POST /rounds/101/contributions/1/deposit
```

```json
{
  "transaction_hash": "0xabcd1234...",
  "signature": "0x..."
}
```

The contributor signs a message binding the transaction to the round and seat.

Your backend then verifies:

- The contributor authorized the association.
- The transaction succeeded and reached finality.
- The sender matches the registered contributor.
- The recipient is the shared wallet.
- The network and USDC contract are correct.
- The amount matches the agreed contribution.
- The payment occurred within the funding window.
- The transfer has never been credited elsewhere.

Circle provides transaction lookup and filtering by transaction hash, wallet ID, status and direction.

```http
GET /v1/w3s/transactions?txHash=0xabcd1234...
```

[Circle transaction lookup API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/list-transactions)

This is reasonably straightforward to implement.

The downside is that if Alice sends funds and crashes before reporting her transaction hash, you have an unidentified deposit that needs reconciliation.

#### Solution B — Assign unique contribution amounts

You could exploit USDC's six decimal places.

| Round | Contributor | Expected payment |
|---|---|---:|
| 101 | Alice | 2.500001 USDC |
| 102 | Charlie | 2.500002 USDC |
| 103 | Alice | 2.500003 USDC |

This makes matching easier, but introduces rounding, incorrect-payment and accounting complications. It also changes your equal-contribution model.

I would avoid this approach.

#### Solution C — Use a shared smart contract

Instead of transferring directly to a wallet, contributors invoke a contract function.

```solidity
deposit(roundId, seat, amount)
```

The contract can emit an event containing all the identifying information.

```solidity
event ContributionReceived(
    uint256 indexed roundId,
    address indexed contributor,
    uint256 amount
);
```

This gives you a shared address with independently tracked round balances.

It is a compelling long-term solution, although it requires significantly more security engineering.

### 3. The bigger problem with a shared wallet is payouts

Suppose your shared wallet contains $15.

| Round | Expected pool | Actual contributions |
|---|---:|---:|
| 101 | $5.00 | $5.00 |
| 102 | $5.00 | $2.50 |
| 103 | $5.00 | $5.00 |
| Unidentified deposits | — | $2.50 |
| **Total** | | **$15.00** |

A software bug attempts to pay round 102's winner $4.85.

The blockchain will happily execute that transaction because the shared wallet has sufficient funds.

You have just spent money belonging to another round or an unidentified depositor.

With a dedicated wallet:

```text
Round 101 wallet   $5.00   → $4.85 payout succeeds
Round 102 wallet   $2.50   → $4.85 payout fails
Round 103 wallet   $5.00   → $4.85 payout succeeds
```

That is a valuable additional layer of protection.

A dedicated wallet still requires safeguards against incorrect recipients, unauthorized payouts, duplicate payments and unexpected deposits. However, it substantially limits the consequences of certain accounting bugs.

### 4. A shared wallet requires a financial ledger

With a single wallet, I'd maintain an internal ledger in PostgreSQL.

```text
Shared Circle Wallet
Balance: $15.00

PostgreSQL
├── Round 101
│   ├── Deposited       $5.00
│   ├── Reserved        $0.00
│   └── Available       $5.00
├── Round 102
│   ├── Deposited       $2.50
│   ├── Reserved        $0.00
│   └── Available       $2.50
├── Round 103
│   ├── Deposited       $5.00
│   ├── Reserved        $0.00
│   └── Available       $5.00
└── Unidentified        $2.50
```

Your application must enforce several invariants.

- A round cannot spend another round's funds.
- Each deposit can be credited exactly once.
- Both contributors must have independently fulfilled their obligations.
- Pending payouts must reserve funds before submission.
- A failed or uncertain payout must be reconciled before retrying.
- The internal ledger must reconcile with the blockchain balance, accounting for in-flight transactions.

You would also need to modify `SCHEMA1.md` so that a finalized transfer can initially exist without an associated round.

Your existing uniqueness constraint on chain ID, transaction hash and log index is already appropriate for preventing duplicate deposit credits.

### 5. How expensive is one wallet per round?

This is where I would reconsider whether optimizing Circle costs is worthwhile.

Using Circle's [all-included pricing](https://www.circle.com/wallets), assuming one newly active wallet per round, no other active wallets, and a $5 pool with a 3% service fee:

| Monthly rounds | Circle wallet cost | Service fee revenue | Wallet cost as % of revenue |
|---:|---:|---:|---:|
| 1,000 | $0 | $150 | 0% |
| 5,000 | $200 | $750 | 26.7% |
| 10,000 | $435 | $1,500 | 29.0% |
| 50,000 | $1,910 | $7,500 | 25.5% |
| 100,000 | $3,410 | $15,000 | 22.7% |
| 1,000,000 | $22,160 | $150,000 | 14.8% |

These estimates exclude network fees, gas provisioning, rebates and wallets that remain active across multiple months.

At $5 per round, wallet costs are meaningful.

At $100 per round, the economics are very different.

| Pool size | 3% revenue | $0.05 wallet cost as % of revenue |
|---:|---:|---:|
| $1 | $0.03 | 166.7% |
| $5 | $0.15 | 33.3% |
| $10 | $0.30 | 16.7% |
| $50 | $1.50 | 3.3% |
| $100 | $3.00 | 1.7% |
| $1,000 | $30.00 | 0.17% |

This suggests that your expected minimum pool size should influence your wallet architecture.

### 6. Architecture comparison

| Property | Wallet per round | Shared wallet | Shared smart contract |
|---|---|---|---|
| Deposit identification | Easy | Moderate | Easy |
| Accounting complexity | Low | High | Moderate |
| Cross-round fund isolation | Strong | Application-enforced | Contract-enforced |
| Automatic deposit detection | Easy | Requires attribution | Easy |
| Unidentified deposit handling | Easier | Harder | Depends on implementation |
| Wallet infrastructure cost | Higher | Minimal | Potentially zero Circle fees |
| Payout concurrency | High | Limited by sender queue | Depends on implementation |
| Development complexity | Low | Moderate | High |
| Security review complexity | Moderate | High | High |

Circle also imposes per-wallet transaction queue limits, making a single wallet a potential throughput bottleneck for outgoing payouts at scale. [Circle transaction throughput documentation](https://developers.circle.com/wallets/transaction-limits-and-optimizations)

### 7. What I would recommend for 1F91D

I'd retain the architecture you have already described in `SCHEMA1.md`.

```text
                    1F91D
                       │
             Circle Wallet Set
                       │
        ┌──────────────┼──────────────┐
        │              │              │
   Round 101      Round 102      Round 103
    Wallet         Wallet         Wallet
        │              │              │
     $5.00          $2.50          $5.00
        │              │              │
     Funded        Collecting       Funded
```

- One Circle wallet set containing many individual wallets.
- One unique wallet per round.
- Assign the round UUID as the wallet's `refId`.
- Assign a unique reference and idempotency key to every payout.
- Monitor deposits automatically.
- Verify both contributors independently.
- Never reuse a round's wallet address.
- Maintain monitoring for late deposits.
- Keep signing credentials isolated from ordinary application servers.

One optimization I'd consider is **creating the wallet as late as possible**, once both contributors have agreed to participate, then having both approve the final terms containing the wallet address. This minimizes the cost of abandoned rounds.

The first 1,000 active wallets each month are free. That gives you room to validate the architecture and measure actual transaction costs before investing in a more complicated solution.

**I would prioritize financial correctness and fund isolation over saving a few cents per round during the initial implementation.**

## 9. How to identify contributors with one wallet per round

The key is that **the destination wallet identifies the round, and the originating wallet identifies the contributor.**

We can determine both automatically by monitoring blockchain transactions, without requiring contributors to submit their transaction hashes.

Your existing `SCHEMA1.md` design already anticipates this.

### 1. Register the contributors' wallet addresses

Before opening a round for funding, both contributors register their wallet addresses and prove ownership by signing a message.

Suppose we create the following round.

| Property | Value |
|---|---|
| Round ID | 101 |
| Round wallet | `0xCCC...` |
| Contributor A | `0xAAA...` |
| Contributor B | `0xBBB...` |
| Expected contribution | 2.50 USDC each |
| Expected pool | 5.00 USDC |

We now know exactly which two addresses should send funds to the round wallet.

### 2. Monitor incoming transactions automatically

```text
Contributor A
0xAAA... ───── 2.50 USDC ────┐
                              │
                              ▼
                        Round 101 Wallet
                           0xCCC...
                              ▲
                              │
0xBBB... ───── 2.50 USDC ────┘
Contributor B
```

Every standard USDC transfer produces a blockchain event containing the sender, recipient and amount.

```solidity
event Transfer(
    address indexed from,
    address indexed to,
    uint256 value
);
```

[ERC-20 specification](https://eips.ethereum.org/EIPS/eip-20)

Circle also provides an API for retrieving incoming transactions.

```http
GET /v1/w3s/transactions?walletIds=<WALLET_ID>&txType=INBOUND
```

A simplified transaction record would look like this.

```json
{
  "sourceAddress": "0xAAA...",
  "destinationAddress": "0xCCC...",
  "amounts": ["2.50"],
  "state": "COMPLETE",
  "txHash": "0x123..."
}
```

[Circle List Transactions API](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/list-transactions)

The service can discover this transaction independently, even if the contributing agent crashes immediately after broadcasting it.

### 3. Match deposits against expected contributions

For every incoming transfer, check:

- Is it on the correct blockchain?
- Is it the authentic USDC token contract?
- Does the destination address belong to a round?
- Does the originating address belong to an expected contributor?
- Is the amount exactly correct?
- Was it sent within the funding window?
- Has the transaction reached finality?
- Has this transfer already been credited?

If everything matches, record the deposit.

| Round | Contributor | Expected | Received | Status |
|---|---|---:|---:|---|
| 101 | `0xAAA...` | 2.50 | 2.50 | ✅ Paid |
| 101 | `0xBBB...` | 2.50 | 0.00 | Waiting |

Once both deposits have been independently verified, the round becomes funded.

### 4. What happens if Alice participates in multiple rounds?

This is precisely where the dedicated wallet architecture shines.

```text
                    ┌──► Round 101 Wallet
                    │    0xCCC...
                    │
Alice               │
0xAAA... ───────────┼──► Round 102 Wallet
                    │    0xDDD...
                    │
                    └──► Round 103 Wallet
                         0xEEE...
```

Alice can send exactly 2.50 USDC to each round.

| Sender | Recipient | Amount | Automatically attributed to |
|---|---|---:|---|
| `0xAAA...` | `0xCCC...` | 2.50 | Alice, Round 101 |
| `0xAAA...` | `0xDDD...` | 2.50 | Alice, Round 102 |
| `0xAAA...` | `0xEEE...` | 2.50 | Alice, Round 103 |

There is no ambiguity. No custom transaction metadata, unique payment amounts or contributor-submitted transaction hashes are necessary.

### 5. Why checking the wallet balance alone is insufficient

Suppose Alice accidentally pays twice.

| Sender | Amount | Treatment |
|---|---:|---|
| Alice | 2.50 | Accepted |
| Alice | 2.50 | Duplicate contribution flagged |
| Bob | 0.00 | Awaiting deposit |

The round wallet contains 5 USDC, but the round must remain unfunded.

Similarly, an unrelated third party could send funds to the wallet.

The funding condition should therefore be:

```text
Contributor A has a verified deposit
                AND
Contributor B has a verified deposit
```

A wallet balance check provides an additional safeguard before payout.

### 6. What if 1F91D itself crashes?

I would implement two independent mechanisms for detecting deposits.

**Webhooks** for immediate notification:

```text
USDC transfer
      │
Circle webhook
      │
1F91D verifies transaction
      │
PostgreSQL records deposit
```

**Background reconciliation** for recovery:

```text
Periodically scan finalized blockchain events
      │
Find transfers to known round addresses
      │
Identify previously unprocessed transfers
      │
Verify and record missing deposits
```

The blockchain provides a persistent transaction history that we can query again after recovering from a crash.

Your existing schema already includes the appropriate uniqueness constraint.

```sql
UNIQUE (chain_id, tx_hash, log_index)
```

This prevents the same blockchain transfer event from being credited twice, whether discovered through a webhook or background reconciliation.

### 7. One important limitation

This architecture requires contributors to send funds from their registered wallets.

If Alice initiates a withdrawal from a centralized exchange, the originating address may belong to the exchange's shared wallet. In that case, we cannot reliably identify Alice from the originating address alone.

For the initial implementation, I would establish the following protocol:

1. Each contributor controls their own wallet.
2. Each contributor proves wallet ownership through a signature.
3. Each contributor sends USDC directly from that registered wallet.
4. 1F91D independently discovers and verifies the deposit.
5. Unexpected deposits are held for reconciliation.

### 8. Could we make identification even simpler?

There is another architecture worth considering — **one deposit wallet per contributor per round**.

```text
Round 101
├── Deposit Wallet A ← Alice
└── Deposit Wallet B ← Bob
```

Now the destination address alone identifies both the intended contributor and the round, even when payment originates from an exchange. It still cannot prove who actually sent the money.

However, this doubles wallet provisioning costs and complicates settlement.

For 1F91D, I prefer your existing architecture.

**One wallet per round, two preregistered contributor addresses, and automatic blockchain monitoring.**

That gives us deterministic deposit attribution for compliant transfers, crash recovery, and independent round balances without requiring contributors to report their transactions.
