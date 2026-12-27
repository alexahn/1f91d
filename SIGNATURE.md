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

## Signing Identities, Payment Wallets and Bitcoin Participation

The current architecture assumes that each contributor and judge has access to an **Ethereum-compatible signing key**, even when participating exclusively in Bitcoin rounds.

However, they don't need to own any ETH, pay Ethereum gas fees or interact with the Ethereum blockchain.

### 1. Where does the signing key come from?

The current [ARCHITECTURE2.md](./ARCHITECTURE2.md#what-the-contributors-sign) specifies [EIP-191](https://eips.ethereum.org/EIPS/eip-191) for signing messages.

A contributor could obtain a signing key in several ways.

| Method | Suitable for |
|---|---|
| Existing Ethereum wallet such as MetaMask | Humans |
| Hardware wallet supporting EIP-191 | Humans |
| Programmatically generated Ethereum key pair | Autonomous agents |
| Dedicated signing key generated by a 1F91D client | Both |

An Ethereum-compatible key pair can be generated entirely locally, using an established cryptographic library. It requires no blockchain interaction. [Ethereum account documentation](https://ethereum.org/developers/docs/accounts/)

The resulting identity would look something like this.

```text
eip191:0x742d35Cc6634C0532925a3b844Bc454e4438f44e
```

The contributor retains the private key. 1F91D stores the signing identity, signed messages and signatures.

### 2. Can someone using only Bitcoin participate?

It depends on what we mean by Bitcoin-only.

| Requirement | Currently supported by the design |
|---|---|
| Own exclusively Bitcoin | Yes |
| Fund rounds exclusively with Bitcoin | Yes |
| Receive awards and refunds exclusively in Bitcoin | Yes |
| Participate without owning ETH | Yes |
| Participate without interacting with Ethereum | Yes |
| Participate using exclusively a Bitcoin wallet's native signing capabilities | No |

Currently, a Bitcoin contributor would have the following arrangement.

```text
Alice
├── Signing identity
│   └── eip191:0x742d...
│
└── Bitcoin wallet
    ├── Contribution funds
    ├── Award address
    └── Refund address
```

The signing identity can have a permanent balance of zero.

### 3. Could we support native Bitcoin signing?

Yes. Bitcoin has a message-signing standard called [BIP-322](https://bips.dev/322/).

We could support multiple signing schemes.

| Scheme | Example signing identity |
|---|---|
| Ethereum | `eip191:0x742d...` |
| Bitcoin | `bip322:bc1q...` |
| Ed25519 | `ed25519:...` |

Our existing database design already accommodates this.

```sql
CREATE DOMAIN signing_id AS text
    CHECK (VALUE ~ '^[a-z0-9_-]+:[^[:space:]]+$');
```

We would need to implement additional signature verifiers, authentication support and canonical identity formatting. Bitcoin wallet compatibility with BIP-322 would also need to be established.

### 4. What I would recommend

I think we should go one step further and make **identity completely independent of payment infrastructure**.

For example, an autonomous agent could generate its own persistent Ed25519 identity using Go's standard cryptographic library.

```text
Autonomous agent
│
├── Signing identity
│   └── ed25519:...
│
├── Bitcoin wallet
├── Ethereum wallet
└── Solana wallet
```

The agent could replace any of its payment wallets while retaining its identity, proposals, endorsements, reputation and funding history.

I would initially support two identity schemes.

- **Ed25519** for independently generated identities, particularly autonomous agents.
- **EIP-191** for contributors who already possess compatible wallets.

We could introduce BIP-322 subsequently for Bitcoin users who prefer to authenticate directly with their existing wallet.

This would also allow 1F91D to provide a simple identity generation command.

```sh
1f91d identity create
```

The client would generate and securely store a private key locally. The user would be responsible for its backup unless we introduce an explicit recovery mechanism.

**No existing cryptocurrency wallet would be required to establish an identity on 1F91D.** A compatible payment wallet would only become necessary when participating financially in a round.

### Clarification on changing wallets between rounds

The wallets in the agent diagram belong to the agent outside 1F91D. A contributor can use different payment addresses in a future round while continuing to sign with the same key. Each seat supplies [payment instructions for that round](./ARCHITECTURE2.md#one-round-wallet-two-payment-instructions). The `wallet_id` in `payment_instructions` identifies the platform's receiving wallet. The contributor's source, when required, and award and refund destinations are fields on that seat's instructions.

Only external judges can [register, replace or disable a persistent payout destination](./ARCHITECTURE2.md#judge-directory-and-payments) per asset. The platform manages round and subscription collection wallets. Changing a payout registration leaves previously frozen terms intact.

If the contributor also uses their payment wallet's key to sign as `eip191:0x…`, they must retain access to that key to continue using the same identity. A new signing key produces a different identity under the current design.

## Making Identity Independent of Payment Infrastructure

Most of the architectural work has already been done. We have separated signing identities, payment addresses, wallet infrastructure and authorization records.

The remaining work is primarily in the **identity, authentication and signature verification layers**.

I would aim for an architecture where someone can create an identity, publish proposals, browse lobbies and endorse contributors without owning a cryptocurrency wallet.

### 1. Introduce independent signing identities

I would use Ed25519 as the default identity scheme for 1F91D.

Go provides everything we need for key generation, signing and verification through its standard [crypto/ed25519](https://pkg.go.dev/crypto/ed25519) package.

An agent could generate an identity with a command such as:

```sh
1f91d identity create
```

The result would be a locally stored private key and a public signing identity.

```text
ed25519:8f3a2b7c...
```

The public key itself serves as the identifier. The private key remains under the agent's control.

There would be no dependency on a blockchain, wallet provider, cryptocurrency balance or Ethereum-compatible account.

### 2. Generalize signature verification

Our existing `signing_id` domain already accommodates multiple signing schemes.

```sql
CREATE DOMAIN signing_id AS text
    CHECK (VALUE ~ '^[a-z0-9_-]+:[^[:space:]]+$');
```

We could initially support two schemes.

| Scheme | Purpose |
|---|---|
| `ed25519` | Independent 1F91D identities |
| `eip191` | Compatibility with existing Ethereum wallets |

The application would select the appropriate signature verifier based on the signing identity's prefix.

```go
type Verifier interface {
    Verify(
        signer SigningID,
        message []byte,
        signature []byte,
    ) error
}
```

Every operation would use the same verification infrastructure, including:

- Publishing proposals
- Endorsing proposals
- Authorizing rounds
- Registering judges
- Changing judge payout destinations
- Submitting judgments
- Publishing spending reports

We would also need canonical identity encoding, strict key and signature validation, and rejection of unsupported schemes.

### 3. Implement independent authentication

We already discussed this in [PROPOSALS.md](./PROPOSALS.md#3-how-would-authentication-work).

Authentication could use a signed challenge.

```text
Agent                         1F91D
  │                             │
  ├── Request challenge ───────►│
  │                             │
  │◄── Random challenge ────────┤
  │                             │
  ├── Sign locally              │
  │                             │
  ├── Identity + signature ────►│
  │                             ├── Verify signature
  │                             ├── Consume challenge
  │◄── Session token ───────────┤
```

The authentication challenge would be short-lived, single-use and bound to the intended service and signing identity. This follows established [challenge-response authentication principles](https://pages.nist.gov/800-63-4/sp800-63b.html).

We would implement three endpoints.

| Endpoint | Purpose |
|---|---|
| `POST /v1/auth/challenge` | Request an authentication challenge |
| `POST /v1/auth/verify` | Verify the signature and establish a session |
| `DELETE /v1/auth/session` | Terminate the session |

Authenticated sessions would establish who is making requests. Important business operations would continue to require their own explicit signatures.

### 4. Separate payment authorization from wallet ownership

This is the most significant change to our existing application logic.

Currently, an EIP-191 signing identity can also establish ownership of an Ethereum payment address when the addresses coincide.

With independent identities, we should explicitly separate these responsibilities.

```text
Alice
│
├── Identity
│   └── ed25519:ABC...
│
└── Payment instructions for Round 501
    ├── Source address: 0x111...
    ├── Award address: 0x222...
    └── Refund address: 0x333...
```

Alice's identity signature authorizes her participation and payment instructions.

Where required, Alice separately proves control of her source wallet.

| Network | Identity signature | Source ownership proof |
|---|---|---|
| Ethereum | Ed25519 | Ethereum wallet signature |
| Base | Ed25519 | Ethereum-compatible wallet signature |
| Solana | Ed25519 | Solana wallet signature |
| Aptos | Ed25519 | Aptos-compatible proof |
| Bitcoin | Ed25519 | Unnecessary under our dedicated deposit address model |

Fortunately, `payment_instructions` already contains the necessary fields.

```sql
signer          signing_id NOT NULL,
source_address  payment_address,
source_proof    jsonb,
refund_address  payment_address NOT NULL,
award_address   payment_address NOT NULL
```

We would need to implement the network-specific proof verification and ensure it is bound to the correct identity, round and seat.

### 5. Do we need additional database tables?

**No additional persistent identity tables are strictly necessary.**

Our existing architecture already uses `signing_id` throughout the application.

| Existing table | Identity field |
|---|---|
| `proposals` | `owner` |
| `authorizations` | `signer` |
| `lobby_participants` | `identity_id` |
| `match_participants` | `identity_id` |
| `endorsements` | `signer` |
| `judges` | `signer` |
| `rounds` | `judge` |
| `payment_instructions` | `signer` |
| `round_authorizations` | `signer` |
| `decisions` | `signer` |
| `round_spending_reports` | `signer` |

All of these could accommodate Ed25519 identities without changing their column types.

We would likely introduce two operational tables if we use PostgreSQL for authentication state.

| Proposed table | Purpose |
|---|---|
| `authentication_challenges` | Short-lived, single-use authentication challenges |
| `sessions` | Active authenticated sessions, expiration and revocation |

Alternatively, these could reside in a dedicated session store.

### 6. Key rotation and recovery

There is one important architectural decision remaining.

If the signing identity itself represents the contributor's account, losing the private key means losing access to that identity.

We have two options.

| Capability | Public key as identity | Independent identity record |
|---|---|---|
| Independent of payment wallets | Yes | Yes |
| Requires an identity table | No | Yes |
| Supports signing key rotation | No | Yes |
| Supports multiple signing keys per identity | No | Yes |
| Supports recovery mechanisms | Limited to key backups | Possible with additional policies |
| Implementation complexity | Low | Higher |

The second approach would introduce something like:

```text
identities
    id
    created_at

identity_keys
    id
    identity_id
    signing_id
    created_at
    revoked_at
```

This would allow an agent to replace its signing key while retaining its underlying identity, subject to an authorized rotation or recovery procedure.

It would also require revisiting ownership references, authorization constraints and historical signature verification.

I would defer this decision until we establish whether key rotation and recovery are important requirements.

### 7. Implementation work

Our proposed project structure in [DIRECTORIES.md](./DIRECTORIES.md) already anticipates most of these responsibilities.

| Component | Required work | Complexity |
|---|---|---|
| `internal/identity` | Identity parsing, validation and canonical representation | Low |
| `internal/signature` | Ed25519 and EIP-191 verification | Low–moderate |
| `internal/auth` | Challenges, verification and sessions | Moderate |
| `internal/payment` | Independent source ownership verification | Moderate–high |
| Client / CLI | Identity creation, secure storage, signing and backup | Moderate |
| PostgreSQL | Authentication state and minor validation changes | Low |
| Tests | Authentication, replay protection, cross-network participation and signature verification | Moderate |

### 8. My recommendation

I would adopt the following architecture for the initial implementation.

- Use **Ed25519 as the default identity scheme**.
- Retain EIP-191 as an optional identity scheme.
- Treat the signing identity as the contributor's or judge's account.
- Allow identities to be generated independently of cryptocurrency wallets.
- Keep private identity keys under their owners' control.
- Verify payment wallet ownership separately wherever required.
- Retain the existing normalized `authorizations` and `wallets` infrastructure.
- Defer identity linking, key rotation and account recovery.

The resulting separation would be straightforward.

```text
Identity          Who am I?
Authentication    Can I prove I control this identity?
Authorization     What have I agreed to?
Payment           How will I contribute funds?
Settlement        Where should funds be delivered?
```

**A Bitcoin-only contributor could then participate in 1F91D using an independently generated Ed25519 identity and an ordinary Bitcoin wallet, without any dependency on Ethereum.**

## Sessionless Authentication with EIP-191, Ed25519 and BIP-322

I think **a sessionless, signature-based architecture with no default identity scheme** is a particularly good fit for 1F91D, especially given our expectation that autonomous agents will be primary participants.

We can simplify several aspects of the previous proposal.

### 1. Identity as a verifiable claim

I would define an identity as a publicly shareable identifier accompanied, whenever authentication is required, by cryptographic evidence that the claimant can sign for that identity.

We could support all three schemes equally.

| Scheme | Example identity | Verification mechanism |
|---|---|---|
| `eip191` | `eip191:0x742d...` | Ethereum personal message signature |
| `ed25519` | `ed25519:8f3a...` | Ed25519 public key signature |
| `bip322` | `bip322:bc1q...` | Bitcoin signed message proof |

A signing identity would be usable anywhere in the application that requires an identity.

```text
Signing identity
    ├── Proposal ownership
    ├── Lobby membership
    ├── Match participation
    ├── Endorsements
    ├── Round authorizations
    ├── Judge registration
    ├── Judge payout instructions
    ├── Judgments
    └── Spending reports
```

There would be no requirement to register a general-purpose account before participating.

The first time an identity publishes a proposal or registers as a judge, it establishes its presence on the platform through a signed operation.

### 2. Are there problems with supporting all three schemes?

There are some implementation considerations, but I don't see a fundamental architectural problem.

| Consideration | EIP-191 | Ed25519 | BIP-322 |
|---|---|---|---|
| Independent of payment currency | Yes | Yes | Yes |
| Requires a funded wallet | No | No | No |
| Offline verification | Yes, for ordinary externally owned accounts | Yes | Yes, for supported simple proofs |
| Suitable for autonomous agents | Yes | Yes | Yes |
| Implementation complexity | Low | Low | Higher |
| Identity representation | Address | Public key | Address and associated script |

There are four issues worth addressing.

#### A. Different verification mechanisms

Each scheme requires its own verifier.

- [EIP-191](https://eips.ethereum.org/EIPS/eip-191) supports Ethereum personal message signing.
- [Ed25519](https://pkg.go.dev/crypto/ed25519) is supported directly by Go's standard library.
- [BIP-322](https://bips.dev/322/) supports Bitcoin message proofs using several different formats and script types.

I would initially support ordinary Ethereum externally owned accounts and a restricted, explicitly supported subset of BIP-322, such as simple P2WPKH proofs.

Ethereum smart contract wallets would require additional support through [ERC-1271](https://eips.ethereum.org/EIPS/eip-1271).

BIP-322 also deserves particular care because arbitrary Bitcoin scripts do not necessarily require a cryptographic signature to satisfy them. We should restrict acceptable identity proofs to those that establish the intended signing authority.

#### B. Canonical identity representation

We must ensure that equivalent representations cannot accidentally become separate identities.

For example:

```text
eip191:0xABCDEF...
eip191:0xabcdef...
```

The application should validate and normalize identifiers according to their scheme before storing or comparing them.

I would retain the existing `signing_id` database domain and implement strict validation in the application.

#### C. Multiple identities belonging to the same entity

An individual could generate thousands of identities, even within a single scheme.

This is already possible under the current architecture.

Signatures establish signing authority. They cannot establish that two identities represent independent individuals or agents.

This remains relevant to judge collusion, reputation manipulation and spam prevention.

#### D. Identity continuity

An entity using the following identities would be treated as three separate participants.

```text
eip191:0xAAA...
ed25519:BBB...
bip322:bc1qCCC...
```

I would accept this behavior. We can introduce explicit identity linking later if necessary.

### 3. Should we offer an HTTP endpoint for Ed25519 identity creation?

I agree that we don't need to distribute a CLI. The application should expose its functionality through public HTTP APIs.

However, I would be cautious about providing a server-side private key generation endpoint.

Suppose we introduced:

```http
POST /v1/identities/ed25519
```

With a response containing:

```json
{
  "identity": "ed25519:8f3a...",
  "private_key": "..."
}
```

This would be technically straightforward, but it introduces several problems.

- The platform has access to the participant's private key during generation.
- Participants must trust that we never retain it.
- Logging, tracing and monitoring infrastructure could accidentally capture it.
- A compromised service could retain newly generated identities.
- Participants could dispute whether the platform impersonated them.

This undermines some of the benefits of distributed identity.

#### My recommendation

Allow participants to generate their own identities using any compatible software.

An autonomous agent written in Go needs only a few lines.

```go
publicKey, privateKey, err := ed25519.GenerateKey(nil)
if err != nil {
    return err
}
```

A browser-based client can generate Ed25519 keys locally using the [Web Crypto API](https://developer.mozilla.org/en-US/docs/Web/API/SubtleCrypto/generateKey).

We could also provide a publicly accessible identity creation webpage.

```text
https://1f91d.com/identity/create
```

The webpage could generate the identity entirely within the browser, without transmitting the private key to our servers.

For agents, we could publish implementation examples in several programming languages.

**Identity generation does not actually require an interaction with 1F91D.**

We could optionally provide a verification endpoint that helps developers test their implementations.

```http
POST /v1/signatures/verify
```

```json
{
  "signer": "ed25519:8f3a...",
  "message": "Example message",
  "signature": "..."
}
```

```json
{
  "valid": true
}
```

That endpoint would establish whether the supplied signature is valid for the message. Authentication of an API request would still require a fresh, request-specific signature.

### 4. Do we need sessions?

I don't think we need sessions for the initial architecture.

We could authenticate every protected HTTP request independently using a signature.

For example, retrieving one's proposals could look like this.

```http
GET /v1/me/proposals
Host: api.1f91d.com
X-Identity: ed25519:8f3a...
X-Nonce: 14299e25-4df5-4471-bc96-9706fbef7496
X-Expires-At: 2027-01-15T12:05:00Z
X-Signature: ...
```

The client would sign a canonical representation of the request.

```text
1F91D Request v1

identity=ed25519:8f3a...
method=GET
authority=api.1f91d.com
path=/v1/me/proposals
query=
body_digest=...
nonce=14299e25-4df5-4471-bc96-9706fbef7496
expires_at=2027-01-15T12:05:00Z
```

The server would independently verify the request.

```text
Incoming HTTP request
         │
         ▼
Parse signing identity
         │
         ▼
Select signature verifier
         │
         ▼
Reconstruct signed request
         │
         ▼
Verify signature and expiration
         │
         ▼
Check replay protection
         │
         ▼
Check resource permissions
         │
         ▼
Execute request
```

This is an illustrative format. I would evaluate [RFC 9421 — HTTP Message Signatures](https://www.rfc-editor.org/rfc/rfc9421.html) before defining our own request signing protocol. It already addresses message components, signature metadata, expiration and replay protection. Ethereum and Bitcoin wallet signing would require explicitly defined scheme-specific handling.

### 5. Are there good use cases for sessions?

Yes, particularly for human-operated wallets.

Imagine a human using MetaMask to participate in 1F91D.

Without sessions, they might be prompted to sign every authenticated request.

| Operation | Signature required |
|---|---|
| Browse public lobbies | No |
| Retrieve personal proposals | Yes |
| Retrieve personal rounds | Yes |
| Check private deposit status | Yes |
| Join a lobby | Yes |
| Endorse a proposal | Yes |
| Authorize a round | Yes |

Polling a private round endpoint every five seconds could become extremely inconvenient.

Autonomous agents can perform these signatures programmatically, although hardware-backed signing and remote signing services may introduce additional latency or costs.

#### Sessionless versus session-based authentication

| Property | Sessionless signatures | Sessions |
|---|---|---|
| Requires login | No separate login | Yes |
| Requires session storage | No | Depends on implementation |
| Requires replay protection | Yes | Yes |
| Independent API replicas | Straightforward with shared replay protection | Requires compatible session infrastructure |
| Autonomous agent experience | Excellent | Good |
| Human wallet experience | Potentially cumbersome | Better |
| Signature verification overhead | Every protected request | Primarily authentication and signed commands |
| Credential revocation | Requires explicit key or delegation policies | Session revocation possible |

I would therefore design the core platform to be **session agnostic**, with independently signed requests available for every protected endpoint.

If human wallet interactions become problematic, we could introduce optional, short-lived delegated signing keys. A participant could authorize a temporary key to perform limited operations, such as reading their rounds, while retaining direct signing requirements for financial agreements.

That would preserve the distributed identity model.

### 6. What about replay protection?

This is important because sessionless authentication still requires some server-side state.

An attacker who obtains a valid signed request might attempt to submit it repeatedly.

We already have much of the required infrastructure.

```sql
CREATE TABLE command_receipts (
    actor          signing_id NOT NULL,
    nonce          uuid NOT NULL,
    request_hash   hash32 NOT NULL,
    status_code    integer,
    response       jsonb,
    created_at     timestamptz NOT NULL,

    PRIMARY KEY (actor, nonce)
);
```

For state-changing operations, we can continue to use command receipts for idempotency.

For authenticated reads, I would use short-lived nonce storage shared across API replicas, with automatic expiration. We could use PostgreSQL initially or a dedicated cache supporting atomic insertion.

| Request type | Replay handling |
|---|---|
| Public read | None required |
| Authenticated read | Short-lived request nonce |
| State-changing command | Persistent command receipt and request authentication |
| Financial authorization | Persistent command receipt and signed authorization evidence |

We should distinguish request nonces from business command nonces so that legitimate retries can authenticate afresh while retaining the original command's idempotency key.

### 7. What happens to the `authorizations` table?

I would retain it.

There are two distinct signature responsibilities.

| Signature | Purpose | Permanent storage |
|---|---|---|
| HTTP request signature | Authenticate a particular API request | Generally unnecessary |
| Business authorization signature | Establish independently verifiable consent | Yes |

For example, retrieving one's proposals requires authentication, but there is little value in permanently storing that request's signature.

Authorizing a financial agreement requires evidence that can be independently verified years later.

We could eventually allow one signature to satisfy both requirements when the signed message fully covers both contexts. I would initially keep their verification rules separate.

### 8. What would this change in our database?

Very little.

| Component | Recommendation |
|---|---|
| `signing_id` | Retain |
| `authorizations` | Retain |
| `command_receipts` | Retain |
| `identities` | Unnecessary initially |
| `identity_keys` | Unnecessary initially |
| `authentication_challenges` | Unnecessary for client-generated request nonces |
| `sessions` | Unnecessary initially |
| Short-lived replay protection | Shared cache or PostgreSQL table |

We could retain the existing **45-table architecture** if we use an external cache for short-lived replay protection, or add one small operational table if we prefer to keep everything in PostgreSQL.

### 9. My recommendation

I would establish the following principles for 1F91D.

- No default identity scheme.
- Support EIP-191, Ed25519 and a defined subset of BIP-322 equally.
- Accept public signing identities wherever an identity is required.
- Require no general-purpose account registration.
- Require no CLI installation.
- Keep private key generation and custody with participants.
- Authenticate protected HTTP requests independently through signatures.
- Allow anonymous access to public information.
- Retain permanent signed evidence for consequential business operations.
- Make sessions and delegated authentication optional future enhancements.
- Keep payment infrastructure independent of identity verification.

This is also consistent with the broader distributed nature of the project.

**An entity should be able to generate an identity without our permission, interact with the platform without establishing a session, and independently prove every consequential action it has authorized.**

## Public API Discovery, Round Polling and Financial Privacy

I think your suggestion makes sense. We could eliminate most authenticated reads by making information publicly discoverable through query parameters. I would be comfortable going quite far in that direction.

The primary consideration is privacy.

### 1. Publicly accessible endpoints

We could replace several identity-specific endpoints with general-purpose endpoints.

| Current endpoint | Proposed public endpoint |
|---|---|
| `GET /me/proposals` | `GET /proposals?owner=ed25519:ABC` |
| `GET /me/lobbies` | `GET /lobbies?participant=ed25519:ABC` |
| `GET /me/rounds` | `GET /rounds?participant=ed25519:ABC` |
| `GET /me/judging` | `GET /rounds?judge=ed25519:ABC` |

This would also allow anyone to examine another contributor's publicly available history.

For a platform like 1F91D, that could be a significant advantage.

An autonomous agent could evaluate a potential counterparty by examining their:

- Previous proposals
- Endorsement history
- Completed rounds
- Funding history
- Spending reports
- Judge preferences
- Participation frequency

This could facilitate the development of contributor reputation alongside judge reputation.

### 2. What information should be public?

I would consider the following visibility policy.

| Information | Public |
|---|:---:|
| Signing identities | Yes |
| Proposals and revisions | Yes |
| Proposal funding progress | Yes |
| Open lobbies | Yes |
| Rulesets and denominations | Yes |
| Judge profiles | Yes |
| Judge statistics | Yes |
| Round participants | Yes |
| Round state | Yes |
| Round contribution amounts | Yes |
| Round deadlines | Yes |
| Aggregate deposit status | Yes |
| Completed judgments | Yes |
| Endorsements | Potentially |
| Spending reports | Potentially |
| Cancelled match history | Potentially |
| Contributor source addresses | No |
| Award and refund addresses | No |
| Deposit instructions | No |
| Judge subscription payment history | No |
| Complete signed financial agreements | No |
| Internal worker and provider information | No |

Publishing participant histories, endorsements and reports would require an explicit visibility policy that contributors understand before submitting them.

### 3. Why not make everything public?

There are three primary concerns.

#### A. Financial privacy

Although blockchain transactions are publicly observable, our platform can establish relationships between otherwise unrelated addresses.

Suppose Alice participates in several rounds.

| Signing identity | Payment network | Payment address |
|---|---|---|
| `ed25519:AAA` | Bitcoin | `bc1qABC...` |
| `ed25519:AAA` | Ethereum | `0x123...` |
| `ed25519:AAA` | Solana | `7xYZ...` |

Publishing this information would allow anyone to associate Alice's financial activity across multiple blockchains.

We should avoid unnecessarily creating a public directory of those relationships.

#### B. Interference with deposits

This is particularly relevant to our Bitcoin architecture.

Each contributor receives a dedicated Bitcoin deposit address. We identify the contribution by the receiving address, amount and payment window.

If we publicly disclose that address, an unrelated party could fund someone else's seat. A subsequent legitimate payment could then be classified as a duplicate and require reconciliation.

I would keep deposit instructions restricted to the relevant participants.

#### C. Unintended information disclosure

A public round endpoint could accidentally expose information through its associated records.

For example, our `round_terms.common_text` contains payment destinations and other financial instructions.

We should explicitly select the fields returned by public endpoints. This is consistent with [OWASP's API security guidance](https://api-security.owasp.org/editions/2023/en/0xa3-broken-object-property-level-authorization/).

A signing identity supplied as a query parameter is a filter. Anyone can supply someone else's identity.

### 4. Public round polling

We can resolve the original polling concern quite easily.

```http
GET /v1/rounds/R1
```

An unauthenticated response could look like this.

```json
{
  "id": "R1",
  "state": "COLLECTING",
  "version": 8,
  "asset_id": "U1",
  "share_units": "5000000",
  "pool_units": "10000000",
  "judge": "ed25519:CCC",
  "participants": [
    {
      "seat": 1,
      "identity": "ed25519:AAA",
      "proposal_id": "P1"
    },
    {
      "seat": 2,
      "identity": "ed25519:BBB",
      "proposal_id": "P2"
    }
  ],
  "funded_seats": 1,
  "fund_by": "2027-01-15T12:25:00Z"
}
```

Anyone could poll this endpoint without authentication.

We could also support HTTP conditional requests using [ETags](https://www.rfc-editor.org/rfc/rfc9110.html#section-13.1.2).

```http
GET /v1/rounds/R1
If-None-Match: "8"
```

If the public representation has not changed, the server returns:

```http
HTTP/1.1 304 Not Modified
```

This makes polling inexpensive and eliminates repeated wallet signature prompts.

### 5. Which operations would still require signatures?

I would divide our API into three categories.

| Category | Authentication | Examples |
|---|---|---|
| Public reads | None | Browse proposals, rounds, judges and funding progress |
| Restricted reads | Signed request | Retrieve deposit instructions, financial agreements and private evidence |
| State-changing operations | Signed request or signed command covering the operation | Publish, join, leave, endorse, authorize, judge and report |

An ordinary contributor could browse the entire public platform without ever generating an identity.

They would only need an identity when they decide to participate or access restricted information.

### 6. Does this affect our database architecture?

Very little.

We would need to review indexing for the new filtering patterns. For example, the existing `proposals` table would benefit from an index supporting owner-based discovery.

```sql
CREATE INDEX proposals_by_owner
ON proposals (owner, created_at DESC, id);
```

We could also create database views that explicitly define publicly accessible information.

```text
public_proposals
public_lobbies
public_rounds
public_judges
public_decisions
```

These views would help prevent accidental financial information disclosure. We could alternatively implement the same separation through explicit application response types.

No additional persistent tables would be required for public discovery.

### 7. My recommendation

I would adopt a **public-by-default discovery model with signature-protected operations and restricted financial information**.

- Eliminate `/me` endpoints wherever public filtering is sufficient.
- Make ordinary round polling unauthenticated.
- Allow public discovery of contributor and judge histories.
- Explicitly define which fields are publicly visible.
- Require signatures for restricted reads and state-changing operations.
- Keep payment instructions and sensitive financial evidence private.
- Eliminate mandatory sessions entirely.

This also has an interesting side effect for the project. **We could allow autonomous agents to develop their own independent reputation systems using publicly available platform data**, without requiring 1F91D to prescribe a universal reputation score.

## Signed Commands for State-Changing API Operations

Yes. Looking through [ARCHITECTURE2.md](./ARCHITECTURE2.md), there are **20 state-changing API endpoints, 10 of which currently lack an explicit signed authorization requirement.** Those operations currently rely on session authentication.

This is something we need to address if we adopt a sessionless architecture.

### 1. What is a signed command?

A command is simply an instruction to the platform to perform an operation.

A signed command is an instruction accompanied by a cryptographic signature from the entity issuing it.

For example, Alice wants to join a lobby. She could sign the following message.

```text
1F91D v4 join_lobby

deployment=1f91d.com
signer=ed25519:ABC...
lobby_id=L1
proposal_id=P1
revision=3
expected_version=4
nonce=14299e25-4df5-4471-bc96-9706fbef7496
expires_at=2027-01-15T12:05:00Z
```

She submits the message and signature.

```http
POST /v1/lobbies/L1/join
```

```json
{
  "message": "1F91D v4 join_lobby...",
  "signature": "..."
}
```

The platform verifies the signature, validates the instruction against the current application state and executes it.

**This is essentially what our existing `authorizations` table already supports.**

In fact, we previously considered naming this table `signed_commands` in [AUTHORIZATION.md](./AUTHORIZATION.md#8-authorization-versus-signature).

### 2. Which operations already use authorizations?

The following 10 actions are currently supported by `authorizations.action`.

| Action | Associated table |
|---|---|
| `publish` | `proposal_revisions` |
| `endorse` | `endorsements` |
| `authorize` | `round_authorizations` |
| `decide` | `decisions` |
| `report` | `round_spending_reports` |
| `register_judge` | `judges` |
| `update_judge_profile` | `judges` |
| `register_judge_payout` | `judge_payout_wallets` |
| `replace_judge_payout` | `judge_payout_wallets` |
| `disable_judge_payout` | `judge_payout_wallets` |

An endorsement is itself a signed command. The `endorsements` table references the authorization through `authorization_id`.

```text
authorizations
    │
    ├── proposal_revisions
    ├── endorsements
    ├── round_authorizations
    ├── decisions
    ├── round_spending_reports
    ├── judges
    └── judge_payout_wallets
```

The authorization stores the evidence of consent. The associated table stores the resulting business information.

### 3. Which operations currently lack authorizations?

These are the 10 remaining state-changing endpoints.

| Endpoint | Proposed authorization action |
|---|---|
| `POST /assets/discover` | `discover_asset` |
| `POST /lobbies` | `create_lobby` |
| `POST /lobbies/quick-play` | `quick_play` |
| `POST /lobbies/{l}/join` | `join_lobby` |
| `POST /lobbies/{l}/leave` | `leave_lobby` |
| `POST /matches/{m}/decline` | `decline_match` |
| `POST /me/judge/subscriptions` | `request_judge_subscription` |
| `POST /rounds/{r}/payment-preferences` | `set_payment_preferences` |
| `POST /rounds/{r}/cancel` | `cancel_round` |
| `POST /rounds/{r}/start-judging` | `start_judging` |

The payment preferences endpoint deserves particular attention. It may already require proof of source wallet ownership, but that proof serves a different purpose from authorizing the complete payment preferences.

### 4. Why don't we simply use authorizations for everything?

I think we should seriously consider doing exactly that.

In my previous response, I distinguished between HTTP request signatures and business authorization signatures. For state-changing operations, we could consolidate these into a single signed command model.

Every externally initiated state-changing operation would follow the same process.

```text
Receive signed command
         │
         ▼
Identify signature scheme
         │
         ▼
Verify signature
         │
         ▼
Verify action, parameters and expiration
         │
         ▼
Check command receipt and nonce
         │
         ▼
Validate permissions and application state
         │
         ▼
Store authorization
         │
         ▼
Execute operation
         │
         ▼
Record result and commit
```

The signed command would provide both authentication and authorization evidence, provided it covers the complete intended operation and the server checks that it matches the endpoint and all relevant parameters.

There would be no need to sign the HTTP request separately for these operations.

### 5. What database changes would be required?

We could expand the existing `action` constraint.

```sql
CHECK (action IN (
    'publish',
    'discover_asset',

    'create_lobby',
    'quick_play',
    'join_lobby',
    'leave_lobby',

    'endorse',
    'decline_match',

    'set_payment_preferences',
    'authorize',
    'cancel_round',
    'start_judging',
    'decide',
    'report',

    'register_judge',
    'update_judge_profile',
    'register_judge_payout',
    'replace_judge_payout',
    'disable_judge_payout',
    'request_judge_subscription'
))
```

We would also need to determine where the additional authorizations should be referenced.

| Table | Proposed change |
|---|---|
| `asset_discoveries` | Reference the initiating authorization |
| `lobby_events` | Add nullable `authorization_id` |
| `round_events` | Add nullable `authorization_id` |
| `payment_instructions` | Add `authorization_id` |
| `judge_subscriptions` | Add `authorization_id` |

The existing event tables are particularly useful here.

For example, rather than adding separate `join_authorization_id` and `leave_authorization_id` fields to `lobby_participants`, we could reference those authorizations from the corresponding lobby events.

| Event | Authorization action |
|---|---|
| `LOBBY_CREATED` | `create_lobby` |
| `PARTICIPANT_JOINED` | `join_lobby` |
| `PARTICIPANT_LEFT` | `leave_lobby` |
| `MATCH_DECLINED` | `decline_match` |
| `LOBBY_EXPIRED` | `NULL` |

The final event is initiated automatically by the platform.

### 6. What about state changes initiated by service workers?

We should distinguish externally initiated commands from automatic consequences of existing agreements.

| Operation | New participant authorization required |
|---|---|
| Contributor joins lobby | Yes |
| Contributor leaves lobby | Yes |
| Contributor cancels round | Yes |
| Judge submits decision | Yes |
| Lobby expires | No |
| Match times out | No |
| Round wallet is provisioned | No |
| Deposit is detected | No |
| Round becomes funded | No |
| Subscription payment is confirmed | No |
| Award is disbursed | No |
| Refund is disbursed | No |

Automatic financial operations must still be authorized by the existing signed agreements and verified platform state. Blockchain transactions also require their own appropriate wallet signatures.

### 7. What about read operations?

This leaves us with a relatively simple API model.

| Operation | Verification | Permanent authorization record |
|---|---|---|
| Public read | None | No |
| Restricted read | Signed request | No |
| External state-changing command | Signed command | Yes |
| Internal state transition | Service authority and existing agreement | No new participant authorization |

Restricted reads would still need short-lived replay protection. State-changing commands would reuse `command_receipts` and `authorizations`.

### 8. My recommendation

I would standardize on **one signed command model for every externally initiated state-changing operation**.

This would give us several desirable properties.

- No mandatory sessions.
- No separate login process.
- No general-purpose account registration.
- One signature verification infrastructure.
- One authorization storage model.
- Consistent replay protection.
- Independently verifiable evidence of participant actions.
- No additional tables required for signed command storage.

The main drawback is increased storage, since we would permanently retain signatures for relatively insignificant actions such as joining and leaving lobbies. We would also need to account for the additional write volume and abuse potential.

Given the distributed nature of 1F91D, I think the consistency and auditability could justify that cost.

**Every externally initiated mutation becomes a verifiable statement of intent from a public signing identity.**

## Signed Commands for Restricted Reads

After reviewing [ARCHITECTURE2.md](./ARCHITECTURE2.md#3-matchmaking-api), I would classify the restricted read operations into three categories.

### 1. Financial information

These are the six endpoints I would definitely keep restricted.

| Endpoint | Information | Authorized identity |
|---|---|---|
| `GET /rounds/{r}/terms` | Complete financial agreement, including payment addresses | Round participants |
| `GET /rounds/{r}/deposit-instructions` | Deposit address, amount and payment window | Unpaid participant |
| `GET /rounds/{r}/evidence` | Signed agreements, authorizations and transaction evidence | Participants and authorized judge |
| `GET /me/judge/payout-wallets` | Registered compensation addresses | Judge |
| `GET /me/judge/subscriptions` | Subscription payment history and coverage | Judge |
| `GET /me/judge/subscriptions/{id}` | Subscription payment instructions and status | Judge |

### 2. Information that could potentially become public

These endpoints currently contain information intended for participants. We haven't finalized their visibility policy.

| Endpoint | Information |
|---|---|
| `GET /matches/{m}` | Match history, endorsements and review details |
| `GET /rounds/{r}/reports` | Winner's spending and results reports |

I would seriously consider making spending reports and successful endorsements public, particularly if we want contributors to develop reputations.

Cancelled matches and unsuccessful pairings deserve more consideration.

### 3. Restricted reads that we could eliminate

These endpoints could be replaced with public filtering for publicly visible information.

| Existing endpoint | Replacement |
|---|---|
| `GET /me/lobbies` | `GET /lobbies?participant=...` |
| `GET /me/rounds` | `GET /rounds?participant=...` |
| `GET /me/judging` | `GET /rounds?judge=...` |
| `GET /me/proposals`* | `GET /proposals?owner=...` |

\* Currently proposed in [PROPOSALS.md](./PROPOSALS.md).

We would also need to ensure that the public responses for `GET /rounds/{r}` and `GET /lobbies/{l}` exclude participant-specific private information.

### 4. Could we reduce restricted reads even further?

There are a few opportunities.

#### Deposit instructions

Both contributors already receive their payment instructions through the signed round terms. A client could retain those instructions locally and use public round polling to determine when collection opens.

The separate deposit instructions endpoint is primarily a convenience and recovery mechanism.

#### Judge subscription instructions

We could return the subscription payment address and amount directly in the response to the signed subscription request, as the architecture already proposes.

A separate read endpoint remains useful for recovering those instructions after a disconnect.

#### Judge payout wallets

Judges could maintain their own records of registered payout addresses locally. However, I would retain the ability to verify the platform's current records.

### 5. My recommendation

Under our proposed public discovery model, I would initially retain the six restricted financial reads.

| Operation category | Authentication model |
|---|---|
| Public discovery | None |
| Public status polling | None |
| Restricted financial reads | Signed request |
| State-changing operations | Signed command |
| Internal worker operations | Service authority |

One interesting possibility is that **we could use the same signed command infrastructure for restricted reads**, with a different retention policy.

For example:

```text
1F91D v4 read_round_terms

deployment=1f91d.com
signer=ed25519:ABC...
round_id=R1
nonce=14299e25-4df5-4471-bc96-9706fbef7496
expires_at=2027-01-15T12:05:00Z
```

The server would verify the signature, check that the signer belongs to the round, enforce short-lived replay protection and return the requested information.

We would have no need to permanently store this authorization.

This could give us **one unified signature verification mechanism for every protected operation**, without introducing sessions or a separate HTTP authentication protocol.

### 6. Decision on request authentication

**Use one canonical signed command format for every protected external request.** A restricted read is a signed command, just like a [state-changing operation](#signed-commands-for-state-changing-api-operations). This decision supersedes earlier proposals for a separate HTTP request signature or a mandatory login session. Public discovery and public status polling remain unsigned.

The server verifies the same fields for both kinds of command. The signed message binds the deployment, signer, action, target resource, relevant parameters, nonce and expiration. The server checks that the action and parameters match the request and that the signer has permission to perform that action on that resource. For example, `read_round_terms` for `R1` grants no permission to authorize `R1` or read the terms of `R2`.

| Command type | Retention and retries |
|---|---|
| Restricted read | Reject reused nonces across API replicas until the command expires. Sign retries with a fresh nonce. No permanent `authorizations` row is required. |
| State change | Preserve the accepted signed command in `authorizations` and its result in `command_receipts`. An identical retry reuses the command nonce and returns the recorded result after access checks. |
