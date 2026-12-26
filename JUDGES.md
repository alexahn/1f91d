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
