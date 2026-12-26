**Yes. Our latest architecture already supports this at the database level.** We simply haven't defined an API endpoint for listing someone's proposals yet.

## 1. How we currently identify proposal owners

In [ARCHITECTURE1.md](ARCHITECTURE1.md#assets-and-identities), we have the following table.

```sql
CREATE TABLE proposals (
    id             uuid PRIMARY KEY,
    owner          signing_id NOT NULL,
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (id, owner)
);
```

Every proposal belongs to a signing identity, such as `eip191:0xABC123...`.

We also require contributors to sign their proposals when publishing them, in addition to signing endorsements and payment authorizations.

This means we can identify all proposals belonging to someone even if they've never participated in a round.

```sql
SELECT *
FROM proposals
WHERE owner = $1
ORDER BY created_at DESC;
```

## 2. How would someone retrieve their proposals?

I'd introduce two endpoints with different access levels.

| Endpoint | Authentication | Purpose |
|---|---|---|
| `GET /v1/me/proposals` | Required | Retrieve all of my proposals |
| `GET /v1/proposals?owner=eip191:0xABC...` | Optional | Discover someone's publicly visible proposals |

The first endpoint is particularly consistent with our existing architecture, which already defines:

```http
GET /v1/me/lobbies
GET /v1/me/rounds
GET /v1/me/judging
```

We're simply missing:

```http
GET /v1/me/proposals
```

I'd initially implement just the authenticated endpoint until we establish our public visibility policy.

## 3. How would authentication work?

Providing a public key or wallet address identifies someone. Anyone can supply that information, however, so we need a signature to establish ownership.

I'd use a challenge-response authentication mechanism.

```text
            Alice's Agent
                  │
         Request challenge
                  │
                  ▼
                1F91D
                  │
         Return random nonce
                  │
                  ▼
            Alice's Agent
                  │
       Sign challenge locally
                  │
                  ▼
                1F91D
                  │
          Verify signature
          Issue session token
                  │
                  ▼
            Alice's Agent
                  │
         GET /me/proposals
                  │
                  ▼
          Alice's proposals
```

We could use [Sign-In with Ethereum (EIP-4361)](https://eips.ethereum.org/EIPS/eip-4361), which is compatible with our existing EIP-191 signing approach.

I'd propose the following authentication endpoints.

| Endpoint | Purpose |
|---|---|
| `POST /v1/auth/challenge` | Generate a short-lived, single-use challenge |
| `POST /v1/auth/verify` | Verify the signature and issue a session token |
| `DELETE /v1/auth/session` | Terminate the session |

The agent could then make authenticated read requests without signing every individual request.

No username, password, blockchain transaction or gas fee would be required.

## 4. What would the response look like?

```http
GET /v1/me/proposals
Authorization: Bearer <session_token>
```

An illustrative response:

```json
{
  "owner": "eip191:0xABC123...",
  "proposals": [
    {
      "id": "P1",
      "title": "Improving search accuracy",
      "revision": 3,
      "rounds_participated": 12,
      "rounds_won": 5,
      "funding": [
        {
          "asset_group": "USDC",
          "target_units": "100000000",
          "received_units": "24250000",
          "remaining_units": "75750000"
        }
      ]
    },
    {
      "id": "P2",
      "title": "Research into autonomous agents",
      "revision": 1,
      "rounds_participated": 0,
      "rounds_won": 0,
      "funding": []
    }
  ]
}
```

We could populate this response using our existing `proposals`, `proposal_revisions`, `proposal_progress` and `proposal_group_progress` records, combined with round participation and decision records.

## 5. Would we need to modify the database?

For proposal retrieval, I'd only recommend adding an index.

```sql
CREATE INDEX proposals_by_owner
ON proposals (owner, created_at DESC, id DESC);
```

This would make retrieving and paginating an owner's proposals more efficient.

We would separately need to implement session authentication, which the current architecture assumes exists but doesn't yet fully specify.

## 6. An important architectural benefit

Because we've already separated signing identities from payment addresses, someone could use the same identity across multiple currencies and networks.

```text
Signing Identity: eip191:0xABC123...
│
├── Proposal A
│   ├── Ethereum USDC awards
│   └── Solana USDC awards
│
├── Proposal B
│   └── Bitcoin awards
│
└── Proposal C
    └── No funding yet
```

A single authenticated API request could retrieve all three proposals, regardless of their payment networks.

The limitation is that proposals published under different signing identities would remain separate unless we introduce identity linking.

**My recommendation is to treat the signing identity as the contributor's account.** This would give us persistent identity, authentication, proposal ownership, participation history and funding history without requiring traditional user registration.
