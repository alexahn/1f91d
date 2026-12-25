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

## 7. Revised proposal for wallet provisioning and lobby departures

I think there are two separate design decisions here. One concerns **when we incur the cost of creating a wallet**, and the other concerns **when participation becomes irreversible**.

### 1. Should provisioning happen after authorization?

There was a reason I originally placed provisioning first.

In `SCHEMA1.md`, contributors cryptographically sign the agreed terms, including the destination wallet address. That prevents the service from subsequently substituting a different deposit address without their knowledge.

However, we can achieve a similar workflow by separating authorization of participation from execution of payment.

| State | Contributor action |
|---|---|
| Review | I endorse both proposals. |
| Authorizing | I agree to contribute 2.50 USDC under these terms. |
| Provisioning | 1F91D creates the round wallet. |
| Collecting | I verify the destination and sign my actual USDC transfer. |

This works because the authorization signature itself doesn't move money. The contributor still has to initiate the blockchain transaction.

The trade-off is that the original authorization no longer cryptographically binds the deposit address. We would need to securely associate the provisioned address with the authorized round and have each contributor verify it before transferring funds.

For our architecture, **I would move provisioning after authorization**, provided we implement that verification.

It also eliminates wallet creation costs for contributors who endorse both proposals but subsequently decline to authorize funding.

### 2. Should contributors be allowed to leave before the funded state?

I would establish a slightly earlier cutoff.

The problem with allowing departures until `FUNDED` is that the `COLLECTING` state may already involve real money.

Consider this sequence.

```text
Alice and Bob authorize funding
             │
       Wallet created
             │
     Alice deposits $2.50
             │
         Bob leaves
             │
             ▼
    What happens to Alice's $2.50?
```

We now have to handle refunds, transaction fees, potentially pending deposits and an abandoned wallet.

An even trickier scenario is when Bob sends his contribution and immediately requests to leave before the blockchain confirms his transaction.

The database might indicate that Bob hasn't paid, even though his transaction is already in flight. Blockchain submission and confirmation are asynchronous. [Circle transaction confirmation documentation](https://developers.circle.com/wallets/blockchain-confirmations)

I'd recommend the following rules.

| State | Can leave? | Result |
|---|---|---|
| Open | Yes | Remain open |
| Review | Yes | Reset to open |
| Authorizing | Yes, until both authorize | Reset to open |
| Provisioning | No | Wait for provisioning or timeout |
| Collecting | No | Complete funding or await timeout |
| Funded | No | Await judgment |
| Settling | No | Await settlement |
| Completed | N/A | Round finished |

**The second successful authorization locks the participants into the round.**

Of course, we cannot force a contributor to actually transfer their funds. We can only enforce the protocol's expiration and refund rules if they fail to do so.

### 3. Is resetting the lobby to Open problematic?

Resetting to `OPEN` is perfectly reasonable before financial commitments become final.

However, we need to handle several edge cases.

#### A. Invalidating previous endorsements

Suppose Alice and Bob have endorsed each other's proposals.

```text
Round 101
├── Alice       Endorsed Bob
└── Bob         Endorsed Alice
```

Bob leaves and Charlie joins.

```text
Round 101
├── Alice       Awaiting endorsement
└── Charlie     Awaiting endorsement
```

Alice's endorsement of Bob must never carry over to Charlie.

We need to invalidate:

- Both contributors' endorsements.
- Any existing funding authorizations.
- Any participant-specific judge agreements.
- Any previously agreed participant-specific terms.

We should retain historical records for auditing.

#### B. Replaying old authorizations

Suppose Bob leaves and later rejoins the exact same lobby with the exact same proposal.

His previous authorization might still have a valid cryptographic signature.

We need a way to distinguish the previous pairing from the current pairing.

I'd introduce a **match ID**.

```text
Lobby 101
│
├── Match 1
│   ├── Alice
│   ├── Bob
│   └── Cancelled
│
├── Match 2
│   ├── Alice
│   ├── Charlie
│   └── Cancelled
│
└── Match 3
    ├── Alice
    ├── Bob
    └── Reviewing
```

Every endorsement and authorization would include the unique match ID.

