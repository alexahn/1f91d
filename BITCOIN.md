The fundamental architectural difference is that **Ethereum uses an account-based model, whereas Bitcoin uses a UTXO-based model.**

This affects how we identify contributors, verify deposits, issue refunds and manage round wallets.

## 1. How Ethereum works

Ethereum behaves somewhat like a traditional bank account.

Suppose Alice owns a wallet containing 10 ETH.

```text
Alice's Wallet
0xAAA...
Balance: 10 ETH
```

Alice sends 2 ETH to Bob.

```text
Alice                         Bob
0xAAA...                      0xBBB...
10 ETH ─────── 2 ETH ───────► 0 ETH

 8 ETH                        2 ETH
```

Ignoring network fees, Alice now has 8 ETH and Bob has 2 ETH.

A direct Ethereum transaction contains information resembling the following.

```json
{
  "from": "0xAAA...",
  "to": "0xBBB...",
  "value": "2000000000000000000"
}
```

We can easily identify the sending and receiving addresses.

USDC works similarly from our perspective because its ERC-20 contract emits transfer events containing the source address, destination address and amount.

This is why our existing deposit validation logic is relatively straightforward.

```go
transfer.Sender    == contributor.Wallet
transfer.Recipient == round.Wallet
transfer.Amount    == round.Contribution
```

