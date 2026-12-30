# Updating Recoverability Across All Assets with a SQL Migration

**Yes.** We can use a transactional SQL data migration to create new route policies for all assets and update their corresponding `asset_admissions` records. No schema changes are required.

Suppose we want to change recoverability from 99% to 98%.

## Migration procedure

Within a single transaction:

1. Lock the affected admission records.
2. Copy every currently enabled route policy into a new, disabled record, preserving its other settings and assigning a new configuration reference.
3. Set `recoverability_bps = 9800` and `policy_version` to the asset's current version plus one.
4. Disable the old route policies.
5. Increment `asset_admissions.policy_version` for each affected asset.
6. Commit the transaction.

## Before and after

| Table | Record | Version | Recoverability | Enabled |
|---|---|---:|---:|---|
| `route_policies` | Original | 1 | 99% | No |
| `route_policies` | Replacement | 2 | 98% | Initially no |
| `asset_admissions` | Existing | 2 | — | — |

The original policies remain available for historical rounds.

## One important consequence

Under the [current architecture](./ARCHITECTURE4.md#L2055), incrementing `policy_version` also invalidates existing technical verifications.

Consequently, after the migration:

- Verification workers must reverify each affected payment route.
- The replacement policies must be activated after the required checks.
- Economic eligibility must be recalculated for each denomination.
- New admissions are unavailable until those checks pass.
- Rounds that have already entered collection retain their original policies. Earlier rounds pinned to superseded policies cannot advance into collection.

## My recommendation

I would separate technical verification versioning from economic policy versioning.

| Version | Changes that should invalidate it |
|---|---|
| `verification_version` | Token implementation, transfer behavior, provider compatibility |
| `policy_version` | Recoverability, minimum USDC floor, economic requirements |

Changing recoverability from 99% to 98% should require recalculating economic eligibility. There is little reason to repeat technical transfer tests solely because the economic threshold changed.

The current schema couples these two concerns. Separating them would make global economic policy migrations considerably simpler.

# Independent Versioning for Technical and Economic Admission Policies

Yes. I think introducing independent versions is the cleaner architectural decision.

My previous suggestion to reuse `route_policies.id` would work, but it sacrifices explicit economic policy versioning.

## Proposed schema

I would replace `policy_version` in `asset_admissions` with two independent columns.

| Column | Type | Default |
|---|---|---|
| `technical_policy_version` | `integer` | `1` |
| `economic_policy_version` | `integer` | `1` |

Each version would be referenced by its corresponding table.

| Table | Version column |
|---|---|
| `asset_admissions` | `technical_policy_version` |
| `asset_admissions` | `economic_policy_version` |
| `asset_verifications` | `technical_policy_version` |
| `route_policies` | `economic_policy_version` |

## When to increment each version

| Change | Technical | Economic |
|---|:---:|:---:|
| Recoverability threshold | | ✓ |
| Minimum USDC floor | | ✓ |
| Profitability requirements | | ✓ |
| Slippage requirements | | ✓ |
| Token contract implementation | ✓ | |
| Transfer verification requirements | ✓ | |
| Wallet compatibility requirements | ✓ | |
| Settlement method | ✓ | ✓ |
| Payout batching | ✓ | ✓ |

## How the SQL views would change

**`verified_payment_routes`**

```sql
AND v.technical_policy_version = adm.technical_policy_version
```

**`priced_routes`**

```sql
AND rp.economic_policy_version = adm.economic_policy_version
```

## Example migration

Suppose we change recoverability from 99% to 98% across all assets.

| Property | Before | After |
|---|---:|---:|
| `technical_policy_version` | 1 | 1 |
| `economic_policy_version` | 1 | 2 |
| `recoverability_bps` | 9900 | 9800 |
| Existing technical verification | Valid | Valid |
| Existing economic assessment | Valid | Requires reassessment |

We could perform the policy replacement entirely through a transactional SQL migration, preserving existing technical approvals. The economic assessment workers would then recalculate denomination eligibility.

One important detail is that technical changes affecting settlement or execution must still invalidate the relevant technical evidence, even when configured through `route_policies`.

**I would adopt this design.** It gives us explicit versioning, independent invalidation, clearer auditability and simpler economic policy migrations.
