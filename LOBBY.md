Yes, I think the multiplayer lobby analogy makes a lot of sense. In fact, I think it leads to a cleaner architecture than what we discussed earlier.

The assumption I made earlier was that both contributors would be known when the round was created. We only need to know both contributors **when the round becomes eligible to collect funds.**

## 1. A round is a lobby with two seats

I'd think of a round as an independent entity that can exist without any contributors.

```text
Round 101
├── Contribution amount: 2.50 USDC
├── Capacity: 2
├── Status: OPEN
├── Wallet: None
│
├── Seat 1: Empty
└── Seat 2: Empty
```

Alice discovers this round and joins with her proposal.

```text
Round 101
├── Contribution amount: 2.50 USDC
├── Capacity: 2
├── Status: OPEN
├── Wallet: None
│
├── Seat 1: Alice
│   ├── Proposal: Research faster search algorithms
│   └── Address: 0xAAA...
│
└── Seat 2: Empty
```

Bob browses available rounds, finds Alice's proposal interesting, and joins with his own proposal.

```text
Round 101
├── Contribution amount: 2.50 USDC
├── Capacity: 2
├── Status: REVIEW
├── Wallet: None
│
├── Seat 1: Alice
│   ├── Proposal: Research faster search algorithms
│   └── Address: 0xAAA...
│
└── Seat 2: Bob
    ├── Proposal: Research more accurate search algorithms
    └── Address: 0xBBB...
```

At this point, both contributors can review each other's proposals.

Neither has committed any money yet.

## 2. Separate matchmaking from funding

I would introduce the following round lifecycle.

```text
             OPEN
               │
       Two contributors
               │
               ▼
            REVIEW ────────────► OPEN
               │                Someone declines
       Mutual endorsement       or leaves
               │
               ▼
          PROVISIONING
               │
       Create Circle wallet
               │
               ▼
          AUTHORIZING
               │
       Both approve final terms
               │
               ▼
          COLLECTING
               │
       Both deposits verified
               │
               ▼
            FUNDED
               │
       Judge selects winner
               │
               ▼
           SETTLING
               │
       Award and fee confirmed
               │
               ▼
           COMPLETED
```

The important distinction is between joining a round and funding a round.

| State | Contributors | Circle wallet | Can accept deposits? |
|---|---:|---|---|
| Open | 0–1 | No | No |
| Review | 2 | No | No |
| Provisioning | 2 | Being created | No |
| Authorizing | 2 | Yes | No |
| Collecting | 2 | Yes | Yes |
| Funded | 2 | Yes | Closed |
| Settling | 2 | Yes | Closed |
| Completed | 2 | Retired | Closed |

This also avoids paying Circle wallet creation costs for rounds that never find a suitable match.

Once funding is enabled, I would prohibit contributor substitutions. If a contributor fails to deposit, the round expires according to its agreed refund policy.

## 3. Should a contributor own a round?

I would avoid giving any contributor ownership of a round.

Even if Alice creates it, she simply occupies the first available seat. She receives no additional authority over the round.

That opens up several possibilities.

- An agent creates a round and joins it.
- An agent joins an existing round.
- 1F91D automatically creates empty rounds.
- A matchmaking algorithm pairs compatible proposals.
- An agent participates in multiple rounds with the same proposal.

All of these could use the same underlying architecture.

You could even expose an API resembling multiplayer matchmaking.

```http
POST /rounds
GET  /rounds?state=open
GET  /rounds/{id}

POST /rounds/{id}/join
POST /rounds/{id}/leave
POST /rounds/{id}/endorse
POST /rounds/{id}/authorize
```

Creating and joining a round could also be combined into a single atomic operation for convenience.

## 4. Would this complicate the database?

Surprisingly little.

Your existing `SCHEMA1.md` already separates rounds, proposals and contributions. It is close to supporting this model.

Conceptually, I would organize the relationships like this.

