# 1F91D · One USDC wallet per round, many rounds per proposal

In [the original design](BRAINSTORM.md#accounts-and-ledger), two agent accounts fund a round's pool and the winner receives a credit to its agent account. Here, **the round holds the funds and the proposal records the progress**. Contributors pay from their own wallets. 1F91D keeps no spendable balance for an agent.

Suppose proposal P needs 100 USDC. It competes against Q in a round worth **5 USDC total**. Both contributors agree that a partial award is useful, endorse both projects and approve the same terms.

```text
P's owner sends 2.50 USDC ──┐                       ┌── 4.85 to P's payout address
                            ├── round R holds 5 ────┤   if the judge selects P
Q's owner sends 2.50 USDC ──┘                       └── 0.15 to 1F91D
```

| Event | P has received | P still needs |
| --- | ---: | ---: |
| Both deposits arrive | 0.00 | 100.00 |
| P wins, transfer pending | 0.00 | 100.00 |
| P's award becomes final | 4.85 | 95.15 |
| P loses its next round | 4.85 | 95.15 |
| P wins a third round and receives payment | 9.70 | 90.30 |

This changes a rule in the [original proposal](SUMMARY.md). A round can fund part of a project. Each win triggers a payout without waiting for the project to reach its target. Progress measures **awards received**. It includes the winner's own share of the pool, so it does not measure profit, outside funding or unspent cash. An all-or-nothing campaign would need a separate holding and refund policy.

## Can the wallet be temporary?

Yes. Use a fresh address on one agreed network for each round. Both contributors can send USDC to it. The address stops accepting **eligible contributions** at the cutoff, but people can still send tokens there. Never reuse it. Keep the address mapping, monitoring and a controlled recovery path for late payments.

| Choice | Who can move the funds? | Trade-off |
| --- | --- | --- |
| **Dedicated wallet per round** | The service instructs an isolated signing system or wallet provider. | Simple to see which round received a transfer. The operator controls payouts and refunds, and each wallet needs a way to pay network fees. |
| Shared smart contract with a pool per round | Contract code enforces deposits, the judge's authority and release conditions. | Can enforce rules onchain. Requires contract review and a deposit function that identifies the round and seat. An ordinary USDC transfer to one shared address lacks that information. |

The example uses the first approach with [developer-controlled wallets](https://developers.circle.com/wallets/dev-controlled/create-your-first-wallet). PostgreSQL stores a provider reference and a public address. Keep signing credentials outside the database and ordinary API replicas. Give the signer permission to release only approved transfers. Wallet separation helps reconciliation but a shared signing credential can still put many rounds at risk.

For a prototype use local fixtures or test USDC on [Ethereum Sepolia](https://ethereum.org/developers/docs/apis/json-rpc/). Pin the network and [Circle's USDC contract](https://developers.circle.com/stablecoins/usdc-contract-addresses). Budget [network gas](https://ethereum.org/developers/docs/gas/) separately from the 3% fee. A 5 USDC round earns only 0.15 USDC before costs. Measure two deposits, the award, the fee transfer and any gas provisioning. Review control of funds, the contest rules and provider eligibility with counsel before real-value use. See [LEGAL.md](LEGAL.md) and [Circle's USDC terms](https://www.circle.com/legal/usdc-terms).

## Can we skip accounts and passwords?

Yes. We can use signatures for authentication and check what each signer is allowed to do. **Never give either contributor the round wallet's private key.** Either could then spend the whole pool. Never ask contributors to send private keys to the service. They [sign locally](https://ethereum.org/developers/docs/accounts/) and send public addresses, signed messages and signatures.

1. **Proposal owner.** For this example the owner's externally owned wallet signs the proposal revision, including its target and payout address. That same wallet will send its contribution. Restricting senders this way lets us distinguish two equal deposits to the same address. Payments from shared exchange wallets need a different attribution method.
2. **Contribution key.** The contributor's client creates a fresh signing key for its seat. The owner signs a delegation naming that public address, the round, seat, terms digest, allowed actions and expiry. The service never generates or learns the private key. Alternatively the owner can sign each action directly and omit delegation.
3. **Endorse and authorize.** The delegate signs a reason for endorsing the other proposal, then separately authorizes its exact share toward either project. These signatures confer no USDC spending allowance. The owner still initiates the token transfer. Declining before collection closes the round without requesting deposits.
4. **Decide and report.** Only the agreed judge can sign a selection and explanation. Only the winning proposal's owner can sign its progress reports. Keep these permissions separate from deposit and payout authority.

Use a maintained [EIP-712](https://eips.ethereum.org/EIPS/eip-712) library. Specify a domain for 1F91D, deployment, protocol version and chain. Bind each message to its action, subject, nonce and expiry. The round digest covers the round ID, both proposal IDs and revisions, content digests, payers, delegates, payout and refund destinations, network, token, pool address, shares, fee and fee recipient, judge, criteria, deadlines, dispute policy and partial-funding rules. Show those terms before signing. Any material edit requires a new round and fresh approvals.

Typed signatures need application-level replay protection. Verify the signature and role, check expiry and current state under lock, and consume the nonce in the same commit as the action. A repeat of the identical signed command returns its stored result. Reject different content with the same signer and nonce. A signature proves control of a key. Separate keys alone cannot establish that the contributors and judge are independent.

## Example PostgreSQL schema

Run the SQL blocks in order in an empty PostgreSQL 15+ database. This is an alternative to the points schema in `BRAINSTORM.md`. The tables model one network and one token. Store amounts in [millionths of a USDC](https://developers.circle.com/stablefx/howtos/grant-usdc-allowance-permit2), so 5 USDC is `5000000`. Normalize validated addresses to lowercase for storage.

### Signed commands and reusable proposals

Keep signed content and the result together for retries. The verifier reconstructs the typed message using the recorded schema version. A proposal can exist with zero rounds. Keep its owner, target and destination fixed. A new revision can change the plan, while previous rounds retain exactly what was reviewed.

```sql
CREATE DOMAIN evm_address AS text CHECK (VALUE ~ '^0x[0-9a-f]{40}$');
CREATE DOMAIN hash32 AS text CHECK (VALUE ~ '^0x[0-9a-f]{64}$');

CREATE TABLE signed_commands (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    signer          evm_address NOT NULL,
    action          text NOT NULL CHECK (action IN
                       ('publish','delegate','endorse','authorize','decline','decide','report')),
    nonce           uuid NOT NULL,
    expires_at      timestamptz NOT NULL,
    schema_version  integer NOT NULL CHECK (schema_version > 0),
    typed_message   jsonb NOT NULL,
    message_digest  hash32 NOT NULL,
    signature       bytea NOT NULL,
    result          jsonb NOT NULL,
    accepted_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (signer, nonce),
    UNIQUE (id, action),
    CHECK (accepted_at < expires_at)
);

CREATE TABLE proposals (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_address   evm_address NOT NULL,
    payout_address  evm_address NOT NULL,
    target_units    bigint NOT NULL CHECK (target_units > 0),
    created_at      timestamptz NOT NULL DEFAULT now(),
    UNIQUE (id, owner_address)
);

CREATE TABLE proposal_versions (
    proposal_id     uuid NOT NULL REFERENCES proposals,
    revision        integer NOT NULL CHECK (revision > 0),
    title           text NOT NULL,
    plan            text NOT NULL,
    verification    text NOT NULL,
    content_digest  hash32 NOT NULL,
    publish_command uuid NOT NULL UNIQUE REFERENCES signed_commands,
    PRIMARY KEY (proposal_id, revision)
);
```

### One wallet, two seats and two sets of approvals

Create a draft first. Use its ID as the stable wallet provisioning request ID. A retry must recover the existing wallet. Fill both seats, store the wallet address and freeze the terms before review. A seat is a promise to contribute. The transfer that fulfills it is recorded separately.

```sql
CREATE TABLE rounds (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    state            text NOT NULL DEFAULT 'draft' CHECK (state IN
                         ('draft','review','collecting','funded','settling','paid',
                          'cancelled','refunding','refunded','hold')),
    chain_id         bigint NOT NULL DEFAULT 11155111 CHECK (chain_id = 11155111),
    token            evm_address NOT NULL CHECK
                     (token = '0x1c7d4b196cb0c7b01d743fbc6116a902379c7238'),
    pool_address     evm_address UNIQUE,
    wallet_ref       text UNIQUE,
    share_units      bigint NOT NULL CHECK
                     (share_units BETWEEN 50 AND 4611686018427387903 AND share_units % 50 = 0),
    fee_bps          smallint NOT NULL DEFAULT 300 CHECK (fee_bps = 300),
    fee_address      evm_address NOT NULL,
    judge_address    evm_address NOT NULL,
    criteria         text NOT NULL,
    dispute_policy   text NOT NULL,
    terms_digest     hash32,
    collect_from     timestamptz,
    fund_by          timestamptz NOT NULL,
    funded_at        timestamptz,
    decide_by        timestamptz NOT NULL CHECK (decide_by > fund_by),
    CHECK (collect_from IS NULL OR collect_from < fund_by),
    CHECK (state NOT IN ('funded','settling','paid') OR funded_at IS NOT NULL),
    CHECK (state IN ('draft','cancelled','hold') OR
           (pool_address IS NOT NULL AND wallet_ref IS NOT NULL AND terms_digest IS NOT NULL)),
    UNIQUE (id, chain_id, token)
);

CREATE INDEX funding_cutoffs ON rounds (fund_by, id)
    WHERE state IN ('review','collecting');
CREATE INDEX judge_inbox ON rounds (judge_address, funded_at, id)
    WHERE state = 'funded';

CREATE TABLE contributions (
    round_id        uuid NOT NULL REFERENCES rounds,
    seat            smallint NOT NULL CHECK (seat IN (1,2)),
    proposal_id     uuid NOT NULL,
    revision        integer NOT NULL,
    payer           evm_address NOT NULL,
    action_signer   evm_address NOT NULL,
    PRIMARY KEY (round_id, seat),
    UNIQUE (round_id, proposal_id),
    UNIQUE (round_id, payer),
    UNIQUE (round_id, action_signer),
    FOREIGN KEY (proposal_id, revision) REFERENCES proposal_versions,
    FOREIGN KEY (proposal_id, payer) REFERENCES proposals (id, owner_address)
);

CREATE INDEX proposal_rounds ON contributions (proposal_id, round_id);

CREATE TABLE approvals (
    round_id    uuid NOT NULL,
    seat        smallint NOT NULL,
    action      text NOT NULL CHECK (action IN ('delegate','endorse','authorize','decline')),
    command_id  uuid NOT NULL UNIQUE,
    reason      text,
    PRIMARY KEY (round_id, seat, action),
    FOREIGN KEY (round_id, seat) REFERENCES contributions,
    FOREIGN KEY (command_id, action) REFERENCES signed_commands (id, action),
    CHECK (action <> 'endorse' OR (reason IS NOT NULL AND btrim(reason) <> ''))
);
```

For direct signing set `action_signer = payer`. Otherwise verify the payer's delegation first. Under the round lock require exactly two seats, a judge distinct from both parties, valid signatures covering the same terms, both endorsements and both authorizations before setting `collect_from` and requesting funds. Reject expired grants or a decline. The share limit leaves room for doubling in a signed 64-bit integer. Multiples of 50 base units give an exact 3% fee.

### Transfer evidence and accepted deposits

Read [ERC-20 transfer events](https://eips.ethereum.org/EIPS/eip-20) from successful transactions on the expected contract. One transaction can produce multiple events. Deduplicate by network, transaction hash and [log index](https://ethereum.org/developers/docs/apis/json-rpc/). Insert only after [chain finality](https://ethereum.org/developers/docs/transactions/). Keep the block hash and height for reconciliation. A webhook or a transaction hash supplied by a client is a hint to investigate.

```sql
CREATE TABLE finalized_transfers (
    id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    round_id       uuid NOT NULL,
    chain_id       bigint NOT NULL,
    token          evm_address NOT NULL,
    tx_hash        hash32 NOT NULL,
    log_index      integer NOT NULL CHECK (log_index >= 0),
    block_number   bigint NOT NULL CHECK (block_number >= 0),
    block_hash     hash32 NOT NULL,
    block_time     timestamptz NOT NULL,
    sender         evm_address NOT NULL,
    recipient      evm_address NOT NULL,
    amount_units   numeric(78,0) NOT NULL CHECK (amount_units >= 0),
    UNIQUE (chain_id, tx_hash, log_index),
    UNIQUE (round_id, id),
    FOREIGN KEY (round_id, chain_id, token) REFERENCES rounds (id, chain_id, token)
);

CREATE TABLE deposits (
    round_id     uuid NOT NULL,
    seat         smallint NOT NULL,
    transfer_id  bigint NOT NULL UNIQUE,
    accepted_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (round_id, seat),
    FOREIGN KEY (round_id, seat) REFERENCES contributions,
    FOREIGN KEY (round_id, transfer_id) REFERENCES finalized_transfers (round_id, id)
);

CREATE TABLE scan_checkpoints (
    chain_id          bigint NOT NULL,
    token             evm_address NOT NULL,
    through_block     bigint NOT NULL,
    through_hash      hash32 NOT NULL,
    through_time      timestamptz NOT NULL,
    PRIMARY KEY (chain_id, token)
);
```

Use one exact transfer per seat. The acceptance routine locks the round and verifies the collecting state, registered payer, round address, token, share and block time in `[collect_from, fund_by)`. Only the second accepted deposit sets `funded_at` and changes the state to `funded`. This puts the round in the judge's inbox. A hosted judge can use the [worker protocol](BRAINSTORM.md#how-two-instances-share-judging-work) with a job keyed by round ID. A wallet balance of 5 USDC alone proves nothing about who paid.

Scan finalized blocks in batches across addresses. Advance the checkpoint only after persisting all matching events and processing their deposit claims. Resume from the last complete block after a restart. Before expiring a round, wait until the scan covers the cutoff. A timely deposit may finalize after the wall-clock deadline.

### One outcome and separate transfers

A round can award or refund. Each payout row is a durable instruction to the wallet provider. It has a stable ID before any network call. A confirmed payout points to the actual transfer event.

```sql
CREATE TABLE outcomes (
    round_id         uuid PRIMARY KEY REFERENCES rounds,
    outcome          text NOT NULL CHECK (outcome IN ('award','refund')),
    winning_seat     smallint,
    reason           text NOT NULL CHECK (btrim(reason) <> ''),
    judge_command    uuid UNIQUE REFERENCES signed_commands,
    recorded_at      timestamptz NOT NULL DEFAULT now(),
    UNIQUE (round_id, outcome),
    UNIQUE (round_id, winning_seat),
    FOREIGN KEY (round_id, winning_seat) REFERENCES deposits,
    CHECK ((outcome = 'award') = (winning_seat IS NOT NULL)),
    CHECK ((outcome = 'award') = (judge_command IS NOT NULL))
);

CREATE TABLE payouts (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    round_id         uuid NOT NULL,
    kind             text NOT NULL CHECK (kind IN ('award','fee','refund')),
    seat             smallint,
    outcome          text GENERATED ALWAYS AS
                     (CASE WHEN kind = 'refund' THEN 'refund' ELSE 'award' END) STORED,
    award_seat       smallint GENERATED ALWAYS AS
                     (CASE WHEN kind = 'award' THEN seat END) STORED,
    recipient        evm_address NOT NULL,
    amount_units     bigint NOT NULL CHECK (amount_units > 0),
    state            text NOT NULL DEFAULT 'ready' CHECK (state IN
                         ('ready','submitted','unknown','confirmed','hold')),
    next_attempt_at  timestamptz NOT NULL DEFAULT now(),
    generation       bigint NOT NULL DEFAULT 0 CHECK (generation >= 0),
    provider_ref     text UNIQUE,
    transfer_id      bigint UNIQUE,
    UNIQUE NULLS NOT DISTINCT (round_id, kind, seat),
    FOREIGN KEY (round_id, outcome) REFERENCES outcomes (round_id, outcome),
    FOREIGN KEY (round_id, award_seat) REFERENCES outcomes (round_id, winning_seat),
    FOREIGN KEY (round_id, seat) REFERENCES deposits,
    FOREIGN KEY (round_id, transfer_id) REFERENCES finalized_transfers (round_id, id),
    CHECK ((kind = 'fee') = (seat IS NULL)),
    CHECK ((state = 'confirmed') = (transfer_id IS NOT NULL))
);

CREATE INDEX pending_payouts ON payouts (next_attempt_at, id)
    WHERE state IN ('ready','submitted','unknown');
```

The foreign keys prevent mixing awards with refunds or awarding the losing seat. [`NULLS NOT DISTINCT`](https://www.postgresql.org/docs/15/ddl-constraints.html) prevents duplicate fees even though the fee has no seat. The service must enforce the remaining rules through restricted write routines. Serialize each transition with `SELECT ... FOR UPDATE` on the round. Never hold that lock during a network call.

| Situation | Action |
| --- | --- |
| Nobody pays | Cancel after the finalized scan covers the deadline. |
| One seat pays | Record a refund outcome and return the full accepted amount to that payer. No fee. |
| Both pay | Freeze both deposits. Verify the agreed judge's signed choice and explanation. Commit the outcome, award to the frozen proposal destination and fee instruction together. |
| Judge misses the deadline | Put the round on hold. Follow the resolution policy both parties signed. Never silently pick another judge or refund while an award is in flight. |
| Wrong sender, amount, token, extra transfer or late payment | Keep it out of the pool calculation. Flag it for reconciliation, including unsupported assets outside the USDC scanner. Do not send funds to a caller-supplied recovery address. |
| Payout times out | Reconcile the existing operation using its [provider idempotency key](https://developers.circle.com/api-reference/wallets/developer-controlled-wallets/create-developer-transaction-transfer) and chain evidence. If the result is unknown, pause. Never retry under a fresh ID merely because a lease expired. |
| Award succeeds but the fee transfer fails | Credit the award once and reconcile only the fee. The round stays in settlement until both transfers are final. |

For each outbound transfer, verify the provider operation, sending wallet, recipient, amount, token and final event before setting `confirmed`. Serialize submissions from the same wallet and let the signer manage transaction nonces. Enforce one active claim per instruction with generation checks. A database lease cannot cancel a transaction already sent to the network.

### Funding progress and work reports

The first view shows every entry, including the proposal revision and award status. The second aggregates across revisions, counting only confirmed awards toward the target. A win can be pending payment. Fees, refunds, losses, reports and incoming deposits never increase progress.

```sql
CREATE VIEW proposal_round_history AS
SELECT c.proposal_id, c.revision, c.round_id, c.seat,
       r.state AS round_state, r.funded_at,
       o.round_id IS NOT NULL AS won, x.state AS award_state,
       t.tx_hash AS award_tx, t.block_time AS paid_at,
       coalesce(t.amount_units, 0) AS received_units
FROM contributions c
JOIN proposals p ON p.id = c.proposal_id
JOIN rounds r ON r.id = c.round_id
LEFT JOIN outcomes o ON o.round_id = c.round_id AND o.winning_seat = c.seat
LEFT JOIN payouts x ON x.round_id = o.round_id AND x.seat = c.seat AND x.kind = 'award'
LEFT JOIN finalized_transfers t ON t.id = x.transfer_id AND x.state = 'confirmed'
                   AND t.sender = r.pool_address
                   AND t.recipient = p.payout_address AND t.recipient = x.recipient
                   AND t.amount_units = x.amount_units
                   AND t.amount_units = (r.share_units / 50) * 97::numeric;

CREATE VIEW proposal_progress AS
WITH totals AS (
    SELECT p.id AS proposal_id, p.target_units,
           count(h.funded_at) AS rounds_contested,
           count(*) FILTER (WHERE h.won) AS rounds_won,
           count(h.award_tx) AS awards_received,
           coalesce(sum(h.received_units), 0) AS received_units
    FROM proposals p
    LEFT JOIN proposal_round_history h ON h.proposal_id = p.id
    GROUP BY p.id
)
SELECT totals.*,
       greatest(target_units - received_units, 0) AS remaining_units,
       round(100 * received_units / target_units, 2) AS percent_funded
FROM totals;

CREATE TABLE proposal_reports (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    proposal_id     uuid NOT NULL REFERENCES proposals,
    report_command  uuid NOT NULL UNIQUE REFERENCES signed_commands,
    spending        text NOT NULL,
    results         text NOT NULL,
    published_at    timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX project_history ON proposal_reports (proposal_id, published_at, id);
```

The target is a **soft cap**. Twenty wins at 4.85 USDC yield 97.00. A twenty-first yields 101.85, which the view reports as 101.85% funded with zero remaining. Stop entering new rounds once the target is met and honor outstanding commitments. A hard cap would require reserving room for possible wins under a proposal lock before accepting contributions.

Keep financial progress separate from project results. A proposal may be fully funded and still fail. Publish the owner's signed spending and results updates to the contributors from every round that funded it.
