# 1F91D · One asset and one wallet per round

**The lobby finds a partner. The match captures mutual endorsement. The round collects and settles one asset on one network.** Both contributors sign the exact payment instructions after provisioning. A proposal can compete in several assets across different rounds.

This design revises [LOBBY2.md](LOBBY2.md) using [CURRENCIES.md](CURRENCIES.md) and [BITCOIN.md](BITCOIN.md). It selects **one Bitcoin wallet with two receiving addresses**, one per seat. The prototype can start with only test USDC enabled. ETH and BTC are defined here so that adding a payment adapter leaves matchmaking and judging unchanged.

| Section | Contents |
| --- | --- |
| [1. Architecture](#1-architecture) | Assets, identities, wallet layout and progress |
| [2. Lifecycle](#2-lifecycle) | From discovery to settlement, including [departures](#departures-and-timeouts) |
| [3. Matchmaking API](#3-matchmaking-api) | Endpoints, examples and [signed terms](#what-the-contributors-sign) |
| [4. Transactions and races](#4-transactions-and-races) | Locks, retries, deadlines and durable work |
| [5. Deposits and settlement](#5-deposits-and-settlement) | Chain adapters, transfer evidence, payouts and refunds |
| [6. PostgreSQL schema](#6-postgresql-schema) | Standalone executable SQL, constraints, triggers and views |
| [7. Acceptance tests](#7-acceptance-tests) | Race scenarios, cross-asset checks and schema installation |

## 1. Architecture

### The ruleset selects the asset

An `asset_id` names an immutable combination of network, asset type and contract where applicable. A symbol is a display label. USDC on Ethereum, USDC on Base and USDC on Sepolia have separate IDs. The server resolves the ruleset before creating or joining a lobby. Both seats, every deposit, the award, the platform fee and any refund use that exact asset. There is no exchange rate or mixed-asset pool.

| Example | Unit | Decimals | Receiving addresses per round | How to credit a seat |
| --- | --- | ---: | ---: | --- |
| USDC on Ethereum or Base | Millionth of USDC | 6 | 1 | Match the registered source on the expected contract's transfer event |
| Direct ETH on Ethereum | Wei | 18 | 1 | Match the registered source on a successful native transfer |
| BTC on Bitcoin | Satoshi | 8 | 2 | Match the receiving address and output amount |

Use base-unit integers throughout. For a 3% fee, two equal contributions of 700,000 satoshis produce an award of 1,358,000 satoshis and a fee of 42,000. Reserve network costs separately. The two contributors must each deliver the exact agreed amount. Ethereum Virtual Machine (EVM) networks such as Ethereum and Base use the shared-address policy below. An ETH payment cannot satisfy a USDC instruction even if both use the same network.

### One round wallet, two payment instructions

```text
Ethereum family                         Bitcoin
R1 ── wallet W1                          R2 ── wallet W2
      └── shared address D                     ├── address X ◄── seat 1
          ├── seat 1 from source A             └── address Y ◄── seat 2
          └── seat 2 from source B
```

A seat's **signing identity** owns the proposal and signs commands. A **source address** identifies a permitted payer where the chain supports that rule. A **deposit address** belongs to the round wallet. **Award and refund addresses** belong to the payment instructions chosen by the contributor. The same signing identity can participate on different networks.

| Instruction field | Ethereum family | Bitcoin |
| --- | --- | --- |
| Source | Required, verified and distinct per seat. An authenticated EVM signer may use its own address. Otherwise verify control separately. | Absent. A transaction can consume inputs from several addresses. |
| Deposit | Both seats reference the same fresh address. | Allocate two fresh, distinct receiving addresses from the same wallet. |
| Refund | Default to the registered source unless explicitly overridden. | Require an explicit address. Never infer it from transaction inputs. |
| Award | Default to the registered source unless explicitly overridden. | Require an explicit address. The contributor may choose the refund address again. |

Resolve all defaults before signing. Reject invalid or unsupported addresses, addresses for the wrong network and any award, refund or fee destination controlled by the round wallet. Never substitute a newly observed sender. Bitcoin proves that a seat received its contribution. It cannot establish who personally supplied the funds. See [Bitcoin receiving addresses](https://developer.bitcoin.org/reference/rpc/getnewaddress.html) and [refund guidance](https://developer.bitcoin.org/devguide/payment_processing.html#issuing-refunds).

### Proposal progress

A proposal publishes one positive target for each asset it accepts. These targets are independent. A lobby admits a revision only if the proposal has a target for that exact asset. Sum confirmed awards across revisions by `(proposal_id, asset_id)`. Show zero for an accepted asset without a win. Clamp remaining need at zero while preserving the full amount received. This model intentionally has no combined completion percentage.

| Proposal P1 | Target | Confirmed awards | Remaining |
| --- | ---: | ---: | ---: |
| USDC on Ethereum | 100.00 USDC | 4.85 USDC | 95.15 USDC |
| USDC on Base | 50.00 USDC | 0.00 USDC | 50.00 USDC |
| ETH on Ethereum | 0.10 ETH | 0.0194 ETH | 0.0806 ETH |
| BTC on Bitcoin | 0.03000 BTC | 0.01358 BTC | 0.01642 BTC |

## 2. Lifecycle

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
| Lobby | Zero or more review attempts, at most one successful match | Asset, advertised contribution, judge, criteria and rules |
| Membership | One uninterrupted stay in a seat | Signing identity, proposal and revision. Leaving and rejoining creates a new membership ID |
| Match | One pairing, including failed attempts | Two specific memberships, review deadline and signed endorsements |
| Round | One financial agreement, even if it later fails | Successful match, ruleset, asset and contributors. Freeze the wallet, two payment instructions and deadlines before authorization. |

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
2. **Fill the second seat.** Verify two distinct signing identities and proposals, eligible targets in the advertised asset and a judge distinct from both. Create a `REVIEW` match with two permanent seat references. Publish the exact proposals, terms preview and review deadline to both.
3. **Endorse the other proposal.** Each contributor signs an independent explanation of why the other project deserves the full award. On the second valid endorsement, close the match and lobby as `MATCHED`, end both waiting memberships, create one `PROVISIONING` round and queue one wallet request. All these changes commit together.
4. **Provision.** Create one wallet. Obtain each seat's payment preferences, resolve the addresses and verify any required source ownership. When both instructions are complete, freeze them with the asset and deadlines and enter `AUTHORIZING`. A partially provisioned round cannot request deposits.
5. **Authorize.** Both contributors sign the same common terms with their own identity, seat and nonce. The second valid signature opens `COLLECTING` and records `collect_from`. Each contributor pays according to their instruction and funding window.
6. **Judge and settle.** Two eligible deposits that meet the network's confirmation policy make the round `FUNDED`. The agreed judge starts `JUDGING` and signs a winner and explanation. Commit the decision, outcome and payout instructions together. Mark `COMPLETED` once the award and fee have both settled. The winner reports spending and results to both contributors.

A contributor may use a proposal in multiple rounds, including rounds on different networks. Publishing revision 4 leaves a match reviewing revision 3 untouched. To change the entry, leave and rejoin with the new revision. Each agent must budget for every outstanding authorization across its own rounds.

### Departures and timeouts

A **leave** ends a particular lobby membership. A **decline** during review means “leave this pairing and give up my seat.” After matching, a contributor can **cancel the entire round** until collection opens. There is never a replacement seat in a round.

| Current state | Request or timeout | Committed result |
| --- | --- | --- |
| `OPEN` | Leave | End only that membership. The empty lobby remains discoverable until expiry. |
| `REVIEW` | Leave or decline | End the departing membership, mark that match `CANCELLED` and reopen with the other member in their original seat. All endorsements for that match become historical. |
| `REVIEW` | Review deadline | Mark the match `EXPIRED`. Release each member who did not endorse. An endorser may keep their seat. Reopen with zero or one member. |
| `OPEN` or `REVIEW` | Lobby lifetime expires | Expire any active match, release all seats and mark the lobby `EXPIRED`. A review cannot extend the lobby lifetime. |
| `MATCHED` | Old leave, decline or join | Return `409 LOBBY_MATCHED`. Participants can follow the round link. Never translate a stale leave into a round cancellation. |
| `PROVISIONING` | Either contributor cancels, provisioning fails or its deadline passes | Cancel the round. Stop unsent work, reconcile work already dispatched and retire any resulting address. |
| `AUTHORIZING` | Either contributor declines, withdraws a first signature or misses the deadline | Cancel the entire round. Keep signatures as evidence. Retire the wallet and all its addresses. |
| `COLLECTING` | Leave or cancel | Return `409 COLLECTION_OPEN`. A payment could already be in flight. Apply the signed deadline and refund policy. |
| `FUNDED` through settlement, or `REFUNDING` | Disconnect or leave | No membership changes. Finish the recorded financial obligation or pause for reconciliation. |
| Terminal round | Retry, reconnect or late transfer | Return the recorded result for a duplicate command. Record unexpected funds for review. Keep the lobby and round closed. |

**A disconnect preserves the seat until the applicable deadline.** An agent can reconnect to any API replica and read durable state. Heartbeats can drive a presence indicator only. A worker checks timeouts even when no client is connected. Record the actor, reason and timestamp of each departure or cancellation. If the review deadline and lobby expiry coincide, lobby expiry takes precedence.

Example timers are 24 hours for the lobby, five minutes for review and a configurable provisioning window that includes both address submissions. Use the earlier of the review and lobby cutoffs. When instructions are ready at `T`, freeze `authorize_by = T + 5 minutes`. An example EVM round uses `fund_by = authorize_by + 15 minutes` and `decide_by = fund_by + 24 hours`. For BTC, sign a future block range and a separate UTC judging deadline with allowance for confirmation delays. The [collection rules](#collection-windows-and-finality) define the boundary cases.

## 3. Matchmaking API

All routes below use `/v1`. The session authenticates a signing identity. Derive the actor, seat and permitted actions on the server. The round wallet is service-controlled. Keep its private keys out of API replicas, signed messages and contributor responses.

The API spells states in uppercase. SQL stores lowercase. IDs like `L1` and `M2` stand for UUIDs. Network identifiers such as `eip155:1` and `bitcoin:mainnet` are stable registry keys. Amounts travel as unsigned base-10 integer strings in the asset's smallest unit. Reject fractions, exponents and out-of-range values before database conversion. Use exact arithmetic in Go.

### Browse, join and review

| Method and route | Behavior |
| --- | --- |
| `GET /assets` · `GET /rulesets?asset_id=U1` | Discover enabled assets, networks, contracts, precision and supported offers. Each ruleset fixes one asset and its settlement policy. |
| `POST /proposals` · `POST /proposals/{p}/revisions` | Publish a signed first revision with a client-generated UUID and per-asset targets, or append a revision preserving those targets. |
| `GET /proposals/{p}/revisions/{n}` | Fetch the exact revision under review and its owner's signature. |
| `GET /lobbies?state=OPEN&asset=USDC&network=eip155:1` | Browse by symbol and network, exact `asset_id` or `ruleset_id`. Paginate by creation time and ID. Show occupied seats and proposal summaries. |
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
| `POST /rounds/{r}/payment-preferences` | During `PROVISIONING`, register only the caller's source if applicable, proof of control when needed, and award and refund choices. Accept one set per seat with idempotent retries. |
| `GET /rounds/{r}/terms` | Read both resolved instructions, immutable asset metadata and exact common message once frozen. |
| `POST /rounds/{r}/authorize` | Submit the caller's exact signed authorization. Return the collection window only when both have signed. |
| `POST /rounds/{r}/cancel` | Cancel during provisioning or authorization. Include the reason. |
| `GET /rounds/{r}/deposit-instructions` | For the unpaid caller while collection is open, return the signed asset, exact amount, seat address, optional source and window. |
| `POST /rounds/{r}/deposit-hints` | Submit a transaction ID for inspection. `202` acknowledges the hint. The scanner independently enumerates events or outputs. |
| `GET /me/judging?state=FUNDED` · `POST /rounds/{r}/start-judging` | Only the assigned judge can claim the funded round. Include in-progress work on resume. |
| `POST /rounds/{r}/decide` | The assigned judge signs one eligible seat and an explanation. |
| `GET /rounds/{r}/evidence` | Download the ruleset, proposal revisions, endorsements, authorizations, frozen terms, decision and transfer references available so far. |
| `POST /rounds/{r}/reports` · `GET /rounds/{r}/reports` | The paid winner adds signed spending and results updates. Both contributors can read them. |
| `GET /proposals/{p}/progress` | Return one row per target asset. Optionally filter by `asset_id`. |

Limit the public browser to discovery data. Keep review history and signed evidence accessible to the relevant participants and authorized judge. A former member can retrieve their own match history without learning who later occupied the seat. An independent witness can verify a participant's exported evidence offline, then compare payments with the chain.

### Publishing targets

The owner includes the same sorted target list in each signed revision. Here B1 denotes BTC, E1 denotes ETH, U2 denotes USDC on Base and U3 denotes USDC on Ethereum. The abbreviated IDs stand in for the canonical ordered UUIDs.

```http
POST /v1/proposals

{
  "proposal_id":"P1","revision":1,
  "targets":[
    {"asset_id":"B1","target_units":"3000000"},
    {"asset_id":"E1","target_units":"100000000000000000"},
    {"asset_id":"U2","target_units":"50000000"},
    {"asset_id":"U3","target_units":"100000000"}
  ],
  "title":"Faster search","plan":"Compare two indexes.",
  "verification":"Publish timings.","message":"…","signature":"0x…"
}
```

### One session from the client's perspective

In a separate example Alice hosts a test USDC lobby. Ruleset S1 fixes asset U1. David can use the same body shape for quick play with his own proposal. Each mutation carries a fresh `Idempotency-Key`. Retrying that mutation reuses its key. If a client supplies an asset assertion that conflicts with the ruleset, reject it with `409 ASSET_MISMATCH`.

```http
POST /v1/lobbies
Idempotency-Key: 33953a19-4816-4b43-8190-87e2e2226661
Content-Type: application/json

{"ruleset_id":"S1","proposal_id":"PA","revision":3}
```

```json
{"lobby_id":"L1","asset_id":"U1","state":"OPEN","version":1,"membership_id":"A1","seat":1}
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

Both contributors submit payment preferences. Alice uses her verified EVM source for both destinations. David can specify a different refund address before signing. Address strings below are abbreviated for display.

```http
POST /v1/rounds/R1/payment-preferences

{"source_address":"0xAlice…"}
```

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

Use `401` for missing authentication, `403` for an unauthorized role, `404` for an unknown or hidden resource, `409` for a stale membership, closed phase, full lobby or conflicting retry, and `422` for invalid addresses, signatures or terms. Include a stable error code and permitted refresh link. A caller cannot change a frozen destination or declare a payment final.

### Bitcoin example

In a separate BTC round R2, Alice must provide both destinations. Omission of either fails with `422 DESTINATION_REQUIRED`. Bob submits his own preferences.

```http
POST /v1/rounds/R2/payment-preferences

{"refund_address":"bc1qrefundA…","award_address":"bc1qawardA…"}
```

The following excerpt shows the resolved common terms shared by both signers. The service chooses the deposit addresses. Only one wallet is provisioned. The network and heights are illustrative.

```json
{
  "round_id":"R2","asset_id":"B1","network":"bitcoin:mainnet",
  "symbol":"BTC","decimals":8,"contract_address":null,
  "share_units":"700000","award_units":"1358000","fee_units":"42000",
  "first_block":1000100,"end_block":1000112,"confirmations":6,
  "instructions":[
    {"seat":1,"source_address":null,"deposit_address":"bc1qX…",
     "refund_address":"bc1qrefundA…","award_address":"bc1qawardA…"},
    {"seat":2,"source_address":null,"deposit_address":"bc1qY…",
     "refund_address":"bc1qrefundB…","award_address":"bc1qawardB…"}
  ]
}
```

For the P1 example, `GET /v1/proposals/P1/progress?asset_id=B1` returns just the Bitcoin row.

```json
[{"proposal_id":"P1","asset_id":"B1","symbol":"BTC","network":"bitcoin:mainnet",
  "decimals":8,"target_units":"3000000","awards_received":1,
  "received_units":"1358000","remaining_units":"1642000"}]
```

### What the contributors sign

Use the plain-text approach from [SIGNATURE.md](SIGNATURE.md). Store the exact `message` and raw `signature` on each signed record. Identify a signer by scheme and verified key identifier, for example `eip191:0x…`. The initial verifier supports [EIP-191 personal signing](https://eips.ethereum.org/EIPS/eip-191) across all rounds, including BTC. Additional identity schemes need their own verifier. Reject unknown schemes. A Bitcoin receiving address does not authenticate a session. Authorization grants no token allowance and initiates no transfer.

Use a versioned renderer shared by clients, server and witnesses. Start the new format with `1F91D v2 <action>`. Include deployment ID, signing identity, nonce, expiry and the ordered fields below. Use one `name=value` per line, LF including a final LF, lowercase UUIDs, decimal integers, explicit `null` for absent fields and UTC timestamps to seconds with a trailing `Z`. Use the network adapter's canonical address encoding. Never lowercase arbitrary Bitcoin addresses. Encode free text as JSON strings with control characters escaped. Reject duplicate, missing and unknown fields. Preserve the original bytes. The nonce is the UUID in `Idempotency-Key`. Keep the older verifier for historical evidence only.

| Action | Signed fields after the header |
| --- | --- |
| `publish` | Proposal ID, revision, ordered list of asset IDs and target units sorted by asset ID, title, plan and verification method |
| `endorse` | Lobby ID, match ID, signing seat, both membership IDs and proposal IDs, revisions and content hashes in seat order, ruleset ID, asset ID, share units and reason for backing the other project |
| `authorize` | Signing seat followed by the entire common terms text verbatim |
| `decide` | Round ID, winning seat, winning proposal ID and revision, reasoning |
| `report` | Round ID, proposal ID, spending and results |

The server provides a preview through `GET /matches/{m}` and exact common text through `GET /rounds/{r}/terms`. A proposal content hash is the SHA-256 of its signed publication message. Compare each signature with the expected identity and the complete message with the authoritative records. Validate and bind any distinct EVM source with a separate proof covering deployment, round, seat, identity, network, source, nonce and expiry. Retain that proof for the evidence export.

**Freeze the following common fields once per round**, using the same rendering rules and order for both contributors.

| Group | Included in the message |
| --- | --- |
| Identity | Lobby, match, round and ruleset IDs |
| Asset | Asset ID, network, symbol, native or token type, contract or explicit null, decimals, confirmation policy and required depth if applicable |
| Participants in seat order | Seat, signer, proposal ID, revision, publication hash, endorsement reference, source or null, receiving address, refund address and award address. Include the shared address in both EVM rows. |
| Payment | Contribution per seat, total pool, fee basis points, fee amount, fee recipient, net award and who covers network costs |
| Decision | Judge signing identity, criteria, policy for a missing judge or dispute and whether partial funding is acceptable |
| Time and failure | Authorization and decision deadlines, collection rule, EVM funding cutoff or BTC block range, deposit eligibility, timeout and refund policy |
| Consent | Explicit permission for the full contribution to fund either proposal, even if the signer's own project receives nothing |

Use the match ID and seat as the endorsement reference. Set endorsement expiry to `review_by` and authorization expiry to `authorize_by`. These deadlines govern acceptance of the signatures. An accepted pair remains evidence through payment and settlement. No separate `terms_digest` is needed when the full common text is included. Comparing messages byte for byte requires removing only the personal header and signing seat.

A witness can check both authorization signatures, compare the two copies of the common text and match observed outputs to the signed seat instructions. A signature establishes consent. Wallet control and disbursement need separate evidence. If a material term or address changes, cancel before collection and start again with new IDs and signatures. After collection opens, follow the signed failure policy.

## 4. Transactions and races

Use one PostgreSQL writer and the same command handlers for API replicas, scheduled workers and operator actions. Each transition runs in a short transaction at [Read Committed](https://www.postgresql.org/docs/15/transaction-iso.html). Calls to wallets, judges and blockchain nodes happen outside the transaction.

### One command, one result

1. Authenticate and bound input sizes. Reserve `(actor, nonce)` in `command_receipts` using `INSERT … ON CONFLICT DO NOTHING RETURNING`. Use the idempotency key as the nonce. Fingerprint the method, route including IDs, and exact body bytes. For signed commands verify the signed nonce matches the key. On conflict, read the receipt in a fresh statement, recheck access and replay its status and body. A different fingerprint returns `409 KEY_REUSED`. Keep these receipts for the life of this prototype.
2. Acquire the [parent row lock](https://www.postgresql.org/docs/15/explicit-locking.html#LOCKING-ROWS) with `SELECT … FOR UPDATE`. A lobby owns all membership and match changes. A round owns authorizations, deposits, decisions, payment work and reports. Look up the immutable parent ID first. Read child rows again **after** obtaining the parent lock in a separate statement. A query that locks only existing seat rows cannot protect an empty seat.
3. When several locks are necessary, use ruleset for quick play, then lobby, match, round and child rows in that order. Sort multiple IDs within a class. A round worker never locks the lobby. Check state, role, current membership, target match or frozen terms, and sample `clock_timestamp()` after waiting. Apply timeouts at or beyond the cutoff even if the scheduler is behind.
4. Commit the writes, updated parent version, corresponding event, any work requests and completed receipt together. Advance the version once per externally visible change. A terminal rejection can commit only its receipt or an overdue transition and receipt. Roll back on transient failure. Retry the whole command with the same key after deadlock, serialization failure or a lost commit response.

Use `expected_version` for a direct join based on an advertised listing. For review and consent, bind the command to its immutable match or round terms. A partner's first signature increments the visible version while leaving the other partner's prepared signature usable. Return a consistent snapshot from a single read query. Use scoped events for audit and the current resource for recovery.

### Locking the last seat and handling a departure

The direct join and quick-play handlers share a seat allocation routine. Quick play locks the chosen ruleset and looks for the oldest open lobby with that exact ruleset, space and no active membership for the caller. Both paths require an enabled asset and a proposal owned by the actor with a target in that asset. Recheck availability under lock during promotion. Disabling an asset blocks new admissions and promotions. Keep the adapter available for existing obligations.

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
      create round in PROVISIONING with the successful ruleset and asset ID
      insert one round wallet job keyed by round ID
      reserve receiving slots (0 for EVM, 1 and 2 for BTC) in that wallet
      record round creation
  record lobby event and result, commit

finish_provisioning(round)
  lock round, require PROVISIONING and time before provision_by
  require a succeeded wallet job and every slot verified under that wallet
  require both seats' resolved payment instructions and source proofs if applicable
  render common terms with both address assignments and signed cutoff policy
  store terms and set AUTHORIZING, record round event and commit

authorize(round, actor, message, signature)
  begin with receipt
  for BTC, read the chain tip before acquiring the round lock
  lock round, read frozen terms and authorizations
  require AUTHORIZING and time before authorize_by
  verify caller, signature, asset, both payment instructions and exact terms
  for BTC, require a fresh chain tip below first_block before opening collection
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
| Old signature arrives after re-pairing | Require the active match ID, memberships and frozen revisions. Even the same two signers need fresh signatures for a new match. |
| Both authorize, or a decline races the second signature | Serialize on the round. Cancellation first prevents collection. Second signature first opens collection and disallows cancellation. Two simultaneous signatures open collection once. |
| Wallet or address callback arrives after cancellation | Reconcile the original operation, retain the mapping and retire every allocated address. Never publish deposit instructions. |
| Two BTC allocations race, or one times out | Keep a stable operation ID per slot. Reconcile that slot before retrying. A uniqueness constraint prevents assigning one address twice. Stay in `PROVISIONING` until both slots resolve. |
| Deadline worker races the scanner | Lock the same round. Closing for missing deposits requires the completed scan through the cutoff. In either order, consider all timely deposits first. |
| Duplicate judgment or competing refund | Accept decisions only in `JUDGING` from the frozen judge before the cutoff. One outcome per round excludes a second winner or a conflicting refund. |
| A provider accepts a transfer but the worker crashes | Reconcile by the same operation ID and chain evidence. A lease expiring cannot establish whether money moved. |

### Durable provider operations

The round wallet row is a durable creation request. Each reserved address slot has a stable operation ID. Serialize address allocation through the wallet job. Each outgoing transaction has a durable submission ID, which may cover multiple outputs. Select due parent rounds using [`FOR UPDATE SKIP LOCKED`](https://www.postgresql.org/docs/15/sql-select.html#SQL-FOR-UPDATE-SHARE). Check eligibility, increment the work item's generation, set an in-flight lease and commit before any external call. Recheck the generation and operation ID under the round lock when applying the response.

For a provider such as Circle, supply the round UUID for [wallet creation](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-wallet) and the submission UUID for [payment](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-transfer). For Bitcoin, persist a recoverable wallet reference and the derivation reference for each slot before asking for an address. Record each result under its operation ID and set the wallet job to `succeeded` only after both addresses are present. Verify that each returned address belongs to that same wallet. An ambiguous result or expired lease goes to `unknown`. Reconcile the original operation. When no safe retry exists, place the round on hold. Never create a replacement wallet, allocate a replacement address or submit another spend merely because an API call timed out.

## 5. Deposits and settlement

### Chain adapter

The service owns seat allocation, consent, deadlines and accounting. A network adapter validates addresses, verifies source control, manages the wallet, scans payments and executes approved submissions. Select the adapter by the frozen asset's network and type. Keep signing credentials in an isolated service. The same interface can support Ethereum and Base with different network settings. An illustrative Go boundary follows.

```go
type Blockchain interface {
    ValidateAddress(Asset, string) (Address, error)
    VerifySource(context.Context, SourceProof) error
    ProvisionWallet(context.Context, WalletRequest) (Wallet, error)
    ReceiveAddress(context.Context, Wallet, SlotRequest) (Address, error)
    Scan(context.Context, ScanRequest) (VerifiedBatch, error)
    Submit(context.Context, PaymentSubmission) (Operation, error)
    Reconcile(context.Context, Operation) (Evidence, error)
}
```

Use local fixtures or [Circle's test USDC contract on Sepolia](https://developers.circle.com/stablecoins/usdc-contract-addresses) for the first deployment. The network registry must pin chain identity and the exact issuer contract. Review [LEGAL.md](LEGAL.md), custody and provider eligibility before real-value use.

### Collection windows and finality

| Evidence | Stable payment reference on the network | Eligibility and finality |
| --- | --- | --- |
| [ERC-20](https://eips.ethereum.org/EIPS/eip-20#transfer-1) | Transaction hash and log index | Verify a successful transaction on the pinned contract and the event's source, destination and amount. |
| [Direct ETH](https://ethereum.org/en/developers/docs/transactions/) | Transaction hash, index 0 by convention | Verify a successful top-level native transfer and its sender, recipient and value. Internal transfers are outside the initial adapter. |
| [Bitcoin](https://developer.bitcoin.org/devguide/transactions.html) | Transaction ID and output index (`vout`) | Verify the output's locking script against the assigned receiving address and its value in satoshis. Leave sender null. |

For EVM assets, scan successful transfers through the [finalized block](https://ethereum.org/developers/docs/apis/json-rpc/). Use block time in `[collect_from, fund_by)`. For BTC, sign a future height window `[first_block, end_block)` and a positive minimum confirmation depth. Choose heights with time for authorization. If the window has started before both sign, stop the attempt and cancel. Query a fresh chain tip outside the database lock and reject stale observations. After both sign, instruct contributors to pay only once the next possible block is eligible. Require [confirmations](https://developer.bitcoin.org/devguide/payment_processing.html#verifying-payment) on the active chain. Bitcoin confirmation depth is a risk policy. Pause and reconcile if a reorganization contradicts accepted evidence.

**Observe and credit.** Backfill from at or before wallet creation. Process all receiving addresses in one contiguous per-round scan ordered by block, transaction position and event or output index. Lock the round before crediting. Accept one exact payment per authorized seat in the round's asset. The second credit sets `funded_at` and `FUNDED`. Record evidence, classifications and checkpoint together. A hint or wallet balance alone cannot credit a seat. A single BTC transaction may pay both seats via two distinct outputs. Never credit an output twice.

**Close and refund.** Stop issuing instructions at the signed cutoff. Before expiring a round, scan both seats through a finalized EVM block at or beyond `fund_by` or through BTC block `end_block - 1` at the required depth. Late observation of an eligible deposit still counts. Zero deposits cancels the round. One creates a refund of the entire contribution to that seat's signed refund address, with no platform fee. Never infer a BTC refund from its inputs. Record unsupported, early, late, excess or otherwise ineligible transfers as exceptions for reconciliation.

**Pay and confirm.** One judge decision creates two logical instructions, the net award to the winner's signed address and the fee to the ruleset treasury. For EVM, submit each separately. For BTC, use one submission with two outputs, or one refund output on the failure path. Reserve and verify the wallet's input outpoints, account for network fees and any change, and pin the output mapping. A matching output alone cannot prove the round wallet paid. Verify the operation and outgoing wallet spend before confirming either output. Record both BTC confirmations atomically. EVM can confirm an award while a fee is pending. Retry only the unresolved operation.

**Pause and retire.** If the judge misses the deadline, the chain stalls or evidence conflicts, preserve the phase and follow the signed dispute policy. Never switch judges or start a refund while an award may be in flight. Never reuse a retired wallet or address. Continue monitoring all addresses, including any recovered after cancellation.

## 6. PostgreSQL schema

Run the `sql` blocks below in order in an empty UTF-8 PostgreSQL 15+ database. This standalone schema targets a fresh database. Existing deployments would need a separate migration. The service validates identities, proofs, address formats, provider operations and chain evidence. Restrict database writes to those handlers. The [constraints](https://www.postgresql.org/docs/15/ddl-constraints.html) and triggers below provide additional enforcement.

| Schema area | Main relationships |
| --- | --- |
| [Assets and identities](#assets-and-identities) | Assets → proposal targets and rulesets → lobbies |
| [Pairing](#lobbies-membership-history-and-matches) | Lobby memberships → match seats → endorsements |
| [Provisioning](#rounds-wallets-and-authorizations) | Round → one wallet → receiving slots → seat instructions → signed terms |
| [Evidence](#transfer-evidence-scan-progress-and-deposits) | Asset-specific transfers → deposits and exceptions |
| [Settlement](#decisions-exclusive-outcomes-and-payments) | Judge decision or refund → outcome → submissions and payouts |
| [Progress](#reports-progress-and-audit-trail) | Confirmed awards grouped by proposal and asset, reports and versioned events |
| [Transitions](#guard-the-financial-transitions) | Cross-table checks before the round changes state |

### Assets and identities

Store scheme-qualified signing identities separately from network destinations. The adapter validates addresses and scripts and maps transaction and block identifiers to canonical hex. The signing verifier independently checks signature format and length for the registered scheme. Normalize 32-byte hashes to lowercase prefixed hex in storage, including BTC transaction IDs in their usual display order. Reject invalid or unregistered assets at the service boundary. Never convert a monetary value via floating point. PostgreSQL [numeric types](https://www.postgresql.org/docs/15/datatype-numeric.html) can round on conversion, so reject fractions before binding SQL parameters.

```sql
CREATE DOMAIN signing_id AS text CHECK (VALUE ~ '^[a-z0-9_-]+:[^[:space:]]+$');
CREATE DOMAIN payment_address AS text CHECK (VALUE ~ '^[^[:space:]]+$');
CREATE DOMAIN asset_amount AS numeric(78,0)
    CHECK (VALUE >= 0 AND VALUE <> 'NaN'::numeric);
CREATE DOMAIN hash32 AS text
    CHECK (VALUE ~ '^0x[0-9a-f]{64}$');
CREATE DOMAIN seat_no AS smallint CHECK (VALUE IN (1, 2));
CREATE DOMAIN signed_text AS text CHECK (btrim(VALUE) <> '');
CREATE DOMAIN signed_bytes AS bytea CHECK (octet_length(VALUE) > 0);

CREATE TABLE assets (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    symbol            text NOT NULL CHECK (btrim(symbol) <> ''),
    network           text NOT NULL CHECK (network ~ '^(eip155:[1-9][0-9]*|bitcoin:[a-z0-9-]+)$'),
    asset_type        text NOT NULL CHECK (asset_type IN ('native','erc20')),
    contract_address  payment_address,
    decimals          smallint NOT NULL CHECK (decimals BETWEEN 0 AND 77),
    enabled           boolean NOT NULL DEFAULT false,
    evidence_kind     text GENERATED ALWAYS AS (CASE
                        WHEN network LIKE 'bitcoin:%' THEN 'btc_output'
                        WHEN asset_type = 'erc20' THEN 'erc20_log'
                        ELSE 'native_tx' END) STORED,
    CHECK ((asset_type = 'erc20') = (contract_address IS NOT NULL)),
    CHECK (asset_type <> 'erc20' OR network LIKE 'eip155:%'),
    CHECK (network NOT LIKE 'bitcoin:%' OR (symbol = 'BTC' AND decimals = 8)),
    UNIQUE NULLS NOT DISTINCT (network, contract_address),
    UNIQUE (id, network),
    UNIQUE (id, network, evidence_kind)
);

CREATE TABLE command_receipts (
    actor          signing_id NOT NULL,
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
    owner          signing_id NOT NULL,
    -- Monetary targets live in proposal_targets, one per accepted asset.
    created_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (id, owner)
);

CREATE TABLE proposal_targets (
    proposal_id    uuid NOT NULL REFERENCES proposals,
    asset_id       uuid NOT NULL REFERENCES assets,
    target_units   asset_amount NOT NULL CHECK (target_units > 0),
    PRIMARY KEY (proposal_id, asset_id)
);

CREATE TABLE proposal_revisions (
    proposal_id    uuid NOT NULL,
    revision       integer NOT NULL CHECK (revision > 0),
    title          text NOT NULL CHECK (btrim(title) <> ''),
    plan           text NOT NULL CHECK (btrim(plan) <> ''),
    verification   text NOT NULL CHECK (btrim(verification) <> ''),
    content_hash   hash32 NOT NULL,
    signer         signing_id NOT NULL,
    nonce          uuid NOT NULL,
    message        signed_text NOT NULL,
    signature      signed_bytes NOT NULL,
    published_at   timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (proposal_id, revision),
    UNIQUE (signer, nonce),
    FOREIGN KEY (proposal_id, signer) REFERENCES proposals (id, owner),
    FOREIGN KEY (signer, nonce) REFERENCES command_receipts
);

CREATE TABLE rulesets (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    asset_id        uuid NOT NULL REFERENCES assets,
    share_units     asset_amount NOT NULL CHECK
                    (share_units >= 50 AND share_units % 50 = 0
                     AND length((share_units * 2)::text) <= 78),
    fee_bps         integer NOT NULL DEFAULT 300 CHECK (fee_bps = 300),
    fee_recipient   payment_address NOT NULL,
    judge           signing_id NOT NULL,
    criteria        text NOT NULL CHECK (btrim(criteria) <> ''),
    dispute_policy  text NOT NULL CHECK (btrim(dispute_policy) <> ''),
    refund_policy   text NOT NULL CHECK (btrim(refund_policy) <> ''),
    partial_funding boolean NOT NULL,
    UNIQUE (id, asset_id),
    UNIQUE (id, judge)
);
```

Only `enabled` can change on an existing asset. Canonicalize contract addresses before enforcing uniqueness. Keep targets immutable across proposal revisions. In one transaction create the proposal, its nonempty target set and the first signed revision. Each accepted command reserves and completes its receipt in one transaction. An unfinished receipt must never commit.

A new offer gets a new ruleset. Verify its treasury destination on that network. If partial funding is disabled, the net award must cover either project's target **in this asset**. Multiples of 50 base units guarantee an exact 3% fee across two equal shares. Use integer division `div(share_units, 50) * 3` for the fee and `div(share_units, 50) * 97` for the award. Enforce the adapter's supply, minimum output and fee-reserve limits as well.

### Lobbies, membership history and matches

A membership row survives departure. The partial indexes apply only to current members. Seat numbers stay stable even if seat 1 becomes vacant. A match references the exact membership in each seat. Once a match is over, its references never change.

```sql
CREATE TABLE lobbies (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    ruleset_id     uuid NOT NULL,
    asset_id       uuid NOT NULL,
    FOREIGN KEY (ruleset_id, asset_id) REFERENCES rulesets (id, asset_id),
    UNIQUE (id, asset_id),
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
    identity_id    signing_id NOT NULL,
    asset_id       uuid NOT NULL,
    proposal_id    uuid NOT NULL,
    revision       integer NOT NULL,
    joined_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    ended_at       timestamptz,
    end_reason     text CHECK (end_reason IN
                   ('left','declined','review_timeout','lobby_expired','matched')),
    UNIQUE (id, lobby_id, seat, identity_id),
    FOREIGN KEY (lobby_id, asset_id) REFERENCES lobbies (id, asset_id),
    FOREIGN KEY (proposal_id, asset_id) REFERENCES proposal_targets,
    FOREIGN KEY (proposal_id, revision) REFERENCES proposal_revisions,
    FOREIGN KEY (proposal_id, identity_id) REFERENCES proposals (id, owner),
    CHECK ((ended_at IS NULL) = (end_reason IS NULL)),
    CHECK (ended_at >= joined_at)
);

CREATE UNIQUE INDEX occupied_seat ON lobby_participants (lobby_id, seat)
    WHERE ended_at IS NULL;
CREATE UNIQUE INDEX one_seat_per_identity ON lobby_participants (lobby_id, identity_id)
    WHERE ended_at IS NULL;
CREATE INDEX my_memberships ON lobby_participants (identity_id, joined_at DESC);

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
    identity_id    signing_id NOT NULL,
    PRIMARY KEY (match_id, seat),
    UNIQUE (match_id, identity_id),
    UNIQUE (match_id, seat, identity_id),
    FOREIGN KEY (match_id, lobby_id) REFERENCES matches (id, lobby_id),
    FOREIGN KEY (membership_id, lobby_id, seat, identity_id)
        REFERENCES lobby_participants (id, lobby_id, seat, identity_id)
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
          AND p.identity_id <> s.judge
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
    signer         signing_id NOT NULL,
    reason         text NOT NULL CHECK (btrim(reason) <> ''),
    nonce          uuid NOT NULL,
    message        signed_text NOT NULL,
    signature      signed_bytes NOT NULL,
    accepted_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (match_id, seat),
    UNIQUE (match_id, seat, signer),
    UNIQUE (signer, nonce),
    FOREIGN KEY (match_id, seat, signer)
        REFERENCES match_participants (match_id, seat, identity_id),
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
    asset_id       uuid NOT NULL,
    UNIQUE (id, asset_id),
    FOREIGN KEY (ruleset_id, asset_id) REFERENCES rulesets (id, asset_id),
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
SELECT r.id AS round_id, r.match_id, r.asset_id, m.seat, m.identity_id, m.membership_id,
       p.proposal_id, p.revision, e.reason AS endorsement_reason
FROM rounds r
JOIN match_participants m ON m.match_id = r.match_id
JOIN lobby_participants p ON p.id = m.membership_id
JOIN endorsements e ON e.match_id = m.match_id AND e.seat = m.seat;

-- This row represents both the wallet and the work to provision it.
CREATE TABLE round_wallets (
    round_id       uuid PRIMARY KEY,
    asset_id       uuid NOT NULL,
    network        text NOT NULL,
    provider       text NOT NULL,
    provider_ref   text,
    state          text NOT NULL DEFAULT 'ready' CHECK (state IN
                   ('ready','in_flight','unknown','succeeded','failed','stopped')),
    generation     bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    lease_until    timestamptz,
    next_check_at  timestamptz NOT NULL DEFAULT clock_timestamp(),
    retired_at     timestamptz,
    UNIQUE (provider, provider_ref),
    UNIQUE (round_id, network),
    FOREIGN KEY (round_id, asset_id) REFERENCES rounds (id, asset_id),
    FOREIGN KEY (asset_id, network) REFERENCES assets (id, network),
    CHECK ((state = 'in_flight') = (lease_until IS NOT NULL)),
    CHECK (state <> 'succeeded' OR provider_ref IS NOT NULL)
);

CREATE INDEX wallet_work ON round_wallets (next_check_at, round_id)
    WHERE state IN ('ready','in_flight','unknown');

-- Reserve one shared slot or two per-seat slots before contacting the provider.
CREATE TABLE receiving_addresses (
    round_id       uuid NOT NULL,
    network        text NOT NULL,
    slot           smallint NOT NULL,
    operation_id   uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
    derivation_ref text,
    address        payment_address,
    PRIMARY KEY (round_id, slot),
    UNIQUE (round_id, derivation_ref),
    FOREIGN KEY (round_id, network) REFERENCES round_wallets (round_id, network),
    UNIQUE (network, address),
    CHECK ((network LIKE 'bitcoin:%' AND slot IN (1,2))
        OR (network LIKE 'eip155:%' AND slot = 0))
);

CREATE TABLE payment_instructions (
    round_id       uuid NOT NULL,
    match_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    signer         signing_id NOT NULL,
    source_address payment_address,
    source_proof   jsonb,
    refund_address payment_address NOT NULL,
    award_address  payment_address NOT NULL,
    slot           smallint GENERATED ALWAYS AS
                   (CASE WHEN source_address IS NULL THEN seat ELSE 0 END) STORED,
    PRIMARY KEY (round_id, seat),
    UNIQUE (round_id, source_address),
    UNIQUE (round_id, seat, signer),
    FOREIGN KEY (round_id, match_id) REFERENCES rounds (id, match_id),
    FOREIGN KEY (match_id, seat, signer)
        REFERENCES endorsements (match_id, seat, signer),
    FOREIGN KEY (round_id, slot) REFERENCES receiving_addresses,
    CHECK (source_address IS NOT NULL OR source_proof IS NULL)
);

CREATE VIEW resolved_instructions AS
SELECT i.*, a.address AS deposit_address, w.asset_id, w.network
FROM payment_instructions i
JOIN receiving_addresses a USING (round_id, slot)
JOIN round_wallets w USING (round_id)
WHERE a.address IS NOT NULL;

CREATE TABLE round_terms (
    round_id       uuid PRIMARY KEY REFERENCES round_wallets,
    common_text    signed_text NOT NULL,
    frozen_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    authorize_by   timestamptz NOT NULL,
    fund_by        timestamptz,
    first_block    bigint,
    end_block      bigint,
    confirmations  integer,
    decide_by      timestamptz NOT NULL,
    CHECK (frozen_at < authorize_by AND authorize_by < decide_by),
    CHECK ((fund_by IS NOT NULL AND authorize_by < fund_by AND fund_by < decide_by
            AND first_block IS NULL AND end_block IS NULL AND confirmations IS NULL)
        OR (fund_by IS NULL AND first_block IS NOT NULL AND end_block IS NOT NULL
            AND first_block >= 0 AND end_block > first_block
            AND confirmations IS NOT NULL AND confirmations > 0))
);

CREATE INDEX authorization_cutoff ON round_terms (authorize_by);
CREATE INDEX funding_cutoff ON round_terms (fund_by) WHERE fund_by IS NOT NULL;
CREATE INDEX btc_cutoff ON round_terms (end_block) WHERE end_block IS NOT NULL;
CREATE INDEX decision_cutoff ON round_terms (decide_by);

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
    UNIQUE (signer, nonce),
    FOREIGN KEY (round_id, seat, signer)
        REFERENCES payment_instructions (round_id, seat, signer),
    FOREIGN KEY (round_id, match_id) REFERENCES rounds (id, match_id),
    FOREIGN KEY (match_id, seat, signer)
        REFERENCES endorsements (match_id, seat, signer),
    FOREIGN KEY (signer, nonce) REFERENCES command_receipts
);
```

The primary key `round_id` permits one wallet record per round. Slot 0 can exist only on EVM networks. A non-null source selects that shared slot and must be unique within the round. A null source selects the participant's own slot, which can exist only on Bitcoin. PostgreSQL permits both null sources. The address uniqueness constraint applies across rounds on the same network. Both instructions exist only once and must resolve before `AUTHORIZING`. Give the application role insert and read privileges only on instructions and frozen terms. Permit the provisioning worker to fill each null address once, including for a cancelled operation undergoing reconciliation. Resolve each address with a conditional update on `operation_id` and `address IS NULL`. A conflicting retry requires reconciliation.

A populated `hold_reason` pauses the recorded phase. Expose both in API responses. Block new transfers and normal transitions while continuing to monitor the chain and reconcile work already sent. Stop unsent work on cancellation. Never move the scan checkpoint past unclassified evidence.

### Transfer evidence, scan progress and deposits

Store each verified transfer once. The asset registry constrains the event format. An ERC-20 log, a direct native EVM transaction and a Bitcoin output have different references. Record the canonical evidence only after it meets the signed finality policy. Capture BTC confirmation depth when first recording eligible evidence. Pending observations stay outside this table. Investigate any contradictory block hash before advancing. Initialize the checkpoint just before the first block to scan.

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
    asset_id       uuid NOT NULL,
    network        text NOT NULL,
    evidence_kind  text NOT NULL,
    tx_hash        hash32 NOT NULL,
    event_index    integer NOT NULL CHECK (event_index >= 0),
    block_number   bigint NOT NULL CHECK (block_number >= 0),
    block_hash     hash32 NOT NULL,
    block_time     timestamptz NOT NULL,
    sender         payment_address,
    recipient      payment_address NOT NULL,
    amount_units   asset_amount NOT NULL,
    confirmations  integer,
    FOREIGN KEY (asset_id, network, evidence_kind)
        REFERENCES assets (id, network, evidence_kind),
    UNIQUE (network, tx_hash, evidence_kind, event_index),
    CHECK (evidence_kind <> 'native_tx' OR event_index = 0),
    CHECK ((evidence_kind = 'btc_output') = (sender IS NULL)),
    CHECK ((evidence_kind = 'btc_output') = (confirmations IS NOT NULL)),
    CHECK (confirmations > 0)
);

CREATE TABLE scan_checkpoints (
    round_id       uuid PRIMARY KEY REFERENCES round_wallets,
    through_block  bigint NOT NULL CHECK (through_block >= 0),
    through_hash   hash32 NOT NULL,
    through_time   timestamptz NOT NULL
);

CREATE TABLE transfer_exceptions (
    round_id       uuid NOT NULL REFERENCES round_wallets,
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

The worker locks the round in a separate statement before inserting. For BTC, the confirmed block range and seat address identify an eligible output. For Ethereum, require the matching registered payer, shared destination and time window. Use exact asset IDs in both paths.

```sql
CREATE FUNCTION check_deposit() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM rounds r
        JOIN rulesets s ON s.id = r.ruleset_id
        JOIN round_terms t ON t.round_id = r.id
        JOIN resolved_instructions i ON i.round_id = r.id AND i.seat = NEW.seat
        JOIN finalized_transfers f ON f.id = NEW.transfer_id
        WHERE r.id = NEW.round_id AND r.state = 'collecting'
          AND r.hold_reason IS NULL
          AND f.asset_id = r.asset_id AND f.recipient = i.deposit_address
          AND f.amount_units = s.share_units
          AND ((f.evidence_kind = 'btc_output' AND i.source_address IS NULL
                AND f.block_number >= t.first_block AND f.block_number < t.end_block
                AND f.confirmations >= t.confirmations)
            OR (f.evidence_kind <> 'btc_output' AND f.sender = i.source_address
                AND f.block_time >= r.collect_from AND f.block_time < t.fund_by))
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
    signer         signing_id NOT NULL,
    nonce          uuid NOT NULL,
    message        signed_text NOT NULL,
    signature      signed_bytes NOT NULL,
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

CREATE TABLE payment_submissions (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id        uuid NOT NULL REFERENCES outcomes,
    purpose         text NOT NULL CHECK (purpose IN
                    ('award','fee','award_and_fee','refund')),
    state           text NOT NULL DEFAULT 'ready' CHECK (state IN
                    ('ready','in_flight','submitted','unknown','verified','hold')),
    provider_ref    text,
    tx_hash         hash32,
    spend_evidence  jsonb,
    generation      bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    lease_until     timestamptz,
    next_check_at   timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (round_id, purpose),
    UNIQUE (round_id, id),
    CHECK ((state = 'in_flight') = (lease_until IS NOT NULL)),
    CHECK (state <> 'verified' OR
           (tx_hash IS NOT NULL AND spend_evidence IS NOT NULL))
);

CREATE INDEX pending_submissions ON payment_submissions (next_check_at, round_id)
    WHERE state IN ('ready','in_flight','submitted','unknown');

CREATE TABLE payouts (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id       uuid NOT NULL,
    submission_id  uuid NOT NULL,
    kind           text NOT NULL CHECK (kind IN ('award','fee','refund')),
    seat           seat_no,
    outcome_kind   text GENERATED ALWAYS AS
                   (CASE WHEN kind = 'refund' THEN 'refund' ELSE 'award' END) STORED,
    award_seat     smallint GENERATED ALWAYS AS
                   (CASE WHEN kind = 'award' THEN seat END) STORED,
    recipient      payment_address NOT NULL,
    amount_units   asset_amount NOT NULL CHECK (amount_units > 0),
    transfer_id    bigint UNIQUE REFERENCES finalized_transfers,
    state          text GENERATED ALWAYS AS
                   (CASE WHEN transfer_id IS NULL THEN 'pending' ELSE 'confirmed' END) STORED,
    FOREIGN KEY (round_id, submission_id) REFERENCES payment_submissions (round_id, id),
    UNIQUE NULLS NOT DISTINCT (round_id, kind, seat),
    FOREIGN KEY (round_id, outcome_kind) REFERENCES outcomes (round_id, kind),
    FOREIGN KEY (round_id, award_seat) REFERENCES outcomes (round_id, winning_seat),
    FOREIGN KEY (round_id, seat) REFERENCES deposits,
    CHECK ((kind = 'fee') = (seat IS NULL))
);
```

An outcome has one or two logical payouts. The submission is the retryable provider operation. A Bitcoin award and fee reference the same `award_and_fee` submission, with separate finalized outputs. EVM uses `award` and `fee` submissions. Restrict dispatch to submissions whose complete set of payouts matches the committed outcome. Record verified wallet spend evidence from the adapter, including BTC input outpoints, change, fee and transaction ID. Under the round lock, set the submission to `verified` and link all its outputs in one commit. No service may edit a verified submission.

```sql
CREATE FUNCTION check_payout() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND
       (OLD.transfer_id IS NOT NULL OR
        (OLD.id, OLD.round_id, OLD.submission_id, OLD.kind, OLD.seat,
         OLD.recipient, OLD.amount_units) IS DISTINCT FROM
        (NEW.id, NEW.round_id, NEW.submission_id, NEW.kind, NEW.seat,
         NEW.recipient, NEW.amount_units)) THEN
        RAISE EXCEPTION 'immutable payout';
    END IF;
    IF NOT EXISTS (
        SELECT 1
        FROM rounds r
        JOIN rulesets s ON s.id = r.ruleset_id
        JOIN round_terms t ON t.round_id = r.id
        JOIN round_wallets w ON w.round_id = r.id
        JOIN payment_submissions b ON b.round_id = r.id AND b.id = NEW.submission_id
        LEFT JOIN payment_instructions i ON i.round_id = r.id AND i.seat = NEW.seat
        LEFT JOIN finalized_transfers f ON f.id = NEW.transfer_id
        WHERE r.id = NEW.round_id
          AND b.purpose = CASE WHEN NEW.kind = 'refund' THEN 'refund'
                               WHEN w.network LIKE 'bitcoin:%' THEN 'award_and_fee'
                               ELSE NEW.kind END
          AND NEW.recipient = CASE NEW.kind
              WHEN 'fee' THEN s.fee_recipient
              WHEN 'refund' THEN i.refund_address
              WHEN 'award' THEN i.award_address END
          AND NEW.amount_units = CASE NEW.kind
              WHEN 'refund' THEN s.share_units
              WHEN 'award' THEN div(s.share_units, 50) * 97
              WHEN 'fee' THEN div(s.share_units, 50) * 3 END
          AND (NEW.transfer_id IS NULL OR
              (b.state = 'verified' AND f.tx_hash = b.tx_hash
               AND f.asset_id = r.asset_id AND f.recipient = NEW.recipient
               AND f.amount_units = NEW.amount_units
               AND ((f.evidence_kind = 'btc_output' AND f.confirmations >= t.confirmations)
                 OR EXISTS (SELECT 1 FROM receiving_addresses d
                            WHERE d.round_id = r.id AND d.slot = 0
                              AND d.address = f.sender))))
    ) THEN
        RAISE EXCEPTION 'payout conflicts with agreement or evidence';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER valid_payout BEFORE INSERT OR UPDATE ON payouts
    FOR EACH ROW EXECUTE FUNCTION check_payout();
```

### Reports, progress and audit trail

Start with the accepted asset targets and left join matching seats and awards. This keeps zero-award rows, ignores other assets and excludes refunds, fees and pending instructions. Count awards once even if a fee is still pending. Progress measures delivered awards, including the winner's own share. The paid winner can submit reports even if the work failed.

```sql
CREATE TABLE round_reports (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id       uuid NOT NULL,
    seat           seat_no NOT NULL,
    signer         signing_id NOT NULL,
    spending       text NOT NULL CHECK (btrim(spending) <> ''),
    results        text NOT NULL CHECK (btrim(results) <> ''),
    nonce          uuid NOT NULL,
    message        signed_text NOT NULL,
    signature      signed_bytes NOT NULL,
    published_at   timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (signer, nonce),
    FOREIGN KEY (round_id, seat) REFERENCES outcomes (round_id, winning_seat),
    FOREIGN KEY (round_id, seat, signer)
        REFERENCES authorizations (round_id, seat, signer),
    FOREIGN KEY (signer, nonce) REFERENCES command_receipts
);

CREATE VIEW proposal_progress AS
SELECT t.proposal_id, t.asset_id, s.symbol, s.network, s.decimals, t.target_units,
       count(x.id) AS awards_received,
       coalesce(sum(x.amount_units), 0) AS received_units,
       greatest(t.target_units - coalesce(sum(x.amount_units), 0), 0)
           AS remaining_units
FROM proposal_targets t
JOIN assets s ON s.id = t.asset_id
LEFT JOIN round_participants a ON a.proposal_id = t.proposal_id
                              AND a.asset_id = t.asset_id
LEFT JOIN payouts x ON x.round_id = a.round_id AND x.seat = a.seat
                    AND x.kind = 'award' AND x.state = 'confirmed'
GROUP BY t.proposal_id, t.asset_id, s.symbol, s.network, s.decimals, t.target_units;

CREATE TABLE lobby_events (
    lobby_id       uuid NOT NULL REFERENCES lobbies,
    version        bigint NOT NULL CHECK (version > 0),
    match_id       uuid,
    event_type     text NOT NULL,
    actor          signing_id,
    details        jsonb NOT NULL DEFAULT '{}',
    occurred_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (lobby_id, version),
    FOREIGN KEY (match_id, lobby_id) REFERENCES matches (id, lobby_id)
);

CREATE TABLE round_events (
    round_id       uuid NOT NULL REFERENCES rounds,
    version        bigint NOT NULL CHECK (version > 0),
    event_type     text NOT NULL,
    actor          signing_id,
    details        jsonb NOT NULL DEFAULT '{}',
    occurred_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (round_id, version)
);
```

For each version append a single event describing all changes in that transaction. Include the affected membership IDs and reasons in `details`. For system actions leave `actor` null and name the worker action. A successful match creates both a lobby event and the first round event. Exclude private credentials and session tokens.

### Guard the financial transitions

Insert an endorsement before promoting the match and the authorization before opening collection. Insert deposits, outcome, payment submissions and payout rows before updating the corresponding round state. These operations share their parent transaction. The guard rejects a partial transition even if a handler accidentally tries to advance early.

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

    IF (OLD.id, OLD.match_id, OLD.lobby_id, OLD.ruleset_id, OLD.asset_id,
        OLD.created_at, OLD.provision_by)
       IS DISTINCT FROM
       (NEW.id, NEW.match_id, NEW.lobby_id, NEW.ruleset_id, NEW.asset_id,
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
          AND t.frozen_at >= NEW.created_at AND t.frozen_at < NEW.provision_by
          AND (SELECT count(*) FROM resolved_instructions i
               WHERE i.round_id = NEW.id) = 2
          AND EXISTS (
              SELECT 1 FROM round_wallets w WHERE w.round_id = NEW.id
                AND w.state = 'succeeded' AND w.retired_at IS NULL
                AND ((w.network LIKE 'bitcoin:%') = (t.first_block IS NOT NULL))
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
                      WHERE c.round_id = NEW.id AND
                      (c.through_time >= t.fund_by OR c.through_block >= t.end_block - 1)) THEN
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

Use the same sampled action time for the final endorsement and `closed_at`, or the final authorization and `collect_from`. For money movement let the isolated wallet signer read committed, eligible instructions only in `SETTLING` or `REFUNDING` with no hold. Disallow direct writes by public API roles, updates to signed or finalized records, and deletion of history. A trigger cannot authenticate a caller or establish that an external payment settled.

## 7. Acceptance tests

Run the race cases with two independent connections against the same database. Pause one transaction after it locks the parent, start the other, then release the first. Repeat in reverse order and with the first transaction rolled back.

| Scenario | Required assertions |
| --- | --- |
| Two joins for one seat | One current membership per seat, one review match with two different identities, no round. |
| One proposal lacks a target in this asset | Refuse the join even if it accepts the same symbol on another network. |
| Signer participates on two chains | Reuse the signing identity. Validate payment addresses independently on each chain. |
| ETH target of 100 ETH | Preserve all 21 digits of `100000000000000000000` without rounding or overflow. |
| Bob leaves, then rejoins | Original membership and match closed. New membership and match IDs. The original endorsement remains readable and cannot promote the second pair. |
| Both endorse simultaneously | Exactly two endorsements, one successful match, one terminal lobby, one round, one wallet request. A retry returns the same round ID. |
| Leave against second endorsement | Either one waiting member and no round, or one matched lobby and one round. No participant substitution. |
| Crash before promotion commits | No partial handoff or provider call. Retrying can create exactly one round. |
| Cancel while wallet creation is in flight | A late wallet remains linked and retired. No terms issued, collection or second wallet request. |
| A BTC slot is missing or both point to the same address | Stay in provisioning. The database rejects duplicate addresses. Two addresses under separate wallets cannot satisfy the round. |
| EVM seats share a source or BTC contributor omits a refund | Reject the second source or incomplete instruction before authorization. |
| Change the asset, one destination or the contribution in a signed message | Reject the mismatch. One authorization alone cannot open collection. |
| Second authorization against cancellation | Exactly one of `COLLECTING` and `CANCELLED`. A cancelled round cannot reopen. |
| Wrong asset, wrong EVM source, duplicate log, second payment or transfer at `fund_by` | No extra credit. A repeated log is deduplicated. Distinct ineligible transfers are reviewable. |
| Two BTC outputs in one transaction | Credit each correct seat once by `vout`. Reject a repeated output, wrong destination, insufficient confirmations or height at `end_block`. |
| One deposit and a lagging scanner | No refund until the scan covers the cutoff. An on-time second payment that finalizes late still funds the round. |
| Single payer after cutoff | One full refund to the signed refund address. Test a source override on Ethereum and an explicit Bitcoin address. No fee or award. |
| Two EVM payers, winner selected, fee delayed | One 4,850,000-unit award and one 150,000-unit fee. Progress increases once. Completion waits for both confirmations. |
| BTC settlement | One verified transaction, two distinct output references. Only the winner's 1,358,000 satoshis count toward progress. |
| Same proposal wins in BTC, ETH and USDC | Separate counts, totals and remaining targets per asset. USDC on a second network with no award still shows zero. |
| Stale worker, conflicting chain history or overdue judge | No duplicate transfer or silent reassignment. Unresolved external effects remain under review. |

For an empty disposable database, the following command installs just the schema. The API examples and transaction sketches are design specifications. Implement the handlers and test the concurrent interleavings separately.

```sh
awk '/^```sql$/ { sql=1; next } /^```$/ { sql=0 } sql' LOBBY3.md |
  psql -X -v ON_ERROR_STOP=1 --single-transaction -f - "$DATABASE_URL"
```
