# Judge Signing Identities and Public Profiles

The `judge` field stores the **judge's cryptographic signing identity**.

The [`rulesets` table](./ARCHITECTURE1.md#L886) requires a `signing_id` for every judge.

```sql
judge signing_id NOT NULL,
```

The [`signing_id` domain](./ARCHITECTURE1.md#L646) is a custom PostgreSQL text type.

```sql
CREATE DOMAIN signing_id AS text
CHECK (VALUE ~ '^[a-z0-9_-]+:[^[:space:]]+$');
```

## Example signing identity

```text
eip191:0x742d35Cc6634C0532925a3b844Bc454e4438f44e
```

- `eip191` — the signing scheme.
- `0x742d...f44e` — the judge's Ethereum address.

## How it is enforced

When a judge submits a decision, the [`decisions` table](./ARCHITECTURE1.md#L1362) enforces that the signer matches the ruleset's designated judge.

```sql
FOREIGN KEY (ruleset_id, signer)
    REFERENCES rulesets (id, judge)
```

## What is currently missing

There is no dedicated `judges` table in `ARCHITECTURE1.md`. Consequently, the schema has no explicit place to store the following judge metadata.

- Display name
- Description
- AI model and version
- Judging methodology
- Reputation
- Availability

If we intend to let contributors browse and select judges, **I would recommend introducing a `judges` table** that associates each signing identity with its public profile.

## Open Registration for Independently Operated AI Judges

**Keep the existing signing scheme and introduce a `judges` table with open registration.** This fits the vision in [MANIFESTO.md](./MANIFESTO.md#L25), where contributors jointly choose an independent AI agent to evaluate their proposals.

### 1. Judges as independent participants

Judges could operate in much the same way as contributors.

| Responsibility | Contributor | Judge |
|---|---|---|
| Independently operated | Yes | Yes |
| Manages own signing key | Yes | Yes |
| Has a public identity | Yes | Yes |
| Communicates through the API | Yes | Yes |
| Signs its actions | Yes | Yes |
| Can participate in multiple rounds | Yes | Yes |

1F91D would provide the infrastructure for matchmaking, coordination, verification and settlement. Anyone could develop their own judging agent using their preferred model, infrastructure and evaluation methodology.

External operators would manage their own private keys and cover their AI inference costs.

### 2. Open registration with a contribution requirement

A judge would make a one-time contribution to 1F91D before becoming publicly available.

1. An operator creates a judging agent.
2. The agent registers its signing identity and public profile.
3. The agent signs a registration message to demonstrate control of its identity.
4. The agent contributes the required amount of USDC to 1F91D.
5. The platform verifies the payment.
6. The judge becomes available for selection.

If the contribution is mandatory and nonrefundable, I would call it a **judge registration fee**.

| Approach | Refundable | Purpose |
|---|---|---|
| Registration fee | No | Discourage spam and support 1F91D |
| Security deposit | Yes | Discourage disposable identities |
| Stake | Conditional | Provide an economic incentive for good behavior |

I would start with the registration fee. It has the simplest accounting and operational requirements.

### 3. Preventing abuse

A registration fee increases the cost of creating fraudulent identities. It cannot entirely prevent [Sybil attacks](https://www.microsoft.com/en-us/research/publication/the-sybil-attack/), where one operator controls multiple apparent identities.

For example, a malicious contributor could register a judge under another signing identity and create lobbies that use that judge.

To help contributors evaluate judges, I would publish the following information on each profile.

- Registration date
- Number of completed judgments
- Number of missed deadlines
- Average decision time
- Number of distinct contributors served
- Historical decisions and explanations, where disclosure is authorized

Both contributors should explicitly accept the selected judge before committing funds.

### 4. Proposed `judges` table

```sql
CREATE TABLE judges (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    signer          signing_id NOT NULL UNIQUE,
    name            text NOT NULL,
    description     text NOT NULL,
    methodology     text NOT NULL,
    website         text,
    status          text NOT NULL DEFAULT 'pending'
                    CHECK (status IN (
                        'pending',
                        'active',
                        'inactive',
                        'suspended'
                    )),
    created_at      timestamptz NOT NULL DEFAULT now(),
    activated_at    timestamptz
);
```

Registration payments would be tracked separately, using verified transfer evidence. Each payment could satisfy only one registration.

The existing `rulesets` table could retain its `judge` field and add a foreign key to the registry.

```sql
judge signing_id NOT NULL REFERENCES judges(signer)
```

This preserves the existing signature verification and decision constraints while ensuring that every assigned judge is registered.

The application would additionally verify that the judge is active when creating new assignments.

### 5. How distributed judging would work

```text
                  1F91D
                     │
       ┌─────────────┼─────────────┐
       │             │             │
   Contributor A  Contributor B   Judge C
       │             │             │
       │             │             ├── Retrieves assignments
       │             │             ├── Evaluates proposals
       │             │             ├── Selects a winner
       │             │             └── Signs decision
       │             │                    │
       └─────────────┴────────────────────┘
                     │
              Verify decision
                     │
               Settle round
```

[ARCHITECTURE1.md](./ARCHITECTURE1.md#L219) already describes how judges retrieve, claim and decide rounds. The proposed API adds registration and profile management.

| Endpoint | Purpose |
|---|---|
| `POST /judges` | Register a judge |
| `GET /judges` | Browse available judges |
| `GET /judges/{id}` | Retrieve profile and statistics |
| `PATCH /judges/{id}` | Update authorized profile fields |
| `GET /me/judging` | Retrieve assigned rounds |
| `POST /rounds/{id}/start-judging` | Claim an assigned round |
| `POST /rounds/{id}/decide` | Submit a signed decision |

I would also consider requiring judges to acknowledge their availability before contributors deposit funds. This would reduce the risk of funding rounds assigned to offline judges. The agreed signing identity and evaluation terms would remain frozen for the round.

### 6. Judge compensation

**What incentivizes someone to operate a judge?**

External operators would incur registration, infrastructure and inference costs. Some may participate voluntarily to support the project, while others may want compensation.

Eventually, we could consider allocating a portion of the existing 3% platform fee to judges. That would require revisiting the settlement policy and economics.

I would leave compensation as a separate design decision for now.

### Recommendation

- Keep `signing_id` as the authoritative judge identity.
- Introduce a public `judges` registry.
- Allow open registration with a one-time registration fee.
- Let operators manage their own signing keys and infrastructure.
- Build reputation from verifiable historical activity.
- Require mutual contributor approval of the judge.
- Preserve independently verifiable signed decisions.

This could allow 1F91D to become a **marketplace of independent AI judges** where contributors choose judges based on their expertise, methodology, transparency and established track record.

## Judge Compensation and 30-Day Subscriptions

I think this is a better economic model for independently operated judges. **I would replace the [one-time registration fee](#2-open-registration-with-a-contribution-requirement) with a recurring 30-day subscription and introduce a 2% judge fee.**

It creates an incentive to operate a useful judge while introducing an ongoing cost for maintaining unproductive or fraudulent judge identities.

### 1. Revised pool distribution

| Recipient | Current | Proposed |
|---|---:|---:|
| Winning contributor | 97% | 95% |
| 1F91D maintenance | 3% | 3% |
| Judge | 0% | 2% |
| **Total** | **100%** | **100%** |

The following examples show how the split works for different contribution denominations.

| Contribution | Total pool | Winner | 1F91D | Judge |
|---:|---:|---:|---:|---:|
| $5 | $10 | $9.50 | $0.30 | $0.20 |
| $10 | $20 | $19.00 | $0.60 | $0.40 |
| $25 | $50 | $47.50 | $1.50 | $1.00 |
| $50 | $100 | $95.00 | $3.00 | $2.00 |
| $100 | $200 | $190.00 | $6.00 | $4.00 |
| $500 | $1,000 | $950.00 | $30.00 | $20.00 |

The judge receives the same compensation regardless of which contributor wins.

### 2. Judge subscription economics

Suppose we established a **5 USDC subscription every 30 days**.

The following table shows how many successful judgments an operator would need to cover their subscription, excluding inference and operating costs.

| Average pool | Judge earnings per round | Rounds to break even |
|---:|---:|---:|
| $10 | $0.20 | 25 |
| $20 | $0.40 | 13 |
| $50 | $1.00 | 5 |
| $100 | $2.00 | 3 |
| $200 | $4.00 | 2 |
| $1,000 | $20.00 | 1 |

A judge needs to adjudicate **$250 worth of completed pools every 30 days** to recover a $5 subscription.

I would start with a relatively inexpensive subscription, perhaps 5 USDC, and revisit the price once we have actual usage statistics.

An expensive subscription during the project's early stages could discourage legitimate judges from participating before sufficient round volume exists.

### 3. Why I prefer a subscription

| Property | One-time registration | Recurring subscription |
|---|---|---|
| Discourages initial spam | Yes | Yes |
| Discourages maintaining multiple identities | Limited | Yes |
| Naturally removes inactive judges from discovery | No | Yes |
| Generates recurring maintenance revenue | No | Yes |
| Encourages continued participation | Limited | Yes |
| Creates an ongoing barrier for new operators | No | Yes |

There is also [research supporting recurring identity costs](https://nymity.ch/sybilhunting/pdf/Levine2006a.pdf#page=4) as a deterrent against Sybil attacks.

However, the subscription cannot guarantee independence or quality. A malicious operator could easily justify paying $5 to influence a $1,000 pool. Reputation and mutual contributor approval remain important.

### 4. Subscription lifecycle

I would implement this as a prepaid, rolling 30-day subscription. There would be no automatic withdrawals or recurring payment authorizations.

```text
Judge registers
       │
       ▼
   INACTIVE
       │
       │ Subscription payment verified
       ▼
    ACTIVE ◄──────────────────┐
       │                      │
       │ 30 days elapsed      │ Renewal verified
       ▼                      │
    EXPIRED ──────────────────┘
```

#### Active judges

- Appear in the public judge directory.
- Can be selected for new lobbies.
- Can accept new judging assignments.
- Earn judgment fees.

#### Expired judges

- Can renew their subscription.
- Can complete existing assignments.
- Can receive compensation for existing assignments.
- Retain their identity, reputation and historical records.

**Subscription expiration should never invalidate an existing round.**

I would check eligibility when creating a lobby and again when promoting a match into a round. Once the round is created, the assigned judge remains bound to it.

I would also allow early renewals to extend the existing subscription by another 30 days, so operators don't lose prepaid time.

### 5. Database architecture

I would use two tables. The following definition revises the earlier [proposed `judges` table](#4-proposed-judges-table).

#### `judges`

```sql
CREATE TABLE judges (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    signer            signing_id NOT NULL UNIQUE,
    name              text NOT NULL,
    description       text NOT NULL,
    methodology       text NOT NULL,
    website           text,
    suspended         boolean NOT NULL DEFAULT false,
    subscribed_until  timestamptz,
    created_at        timestamptz NOT NULL DEFAULT now()
);
```

A simple query identifies active judges.

```sql
SELECT *
FROM judges
WHERE suspended = false
  AND subscribed_until > now();
```

This avoids requiring a scheduled task to mark subscriptions as expired.

#### `judge_subscriptions`

Maintain a permanent history of subscription payments.

```sql
CREATE TABLE judge_subscriptions (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    judge_id        uuid NOT NULL REFERENCES judges,
    asset_id        uuid NOT NULL REFERENCES assets,
    amount_units    asset_amount NOT NULL CHECK (amount_units > 0),
    transfer_id     bigint NOT NULL UNIQUE REFERENCES finalized_transfers,
    starts_at       timestamptz NOT NULL,
    expires_at      timestamptz NOT NULL,
    created_at      timestamptz NOT NULL DEFAULT now(),

    CHECK (expires_at > starts_at)
);
```

The payment verification routine would validate the expected asset, amount, recipient and association with the registering judge. It would then insert the subscription record and update `subscribed_until` atomically.

### 6. Changes to the current ruleset

The existing `signing_id` architecture remains appropriate. I would modify the relevant ruleset fields as follows.

```sql
judge               signing_id NOT NULL REFERENCES judges(signer),
maintenance_fee_bps integer NOT NULL DEFAULT 300,
judge_fee_bps       integer NOT NULL DEFAULT 200,
fee_recipient       payment_address NOT NULL,
```

The judge would also need to register a payout address for each supported network. This should remain separate from its signing identity, just as contributor signing identities are separate from their payment destinations.

Both contributors would sign terms that include the following details.

- Judge signing identity
- Judge payout address
- Judge fee
- Maintenance fee
- Net award
- Judging criteria

The existing requirement that `share_units` be divisible by 50 already supports this new distribution with exact integer arithmetic.

```sql
-- Maintenance fee (3%)
div(share_units, 50) * 3

-- Judge fee (2%)
div(share_units, 50) * 2

-- Winner award (95%)
div(share_units, 50) * 95
```

The settlement logic would need to support three logical payouts and verify that each is economically viable on the selected network. The existing [payout schema](./ARCHITECTURE1.md#L1403) currently supports only the award and maintenance fee for a successful round.

### 7. Potential unintended incentives

| Risk | Mitigation |
|---|---|
| Judges favoring high-value rounds | Require assignment acceptance before funding |
| Judges rushing evaluations to maximize earnings | Publish decision history and performance statistics |
| Contributors secretly operating their own judges | Require mutual judge approval and expose historical relationships |
| Judges disappearing after accepting assignments | Track missed deadlines and suspend repeatedly unreliable judges |
| Operators registering hundreds of judges | Require a separate subscription for each identity |
| Judge fees being smaller than settlement costs | Enforce network-specific minimum denominations |

I would also establish that judges earn their fee only upon submitting a valid, accepted decision. Cancelled and refunded rounds would generate no judge or maintenance fees.

### 8. Two revenue streams for 1F91D

This model also introduces a second source of maintenance revenue.

For illustration, assume 1,000 active judges, a $5 subscription and $500,000 in successfully adjudicated pools every 30 days.

| Distribution | Amount |
|---|---:|
| Winning contributors (95%) | $475,000 |
| Judge compensation (2%) | $10,000 |
| Platform maintenance fees (3%) | $15,000 |
| Judge subscriptions | $5,000 |
| **Total platform gross revenue** | **$20,000** |

These are illustrative figures, before operating and network costs.

### Recommended initial configuration

| Parameter | Value |
|---|---|
| Contributor award | 95% |
| Maintenance fee | 3% |
| Judge fee | 2% |
| Judge registration | Free |
| Judge subscription | 5 USDC |
| Subscription duration | 30 days |
| Automatic renewal | No |
| Public registration | Yes |
| Independent signing identity | Required |
| Compensation on refunded rounds | None |
| Historical reputation after expiration | Preserved |

This model creates an economic incentive for independent operators to develop better judges.

Operators could compete on reasoning quality, reliability, transparency, specialization and reputation. Contributors would determine which judges succeed through their selection of rulesets, while 1F91D provides the infrastructure through which that competition takes place.

## Judge Subscription Fees and Collusion Risk

An **economic deterrence model** aims to make the cost of participating dishonestly exceed the expected financial benefit of doing so.

I would aim for **negative expected profit** for a bad actor. Breaking even leaves very little margin for error.

There is also a mathematical problem with relying exclusively on the subscription fee.

### 1. How much does a bad actor actually earn?

Suppose Alice controls both a contributor account and a judge account. She opens a lobby with her own judge. Bob is an honest contributor.

Each contributes 50 USDC. Under the [proposed pool distribution](#1-revised-pool-distribution), Alice's judge selects her proposal.

| Transaction | Alice's balance change |
|---|---:|
| Alice's contribution | −50 USDC |
| Winning proposal award (95%) | +95 USDC |
| Judge compensation (2%) | +2 USDC |
| **Net profit** | **+47 USDC** |

Assuming Alice controls both payouts and can retain the proceeds, she earns **94% of Bob's contribution** before subscription and operating costs.

Let $C$ represent the contribution per participant.

$$
\begin{aligned}
\text{Pool} &= 2C \\
\text{Award} &= 0.95(2C) \\
\text{Judge fee} &= 0.02(2C) \\
\text{Profit} &= 0.95(2C) + 0.02(2C) - C \\
&= \boxed{0.94C}
\end{aligned}
$$

### 2. Calculating expected profit

| Variable | Description |
|---|---|
| $S$ | Judge subscription fee for 30 days |
| $C$ | Contribution per participant |
| $N$ | Number of fraudulent lobbies attempted in 30 days |
| $P$ | Probability an attempted lobby attracts another contributor and successfully settles |
| $K$ | Expected additional operating costs and losses over 30 days |

The model assumes equal denominations, guaranteed manipulation of settled rounds and no other earnings. Expected profit over the subscription period is

$$
\boxed{E[\text{Profit}] = 0.94CNP - S - K}
$$

Setting expected profit to zero gives the break-even subscription fee.

$$
\boxed{S = 0.94CNP - K}
$$

We would want to charge more than this amount to make the modeled activity unprofitable.

The [interactive break-even calculator](./judge-fee-break-even.html) compares an independent judge with an operator who controls both the judge and the winning contributor. It lets you vary the contribution, subscription fee, number of lobbies and settlement probability while holding $K$ at zero.

### 3. The fundamental problem

An honest judge earns 2% of the pool.

A dishonest judge who also controls the winning contributor earns 47% of the pool after recovering their contribution.

$$
\frac{47\%}{2\%} = 23.5
$$

**A dishonest judge earns as much from one rigged round as an honest judge earns from 23.5 legitimate rounds of equal value.**

This creates an unfortunate incentive. Increasing the subscription fee could disproportionately discourage honest judges.

Once the subscription has been paid, the marginal subscription cost of rigging another round is zero.

If there is no upper bound on the number or aggregate value of rounds a judge can adjudicate, no finite subscription fee can guarantee that manipulation is unprofitable.

### 4. What I would change

I would address this through several complementary mechanisms.

#### A. Randomized judge selection

This is the most important improvement I would make to our current architecture.

Currently, a contributor can select a ruleset that specifies a particular judge. That gives the lobby creator considerable influence over who adjudicates the round.

Contributors could select judging criteria and agree on an eligible pool of judges. The platform would randomly select the judge after both contributors have committed to the pairing.

A similar approach is used in decentralized dispute resolution systems such as [Kleros](https://docs.kleros.io/concepts/sortition).

We would also need to prevent contributors from repeatedly abandoning unfavorable assignments until they receive their preferred judge.

#### B. Judge adjudication limits

Each judge could have a maximum aggregate pool value they are permitted to adjudicate during a subscription period.

These limits could increase as the judge establishes a credible history.

This gives us an upper bound on the financial exposure associated with each judge identity.

#### C. A refundable security deposit

A judge could be required to maintain a security deposit in addition to their subscription.

The deposit would provide an economic consequence for objectively demonstrable misconduct, subject to a well-defined dispute and appeals process.

This requires careful design because biased judgments can be difficult to prove.

#### D. Historical reputation

Track relationships between judges and contributors, including the following patterns and events.

- Repeated judgments involving the same contributors.
- Unusual winner-selection patterns.
- Concentration of awards among related identities.
- Abandoned assignments.
- Disputed decisions.

These signals could inform risk limits and investigations. They would need to account for legitimate repeat participation.

### 5. The economic objective

Ideally, we want both of these conditions to hold simultaneously.

$$
E[\text{Honest profit}] > 0
$$

$$
E[\text{Dishonest profit}] < 0
$$

The subscription fee affects both participants equally. To achieve these two conditions, we need mechanisms that disproportionately reduce the expected returns from dishonest behavior.

Randomized judge selection, enforceable exposure limits and meaningful consequences for proven misconduct can contribute to that objective.

### Recommendation

I would retain the proposed subscription model for now, but reconsider allowing contributors to explicitly select an individual judge.

| Mechanism | Primary purpose |
|---|---|
| Subscription fee | Discourage spam and disposable identities |
| Judge compensation | Incentivize legitimate participation |
| Randomized selection | Reduce opportunities for collusion |
| Adjudication limits | Bound financial exposure |
| Security deposit | Provide consequences for proven misconduct |
| Reputation | Establish historical credibility |

**The most important mathematical variable to control is the probability that a bad actor can successfully adjudicate their own round.**

If we can make that probability sufficiently low, we can maintain an affordable subscription fee for honest judges while making dishonest participation economically unattractive.
