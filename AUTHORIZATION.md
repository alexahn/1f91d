# Judge Payout Address Authorization

I would have judges sign a message authorizing their payout address using their **registered judge signing identity**, following the same signing scheme we already use for contributors.

There are two distinct questions we need to answer.

1. **Authorization** — Has the registered judge authorized this payout address?
2. **Ownership** — Does the judge actually control the wallet associated with this address?

I would require the first and make the second optional.

## 1. The judge's signing identity

When a judge registers, we establish their signing identity in the `judges` table.

```sql
signer signing_id NOT NULL UNIQUE
```

An example signing identity is shown below.

```text
eip191:0x742d35Cc6634C0532925a3b844Bc454e4438f44e
```

The judge would use this identity to authorize the following actions.

- Updating their public profile.
- Registering payout addresses.
- Changing payout addresses.
- Disabling payout addresses.
- Submitting judgment decisions.

The judge could use the same signing identity across every supported blockchain.

## 2. Registering a payout address

Suppose Judge A wants to accept USDC compensation on Base.

The service would prepare a human-readable authorization message following the existing [signing conventions in ARCHITECTURE1.md](./ARCHITECTURE1.md#L403).

```text
1F91D v3 register_judge_payout

deployment_id=1f91d-production
signer=eip191:0x742d...
nonce=33953a19-4816-4b43-8190-87e2e2226661
expires_at=2027-01-15T12:05:00Z
judge_id=J1
asset_id=U1
network=eip155:8453
symbol=USDC
payout_address=0xABC123...
```

The judge signs this exact message using [EIP-191 personal signing](https://eips.ethereum.org/EIPS/eip-191).

The judge then submits the address, message and signature.

```http
PUT /v1/me/judge/payout-wallets/U1
```

```json
{
  "address": "0xABC123...",
  "message": "1F91D v3 register_judge_payout...",
  "signature": "0x..."
}
```

The example identifiers and signatures are abbreviated.

## 3. What the server verifies

1. Authenticate the judge.
2. Retrieve the judge's registered signing identity.
3. Reconstruct the expected authorization message.
4. Verify the signature against the registered identity.
5. Verify the nonce and expiration.
6. Validate the payout address for the specified network and asset.
7. Create or associate the externally controlled wallet.
8. Record the authorization and payout association atomically.

Signing the complete instruction prevents the authorization from being repurposed for another asset, address or operation. The server must enforce the signed fields and prevent nonce reuse, consistent with [OWASP transaction authorization guidance](https://cheatsheetseries.owasp.org/cheatsheets/Transaction_Authorization_Cheat_Sheet.html).

## 4. Does the payout wallet also need to sign?

I don't think we should require this initially.

Consider a judge with the following configuration.

| Purpose | Address |
|---|---|
| Signing identity | `eip191:0xAAA...` |
| USDC payout on Base | `0xBBB...` |
| Bitcoin payout | `bc1qCCC...` |
| Solana payout | `7xKXDDD...` |

The judge can authorize all three payout addresses using their registered signing identity.

Requiring a second signature from every payout wallet would introduce additional complexity, particularly when judges want to receive compensation through any of the following destinations.

- Exchange deposit addresses.
- Custodial wallets.
- Organizational treasury wallets.
- Multisignature wallets.
- Wallets on networks with different signing mechanisms.

The judge is explicitly instructing 1F91D where to send their compensation. That instruction is sufficient for authorization, provided we accept that the judge is responsible for selecting a destination they can access.

## 5. Where should we store the signature?

Given our existing three-column `judge_payout_wallets` design, I would introduce a separate append-only authorization history.

```sql
CREATE TABLE judge_payout_authorizations (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    judge_id          uuid NOT NULL REFERENCES judges,
    asset_id          uuid NOT NULL REFERENCES assets,
    wallet_address_id uuid NOT NULL REFERENCES wallet_addresses,
    action            text NOT NULL CHECK (
                          action IN ('register','replace','disable')
                      ),
    signer            signing_id NOT NULL,
    nonce             uuid NOT NULL,
    message           signed_text NOT NULL,
    signature         signed_bytes NOT NULL,
    created_at        timestamptz NOT NULL DEFAULT now(),

    UNIQUE (signer, nonce)
);
```

Additional constraints should bind the signer to the judge, the address to the correct asset and the nonce to the existing command receipt infrastructure.

| Table | Responsibility |
|---|---|
| `judges` | Registered signing identity |
| `wallets` | Wallet metadata |
| `wallet_addresses` | Blockchain addresses |
| `judge_payout_wallets` | Current payout wallet association |
| `judge_payout_authorizations` | Signed history of payout instructions |
| `round_terms` | Frozen payout destination for a particular round |

## 6. Changing a payout address

Suppose a judge replaces their payout address.

I would require a fresh signature authorizing the replacement, including both the previous address and the new address.

```text
1F91D v3 replace_judge_payout

deployment_id=1f91d-production
signer=eip191:0x742d...
nonce=...
expires_at=...
judge_id=J1
asset_id=U1
network=eip155:8453
previous_address=0xABC123...
new_address=0xDEF456...
```

The server would verify that the previous address matches the current registration before applying the change.

Existing authorized rounds would continue using their frozen payout destinations.

## 7. My recommendation

| Requirement | Required |
|---|---|
| Authenticated judge session | Yes |
| Signature from registered judge identity | Yes |
| Signature from payout wallet | No |
| Network-specific address validation | Yes |
| Asset compatibility validation | Yes |
| Unique nonce | Yes |
| Authorization expiration | Yes |
| Permanent signature history | Yes |
| Fresh signature for address changes | Yes |
| Platform management of external private keys | No |

This is consistent with the distinction already established in [ARCHITECTURE1.md](./ARCHITECTURE1.md#L79) between signing identities and payment destinations.

**A judge's signing identity establishes who is authorized to issue instructions. A payout address establishes where those instructions direct compensation.** Keeping those concepts independent makes it considerably easier to support judges across multiple blockchain networks.

## Reusable Authorization Records for Signed Commands

I would generalize the existing `authorizations` table so that every operation requiring a signature can share the same infrastructure. We briefly anticipated this possibility in [SIGNATURE.md](./SIGNATURE.md#L112).

### 1. The current limitation

The existing [`authorizations` table](./ARCHITECTURE1.md#L1213) is tightly coupled to round authorization.

```sql
CREATE TABLE authorizations (
    round_id       uuid NOT NULL REFERENCES round_terms,
    match_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    signer         signing_id NOT NULL,
    nonce          uuid NOT NULL,
    message        signed_text NOT NULL,
    signature      signed_bytes NOT NULL,
    accepted_at    timestamptz NOT NULL DEFAULT clock_timestamp(),

    PRIMARY KEY (round_id, seat),
    UNIQUE (round_id, seat, signer),
    UNIQUE (signer, nonce)
    -- Additional foreign keys omitted
);
```

The `round_id`, `match_id` and `seat` fields prevent us from using this table independently of a round.

The remaining fields are applicable to virtually every signed operation in our application.

### 2. Generalize the authorizations table

I would propose the following structure.

```sql
CREATE TABLE authorizations (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    signer          signing_id NOT NULL,
    action          text NOT NULL,
    nonce           uuid NOT NULL,
    message         signed_text NOT NULL,
    signature       signed_bytes NOT NULL,
    expires_at      timestamptz NOT NULL,
    accepted_at     timestamptz NOT NULL DEFAULT clock_timestamp(),

    UNIQUE (signer, nonce),
    UNIQUE (id, signer, action),

    FOREIGN KEY (signer, nonce)
        REFERENCES command_receipts (actor, nonce),

    CHECK (accepted_at < expires_at)
);
```

This would become a centralized, append-only record of every accepted signed instruction.

#### Supported actions

| Action | Purpose |
|---|---|
| `publish` | Publish a proposal |
| `endorse` | Endorse another contributor's proposal |
| `authorize` | Authorize round funding |
| `decide` | Submit a judgment |
| `report` | Submit a spending report |
| `register_judge` | Register a judge |
| `register_judge_payout` | Register a payout address |
| `replace_judge_payout` | Replace a payout address |
| `disable_judge_payout` | Disable a payout address |
| `update_judge_profile` | Modify a judge's profile |

The same signature verification infrastructure could support every one of these operations.

### 3. Reference authorizations from other tables

Each business-specific table would reference the authorization that permitted its creation or modification.

For example, we could add an `authorization_id` to `judge_payout_wallets`.

```sql
CREATE TABLE judge_payout_wallets (
    judge_id          uuid NOT NULL REFERENCES judges,
    asset_id          uuid NOT NULL REFERENCES assets,
    wallet_id         uuid NOT NULL,
    authorization_id  uuid NOT NULL UNIQUE REFERENCES authorizations,

    PRIMARY KEY (judge_id, asset_id),

    FOREIGN KEY (wallet_id, asset_id)
        REFERENCES wallets (id, asset_id)
);
```

This eliminates the need for a dedicated `judge_payout_authorizations` table if we retain the complete signed instruction in `authorizations`.

The application must additionally verify that the referenced authorization belongs to the judge, permits the intended action and specifies the exact asset and payout address. We should enforce signer and action relationships through composite foreign keys wherever possible.

### 4. Round authorizations

Rounds still require a relationship between their two contributor seats and their respective authorizations.

I would retain a lightweight association table for that purpose.

```sql
CREATE TABLE round_authorizations (
    round_id          uuid NOT NULL REFERENCES round_terms,
    match_id          uuid NOT NULL,
    seat              seat_no NOT NULL,
    signer            signing_id NOT NULL,
    authorization_id  uuid NOT NULL UNIQUE REFERENCES authorizations,

    PRIMARY KEY (round_id, seat),
    UNIQUE (round_id, seat, signer),

    FOREIGN KEY (round_id, seat, signer)
        REFERENCES payment_instructions (round_id, seat, signer),

    FOREIGN KEY (round_id, match_id)
        REFERENCES rounds (id, match_id),

    FOREIGN KEY (match_id, seat, signer)
        REFERENCES endorsements (match_id, seat, signer)
);
```

This preserves the existing round-specific constraints. We would also bind the authorization's signer and action to the association and update the existing deposit, report and round transition references.

### 5. Simplifying existing tables

There is already considerable duplication of signature-related fields throughout `ARCHITECTURE1.md`.

| Table | Currently stores message and signature | Proposed |
|---|---|---|
| `proposal_revisions` | Yes | `authorization_id` |
| `endorsements` | Yes | `authorization_id` |
| `round_authorizations` | Yes, under the existing schema | `authorization_id` |
| `decisions` | Yes | `authorization_id` |
| `round_reports` | Yes | `authorization_id` |
| `judge_payout_wallets` | Proposed | `authorization_id` |

We would still retain business-specific fields and any signer references needed for relational integrity.

### 6. Resulting architecture

```text
command_receipts
        │
        ▼
authorizations
        ├── proposal_revisions
        ├── endorsements
        ├── round_authorizations
        ├── decisions
        ├── round_reports
        └── judge_payout_wallets
```

We would have three distinct responsibilities.

| Component | Responsibility |
|---|---|
| `command_receipts` | Idempotency and request replay handling |
| `authorizations` | Permanent evidence of signed instructions |
| Business-specific tables | Application state and relational constraints |

### 7. What happens when a payout address changes?

Suppose a judge registers a payout address and then replaces it twice.

The generalized `authorizations` table would retain all three signed instructions.

| Authorization | Action | Authorized address |
|---|---|---|
| A1 | `register_judge_payout` | `0x111...` |
| A2 | `replace_judge_payout` | `0x222...` |
| A3 | `replace_judge_payout` | `0x333...` |

The current `judge_payout_wallets` record would reference A3.

Previous authorizations would remain available as historical evidence, and existing rounds would retain their frozen payout destinations.

If we need efficiently queryable historical wallet associations without parsing signed messages, we could version those associations separately.

### 8. Authorization versus signature

One naming consideration is whether we should call this generalized table `authorizations` or `signed_commands`.

| Name | Interpretation |
|---|---|
| `authorizations` | Records actions explicitly authorized by signing identities |
| `signed_commands` | Records every signed application command |
| `signatures` | Stores cryptographic signature evidence |

I slightly prefer **`signed_commands`** because proposal publications, reports and judgments are also signed operations, although they aren't necessarily authorizations in the conventional sense.

However, `authorizations` is a reasonable name if we define it broadly.

### My recommendation

- Generalize the existing `authorizations` table.
- Introduce an `action` field.
- Store the exact signed message and signature once.
- Make authorization records immutable.
- Reference authorizations from business-specific tables.
- Retain `round_authorizations` as a lightweight association table.
- Eliminate the proposed `judge_payout_authorizations` table.
- Centralize signature verification, nonce handling and expiration validation.

**This is the same architectural principle we applied to wallets.** Wallets are reusable infrastructure for financial operations, and authorizations can become reusable infrastructure for establishing verifiable consent and instructions throughout 1F91D.
