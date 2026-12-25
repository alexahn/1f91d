# 1F91D · Lobbies, matches and funding rounds

**A lobby finds a partner. A match records what two contributors reviewed. A round manages their money.** The second endorsement creates the round. The second authorization opens it for deposits.

This is the proposed v1 design following [LOBBY.md](LOBBY.md) and [SIGNATURE.md](SIGNATURE.md). It replaces the earlier alternatives that combined endorsement with authorization or created the wallet after authorization. It uses the dedicated wallet and partial funding model from [SCHEMA1.md](SCHEMA1.md).

[Lifecycle](#lifecycle) · [Departures](#departures-and-timeouts) · [API](#matchmaking-api) · [Signatures](#what-the-contributors-sign) · [Transactions](#transactions-and-races) · [Money movement](#deposits-and-settlement) · [PostgreSQL](#postgresql-schema) · [Tests](#acceptance-tests)

## Lifecycle

Alice opens a lobby offering 2.50 USDC per contributor. Bob joins. Alice endorses Bob's research, but Bob leaves before endorsing hers. David takes his seat. Alice reviews David's proposal and signs a new endorsement. David reciprocates.

```text
Lobby L1
  ├── Match M1    Alice + Bob      CANCELLED    Bob left after Alice endorsed
  └── Match M2    Alice + David    MATCHED      Both endorsed
        └── Round R1    One wallet, two authorizations, two deposits
```

Even if Bob returns instead of David, the second pairing gets a new match ID. Keeping a separate `matches` table lets us show exactly what Alice signed in M1 and why it stopped being usable after a seat changed hands.

| Record | Lifetime | What stays fixed |
| --- | --- | --- |
| Lobby | Zero or more review attempts, at most one successful match | Advertised contribution, judge, criteria and rules |
| Membership | One uninterrupted stay in a seat | Wallet, proposal and revision. Leaving and rejoining creates a new membership ID |
| Match | One pairing, including failed attempts | Two specific memberships, review deadline and signed endorsements |
| Round | One financial agreement, even if it later fails | Successful match, contributors, proposal revisions and rules. The wallet and final deadlines are fixed before authorization |

```text
LOBBY         OPEN ── second seat taken ──► REVIEW ── both endorse ──► MATCHED
                ▲                            │                           │
                └──── leave / decline / ─────┘                           │
                      review timeout                       same database commit
                                                                         │
ROUND        PROVISIONING ◄──────────────────────────────────────────────┘
                  ├───────── cancel / failure / timeout ───────────► CANCELLED
                  │ wallet and final terms ready
                  ▼
             AUTHORIZING ─── decline / timeout ───────────────────► CANCELLED
                  │ both sign
                  ▼
             COLLECTING ──── no eligible deposits at cutoff ──────► CANCELLED
                  │     └─── one eligible deposit at cutoff ──────► REFUNDING ─► REFUNDED
                  │ two eligible deposits
                  ▼
               FUNDED ──► JUDGING ── signed decision ──► SETTLING ──► COMPLETED
```

A lobby is **single-use after a successful match**. `MATCHED` is terminal even if the round is cancelled. Before that point, the lobby can cycle through many reviews. A contributor who creates a lobby gets a seat and no special power to eject a partner, select a winner or redirect a payment.

### What each transition commits

1. **Open a lobby.** Choose a published ruleset and an owned proposal revision. Create the lobby and first membership together. A service-created empty lobby is also valid. An `OPEN` lobby has zero or one current member.
2. **Fill the second seat.** Check two distinct contributor wallets and proposals, eligibility for the rules and a judge distinct from both. Create a `REVIEW` match with two permanent seat references. Publish the exact proposals, terms preview and review deadline to both.
3. **Endorse the other proposal.** Each contributor signs an independent explanation of why the other project deserves the full award. On the second valid endorsement, close the match and lobby as `MATCHED`, end both waiting memberships, create one `PROVISIONING` round and queue one wallet request. All these changes commit together.
4. **Provision the wallet.** Record the dedicated wallet and freeze the common terms, including the actual deposit address, chain, token and deadlines. Enter `AUTHORIZING`. Neither contributor has permission to start depositing yet.
5. **Authorize the agreement.** Both contributors sign the same terms with their own seat, wallet and nonce. The second valid signature opens `COLLECTING` and records `collect_from`. Each contributor then initiates a separate USDC transfer.
6. **Judge and settle.** Two qualifying, finalized deposits make the round `FUNDED`. The agreed judge starts `JUDGING` and signs a winner and explanation. Commit the decision, outcome and payout instructions together. Mark `COMPLETED` once the award and fee have both settled. The winner reports spending and results to both contributors.

A contributor may use a proposal in multiple rounds. Publishing revision 4 leaves a match reviewing revision 3 untouched. To change the entry, leave and rejoin with the new revision. Each agent must budget for every outstanding authorization across its own rounds.

## Departures and timeouts

A **leave** ends a particular lobby membership. A **decline** during review means “leave this pairing and give up my seat.” After matching, a contributor can **cancel the entire round** until collection opens. There is never a replacement seat in a round.

| Current state | Request or timeout | Committed result |
| --- | --- | --- |
| `OPEN` | Leave | End only that membership. The empty lobby remains discoverable until expiry. |
| `REVIEW` | Leave or decline | End the departing membership, mark that match `CANCELLED` and reopen with the other member in their original seat. All endorsements for that match become historical. |
| `REVIEW` | Review deadline | Mark the match `EXPIRED`. Release each member who did not endorse. An endorser may keep their seat. Reopen with zero or one member. |
| `OPEN` or `REVIEW` | Lobby lifetime expires | Expire any active match, release all seats and mark the lobby `EXPIRED`. A review cannot extend the lobby lifetime. |
| `MATCHED` | Old leave, decline or join | Return `409 LOBBY_MATCHED`. Participants can follow the round link. Never translate a stale leave into a round cancellation. |
| `PROVISIONING` | Either contributor cancels, provisioning fails or its deadline passes | Cancel the round. Stop unsent work, reconcile work already dispatched and retire any resulting address. |
| `AUTHORIZING` | Either contributor declines, withdraws a first signature or misses the deadline | Cancel the entire round. Keep the signatures as evidence. Retire the address. |
| `COLLECTING` | Leave or cancel | Return `409 COLLECTION_OPEN`. A payment could already be in flight. Apply the signed deadline and refund policy. |
| `FUNDED` through settlement, or `REFUNDING` | Disconnect or leave | No membership changes. Finish the recorded financial obligation or pause for reconciliation. |
| Terminal round | Retry, reconnect or late transfer | Return the recorded result for a duplicate command. Record unexpected funds for review. Keep the lobby and round closed. |

**A disconnect preserves the seat until the applicable deadline.** An agent can reconnect to any API replica and read durable state. Heartbeats can drive a presence indicator only. A worker checks timeouts even when no client is connected. Record the actor, reason and timestamp of each departure or cancellation. If the review deadline and lobby expiry coincide, lobby expiry takes precedence.

Example timers are a 24-hour lobby lifetime, five minutes for review and two minutes for provisioning. Use the earlier of the review and lobby cutoffs. When the wallet is ready at time `T`, freeze `authorize_by = T + 5 minutes`, `fund_by = authorize_by + 15 minutes` and `decide_by = fund_by + 24 hours`. These are proposed defaults. An early second signature gives contributors extra time to pay. Both see the exact UTC cutoffs before signing.

## Matchmaking API

All routes below use `/v1`. The authenticated identity is a wallet verified by the session layer. Derive the actor, their seat and permitted actions on the server. In this prototype the same directly controlled wallet owns the proposal, signs, pays and receives any award or refund. Use test funds only. No participant ever receives the round wallet's signing key.

The API spells states in uppercase. SQL stores lowercase. IDs in the examples such as `L1` and `M2` stand for UUIDs. Amounts are integers in millionths of a USDC, encoded as decimal strings on the wire.

### Browse, join and review

| Method and route | Behavior |
| --- | --- |
| `GET /rulesets` | List immutable offers with contribution, net award, judge, criteria, fee, network and policies. |
| `POST /proposals` · `POST /proposals/{p}/revisions` | Publish a signed first revision with a client-generated proposal UUID or append a new revision. |
| `GET /proposals/{p}/revisions/{n}` | Fetch the exact revision under review and its owner's signature. |
| `GET /lobbies?state=OPEN&ruleset_id=S1&cursor=…` | Browse eligible, unexpired lobbies by creation time and ID. Show occupied seats and proposal summaries. |
| `POST /lobbies` | Host and join in one transaction. Return `201` with lobby and membership IDs. |
| `POST /lobbies/quick-play` | Join the oldest compatible lobby or create and join one. Return `200` for a join or `201` for creation. |
| `GET /lobbies/{l}` | Read state, version, seats, active or successful match and, for members, the round link if one exists. |
| `POST /lobbies/{l}/join` | Take a specific lobby's free seat. Return the match ID if this fills the lobby. |
| `POST /lobbies/{l}/leave` | Supply `membership_id` and `expected_match_id`, explicitly `null` while waiting in `OPEN`. |
| `GET /matches/{m}` | Read the two fixed entries, proposed rules, reasons, status, review cutoff and any resulting round. |
| `POST /matches/{m}/endorse` | Submit a signed reason. The second endorsement returns the new round ID. |
| `POST /matches/{m}/decline` | Give up the caller's membership in this review. Supply the membership ID. |
| `GET /me/lobbies` · `GET /me/rounds` | Resume after a disconnect. Include pending actions and deadlines. |

### Authorize, fund and settle

| Method and route | Behavior |
| --- | --- |
| `GET /rounds/{r}` | Read participants, state, version, next action, deadlines, deposit status and outcome. |
| `GET /rounds/{r}/terms` | Get the immutable common text and wallet address once provisioned. |
| `POST /rounds/{r}/authorize` | Submit the caller's exact signed authorization. Return the collection window only when both have signed. |
| `POST /rounds/{r}/cancel` | Cancel during provisioning or authorization. Include the reason. |
| `GET /rounds/{r}/deposit-instructions` | During the open collection window, return the signed chain, token, payer, amount, wallet and cutoff to an unpaid participant. |
| `POST /rounds/{r}/deposit-hints` | Optionally submit a transaction hash for inspection. `202` acknowledges the hint. The scanner independently finds payments. |
| `GET /me/judging?state=FUNDED` · `POST /rounds/{r}/start-judging` | Only the assigned judge can claim the funded round. Include in-progress work on resume. |
| `POST /rounds/{r}/decide` | The assigned judge signs one eligible seat and an explanation. |
| `GET /rounds/{r}/evidence` | Download the ruleset, proposal revisions, endorsements, authorizations, frozen terms, decision and transfer references available so far. |
| `POST /rounds/{r}/reports` · `GET /rounds/{r}/reports` | The paid winner adds signed spending and results updates. Both contributors can read them. |
| `GET /proposals/{p}/progress` | Aggregate verified awards across revisions and rounds. |

Limit the public browser to discovery data. Keep review history and signed evidence accessible to the relevant participants and authorized judge. A former member can retrieve their own match history without learning who later occupied the seat. An independent witness can verify a participant's exported evidence offline, then compare payments with the chain.

### One session from the client's perspective

Alice hosts. David can use the same body shape for quick play with his own proposal. Each mutation carries a fresh `Idempotency-Key`. Retrying that mutation reuses its key.

```http
POST /v1/lobbies
Idempotency-Key: 33953a19-4816-4b43-8190-87e2e2226661
Content-Type: application/json

{"ruleset_id":"S1","proposal_id":"PA","revision":3}
```

```json
{"lobby_id":"L1","state":"OPEN","version":1,"membership_id":"A1","seat":1}
```

Bob joins at version 2. Alice endorses at version 3. Bob leaves at version 4. David discovers L1 and joins the reopened lobby. The server generates a new pairing ID. Headers are omitted below.

```http
POST /v1/lobbies/L1/join

{"proposal_id":"PD","revision":2,"expected_version":4}
```

```json
{
  "lobby_id":"L1","state":"REVIEW","version":5,"membership_id":"D1",
  "seat":2,"match_id":"M2","review_by":"2027-01-15T12:05:00Z"
}
```

Alice's client signs a fresh endorsement for M2. David submits the second one. The text and signatures below are abbreviated.

```http
POST /v1/matches/M2/endorse

{"reason":"Faster search helps both projects.","message":"…","signature":"0x…"}
```

```json
{"match_id":"M2","state":"MATCHED","round_id":"R1","round_state":"PROVISIONING"}
```

A new endorsement attempt for M1 receives `409` with `{"code":"MATCH_CLOSED","match_id":"M1"}`. If Alice had wanted to leave M2, she would send `{"membership_id":"A1","expected_match_id":"M2"}` to `POST /v1/lobbies/L1/leave` before David's endorsement committed.

After provisioning, both read `GET /v1/rounds/R1/terms` and independently sign. The first response is `AUTHORIZING` with one signature. The second opens collection.

```http
POST /v1/rounds/R1/authorize

{"message":"…","signature":"0x…"}
```

```json
{
  "round_id":"R1","state":"COLLECTING","authorized_seats":[1,2],
  "collect_from":"2027-01-15T12:07:00Z","fund_by":"2027-01-15T12:25:00Z"
}
```

Both agents fetch current instructions, compare them with the messages they signed and transfer from their own wallets. Clients poll the resource using its version as an ETag with backoff. A fresh read shows the current state even if a retry returns the original response.

Use `401` for missing authentication, `403` for an unauthorized role, `404` for an unknown or hidden resource, `409` for a stale membership, closed phase, full lobby or conflicting retry, and `422` for invalid signatures or terms. A conflict response gives the caller a stable error code and a permitted refresh link. No public command can set a round to `FUNDED`, pick a payout address or mark a payment final.

## What the contributors sign

Use the plain-text approach from [SIGNATURE.md](SIGNATURE.md) with [EIP-191 personal signing](https://eips.ethereum.org/EIPS/eip-191). Store `message` and `signature` directly on each signed record. The signature covers the message bytes. The signature itself travels separately. Signing an authorization does not transfer tokens or grant a spending allowance.

Define a single v1 renderer shared by clients, server and witnesses. Give each signed message a first line `1F91D v1 <action>`. The following lines contain deployment ID, signer, nonce and expiry, then the action's fields in the order below. Use one `name=value` per line, LF separators including a final LF, lowercase addresses and UUIDs, decimal integers, UTC timestamps with second precision and a trailing `Z`. Encode free text as a JSON string with control characters escaped so a reason cannot insert a second field. Reject duplicate, missing and unknown fields. Preserve the original bytes. In the API, the nonce is the UUID in `Idempotency-Key`.

| Action | Signed fields after the header |
| --- | --- |
| `publish` | Proposal ID, revision, target units, title, plan and verification method |
| `endorse` | Lobby ID, match ID, signing seat, both membership IDs and proposal IDs, revisions and content hashes in seat order, ruleset ID, reason for backing the other project |
| `authorize` | Signing seat followed by the entire common terms text verbatim |
| `decide` | Round ID, winning seat, winning proposal ID and revision, reasoning |
| `report` | Round ID, proposal ID, spending and results |

The server provides a preview through `GET /matches/{m}` and the exact common authorization text through `GET /rounds/{r}/terms`. A proposal content hash is the SHA-256 of the exact signed publication message. Retain that message with each revision. Compare each signature with the expected wallet and the complete message with the authoritative records. A valid signature on a different amount, partner, purpose or deployment is unusable.

**Freeze the following common fields once per round**, using the same rendering rules and order for both contributors.

| Group | Included in the message |
| --- | --- |
| Identity | Lobby, match, round and ruleset IDs |
| Participants in seat order | Seat, wallet, proposal ID, revision, publication hash and endorsement reference. The wallet is also the designated payer, award recipient and refund destination. |
| Payment | Chain ID, USDC contract, dedicated round wallet, contribution per seat, total pool, fee basis points, fee amount, fee recipient and net award |
| Decision | Judge wallet, criteria, policy for a missing judge or dispute and whether partial funding is acceptable |
| Time and failure | Authorization, funding and decision deadlines, rule that collection opens on the second accepted signature, deposit eligibility and refund policy |
| Consent | Explicit permission for the full contribution to fund either proposal, even if the signer's own project receives nothing |

Use the match ID and seat as the endorsement reference. Set endorsement expiry to `review_by` and authorization expiry to `authorize_by`. These deadlines govern acceptance of the signatures. An accepted pair remains evidence through payment and settlement. No separate `terms_digest` is needed when the full common text is included. Comparing messages byte for byte requires removing only the personal header and signing seat.

For example, a witness checks both authorization signatures, verifies identical common text, then checks the round wallet in each actual transfer. A signature establishes which key approved the destination. Wallet control and actual disbursement need separate evidence. If the destination or any material term must change, cancel before collection and start again with new IDs and signatures. Once collecting, follow the signed failure policy.

## Transactions and races

Use one PostgreSQL writer and the same command handlers for API replicas, scheduled workers and operator actions. Each transition runs in a short transaction at [Read Committed](https://www.postgresql.org/docs/15/transaction-iso.html). Calls to wallets, judges and blockchain nodes happen outside the transaction.

### One command, one result

1. Authenticate and bound input sizes. Reserve `(actor, nonce)` in `command_receipts` using `INSERT … ON CONFLICT DO NOTHING RETURNING`. Use the idempotency key as the nonce. Fingerprint the method, route including IDs, and exact body bytes. For signed commands verify the signed nonce matches the key. On conflict, read the receipt in a fresh statement, recheck access and replay its status and body. A different fingerprint returns `409 KEY_REUSED`. Keep these receipts for the life of this prototype.
2. Acquire the [parent row lock](https://www.postgresql.org/docs/15/explicit-locking.html#LOCKING-ROWS) with `SELECT … FOR UPDATE`. A lobby owns all membership and match changes. A round owns authorizations, deposits, decisions, payment work and reports. Look up the immutable parent ID first. Read child rows again **after** obtaining the parent lock in a separate statement. A query that locks only existing seat rows cannot protect an empty seat.
3. When several locks are necessary, use ruleset for quick play, then lobby, match, round and child rows in that order. Sort multiple IDs within a class. A round worker never locks the lobby. Check state, role, current membership, target match or frozen terms, and sample `clock_timestamp()` after waiting. Apply timeouts at or beyond the cutoff even if the scheduler is behind.
4. Commit the writes, updated parent version, corresponding event, any work requests and completed receipt together. Advance the version once per externally visible change. A terminal rejection can commit only its receipt or an overdue transition and receipt. Roll back on transient failure. Retry the whole command with the same key after deadlock, serialization failure or a lost commit response.

Use `expected_version` for a direct join based on an advertised listing. For review and consent, bind the command to its immutable match or round terms. A partner's first signature increments the visible version while leaving the other partner's prepared signature usable. Return a consistent snapshot from a single read query. Use scoped events for audit and the current resource for recovery.

### Locking the last seat and handling a departure

The direct join and quick-play handlers share one seat allocation routine. Quick play first locks the chosen ruleset and looks for the oldest open lobby with that exact ruleset, space for the caller and no active membership for that wallet. A join always uses the authenticated wallet's own proposal. Once a lobby is selected, both paths use the following steps.

```text
join(lobby, actor, proposal, revision)
  begin with receipt, lock lobby and re-read current memberships
  check OPEN, deadline, expected version if supplied and eligibility
  insert a new membership with the lowest vacant seat number
  if both seats are occupied
      create REVIEW match with review_by capped at lobby expiry
      link both current membership IDs to this match and set lobby REVIEW
  record lobby event and result, commit

leave(lobby, actor, membership_id, expected_match_id)
  begin with receipt, lock lobby and apply any overdue expiry
  require OPEN or REVIEW, actor's exact active membership and expected match
  if reviewing
      lock that match, mark it CANCELLED and record why it ended
  end the caller's membership, set lobby OPEN and preserve the other seat
  record lobby event and result, commit
```

The quick-play search and join share a transaction and a receipt. If the candidate is full after locking, roll back and repeat the search with the same command key. A decline resolves the lobby from the requested match and uses the same departure routine. Compare nullable match IDs using `IS NOT DISTINCT FROM`.

### Creating a round and opening collection

```text
endorse(match, actor, reason, message, signature)
  begin with receipt
  lock owning lobby, then match
  require lobby REVIEW, match REVIEW, current pair and unexpired review
  verify actor's seat, both frozen revisions, reason and signed message
  insert endorsement for (match, seat)
  if both seats endorsed
      verify both endorsements against this pair and deadline
      set match and lobby MATCHED, end both memberships as matched
      create round in PROVISIONING from this match and ruleset
      insert wallet request with round ID as stable provider key
      record round creation
  record lobby event and result, commit

authorize(round, actor, message, signature)
  begin with receipt
  lock round, read frozen terms and authorizations
  require AUTHORIZING and time before authorize_by
  verify caller, signature and exact terms including wallet
  insert authorization for (round, seat)
  if both seats authorized
      verify both messages against the same frozen terms
      record collect_from and set COLLECTING
  record round event and result, commit
```

### Which request wins?

| Concurrent actions | Resolution |
| --- | --- |
| Two players try the last seat | The lobby lock serializes joins. One creates the match. The other sees `409 LOBBY_FULL` or a changed version. Unique active seats backstop the lock. |
| Two quick-play requests find no lobby | Serialize quick play per ruleset with `FOR NO KEY UPDATE` on that ruleset. In a new statement select the oldest eligible open lobby, lock it and recheck eligibility. If a direct join took the seat, search again. Create a lobby if none qualifies. This simple approach trades throughput for predictable pairing. |
| Waiting leave races a join | Check both membership ID and expected match, including `null`. If a review has started, return `409 MATCH_CHANGED` and let the member inspect it. A stale leave can never remove a later membership. |
| Two departures cross | The first ends the match. The second gets the updated lobby on refresh and can leave their surviving seat explicitly. Never silently apply the old request to a new pair. |
| Leave or timeout races the final endorsement | A committed departure closes the match and blocks promotion. A committed promotion leaves a terminal lobby and one round. A later cancellation requires an explicit round request. A late endorsement loses even when the timer worker has not run. |
| Both endorsements arrive together | The second holder sees the first completed insert and promotes exactly once. Failure before commit rolls back the final endorsement and all promotion writes. |
| Old signature arrives after re-pairing | Require the active match ID, memberships and frozen revisions. Even the same two wallets need fresh signatures for the new match. |
| Both authorize, or a decline races the second signature | Serialize on the round. Cancellation first prevents collection. Second signature first opens collection and disallows cancellation. Two simultaneous signatures open collection once. |
| Wallet callback arrives after cancellation | Attach the verified result to the original request for reconciliation, mark it retired and leave the round cancelled. Never publish deposit instructions. |
| Deadline worker races the scanner | Lock the same round. Closing for missing deposits requires the completed scan through the cutoff. In either order, consider all timely deposits first. |
| Duplicate judgment or competing refund | Accept decisions only in `JUDGING` from the frozen judge before the cutoff. One outcome per round excludes a second winner or a conflicting refund. |
| A provider accepts a transfer but the worker crashes | Reconcile by the same operation ID and chain evidence. A lease expiring cannot establish whether money moved. |

### Durable provider operations

The wallet request and each payout are their own durable work items. Select a due **round** using [`FOR UPDATE SKIP LOCKED`](https://www.postgresql.org/docs/15/sql-select.html#SQL-FOR-UPDATE-SHARE) for background work. Recheck the item under that lock. Increment its generation, save a lease and mark it in flight. Commit before making the network call. Apply results under the round lock with the expected generation and operation ID. A stale worker can supply evidence for reconciliation but cannot advance the state.

Use the round UUID for [wallet creation](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-wallet) and each payout UUID for its [transfer request](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-transfer). Persist the provider reference. An ambiguous result or expired in-flight lease goes to `unknown`. Inspect the original operation before any retry, use the same provider key while supported and pause for review if the outcome cannot be established. Never issue a replacement payment merely because a request timed out. Keep provider secrets in the isolated signing service.

## Deposits and settlement

For the prototype pin Ethereum Sepolia and [Circle's test USDC contract](https://developers.circle.com/stablecoins/usdc-contract-addresses). Use integer units. With `2,500,000` units per seat, the total is `5,000,000`. A 3% fee is `150,000`, leaving `4,850,000` units for the winner. Pay network fees separately. Review [LEGAL.md](LEGAL.md) and provider eligibility before handling real funds.

- **Observe.** Start a per-wallet scan from a recorded block at or before provisioning. Backfill if registration was delayed. Read successful [ERC-20 transfer events](https://eips.ethereum.org/EIPS/eip-20#transfer-1) through the [finalized block](https://ethereum.org/developers/docs/apis/json-rpc/). Deduplicate by chain, transaction hash and log index. A balance, webhook or submitted hash alone cannot credit a seat.
- **Credit.** Process events in block and log order. Under the round lock accept the first exact transfer per seat from its payer to this wallet on the agreed chain and token, while collecting, with block time in `[collect_from, fund_by)`. The second credit sets `funded_at` and `FUNDED`. Save evidence, classifications and the contiguous scan checkpoint in the same commit, including empty blocks. Reject gaps or a changed checkpoint hash and investigate.
- **Close.** Stop offering instructions at `fund_by`. Wait for the finalized scan through a block with timestamp at least `fund_by` before concluding that a payment is missing. Zero eligible deposits cancels the round. One creates a refund outcome and one full refund to the original payer, with zero fee. Both make the round eligible for judging even when finality arrives late.
- **Investigate exceptions.** Continue monitoring retired addresses. Record early, late, duplicate, wrong-amount and wrong-sender transfers separately from accepted deposits. Route unsupported assets to manual reconciliation. Never send unexpected funds to a caller-supplied recovery address.
- **Settle.** Check the judge's signed selection and rationale against the fixed pair. Create award and fee instructions together, or a refund on the failure path. For each outgoing instruction match the provider operation, chain, token, wallet, destination, amount and finalized event. An award confirmed before a failed fee counts once. Retry only the outstanding instruction. Keep the round in `SETTLING` or `REFUNDING` until all required transfers are final.
- **Hold.** If the judge misses the deadline or evidence conflicts, pause the round with a recorded reason and prior phase. Follow the signed dispute policy. A pause never authorizes a different judge, a new payment or an automatic refund. Preserve the one-outcome rule when resuming.

A round wallet is retired when its financial work ends or the round is cancelled. Keep the address mapping permanently. Cancellation during provisioning can still yield a real address that needs monitoring.

## PostgreSQL schema

Run the `sql` blocks below in order in an empty UTF-8 PostgreSQL 15+ database. This is a standalone schema. It does not depend on tables from the earlier proposals. Use a restricted command layer for writes. The [constraints](https://www.postgresql.org/docs/15/ddl-constraints.html) enforce identity, lineage and uniqueness. The command layer verifies signatures, enforces allowed transitions, checks time and computes amounts. The guard at the end also checks the most important transitions against related rows.

```text
proposals ── proposal_revisions ── lobby_participants ── match_participants
                                        │                       │
rulesets ─────────────────────────── lobbies ─────────────── matches ── endorsements
                                                                │
                                                              rounds ── wallet_requests
                                                                │              │
                                                authorizations ─┴────── round_terms
                                                       │
                                                    deposits ────── finalized_transfers
                                                       │                    │
                                                   decisions ── outcomes ── payouts
                                                       │
                                                 round_reports
```

### Identity, retries and reusable proposals

The wallet address is the v1 contributor ID. Session authentication sits outside the domain schema. Validate addresses before normalizing them to lowercase. Store signatures as raw bytes and encode them as hex in JSON. A receipt is reserved and finished in the **same** transaction. An unfinished receipt must never commit.

```sql
CREATE DOMAIN wallet_address AS text
    CHECK (VALUE ~ '^0x[0-9a-f]{40}$');
CREATE DOMAIN hash32 AS text
    CHECK (VALUE ~ '^0x[0-9a-f]{64}$');
CREATE DOMAIN seat_no AS smallint CHECK (VALUE IN (1, 2));
CREATE DOMAIN signed_text AS text CHECK (btrim(VALUE) <> '');
CREATE DOMAIN wallet_signature AS bytea CHECK (octet_length(VALUE) = 65);

CREATE TABLE command_receipts (
    actor          wallet_address NOT NULL,
    nonce          uuid NOT NULL,
    request_hash   hash32 NOT NULL,
    status_code    integer CHECK (status_code BETWEEN 200 AND 499),
    response       jsonb,
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (actor, nonce),
    CHECK ((status_code IS NULL) = (response IS NULL))
);

CREATE TABLE proposals (
    id             uuid PRIMARY KEY,
    owner          wallet_address NOT NULL,
    target_units   bigint NOT NULL CHECK (target_units > 0),
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (id, owner)
);

CREATE TABLE proposal_revisions (
    proposal_id    uuid NOT NULL,
    revision       integer NOT NULL CHECK (revision > 0),
    title          text NOT NULL CHECK (btrim(title) <> ''),
    plan           text NOT NULL CHECK (btrim(plan) <> ''),
    verification   text NOT NULL CHECK (btrim(verification) <> ''),
    content_hash   hash32 NOT NULL,
    signer         wallet_address NOT NULL,
    nonce          uuid NOT NULL,
    message        signed_text NOT NULL,
    signature      wallet_signature NOT NULL,
    published_at   timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (proposal_id, revision),
    UNIQUE (signer, nonce),
    FOREIGN KEY (proposal_id, signer) REFERENCES proposals (id, owner),
    FOREIGN KEY (signer, nonce) REFERENCES command_receipts
);

CREATE TABLE rulesets (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    chain_id        bigint NOT NULL CHECK (chain_id = 11155111),
    token           wallet_address NOT NULL CHECK
                    (token = '0x1c7d4b196cb0c7b01d743fbc6116a902379c7238'),
    share_units     bigint NOT NULL CHECK
                    (share_units BETWEEN 50 AND 4611686018427387903
                     AND share_units % 50 = 0),
    fee_bps         integer NOT NULL DEFAULT 300 CHECK (fee_bps = 300),
    fee_recipient   wallet_address NOT NULL,
    judge           wallet_address NOT NULL,
    criteria        text NOT NULL CHECK (btrim(criteria) <> ''),
    dispute_policy  text NOT NULL CHECK (btrim(dispute_policy) <> ''),
    refund_policy   text NOT NULL CHECK (btrim(refund_policy) <> ''),
    partial_funding boolean NOT NULL,
    UNIQUE (id, judge)
);
```

Treat rulesets, owners, targets and revisions as immutable. A different offer gets a new ruleset ID. Restrict ruleset publication to supported policies, including the full single-deposit refund described above. If partial funding is disabled, require the award to cover either project's target. Multiples of 50 base units give an exact 3% fee across two equal shares. Compute the fee as `(share_units / 50) * 3` and the award as `(share_units / 50) * 97` to avoid intermediate overflow.

### Lobbies, membership history and matches

A membership row survives departure. The partial indexes apply only to current members. Seat numbers stay stable even if seat 1 becomes vacant. A match references the exact membership in each seat. Once a match is over, its references never change.

```sql
CREATE TABLE lobbies (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    ruleset_id     uuid NOT NULL REFERENCES rulesets,
    state          text NOT NULL DEFAULT 'open'
                   CHECK (state IN ('open','review','matched','expired')),
    version        bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    expires_at     timestamptz NOT NULL,
    UNIQUE (id, ruleset_id),
    CHECK (expires_at > created_at)
);

CREATE INDEX open_lobbies ON lobbies (ruleset_id, created_at, id)
    WHERE state = 'open';
CREATE INDEX lobby_expiry ON lobbies (expires_at, id)
    WHERE state IN ('open','review');

CREATE TABLE lobby_participants (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    lobby_id       uuid NOT NULL REFERENCES lobbies,
    seat           seat_no NOT NULL,
    wallet         wallet_address NOT NULL,
    proposal_id    uuid NOT NULL,
    revision       integer NOT NULL,
    joined_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    ended_at       timestamptz,
    end_reason     text CHECK (end_reason IN
                   ('left','declined','review_timeout','lobby_expired','matched')),
    UNIQUE (id, lobby_id, seat, wallet),
    FOREIGN KEY (proposal_id, revision) REFERENCES proposal_revisions,
    FOREIGN KEY (proposal_id, wallet) REFERENCES proposals (id, owner),
    CHECK ((ended_at IS NULL) = (end_reason IS NULL)),
    CHECK (ended_at >= joined_at)
);

CREATE UNIQUE INDEX occupied_seat ON lobby_participants (lobby_id, seat)
    WHERE ended_at IS NULL;
CREATE UNIQUE INDEX one_seat_per_wallet ON lobby_participants (lobby_id, wallet)
    WHERE ended_at IS NULL;
CREATE INDEX my_memberships ON lobby_participants (wallet, joined_at DESC);

CREATE TABLE matches (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    lobby_id       uuid NOT NULL REFERENCES lobbies,
    state          text NOT NULL DEFAULT 'review'
                   CHECK (state IN ('review','cancelled','expired','matched')),
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    review_by      timestamptz NOT NULL,
    closed_at      timestamptz,
    close_reason   text,
    UNIQUE (id, lobby_id),
    CHECK (review_by > created_at),
    CHECK ((state = 'review') = (closed_at IS NULL)),
    CHECK ((closed_at IS NULL) = (close_reason IS NULL)),
    CHECK (closed_at >= created_at)
);

CREATE UNIQUE INDEX one_current_match ON matches (lobby_id)
    WHERE state IN ('review','matched');
CREATE INDEX review_deadlines ON matches (review_by, id) WHERE state = 'review';
CREATE INDEX lobby_history ON matches (lobby_id, created_at);

CREATE TABLE match_participants (
    match_id       uuid NOT NULL,
    lobby_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    membership_id  uuid NOT NULL,
    wallet         wallet_address NOT NULL,
    PRIMARY KEY (match_id, seat),
    UNIQUE (match_id, wallet),
    UNIQUE (match_id, seat, wallet),
    FOREIGN KEY (match_id, lobby_id) REFERENCES matches (id, lobby_id),
    FOREIGN KEY (membership_id, lobby_id, seat, wallet)
        REFERENCES lobby_participants (id, lobby_id, seat, wallet)
);

CREATE FUNCTION check_match_membership() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM matches m
        JOIN lobbies l ON l.id = m.lobby_id
        JOIN rulesets s ON s.id = l.ruleset_id
        JOIN lobby_participants p ON p.lobby_id = l.id
        WHERE m.id = NEW.match_id AND m.state = 'review'
          AND l.state IN ('open','review') AND m.review_by <= l.expires_at
          AND p.id = NEW.membership_id AND p.ended_at IS NULL
          AND p.wallet <> s.judge
    ) THEN
        RAISE EXCEPTION 'match requires a current eligible membership';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER current_membership BEFORE INSERT ON match_participants
    FOR EACH ROW EXECUTE FUNCTION check_match_membership();

CREATE TABLE endorsements (
    match_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    signer         wallet_address NOT NULL,
    reason         text NOT NULL CHECK (btrim(reason) <> ''),
    nonce          uuid NOT NULL,
    message        signed_text NOT NULL,
    signature      wallet_signature NOT NULL,
    accepted_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (match_id, seat),
    UNIQUE (match_id, seat, signer),
    UNIQUE (signer, nonce),
    FOREIGN KEY (match_id, seat, signer)
        REFERENCES match_participants (match_id, seat, wallet),
    FOREIGN KEY (signer, nonce) REFERENCES command_receipts
);
```

An endorsement from seat 1 backs the exact revision in seat 2 and vice versa. Both slots are in the signed text. A cancelled match still owns its endorsements. There is no global `endorsed` flag to clear or copy to a replacement.

### Rounds, wallets and authorizations

Use a view for `round_participants`. The successful match already fixes each membership and revision. This eliminates a second editable copy of the participants. Allow membership updates only to set the end time and reason once. Make match participants, endorsements, frozen terms and authorizations append-only.

```sql
CREATE TABLE rounds (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    lobby_id       uuid NOT NULL UNIQUE,
    match_id       uuid NOT NULL UNIQUE,
    ruleset_id     uuid NOT NULL,
    state          text NOT NULL DEFAULT 'provisioning' CHECK (state IN
                   ('provisioning','authorizing','collecting','funded','judging',
                    'settling','completed','cancelled','refunding','refunded')),
    version        bigint NOT NULL DEFAULT 1 CHECK (version > 0),
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    provision_by   timestamptz NOT NULL,
    collect_from   timestamptz,
    funded_at      timestamptz,
    hold_reason    text,
    cancel_reason  text,
    UNIQUE (id, match_id),
    UNIQUE (id, ruleset_id),
    FOREIGN KEY (match_id, lobby_id) REFERENCES matches (id, lobby_id),
    FOREIGN KEY (lobby_id, ruleset_id) REFERENCES lobbies (id, ruleset_id),
    CHECK (provision_by > created_at),
    CHECK ((state = 'cancelled') = (cancel_reason IS NOT NULL)),
    CHECK (state IN ('provisioning','authorizing','cancelled')
           OR collect_from IS NOT NULL),
    CHECK ((state IN ('funded','judging','settling','completed'))
           = (funded_at IS NOT NULL)),
    CHECK (funded_at >= collect_from)
);

CREATE INDEX provision_deadlines ON rounds (provision_by)
    WHERE state = 'provisioning';
CREATE INDEX judge_queue ON rounds (ruleset_id, funded_at)
    WHERE state IN ('funded','judging') AND hold_reason IS NULL;

CREATE VIEW round_participants AS
SELECT r.id AS round_id, r.match_id, m.seat, m.wallet, m.membership_id,
       p.proposal_id, p.revision, e.reason AS endorsement_reason
FROM rounds r
JOIN match_participants m ON m.match_id = r.match_id
JOIN lobby_participants p ON p.id = m.membership_id
JOIN endorsements e ON e.match_id = m.match_id AND e.seat = m.seat;

CREATE TABLE wallet_requests (
    round_id       uuid PRIMARY KEY REFERENCES rounds,
    state          text NOT NULL DEFAULT 'ready' CHECK (state IN
                   ('ready','in_flight','unknown','succeeded','failed','stopped')),
    generation     bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    lease_until    timestamptz,
    next_check_at  timestamptz NOT NULL DEFAULT clock_timestamp(),
    provider_ref   text UNIQUE,
    pool_address   wallet_address UNIQUE,
    retired_at     timestamptz,
    UNIQUE (round_id, pool_address),
    CHECK ((state = 'in_flight') = (lease_until IS NOT NULL)),
    CHECK ((state = 'succeeded') = (pool_address IS NOT NULL)),
    CHECK (pool_address IS NULL OR provider_ref IS NOT NULL),
    CHECK (retired_at IS NULL OR pool_address IS NOT NULL)
);

CREATE INDEX wallet_work ON wallet_requests (next_check_at, round_id)
    WHERE state IN ('ready','in_flight','unknown');

CREATE TABLE round_terms (
    round_id       uuid PRIMARY KEY,
    pool_address   wallet_address NOT NULL,
    common_text    signed_text NOT NULL,
    frozen_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    authorize_by   timestamptz NOT NULL,
    fund_by        timestamptz NOT NULL,
    decide_by      timestamptz NOT NULL,
    FOREIGN KEY (round_id, pool_address)
        REFERENCES wallet_requests (round_id, pool_address),
    CHECK (frozen_at < authorize_by AND authorize_by < fund_by
           AND fund_by < decide_by)
);

CREATE INDEX authorization_cutoff ON round_terms (authorize_by);
CREATE INDEX funding_cutoff ON round_terms (fund_by);
CREATE INDEX decision_cutoff ON round_terms (decide_by);

CREATE TABLE authorizations (
    round_id       uuid NOT NULL REFERENCES round_terms,
    match_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    signer         wallet_address NOT NULL,
    nonce          uuid NOT NULL,
    message        signed_text NOT NULL,
    signature      wallet_signature NOT NULL,
    accepted_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (round_id, seat),
    UNIQUE (round_id, seat, signer),
    UNIQUE (signer, nonce),
    FOREIGN KEY (round_id, match_id) REFERENCES rounds (id, match_id),
    FOREIGN KEY (match_id, seat, signer)
        REFERENCES endorsements (match_id, seat, signer),
    FOREIGN KEY (signer, nonce) REFERENCES command_receipts
);
```

A populated `hold_reason` pauses the recorded phase. API responses expose both. Block normal transitions and new transfer requests until reconciliation clears the hold. Keep monitoring the chain and reconciling existing instructions during a pause. Never move the checkpoint past an unclassified event. Only the provisioning worker can populate `pool_address`, exactly once. On cancellation stop a `ready` request. Keep an uncertain operation discoverable until resolved.

### Transfer evidence, scan progress and deposits

Store finalized events once globally. An event can involve two monitored wallets, so associate exceptions with a round separately. A hint is never a substitute for the event. Initialize each checkpoint with the block immediately preceding the first block to scan.

```sql
CREATE TABLE deposit_hints (
    round_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    tx_hash        hash32 NOT NULL,
    received_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (round_id, seat, tx_hash),
    FOREIGN KEY (round_id, seat) REFERENCES authorizations
);

CREATE TABLE finalized_transfers (
    id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    chain_id       bigint NOT NULL CHECK (chain_id > 0),
    token          wallet_address NOT NULL,
    tx_hash        hash32 NOT NULL,
    log_index      integer NOT NULL CHECK (log_index >= 0),
    block_number   bigint NOT NULL CHECK (block_number >= 0),
    block_hash     hash32 NOT NULL,
    block_time     timestamptz NOT NULL,
    sender         wallet_address NOT NULL,
    recipient      wallet_address NOT NULL,
    amount_units   numeric(78,0) NOT NULL CHECK (amount_units >= 0),
    UNIQUE (chain_id, tx_hash, log_index)
);

CREATE TABLE scan_checkpoints (
    round_id       uuid PRIMARY KEY REFERENCES wallet_requests,
    through_block  bigint NOT NULL CHECK (through_block >= 0),
    through_hash   hash32 NOT NULL,
    through_time   timestamptz NOT NULL
);

CREATE TABLE transfer_exceptions (
    round_id       uuid NOT NULL REFERENCES wallet_requests,
    transfer_id    bigint NOT NULL REFERENCES finalized_transfers,
    reason         text NOT NULL CHECK (btrim(reason) <> ''),
    resolution     text,
    recorded_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (round_id, transfer_id)
);

CREATE TABLE deposits (
    round_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    transfer_id    bigint NOT NULL UNIQUE REFERENCES finalized_transfers,
    accepted_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (round_id, seat),
    FOREIGN KEY (round_id, seat) REFERENCES authorizations
);
```

The deposit worker must match each event to the round and authorized payer. Here is a database backstop for the same rule. Acquire the round lock in a separate statement before inserting. An expired wall-clock deadline still permits a timely finalized event to be processed.

```sql
CREATE FUNCTION check_deposit() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM rounds r
        JOIN rulesets s ON s.id = r.ruleset_id
        JOIN round_terms t ON t.round_id = r.id
        JOIN authorizations a ON a.round_id = r.id AND a.seat = NEW.seat
        JOIN finalized_transfers f ON f.id = NEW.transfer_id
        WHERE r.id = NEW.round_id AND r.state = 'collecting'
          AND r.hold_reason IS NULL
          AND f.chain_id = s.chain_id AND f.token = s.token
          AND f.sender = a.signer AND f.recipient = t.pool_address
          AND f.amount_units = s.share_units
          AND f.block_time >= r.collect_from AND f.block_time < t.fund_by
    ) THEN
        RAISE EXCEPTION 'ineligible deposit for round %', NEW.round_id;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_deposit BEFORE INSERT ON deposits
    FOR EACH ROW EXECUTE FUNCTION check_deposit();
```

### Decisions, exclusive outcomes and payments

A decision requires the designated judge and a funded seat. Each round can have one outcome. Its type limits the instructions to an award plus fee or refunds. The fee uses a null seat. `NULLS NOT DISTINCT` ensures one fee per round.

```sql
CREATE TABLE decisions (
    round_id       uuid PRIMARY KEY,
    ruleset_id     uuid NOT NULL,
    winning_seat   seat_no NOT NULL,
    reason         text NOT NULL CHECK (btrim(reason) <> ''),
    signer         wallet_address NOT NULL,
    nonce          uuid NOT NULL,
    message        signed_text NOT NULL,
    signature      wallet_signature NOT NULL,
    decided_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (round_id, winning_seat),
    UNIQUE (signer, nonce),
    FOREIGN KEY (round_id, ruleset_id) REFERENCES rounds (id, ruleset_id),
    FOREIGN KEY (ruleset_id, signer) REFERENCES rulesets (id, judge),
    FOREIGN KEY (round_id, winning_seat) REFERENCES deposits,
    FOREIGN KEY (signer, nonce) REFERENCES command_receipts
);

CREATE TABLE outcomes (
    round_id       uuid PRIMARY KEY REFERENCES rounds,
    kind           text NOT NULL CHECK (kind IN ('award','refund')),
    winning_seat   seat_no,
    reason         text NOT NULL CHECK (btrim(reason) <> ''),
    recorded_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (round_id, kind),
    UNIQUE (round_id, winning_seat),
    FOREIGN KEY (round_id, winning_seat)
        REFERENCES decisions (round_id, winning_seat),
    CHECK ((kind = 'award') = (winning_seat IS NOT NULL))
);

CREATE TABLE payouts (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id       uuid NOT NULL,
    kind           text NOT NULL CHECK (kind IN ('award','fee','refund')),
    seat           seat_no,
    outcome_kind   text GENERATED ALWAYS AS
                   (CASE WHEN kind = 'refund' THEN 'refund' ELSE 'award' END) STORED,
    award_seat     smallint GENERATED ALWAYS AS
                   (CASE WHEN kind = 'award' THEN seat END) STORED,
    recipient      wallet_address NOT NULL,
    amount_units   bigint NOT NULL CHECK (amount_units > 0),
    state          text NOT NULL DEFAULT 'ready' CHECK (state IN
                   ('ready','in_flight','submitted','unknown','confirmed','hold')),
    provider_ref   text UNIQUE,
    generation     bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    lease_until    timestamptz,
    next_check_at  timestamptz NOT NULL DEFAULT clock_timestamp(),
    transfer_id    bigint UNIQUE REFERENCES finalized_transfers,
    UNIQUE NULLS NOT DISTINCT (round_id, kind, seat),
    FOREIGN KEY (round_id, outcome_kind) REFERENCES outcomes (round_id, kind),
    FOREIGN KEY (round_id, award_seat) REFERENCES outcomes (round_id, winning_seat),
    FOREIGN KEY (round_id, seat) REFERENCES deposits,
    CHECK ((kind = 'fee') = (seat IS NULL)),
    CHECK ((state = 'in_flight') = (lease_until IS NOT NULL)),
    CHECK ((state = 'confirmed') = (transfer_id IS NOT NULL)),
    CHECK (state NOT IN ('submitted','confirmed') OR provider_ref IS NOT NULL)
);

CREATE INDEX pending_payouts ON payouts (next_check_at, round_id)
    WHERE state IN ('ready','in_flight','submitted','unknown');
```

Compute the recipient and amount on the server. This trigger compares every new or updated instruction with the agreed amounts, the frozen recipient and, for confirmation, the actual outbound event. The worker also verifies the provider operation and refuses a second submission of a confirmed instruction.

```sql
CREATE FUNCTION check_payout() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND
       (OLD.state = 'confirmed' OR
        (OLD.id, OLD.round_id, OLD.kind, OLD.seat, OLD.recipient, OLD.amount_units)
        IS DISTINCT FROM
        (NEW.id, NEW.round_id, NEW.kind, NEW.seat, NEW.recipient, NEW.amount_units))
    THEN
        RAISE EXCEPTION 'immutable payout';
    END IF;
    IF NOT EXISTS (
        SELECT 1
        FROM rounds r
        JOIN rulesets s ON s.id = r.ruleset_id
        JOIN round_terms t ON t.round_id = r.id
        LEFT JOIN authorizations a ON a.round_id = r.id AND a.seat = NEW.seat
        LEFT JOIN finalized_transfers f ON f.id = NEW.transfer_id
        WHERE r.id = NEW.round_id
          AND NEW.recipient = CASE WHEN NEW.kind = 'fee'
                                   THEN s.fee_recipient ELSE a.signer END
          AND NEW.amount_units = CASE NEW.kind
              WHEN 'refund' THEN s.share_units
              WHEN 'award' THEN (s.share_units / 50) * 97
              WHEN 'fee' THEN (s.share_units / 50) * 3 END
          AND (NEW.transfer_id IS NULL OR
              (f.chain_id = s.chain_id AND f.token = s.token
               AND f.sender = t.pool_address AND f.recipient = NEW.recipient
               AND f.amount_units = NEW.amount_units))
    ) THEN
        RAISE EXCEPTION 'payout conflicts with agreement or evidence';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_payout BEFORE INSERT OR UPDATE ON payouts
    FOR EACH ROW EXECUTE FUNCTION check_payout();
```

### Reports, progress and audit trail

Count only confirmed awards toward the proposal's target. Progress includes the winner's contribution. A proposal can exceed its target when multiple outstanding rounds pay out. Show the actual total and clamp remaining need to zero. Reports remain available after settlement, including reports of failed work.

```sql
CREATE TABLE round_reports (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    signer         wallet_address NOT NULL,
    spending       text NOT NULL CHECK (btrim(spending) <> ''),
    results        text NOT NULL CHECK (btrim(results) <> ''),
    nonce          uuid NOT NULL,
    message        signed_text NOT NULL,
    signature      wallet_signature NOT NULL,
    published_at   timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (signer, nonce),
    FOREIGN KEY (round_id, seat) REFERENCES outcomes (round_id, winning_seat),
    FOREIGN KEY (round_id, seat, signer)
        REFERENCES authorizations (round_id, seat, signer),
    FOREIGN KEY (signer, nonce) REFERENCES command_receipts
);

CREATE VIEW proposal_progress AS
SELECT p.id AS proposal_id, p.target_units,
       count(x.id) AS awards_received,
       coalesce(sum(x.amount_units), 0) AS received_units,
       greatest(p.target_units - coalesce(sum(x.amount_units), 0), 0)
           AS remaining_units
FROM proposals p
LEFT JOIN round_participants a ON a.proposal_id = p.id
LEFT JOIN payouts x ON x.round_id = a.round_id AND x.seat = a.seat
                    AND x.kind = 'award' AND x.state = 'confirmed'
GROUP BY p.id;

CREATE TABLE lobby_events (
    lobby_id       uuid NOT NULL REFERENCES lobbies,
    version        bigint NOT NULL CHECK (version > 0),
    match_id       uuid,
    event_type     text NOT NULL,
    actor          wallet_address,
    details        jsonb NOT NULL DEFAULT '{}',
    occurred_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (lobby_id, version),
    FOREIGN KEY (match_id, lobby_id) REFERENCES matches (id, lobby_id)
);

CREATE TABLE round_events (
    round_id       uuid NOT NULL REFERENCES rounds,
    version        bigint NOT NULL CHECK (version > 0),
    event_type     text NOT NULL,
    actor          wallet_address,
    details        jsonb NOT NULL DEFAULT '{}',
    occurred_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (round_id, version)
);
```

For each version append a single event describing all changes in that transaction. Include the affected membership IDs and reasons in `details`. For system actions leave `actor` null and name the worker action. A successful match creates both a lobby event and the first round event. Exclude private credentials and session tokens.

### Guard the financial transitions

Insert an endorsement before promoting the match and the authorization before opening collection. Insert deposits, outcome and payout rows before updating the corresponding round state. These operations share their parent transaction. The guard rejects a partial transition even if a handler accidentally tries to advance early.

```sql
CREATE FUNCTION check_round_transition() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    t round_terms%ROWTYPE;
    paid_seats integer;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.state <> 'provisioning' OR NEW.collect_from IS NOT NULL OR
           NOT EXISTS (
               SELECT 1 FROM matches m JOIN lobbies l ON l.id = m.lobby_id
               JOIN rulesets s ON s.id = l.ruleset_id
               WHERE m.id = NEW.match_id AND l.id = NEW.lobby_id
                 AND m.state = 'matched' AND l.state = 'matched'
                 AND m.closed_at < least(m.review_by, l.expires_at)
                 AND (SELECT count(*) FROM endorsements e
                      WHERE e.match_id = m.id AND e.signer <> s.judge
                        AND e.accepted_at <= m.closed_at) = 2
           ) THEN
            RAISE EXCEPTION 'round requires a successfully endorsed pair';
        END IF;
        RETURN NEW;
    END IF;

    IF (OLD.id, OLD.match_id, OLD.lobby_id, OLD.ruleset_id,
        OLD.created_at, OLD.provision_by)
       IS DISTINCT FROM
       (NEW.id, NEW.match_id, NEW.lobby_id, NEW.ruleset_id,
        NEW.created_at, NEW.provision_by)
       OR ((NEW.state <> 'collecting' OR OLD.state = 'collecting')
           AND OLD.collect_from IS DISTINCT FROM NEW.collect_from)
       OR (OLD.funded_at IS NOT NULL AND
           NEW.funded_at IS DISTINCT FROM OLD.funded_at) THEN
        RAISE EXCEPTION 'immutable round identity or timestamp';
    END IF;
    IF OLD.state = NEW.state THEN RETURN NEW; END IF;
    IF OLD.hold_reason IS NOT NULL OR NEW.hold_reason IS NOT NULL THEN
        RAISE EXCEPTION 'resolve hold before changing phase';
    END IF;

    SELECT * INTO t FROM round_terms WHERE round_id = NEW.id;
    SELECT count(*) INTO paid_seats FROM deposits WHERE round_id = NEW.id;
    IF OLD.state IN ('provisioning','authorizing') AND NEW.state = 'cancelled' THEN
        RETURN NEW;
    ELSIF OLD.state = 'provisioning' AND NEW.state = 'authorizing'
          AND t.frozen_at < NEW.provision_by AND EXISTS (
              SELECT 1 FROM wallet_requests w WHERE w.round_id = NEW.id
                AND w.state = 'succeeded' AND w.retired_at IS NULL
          ) THEN
        RETURN NEW;
    ELSIF OLD.state = 'authorizing' AND NEW.state = 'collecting'
          AND NEW.collect_from >= t.frozen_at AND NEW.collect_from < t.authorize_by
          AND (SELECT count(*) FROM authorizations a WHERE a.round_id = NEW.id
               AND a.accepted_at BETWEEN t.frozen_at AND NEW.collect_from) = 2 THEN
        RETURN NEW;
    ELSIF OLD.state = 'collecting' AND NEW.state = 'funded' AND paid_seats = 2 THEN
        RETURN NEW;
    ELSIF OLD.state = 'collecting' AND NEW.state IN ('cancelled','refunding')
          AND EXISTS (SELECT 1 FROM scan_checkpoints c
                      WHERE c.round_id = NEW.id AND c.through_time >= t.fund_by) THEN
        IF NEW.state = 'cancelled' AND paid_seats = 0 THEN RETURN NEW; END IF;
        IF NEW.state = 'refunding' AND paid_seats = 1 AND EXISTS (
            SELECT 1 FROM payouts WHERE round_id = NEW.id AND kind = 'refund'
        ) THEN RETURN NEW; END IF;
    ELSIF OLD.state = 'funded' AND NEW.state = 'judging' THEN
        RETURN NEW;
    ELSIF OLD.state = 'judging' AND NEW.state = 'settling'
          AND EXISTS (SELECT 1 FROM decisions WHERE round_id = NEW.id
                      AND decided_at < t.decide_by)
          AND (SELECT count(*) FROM payouts WHERE round_id = NEW.id
               AND kind IN ('award','fee')) = 2 THEN
        RETURN NEW;
    ELSIF (OLD.state, NEW.state) IN (('settling','completed'),('refunding','refunded'))
          AND NOT EXISTS (SELECT 1 FROM payouts WHERE round_id = NEW.id
                          AND state <> 'confirmed') THEN
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'invalid transition from % to %', OLD.state, NEW.state;
END $$;

CREATE TRIGGER valid_round BEFORE INSERT OR UPDATE ON rounds
    FOR EACH ROW EXECUTE FUNCTION check_round_transition();
```

Use the same sampled action time for the final endorsement and `closed_at`, or the final authorization and `collect_from`. For money movement let the signer read committed, eligible instructions only in `SETTLING` or `REFUNDING` with no hold. Disallow direct writes by public API roles, updates to signed or finalized records, and deletion of history. A trigger cannot authenticate a caller or establish that an external payment settled.

## Acceptance tests

Run the race cases with two independent connections against the same database. Pause one transaction after it locks the parent, start the other, then release the first. Repeat in reverse order and with the first transaction rolled back.

| Scenario | Required assertions |
| --- | --- |
| Two joins for one seat | One current membership per seat, one review match with two different wallets, no round. |
| Bob leaves, then rejoins | Original membership and match closed. New membership and match IDs. The original endorsement remains readable and cannot promote the second pair. |
| Both endorse simultaneously | Exactly two endorsements, one successful match, one terminal lobby, one round, one wallet request. A retry returns the same round ID. |
| Leave against second endorsement | Either one waiting member and no round, or one matched lobby and one round. No participant substitution. |
| Crash before promotion commits | No partial handoff or provider call. Retrying can create exactly one round. |
| Cancel while wallet creation is in flight | A late wallet remains linked and retired. No terms issued, collection or second wallet request. |
| Change the wallet or contribution in one signed message | Reject the mismatched message. One authorization alone cannot open collection. |
| Second authorization against cancellation | Exactly one of `COLLECTING` and `CANCELLED`. A cancelled round cannot reopen. |
| Wrong sender, duplicate log, second payment or payment at `fund_by` | No extra credit. A repeated log is deduplicated. Distinct ineligible transfers are reviewable. |
| One deposit and a lagging scanner | No refund until the scan covers the cutoff. An on-time second payment that finalizes late still funds the round. |
| Single payer after cutoff | One refund for 2,500,000 units to that payer, zero fee, no award. |
| Two payers, winner selected, fee delayed | One 4,850,000-unit award and one 150,000-unit fee. Progress increases once. Completion waits for both confirmations. |
| Stale worker submits a result or the judge misses the deadline | No duplicate transfer or silent reassignment. Unresolved external effects remain under review. |

For an empty disposable database, the following command installs just the schema. The API examples and transaction sketches are design specifications. Implement the handlers and test the concurrent interleavings separately.

```sh
awk '/^```sql$/ { sql=1; next } /^```$/ { sql=0 } sql' LOBBY2.md |
  psql -X -v ON_ERROR_STOP=1 --single-transaction -f - "$DATABASE_URL"
```
