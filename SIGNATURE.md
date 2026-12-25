Yes, I'd simplify the database exactly that way.

I'd also clarify that **EIP-712 requires no interaction with the Ethereum blockchain whatsoever**. Signing and verification can both happen locally, offline, with zero gas fees.

There are two separate design decisions here.

## 1. How should we store the authorization?

I'd be comfortable with something as simple as:

```sql
CREATE TABLE authorizations (
    id          uuid PRIMARY KEY,
    match_id    uuid NOT NULL REFERENCES matches(id),
    signer      text NOT NULL,
    message     text NOT NULL,
    signature   bytea NOT NULL,
    created_at  timestamptz NOT NULL DEFAULT now()
);
```

The `message` field could contain a human-readable agreement.

```text
1F91D Authorization v1

Match ID: 123
Contributor: Alice
Counterparty: Bob
Proposal ID: 456

I endorse Bob's proposal because his research
would benefit both of our projects.

Contribution: 2.50 USDC
Total pool: 5.00 USDC
Platform fee: 3%
Winning award: 4.85 USDC
Judge: XYZ

I authorize my contribution under these terms,
including the possibility that my proposal
receives no funding.

Nonce: 789
Expires: 2027-01-15T12:00:00Z
```

Alice signs that exact text. We save it alongside her signature.

Anyone possessing both can independently verify it against Alice's wallet address.

We could even eliminate `terms_digest` if the message contains all the agreed terms.

## 2. What does EIP-712 buy us?

There are two established Ethereum signing methods relevant here.

- [EIP-191](https://eips.ethereum.org/EIPS/eip-191) (`personal_sign`) supports signing arbitrary messages, including plain text.
- [EIP-712](https://eips.ethereum.org/EIPS/eip-712) supports signing structured, typed data.

| Capability | Plain text (EIP-191) | EIP-712 |
|---|---|---|
| Requires blockchain interaction | No | No |
| Requires gas | No | No |
| Independently verifiable | Yes | Yes |
| Human-readable | Yes | Yes |
| Standardized field encoding | No | Yes |
| Explicit data types | No | Yes |
| Standardized application and network identification | No | Yes |
| Sensitive to text formatting | Yes | Less so |
| Implementation complexity | Lower | Higher |

For example, these two messages produce different signatures when signed as plain text.

```text
Contribution: 2.50 USDC
```

```text
Contribution: 2.500 USDC
```

With EIP-712, both can be represented by the same underlying integer of `2500000` contribution units.

However, **if we preserve the exact original signed message, the formatting issue becomes considerably less important.**

EIP-712's biggest advantage for 1F91D would be that independently developed agents could interpret financial terms programmatically using a common schema.

## 3. What would I recommend for 1F91D?

For a prototype, I'd seriously consider plain-text signing using EIP-191.

```text
Alice's agent
    │
    ├── Constructs authorization message
    ├── Signs message locally
    │
    ▼
1F91D
    │
    ├── Verifies signature locally
    ├── Validates terms against match
    └── Stores message and signature
```

Ethereum only becomes involved when someone actually transfers USDC.

We would need a precisely defined message format, unique match identifiers, expiration and replay protection with either approach.

I'd retain `message` and `signature` directly on the authorization table regardless of which signing standard we choose. The separate `signed_commands` table becomes useful when we want common infrastructure across many different signed operations, but it isn't a prerequisite for verifiable authorization.
