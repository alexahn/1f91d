# Approved Contribution Denominations for Rounds

**A hardcoded file is sufficient.** I would skip the `denominations` table for now.

The existing `rulesets` table already provides the database representation of approved contribution amounts. You just need to control which rulesets can be created.

## Recommended approach

Define the allowed denominations in a version-controlled Go file.

```go
// denominations.go

var usdcDenominations = []uint64{
    5_000_000,   // 5 USDC
    10_000_000,  // 10 USDC
    25_000_000,  // 25 USDC
    50_000_000,  // 50 USDC
    100_000_000, // 100 USDC
}
```

1. Seed the `rulesets` table with approved denominations for each supported asset.
2. Allow contributors to select an existing `ruleset_id` when creating a lobby.
3. Prevent contributors from creating rulesets or submitting arbitrary `share_units`.
4. Preserve existing rulesets when denominations change so historical rounds remain valid.

This already aligns with [ARCHITECTURE1.md](./ARCHITECTURE1.md#L271), where lobby creation accepts a `ruleset_id`.

## Hardcoded file vs. database table

| Consideration | Hardcoded file | Database table |
|---|---|---|
| Implementation complexity | Low | Higher |
| Changes require deployment | Yes | No |
| Version-controlled changes | Yes | Requires auditing |
| Administrative management | Limited | Flexible |
| Suitable for initial release | Yes | Yes |

I'd introduce a dedicated `denominations` table only when there's a need to manage denominations dynamically without deploying new code.

**For now, use `denominations.go` to define policy and `rulesets` to persist the approved offers.**
