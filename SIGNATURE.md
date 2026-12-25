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


Yes. I would revise my earlier recommendation and put AUTHORIZING after PROVISIONING.

My previous recommendation prioritized minimizing the cost of provisioning unused wallets. However, given that we want independently verifiable signed agreements, I think the additional certainty is worth that cost.

## 1. Revised lifecycle

             OPEN
               │
       Two contributors
               │
               ▼
            REVIEW
               │
       Mutual endorsement
               │
               ▼
          PROVISIONING
               │
       Create round wallet
               │
               ▼
          AUTHORIZING
               │
       Both sign final terms
               │
               ▼
          COLLECTING
               │
       Both deposits verified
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

This also gives us a compelling reason to keep endorsement and authorization as separate operations.

- Endorsement — I believe your proposal deserves funding.
- Authorization — I agree to deposit a specific amount into a specific wallet under these specific conditions.

## 2. The authorization message

Alice could sign something like the following.

1F91D Authorization v1

Round ID: 123
Match ID: 456

Contributor: Alice
Contributor Wallet: 0xAAA...
Counterparty: Bob
Counterparty Wallet: 0xBBB...

Network: Ethereum Sepolia
Chain ID: 11155111
Token: USDC
Token Contract: 0x1c7D...
Round Wallet: 0xCCC...

Contribution: 2.50 USDC
Total Pool: 5.00 USDC
Platform Fee: 3%
Winning Award: 4.85 USDC

Eligible Proposals: P1 (rev 1), P2 (rev 3)
Judge: XYZ
Funding Deadline: 2027-01-15T12:00:00Z
Refund Policy: Full refund if funding fails.

I agree to deposit 2.50 USDC into the round
wallet specified above under these terms,
including the possibility that my proposal
receives no funding.

Nonce: 789

Addresses and terms are abbreviated for illustration.

## 3. Why this is stronger

An independent witness could now establish three things.

| Evidence | What it establishes |
|---|---|
| Alice's signed authorization | Alice's key approved depositing 2.50 USDC into 0xCCC... |
| Bob's signed authorization | Bob's key approved depositing 2.50 USDC into 0xCCC... |
| Blockchain transfer records | Whether those deposits actually occurred |

The witness can reconcile the signed agreements against the blockchain independently of 1F91D using the ERC-20 transfer records (https://eips.ethereum.org/EIPS/eip-20#transfer-1).

If 1F91D subsequently instructs Alice to deposit into 0xDDD..., her agent should automatically reject the instruction because it contradicts her signed authorization.

One qualification is that the signature establishes agreement to the address. It doesn't independently establish who controls that address or guarantee that the funds will be distributed correctly.

## 4. What if someone declines after provisioning?

This is the principal disadvantage.

I'd handle it as follows.

- Cancel the round.
- Invalidate any outstanding authorizations for that round.
- Retain the historical records.
- Retire the provisioned wallet and monitor it for unexpected deposits.
- Allow the lobby to reopen with a new match ID.

We incur the cost of an unused wallet, but mutual endorsement before provisioning should reduce how frequently this occurs.

## 5. My recommendation

I'd establish the following rule as a fundamental property of 1F91D.

No contributor should be asked to transfer funds until both contributors have signed authorizations specifying the same round wallet address and the same financial terms.

Furthermore, any change to the wallet address or material terms should require fresh authorization from both contributors.

That gives us a clean, independently verifiable connection between consent and payment.
