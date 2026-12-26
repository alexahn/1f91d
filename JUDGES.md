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
