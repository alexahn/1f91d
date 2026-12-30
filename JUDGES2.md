# Internal and External Judges, Ed25519 Signing and AI Model Selection

**Proposal for [Architecture 4](./ARCHITECTURE4.md#judges-and-subscriptions).** Give each platform-operated judge a persistent Ed25519 identity. Have a worker call that judge's configured AI model and submit a signed decision through a private service path. Use the same decision verification and settlement rules for every judge.

## 1. Rename `hosted` to `internal`

`internal` and `external` describe who operates the judge. This distinction still works when 1F91D runs the worker and a third party hosts the model.

| Responsibility | Internal | External |
| --- | --- | --- |
| Operator | 1F91D | Independent operator |
| Signing method | Ed25519 | Ed25519, EIP-191 or supported BIP-322 proofs |
| Private key custody | 1F91D | External operator |
| Model selection and inference costs | 1F91D | External operator |
| Subscription | Exempt | Required for new assignments |
| 2% judge fee | Platform treasury | Judge's chosen payout wallet |
| Decision submission | Authorized judging worker | Assigned judge through the public API |

The [judge registry](./ARCHITECTURE4.md#L2628) defines `judges.mode`. The lobby and round inherit the signer and mode through their existing foreign keys. An external judge can also use Ed25519, so always read the mode from the stored assignment.

For a fresh schema, replace `hosted` with `internal` throughout the mode constraints, eligibility and payout rules, job queue, triggers and API representations. The SQL below assumes that rename. Preserve the original bytes and verification rules for any previously signed commands or agreements.

## 2. Give each internal judge one Ed25519 key pair

Generate a key pair when an operator registers the judge. Reuse it across rounds and worker restarts. Store the public identity in `judges.signer`.

```text
Judge A → ed25519:8f3a…
Judge B → ed25519:72bc…
Judge C → ed25519:91de…
```

Each judge accumulates its own verifiable decision history and reputation. Show contributors that 1F91D operates all three. A signature proves control of the signing key. It cannot establish that the judges have independent operators or prove which model produced a response.

## 3. Keep one signed decision format

Both modes use the [standard command envelope](./ARCHITECTURE4.md#L717) and the same [`decide` fields](./ARCHITECTURE4.md#L780).

| Signed data | Fields |
| --- | --- |
| Command | Protocol version, action, deployment, signer, nonce and expiration |
| Assignment | Round ID |
| Result | Winning seat, winning proposal ID and revision, and explanation |

Verify the exact signed bytes and check that the signer matches `rounds.judge`. The [decisions table](./ARCHITECTURE4.md#L3441) binds the signer to the round and the accepted authorization. Its primary key allows one decision per round. Keep the signed command and signature as evidence. The decision selects the winner. A separate payment service executes the frozen payout instructions.

## 4. Protect Ed25519 seeds with PostgreSQL and Fly Secrets

**Store each judge's encrypted seed in PostgreSQL and keep the encryption key in [Fly Secrets](https://docs.fly.io/apps/secrets).** The signing service can encrypt and decrypt seeds locally in Go using AES-256-GCM. This design requires no AWS KMS account or remote encryption calls.

### What a database leak would expose

PostgreSQL can store a plaintext seed, but **anyone who reads that seed can sign as the judge**. Go's [`ed25519.NewKeyFromSeed`](https://pkg.go.dev/crypto/ed25519#NewKeyFromSeed) reconstructs the entire private key from the 32-byte seed. Storing both would be redundant.

With plaintext seeds, a leaked database backup could expose every internal judge's signing identity. Under the proposed [submission rules](#7-protect-internal-rounds-against-a-leaked-signing-key), someone with a stolen seed could produce valid signatures offline. The seed alone would still leave three restrictions in place.

- The public API rejects decisions for internal rounds, even with a valid signature.
- Accepting an internal decision for settlement also requires an authenticated worker and a current job lease.
- A judge's signing key grants no direct access to platform wallets.

### Where each key belongs

| Data | Storage |
| --- | --- |
| Public signing identity | PostgreSQL, in `judges.signer` |
| Encrypted Ed25519 seed | PostgreSQL, in `internal_judge_keys.encrypted_seed` |
| Seed encryption key | Fly Secrets, scoped to the private judge signing app |

Use one active encryption key per deployment. Fly makes an app's secrets available to every Machine in that app, so run the signer in a separate Fly app. This follows [OWASP's guidance on separating keys from encrypted data](https://cheatsheetseries.owasp.org/cheatsheets/Cryptographic_Storage_Cheat_Sheet.html#separation-of-keys-and-data). A database backup alone cannot reveal the seeds. A compromise of the signing app could still expose them, so retain both API restrictions and judge revocation.

### Database schema and signing procedure

```sql
ALTER TABLE judges ADD CONSTRAINT internal_judge_ed25519
    CHECK (mode <> 'internal' OR signer ~ '^ed25519:[0-9a-f]{64}$');

CREATE TABLE internal_judge_keys (
    judge_id        uuid PRIMARY KEY,
    signer          signing_id NOT NULL UNIQUE,
    mode            text GENERATED ALWAYS AS ('internal'::text) STORED,
    encrypted_seed  bytea NOT NULL CHECK (octet_length(encrypted_seed) > 0),
    key_version     text NOT NULL CHECK (btrim(key_version) <> ''),
    created_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    revoked_at      timestamptz,
    revocation_reason text,
    FOREIGN KEY (judge_id, signer, mode) REFERENCES judges (id, signer, mode),
    CHECK ((revoked_at IS NULL AND revocation_reason IS NULL) OR
           (revoked_at IS NOT NULL AND revoked_at >= created_at AND
            revocation_reason IS NOT NULL AND btrim(revocation_reason) <> ''))
);

CREATE TRIGGER protect_judge_key BEFORE UPDATE ON internal_judge_keys
    FOR EACH ROW WHEN (OLD.revoked_at IS NOT NULL OR
        (OLD.judge_id, OLD.signer, OLD.created_at) IS DISTINCT FROM
        (NEW.judge_id, NEW.signer, NEW.created_at))
    EXECUTE FUNCTION reject_history_edit();
CREATE TRIGGER retain_key_record BEFORE DELETE ON internal_judge_keys
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

CREATE VIEW active_internal_judge_keys AS
    SELECT judge_id, signer FROM internal_judge_keys WHERE revoked_at IS NULL;
```

1. **Provisioning.** Require operator authorization. Generate the key in the private signing service, sign the existing `register_judge` command and encrypt the seed before writing to PostgreSQL. Commit the authorization, judge, encrypted key and initial model configuration together.
2. **Encryption.** Use AES-256-GCM with a unique nonce for each encryption under the same key. Bind the deployment, purpose, judge UUID and signer as authenticated additional data. Store the nonce, ciphertext and authentication tag together in `encrypted_seed`. Use `key_version` to identify the corresponding Fly secret. Reconstruct the authenticated data from trusted records when decrypting.
3. **Access.** Only the judge signing service can decrypt seeds. Give the worker a signing operation limited to its leased job. Use separate service credentials for the signer, worker and public API. Deny the API, inference worker and payment services access to ciphertext and the encryption key. Expose key availability through a restricted status view. Never include private key material in prompts, logs or responses.
4. **Signing.** Check the assigned judge, lease and revocation status before signing. Reconstruct the key in memory, verify its public key against the assigned signer, sign the canonical command and discard the plaintext promptly. Audit key use by judge, round and job generation.

To rotate the encryption key, re-encrypt each active seed under the new Fly secret and update its `key_version` in the same transaction. This preserves the Ed25519 identity. Replacing the Ed25519 key creates a new identity under the [current signing rules](./ARCHITECTURE4.md#L715).

## 5. Record the AI provider and model

Give each internal judge an append-only history of configurations. For example, Judge A might use OpenAI and Judge B might use Anthropic. The worker uses the provider to select a trusted API adapter and passes the configured model ID to it. Keep provider API credentials in the deployment's secret store, separate from judge signing keys.

```sql
CREATE TABLE internal_judge_configs (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    signer          signing_id NOT NULL,
    mode            text GENERATED ALWAYS AS ('internal'::text) STORED,
    revision        integer NOT NULL CHECK (revision > 0),
    ai_provider     text NOT NULL CHECK (ai_provider IN ('openai', 'anthropic')),
    model_id        text NOT NULL CHECK (btrim(model_id) <> ''),
    prompt_version  text NOT NULL CHECK (btrim(prompt_version) <> ''),
    created_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
    FOREIGN KEY (signer, mode) REFERENCES judges (signer, mode),
    UNIQUE (signer, revision),
    UNIQUE (id, signer)
);

CREATE TRIGGER immutable_judge_config BEFORE UPDATE OR DELETE ON internal_judge_configs
    FOR EACH ROW EXECUTE FUNCTION reject_history_edit();

ALTER TABLE lobbies
    ADD COLUMN internal_judge_config_id uuid,
    ADD CHECK ((judge_mode = 'internal') = (internal_judge_config_id IS NOT NULL)),
    ADD FOREIGN KEY (internal_judge_config_id, judge)
        REFERENCES internal_judge_configs (id, signer);
```

Publish a new revision under the judge lock when the provider, model or prompt changes. Use a versioned model identifier where available and retain the corresponding prompt template. Only admit an internal judge with an active key, a supported configuration and no suspension.

At listing, pin the latest published revision to the lobby. The [fixed offer trigger](./ARCHITECTURE4.md#L2778) protects that selection. The round can resolve it through its immutable `lobby_id`. Show the configuration to both contributors before endorsement and bind its ID, provider, model and prompt version into the next version of the signed endorsement and common terms. A later configuration change affects new listings only.

## 6. Run the internal judging worker

Reuse the [existing queue](./ARCHITECTURE4.md#L3008) and [funding trigger](./ARCHITECTURE4.md#L4647) under their new names. The worker polls the queue for due jobs. Record the authenticated worker instance that holds each lease.

```sql
ALTER TABLE internal_judging_jobs
    ADD COLUMN lease_owner uuid,
    ADD CHECK ((lease_owner IS NULL) = (lease_until IS NULL));
```

1. **Enqueue.** When the second eligible deposit moves an internal round from `collecting` to `funded`, insert one `internal_judging_jobs` row in the same transaction. The round ID is the primary key. The mode foreign key excludes external rounds.
2. **Claim.** Lock the round with `FOR UPDATE SKIP LOCKED`, then lock the judge and job. Check that the job is due, unfinished and has no live lease. Require an unheld `funded` or `judging` round, an active key, an unsuspended judge and time before `decide_by`. Advance the generation, issue a lease bound to this worker, enter `judging` if needed and commit. Store the lease owner on the job and clear it when releasing the lease.
3. **Evaluate.** Outside the transaction, load the pinned configuration and call the provider's model API. Send the judging criteria, exact proposal revisions and permitted evidence. Treat proposal content as untrusted data. Exclude payment details, credentials, signatures and private agreements.
4. **Validate and sign.** Require an eligible winning seat and a bounded, nonempty explanation. Resolve the winning proposal ID and revision from the stored seat. Reject malformed output. Have the signing service construct and sign `decide` for this job. Keep all remote calls outside database locks.
5. **Commit once.** Authenticate the worker and verify the signed command. Follow the [command receipt and lock order](./ARCHITECTURE4.md#L1082). Under the round, judge and job locks, recheck the assignment, configuration, suspension, revocation, hold, phase, generation and lease owner. Check the lease, command expiration and decision deadline against the database clock. Commit the authorization, decision, outcome, payout work, receipt and job completion together.

Record the configuration ID, job generation, provider request ID and returned model identifier when available in restricted audit evidence. Use bounded retries with backoff for transient failures. After an uncertain commit, check the receipt and job before calling the model again. Discard stale responses. If the agreed model becomes unavailable, follow the signed deadline and dispute policy. Never silently switch models.

## 7. Protect internal rounds against a leaked signing key

**Use both controls.** Restrict who can submit a decision from day one. Revoke a compromised key and suspend its judge as soon as an incident is suspected.

| Entry point | Internal round | External round |
| --- | --- | --- |
| Public `POST /v1/rounds/{r}/start-judging` | Reject | Require assigned judge's signed command |
| Public `POST /v1/rounds/{r}/decide` | Reject even with a valid signature | Require assigned judge's signed command |
| Private worker | Require authenticated service identity, current lease and assigned judge's signature for the decision | Reject |

The [public claim route](./ARCHITECTURE4.md#L864) already distinguishes modes. Extend that rule to decision submission. Enforce it in the shared authorization logic using the stored round and authenticated caller. Never trust a request flag or header to grant worker authority. Restrict public judge management and private judge reads to external identities as well. Deny direct API writes to decisions and jobs. This applies [OWASP's guidance on checking every request](https://cheatsheetseries.owasp.org/cheatsheets/Authorization_Cheat_Sheet.html#validate-the-permissions-on-every-request).

Someone with a leaked key can still produce valid signatures offline. The worker identity and lease keep those signatures alone from authorizing settlement. A compromise of the worker's own credentials requires separate containment.

### Incident response

1. Lock the judge, set `judges.suspended = true`, record the key's revocation time and reason, and audit the operator action in one transaction. Use the same judge lock at decision acceptance so a response arriving after revocation cannot commit.
2. Block new assignments, claims, signing and acceptance. Invalidate outstanding leases in separate round-first transactions. Stop advancement before collection. For rounds already collecting, continue deposit monitoring and preserve the signed payment obligations.
3. Hold affected unresolved judgments for the agreed dispute procedure. Review accepted decisions and in-flight payments from the suspected exposure window. Preserve historical evidence and reconcile transfers already submitted.
4. Register a replacement judge with a fresh key and configuration for future assignments. Keep the old signer and reputation history intact. Existing contributors agreed to a specific signer, so never substitute the replacement on a funded round.

See [OWASP's key compromise and recovery guidance](https://cheatsheetseries.owasp.org/cheatsheets/Key_Management_Cheat_Sheet.html#key-compromise-and-recovery) and the [round recovery rules](./ARCHITECTURE4.md#L1359).

## 8. Verification cases

| Scenario | Expected result |
| --- | --- |
| External Ed25519 judge | Can decide its own eligible round through the public API and cannot acquire an internal key, configuration or job. |
| Valid internal signature submitted publicly | Both public judging routes reject it. No decision or payout work is created. |
| Model changes after listing | The original lobby and all retries use the pinned configuration. A new lobby can use the new revision. |
| Two workers or an expired lease | Only the current generation can commit. The round has at most one decision and one payout plan. |
| Key revoked during inference | The late result cannot commit. Re-enabling availability cannot reverse revocation. |
| Swapped ciphertext or missing Fly secret | Signing fails safely. No decision is accepted and no private material is logged. |
