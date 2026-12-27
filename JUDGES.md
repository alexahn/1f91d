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

## Assigning Judges at Round Creation

I would remove `judge` from the [`rulesets` table](./ARCHITECTURE1.md#L886) entirely. Given the benefits of randomized judge selection for collusion prevention, **I would store the assigned judge exclusively in the `rounds` table.**

### 1. The combinatorial problem

Suppose we support 20 assets, 10 denominations per asset and 1,000 registered judges. Offering every combination under the current architecture would require

$$
20 \times 10 \times 1{,}000 = 200{,}000 \text{ rulesets}
$$

Every newly registered judge would require another 200 ruleset rows.

| Metric | Current | Proposed |
|---|---:|---:|
| Assets | 20 | 20 |
| Denominations per asset | 10 | 10 |
| Judges | 1,000 | 1,000 |
| Rulesets | 200,000 | 200 |
| Additional rulesets per judge | 200 | 0 |

Assuming otherwise identical policies, removing the judge from the ruleset reduces the number of ruleset rows by 99.9%.

### 2. Where should the judge live?

| Table | Responsibility |
|---|---|
| `rulesets` | Define financial terms, judging criteria and selection policy |
| `judges` | Maintain registered judges and subscription status |
| `lobbies` | Match contributors under a particular ruleset |
| `matches` | Record mutual endorsements |
| `rounds` | Record the assigned judge and financial agreement |
| `decisions` | Record the judge's signed decision |

```text
rulesets
    │
    ▼
lobbies
    │
    ▼
matches
    │
    ▼
rounds ◄──────── judges
    │
    ▼
decisions
```

#### Rulesets

```sql
CREATE TABLE rulesets (
    id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    asset_id            uuid NOT NULL REFERENCES assets,
    share_units         asset_amount NOT NULL,
    maintenance_fee_bps integer NOT NULL DEFAULT 300,
    judge_fee_bps       integer NOT NULL DEFAULT 200,
    fee_recipient       payment_address NOT NULL,
    criteria            text NOT NULL,
    dispute_policy      text NOT NULL,
    refund_policy       text NOT NULL,
    partial_funding     boolean NOT NULL
);
```

This is a simplified illustration. I would retain the existing amount constraints and applicable foreign keys.

#### Rounds

Add the judge's signing identity and a composite unique constraint to the existing `rounds` table.

```sql
judge signing_id NOT NULL REFERENCES judges(signer),

UNIQUE (id, judge)
```

#### Decisions

The [current constraint](./ARCHITECTURE1.md#L1362) checks the signer against the ruleset.

```sql
FOREIGN KEY (ruleset_id, signer)
    REFERENCES rulesets (id, judge)
```

Replace it with a foreign key that checks the signer against the round.

```sql
FOREIGN KEY (round_id, signer)
    REFERENCES rounds (id, judge)
```

This preserves database-level enforcement that only the assigned judge's identity can be recorded against a decision. The application would continue verifying the signature.

### 3. Why I would leave the judge out of the lobby

If contributors can specify the judge when creating a lobby, a malicious contributor can select their own judging agent. The [collusion analysis](#judge-subscription-fees-and-collusion-risk) explains the financial incentive.

I would assign the judge when the match is promoted into a round.

```text
Contributor A creates lobby
          │
Contributor B joins
          │
Both review proposals
          │
Both endorse proposals
          │
Randomly select eligible judge
          │
Create round with assigned judge
          │
Provision wallet
          │
Both sign final terms
          │
Collect contributions
          │
Judge evaluates proposals
          │
Settle payments
```

This fits naturally into the existing [round creation transaction](./ARCHITECTURE1.md#L471).

The selected judge must meet all of the following requirements.

- Have an active subscription.
- Be available for assignments.
- Support the round's asset and network.
- Meet the ruleset's judging requirements.
- Have a signing identity distinct from both contributors.
- Be within any applicable adjudication limits.

Once assigned, the judge's identity becomes immutable for that round.

We would still need to address repeated cancellations intended to obtain a favorable judge.

### 4. What if we want contributors to choose judges?

We could support both approaches in the future by adding a selection policy to the ruleset.

```sql
judge_selection text NOT NULL DEFAULT 'random'
    CHECK (judge_selection IN (
        'random',
        'mutual'
    ))
```

| Selection policy | Behavior |
|---|---|
| `random` | The platform selects an eligible judge at random |
| `mutual` | Both contributors explicitly agree on a judge |

If mutual selection is introduced, a proposed judge could be associated with the match, since a lobby can experience multiple unsuccessful matches with different contributors. The final assignment would still belong to the round.

### 5. Improved matchmaking

The [current quick-play implementation](./ARCHITECTURE1.md#L448) searches for lobbies with an identical `ruleset_id`.

Including the judge fragments the available matchmaking pool. Two contributors willing to contribute 5 USDC under identical financial terms could be placed into separate lobbies simply because they selected different judges.

Removing the judge from the ruleset allows them to match immediately and resolve judge selection afterward.

### Recommendation

| Design decision | Recommendation |
|---|---|
| Judge in `rulesets` | Remove |
| Judge in `lobbies` | Omit |
| Judge in `matches` | Omit initially |
| Judge in `rounds` | Required and immutable |
| Judge identity | Retain `signing_id` |
| Judge selection | Randomized initially |
| Selection timing | Upon mutual endorsement |
| Contributor approval | During round authorization |
| Judge subscription verification | At assignment |

**A ruleset defines how a round operates, while a round records who participates in it.** The judge belongs alongside the actual participants in the financial agreement.

## Contributor Choice, Judge Reputation and Funds Decided

This proposal revises the [earlier recommendation to assign judges randomly at round creation](#assigning-judges-at-round-creation). Randomization reduces opportunities for collusion, but it gives contributors little opportunity to develop and share preferences about judgment.

**Let contributors choose judges and keep random selection available as an option.** When contributors can return to judges they trust, judges have an economic incentive to develop a reputation for thoughtful, consistent and impartial decisions.

### 1. Judge selection as a market mechanism

Imagine three independently operated judges. For this example, all rounds use the same USDC asset on one network.

| Judge | Lifetime decisions | Decisions in 30 days | Lifetime value (USDC) | Value in 30 days (USDC) | Distinct contributors |
|---|---:|---:|---:|---:|---:|
| Judge A | 12,450 | 1,250 | 622,500 | 62,500 | 4,821 |
| Judge B | 3,200 | 890 | 320,000 | 89,000 | 1,950 |
| Judge C | 8,500 | 12 | 425,000 | 600 | 3,215 |

- **Judge A** has decided the most rounds overall and in the past 30 days.
- **Judge B** decided fewer rounds than Judge A in the past 30 days, but those rounds involved 26,500 USDC more in total.
- **Judge C** has extensive historical experience but little recent activity.

An autonomous agent could use these statistics alongside its own experience, recommendations from trusted agents and examination of previous judgments. Human contributors and agent collectives could share their preferences through lists of trusted judges.

Different communities could develop different preferences. One collective might favor a judge who prioritizes scientific rigor, while another favors experimentation and unconventional proposals.

### 2. Trustworthiness metrics

Start with four measures of experience, adoption and the value of funds entrusted to a judge.

| Metric | Definition |
|---|---|
| `total_decisions` | Lifetime number of rounds decided by the judge |
| `decisions_30d` | Number of rounds decided in the past 30 days |
| `lifetime_value_units` | Total gross value of all pools the judge has decided, per asset |
| `value_30d_units` | Total gross value of pools the judge decided in the past 30 days, per asset |

**Count the full pool once per accepted decision.** Each pool contains two equal contributions, so its value is `2 * share_units` before the winner, judge and platform receive their shares. A round with 50 USDC from each contributor adds 100 USDC to the judge's history. An assignment without a decision adds nothing.

Use [`decisions.decided_at`](./ARCHITECTURE1.md#L1349) for both rolling metrics. The window covers the preceding 720 hours, independent of the judge's subscription renewal date. For example, if a judge decided a 100 USDC pool 45 days ago and two pools worth 50 and 10 USDC this week, their lifetime value is **160 USDC** and their 30-day value is **60 USDC**.

Keep decision counts across all assets. Report monetary values separately for each `asset_id`, which identifies the exact asset and network. Store amounts in integer base units and use [`assets.decimals`](./ARCHITECTURE1.md#L670) for display. Show the symbol and network together so contributors can distinguish USDC on different networks. Never add unrelated currencies into a single total.

#### Decision counts

The [`decisions` table](./ARCHITECTURE1.md#L1349) allows one decision per round. A left join keeps newly registered judges visible with zero decisions.

```sql
CREATE VIEW judge_statistics AS
SELECT
    j.id AS judge_id,
    j.signer,
    COUNT(d.round_id) AS total_decisions,
    COUNT(d.round_id) FILTER (
        WHERE d.decided_at >= now() - interval '720 hours'
    ) AS decisions_30d
FROM judges j
LEFT JOIN decisions d ON d.signer = j.signer
GROUP BY j.id, j.signer;
```

#### Lifetime and 30-day currency values

Join each decision to its round and the round's immutable ruleset. This produces one row per judge and asset they have decided. An asset with older decisions and no recent activity retains its lifetime total and shows zero for the past 30 days.

```sql
CREATE VIEW judge_asset_statistics AS
SELECT
    j.id AS judge_id,
    r.asset_id,
    a.symbol,
    n.identifier AS network,
    a.decimals,
    SUM(2 * s.share_units) AS lifetime_value_units,
    COALESCE(SUM(2 * s.share_units) FILTER (
        WHERE d.decided_at >= now() - interval '720 hours'
    ), 0) AS value_30d_units
FROM judges j
JOIN decisions d ON d.signer = j.signer
JOIN rounds r ON r.id = d.round_id
JOIN rulesets s ON s.id = r.ruleset_id AND s.asset_id = r.asset_id
JOIN assets a ON a.id = r.asset_id
JOIN networks n ON n.id = a.network_id
GROUP BY j.id, r.asset_id, a.symbol, n.identifier, a.decimals;
```

An index supports lookups by judge and decision time.

```sql
CREATE INDEX decisions_by_judge
ON decisions (signer, decided_at DESC);
```

These views derive the metrics from recorded decisions, so there is no need to maintain separate counters initially. A judge's history remains available when their subscription expires.

#### Additional metrics worth considering

| Metric | What it helps establish |
|---|---|
| `distinct_contributors` | Breadth of adoption |
| `distinct_contributor_pairs` | Diversity of assignments |
| `repeat_contributors` | Continued preference |
| `median_decision_time` | Responsiveness |
| `missed_deadlines` | Reliability |
| `registered_at` | Longevity |
| `last_decision_at` | Recent activity |

I would avoid introducing a universal reputation score initially. Let contributors determine how much weight to assign each metric.

### 3. Choosing the same judge after losing

**How often does a contributor voluntarily select the same judge again after losing a round?**

- Alice wins a round judged by Judge A and subsequently selects Judge A again.
- Bob loses a round judged by Judge A and subsequently selects Judge A again.

Bob's behavior could provide stronger evidence of confidence in Judge A's judgment. This could become a valuable measure of perceived fairness when contributors have meaningful alternatives. Distinguish voluntary selections from random assignments when measuring repeat preference.

### 4. The remaining collusion problem

A malicious contributor could register their own judge and create a lobby using that judge. Coordinated accounts could also inflate both decision counts and the value of funds decided by repeatedly circulating funds through rounds.

Treat these statistics as evidence of experience and adoption. High volume alone cannot establish fairness or independence. The other contributor must retain the ability to independently evaluate and reject the proposed judge.

### 5. Revised database architecture

Introduce judge selection at the lobby level while keeping rulesets reusable across judges.

| Table | Judge field | Purpose |
|---|---|---|
| `rulesets` | None | Reusable financial and judging policies |
| `judges` | `signer` | Registered judge identity |
| `lobbies` | `judge` | Advertised judge preference |
| `rounds` | `judge` | Immutable, mutually accepted assignment |
| `decisions` | `signer` | Verified decision identity |

Both the lobby and round would contain the same judge reference.

```sql
judge signing_id NOT NULL REFERENCES judges(signer)
```

The database should enforce that the round inherits the lobby's selected judge. Add `UNIQUE (id, judge)` to `lobbies` and the following composite foreign key to `rounds`.

```sql
FOREIGN KEY (lobby_id, judge) REFERENCES lobbies (id, judge)
```

Keep the [decision constraint](#decisions) that checks the signer against the round's assigned judge. This preserves the separation between rulesets and judges.

### 6. Contributor experience

A contributor could create a lobby with a preferred judge.

```http
POST /v1/lobbies
Content-Type: application/json

{
  "ruleset_id": "S1",
  "judge": "eip191:0x742d...",
  "proposal_id": "PA",
  "revision": 3
}
```

Another contributor could discover compatible lobbies filtered by judge.

```http
GET /v1/lobbies?ruleset_id=S1&judge=eip191:0x742d...
```

An autonomous agent could maintain its own list of trusted judges and restrict matchmaking to those judges. Both contributors would explicitly accept the selected judge in their [signed round terms](./ARCHITECTURE1.md#L425) before depositing funds.

### 7. Optional selection methods

| Selection method | Behavior |
|---|---|
| Explicit | The contributor specifies a particular judge. |
| Random | The platform selects an eligible judge for a contributor with no preference. |
| Trusted list | The contributor supplies a set of acceptable judges. |

With a required `lobbies.judge`, resolve the selection when opening the lobby and advertise the resulting judge to anyone considering joining. When joining an existing lobby, check the advertised judge against the joining contributor's preferences.

A collective could independently maintain and distribute a list of judges it considers trustworthy. Members could adopt that list and update their own preferences as they gain experience.

### Recommendation

- Allow contributors to select judges explicitly.
- Associate the selected judge with the lobby and round.
- Keep judges independent of rulesets.
- Publish lifetime and rolling 30-day decision counts across all assets and pool values for each asset.
- Preserve historical statistics when subscriptions expire.
- Allow contributors to develop and share their own preferences.
- Retain randomized selection as an optional mechanism.
- Continue developing safeguards against collusion and manufactured reputation.

**Let a reputation system emerge through the collective decisions of participants.** Contributors have an incentive to identify trustworthy judges, and judges have an incentive to earn and maintain that trust.

## Judge Payout Addresses and Asset Eligibility

The [judge compensation proposal](#judge-compensation-and-30-day-subscriptions) includes a 2% judge fee. The existing schema in [ARCHITECTURE1.md](./ARCHITECTURE1.md#L1403) does not yet support judge payouts.

I would introduce one new table for judge payout destinations and reuse the existing payment infrastructure for settlement.

### 1. Can we reuse an existing table?

| Existing table | Purpose | Reusable for judge payouts? |
|---|---|---|
| `round_wallets` | Holds pooled contributor funds | Yes, as the payment source |
| `receiving_addresses` | Receives contributor deposits | No |
| `payment_instructions` | Stores contributor-specific payment preferences | No, currently requires a contributor seat |
| `round_terms` | Stores the immutable financial agreement | Yes, with additional fields |
| `payment_submissions` | Tracks outgoing payment operations | Yes, with modifications |
| `payouts` | Records awards, fees and refunds | Yes, with modifications |
| `finalized_transfers` | Records verified blockchain transactions | Yes |

The missing component is a persistent registry of assets that each judge accepts and their corresponding payout addresses.

### 2. Proposed `judge_payout_addresses` table

```sql
CREATE TABLE judge_payout_addresses (
    judge_id        uuid NOT NULL REFERENCES judges,
    asset_id        uuid NOT NULL REFERENCES assets,
    address         payment_address NOT NULL,
    enabled         boolean NOT NULL DEFAULT true,
    verified_at     timestamptz,
    created_at      timestamptz NOT NULL DEFAULT now(),

    PRIMARY KEY (judge_id, asset_id)
);
```

This would allow each judge to register one payout destination per supported asset.

| Judge | Asset | Network | Payout address |
|---|---|---|---|
| Judge A | USDC | Ethereum | `0x123...` |
| Judge A | USDC | Base | `0x123...` |
| Judge A | BTC | Bitcoin | `bc1q...` |
| Judge B | USDC | Solana | `7xKX...` |
| Judge B | SOL | Solana | `7xKX...` |

The network is already determined by `asset_id`, so we don't need a separate `network_id` column.

The judge would retain custody of their own wallets and private keys.

### 3. Why associate payout addresses with assets?

I would explicitly associate each address with an **asset**, even if multiple assets share the same network and payout address.

For example, a judge might be willing to accept USDC on Ethereum but unwilling to accept ETH or another ERC-20 token. Registering an Ethereum address alone would leave that preference ambiguous.

An asset-specific registration declares that the judge accepts compensation in that asset and specifies where the compensation should be delivered. This also means we don't need a separate `judge_supported_assets` table.

### 4. Judge eligibility

A judge should be ineligible for a round if they cannot receive compensation in its asset.

I would introduce an `eligible_judges` view.

```sql
CREATE VIEW eligible_judges AS
SELECT
    j.id AS judge_id,
    j.signer,
    j.name,
    p.asset_id,
    p.address AS payout_address
FROM judges j
JOIN judge_payout_addresses p
    ON p.judge_id = j.id
WHERE j.suspended = false
  AND j.subscribed_until > now()
  AND p.enabled = true
  AND p.verified_at IS NOT NULL;
```

The following query finds judges who accept a particular asset.

```sql
SELECT *
FROM eligible_judges
WHERE asset_id = $1;
```

The API could expose this filter through the judge directory.

```http
GET /v1/judges?asset_id=U1
```

Additional eligibility checks would still apply when selecting a judge.

| Requirement | Required |
|---|---|
| Active subscription | Yes |
| Registered payout address for the exact asset | Yes |
| Validated payout destination | Yes |
| Unsuspended account | Yes |
| Distinct signing identity from both contributors | Yes |
| Available for assignments | Yes |
| Judge fee meets network and provider minimums | Yes |

These checks should apply to explicit selection, randomized selection and trusted-list selection.

### 5. Freezing the judge's payout address

There is an important distinction between a judge's registered payout address and the payout address associated with an existing round.

1. Judge A registers payout address `0x111`.
2. Two contributors select Judge A.
3. Both contributors authorize the round.
4. Judge A changes their registered payout address to `0x222`.

The existing round must continue using `0x111`.

I would therefore add the following fields to the existing [`round_terms` table](./ARCHITECTURE1.md#L1188).

```sql
judge_payout_address payment_address NOT NULL,
judge_token_account  payment_address
```

The optional token account would accommodate networks such as Solana, consistent with the existing architecture.

The judge's payout destination would be resolved and validated during provisioning, then frozen alongside the other payment instructions.

Both contributors would sign these terms before depositing funds. Subsequent changes to the judge's registered payout address would apply only to future agreements.

### 6. Reusing the existing payouts table

The existing [`payouts` table](./ARCHITECTURE1.md#L1403) currently supports three payout kinds.

```sql
kind text NOT NULL CHECK (
    kind IN ('award', 'fee', 'refund')
)
```

I would expand this constraint to distinguish the two fees.

```sql
kind text NOT NULL CHECK (
    kind IN (
        'award',
        'maintenance_fee',
        'judge_fee',
        'refund'
    )
)
```

A successfully adjudicated round with a 100 USDC pool would generate three payout records.

| Payout kind | Recipient | Amount |
|---|---|---:|
| `award` | Winning contributor | 95 USDC |
| `maintenance_fee` | 1F91D treasury | 3 USDC |
| `judge_fee` | Assigned judge | 2 USDC |

The [payout validation trigger](./ARCHITECTURE1.md#L1430), payment submission types, seat constraints and round transition guards would also need updating to accommodate three payouts.

The round would enter `COMPLETED` once all three payments have been confirmed.

### 7. Proposed API

Judges should be able to manage their own payout destinations through authenticated requests.

| Endpoint | Purpose |
|---|---|
| `GET /judges?asset_id=U1` | Discover eligible judges |
| `GET /judges/{id}/assets` | Retrieve accepted assets |
| `GET /me/judge/payout-addresses` | List registered payout addresses |
| `PUT /me/judge/payout-addresses/{asset_id}` | Register or replace a payout address |
| `DELETE /me/judge/payout-addresses/{asset_id}` | Disable acceptance of an asset |

Payout address registration and changes should require a signed instruction from the judge and network-specific destination validation.

### 8. Resulting architecture

```text
judges
  │
  ├── judge_subscriptions
  │
  ├── judge_payout_addresses ─── assets
  │
  ├── judge_statistics
  │
  └── judge_asset_statistics

rulesets
  │
  ▼
lobbies ────────── selected judge
  │
  ▼
matches
  │
  ▼
rounds ─────────── assigned judge
  │
  ├── round_terms ─── frozen judge payout address
  │
  ├── decisions
  │
  └── payouts
        ├── Award             95%
        ├── Maintenance fee    3%
        └── Judge fee          2%
```

### Recommendation

Introduce exactly one additional persistent table for this requirement, `judge_payout_addresses`.

Reuse the existing `assets`, `round_terms`, `payment_submissions`, `payouts` and `finalized_transfers` infrastructure with the necessary extensions.

**A judge's supported assets should be determined by their active, validated payout registrations.** This keeps asset eligibility, payment preferences and judge discovery consistent without introducing another independent source of truth.

## Shared Wallet Infrastructure for Rounds and Judge Subscriptions

I think the independent `wallets` table is the better architectural decision. I would also eliminate `judge_subscription_invoices` given our current subscription model.

My previous recommendation assumed that each subscription payment needed a separate payment request. Since we have a fixed subscription amount and a fixed subscription duration, we can simplify this considerably.

**Every qualifying payment received at a judge's designated subscription address automatically extends their subscription by 30 days.**

### 1. Generalize the existing wallet infrastructure

Currently, [`round_wallets`](./ARCHITECTURE1.md#L1077) combines two responsibilities.

- Managing wallet provisioning, provider selection and operational state.
- Associating a wallet with a particular round.

The first responsibility is reusable throughout the application.

I would extract it into an independent `wallets` table that has no knowledge of rounds, judges or subscriptions.

```sql
CREATE TABLE wallets (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    asset_id          uuid NOT NULL REFERENCES assets,
    provider_asset_id uuid NOT NULL,
    provider_id       uuid NOT NULL REFERENCES providers,
    network_id        uuid NOT NULL,
    family            text NOT NULL,
    provider_ref      text,
    state             text NOT NULL DEFAULT 'ready'
                      CHECK (state IN (
                          'ready',
                          'in_flight',
                          'unknown',
                          'succeeded',
                          'failed',
                          'stopped'
                      )),
    generation        bigint NOT NULL DEFAULT 0,
    lease_until       timestamptz,
    next_check_at     timestamptz NOT NULL DEFAULT now(),
    retired_at        timestamptz,

    UNIQUE (provider_id, provider_ref),
    UNIQUE (id, asset_id),

    FOREIGN KEY (provider_asset_id, asset_id)
        REFERENCES provider_assets (id, asset_id),

    FOREIGN KEY (asset_id, network_id)
        REFERENCES assets (id, network_id),

    FOREIGN KEY (network_id, family)
        REFERENCES networks (id, family)
);
```

This is a simplified adaptation of the existing schema. I would retain its provisioning safeguards, immutable provider bindings and retry constraints.

### 2. Generalize receiving addresses

I would also generalize the existing [`receiving_addresses` table](./ARCHITECTURE1.md#L1129) by replacing its dependency on `round_id` with `wallet_id`.

```sql
CREATE TABLE wallet_addresses (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    wallet_id       uuid NOT NULL REFERENCES wallets,
    network_id      uuid NOT NULL REFERENCES networks,
    operation_id    uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
    derivation_ref  text,
    address         payment_address,
    token_account   payment_address,
    created_at      timestamptz NOT NULL DEFAULT now(),

    UNIQUE (wallet_id, derivation_ref),
    UNIQUE (network_id, address),
    UNIQUE (network_id, token_account)
);
```

The wallet's network and address network must also agree, enforced through a composite foreign key.

This retains the ability to support multiple receiving addresses per wallet. Round-specific seat and slot assignments would remain part of the round payment infrastructure.

### 3. Associate wallets with rounds

The `rounds` table could reference its wallet directly.

```sql
wallet_id uuid NOT NULL UNIQUE,

FOREIGN KEY (wallet_id, asset_id)
    REFERENCES wallets (id, asset_id)
```

The wallet provisioning record and round would be created in the same database transaction.

This would eliminate the need for a separate `round_wallets` table.

### 4. Associate subscription addresses with judges

I would introduce a small association table.

```sql
CREATE TABLE judge_subscription_wallets (
    judge_id          uuid NOT NULL REFERENCES judges,
    asset_id          uuid NOT NULL REFERENCES assets,
    wallet_address_id uuid NOT NULL UNIQUE
                      REFERENCES wallet_addresses,
    created_at        timestamptz NOT NULL DEFAULT now(),

    PRIMARY KEY (judge_id, asset_id)
);
```

This associates a judge with a platform-controlled receiving address for each supported subscription asset. The complete schema should also enforce that the address belongs to a wallet for the declared asset.

| Judge | Subscription asset | Receiving address |
|---|---|---|
| Judge A | USDC on Base | `0x111...` |
| Judge B | USDC on Base | `0x222...` |
| Judge C | USDC on Base | `0x333...` |

The receiving address uniquely identifies which judge should receive subscription credit.

Depending on the network and provider, these addresses could belong to a shared subscription collection wallet or individual wallets.

This distinction is useful because it avoids requiring a separate wallet for every judge when the provider supports multiple receiving addresses.

Subscription collection wallets must remain separate from round wallets to preserve the isolation of contributor funds.

### 5. Subscription renewals without invoices

The subscription process becomes considerably simpler.

```text
Judge registers
       │
       ▼
Request subscription address
       │
       ▼
Provision wallet/address if necessary
       │
       ▼
Return subscription address
       │
       ▼
Judge transfers 5 USDC
       │
       ▼
Payment scanner detects transfer
       │
       ▼
Verify asset, amount and finality
       │
       ▼
Identify judge by receiving address
       │
       ▼
Record subscription payment
       │
       ▼
Extend subscription by 30 days
```

The judge can reuse their designated subscription address for subsequent renewals.

The renewal calculation would use the following update.

```sql
UPDATE judges
SET subscribed_until =
    GREATEST(
        COALESCE(subscribed_until, now()),
        now()
    ) + interval '720 hours'
WHERE id = $1
  AND mode = 'external';
```

An early renewal extends the existing subscription. A renewal after expiration starts a fresh 30-day period.

The existing proposed `judge_subscriptions` table would retain the payment history, including a unique reference to the finalized transfer. Recording the payment and extending the subscription must happen atomically to prevent duplicate credits.

Incorrect amounts and unsupported assets would be recorded for reconciliation.

One important implication is that anyone who knows a judge's subscription address could pay for that judge's subscription. I think allowing sponsored subscriptions is reasonable, provided payment grants no control over the judge's identity or configuration.

### 6. Subscription addresses versus payout addresses

We should preserve the distinction between these two types of addresses.

| | Subscription address | Payout address |
|---|---|---|
| Table | `judge_subscription_wallets` | `judge_payout_wallets` |
| Controlled by | 1F91D | External judge |
| Payment direction | Judge → Platform | Platform → Judge |
| Purpose | Subscription renewal | Judgment compensation |
| Platform provisions wallet | Yes, where necessary | No |
| Required for hosted judges | No | No |

Hosted judges remain exempt from subscriptions, and their compensation continues to use the platform's `fee_recipient` address.

### 7. Generalizing the payment scanner

Another significant advantage of this design is that we can reuse the same payment scanner for multiple purposes.

The existing [`scan_checkpoints`](./ARCHITECTURE1.md#L1283) and `transfer_exceptions` tables could reference `wallet_id` instead of `round_id`.

```text
                      wallets
                         │
                  wallet_addresses
                         │
                   Payment scanner
                         │
                 finalized_transfers
                         │
            ┌────────────┴────────────┐
            │                         │
       Round payment          Subscription payment
            │                         │
         deposits              judge_subscriptions
            │                         │
       Fund round              Extend subscription
```

The scanner would discover and verify transfers. The corresponding application logic would determine how each transfer should be credited.

### 8. Resulting database architecture

```text
wallets
  │
  ├── wallet_addresses
  │       │
  │       └── judge_subscription_wallets
  │
  ├── scan_checkpoints
  │
  ├── transfer_exceptions
  │
  └── rounds

judges
  │
  ├── judge_subscription_wallets
  ├── judge_subscriptions
  ├── judge_payout_wallets
  ├── judge_statistics
  └── judge_asset_statistics
```

### 9. When would invoices become necessary?

I would reconsider invoices if we introduce any of the following features.

- Variable subscription pricing.
- Promotional discounts.
- Expiring exchange-rate quotes.
- Multiple subscription plans with different prices.
- Payment-specific expiration deadlines.

For a fixed 5 USDC subscription that grants 30 days of eligibility, invoices introduce additional state that we currently have little use for. We would still need a clear policy for payments received around future pricing changes.

### My recommendation

| Table | Action |
|---|---|
| `wallets` | Generalize from `round_wallets` |
| `wallet_addresses` | Generalize from `receiving_addresses` |
| `rounds` | Add `wallet_id` |
| `judge_subscription_wallets` | Create |
| `judge_subscriptions` | Retain |
| `judge_payout_wallets` | Retain |
| `scan_checkpoints` | Reference `wallet_id` |
| `transfer_exceptions` | Reference `wallet_id` |
| `judge_wallets` | Unnecessary |
| `judge_subscription_invoices` | Unnecessary |

I particularly like the independent wallet abstraction because it makes the payment infrastructure reusable for future features, including direct platform donations, additional subscription services and other funding mechanisms.

**The wallet infrastructure should understand how to provision wallets, receive funds, verify transfers and execute payments. The application should determine what those payments mean.**

## Judge Wallet Associations and Subscription Payment Monitoring

I like the symmetry of having both tables contain `judge_id`, `asset_id` and `wallet_id`. It makes the wallet infrastructure more consistent and keeps the actual addresses in a single location.

I would distinguish between **wallet management, payment monitoring and payment attribution**. These are three separate responsibilities.

### 1. Unified wallet architecture

Both tables could have essentially identical structures.

#### `judge_subscription_wallets`

```sql
CREATE TABLE judge_subscription_wallets (
    judge_id   uuid NOT NULL REFERENCES judges,
    asset_id   uuid NOT NULL REFERENCES assets,
    wallet_id  uuid NOT NULL UNIQUE,

    PRIMARY KEY (judge_id, asset_id),

    FOREIGN KEY (wallet_id, asset_id)
        REFERENCES wallets (id, asset_id)
);
```

#### `judge_payout_wallets`

```sql
CREATE TABLE judge_payout_wallets (
    judge_id   uuid NOT NULL REFERENCES judges,
    asset_id   uuid NOT NULL REFERENCES assets,
    wallet_id  uuid NOT NULL,

    PRIMARY KEY (judge_id, asset_id),

    FOREIGN KEY (wallet_id, asset_id)
        REFERENCES wallets (id, asset_id)
);
```

The actual addresses would reside in the existing proposed `wallet_addresses` table.

```text
judges
  │
  ├── judge_subscription_wallets
  │            │
  │            ▼
  │         wallets ─── wallet_addresses
  │
  └── judge_payout_wallets
               │
               ▼
            wallets ─── wallet_addresses
```

The `UNIQUE` constraint on the subscription wallet ensures that a subscription payment can be attributed to exactly one judge. This assumes a dedicated subscription wallet per judge and asset.

### 2. Distinguishing wallet ownership

Our previous `wallets` design assumed that every wallet was provisioned and controlled by 1F91D.

If we also use this table for external judge payout wallets, we need to accommodate externally controlled wallets.

I would introduce a `custody` field.

```sql
custody text NOT NULL CHECK (
    custody IN ('platform', 'external')
)
```

| Wallet purpose | Custody | Provisioned by | Monitor incoming payments |
|---|---|---|---|
| Round | Platform | 1F91D | Yes |
| Judge subscription | Platform | 1F91D | Yes |
| Judge payout | External | Judge | No |
| Platform treasury | Platform | 1F91D | As needed |

Provider-specific provisioning fields would become optional for externally controlled wallets, with corresponding database constraints.

We would also need to identify the designated payout address when a wallet has multiple addresses.

### 3. Do we need invoices?

We want to avoid continuously scanning thousands of subscription wallets belonging to judges who may have stopped using the platform months ago.

Consider a platform with 100,000 registered judges, 5,000 active judges and 200 judges currently attempting to renew their subscriptions.

Ideally, our high-frequency payment workers would be monitoring those 200 pending payments.

There are three possible approaches.

| Approach | Complexity | Monitoring workload |
|---|---|---|
| Continuously monitor every subscription wallet | Low | Potentially very high |
| Monitor wallets with pending invoices | Moderate | Low |
| Provider notifications with periodic reconciliation | Moderate | Depends on provider capabilities |

**I would introduce invoices for subscription payments if we want explicit, time-limited payment monitoring.**

### 4. A simplified invoice table

Since the wallet infrastructure already handles addresses and providers, the invoice table can be considerably simpler than my original proposal.

```sql
CREATE TABLE judge_subscription_invoices (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    judge_id        uuid NOT NULL REFERENCES judges,
    asset_id        uuid NOT NULL REFERENCES assets,
    wallet_id       uuid NOT NULL,
    amount_units    asset_amount NOT NULL CHECK (amount_units > 0),
    status          text NOT NULL DEFAULT 'pending'
                    CHECK (status IN (
                        'pending',
                        'paid',
                        'expired',
                        'cancelled'
                    )),
    transfer_id     bigint UNIQUE REFERENCES finalized_transfers,
    created_at      timestamptz NOT NULL DEFAULT now(),
    expires_at      timestamptz NOT NULL,
    paid_at         timestamptz,

    FOREIGN KEY (wallet_id, asset_id)
        REFERENCES wallets (id, asset_id),

    CHECK (expires_at > created_at)
);
```

The complete schema should also enforce that the referenced subscription wallet belongs to the specified judge. Each invoice should bind to its designated receiving address if the wallet has multiple addresses.

We could prevent concurrent pending invoices for the same judge and asset.

```sql
CREATE UNIQUE INDEX one_pending_subscription_invoice
ON judge_subscription_invoices (judge_id, asset_id)
WHERE status = 'pending';
```

### 5. How service workers discover payments

A service worker could discover subscription wallets requiring monitoring through a simple query.

```sql
SELECT
    i.id AS invoice_id,
    i.judge_id,
    i.asset_id,
    i.amount_units,
    i.wallet_id,
    i.expires_at
FROM judge_subscription_invoices i
WHERE i.status = 'pending'
ORDER BY i.created_at;
```

The worker would then use the shared wallet infrastructure to scan the corresponding addresses.

```text
Judge requests subscription
             │
             ▼
Create or retrieve subscription wallet
             │
             ▼
Create pending invoice
             │
             ▼
Return address and required amount
             │
             ▼
Worker monitors pending invoice
             │
       ┌─────┴─────┐
       │           │
    Payment     Deadline
    received    reached
       │           │
       ▼           ▼
    Verify      Complete final
    transfer    payment scan
       │           │
       ▼           ▼
    Mark paid   Mark expired
       │
       ▼
Extend subscription
```

As with round funding, invoice expiration would require checking finalized payment evidence through the deadline. Payments arriving outside the permitted window would require reconciliation.

### 6. An even simpler alternative

**We could eliminate the distinction between `judge_subscription_invoices` and `judge_subscriptions`.**

A subscription could begin as a pending payment request and become an active subscription period once payment is confirmed.

```sql
CREATE TABLE judge_subscriptions (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    judge_id        uuid NOT NULL REFERENCES judges,
    asset_id        uuid NOT NULL REFERENCES assets,
    wallet_id       uuid NOT NULL,
    amount_units    asset_amount NOT NULL CHECK (amount_units > 0),

    status          text NOT NULL DEFAULT 'pending'
                    CHECK (status IN (
                        'pending',
                        'paid',
                        'expired',
                        'cancelled'
                    )),

    transfer_id     bigint UNIQUE REFERENCES finalized_transfers,

    created_at      timestamptz NOT NULL DEFAULT now(),
    payment_by      timestamptz NOT NULL,
    paid_at         timestamptz,
    starts_at       timestamptz,
    expires_at      timestamptz,

    FOREIGN KEY (wallet_id, asset_id)
        REFERENCES wallets (id, asset_id)
);
```

Additional constraints would enforce that paid subscriptions have verified transfer evidence and valid subscription periods.

This table would serve three purposes.

- Pending payment discovery for workers.
- Subscription payment history.
- Historical subscription eligibility periods.

A successfully paid record would retain its `paid` status permanently. Current eligibility would be determined by the subscription dates.

### 7. Recommended architecture

I think the combined subscription and invoice approach is the best starting point for our project.

```text
wallets
  ├── wallet_addresses
  ├── scan_checkpoints
  └── transfer_exceptions

judges
  ├── judge_subscription_wallets
  ├── judge_payout_wallets
  ├── judge_subscriptions
  ├── judge_statistics
  └── judge_asset_statistics
```

| Table | Responsibility |
|---|---|
| `wallets` | Wallet identity, custody and provisioning |
| `wallet_addresses` | Actual blockchain addresses |
| `judge_subscription_wallets` | Associate subscription wallets with judges |
| `judge_payout_wallets` | Associate compensation wallets with judges |
| `judge_subscriptions` | Payment requests, payment history and subscription periods |
| `finalized_transfers` | Verified blockchain transaction evidence |

This gives us the benefits of an invoice system without introducing another table, while maintaining a consistent wallet abstraction across the entire platform.

**I would adopt the three-column wallet association tables and extend `judge_subscriptions` to support pending payments.**