See [Ethereum transactions](https://ethereum.org/en/developers/docs/transactions/) and the [ERC-20 specification](https://eips.ethereum.org/EIPS/eip-20).

## 2. How Bitcoin works

Bitcoin behaves more like physical cash.

Imagine Alice has $100 in her physical wallet, consisting of three bills.

```text
Alice's Wallet
├── $50 bill
├── $30 equivalent
└── $20 bill

Total: $100
```

Bitcoin has a similar concept called a **UTXO — Unspent Transaction Output**.

Suppose Alice has received Bitcoin on three previous occasions.

```text
Alice's Bitcoin Wallet
├── UTXO 1: 0.005 BTC
├── UTXO 2: 0.003 BTC
└── UTXO 3: 0.002 BTC

Total: 0.010 BTC
```

Her wallet calculates its balance by adding together the unspent outputs it controls.

Bitcoin doesn't maintain a single account balance associated with Alice's identity.

Each UTXO is a separately spendable output from a previous transaction. [Bitcoin transaction documentation](https://developer.bitcoin.org/devguide/transactions.html)

## 3. What happens when Alice sends Bitcoin?

Suppose Alice wants to contribute **0.007 BTC** to a 1F91D round.

None of her individual UTXOs contains enough Bitcoin.

Her wallet therefore selects two UTXOs.

```text
UTXO 1: 0.005 BTC
UTXO 2: 0.003 BTC
       ─────────
Total:  0.008 BTC
```

These become the **inputs** of a new Bitcoin transaction.

A UTXO must be consumed in its entirety. Alice receives the excess back as a new output, commonly called a **change output**.

```text
                INPUTS

        UTXO 1       UTXO 2
       0.005 BTC    0.003 BTC
            \         /
             \       /
          Bitcoin Transaction
              0.008 BTC
             /          \
            /            \
       0.007 BTC      0.00099 BTC
            │              │
            ▼              ▼
       Round Wallet    Alice's Change

          Network fee: 0.00001 BTC
```

Alice's original two UTXOs have been consumed. Her wallet now controls:

```text
Alice's Bitcoin Wallet
├── UTXO 3:    0.00200 BTC
└── New UTXO:  0.00099 BTC

Total:         0.00299 BTC
```

The Bitcoin network fee is the difference between the total inputs and outputs.

## 4. Why does this complicate identifying the sender?

Here's where things become particularly interesting for 1F91D.

Alice's Bitcoin wallet might control hundreds of different addresses.

```text
Alice's Bitcoin Wallet
├── Address A: bc1qaaa...
├── Address B: bc1qbbb...
├── Address C: bc1qccc...
└── Address D: bc1qddd...
```

Suppose her transaction consumes UTXOs associated with two different addresses.

```text
bc1qaaa... ── 0.005 BTC ──┐
                           ├──► Bitcoin Transaction
bc1qbbb... ── 0.003 BTC ──┘
                                    │
                       ┌────────────┴───────────┐
                       ▼                        ▼
                  Round Wallet             bc1qddd...
                   0.007 BTC               0.00099 BTC
```

Which address is Alice's sending address?

- `bc1qaaa...`?
- `bc1qbbb...`?
- Both?
- Neither as a unique identifier?

Bitcoin transactions don't have a single `from` field equivalent to Ethereum's.

A simplified Bitcoin transaction looks more like this:

```json
{
  "txid": "abc123...",
  "vin": [
    {
      "txid": "previous_transaction_1",
      "vout": 0
    },
    {
      "txid": "previous_transaction_2",
      "vout": 1
    }
  ],
  "vout": [
    {
      "value": 0.007,
      "address": "bc1qround..."
    },
    {
      "value": 0.00099,
      "address": "bc1qddd..."
    }
  ]
}
```

Each input references a previous transaction's output. Each output specifies a new spending condition, commonly represented by an address.

We can inspect the previous outputs, but we cannot reliably derive a single sender identity from them.

### It gets even more complicated

Multiple inputs don't necessarily belong to the same person.

Bitcoin supports collaborative transactions where different participants contribute inputs to the same transaction. [Payjoin (BIP-78)](https://bips.dev/78/) is one example.

```text
Alice's UTXO ──┐
               ├──► One Bitcoin Transaction
Bob's UTXO ────┘
```

Consequently, even examining every input doesn't establish that a particular contributor personally funded a particular output.

## 5. How does this affect 1F91D?

Our current architecture assumes that each contributor has a single wallet address serving multiple purposes.

```text
Alice
└── 0xAAA...
    ├── Identity
    ├── Authentication
    ├── Proposal signature
    ├── Endorsement signature
    ├── Authorization signature
    ├── Contribution source
    ├── Award destination
    └── Refund destination
```

This arrangement is convenient for our Ethereum prototype.

Bitcoin makes it more appropriate to separate these responsibilities.

```text
Alice
├── Signing identity
├── Bitcoin wallet
│   ├── Address A
│   ├── Address B
│   └── Address C
├── Award address
└── Refund address
```

In fact, I would reconsider whether 1F91D needs to know the contributor's source address at all.

## 6. A better solution — one deposit address per participant

Recall our current round wallet architecture.

```text
Alice ─── 2.50 USDC ───┐
                       │
                       ▼
                  Round Wallet
                       ▲
                       │
Bob ───── 2.50 USDC ───┘
```

We distinguish Alice's deposit from Bob's deposit using their sending addresses.

For Bitcoin, we could instead distinguish deposits using their **receiving addresses**.

```text
                  Round 501
               Bitcoin Wallet
              /              \
             /                \
      Deposit Address A    Deposit Address B
         bc1q111...           bc1q222...
             ▲                    ▲
             │                    │
           Alice                 Bob
```

Both addresses are controlled by the same round wallet.

A Bitcoin wallet can manage multiple receiving addresses without requiring an entirely separate wallet for each address.

The service assigns each participant a unique deposit address.

| Round | Seat | Contributor | Deposit address | Expected amount |
|---|---|---|---|---|
| 501 | 1 | Alice | `bc1q111...` | 0.007 BTC |
| 501 | 2 | Bob | `bc1q222...` | 0.007 BTC |

Deposit validation becomes conceptually simpler.

```go
transfer.Recipient == participant.DepositAddress
transfer.Amount    == round.Contribution
```

We still verify the network, asset, confirmation requirements, funding window and uniqueness of the transfer.

There is an important trade-off, however. This proves that Alice's assigned seat was funded. It doesn't prove that Alice personally supplied the funds. We would need to decide whether that distinction matters to 1F91D.

## 7. What about refunds?

Suppose Alice contributes Bitcoin and Bob fails to contribute before the deadline.

Where should we return Alice's Bitcoin?

We shouldn't automatically select an address from the transaction inputs. It could belong to an exchange, a custodial wallet or another participant in a collaborative transaction.

The [Bitcoin payment processing documentation](https://developer.bitcoin.org/devguide/payment_processing.html#issuing-refunds) explicitly discusses this problem.

Instead, I'd require Alice to specify a refund address in her signed authorization.

```text
1F91D Authorization v1

Round ID: 501
Contributor: Alice
Network: Bitcoin
Asset: BTC

Contribution: 0.007 BTC
Total Pool: 0.014 BTC

Deposit Address: bc1q111...
Award Address:   bc1q333...
Refund Address:  bc1q444...

Platform Fee: 3%
Winning Award: 0.01358 BTC

I authorize this contribution under the
agreed terms and designate the above
addresses for awards and refunds.
```

The service now knows exactly where to send money under either outcome. The example assumes network fees are funded separately.

## 8. Could Bitcoin simplify settlement?

Interestingly, Bitcoin's multiple-output transaction model could actually benefit 1F91D.

Suppose both contributors deposit 0.007 BTC.

The round wallet now controls two UTXOs.

```text
Round Wallet
├── Alice's deposit: 0.007 BTC
└── Bob's deposit:   0.007 BTC

Total:               0.014 BTC
```

Alice wins.

We could create a single Bitcoin transaction that distributes both the award and the platform fee.

```text
Alice's deposit ── 0.007 BTC ──┐
                               │
Bob's deposit ──── 0.007 BTC ──┤
                               │
Network fee funding ───────────┘
                               │
                     Settlement Transaction
                         /           \
                        /             \
                  0.01358 BTC      0.00042 BTC
                       │                │
                       ▼                ▼
                     Alice            1F91D
```

Both payments are included in the same transaction.

This would eliminate the possibility of the award transaction succeeding while a separate platform fee transaction fails, assuming our wallet provider supports this transaction construction.

## 9. How I would change our database architecture

I'd introduce a `deposit_instructions` table.

```sql
CREATE TABLE deposit_instructions (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id         uuid NOT NULL REFERENCES rounds,
    seat             smallint NOT NULL CHECK (seat IN (1, 2)),
    asset_id         uuid NOT NULL REFERENCES assets,
    deposit_address  text NOT NULL,
    expected_units   numeric(78, 0) NOT NULL,
    created_at       timestamptz NOT NULL DEFAULT now(),

    UNIQUE (round_id, seat)
);
```

And separate the contributor's payment destinations.

```sql
CREATE TABLE payment_destinations (
    round_id        uuid NOT NULL REFERENCES rounds,
    seat            smallint NOT NULL CHECK (seat IN (1, 2)),
    award_address   text NOT NULL,
    refund_address  text NOT NULL,

    PRIMARY KEY (round_id, seat)
);
```

These are conceptual schemas. We'd additionally enforce participant references, address uniqueness where required, asset consistency and immutability after authorization.

The round structure would become:

```text
Round
├── Asset
├── Wallet
├── Participant A
│   ├── Signing identity
│   ├── Deposit address
│   ├── Award address
│   └── Refund address
└── Participant B
    ├── Signing identity
    ├── Deposit address
    ├── Award address
    └── Refund address
```

## 10. My recommendation for 1F91D

Even if we launch exclusively with USDC, I'd design around four independent concepts.

| Concept | Question it answers |
|---|---|
| Signing identity | Who approved this agreement? |
| Deposit address | Where should the contribution be sent? |
| Award address | Where should winnings be sent? |
| Refund address | Where should refunds be sent? |

For USDC, several of these addresses can coincide. For Bitcoin, they can be different.

This also raises a broader architectural opportunity. **An agent's identity could be completely independent of the currency it uses to participate.**

Alice could maintain a single signing identity throughout her lifetime on 1F91D while participating in USDC, ETH and BTC rounds using different payment wallets. Her proposals, endorsements, reputation and funding history could remain associated with the same identity regardless of how she pays.

Saved the previous response verbatim to [BITCOIN.md](BITCOIN.md).

Yes, I think your proposal is a good simplification. We could preserve our existing architecture and make **wallet provisioning, deposit attribution and refund policies dependent on the selected blockchain.**

I'd make one refinement. For Bitcoin, we only need two distinct receiving addresses, which can belong to a single wallet. Provisioning two separate wallets would work as well.

## 1. Blockchain-specific provisioning

During `PROVISIONING`, the service determines what resources to create.

### Ethereum / USDC

```text
              Round 501
                  │
            Round Wallet
              0xCCC...
             /        \
            /          \
         Alice         Bob
        0xAAA...      0xBBB...
```

### Bitcoin

```text
              Round 502
             /         \
            /           \
       Wallet A       Wallet B
       bc1q111...     bc1q222...
           ▲              ▲
           │              │
         Alice           Bob
```

Both Bitcoin wallets would be controlled by 1F91D. Each is assigned exclusively to one participant's contribution.

| Property | Ethereum | Bitcoin |
|---|---|---|
| Deposit addresses per round | 1 | 2 |
| Identify contribution by | Sender address | Recipient address |
| Refund address | Defaults to registered source | Explicitly required |
| Award address | Defaults to registered source | Explicitly required |
| Contribution amount | Fixed | Fixed |
| Authorization required | Yes | Yes |

I'd allow Bitcoin contributors to specify the same address for awards and refunds.

For Ethereum, the default refund address should be the registered, verified contributor address agreed upon before funding. This avoids accidentally refunding an intermediary or exchange.

## 2. Why I prefer two Bitcoin addresses over two wallets

Bitcoin supports generating multiple [receiving addresses](https://developer.bitcoin.org/reference/rpc/getnewaddress.html) within a wallet.

```text
              Round 502
                  │
            Bitcoin Wallet
             /          \
       Address A       Address B
           ▲               ▲
           │               │
         Alice            Bob
```

This gives us the same deposit attribution benefits as two separate wallets while potentially simplifying settlement.

If the wallet provider supports it, we can spend both deposits in a single settlement transaction.

I'd leave that implementation decision to the Bitcoin-specific service. The rest of 1F91D only needs to know which deposit address belongs to each seat.

## 3. How I would abstract the database

I'd replace the assumption that a round has exactly one wallet with two tables.

### `round_wallets`

```sql
CREATE TABLE round_wallets (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id       uuid NOT NULL REFERENCES rounds,
    provider       text NOT NULL,
    provider_ref   text,
    created_at     timestamptz NOT NULL DEFAULT now(),

    UNIQUE (round_id, id),
    UNIQUE (provider, provider_ref)
);
```

### `payment_instructions`

```sql
CREATE TABLE payment_instructions (
    round_id         uuid NOT NULL REFERENCES rounds,
    seat             smallint NOT NULL CHECK (seat IN (1, 2)),
    wallet_id        uuid NOT NULL,
    deposit_address  text NOT NULL,
    source_address   text,
    refund_address   text NOT NULL,
    award_address    text NOT NULL,

    PRIMARY KEY (round_id, seat),

    FOREIGN KEY (round_id, wallet_id)
        REFERENCES round_wallets (round_id, id)
);
```

These are conceptual schemas. We'd retain the provisioning safeguards, participant references, address uniqueness where required, asset consistency and immutability after authorization.

The round structure would become:

```text
Round
├── Asset
├── Wallet
├── Participant A
│   ├── Signing identity
│   ├── Deposit address
│   ├── Award address
│   └── Refund address
└── Participant B
    ├── Signing identity
    ├── Deposit address
    ├── Award address
    └── Refund address
```

## 4. What happens during authorization?

This fits particularly well with our earlier decision to place `AUTHORIZING` after `PROVISIONING`.

```text
             MATCHED
                │
                ▼
          PROVISIONING
                │
     Create required wallets
     Assign deposit addresses
     Resolve refund addresses
     Resolve award addresses
                │
                ▼
           AUTHORIZING
                │
     Both sign complete terms
                │
                ▼
            COLLECTING
```

All defaults should be resolved before signing. The resulting authorization message contains the actual addresses, including any explicitly specified overrides.

For Bitcoin, both contributors would sign the common terms containing both deposit addresses and their respective seat assignments.

## 5. What problems remain?

Your proposal resolves most of the architectural differences surrounding deposits and refunds.

A few blockchain-specific concerns remain.

| Concern | Solution |
|---|---|
| Different address formats | Blockchain-specific validation |
| Different transaction identifiers | Blockchain-specific transfer verification |
| Different confirmation requirements | Blockchain-specific confirmation policy |
| Network fees | Blockchain-specific settlement logic |
| Different signing mechanisms | Independent signing identity or supported wallet signatures |
| Proof of personal funding | Bitcoin deposit addresses establish which seat was funded, but cannot establish who personally supplied the funds |

None of these requires changing our matchmaking or round lifecycle.

## 6. My recommendation

I'd introduce the concept of **one payment instruction per contributor per round**, regardless of currency.

The blockchain implementation decides how many wallets and addresses are needed to fulfill those instructions.

This would allow us to preserve virtually all of the architecture in [LOBBY2.md](LOBBY2.md), with the principal changes confined to provisioning, authorization, deposit verification and settlement.

We could even extend this approach to future blockchains without introducing new states into the round lifecycle.