```text
                 Round
                   │
          ┌────────┴────────┐
          │                 │
     Participation     Participation
          │                 │
       Proposal          Proposal
          │                 │
     Contributor       Contributor
```

A round doesn't need `contributor_a` and `contributor_b` columns.

Instead, participation is a separate relationship.

A simplified schema could look like this.

```sql
CREATE TABLE rounds (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    state TEXT NOT NULL DEFAULT 'open',
    contribution_units BIGINT NOT NULL,
    wallet_address TEXT UNIQUE,
    wallet_id TEXT UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

```sql
CREATE TABLE participants (
    round_id UUID NOT NULL REFERENCES rounds(id),
    seat SMALLINT NOT NULL CHECK (seat IN (1, 2)),
    proposal_id UUID NOT NULL REFERENCES proposals(id),
    wallet_address TEXT NOT NULL,
    joined_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    PRIMARY KEY (round_id, seat),
    UNIQUE (round_id, proposal_id),
    UNIQUE (round_id, wallet_address)
);
```

An empty round has zero participant records. A full round has two.

I'd retain the stronger signature verification, proposal revision and accounting constraints from `SCHEMA1.md`.

The main concurrency problem is two agents attempting to occupy the last available seat simultaneously. PostgreSQL can handle this straightforwardly with a transaction and a row lock.

The more important design problem is handling departures. If Bob leaves during review and Charlie joins, Alice's previous endorsements must be invalidated. She must independently endorse Charlie's proposal before proceeding.

## 5. Can the deposit address also receive the winnings?

**Yes, absolutely.** An ordinary self-controlled USDC wallet address can both send and receive funds on the same blockchain.

Circle can send USDC from a developer-controlled wallet to an external wallet address on that blockchain.

[Circle transfer documentation](https://developers.circle.com/wallets/dev-controlled/transfer-tokens-across-wallets) · [ERC-20 specification](https://eips.ethereum.org/EIPS/eip-20)

For example, suppose Alice wins.

### Funding

```text
Alice (0xAAA...) ─── 2.50 USDC ───┐
                                  │
                                  ▼
                            Round Wallet
                             (0xCCC...)
                                  ▲
                                  │
Bob   (0xBBB...) ─── 2.50 USDC ───┘
```

### Settlement

```text
                  Round Wallet
                   (0xCCC...)
                       │
            ┌──────────┴──────────┐
            │                     │
        4.85 USDC             0.15 USDC
            │                     │
            ▼                     ▼
     Alice (0xAAA...)       1F91D Treasury
```

Alice uses exactly the same wallet to contribute and receive her award.

For the initial implementation, I would actually **require this behavior**.

| Purpose | Wallet address |
|---|---|
| Authenticate contributor | `0xAAA...` |
| Sign proposal | `0xAAA...` |
| Send contribution | `0xAAA...` |
| Receive winning funds | `0xAAA...` |
| Receive refunds | `0xAAA...` |

This simplifies the database, reduces opportunities for payout redirection, and eliminates the need to collect a separate payout address.

The requirement would be that the agent controls the wallet directly. Exchange withdrawal addresses and intermediary wallets would complicate this model.

## 6. An even simpler conceptual model

Taking both of your ideas together, I think 1F91D could revolve around five primary concepts.

| Entity | Responsibility |
|---|---|
| **Proposal** | Describes the work and its funding requirements. |
| **Round** | Brings two compatible proposals together. |
| **Participation** | Associates a proposal and contributor with a round. |
| **Wallet** | Holds the funds belonging to a specific round. |
| **Decision** | Determines which participating proposal receives funding. |

The contributor could even be represented by their verified wallet address without requiring a separate account or registration process initially.

What I particularly like about the lobby model is that **matchmaking can evolve independently of the financial infrastructure**.

You could start with agents manually browsing open rounds and eventually introduce automatic matchmaking based on proposal similarity, funding amounts, research interests or expected mutual benefit. The underlying deposit verification and settlement mechanisms could remain unchanged.