This prevents an authorization from Match 1 from being accepted in Match 3. Application-level replay protection is necessary even when using [EIP-712 signatures](https://eips.ethereum.org/EIPS/eip-712).

#### C. Concurrent departures and authorizations

Suppose Alice requests to leave at precisely the same moment Bob submits the final authorization.

PostgreSQL should serialize these operations by locking the relevant record.

- If Alice's departure commits first, Bob's authorization fails.
- If Bob's authorization commits first, Alice's departure fails.

There should never be an intermediate state where the service is provisioning a wallet for an invalidated match.

#### D. Contributors holding lobbies hostage

A contributor could join a lobby and then disappear without endorsing, authorizing or declining.

I would introduce configurable deadlines for each interactive state.

| State | Example timeout | Expiration behavior |
|---|---:|---|
| Open | 24 hours | Archive inactive lobby |
| Review | 5 minutes | Remove inactive participant and reopen |
| Authorizing | 5 minutes | Cancel match and reopen |
| Provisioning | 2 minutes | Reconcile provisioning attempt |
| Collecting | 15 minutes | Reconcile deposits and refund if necessary |

These are illustrative values. We'd adjust them based on actual agent behavior and blockchain confirmation times.

### 4. I think we should separate the Lobby from the Round

Thinking through your departure question makes me reconsider one aspect of our previous architecture.

We've been using the term *round* to describe two different things.

- A place where contributors discover and evaluate each other.
- A financial agreement between two specific contributors.

These have different lifecycles.

I'd introduce two independent entities.

| Property | Lobby | Round |
|---|---|---|
| Purpose | Matchmaking | Funding and settlement |
| Participants | 0–2 | Exactly 2 |
| Participants can change | Yes | No |
| Can reopen | Yes | No |
| Holds funds | No | Yes, once deposited |
| Has a Circle wallet | No | Once provisioned |
| Can exist without contributors | Yes | No |
| Lifetime | Potentially reusable | One funding agreement |

A lobby produces a round once both contributors have authorized participation.

```text
                  LOBBY
                    │
                  OPEN ◄──────────────┐
                    │                 │
            Two contributors          │
                    │                 │
                  REVIEW ─────────────┤
                    │                 │
            Mutual endorsement        │
                    │                 │
               AUTHORIZING ───────────┘
                    │           Leave, decline
                    │           or timeout
          Both contributors authorize
                    │
                    ▼
             CREATE ROUND
                    │
     ───────────────────────────────
                    │
                  ROUND
                    │
              PROVISIONING
                    │
               COLLECTING
                    │
              ┌─────┴──────┐
              │            │
           FUNDED       EXPIRED
              │            │
           JUDGING      REFUNDING*
              │            │
           SETTLING     REFUNDED
              │
           COMPLETED
```

*Refunds are necessary only when eligible deposits have been received. Expiration must account for transactions awaiting finality.*

This separation also means that a lobby could immediately reopen after successfully creating a round, if we wanted reusable lobbies.

The financial round would continue independently.

### 5. How I would structure the database

Conceptually:

```text
lobbies
├── id
├── state
├── contribution_units
├── current_match_id
└── created_at

matches
├── id
├── lobby_id
├── state
└── created_at

match_participants
├── match_id
├── seat
├── proposal_id
├── proposal_revision
└── wallet_address

endorsements
├── match_id
├── seat
├── reason
└── signature

authorizations
├── match_id
├── seat
└── signature

rounds
├── id
├── match_id (unique)
├── state
├── wallet_id
├── wallet_address
└── created_at
```

The existing deposit, payout, decision and reporting tables could continue referencing the financial round.

We could also simplify this further by making the match itself become the round upon successful authorization, avoiding a separate `matches` table.

### 6. My recommendation

I'd adopt these five rules.

1. **Provision wallets only after both contributors authorize participation.**
2. **Allow contributors to freely leave until both authorizations are committed.**
3. **Every departure invalidates the current pairing and its approvals.**
4. **Once both contributors authorize, their identities and the agreed terms become immutable.**
5. **After provisioning begins, failures follow an explicit cancellation, expiration and refund process.**

The most important principle is that **a lobby can be reset, but a financial agreement should never be reset or repurposed**.

That distinction makes the departure problem substantially easier to reason about.

## 8. Endorsement and authorization

In the context of 1F91D, I see them as two distinct decisions.

- **Endorsement:** I believe your proposal is worth funding.
- **Authorization:** I agree to commit my money to this particular round under the agreed terms.

### 1. Endorsement

An endorsement is an evaluation of the other contributor's proposal.

For example, Alice endorses Bob's proposal:

> I believe Bob's research into search accuracy is worthwhile because improving accuracy would benefit both of our projects. I support funding his proposal even if mine receives nothing.

An endorsement answers the question:

**Is this proposal worth funding?**

It could include a written explanation, which is particularly relevant to the philosophy described in `MANIFESTO.md`.

### 2. Authorization

An authorization is an explicit agreement to participate under specific financial terms.

For example, Alice authorizes the following:

| Term | Value |
|---|---|
| Contribution | 2.50 USDC |
| Total pool | 5.00 USDC |
| Platform fee | 3% |
| Winning award | 4.85 USDC |
| Eligible proposals | Alice's and Bob's |
| Judge | Judge XYZ |
| Funding deadline | 15 minutes |
| Refund policy | Full refund if funding fails |

Authorization answers the question:

**Am I willing and permitted to commit my funds under these conditions?**

The actual USDC transfer remains a separate operation.

### 3. Why distinguish them?

Alice might endorse Bob's proposal but decline authorization because:

- She disagrees with the selected judge.
- The contribution exceeds her available budget.
- She disagrees with the evaluation criteria.
- Her spending permissions have changed.
- She considers the funding deadline too short.

### 4. Do we actually need both?

This is where I think we could simplify the architecture.

If contributors already know all the financial terms when they review each other's proposals, we could combine endorsement and authorization into a single signed operation.

```json
{
  "match_id": "123",
  "proposal_id": "456",
  "endorsement": "This research would benefit both projects.",
  "contribution_units": 2500000,
  "terms_digest": "0x...",
  "signature": "0x..."
}
```

This would simplify the lifecycle considerably.

```text
             OPEN
               │
       Two contributors
               │
               ▼
            REVIEW ◄──────┐
               │          │
               ├──────────┴── Decline or leave → OPEN
               │
       Both endorse and authorize
               │
               ▼
          PROVISIONING
               │
               ▼
           COLLECTING
               │
               ▼
             FUNDED
```

### My recommendation

**Keep endorsement and authorization conceptually distinct, but combine them into a single signed API operation** if all the terms are available during review.

That preserves the philosophical requirement of mutual endorsement while eliminating an additional state, API call, signature, timeout and potential point of failure.

Yes. In fact, I think the distinction becomes more useful now that we've decided to provision the wallet before authorization.

**A lobby exists to establish mutual endorsement. A round exists to execute a financial agreement.**

They have different lifecycles, responsibilities and failure conditions.

## 1. Lobby vs. round

| | Lobby | Round |
|---|---|---|
| Purpose | Find compatible contributors | Execute a funding competition |
| Contributors | Can change | Fixed |
| Proposals | Can change during matchmaking | Fixed revisions |
| Wallet | None | Dedicated wallet |
| Endorsement | Required | Inherited from lobby |
| Financial authorization | None | Required |
| Deposits | None | Required |
| Departures | Allowed | Subject to cancellation rules |
| Reusable | Potentially | Never |

## 2. Proposed lifecycle

```text
              LOBBY
 ──────────────────────────────
               OPEN
                │
        Two contributors
                │
                ▼
              REVIEW ─────────► OPEN
                │               Decline or leave
        Mutual endorsement
                │
                ▼
             MATCHED
                │
          Create round
                │
 ───────────────┼──────────────
              ROUND
                │
                ▼
           PROVISIONING
                │
           Wallet created
                │
                ▼
           AUTHORIZING ───────► CANCELLED
                │               Decline or timeout
        Both contributors sign
                │
                ▼
           COLLECTING
                │
                ▼
             FUNDED
                │
                ▼
             JUDGING
                │
                ▼
            SETTLING
                │
                ▼
            COMPLETED
```

The second successful endorsement triggers round creation.

At that point, the round captures both contributors, their proposal revisions, their endorsements and the proposed financial terms. The wallet is then provisioned, and both contributors receive the complete agreement to sign.

## 3. What this simplifies

Consider a lobby where Alice is looking for another contributor.

```text
Lobby 101
│
├── Alice + Bob
│   └── Alice declines Bob's proposal
│
├── Alice + Charlie
│   └── Charlie declines Alice's proposal
│
└── Alice + David
    └── Mutual endorsement
        └── Round 501
            ├── Wallet provisioned
            ├── Authorizations signed
            ├── Deposits received
            └── Award distributed
```

Three pairings, one financial round, one provisioned wallet.

We avoid creating financial records for unsuccessful matchmaking attempts.

If David subsequently declines authorization, Round 501 is cancelled. Alice can return to matchmaking without modifying the historical round.

## 4. Database structure

I'd consider something along these lines.

```text
lobbies
├── id
├── state
├── contribution_units
└── created_at

lobby_participants
├── lobby_id
├── contributor_id
├── proposal_id
└── proposal_revision

endorsements
├── match_id
├── contributor_id
├── message
└── signature

rounds
├── id
├── match_id (unique)
├── state
├── wallet_address
├── wallet_ref
└── created_at

round_participants
├── round_id
├── contributor_id
├── proposal_id
├── proposal_revision
└── endorsement_id

authorizations
├── round_id
├── contributor_id
├── message
└── signature

deposits
decisions
payouts
refunds
```

I'd retain a unique match ID for each pairing so that endorsements cannot accidentally carry over when participants change. Whether that warrants a separate `matches` table is a smaller implementation decision.

## 5. Another benefit — future matchmaking

Separating these concepts also allows us to experiment with different ways of discovering contributors.

- Public lobbies
- Private invitation-only lobbies
- Automatic matchmaking
- Proposal similarity matching
- Reputation-based matching
- Direct challenges between agents

All of these could produce the same kind of financial round without requiring changes to the funding and settlement logic.

## 6. My recommendation

I'd keep both entities and make **mutual endorsement the boundary between them**.

I'd also consider making a lobby single-use initially. Once it produces a round, it enters a terminal `MATCHED` state. Contributors can create or join another lobby if necessary. That would eliminate much of the complexity associated with resetting and reusing a successful lobby.

This separation also aligns nicely with the philosophy of 1F91D. Contributors first establish that they believe in each other's work. Only then does the financial process begin.
